;;;; rt-values.lisp -- what is known at run time about each struct and enum,
;;;; iterators, structural clone/equality/ordering, and Debug formatting driven
;;;; by type descriptors.

(in-package :clrust)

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
  repr                                  ; the words of its #[repr(...)], if it has one
  ctor                                  ; internal positional constructor
  shape                                 ; for spotting redefinitions
  (methods (make-hash-table :test 'equal))   ; name -> FSIG
  (consts (make-hash-table :test 'equal))    ; name -> GVAR
  ;; `struct Pair<T>` is only ever a definition: each `Pair<i32>` is a struct
  ;; of its own, made from it. See generics.lisp.
  params                                ; a generic definition: its type parameters
  instance-of                           ; one made from a definition: (pair :i32), the
                                        ; definition's symbol and the type arguments
  view)                                 ; true while the type arguments are being inferred

(defstruct field name type accessor index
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

(defun type-impl (type key)
  "The implementation for KEY that the struct or enum named by the type
descriptor TYPE has of its own: see REGISTER-IMPL."
  (let ((adt (type-adt type)))
    (getf (get (if adt (adt-sym adt) (second type)) 'rust-impls) key)))

;;; A type's own implementations of the standard traits are on the same
;;; symbol; REGISTER-IMPL, in rt-format.lisp, puts them there.

(declaim (inline impl-of))
(defun impl-of (object key)
  "OBJECT's own implementation for KEY, when it is a Rust struct that has one."
  (getf (get (type-of object) 'rust-impls) key))

;;; ------------------------------------------------------------------
;;; Iterators: a pair of closures.  NEXT returns the next item or %DONE.

(defstruct (iter (:constructor make-iter (next &optional back)) (:copier nil))
  (next nil :type function)
  (back nil)
  (peek nil))                           ; set by .peekable()

(defmacro do-iter ((var iter-form) &body body)
  "Run BODY for each item of the Rust iterator. A NIL block surrounds the loop."
  (let ((next (gensym "NEXT")))
    `(let ((,next (iter-next (as-iter ,iter-form))))
       (declare (type function ,next))
       (loop (let ((,var (funcall ,next)))
               (when (eq ,var '%done) (return))
               ,@body)))))

(defun range-iter (lo hi)
  "lo..hi"
  (let ((i lo) (j hi))
    (make-iter (lambda () (if (< i j) (prog1 i (incf i)) '%done))
               (lambda () (if (< i j) (decf j) '%done)))))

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

(defun range-from-iter (lo)
  "lo.."
  (let ((i lo))
    (make-iter (lambda () (prog1 i (incf i))))))

(defun vec-iter (v)
  (let ((i 0) (j (length v)))
    (make-iter (lambda () (if (< i j) (prog1 (aref v i) (incf i)) '%done))
               (lambda () (if (< i j) (aref v (decf j)) '%done)))))

(defun vec-iter-mut (v)
  "Yields a locative for each element (for elements without identity, e.g. integers)."
  (let ((i 0) (j (length v)))
    (flet ((at (k) (locative (aref v k))))
      (make-iter (lambda () (if (< i j) (prog1 (at i) (incf i)) '%done))
                 (lambda () (if (< i j) (at (decf j)) '%done))))))

(defun list-iter (list)
  (make-iter (lambda () (if list (pop list) '%done))))

(defun user-iter (next object)
  "An `impl Iterator` of yours as one of ours: NEXT is its `next` method,
which returns an Option, and OBJECT the value that keeps its state."
  (declare (type function next))
  (make-iter (lambda ()
               (let ((item (funcall next object)))
                 (if (some-p item) (some-value item) '%done)))))

(defun iter-repeat (item &optional (how t))
  "std::iter::repeat: clones of ITEM for ever, each made as HOW says (see
CLONE-AS)."
  (flet ((another () (clone-as item how)))
    (make-iter #'another #'another)))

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
    (forward-only (lambda ()
                    (if (some-p ahead)
                        (let ((item (some-value ahead)))
                          (setf ahead (funcall next item))
                          item)
                        '%done)))))

(defun as-iter (x)
  (etypecase x
    (iter x)
    (vector (vec-iter x))
    (list (list-iter x))))

(defmacro define-adaptor (name (it &rest args) &body body)
  "BODY is evaluated with (PULL) fetching the next upstream item, forwards;
the same body, fetching from the other end, drives the reversed iterator."
  `(defun ,name (,it ,@args)
     (let ((,it (as-iter ,it)))
       (flet ((adapt (source)
                (declare (type function source))
                (flet ((pull () (funcall source)))
                  (declare (ignorable #'pull) (inline pull))
                  ,@body)))
         (make-iter (adapt (iter-next ,it))
                    (and (iter-back ,it) (adapt (iter-back ,it))))))))

(define-adaptor iter-map (it f)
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
  (lambda () (let ((x (pull))) (if (eq x '%done) x (clone-as x how)))))

(define-adaptor iter-inspect (it f)
  (lambda () (let ((x (pull))) (unless (eq x '%done) (funcall f x)) x)))

(defun forward-only (next) (make-iter next))

(defun str-char-indices (s)
  "char_indices(): each character with its byte offset."
  (let ((i 0) (offset 0) (n (length s)))
    (forward-only (lambda ()
                    (if (< i n)
                        (let ((c (char s i)))
                          (prog1 (vector offset c)
                            (incf offset (char-width c))
                            (incf i)))
                        '%done)))))

(defun iter-enumerate (it)
  (let ((next (iter-next (as-iter it))) (i -1))
    (forward-only (lambda () (let ((x (funcall next)))
                               (if (eq x '%done) x (vector (incf i) x)))))))

(defun iter-rev (it)
  (let ((it (as-iter it)))
    (unless (iter-back it) (panic "this iterator cannot be reversed (it is not double-ended)"))
    (make-iter (iter-back it) (iter-next it))))

(defun iter-zip (a b)
  (let ((na (iter-next (as-iter a))) (nb (iter-next (as-iter b))))
    (forward-only (lambda ()
                    (let ((x (funcall na)))
                      (if (eq x '%done)
                          x
                          (let ((y (funcall nb)))
                            (if (eq y '%done) y (vector x y)))))))))

(defun iter-chain (a b)
  (let ((na (iter-next (as-iter a))) (nb (iter-next (as-iter b))) (first t))
    (forward-only (lambda ()
                    (block chain
                      (when first
                        (let ((x (funcall na)))
                          (if (eq x '%done) (setf first nil) (return-from chain x))))
                      (funcall nb))))))

(defun iter-take (it n)
  (let ((next (iter-next (as-iter it))) (left n))
    (forward-only (lambda () (if (plusp left) (progn (decf left) (funcall next)) '%done)))))

(defun iter-skip (it n)
  (let ((next (iter-next (as-iter it))) (left n))
    (forward-only (lambda ()
                    (loop while (plusp left)
                          do (decf left)
                             (when (eq (funcall next) '%done) (setf left 0) (return)))
                    (funcall next)))))

(defun iter-step-by (it n)
  (when (zerop n) (panic "assertion failed: step != 0"))
  (let ((next (iter-next (as-iter it))) (first t))
    (forward-only (lambda ()
                    (if first
                        (progn (setf first nil) (funcall next))
                        (let ((x nil))
                          (dotimes (i n x)
                            (setf x (funcall next))
                            (when (eq x '%done) (return x)))))))))

(defun iter-take-while (it pred)
  (let ((next (iter-next (as-iter it))) (done nil))
    (forward-only (lambda ()
                    (if done
                        '%done
                        (let ((x (funcall next)))
                          (cond ((eq x '%done) x)
                                ((funcall pred x) x)
                                (t (setf done t) '%done))))))))

(defun iter-skip-while (it pred)
  (let ((next (iter-next (as-iter it))) (skipping t))
    (forward-only (lambda ()
                    (loop (let ((x (funcall next)))
                            (when (or (eq x '%done) (not skipping) (not (funcall pred x)))
                              (setf skipping nil)
                              (return x))))))))

;;; consumers

(defun iter-next-opt (it)
  (let ((x (funcall (iter-next it)))) (if (eq x '%done) :none (some x))))

(defun iter-next-back-opt (it)
  "DoubleEndedIterator::next_back"
  (unless (iter-back it) (panic "this iterator cannot be taken from the back (it is not double-ended)"))
  (let ((x (funcall (iter-back it)))) (if (eq x '%done) :none (some x))))

(defun iter-collect (it)
  (let ((v (make-vec)))
    (do-iter (x it) (vector-push-extend x v))
    v))

(defun iter-collect-string (it)
  (let ((s (new-string)))
    (do-iter (x it) (if (characterp x) (vector-push-extend x s) (push-str s x)))
    s))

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

(defun iter-sum (it zero &optional bits signed)
  (let ((sum zero))
    (do-iter (x it) (setf sum (+ sum (if (loc-p x) (loc-value x) x))))
    (if (and bits (/= sum (wrap-int sum bits signed)))
        (arith-overflow "add" sum bits signed)
        sum)))

(defun iter-product (it one &optional bits signed)
  (let ((product one))
    (do-iter (x it) (setf product (* product (if (loc-p x) (loc-value x) x))))
    (if (and bits (/= product (wrap-int product bits signed)))
        (arith-overflow "multiply" product bits signed)
        product)))

(defun iter-fold (it init f)
  (let ((acc init))
    (do-iter (x it) (setf acc (funcall f acc x)))
    acc))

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
  (let ((i 0) (found :none))
    (do-iter (x it)
      (when (funcall pred x) (setf found (some i)))
      (incf i))
    found))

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
  (let* ((next (iter-next (as-iter it))) (state init) (done nil)
         (place (if by-locative (locative state) state)))
    (forward-only (lambda ()
                    (if done
                        '%done
                        (let ((x (funcall next)))
                          (if (eq x '%done)
                              x
                              (let ((y (funcall f place x)))
                                (cond ((some-p y) (some-value y))
                                      (t (setf done t) '%done))))))))))

(defun iter-map-while (it f)
  (let ((next (iter-next (as-iter it))) (done nil))
    (forward-only (lambda ()
                    (if done
                        '%done
                        (let ((x (funcall next)))
                          (if (eq x '%done)
                              x
                              (let ((y (funcall f x)))
                                (cond ((some-p y) (some-value y))
                                      (t (setf done t) '%done))))))))))

(defun iter-flatten (it)
  "Each item is itself something to iterate over: an iterator, a Vec, an
Option (zero or one item) or a Result."
  (let ((next (iter-next (as-iter it))) (inner nil))
    (declare (type (or null function) inner))
    (forward-only
     (lambda ()
       (loop
         (when inner
           (let ((y (funcall inner)))
             (unless (eq y '%done) (return y))
             (setf inner nil)))
         (let ((x (funcall next)))
           (when (eq x '%done) (return x))
           (setf inner (iter-next (typecase x
                                    (some (list-iter (list (some-value x))))
                                    (ok (list-iter (list (ok-value x))))
                                    ((or err (eql :none)) (list-iter '()))
                                    (t (as-iter x)))))))))))

(defun iter-cycle (it)
  (let ((next (iter-next (as-iter it))) (seen '()) (replay '()) (first t))
    (forward-only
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
         (pop replay))))))

(defun iter-partition (it pred)
  (let ((yes (make-vec)) (no (make-vec)))
    (do-iter (x it) (vector-push-extend x (if (funcall pred x) yes no)))
    (vector yes no)))

(defun iter-unzip (it)
  (let ((firsts (make-vec)) (seconds (make-vec)))
    (do-iter (x it)
      (vector-push-extend (svref x 0) firsts)
      (vector-push-extend (svref x 1) seconds))
    (vector firsts seconds)))

(defun iter-peekable (it)
  "An iterator that can look at its next item without taking it."
  (let ((it (as-iter it)))
    (if (iter-peek it)
        it
        (let* ((next (iter-next it)) (buffer '%empty)
               (peekable (make-iter (lambda ()
                                      (case buffer
                                        (%empty (funcall next))
                                        (%done buffer)
                                        (t (prog1 buffer (setf buffer '%empty))))))))
          (setf (iter-peek peekable)
                (lambda ()
                  (when (eq buffer '%empty) (setf buffer (funcall next)))
                  buffer))
          peekable))))

(defun iter-peek-opt (it)
  (let ((peek (iter-peek it)))
    (unless peek (panic "`.peek()` needs an iterator made by `.peekable()`"))
    (let ((x (funcall (the function peek))))
      (if (eq x '%done) :none (some x)))))

(defun iter-extreme (it better)
  (let ((best '%done))
    (do-iter (x it)
      (when (or (eq best '%done) (funcall better x best)) (setf best x)))
    (if (eq best '%done) :none (some best))))

(defun iter-min (it) (iter-extreme it #'rust-less))
(defun iter-max (it) (iter-extreme it (lambda (a b) (not (rust-less a b)))))

(defun iter-min-by-key (it key)
  (iter-extreme it (lambda (a b) (rust-less (funcall key a) (funcall key b)))))
(defun iter-max-by-key (it key)
  (iter-extreme it (lambda (a b) (not (rust-less (funcall key a) (funcall key b))))))

;;; std::cmp::Ordering is one of the keywords :LESS, :EQUAL and :GREATER.

(deftype ordering () '(member :less :equal :greater))

(defun ordering-of (sign)
  (cond ((minusp sign) :less) ((plusp sign) :greater) (t :equal)))

(defun ordering-reverse (o)
  (ecase o (:less :greater) (:equal :equal) (:greater :less)))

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

(defun copy-value (x)
  "What a Rust copy (of a `Copy` type) does: duplicate the value, not the
pointer. A struct in it that is not of a `Copy` type is there by reference --
`Option<&Rc<T>>`, `(&Cell<u8>, u8)` -- and a reference is copied by pointing
at the same thing."
  (typecase x
    (simple-vector (map 'simple-vector #'copy-value x))
    ((or loc iter stream hash-table) x)
    ((or some ok err) (map-struct x #'copy-value))
    (structure-object (if (copy-struct-p x) (map-struct x #'copy-value) x))
    (t x)))

(defun clone-value (x)
  "#[derive(Clone)] for everything; an `impl Clone` of yours where there is one."
  (typecase x
    (string (to-string x))
    (simple-vector (map 'simple-vector #'clone-value x))
    (vector (let ((v (make-vec (length x))))
              (loop for e across x do (vector-push-extend (clone-value e) v))
              v))
    ((or loc iter stream) x)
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
  "#[derive(Clone)]: a struct like X, with a clone of each field. A field
that is a reference, or has one in it, is cloned as the struct's CLONE-PLAN
says (drops.lisp): a reference is cloned by referring to the same thing."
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

(defun rust-equal (a b)
  "#[derive(PartialEq)] for everything; an `impl PartialEq` of yours where there is one."
  (typecase a
    (number (and (numberp b) (= a b)))
    (character (and (characterp b) (char= a b)))
    (string (and (stringp b) (string= a b)))
    (vector (and (vectorp b) (= (length a) (length b)) (every #'rust-equal a b)))
    (loc (rust-equal (loc-value a) (if (loc-p b) (loc-value b) b)))
    (hash-table (and (hash-table-p b) (hash-tables-equal a b)))
    (structure-object
     (let ((own (impl-of a :eq)))
       (cond (own (and (funcall own a b) t))
             (t (and (eq (type-of a) (type-of b))
                     (every (lambda (name) (rust-equal (slot-value a name) (slot-value b name)))
                            (struct-slot-names a)))))))
    (t (eq a b))))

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
  (or (position-if (lambda (v)
                     (if (variant-keyword v)
                         (eq x (variant-keyword v))
                         (typep x (variant-sym v))))
                   (adt-variants adt))
      0))

(defun compare-fields (a b)
  (dolist (name (struct-slot-names a) 0)
    (let ((c (rust-compare (slot-value a name) (slot-value b name))))
      (unless (zerop c) (return c)))))

(defun ordering-sign (ordering)
  (ecase ordering (:less -1) (:equal 0) (:greater 1)))

(defun rust-compare (a b)
  "-1, 0 or 1: #[derive(PartialOrd)] for everything; an `impl Ord` or
`impl PartialOrd` of yours where there is one."
  (typecase a
    (real (cond ((< a b) -1) ((> a b) 1) (t 0)))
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
    (structure-object
     (let ((cmp (impl-of a :cmp)) (partial (impl-of a :partial-cmp)))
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
    (vector (setf (fill-pointer target) 0)
     (loop for x across source do (vector-push-extend x target)))
    ;; a File is the stream that Lisp made, and one stream cannot become another
    (stream (error "A File cannot be replaced through a `&mut` to it: assign to the variable ~
                    that holds it instead."))
    (hash-table (assign-hash-table target source))
    (structure-object
     (dolist (name (struct-slot-names target))
       (setf (slot-value target name) (slot-value source name)))))
  nil)

(defun moved-out (object)
  "A new heap object that holds what OBJECT holds. `mem::replace(&mut x, y)`
gives back what `x` held, and `x` goes on being the object it was: so what is
given back is this. Nothing in it is cloned."
  (typecase object
    (string (to-string object))
    (simple-vector (copy-seq object))
    (vector (let ((v (make-vec (length object))))
              (loop for item across object do (vector-push-extend item v))
              v))
    (hash-table (let ((table (make-table-like object)))
                  (assign-hash-table table object)
                  table))
    (stream object)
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

(defun assert-failed (message)
  (restart-case (error 'rust-panic :message message)
    (continue () :report "Ignore the failed assertion and carry on." nil)))

(defun assert-eq-failed (kind left right &optional message)
  (assert-failed (format nil "assertion `left ~A right` failed~@[: ~A~]~%  left: ~A~% right: ~A"
                         kind message left right)))

(defun match-failed ()
  (panic "no arm of this `match` (or pattern) matched the value"))

(defun lisp-value (value type type-name)
  "Check a value coming back from Lisp against the type Rust was promised."
  (loop
    (when (typep value type) (return value))
    (setf value
          (restart-case
              (error 'rust-panic
                     :message (format nil "Lisp returned ~S, but Rust was promised `~A`" value type-name))
            (use-value (v)
              :report (lambda (s) (format s "Supply a value of type `~A` instead." type-name))
              :interactive read-value
              v)))))
