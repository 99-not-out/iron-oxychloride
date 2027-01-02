;;;; rt-values.lisp -- what is known at run time about each struct and enum,
;;;; iterators, structural clone/equality/ordering, and Debug formatting driven
;;;; by type descriptors.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; What the compiler knows about a struct or enum.  Stored on the plist of
;;; the Lisp symbol naming the type: (get 'point 'adt).

;;; Every struct and enum variant compiled from Rust includes RUST-OBJECT, so
;;; that Rust values print as Rust at the Lisp REPL.
(defstruct (rust-object (:constructor nil) (:copier nil) (:predicate nil)))

(declaim (ftype (function () nil) missing-field))
(defun missing-field () (error "uninitialized field of a Rust struct"))

(defstruct adt
  name                                  ; Rust name, "Point"
  sym                                   ; Lisp type name, POINT
  kind                                  ; :struct or :enum
  style                                 ; structs: :named, :tuple or :unit
  fields                                ; structs: list of FIELD
  variants                              ; enums: list of VARIANT
  copy-p                                ; #[derive(Copy)]
  derives                               ; names of the traits in #[derive(...)]
  functions                             ; what a derive wrote for it, (:eq POINT.PARTIAL-EQ.EQ ...),
                                        ; and what copies it, :COPY, if Rust does
  repr                                  ; the words of its #[repr(...)], if it has one
  ctor                                  ; internal positional constructor
  shape                                 ; for spotting redefinitions
  (methods (make-hash-table :test 'equal))   ; name -> FSIG
  (consts (make-hash-table :test 'equal))    ; name -> GVARs: one for each instantiation that has its own
  ;; `struct Pair<T>` is only ever a definition: each `Pair<i32>` is a struct
  ;; of its own, made from it. See generics.lisp.
  params                                ; a generic definition: its type parameters
  instance-of                           ; one made from a definition: (pair :i32), the
                                        ; definition's symbol and the type arguments
  view                                  ; true while the type arguments are being inferred
  promised)                             ; what `unsafe impl Send` and `Sync` say of it: a list of
                                        ; (name . asked), see DECLARE-MARKER-IMPL

(defstruct field name type accessor index
  owner                                 ; the struct that it is a field of; NIL of a variant's
  view)                                 ; in a view: (adt) or (adt variant), whose it is

(defstruct variant
  name style fields
  sym                                   ; struct type for variants with data
  ctor                                  ; positional constructor
  keyword                               ; unit variants are keywords
  disc                                  ; discriminant, for `as` casts
  index
  default                               ; marked #[default]
  view)                                 ; in a view: the adt it belongs to

(defun find-adt (sym) (get sym 'adt))

(defun type-adt (type)
  "The struct or enum that the type descriptor TYPE names: (:adt point), or
\(:adt pair :i32) for the `Pair<i32>` made from a generic `Pair<T>`."
  (if (cddr type)
      (let ((made (get (second type) 'adt-instances)))
        (and made (gethash (cddr type) made)))
      (get (second type) 'adt)))

(defun adt-instances (adt)
  "The structs or enums made so far from the generic definition ADT."
  (let ((made (get (adt-sym adt) 'adt-instances)))
    (and made
         (sort (loop for instance being the hash-values of made collect instance)
               #'string< :key (lambda (instance) (symbol-name (adt-sym instance)))))))

(defvar *object-impls* (make-hash-table :test 'equal #+sb-thread :synchronized #+sb-thread t)
  "A trait object's type, as a type descriptor, -> a list of what a program
implemented for it: `impl Display for dyn Shape`. See REGISTER-OBJECT-IMPL.")

(defun type-impl (type key)
  "The implementation for KEY that the type named by the type descriptor TYPE
has of its own, a struct, an enum or a trait object: see REGISTER-IMPL."
  (if (eq (car type) :dyn)
      (getf (gethash type *object-impls*) key)
      (let ((adt (type-adt type)))
        (getf (get (if adt (adt-sym adt) (second type)) 'rust-impls) key))))

;;; A type's own implementations of the standard traits are on the same
;;; symbol; REGISTER-IMPL, in rt-format.lisp, puts them there.

(declaim (inline impl-of))
(defun impl-of (object key)
  "OBJECT's own implementation for KEY, when it is a Rust struct that has one."
  (getf (get (type-of object) 'rust-impls) key))

;;; ------------------------------------------------------------------
;;; Iterators: a pair of closures.  NEXT returns the next item or %DONE, and
;;; BACK the last one, where the iterator can be taken from the back as well
;;; (Rust's DoubleEndedIterator).  LEN says how many items are left, where
;;; that is known for certain (its ExactSizeIterator): what numbers its items
;;; from the front, or leaves some of them out, needs that to start at the back.

(defstruct (iter (:constructor make-iter (next &optional back len)) (:copier nil))
  (next nil :type function)
  (back nil)
  (len nil)
  (hint nil)                            ; where LEN is not known: see SIZE-HINT
  (peek nil)                            ; set by .peekable()
  (fork nil)                            ; set once it was cloned: makes another (see CLONE-ITER)
  (rest nil))                           ; what is left as text, where that is at hand: see ITER-TEXT-LEFT;
                                        ; or what is left over: see CHUNKS-LEFT-OVER

(defmacro do-iter ((var iter-form &optional type) &body body)
  "Run BODY for each item of the Rust iterator. A NIL block surrounds the loop.
With TYPE, each item is declared to be of that Lisp type."
  (let* ((next (gensym "NEXT"))
         ;; (what says that there are no more is of no item's type)
         (handed (if type (gensym "ITEM") var)))
    `(let ((,next (iter-next (as-iter ,iter-form))))
       (declare (type function ,next))
       (loop (let ((,handed (funcall ,next)))
               (when (eq ,handed '%done) (return))
               ,@(if type
                     `((let ((,var ,handed)) (declare (type ,type ,var)) ,@body))
                     body))))))

(defun range-iter (lo hi)
  "lo..hi"
  (macrolet ((from-either-end (&rest declarations)
               `(let ((i lo) (j hi))
                  ,@declarations
                  (make-iter (lambda () (if (< i j) (prog1 i (incf i)) '%done))
                             (lambda () (if (< i j) (decf j) '%done))
                             (lambda () (max 0 (- j i)))))))
    ;; (nearly every range is of integers that fit a word, and those the machine counts)
    (if (and (typep lo 'fixnum) (typep hi 'fixnum))
        (from-either-end (declare (type fixnum i j)))
        (from-either-end))))

(defun char-rank (c)
  "Where the character C comes among all the characters, counting from
nought: its code, less the 2048 codes in the middle of Unicode that are no
character's (the surrogates, U+D800 to U+DFFF)."
  (let ((code (char-code c)))
    (if (< code #xD800) code (- code #x800))))

(defun rank-char (i)
  (code-char (if (< i #xD800) i (+ i #x800))))

(defun char-range-iter (lo hi inclusive)
  "lo..hi over characters, or lo..=hi when INCLUSIVE; lo.. when HI is NIL."
  (let ((i (char-rank lo)))
    (if hi
        (let ((j (+ (char-rank hi) (if inclusive 1 0))))
          (make-iter (lambda () (if (< i j) (prog1 (rank-char i) (incf i)) '%done))
                     (lambda () (if (< i j) (rank-char (decf j)) '%done))))
        ;; Rust works out the character after as it hands one out, and there
        ;; is none after the last
        (let ((last (char-rank (code-char #x10FFFF))))
          (forward-only (lambda ()
                          (when (>= i last) (panic "overflow in `Step::forward`"))
                          (prog1 (rank-char i) (incf i))))))))

(declaim (inline number-after))
(defun number-after (i high low)
  "The integer after I, of a type whose greatest is HIGH. After that one comes
LOW, the least of them, as a release build has it, or with a NIL a panic."
  (cond ((/= i high) (1+ i))
        (low)
        (t (panic "attempt to add with overflow"))))

(defun range-from-iter (lo high low)
  "`lo..`, of integers: see NUMBER-AFTER. The one after is worked out as each is
handed out, so the last of them never is."
  (let ((i lo))
    (declare (type integer i high))
    (endless (lambda () (prog1 i (setf i (number-after i high low)))))))

(defun vec-iter (v)
  (let ((i 0) (j (length v)))
    (declare (type fixnum i j))
    (flet ((item (at) (with-simple-storage (data place v at) (svref data place) (aref v at))))
      (declare (inline item))
      (make-iter (lambda () (if (< i j) (prog1 (item i) (incf i)) '%done))
                 (lambda () (if (< i j) (item (decf j)) '%done))
                 (lambda () (- j i))))))

(defun str-chars (s)
  "str::chars, which knows what is left of the text: see ITER-TEXT-LEFT."
  (let ((i 0) (j (length s)))
    (declare (type fixnum i j) (type string s))
    (flet ((item (at) (if (typep s '(simple-array character (*))) (schar s at) (char s at))))
      (declare (inline item))
      (let ((it (make-iter (lambda () (if (< i j) (prog1 (item i) (incf i)) '%done))
                           (lambda () (if (< i j) (item (decf j)) '%done))
                           (lambda () (- j i)))))
        (setf (iter-rest it) (lambda () (subseq s i j)))
        it))))

(defun vec-iter-mut (v)
  "Yields a locative for each element (for elements without identity, e.g. integers)."
  (let ((i 0) (j (length v)))
    (flet ((at (k) (locative (aref v k))))
      (make-iter (lambda () (if (< i j) (prog1 (at i) (incf i)) '%done))
                 (lambda () (if (< i j) (at (decf j)) '%done))
                 (lambda () (- j i))))))

(defun list-iter (list)
  "The items of LIST, from the front and no other way."
  (make-iter (lambda () (if list (pop list) '%done))))

(defun both-ends (list)
  "The items of LIST, which can be taken from the back as well: what is left
of the list is laid out as a vector the first time that is asked for."
  (let ((v nil) (i 0) (j 0))
    (declare (type fixnum i j))
    (make-iter (lambda ()
                 (cond (v (if (< i j) (prog1 (svref v i) (incf i)) '%done))
                       (list (pop list))
                       (t '%done)))
               (lambda ()
                 (unless v
                   (setf v (coerce list 'simple-vector) j (length v) list nil))
                 (if (< i j) (svref v (decf j)) '%done))
               (lambda () (if v (- j i) (length list))))))

(defun pieces-iter (count piece)
  "COUNT items, which can be taken from either end, each made when it is asked
for: PIECE is a function, of which one it is. A row has as many windows as it
has places, and whoever wants one of them is not to wait for all."
  (declare (type fixnum count) (type function piece))
  (let ((i 0) (j (max 0 count)))
    (declare (type fixnum i j))
    (make-iter (lambda () (if (< i j) (prog1 (funcall piece i) (incf i)) '%done))
               (lambda () (if (< i j) (funcall piece (decf j)) '%done))
               (lambda () (- j i)))))

(defun vec-windows (v size)
  "windows(): each run of SIZE things in V that are next to one another, as a view of it."
  (declare (type fixnum size))
  (when (zerop size) (panic "window size must be non-zero"))
  (pieces-iter (- (length v) size -1)
               (lambda (at) (declare (type fixnum at)) (slice v at (+ at size)))))

(defun vec-chunks (v size &optional exact from-end)
  "chunks(): V, SIZE at a time, each a view of it; what is left over comes last, and is
shorter. With EXACT, chunks_exact(): what is left over is left out. With FROM-END,
rchunks() and rchunks_exact(): they are taken from the end, and what is left over is the start of V."
  (when (zerop size) (panic "chunk size must be non-zero"))
  (let* ((n (length v))
         (over (if exact (rem n size) 0))
         (chunks (pieces-iter
                  (ceiling (- n over) size)
                  (if from-end
                      (lambda (at)
                        (let ((end (- n (* at size)))) (slice v (max 0 (- end size)) end)))
                      (lambda (at)
                        (let ((start (* at size))) (slice v start (min n (+ start size)))))))))
    (when exact
      (setf (iter-rest chunks)
            (lambda () (if from-end (slice v 0 over) (slice v (- n over) n)))))
    chunks))

(defun chunks-left-over (chunks)
  "`remainder`, and `into_remainder`: what is left of the row that CHUNKS, an
iterator that chunks_exact() or rchunks_exact() made, gives pieces of."
  (if (and (iter-p chunks) (iter-rest chunks))
      (funcall (the function (iter-rest chunks)))
      (error "~S is not of `chunks_exact`, and has no remainder" chunks)))

(defun size-hint (it)
  "Iterator::size_hint: how many items are left of the iterator IT, at the
least, and at the most; the second is NIL where nothing is known of that. Its
HINT says, a function that gives the two; and an iterator that has none and
knows its length knows both."
  (cond ((iter-hint it) (funcall (the function (iter-hint it))))
        ((iter-len it) (let ((left (funcall (the function (iter-len it))))) (values left left)))
        (t (values 0 nil))))

(defun iter-size-hint (it)
  (multiple-value-bind (least most) (size-hint (as-iter it))
    (vector least (if most (some most) :none))))

(defun hinting (it hint)
  "The iterator IT, with HINT for what it says of how many items are left."
  (setf (iter-hint it) hint)
  it)

(defconstant +no-end+ (1- (expt 2 64)) "The size hint of what never ends.")

(defun endless (next)
  "An iterator of what NEXT gives, which always gives another."
  (hinting (make-iter next) (lambda () (values +no-end+ nil))))

(defun at-most (it from)
  "The iterator IT, which leaves out some of what the iterator FROM gives."
  (hinting it (lambda () (values 0 (nth-value 1 (size-hint from))))))

(defun lone-iter (item)
  "ITEM and no more, from whichever end; and nothing at all of a %DONE."
  (flet ((take () (prog1 item (setf item '%done))))
    (make-iter #'take #'take (lambda () (if (eq item '%done) 0 1)))))

(defun user-iter (next object &key back hint exact)
  "An `impl Iterator` of yours as one of ours: NEXT is its `next` method,
which returns an Option, and OBJECT the value that keeps its state. BACK is its
`next_back` and HINT its `size_hint`, where it has them; and EXACT says that it
is an `ExactSizeIterator`, whose hint is how long it is."
  (declare (type function next))
  (let ((it (make-iter (lambda ()
                         (let ((item (funcall next object)))
                           (if (some-p item) (some-value item) '%done)))
                       (and back
                            (lambda ()
                              (let ((item (funcall (the function back) object)))
                                (if (some-p item) (some-value item) '%done)))))))
    (when hint
      (flet ((hint ()
               (let ((said (funcall (the function hint) object)))
                 (values (svref said 0) (let ((most (svref said 1))) (and (some-p most) (some-value most)))))))
        (if exact
            (setf (iter-len it) (lambda () (values (hint))))
            (setf (iter-hint it) #'hint))))
    it))

(defun iter-repeat (item &optional (how t))
  "std::iter::repeat: clones of ITEM for ever, each made as HOW says (see
CLONE-AS)."
  (flet ((another () (clone-as item how)))
    (hinting (make-iter #'another #'another) (lambda () (values +no-end+ nil)))))

(defun iter-from-fn (next)
  "std::iter::from_fn: NEXT is called for each item, and gives an Option."
  (declare (type function next))
  (forward-only (lambda ()
                  (let ((item (funcall next)))
                    (if (some-p item) (some-value item) '%done)))))

(defun iter-successors (first next)
  "std::iter::successors: FIRST, an Option, then what NEXT makes of each item
as it is handed out."
  (declare (type function next))
  (let ((ahead first))
    (hinting (forward-only (lambda ()
                             (if (some-p ahead)
                                 (let ((item (some-value ahead)))
                                   (setf ahead (funcall next item))
                                   item)
                                 '%done)))
             (lambda () (if (some-p ahead) (values 1 nil) (values 0 0))))))

(defun lent-one-iter (place heap)
  "What the Option or the Result at PLACE holds, as a `&mut`: the one thing, or
nothing. HEAP says that it is itself what is changed."
  (let ((held (loc-value place)))
    (typecase held
      (some (lone-iter (if heap (some-value held) (locative (some-value held)))))
      (ok (lone-iter (if heap (ok-value held) (locative (ok-value held)))))
      (t (lone-iter '%done)))))

(defun as-iter (x)
  (etypecase x
    (iter x)
    (vector (vec-iter x))
    (list (list-iter x))
    ;; an Option or a Result: the one thing in it, or nothing
    (some (lone-iter (some-value x)))
    (ok (lone-iter (ok-value x)))
    ((or err (eql :none)) (lone-iter '%done))))

;;; ------------------------------------------------------------------
;;; The clone of an iterator.  There is no copying what a closure has closed
;;; over, so there is no copying an iterator.  The first time one is cloned it
;;; becomes a reader of the items it had left, and its clone another: each
;;; item is fetched once, by the reader that comes to it first, and kept for
;;; the others.  (Rust copies what makes the items, and then makes each item
;;; once for each of the two.  That gives the same items, unless making one
;;; does something else besides.)
;;;
;;; What was fetched from the front is a list, and a reader holds the cell it
;;; has come to: so an item is kept for as long as a reader has yet to come to
;;; it, and no longer.  What was fetched from the back is another such list.

(defstruct (tee (:constructor make-tee (next back len how)) (:copier nil))
  (next nil :type function)             ; the iterator's own three, as they were
  (back nil)
  (len nil)
  (how t)                               ; how a reader is handed an item: see TEE-READER
  (front (list nil) :type cons)         ; the cell of the last item fetched from the front
  (rear (list nil) :type cons)          ; and of the last one fetched from the back
  (fronts 0 :type fixnum)               ; how many were fetched from each end
  (rears 0 :type fixnum)
  (dry nil))                            ; true once there are no more to fetch

(defun tee-reader (tee peeking &key (at (tee-front tee)) (bat (tee-rear tee)) (i 0) (j 0)
                                 mine (lo 0) (hi 0) (held '%empty) into)
  "An iterator over the items of TEE that are left for one of its readers.
AT is the cell of the last item that the reader had from the front, and I how
many it has had from there; BAT and J are the same for the back. Once there
is nothing more to fetch and the reader has come to the end of either list,
what is left for it is the items LO to HI of the vector MINE.

Where the tee's HOW is :SHARE the reader is handed each item as it is;
otherwise a clone of each, made as HOW says (see CLONE-AS), and the item
itself is kept for the other readers, whatever this one does with its own.
PEEKING: the reader can look at its next item without taking it, as what
`.peekable()` makes can, and HELD is that item if it has. INTO is the
iterator to make the reader of; without it, a new one."
  (declare (type fixnum i j lo hi))
  (let ((how (tee-how tee)))
    (labels ((out (x) (if (or (eq how :share) (eq x '%done)) x (clone-as x how)))
             (settle ()
               ;; nothing more will be fetched: what is left is what the reader has not had
               ;; of either list, and the lists are let go
               (setf mine (concatenate 'simple-vector (cdr at) (reverse (cdr bat)))
                     lo 0
                     hi (length (the simple-vector mine))
                     at nil
                     bat nil))
             (from-front ()
               (loop
                 (cond (mine (return (if (< lo hi) (prog1 (svref mine lo) (incf lo)) '%done)))
                       ((cdr at) (setf at (cdr at)) (incf i) (return (car at)))
                       ((tee-dry tee) (settle))
                       (t (let ((x (funcall (tee-next tee))))
                            (cond ((eq x '%done) (setf (tee-dry tee) t))
                                  (t (setf (tee-front tee) (setf (cdr (tee-front tee)) (list x)))
                                     (incf (tee-fronts tee)))))))))
             (from-back ()
               (loop
                 (cond (mine (return (if (< lo hi) (svref mine (decf hi)) '%done)))
                       ((cdr bat) (setf bat (cdr bat)) (incf j) (return (car bat)))
                       ((tee-dry tee) (settle))
                       (t (let ((x (funcall (the function (tee-back tee)))))
                            (cond ((eq x '%done) (setf (tee-dry tee) t))
                                  (t (setf (tee-rear tee) (setf (cdr (tee-rear tee)) (list x)))
                                     (incf (tee-rears tee)))))))))
             (left ()
               (if mine
                   (- hi lo)
                   (+ (- (tee-fronts tee) i)
                      (if (tee-dry tee) 0 (funcall (the function (tee-len tee))))
                      (- (tee-rears tee) j))))
             (another ()
               ;; (what was looked at and not taken is the clone's next as well)
               (tee-reader tee peeking :at at :bat bat :i i :j j :mine mine :lo lo :hi hi
                                       :held (if (member held '(%empty %done)) held (out held)))))
      (let ((reader (or into (make-iter #'from-front))))
        (setf (iter-fork reader) #'another
              (iter-rest reader) nil)
        (cond (peeking
               ;; (as ITER-PEEKABLE has it, which makes nothing that is taken from the back)
               (setf (iter-next reader) (lambda ()
                                          (case held
                                            (%empty (out (from-front)))
                                            (%done held)
                                            (t (prog1 held (setf held '%empty)))))
                     (iter-peek reader) (lambda ()
                                          (when (eq held '%empty) (setf held (out (from-front))))
                                          held)
                     (iter-back reader) nil
                     (iter-len reader) nil
                     (iter-hint reader) nil))
              (t
               (setf (iter-next reader) (lambda () (out (from-front)))
                     (iter-back reader) (and (tee-back tee) (lambda () (out (from-back))))
                     (iter-len reader) (and (tee-len tee) #'left)
                     (iter-hint reader) nil)))
        reader))))

(defun clone-iter (it &optional (how t))
  "A clone of the iterator IT: another one, with the items that IT has left,
whatever is then done with IT. HOW says how an item is cloned (see CLONE-AS)
where the two cannot share it, and is :SHARE where they can: an item that is
`Copy`, or a reference."
  (typecase it
    (iter
     (unless (iter-fork it)
       (tee-reader (make-tee (iter-next it) (iter-back it) (iter-len it) how)
                   (and (iter-peek it) t) :into it))
     (funcall (the function (iter-fork it))))
    ;; (a Vec or a list that stands for an iterator is gone through from its start by
    ;; whatever takes it, and is left as it was)
    (t (cond ((eq how :share) it)
             ((listp it) (mapcar (lambda (item) (clone-as item how)) it))
             (t (clone-as it (list :seq how)))))))

(defmacro define-adaptor (name (it &rest args) &body body)
  "BODY is evaluated with (PULL) fetching the next upstream item, forwards;
the same body, fetching from the other end, drives the reversed iterator.
A BODY that starts with :AS-MANY hands on an item for each one it is given:
then as many are left of it as of what it adapts."
  (let ((as-many (eq (first body) :as-many)))
    `(defun ,name (,it ,@args)
       (let ((,it (as-iter ,it)))
         (flet ((adapt (source)
                  (declare (type function source))
                  (flet ((pull () (funcall source)))
                    (declare (ignorable #'pull) (inline pull))
                    ,@(if as-many (rest body) body))))
           (let ((adapted (make-iter (adapt (iter-next ,it))
                                     (and (iter-back ,it) (adapt (iter-back ,it)))
                                     ,(and as-many `(iter-len ,it)))))
             ,(if as-many
                  `(hinting adapted (iter-hint ,it))
                  `(at-most adapted ,it))))))))

(define-adaptor iter-map (it f)
  :as-many
  (lambda () (let ((x (pull))) (if (eq x '%done) x (funcall f x)))))

(define-adaptor iter-filter (it pred)
  (lambda () (loop (let ((x (pull)))
                     (when (or (eq x '%done) (funcall pred x)) (return x))))))

(define-adaptor iter-filter-map (it f)
  (lambda () (loop (let ((x (pull)))
                     (when (eq x '%done) (return x))
                     (let ((y (funcall f x)))
                       (when (some-p y) (return (some-value y))))))))

(define-adaptor iter-cloned (it &optional (how t))
  :as-many
  (lambda () (let ((x (pull))) (if (eq x '%done) x (clone-as x how)))))

(define-adaptor iter-inspect (it f)
  :as-many
  (lambda () (let ((x (pull))) (unless (eq x '%done) (funcall f x)) x)))

(defun forward-only (next) (make-iter next))

(defun str-char-indices (s &optional (i 0) (j (length s)) (offset 0) end)
  "char_indices(): each character with its byte offset, from either end. It
knows how far it has come, and what is left of the text (see ITER-TEXT-LEFT and
ITER-OFFSET). Of the text S, from the character I, at the byte OFFSET, to J; END
is the offset after the last character that is left, once one was asked for from
the back."
  (let ((it (make-iter (lambda ()
                         (if (< i j)
                             (let ((c (char s i)))
                               (prog1 (vector offset c)
                                 (incf offset (char-width c))
                                 (incf i)))
                             '%done))
                       (lambda ()
                         (unless end
                           (setf end (+ offset (loop for k from i below j
                                                     sum (char-width (char s k))))))
                         (if (< i j)
                             (let ((c (char s (decf j))))
                               (decf end (char-width c))
                               (vector end c))
                             '%done)))))
    (setf (iter-rest it) (lambda () (values (subseq s i j) offset))
          ;; (a clone knows as much)
          (iter-fork it) (lambda () (str-char-indices s i j offset end)))
    it))

;;; What follows keeps both ends where what it is given has them. Some of it
;;; can only start at the back when it knows how many items there are: those
;;; are Rust's own conditions (DoubleEndedIterator + ExactSizeIterator), and
;;; its own ways of doing it.

(defun iter-enumerate (it)
  "Each item with its place, which is counted from the front."
  (let* ((it (as-iter it)) (next (iter-next it)) (back (iter-back it)) (len (iter-len it)) (i 0))
    (hinting
     (make-iter (lambda ()
                  (let ((x (funcall next)))
                    (if (eq x '%done) x (prog1 (vector i x) (incf i)))))
                (and back len
                     (lambda ()
                       (let* ((left (funcall len)) (x (funcall back)))
                         (if (eq x '%done) x (vector (+ i left -1) x)))))
                len)
     (iter-hint it))))

(defun iter-rev (it)
  (let ((it (as-iter it)))
    (unless (iter-back it) (panic "this iterator cannot be reversed (it is not double-ended)"))
    (hinting (make-iter (iter-back it) (iter-next it) (iter-len it)) (iter-hint it))))

(defun iter-zip (a b)
  (let* ((a (as-iter a)) (b (as-iter b))
         (na (iter-next a)) (nb (iter-next b))
         (ba (iter-back a)) (bb (iter-back b))
         (la (iter-len a)) (lb (iter-len b)))
    (hinting (make-iter (lambda ()
                 (let ((x (funcall na)))
                   (if (eq x '%done)
                       x
                       (let ((y (funcall nb)))
                         (if (eq y '%done) y (vector x y))))))
               (and ba bb la lb
                    (lambda ()
                      ;; the longer of the two loses its end first, down to the
                      ;; length of the other: the pairs are the same from here
                      (let ((left-a (funcall la)) (left-b (funcall lb)))
                        (loop while (> left-a left-b) do (funcall ba) (decf left-a))
                        (loop while (> left-b left-a) do (funcall bb) (decf left-b)))
                      (let ((x (funcall ba)))
                        (if (eq x '%done)
                            x
                            (let ((y (funcall bb)))
                              (if (eq y '%done) y (vector x y)))))))
               (and la lb (lambda () (min (funcall la) (funcall lb)))))
             (lambda ()
               (multiple-value-bind (least-a most-a) (size-hint a)
                 (multiple-value-bind (least-b most-b) (size-hint b)
                   (values (min least-a least-b)
                           (if (and most-a most-b) (min most-a most-b) (or most-a most-b)))))))))

(defun iter-chain (a b)
  (let* ((a (as-iter a)) (b (as-iter b))
         (na (iter-next a)) (nb (iter-next b))
         (ba (iter-back a)) (bb (iter-back b))
         (la (iter-len a)) (lb (iter-len b))
         (first t) (second t))
    (hinting (make-iter (lambda ()
                 (block chain
                   (when first
                     (let ((x (funcall na)))
                       (if (eq x '%done) (setf first nil) (return-from chain x))))
                   (funcall nb)))
               (and ba bb
                    (lambda ()
                      (block chain
                        (when second
                          (let ((x (funcall bb)))
                            (if (eq x '%done) (setf second nil) (return-from chain x))))
                        (funcall ba))))
               (and la lb (lambda () (+ (funcall la) (funcall lb)))))
             (lambda ()
               (multiple-value-bind (least-a most-a) (size-hint a)
                 (multiple-value-bind (least-b most-b) (size-hint b)
                   (values (min +no-end+ (+ least-a least-b))
                           (and most-a most-b (+ most-a most-b)))))))))

(defun iter-take (it n)
  (let* ((it (as-iter it)) (next (iter-next it)) (back (iter-back it)) (len (iter-len it)) (left n))
    (hinting (make-iter (lambda () (if (plusp left) (progn (decf left) (funcall next)) '%done))
               (and back len
                    (lambda ()
                      (if (plusp left)
                          ;; what is past the last one that would be taken goes first
                          (let ((past (- (funcall len) left)))
                            (decf left)
                            (loop repeat past do (funcall back))
                            (funcall back))
                          '%done)))
               (and len (lambda () (min left (funcall len)))))
             (lambda ()
               (multiple-value-bind (least most) (size-hint it)
                 (values (min left least) (min left (or most left))))))))

(defun iter-skip (it n)
  (let* ((it (as-iter it)) (next (iter-next it)) (back (iter-back it)) (len (iter-len it)) (left n))
    (flet ((kept () (max 0 (- (funcall len) left))))
      (hinting (make-iter (lambda ()
                   (loop while (plusp left)
                         do (decf left)
                            (when (eq (funcall next) '%done) (setf left 0) (return)))
                   (funcall next))
                 ;; (from the back, what is still to be skipped is not there to take)
                 (and back len (lambda () (if (plusp (kept)) (funcall back) '%done)))
                 (and len #'kept))
               (lambda ()
                 (multiple-value-bind (least most) (size-hint it)
                   (values (max 0 (- least left)) (and most (max 0 (- most left))))))))))

(defun iter-step-by (it n)
  (when (zerop n) (panic "assertion failed: step != 0"))
  (let* ((it (as-iter it)) (next (iter-next it)) (back (iter-back it)) (len (iter-len it)) (first t))
   (flet ((strides (left)
            (cond ((not first) (floor left n))
                  ((zerop left) 0)
                  (t (1+ (floor (1- left) n))))))
    (hinting (make-iter (lambda ()
                 (if first
                     (progn (setf first nil) (funcall next))
                     (let ((x nil))
                       (dotimes (i n x)
                         (setf x (funcall next))
                         (when (eq x '%done) (return x))))))
               (and back len
                    (lambda ()
                      ;; the last one that the strides from the front would come to:
                      ;; what is past it goes first
                      (let* ((over (mod (funcall len) n))
                             (past (cond ((not first) over)
                                         ((zerop over) (1- n))
                                         (t (1- over)))))
                        (loop repeat past do (funcall back))
                        (funcall back))))
               (and len (lambda () (values (strides (funcall len))))))
             (lambda ()
               (multiple-value-bind (least most) (size-hint it)
                 (values (values (strides least)) (and most (values (strides most))))))))))

(defun iter-take-while (it pred)
  (let* ((it (as-iter it)) (next (iter-next it)) (done nil))
    (hinting (forward-only (lambda ()
                             (if done
                                 '%done
                                 (let ((x (funcall next)))
                                   (cond ((eq x '%done) x)
                                         ((funcall pred x) x)
                                         (t (setf done t) '%done))))))
             (lambda () (values 0 (if done 0 (nth-value 1 (size-hint it))))))))

(defun iter-skip-while (it pred)
  (let* ((it (as-iter it)) (next (iter-next it)) (skipping t))
    (at-most (forward-only (lambda ()
                             (loop (let ((x (funcall next)))
                                     (when (or (eq x '%done) (not skipping) (not (funcall pred x)))
                                       (setf skipping nil)
                                       (return x))))))
             it)))

;;; consumers

(defun iter-next-opt (it)
  (let ((x (funcall (iter-next it)))) (if (eq x '%done) :none (some x))))

(defun iter-next-back-opt (it)
  "DoubleEndedIterator::next_back"
  (unless (iter-back it) (panic "this iterator cannot be taken from the back (it is not double-ended)"))
  (let ((x (funcall (iter-back it)))) (if (eq x '%done) :none (some x))))

(defun vector-push-onto (v x)
  (vector-push-extend x v))

(defun iter-collect (it)
  (let ((v (make-vec)))
    (do-iter (x it) (vector-push-extend x v))
    v))

(defun iter-items-left (it)
  "What `as_slice` gives of the iterator of a row: the items that are left, as
a row of them, whatever IT has been asked to give from either end. Nothing is
taken from IT."
  (if (iter-p it) (iter-collect (clone-iter it :share)) it))

(defun iter-text-left (it)
  "Chars::as_str: what is left of the text that IT gives the chars of."
  (cond ((not (iter-p it)) it)
        ((iter-rest it) (funcall (the function (iter-rest it))))
        (t (iter-collect-string (clone-iter it :share)))))

(defun decode-utf16 (units)
  "char::decode_utf16: a Result<char, DecodeUtf16Error> for each char of UNITS,
an iterator. The error is the half of a pair that stands alone, a number."
  (let ((next (iter-next (as-iter units))) (kept nil))
    (declare (type function next))
    (make-iter
     (lambda ()
       (let ((unit (if kept (shiftf kept nil) (funcall next))))
         (cond ((eq unit '%done) unit)
               ((not (<= #xD800 unit #xDFFF)) (ok (code-char unit)))
               ((>= unit #xDC00) (err unit))
               (t (let ((low (funcall next)))
                    (cond ((eq low '%done) (err unit))
                          ((<= #xDC00 low #xDFFF)
                           (ok (code-char (+ #x10000 (ash (- unit #xD800) 10) (- low #xDC00)))))
                          (t (setf kept low)
                             (err unit)))))))))))

(defun iter-offset (it)
  "CharIndices::offset: the byte that the next char of IT begins at, or that the
last one ended at."
  (if (and (iter-p it) (iter-rest it))
      (nth-value 1 (funcall (the function (iter-rest it))))
      (panic "`offset` of an iterator that `char_indices` did not make is not supported")))

(defun string-extend (s items)
  "String::extend: the chars that ITEMS gives are put at the end of S, and
the text of what it gives that is text."
  (do-iter (x items) (if (characterp x) (vector-push-extend x s) (push-str s x)))
  nil)

(defun iter-collect-string (it)
  (let ((s (new-string)))
    (string-extend s it)
    s))

(defun iter-shown (it)
  "The {} of the iterator IT, which has chars, or the bytes of ASCII, to give:
the text that they are. It is left as it was."
  (let ((s (new-string)))
    (do-iter (x (clone-iter it :share))
      (vector-push-extend (if (characterp x) x (code-char x)) s))
    s))

(defun iter-fold-while (it fold some)
  "`sum()` and `product()` into an Option, where SOME, or into a Result. FOLD
is given an iterator of what the Somes, or the Oks, of IT hold, for as long
as those are what comes. => what FOLD made of them, in a Some or an Ok; or
the first None or Err to come, after which IT is asked for nothing more."
  (declare (type function fold))
  (let* ((next (iter-next (as-iter it)))
         (over nil)
         (short nil)
         (made (funcall fold
                        (make-iter
                         (lambda ()
                           (if over
                               '%done
                               (let ((x (funcall next)))
                                 (cond ((eq x '%done) (setf over t) x)
                                       ((if some (some-p x) (ok-p x))
                                        (if some (some-value x) (ok-value x)))
                                       (t (setf over t short (list x)) '%done)))))))))
    (declare (type function next))
    (cond (short (first short))
          (some (some made))
          (t (ok made)))))

(defun iter-collect-ok (it collect)
  "collect() into a Result: what the Oks hold, collected by COLLECT, or the
first Err that comes. Nothing after it is asked for."
  (declare (type function collect))
  (let ((values '()))
    (do-iter (r it)
      (if (ok-p r) (push (ok-value r) values) (return-from iter-collect-ok r)))
    (ok (funcall collect (list-iter (nreverse values))))))

(defun iter-collect-some (it collect)
  "collect() into an Option: what the Somes hold, or None as soon as one comes."
  (declare (type function collect))
  (let ((values '()))
    (do-iter (o it)
      (if (some-p o) (push (some-value o) values) (return-from iter-collect-some :none)))
    (some (funcall collect (list-iter (nreverse values))))))

(defun iter-count (it) (let ((n 0)) (do-iter (x it) (incf n)) n))

;;; sum() and product(): of floats; or, with BITS, of integers of that many bits. Those
;;; are added, or multiplied, one at a time, and each time may be the one that overflows:
;;; which is a panic there and then, as it is for `+` and `*`, or with WRAPPING the number
;;; that is left, as theirs is in a release build. (Most totals are well within a fixnum,
;;; and are looked at as one: an end of a type of 64 bits is not a fixnum.)
(macrolet ((define (name op what &key whole)
             `(defun ,name (it start &optional bits signed wrapping)
                (flet ((unchecked ()
                         (let ((total start))
                           (do-iter (x it) (setf total (,op total (if (loc-p x) (loc-value x) x))))
                           total)))
                  (cond ((null bits) (unchecked))
                        ;; (what is left of a sum is the same if the whole of it is worked
                        ;; out first, which is quicker; a product could grow without end)
                        ,@(when whole `((wrapping (wrap-int (unchecked) bits signed))))
                        (t
                         (let* ((low (if signed (- (ash 1 (1- bits))) 0))
                                (high (1- (ash 1 (if signed (1- bits) bits))))
                                (near-low (max low most-negative-fixnum))
                                (near-high (min high most-positive-fixnum))
                                (total start))
                           (declare (type integer low high total)
                                    (type fixnum near-low near-high))
                           (do-iter (x it)
                             (let ((next (,op total (the integer (if (loc-p x) (loc-value x) x)))))
                               (setf total (cond ((if (typep next 'fixnum)
                                                      (<= near-low next near-high)
                                                      (<= low next high))
                                                  next)
                                                 (wrapping (wrap-int next bits signed))
                                                 (t (arith-overflow ,what next bits signed))))))
                           total)))))))
  (define iter-sum + "add" :whole t)
  (define iter-product * "multiply"))

(defun iter-fold (it init f)
  (let ((acc init))
    (do-iter (x it) (setf acc (funcall f acc x)))
    acc))

(defun iter-try-fold (it init f goes-on-p held make)
  "Iterator::try_fold: F is given what has been made so far and the next item,
and says what is made of the two, or that this is as far as it goes: which it
is, GOES-ON-P of its answer says. HELD is what an answer that goes on holds, and
MAKE makes one."
  (declare (type function f goes-on-p held make))
  (let ((acc init))
    (do-iter (x it)
      (let ((said (funcall f acc x)))
        (if (funcall goes-on-p said)
            (setf acc (funcall held said))
            (return-from iter-try-fold said))))
    (funcall make acc)))

(defun iter-try-for-each (it f goes-on-p held make)
  "Iterator::try_for_each: the same, where there is nothing to be made."
  (declare (type function f))
  (iter-try-fold it nil (lambda (acc x) (declare (ignore acc)) (funcall f x)) goes-on-p held make))

(defun iter-for-each (it f) (do-iter (x it) (funcall f x)) nil)
(defun iter-any (it pred) (do-iter (x it) (when (funcall pred x) (return-from iter-any t))) nil)
(defun iter-all (it pred) (do-iter (x it) (unless (funcall pred x) (return-from iter-all nil))) t)

(defun iter-find (it pred)
  (do-iter (x it) (when (funcall pred x) (return-from iter-find (some x))))
  :none)

(defun iter-position (it pred)
  (let ((i 0))
    (do-iter (x it)
      (when (funcall pred x) (return-from iter-position (some i)))
      (incf i))
    :none))

(defun iter-rposition (it pred)
  "The place, counted from the front, of the last item that PRED is true of:
found from the back, as Rust finds it."
  (let* ((it (as-iter it)) (back (iter-back it)) (len (iter-len it)))
    (unless (and back len)
      (panic "this iterator cannot be searched from the back (it is not double-ended, or does not know its length)"))
    (let ((i (funcall len)))
      (loop (let ((x (funcall back)))
              (when (eq x '%done) (return :none))
              (decf i)
              (when (funcall pred x) (return (some i))))))))

(defun iter-rfind (it pred)
  "DoubleEndedIterator::rfind"
  (let ((back (iter-back (as-iter it))))
    (unless back (panic "this iterator cannot be taken from the back (it is not double-ended)"))
    (loop (let ((x (funcall back)))
            (when (eq x '%done) (return :none))
            (when (funcall pred x) (return (some x)))))))

(defun iter-nth-back (it n)
  "DoubleEndedIterator::nth_back"
  (let ((back (iter-back (as-iter it))))
    (unless back (panic "this iterator cannot be taken from the back (it is not double-ended)"))
    (loop repeat n
          do (when (eq (funcall back) '%done) (return-from iter-nth-back :none)))
    (let ((x (funcall back))) (if (eq x '%done) :none (some x)))))

(defun iter-rfold (it init f)
  "DoubleEndedIterator::rfold"
  (let ((back (iter-back (as-iter it))) (acc init))
    (unless back (panic "this iterator cannot be taken from the back (it is not double-ended)"))
    (loop (let ((x (funcall back)))
            (when (eq x '%done) (return acc))
            (setf acc (funcall f acc x))))))

(defun iter-exact-len (it)
  "ExactSizeIterator::len"
  (let ((len (iter-len (as-iter it))))
    (unless len (panic "this iterator does not know how many items are left (it is not exact-size)"))
    (funcall len)))

(defun iter-find-map (it f)
  (do-iter (x it)
    (let ((y (funcall f x)))
      (when (some-p y) (return-from iter-find-map y))))
  :none)

(defun iter-reduce (it f)
  (let ((acc '%done))
    (do-iter (x it) (setf acc (if (eq acc '%done) x (funcall f acc x))))
    (if (eq acc '%done) :none (some acc))))

(defun iter-scan (it init f by-locative)
  "scan(): F gets `&mut state` -- the state itself when it is a heap object,
a locative otherwise -- and the item; the iterator ends when F gives None."
  (let* ((it (as-iter it)) (next (iter-next it)) (state init) (done nil)
         (place (if by-locative (locative state) state)))
    (at-most (forward-only (lambda ()
                             (if done
                                 '%done
                                 (let ((x (funcall next)))
                                   (if (eq x '%done)
                                       x
                                       (let ((y (funcall f place x)))
                                         (cond ((some-p y) (some-value y))
                                               (t (setf done t) '%done))))))))
             it)))

(defun iter-map-while (it f)
  (let* ((it (as-iter it)) (next (iter-next it)) (done nil))
    (at-most (forward-only (lambda ()
                             (if done
                                 '%done
                                 (let ((x (funcall next)))
                                   (if (eq x '%done)
                                       x
                                       (let ((y (funcall f x)))
                                         (cond ((some-p y) (some-value y))
                                               (t (setf done t) '%done))))))))
             it)))

(defun iter-flatten (it)
  "Each item is itself something to iterate over: an iterator, a Vec, an
Option (zero or one item) or a Result."
  (let* ((it (as-iter it)) (next (iter-next it)) (back (iter-back it))
         ;; what is being gone through at the front, and what at the back
         (front nil) (inner nil) (rear nil))
    (declare (type (or null function) inner))
    (hinting
     (make-iter
      (lambda ()
        (loop
          (when inner
            (let ((y (funcall inner)))
              (unless (eq y '%done) (return y))
              (setf inner nil front nil)))
          (let ((x (funcall next)))
            (when (eq x '%done)
              (return (if rear (funcall (iter-next rear)) x)))
            (setf front (as-iter x) inner (iter-next front)))))
      (and back
           (flet ((from-back (it)
                    (funcall (the function
                                  (or (iter-back it)
                                      (panic "this iterator cannot be taken from the back (it is not double-ended)"))))))
             (lambda ()
               (loop
                 (when rear
                   (let ((y (from-back rear)))
                     (unless (eq y '%done) (return y))
                     (setf rear nil)))
                 (let ((x (funcall (the function back))))
                   (when (eq x '%done)
                     (return (if front (from-back front) x)))
                   (setf rear (as-iter x))))))))
     (lambda ()
       (flet ((left (part) (if part (size-hint part) (values 0 0))))
         (multiple-value-bind (least-front most-front) (left front)
           (multiple-value-bind (least-rear most-rear) (left rear)
             (values (+ least-front least-rear)
                     (and most-front most-rear (eql (nth-value 1 (size-hint it)) 0)
                          (+ most-front most-rear))))))))))

(defun iter-cycle (it)
  (let* ((it (as-iter it)) (next (iter-next it)) (seen '()) (replay '()) (first t))
    (hinting (forward-only
     (lambda ()
       (block cycle
         (when first
           (let ((x (funcall next)))
             (unless (eq x '%done)
               (push x seen)
               (return-from cycle x))
             (setf first nil seen (nreverse seen))))
         (when (null seen) (return-from cycle '%done))
         (when (null replay) (setf replay seen))
         (pop replay))))
             (lambda ()
               (multiple-value-bind (least most) (if first (size-hint it) (values 0 0))
                 (cond ((or seen (plusp least)) (values +no-end+ nil))
                       ((eql most 0) (values 0 0))
                       (t (values 0 nil))))))))

(defun iter-partition (it pred &optional (start #'make-vec) (put #'vector-push-onto))
  "partition(): the items of IT that PRED holds of, and the others. Each of the
two is what START makes, and PUT puts an item into one: a Vec, without them."
  (declare (type function pred start put))
  (let ((yes (funcall start)) (no (funcall start)))
    (do-iter (x it) (funcall put (if (funcall pred x) yes no) x))
    (vector yes no)))

(defun iter-unzip (it &optional start put start-second put-second)
  "unzip(): the first of each pair that IT gives, and the second of each.
START and PUT are for the firsts what ITER-PARTITION's are, and the other two
for the seconds; NIL for a Vec."
  (let* ((put (or put #'vector-push-onto))
         (put-second (or put-second #'vector-push-onto))
         (firsts (funcall (the function (or start #'make-vec))))
         (seconds (funcall (the function (or start-second #'make-vec)))))
    (declare (type function put put-second))
    (do-iter (x it)
      (funcall put firsts (svref x 0))
      (funcall put-second seconds (svref x 1)))
    (vector firsts seconds)))

(defun iter-peekable (it)
  "An iterator that can look at its next item without taking it."
  (let ((it (as-iter it)))
    (if (iter-peek it)
        it
        (let* ((next (iter-next it)) (back (iter-back it)) (len (iter-len it)) (buffer '%empty)
               (peekable (make-iter (lambda ()
                                      (case buffer
                                        (%empty (funcall next))
                                        (%done (setf buffer '%empty) '%done)
                                        (t (prog1 buffer (setf buffer '%empty)))))
                                    ;; (what was looked at is the last to go)
                                    (and back
                                         (lambda ()
                                           (if (eq buffer '%done)
                                               buffer
                                               (let ((x (funcall (the function back))))
                                                 (if (and (eq x '%done) (not (eq buffer '%empty)))
                                                     (prog1 buffer (setf buffer '%empty))
                                                     x)))))
                                    (and len
                                         (lambda ()
                                           (case buffer
                                             (%empty (funcall (the function len)))
                                             (%done 0)
                                             (t (1+ (funcall (the function len))))))))))
          (setf (iter-hint peekable)
                (lambda ()
                  (case buffer
                    (%empty (size-hint it))
                    (%done (values 0 0))
                    (t (multiple-value-bind (least most) (size-hint it)
                         (values (min +no-end+ (1+ least)) (and most (1+ most))))))))
          (setf (iter-peek peekable)
                ;; (with a value, that is what the next one is from now on)
                (lambda (&optional (value nil value-p))
                  (cond (value-p (setf buffer value))
                        (t (when (eq buffer '%empty) (setf buffer (funcall next)))
                           buffer))))
          peekable))))

(defun iter-peek-opt (it)
  (let ((peek (iter-peek it)))
    (unless peek (panic "`.peek()` needs an iterator made by `.peekable()`"))
    (let ((x (funcall (the function peek))))
      (if (eq x '%done) :none (some x)))))

(defun iter-peek-mut (it heap)
  "`peek_mut`: a `&mut` to the next item of IT, which with HEAP is the item itself."
  (let ((next (iter-peek-opt it)))
    (if (or heap (eq next :none))
        next
        (let ((peek (iter-peek it)))
          (declare (type function peek))
          (some (make-loc (lambda () (funcall peek)) (lambda (value) (funcall peek value))))))))

(defun option-as-slice (option)
  (if (some-p option) (vector (some-value option)) (vector)))

(defun iter-extreme (it better)
  (let ((best '%done))
    (do-iter (x it)
      (when (or (eq best '%done) (funcall better x best)) (setf best x)))
    (if (eq best '%done) :none (some best))))

(defun iter-min (it) (iter-extreme it #'rust-less))
(defun iter-max (it) (iter-extreme it (lambda (a b) (not (rust-less a b)))))

(defun iter-min-by-key (it key &optional compare)
  "min_by_key: the first of the items whose key is the least, the keys being
put in order by COMPARE (see ORDERING-BY)."
  (declare (type function key))
  (let ((less (less-by compare)))
    (declare (type function less))
    (iter-extreme it (lambda (a b) (funcall less (funcall key a) (funcall key b))))))
(defun iter-max-by-key (it key &optional compare)
  "max_by_key: the last of the items whose key is the greatest."
  (declare (type function key))
  (let ((less (less-by compare)))
    (declare (type function less))
    (iter-extreme it (lambda (a b) (not (funcall less (funcall key a) (funcall key b)))))))

;;; std::cmp::Ordering is one of the keywords :LESS, :EQUAL and :GREATER.

(deftype ordering () '(member :less :equal :greater))

(defun ordering-of (sign)
  (cond ((minusp sign) :less) ((plusp sign) :greater) (t :equal)))

(defun ordering-reverse (o)
  (ecase o (:less :greater) (:equal :equal) (:greater :less)))

;;; The order of two values of a type that has an order of its own is a
;;; function of that type, and the compiler, which knows the type, hands it
;;; to whatever of the runtime puts such values in order (docs/adr/0022). It
;;; is called COMPARE there: a function of two values that gives :LESS, :EQUAL
;;; or :GREATER; or NIL, where the two have no order, as a float that is no
;;; number has none. Where COMPARE is left out, or is NIL, the values are
;;; compared as RUST-COMPARE has them, going by what they are.

(declaim (inline ordering-by))
(defun ordering-by (compare a b)
  "The order of A and B: by COMPARE, or as RUST-COMPARE has it."
  (if compare
      (funcall (the function compare) a b)
      (ordering-of (rust-compare a b))))

(defun less-by (compare)
  "A function that says whether the first of two values comes before the
second: by COMPARE, or as RUST-LESS has it."
  (if compare
      (lambda (a b) (eq (funcall (the function compare) a b) :less))
      #'rust-less))

(defun known-ordering (option)
  "The Ordering that OPTION holds, which a `partial_cmp` gave; NIL for None."
  (and (some-p option) (some-value option)))

(defun float-ordering (a b)
  "`partial_cmp` of two floats: NIL where either is no number."
  (cond ((or (sb-ext:float-nan-p a) (sb-ext:float-nan-p b)) nil)
        ((< a b) :less)
        ((> a b) :greater)
        (t :equal)))

(defmacro ordering-chain (&rest orderings)
  "The first of the forms ORDERINGS whose value is not :EQUAL, each being
worked out only if those before it gave :EQUAL; and :EQUAL where they all
do. This is the order of two tuples, and of two structs field by field."
  (cond ((null orderings) :equal)
        ((null (rest orderings)) (first orderings))
        (t (let ((order (gensym "ORDER")))
             `(let ((,order ,(first orderings)))
                (if (eq ,order :equal)
                    (ordering-chain ,@(rest orderings))
                    ,order))))))

(defun partial-ordering (a b)
  "partial_cmp(): None when a NaN is involved."
  (if (or (and (floatp a) (sb-ext:float-nan-p a)) (and (floatp b) (sb-ext:float-nan-p b)))
      :none
      (some (ordering-of (rust-compare a b)))))

(defun float-total-key (x)
  (multiple-value-bind (bits width)
      (if (typep x 'double-float)
          (values (sb-kernel:double-float-bits x) 63)
          (values (sb-kernel:single-float-bits x) 31))
    (if (minusp bits) (- -1 (ldb (byte width 0) bits)) bits)))

(defun float-total-cmp (a b)
  "f64::total_cmp(): -NaN < -inf < ... < -0.0 < 0.0 < ... < inf < NaN."
  (ordering-of (- (float-total-key a) (float-total-key b))))

(defun iter-min-by (it compare)
  (iter-extreme it (lambda (a b) (eq (funcall compare a b) :less))))
(defun iter-max-by (it compare)
  (iter-extreme it (lambda (a b) (not (eq (funcall compare a b) :less)))))

(defmacro do-iter-pairs ((a b) (iter-a iter-b) &key a-done b-done both-done body)
  "Step two iterators together: A and B are the next item of each, from behind
a `&mut` if need be. BODY is run for each pair; when one runs out, A-DONE,
B-DONE or BOTH-DONE is what the loop gives."
  (let ((next-a (gensym "NEXT")) (next-b (gensym "NEXT")))
    `(let ((,next-a (iter-next (as-iter ,iter-a)))
           (,next-b (iter-next (as-iter ,iter-b))))
       (declare (type function ,next-a ,next-b))
       (loop
         (let ((,a (funcall ,next-a)) (,b (funcall ,next-b)))
           (cond ((eq ,a '%done) (return (if (eq ,b '%done) ,both-done ,a-done)))
                 ((eq ,b '%done) (return ,b-done))
                 (t (let ((,a (if (loc-p ,a) (loc-value ,a) ,a))
                          (,b (if (loc-p ,b) (loc-value ,b) ,b)))
                      ,body))))))))

(defun iter-equal (a b &optional (test #'rust-equal))
  "Iterator::eq: the same number of items, each equal by TEST to the one it
meets."
  (declare (type function test))
  (do-iter-pairs (x y) (a b)
    :both-done t :a-done nil :b-done nil
    :body (unless (funcall test x y) (return nil))))

(defun iter-cmp (a b &optional compare)
  "Iterator::cmp: by the first two items that differ, or else by which runs
out first. COMPARE puts two items in order (see ORDERING-BY)."
  (do-iter-pairs (x y) (a b)
    :both-done :equal :a-done :less :b-done :greater
    :body (let ((o (ordering-by compare x y)))
            (unless (eq o :equal) (return o)))))

(defun iter-partial-cmp (a b &optional compare)
  "Iterator::partial_cmp: the same, and None where two items cannot be put
in order."
  (do-iter-pairs (x y) (a b)
    :both-done (some :equal) :a-done (some :less) :b-done (some :greater)
    :body (let ((o (if compare
                       (funcall (the function compare) x y)
                       (known-ordering (partial-ordering x y)))))
            (unless (eq o :equal) (return (option-of o))))))

(defun iter-last (it)
  (let ((last '%done))
    (do-iter (x it) (setf last x))
    (if (eq last '%done) :none (some last))))

(defun iter-nth (it n)
  (let ((i 0))
    (do-iter (x it)
      (when (= i n) (return-from iter-nth (some x)))
      (incf i))
    :none))

(defun vec-extend (v items)
  (do-iter (x items) (vector-push-extend x v))
  nil)

;;; ------------------------------------------------------------------
;;; Structural operations on Rust values, dispatching on the Lisp object.

(defvar *slot-names* (make-hash-table :test 'eq :synchronized t :weakness :key))

(defun struct-slot-names (object)
  (let ((layout (sb-kernel:layout-of object)))
    (or (gethash layout *slot-names*)
        (setf (gethash layout *slot-names*)
              (mapcar #'sb-mop:slot-definition-name (sb-mop:class-slots (class-of object)))))))

(defun map-struct (object fn)
  "A copy of the struct OBJECT with FN applied to every heap-allocated slot value."
  (let ((copy (copy-structure object)))
    (dolist (name (struct-slot-names object) copy)
      (let ((v (slot-value object name)))
        (when (or (vectorp v) (typep v 'structure-object))
          (setf (slot-value copy name) (funcall fn v)))))))

(defun copy-struct-p (x)
  "Is the struct X a value of a struct or enum that is `Copy`?"
  (let* ((type (type-of x))
         (adt (or (get type 'adt) (get type 'variant-of))))
    (and adt (adt-copy-p adt) t)))

(declaim (inline copy-row copy-option copy-result))
(defun copy-row (x)
  "A copy of the array or tuple X, in which nothing has to be copied."
  (cond ((simple-vector-p x) (copy-seq x))
        ((vectorp x) (coerce x 'simple-vector)) ; (a part of a row: see ARRAY-PART)
        (t x)))

(defun copy-row-by (copier x)
  "A copy of the array X, of what COPIER makes of each thing in it."
  (if (vectorp x) (map 'simple-vector copier x) x))

(defun copy-option (x)
  (if (some-p x) (some (some-value x)) x))

(defun copy-result (x)
  (if (ok-p x) (ok (ok-value x)) (err (err-value x))))

(defun copy-value (x)
  "What a Rust copy (of a `Copy` type) does: duplicate the value, not the
pointer. This one goes by the value, where its type does not say how: see
COPY-FORM. A struct in it that is not of a `Copy` type is there by reference --
`Option<&Rc<T>>`, `(&Cell<u8>, u8)` -- and a reference is copied by pointing
at the same thing."
  (typecase x
    (simple-vector (map 'simple-vector #'copy-value x))
    ((or loc iter stream hash-table pointer) x)
    ((or some ok err) (map-struct x #'copy-value))
    (structure-object
     (let ((copier (impl-of x :copy)))
       (cond (copier (funcall copier x))
             ((copy-struct-p x) (map-struct x #'copy-value))
             (t x))))
    (t x)))

(defun clone-value (x)
  "#[derive(Clone)] for everything; an `impl Clone` of yours where there is one."
  (typecase x
    (string (to-string x))
    (simple-vector (map 'simple-vector #'clone-value x))
    (vector (if (array-has-fill-pointer-p x)
                (let ((v (make-vec (length x))))
                  (loop for e across x do (vector-push-extend (clone-value e) v))
                  v)
                (map 'simple-vector #'clone-value x))) ; (see ARRAY-PART)
    ((or loc stream pointer) x)
    (iter (clone-iter x))
    (function (clone-closure x))        ; see rt-rc.lisp
    (hash-table (clone-hash-table x))   ; a HashMap or a HashSet: see rt-hash.lisp
    (structure-object
     (let ((own (impl-of x :clone)))
       (cond (own (funcall own x))
             ;; (the clone of a `Copy` struct is a copy: what it refers to is not cloned)
             ((copy-struct-p x) (copy-value x))
             (t (clone-struct x)))))
    (t x)))

(defun clone-struct (x)
  "A struct like X, with a clone of each field: what `#[derive(Clone)]` is,
for a struct that has no `clone` of its own to call. Only Lisp comes here,
with a struct that derives no `Clone`, or one of the library's. A field that
CLONE-VALUE would get wrong is cloned as the struct's CLONE-PLAN says
\(gen-clone.lisp): a reference is cloned by referring to the same thing."
  (let ((plan (get (type-of x) 'clone-plan)))
    (if (null plan)
        (map-struct x #'clone-value)
        (let ((copy (copy-structure x)))
          (dolist (name (struct-slot-names x) copy)
            (let ((value (slot-value x name))
                  (entry (assoc name plan)))
              (cond (entry (setf (slot-value copy name) (clone-as value (cdr entry))))
                    ((or (vectorp value) (typep value 'structure-object))
                     (setf (slot-value copy name) (clone-value value))))))))))

(declaim (inline loc-free))
(defun loc-free (x)
  "X, or what is at the place that X is a `&mut` to."
  (if (loc-p x) (loc-value x) x))

(defun of-one-type-p (a b)
  "Is B a value of the struct or the enum that A is a value of, A being a
struct that was compiled from Rust? A variant that has no fields is a
keyword, which may be a variant of several enums."
  (let ((type (type-of a)))
    (if (typep b 'structure-object)
        (let ((other (type-of b)))
          (or (eq type other)
              (let ((adt (get type 'variant-of)))
                (and adt (eq adt (get other 'variant-of))))))
        (and (keywordp b)
             (let ((adt (get type 'variant-of)))
               (and adt (member (adt-sym adt) (get b 'rust-enums)) t))))))

(defun rust-equal (a b)
  "`==` of two values, going by what they are: for Lisp to call, and for
whatever of the library holds only what the library has (docs/adr/0022). A
struct is asked for the `==` of its type, which an `impl PartialEq` of the
program's or a `#[derive(PartialEq)]` wrote; a variant without fields is a
keyword, which is equal to itself and to nothing else."
  (typecase a
    (number (and (numberp b) (= a b)))
    (character (and (characterp b) (char= a b)))
    (string (and (stringp b) (string= a b)))
    (vector (and (vectorp b) (= (length a) (length b)) (every #'rust-equal a b)))
    (loc (rust-equal (loc-value a) (if (loc-p b) (loc-value b) b)))
    (hash-table (and (hash-table-p b) (hash-tables-equal a b)))
    (pointer (and (pointer-p b) (pointer-same-p a b)))
    (structure-object
     (let ((own (impl-of a :eq)))
       (cond ((null own)
              (and (eq (type-of a) (type-of b))
                   (every (lambda (name) (rust-equal (slot-value a name) (slot-value b name)))
                          (struct-slot-names a))))
             ;; (a function of a program's type is written for two of that type)
             ((typep a 'rust-object) (and (of-one-type-p a b) (funcall own a b) t))
             (t (and (funcall own a b) t)))))
    (t (eq a b))))

;;; `==` of what holds values of a type that has an `==` of its own. TEST is
;;; that: the compiler knows the type, and hands the function over
;;; (docs/adr/0022). Left out, it is RUST-EQUAL.

(defun seq-equal (a b &optional (test #'rust-equal))
  "`==` of two rows: as many elements, and each equal by TEST to the one at
its place in the other."
  (and (= (length a) (length b))
       (every test a b)))

(defun option-equal (a b &optional (test #'rust-equal))
  "`==` of two Options."
  (if (some-p a)
      (and (some-p b) (funcall test (some-value a) (some-value b)) t)
      (not (some-p b))))

(defun result-equal (a b &optional (ok-test #'rust-equal) (err-test #'rust-equal))
  "`==` of two Results."
  (if (ok-p a)
      (and (ok-p b) (funcall ok-test (ok-value a) (ok-value b)) t)
      (and (err-p b) (funcall err-test (err-value a) (err-value b)) t)))

;;; And the order of what holds such values: COMPARE is the order of two of
;;; them (see ORDERING-BY), and each of these gives what COMPARE gives.

(defun seq-compare (a b &optional compare)
  "The order of two rows: that of the first two elements, at one place in
both, that are not equal; and where there are none, the shorter is first."
  (let ((mine (length a)) (theirs (length b)))
    (dotimes (i (min mine theirs)
                (cond ((< mine theirs) :less) ((> mine theirs) :greater) (t :equal)))
      (let ((o (ordering-by compare (aref a i) (aref b i))))
        (unless (eq o :equal) (return o))))))

(defun option-compare (a b &optional compare)
  "The order of two Options: None is before every Some."
  (cond ((some-p a)
         (if (some-p b) (ordering-by compare (some-value a) (some-value b)) :greater))
        ((some-p b) :less)
        (t :equal)))

(defun result-compare (a b &optional ok-compare err-compare)
  "The order of two Results: every Ok is before every Err."
  (cond ((ok-p a)
         (if (ok-p b) (ordering-by ok-compare (ok-value a) (ok-value b)) :less))
        ((ok-p b) :greater)
        (t (ordering-by err-compare (err-value a) (err-value b)))))

;;; The variants of an enum are ordered as they were declared. A variant with
;;; fields is a struct that knows its enum; a unit variant is a bare keyword,
;;; which only knows the enums that have a variant by that name.

(defun enums-of (x)
  (cond ((keywordp x) (get x 'rust-enums))
        ((typep x 'structure-object)
         (let ((adt (get (type-of x) 'variant-of)))
           (and adt (list (adt-sym adt)))))))

(defun common-enum (a b)
  "The enum both A and B are variants of, if there is one."
  (let* ((theirs (enums-of b))
         (sym (find-if (lambda (sym) (member sym theirs)) (enums-of a))))
    (and sym (find-adt sym))))

(defun variant-rank (x adt)
  "Where the variant that X is comes among those of the enum ADT: by its
discriminant, which is its place among them unless the enum gives numbers."
  (let ((at (position-if (lambda (v)
                           (if (variant-keyword v)
                               (eq x (variant-keyword v))
                               (typep x (variant-sym v))))
                         (adt-variants adt))))
    (cond ((null at) 0)
          ((variant-disc (nth at (adt-variants adt))))
          (t at))))

(defun compare-fields (a b)
  (dolist (name (struct-slot-names a) 0)
    (let ((c (rust-compare (slot-value a name) (slot-value b name))))
      (unless (zerop c) (return c)))))

(defun ordering-sign (ordering)
  (ecase ordering (:less -1) (:equal 0) (:greater 1)))

(defun rust-compare (a b)
  "-1, 0 or 1: the order of two values, going by what they are: for Lisp to
call, and for whatever of the library holds only what the library has
\(docs/adr/0022). A struct is asked for the order of its type, which an
`impl Ord` or an `impl PartialOrd` of the program's, or a derive, wrote. A
variant without fields is a keyword, and is ranked in the first enum that
has both keywords: the compiler, which knows the enum, does not ask here."
  (typecase a
    (real (macrolet ((side (a b) `(cond ((< ,a ,b) -1) ((> ,a ,b) 1) (t 0))))
            ;; most of what is compared is integers that fit a word, and those
            ;; the machine compares
            (if (and (typep a 'fixnum) (typep b 'fixnum))
                (side (the fixnum a) (the fixnum b))
                (side a b))))
    (character (cond ((char< a b) -1) ((char> a b) 1) (t 0)))
    (string (cond ((string< a b) -1) ((string> a b) 1) (t 0)))
    (vector (loop for i from 0 below (min (length a) (length b))
                  do (let ((c (rust-compare (aref a i) (aref b i))))
                       (unless (zerop c) (return c)))
                  finally (return (rust-compare (length a) (length b)))))
    (null (if (null b) 0 -1))
    ((eql t) (if (eq b t) 0 1))
    (keyword (cond ((eq a b) 0)
                   (t (let ((adt (common-enum a b)))
                        (cond (adt (if (< (variant-rank a adt) (variant-rank b adt)) -1 1))
                              ((eq a :none) -1)
                              (t 1))))))
    (loc (rust-compare (loc-value a) (if (loc-p b) (loc-value b) b)))
    ;; every Ok is before every Err, as RESULT-COMPARE has it for the
    ;; compiler: the two are structs of two types, which the rule for a
    ;; struct below would call equal
    (ok (cond ((ok-p b) (rust-compare (ok-value a) (ok-value b)))
              ((err-p b) -1)
              (t 0)))
    (err (cond ((err-p b) (rust-compare (err-value a) (err-value b)))
               ((ok-p b) 1)
               (t 0)))
    (pointer (if (pointer-p b) (pointer-compare a b) 0))
    (structure-object
     ;; (a function of a program's type is written for two of that type)
     (let* ((asked (or (not (typep a 'rust-object)) (of-one-type-p a b)))
            (cmp (and asked (impl-of a :cmp)))
            (partial (and asked (not cmp) (impl-of a :partial-cmp))))
       (cond (cmp (ordering-sign (funcall cmp a b)))
             (partial (let ((o (funcall partial a b)))
                        (if (some-p o) (ordering-sign (some-value o)) 0)))
             ((eq (type-of a) (type-of b)) (compare-fields a b))
             (t (let ((adt (common-enum a b)))
                  (cond (adt (if (< (variant-rank a adt) (variant-rank b adt)) -1 1))
                        ((keywordp b) 1)
                        (t 0)))))))
    (t 0)))

(defun enum-compare (sym a b)
  "A and B are values of the enum named SYM: -1, 0 or 1 under #[derive(PartialOrd)]."
  (let* ((adt (find-adt sym))
         (ra (variant-rank a adt))
         (rb (variant-rank b adt)))
    (cond ((< ra rb) -1)
          ((> ra rb) 1)
          ((keywordp a) 0)
          (t (compare-fields a b)))))

(defun ordering-test (op ordering)
  "For `a < b` on a type with its own `partial_cmp`, whose result ORDERING is."
  (and (some-p ordering)
       (let ((o (some-value ordering)))
         (ecase op
           (:lt (eq o :less))
           (:gt (eq o :greater))
           (:le (not (eq o :greater)))
           (:ge (not (eq o :less)))))))

(defun rust-less (a b) (minusp (rust-compare a b)))

(defun assign-into (target source)
  "`*r = value` where r is a reference to a heap object: overwrite it in place."
  (etypecase target
    (string (setf (fill-pointer target) 0) (push-str target source))
    (simple-vector (replace target source))
    (vector
     (cond ((array-has-fill-pointer-p target)
            (setf (fill-pointer target) 0)
            (loop for x across source do (vector-push-extend x target)))
           (t (replace target source)))) ; (see ARRAY-PART)
    ;; a File is the stream that Lisp made, and one stream cannot become another
    (stream (error "A File cannot be replaced through a `&mut` to it: assign to the variable ~
                    that holds it instead."))
    (hash-table (assign-hash-table target source))
    (structure-object
     (dolist (name (struct-slot-names target))
       (setf (slot-value target name) (slot-value source name)))))
  nil)

(defun unfilled (type &optional length)
  "A struct of the TYPE with nothing in it yet, or a row of LENGTH things: a
static that something points at before it has its value, which ASSIGN-INTO then
gives it."
  (if length
      (make-array length)
      (allocate-instance (find-class type))))

(defun moved-out (object)
  "A new heap object that holds what OBJECT holds. `mem::replace(&mut x, y)`
gives back what `x` held, and `x` goes on being the object it was: so what is
given back is this. Nothing in it is cloned."
  (typecase object
    (string (to-string object))
    (simple-vector (copy-seq object))
    (vector (if (array-has-fill-pointer-p object)
                (let ((v (make-vec (length object))))
                  (loop for item across object do (vector-push-extend item v))
                  v)
                (copy-row object)))     ; (see ARRAY-PART)
    (hash-table (let ((table (make-table-like object)))
                  (assign-hash-table table object)
                  table))
    ((or stream loc pointer) object)
    (structure-object (copy-structure object))
    (t object)))

(defun swap-values (a b)
  "std::mem::swap on two `&mut`s."
  (cond ((loc-p a) (let ((tmp (loc-value a)))
                     (setf (loc-value a) (loc-value b) (loc-value b) tmp)))
        (t (let ((tmp (moved-out a)))
             (assign-into a b)
             (assign-into b tmp))))
  nil)

;;; ------------------------------------------------------------------
;;; Assertions

(defun assert-failed (message &optional payload)
  "An `assert!` that failed. PAYLOAD is as RUST-PANIC has it."
  (restart-case (error 'rust-panic :message message :payload payload)
    (continue () :report "Ignore the failed assertion and carry on." nil)))

(defun assert-eq-failed (kind left right &optional message)
  (assert-failed (format nil "assertion `left ~A right` failed~@[: ~A~]~%  left: ~A~% right: ~A"
                         kind message left right)))

(defun match-failed ()
  (panic "no arm of this `match` (or pattern) matched the value"))

(defun lisp-value (value type type-name)
  "Check a value coming back from Lisp against the type Rust was promised."
  (if (typep value type)
      value
      (flet ((report (s) (format s "Supply a value of type `~A` instead." type-name)))
        (supplied (restart-case
                      (error 'rust-panic
                             :message (format nil "Lisp returned ~S, but Rust was promised `~A`"
                                              value type-name))
                    (use-value (v)
                      :report report
                      :interactive read-value
                      v))
                  type #'report))))
