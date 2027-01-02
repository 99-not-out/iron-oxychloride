;;;; rt-rc.lisp -- Rc, Arc and Weak at run time, and what it is to drop a value
;;;;
;;;; An `Rc<T>` is a cell: the value, and how many owners it has. Every clone
;;;; is that same cell with one more on its count, so EQ is `Rc::ptr_eq`.
;;;; A `Weak<T>` is a pointer to the cell that does not count as an owner.
;;;; An `Arc<T>` is the same cell. What makes it an Arc is that its owners may
;;;; be in different threads; so the counts are only ever changed in one step
;;;; that no other thread can get into the middle of. See COUNT-ADD.
;;;;
;;;; Lisp frees memory by itself, some time after the last reference is gone.
;;;; What Rust promises is more than that: a count that goes down, and a
;;;; `Drop::drop` that runs, at the moment an owner goes out of scope. So the
;;;; compiler says when that is (drops.lisp), and DROP-VALUE does it.

(in-package :clrust.runtime)

(defstruct (rc-cell (:constructor make-rc (value)) (:copier nil))
  value
  (strong 1 :type fixnum)               ; owners: Rc::strong_count
  (weak 0 :type fixnum))                ; Rc::weak_count

(defstruct (weak-ref (:constructor make-weak-ref (&optional cell)) (:copier nil))
  cell)                                 ; NIL for Weak::new(), which points at nothing

;;; A RefCell or a Cell: a value that can be changed through a `&`. A RefCell
;;; counts who has borrowed it meanwhile; nothing borrows what a Cell holds.
(defstruct (ref-cell (:constructor make-ref-cell (value)) (:copier nil))
  value
  (borrows 0 :type fixnum))             ; how many are reading it; -1 while one may write

;;; What `borrow()` and `borrow_mut()` give, a Ref or a RefMut: the borrow
;;; lasts until this is dropped.
(defstruct (cell-guard (:constructor make-cell-guard (cell)) (:copier nil))
  cell)

;;; A Mutex or an RwLock is a RefCell that waits: whoever asks for what is
;;; lent out is not turned away with a panic, but kept until it is given
;;; back. BORROWS means what it does in a RefCell, and the guards are used as
;;; a RefCell's are. See rt-sync.lisp.
(defstruct (lock-cell (:include ref-cell) (:constructor make-lock-cell (value)) (:copier nil))
  (monitor (sb-thread:make-mutex :name "lock") :read-only t) ; had while BORROWS is looked at
  (given-back (sb-thread:make-waitqueue) :read-only t)       ; where they wait who want it
  (owner nil)                           ; the thread that has it to write
  (late nil)                            ; that thread was on its way out with a panic already
  (poisoned nil))                       ; a thread panicked while it had it to write

;;; An error with something in it that goes back to whoever was refused: the
;;; guard of a poisoned Mutex, or what could not be sent. (DROP-AS, below,
;;; drops what is in one.)
(defstruct (held-error (:constructor nil) (:copier nil))
  value)

;;; A MutexGuard, or one of an RwLock's.
(defstruct (lock-guard (:include cell-guard) (:constructor make-lock-guard (cell)) (:copier nil)))

;;; What a guard that `Ref::map` made has borrowed: a part of what another
;;; guard has. It is a cell of its own with the part in it, so that the guard
;;; is like any other; and when nobody has it any more, JOINT, (guard . how
;;; many parts were made of what that has), is told. A part that is lent to be
;;; written is put back where it came from then, LENT being the `&mut` to it:
;;; nobody can have looked at it there meanwhile.
(defstruct (part-cell (:include ref-cell) (:constructor make-part-cell (value borrows joint &optional lent))
                      (:copier nil))
  (joint nil :type cons :read-only t)
  (lent nil :read-only t))

;;; What the guard of BinaryHeap::peek_mut has borrowed: the greatest, which
;;; has a cell of its own while it is lent, and goes back into HEAP, where it
;;; belongs then, when it is given back.
(defstruct (top-cell (:include ref-cell) (:constructor make-top-cell (value borrows heap compare))
                     (:copier nil))
  (heap nil :read-only t)
  (compare nil :read-only t))

(declaim (inline guard-value (setf guard-value)))
(defun guard-value (guard)
  "What GUARD, a Ref or a RefMut, has borrowed."
  (ref-cell-value (cell-guard-cell guard)))
(defun (setf guard-value) (value guard)
  (setf (ref-cell-value (cell-guard-cell guard)) value))

(defmacro count-add (place delta)
  "Add DELTA to the count in PLACE, a slot of an RC-CELL, in one step: another
thread that changes it meanwhile has its change kept, and this one is made
again. => the new count"
  (let ((old (gensym "OLD")) (new (gensym "NEW")))
    `(loop
       (let* ((,old ,place)
              (,new (+ ,old ,delta)))
         (when (eq (sb-ext:cas ,place ,old ,new) ,old)
           (return ,new))))))

;;; A Cow<B>
;;;
;;; An enum of Rust's, and one that a program matches; but what it holds is
;;; looked at through it, as through an Rc. So its two variants are the same
;;; two structs whatever it is a Cow of (`#[records]`, in
;;; src/library/std/borrow.rs), and what looks through one need not ask which
;;; of the two it is.

(defstruct (cow-record (:conc-name cow-) (:constructor nil) (:copier nil))
  value)
(defstruct (cow-borrowed (:include cow-record) (:constructor make-cow-borrowed (value))
                         (:conc-name cow-) (:copier nil)))
(defstruct (cow-owned (:include cow-record) (:constructor make-cow-owned (value))
                      (:conc-name cow-) (:copier nil)))

(declaim (inline key-pointee))
(defun key-pointee (key)
  "What KEY is behind all its Rcs and Cows. KEY is a key of a map or a set
whose keys are `Rc<T>` or `Cow<T>`, or what such a map is asked for a key
with, which may be a `&T`: an `Rc<T>` lends a T, and here the T is not an Rc."
  (loop (typecase key
          (rc-cell (setf key (rc-cell-value key)))
          (cow-record (setf key (cow-value key)))
          (t (return key)))))

(defun rc-clone (cell)
  "Rc::clone, and Arc::clone: one more owner of the same value."
  (count-add (rc-cell-strong cell) 1)
  cell)

;;; For Lisp code that is handed an Rc, with MAKE-RC and DROP-VALUE
(defun rc-value (rc)
  "What the `Rc` RC points to."
  (rc-cell-value rc))

(defun rc-strong-count (rc)
  "How many owners the `Rc` RC has: `Rc::strong_count`."
  (rc-cell-strong rc))

;;; A closure that took something by value which has to be dropped owns it.
;;; A Lisp function cannot be asked what it closed over, so such a closure is
;;; made with two more functions: one drops what the first holds, and one
;;; makes another like it, with clones of what it holds.

(sb-ext:defglobal **closure-drops** (make-hash-table :test 'eq :weakness :key :synchronized t)
  "Closure -> (the function that drops what it owns . the function that clones it).")

(defun owning-closure (function drop clone)
  "FUNCTION, a closure that owns what it captured: DROP lets go of that, and
CLONE returns a closure like it that owns clones of it."
  (setf (gethash function **closure-drops**) (cons drop clone))
  function)

(defun clone-closure (function)
  "`.clone()` of a closure. One that owns nothing is its own clone: see docs/known-gaps.md."
  (let ((entry (gethash function **closure-drops**)))
    (if entry
        (funcall (the function (cdr entry)))
        function)))

(defun owns-p (x)
  "Does X, a closure or something small that Rust would copy, own anything?"
  (typecase x
    (function (and (gethash x **closure-drops**) t))
    (simple-vector (cl:some #'owns-p x))
    (some (owns-p (some-value x)))
    (ok (owns-p (ok-value x)))
    (err (owns-p (err-value x)))
    (t nil)))

(defmacro take-if-owning (place &optional copy &environment env)
  "The value of PLACE, of a type that Rust copies: `fn(i32) -> i32`, say. A
closure may be there that owns something, which Rust would not copy but move:
then PLACE is left with nothing to drop. With COPY, what Rust copies is a heap
object here, and a copy of it is made."
  (multiple-value-bind (vars vals stores setter getter) (get-setf-expansion place env)
    (let ((value (gensym "VALUE")))
      `(let* (,@(mapcar #'list vars vals)
              (,value ,getter))
         (cond ((owns-p ,value)
                (let ((,(first stores) '%moved)) ,setter)
                ,value)
               (t ,(if copy `(copy-value ,value) value)))))))

;;; A reference to a value is that value: nothing in a Lisp object says
;;; whether the tuple that holds it owns it, or has only borrowed it. The type
;;; does. So the compiler says, wherever a value is dropped, what in a value of
;;; that type is owned (DROP-DESCRIPTOR, in drops.lisp), and DROP-AS follows
;;; that. A struct is described where it is defined, by its DROP-PLAN.

(defun drop-as (x how)
  "Drop X as the compiler said to. HOW is NIL (nothing in it is owned that
needs dropping), T (X knows: it is a struct, a trait object or a closure), or
  (:rc how)          an Rc, to a value that is dropped as HOW
  (:cow how)         a Cow, of a value that is dropped as HOW where it is owned
  :weak              a Weak
  (:seq how)         a Vec, an array or a slice of such
  (:tuple how ...)   a tuple, part by part
  (:option how)      (:result how how)
  (:map how how)     a HashMap, by key and by value; a HashSet has no values
  (:cell how)        a RefCell or a Cell
  :guard             a Ref or a RefMut
  (:lazy how)        a LazyLock, which makes a value that is dropped as HOW
  (:handle how)      a JoinHandle, to a thread that hands back a value dropped as HOW
  (:receiver how)    a Receiver, of values that are dropped as HOW
  (:held how)        an error that holds what could not be sent, or a guard
  (:owner cell how)  what the Rc CELL holds, seen as a trait object: that Rc
What was moved out of a place left the symbol %MOVED there, which nothing is
done to."
  (cond ((null how) nil)
        ;; (what another cell holds, whatever that is: see RC-AS-OBJECT)
        ((and (consp how) (eq (first how) :owner)) (rc-release (second how) (third how)))
        ((symbolp x) nil)
        ((eq how t) (drop-value x))
        ((eq how :weak) (let ((cell (weak-ref-cell x)))
                          (when cell (count-add (rc-cell-weak cell) -1))))
        ((eq how :guard) (guard-release x))
        (t (let ((part (second how)))
             (ecase (first how)
               (:rc (rc-release x part))
               (:cow (when (cow-owned-p x) (drop-as (cow-value x) part)))
               (:seq (when part (loop for item across x do (drop-as item part))))
               (:tuple (loop for part in (rest how)
                             for i from 0
                             do (when part (drop-as (svref x i) part))))
               (:option (when (some-p x) (drop-as (some-value x) part)))
               (:result (if (ok-p x)
                            (drop-as (ok-value x) part)
                            (drop-as (err-value x) (third how))))
               (:map (let ((value (third how)))
                       (do-table (k v x) (drop-as k part) (drop-as v value))))
               (:cell (drop-as (ref-cell-value x) part))
               (:lazy (lazy-release x part))
               (:handle (join-handle-release x part))
               (:receiver (receiver-release x part))
               (:held (drop-as (held-error-value x) part))))))
  nil)

(defun clone-as (x how)
  "A clone of X, made as the compiler said to (CLONE-DESCRIPTOR, in
gen-clone.lisp). HOW is T (as CLONE-VALUE would: X is the library's, and
nothing in it is said otherwise), :SHARE (X is a reference, and its clone
refers to the same thing), (:by FUNCTION) (X is a struct or an enum, whose
`clone` is FUNCTION), or the parts of X, as for DROP-AS."
  (cond ((eq how t) (clone-value x))
        ((eq how :share) x)
        ((eq (first how) :by) (funcall (second how) x))
        ((symbolp x) x)
        (t (let ((part (second how)))
             (ecase (first how)
               (:seq (if (not (array-has-fill-pointer-p x)) ; an array: see ARRAY-PART
                         (map 'simple-vector (lambda (item) (clone-as item part)) x)
                         (let ((v (make-vec (length x))))
                           (loop for item across x do (vector-push-extend (clone-as item part) v))
                           v)))
               (:tuple (let ((copy (copy-seq x)))
                         (loop for part in (rest how)
                               for i from 0
                               do (setf (svref copy i) (clone-as (svref x i) part)))
                         copy))
               (:option (if (some-p x) (some (clone-as (some-value x) part)) x))
               (:iter (clone-iter x part))
               (:cow (cow-clone x part))
               (:result (if (ok-p x)
                            (ok (clone-as (ok-value x) part))
                            (err (clone-as (err-value x) (third how)))))
               (:map (let ((value-how (third how)))
                       (if (hash-table-p x)
                           (let ((copy (make-table-like x))
                                 (set (hash-set-p x)))
                             (maphash (lambda (k v)
                                        ;; (a set's element is its own value: one clone serves as both)
                                        (let ((k* (clone-as k part)))
                                          (setf (gethash k* copy)
                                                (if set k* (clone-as v value-how)))))
                                      x)
                             copy)
                           ;; a BTreeMap or a BTreeSet: its rows, clone by clone
                           (sorted-map-copy x
                                            (lambda (k) (clone-as k part))
                                            (lambda (v) (clone-as v value-how))))))
               (:cell (make-ref-cell (clone-as (cell-read x) part)))
               (:once (once-clone x part)))))))

(defun drop-value (x)
  "X's owner is done with it, and nothing was said about its type: Lisp code
is dropping it, or it is what a trait object or a closure holds. The Rcs in it
have an owner fewer, and a value with an `impl Drop` is told, before its
fields are. All that is in X is taken to be X's own."
  (typecase x
    ((or number character symbol string) nil)
    (function (let ((entry (gethash x **closure-drops**)))
                (when entry
                  (remhash x **closure-drops**)
                  (funcall (the function (car entry))))))
    (rc-cell (rc-release x))
    (weak-ref (let ((cell (weak-ref-cell x)))
                (when cell (count-add (rc-cell-weak cell) -1))))
    (vector (loop for item across x do (drop-value item)))
    (hash-table (let ((set (hash-set-p x))) ; (whose element is key and value: one thing)
                  (maphash (lambda (key value)
                             (drop-value key)
                             (unless set (drop-value value)))
                           x)))
    (some (drop-value (some-value x)))
    (ok (drop-value (ok-value x)))
    (err (drop-value (err-value x)))
    (dyn-box (drop-as (dyn-box-value x) (dyn-box-drop x))) ; (by the type it was made from)
    (cow-owned (drop-value (cow-value x)))
    (ref-cell (drop-value (ref-cell-value x)))
    (cell-guard (guard-release x))
    (buffered (drop-value (buffered-inner x))) ; a BufReader around a reader of your own
    (limited (drop-value (limited-inner x)))
    (rust-object
     (let ((own (impl-of x :drop)))     ; your `impl Drop`: the value first, then its fields
       (cond ((null own))
             ;; `&mut self`, for an enum, is a locative to where it is kept
             ((get (type-of x) 'variant-of) (let ((self x)) (funcall own (locative self))))
             (t (funcall own x))))
     (let ((plan (get (type-of x) 'drop-plan '%none)))
       (if (eq plan '%none)
           ;; (defined before anything in the crate needed dropping)
           (dolist (name (struct-slot-names x))
             (drop-value (slot-value x name)))
           (loop for (reader . how) in plan
                 do (drop-as (funcall reader x) how)))))
    ;; this program's end of a pipe to one it started: see rt-process.lisp.
    ;; Or a File that Rust opened: see rt-io.lisp.
    (sb-sys:fd-stream (cond ((child-pipe-p x) (shut-pipe x))
                            ((opened-file-p x) (shut-file x))))
    (synonym-stream (standard-stream-unlock x)) ; a StdoutLock: see rt-output.lisp
    (sb-bsd-sockets:socket (shut-socket x)) ; a TcpStream, or a TcpListener: rt-net.lisp
    ;; something of the library's that is not just memory: see rt-threads.lisp
    (structure-object (let ((drop (get (type-of x) 'dropped-by)))
                        (when drop (funcall (the function drop) x)))))
  nil)

(defun rc-release (cell &optional (how t))
  "An owner of CELL is gone. The last one takes the value with it, which is
dropped as HOW says."
  (when (zerop (count-add (rc-cell-strong cell) -1))
    (drop-as (shiftf (rc-cell-value cell) '%dropped) how))
  nil)

(defun rc-as-object (cell type heap &optional how)
  "CELL, an Rc of a value of TYPE, which is no struct, as an `Rc<dyn Trait>`:
what it holds is then a DYN-BOX. An Rc that nobody else has is the same one
afterwards. Another is left as it is, for those who know it by its type, and
the new one is an owner of it."
  (flet ((object (drop) (make-dyn-box type (rc-cell-value cell) heap drop)))
    (cond ((and (= (rc-cell-strong cell) 1) (zerop (rc-cell-weak cell)))
           (setf (rc-cell-value cell) (object how))
           cell)
          (t (make-rc (object (list :owner cell how)))))))

(defun shared-impl (function cell)
  "The implementation of the trait method FUNCTION for what CELL holds, an Rc of
a trait object: one that takes the Rc, `self: Rc<Self>`. NIL where there is none
but what the trait provides."
  (let ((table (get function 'dyn-impls)) (held (rc-cell-value cell)))
    (and table (gethash (if (dyn-box-p held) (dyn-box-type held) (type-of held)) table))))

(defun rc-of-object (cell)
  "CELL, an `Rc<dyn Trait>` that is given away, as the Rc of what is in it that
the type's own function takes: see RC-AS-OBJECT, which made an object of it. An
Rc of a struct is that already."
  (let ((object (rc-cell-value cell)))
    (if (dyn-box-p object)
        (let ((how (dyn-box-drop object)))
          (unless (and (consp how) (eq (car how) :owner))
            (setf how (list :owner (make-rc (dyn-box-value object)) how)
                  (dyn-box-drop object) how))
          (prog1 (rc-clone (second how)) (rc-release cell)))
        cell)))

(defmacro note-temp (form temporaries how)
  "FORM's value, which is also put on the list in the variable TEMPORARIES:
a value that nothing owns, to be dropped as HOW says when its statement is over."
  (let ((value (gensym "TEMP")))
    `(let ((,value ,form))
       (push (cons ,value ',how) ,temporaries)
       ,value)))

(defun drop-all (temporaries)
  "Drop the temporaries of a statement, the newest first: ((value . how) ...)."
  (loop for (value . how) in temporaries do (drop-as value how)))

;;; What the library throws away, it drops. The checker asks for these in
;;; place of the plain functions where the values are of a type that needs
;;; it, and says how such a value is dropped: the last argument of each.

(defun vec-clear-dropping (v how)
  (loop for item across v do (drop-as item how))
  (vec-clear v))

(defun vec-truncate-dropping (v n how)
  (loop for i from n below (length v) do (drop-as (aref v i) how))
  (vec-truncate v n))

(defun vec-dedup-dropping (v how) (vec-dedup v how))

(defun dropping-unless (keep how)
  "A function that says what KEEP says of a value, and drops the value if that is no."
  (declare (type function keep))
  (lambda (value)
    (or (funcall keep value)
        (progn (drop-as value how) nil))))

(defun unwrap-or-dropping (option default how)
  (cond ((some-p option) (drop-as default how) (some-value option))
        (t default)))

(defun hash-map-clear-dropping (map how)
  "HOW: how the map, or the set, is dropped."
  (drop-as map how)
  (hash-map-clear map))

(defun hash-set-insert-dropping (set item how)
  (or (hash-set-insert set item)
      (progn (drop-as item how) nil)))

(defun hash-map-insert-dropping (map key value how)
  "HashMap::insert, where a key is something that is dropped: the map keeps
the key it has, and the one it was given goes."
  (multiple-value-bind (old found) (table-get key map)
    (declare (ignore old))
    (prog1 (hash-map-insert map key value)
      (when found (drop-as key how)))))

(defun hash-map-remove-dropping (map key how)
  "HashMap::remove, where a key is something that is dropped: the map's own
goes, if it has one."
  (let ((entry (hash-map-remove-entry map key)))
    (cond ((some-p entry)
           (drop-as (svref (some-value entry) 0) how)
           (some (svref (some-value entry) 1)))
          (t :none))))

(defun hash-set-remove-dropping (set item how)
  (let ((old (hash-map-remove set item)))
    (and (some-p old)
         (progn (drop-as (some-value old) how) t))))

;;; ------------------------------------------------------------------
;;; Rc<T>

(defun rc-try-unwrap (cell)
  "Rc::try_unwrap => Ok(the value) for the only owner, who is an owner no more."
  (cond ((eql (sb-ext:cas (rc-cell-strong cell) 1 0) 1)
         (ok (shiftf (rc-cell-value cell) '%dropped)))
        (t (err cell))))

(defun rc-into-inner (cell)
  "Rc::into_inner => Some(the value) for the last owner; any other just goes."
  (if (zerop (count-add (rc-cell-strong cell) -1))
      (some (shiftf (rc-cell-value cell) '%dropped))
      :none))

(defun rc-unwrap-or-clone (cell &optional (how t))
  "HOW: how the value is cloned, if it has to be. See CLONE-AS."
  (cond ((eql (sb-ext:cas (rc-cell-strong cell) 1 0) 1)
         (shiftf (rc-cell-value cell) '%dropped))
        ;; (cloned while this owner still has it; then this owner goes)
        (t (prog1 (clone-as (rc-cell-value cell) how)
             (rc-release cell)))))

(defun rc-inner-mut (cell by-locative)
  "The `&mut T` into CELL."
  (if by-locative (locative (rc-cell-value cell)) (rc-cell-value cell)))

(defun rc-get-mut (place by-locative)
  "Rc::get_mut(&mut rc) => Some(&mut T) when nothing else points at the value."
  (let ((cell (loc-value place)))
    (if (and (= (rc-cell-strong cell) 1) (zerop (rc-cell-weak cell)))
        (some (rc-inner-mut cell by-locative))
        :none)))

(defun rc-make-mut (place by-locative &optional (how t))
  "Rc::make_mut(&mut rc) => &mut T, to a value that is PLACE's alone: its
own clone, if it was shared, made as HOW says."
  (let ((cell (loc-value place)))
    (cond ((> (rc-cell-strong cell) 1)
           (let ((own (make-rc (clone-as (rc-cell-value cell) how))))
             (rc-release cell)
             (setf (loc-value place) own
                   cell own)))
          ((plusp (rc-cell-weak cell))
           ;; the only owner, but Weak pointers watch: they are left behind
           (let ((own (make-rc (shiftf (rc-cell-value cell) '%dropped))))
             (setf (rc-cell-strong cell) 0
                   (loc-value place) own
                   cell own))))
    (rc-inner-mut cell by-locative)))

(defun rc-equal (a b)
  (rust-equal (rc-cell-value a) (if (rc-cell-p b) (rc-cell-value b) b)))

(defun rc-ordering (a b)
  (ordering-of (rust-compare (rc-cell-value a) (if (rc-cell-p b) (rc-cell-value b) b))))

(defun rc-hash (cell) (rust-hash (rc-cell-value cell)))

;;; RUST-EQUAL, RUST-COMPARE, CLONE-VALUE and RUST-HASH ask a struct for its
;;; own way first: an Rc is compared and hashed as what it holds
(setf (get 'rc-cell 'rust-impls)
      (list :eq 'rc-equal :cmp 'rc-ordering :clone 'rc-clone :hash-code 'rc-hash))

;;; ------------------------------------------------------------------
;;; Cow<B>

(defun cow-clone (cow &optional (how t))
  "Cow::clone: what is lent is lent once more, and what is owned is cloned,
as HOW says (CLONE-AS)."
  (if (cow-owned-p cow)
      (make-cow-owned (clone-as (cow-value cow) how))
      (make-cow-borrowed (cow-value cow))))

(defun cow-add (cow more)
  "`cow + more`, of text: MORE is a str, or a Cow of one. What nothing is
added to stays as it was, and so does what is added to nothing."
  (let ((text (if (cow-record-p more) (cow-value more) more)))
    (cond ((zerop (length (cow-value cow)))
           (if (cow-record-p more) more (make-cow-borrowed more)))
          ((zerop (length text)) cow)
          (t (let ((own (if (cow-owned-p cow) (cow-value cow) (to-string (cow-value cow)))))
               (push-str own text)
               (make-cow-owned own))))))

(defun iter-behind-cows (it)
  "What each Cow that IT gives holds."
  (iter-map it #'cow-value))

(flet ((held (x) (if (cow-record-p x) (cow-value x) x)))
  (let ((rust-impls (list :eq (lambda (a b) (rust-equal (held a) (held b)))
                          :cmp (lambda (a b) (ordering-of (rust-compare (held a) (held b))))
                          :clone 'cow-clone
                          :hash-code (lambda (cow) (rust-hash (cow-value cow))))))
    (dolist (record '(cow-borrowed cow-owned))
      (setf (get record 'rust-impls) rust-impls
            (get record 'runtime-record) t))))

(defun shown-as-cow (cow type)
  (values (cow-value cow) (third type)))

(defun write-cow-debug (cow type stream indent)
  (write-debug (cow-value cow) (third type) stream indent))

;;; ------------------------------------------------------------------
;;; Weak<T>

(defun rc-downgrade (cell)
  (count-add (rc-cell-weak cell) 1)
  (make-weak-ref cell))

(defun rc-new-cyclic (make)
  "Rc::new_cyclic: MAKE is given a Weak of the Rc that what it makes is put
in, which has no owner until then."
  (let ((cell (make-rc nil)))
    (setf (rc-cell-strong cell) 0)
    (let* ((weak (rc-downgrade cell)) (value (funcall (the function make) weak)))
      (setf (rc-cell-value cell) value
            (rc-cell-strong cell) 1)
      (count-add (rc-cell-weak cell) -1)
      cell)))

(defun weak-clone (weak)
  (let ((cell (weak-ref-cell weak)))
    (when cell (count-add (rc-cell-weak cell) 1))
    (make-weak-ref cell)))

(defun weak-upgrade (weak)
  "Weak::upgrade => Some(an Rc), while the value still has an owner. (One
more owner, unless the last has gone meanwhile: in one step.)"
  (let ((cell (weak-ref-cell weak)))
    (if cell
        (loop
          (let ((owners (rc-cell-strong cell)))
            (cond ((not (plusp owners)) (return :none))
                  ((eq (sb-ext:cas (rc-cell-strong cell) owners (1+ owners)) owners)
                   (return (some cell))))))
        :none)))

(defun weak-strong-count (weak)
  (let ((cell (weak-ref-cell weak)))
    (if cell (rc-cell-strong cell) 0)))

(defun weak-weak-count (weak)
  "Weak::weak_count: nought once the value has no owner."
  (let ((cell (weak-ref-cell weak)))
    (if (and cell (plusp (rc-cell-strong cell))) (rc-cell-weak cell) 0)))

(defun weak-ptr-eq (a b)
  (eq (weak-ref-cell a) (weak-ref-cell b)))

(setf (get 'weak-ref 'rust-impls) (list :clone 'weak-clone))

;;; ------------------------------------------------------------------
;;; RefCell<T> and Cell<T>

;;; A RefCell lends what it holds: to any number at once who will only read
;;; it, or to one who may write. It panics when asked for more than that; so
;;; it has to know when each borrow is over, and that is when the guard that
;;; `borrow()` gave is dropped. See drops.lisp for when that is.

(defun borrow-panic (message)
  "The panic of a RefCell asked for a borrow that it cannot give. (Not one to
carry on from: the count of its borrows would be wrong ever after.)"
  (error 'rust-panic :message message))

(defun cell-borrow (cell)
  "RefCell::borrow => a Ref: one more is reading what CELL holds."
  (when (minusp (ref-cell-borrows cell))
    (borrow-panic "RefCell already mutably borrowed"))
  (incf (ref-cell-borrows cell))
  (make-cell-guard cell))

(defun cell-borrow-mut (cell)
  "RefCell::borrow_mut => a RefMut: what CELL holds is lent out to be written."
  (unless (zerop (ref-cell-borrows cell))
    (borrow-panic "RefCell already borrowed"))
  (setf (ref-cell-borrows cell) -1)
  (make-cell-guard cell))

(defun cell-try-borrow (cell)
  "RefCell::try_borrow => Ok(a Ref), or the error that `borrow` panics with."
  (if (minusp (ref-cell-borrows cell))
      (err :borrow-error)
      (ok (cell-borrow cell))))

(defun cell-try-borrow-mut (cell)
  "RefCell::try_borrow_mut => Ok(a RefMut), or the error that `borrow_mut` panics with."
  (if (zerop (ref-cell-borrows cell))
      (ok (cell-borrow-mut cell))
      (err :borrow-mut-error)))

(defun guard-release (guard)
  "GUARD is dropped, and its borrow is over. (While a cell is lent out to be
written there is the one guard, so the cell knows which kind this is.)"
  (let ((cell (cell-guard-cell guard)))
    (cond ((lock-cell-p cell) (lock-release cell)) ; a Mutex or an RwLock: someone may be waiting
          ((minusp (ref-cell-borrows cell)) (setf (ref-cell-borrows cell) 0))
          (t (decf (ref-cell-borrows cell))))
    (cond ((top-cell-p cell) (top-given-back cell))
          ((and (part-cell-p cell) (zerop (ref-cell-borrows cell))) (part-given-back cell))))
  nil)

;;; BinaryHeap::peek_mut
(defun heap-peek-mut (heap &optional compare)
  (if (zerop (length heap))
      :none
      (some (make-cell-guard (make-top-cell (aref heap 0) -1 heap compare)))))

(defun peek-mut-pop (guard)
  "PeekMut::pop: the greatest is taken off, as it is now."
  (let* ((cell (cell-guard-cell guard)) (heap (top-cell-heap cell)))
    (setf (aref heap 0) (ref-cell-value cell))
    (some-value (heap-pop heap (top-cell-compare cell)))))

(defun top-given-back (cell)
  (let ((heap (top-cell-heap cell)))
    (setf (aref heap 0) (ref-cell-value cell))
    (heap-sift-down heap 0 (length heap) (top-cell-compare cell))))

(defun part-given-back (cell)
  "The last guard of CELL, a PART-CELL, is gone."
  (let ((lent (part-cell-lent cell)) (value (ref-cell-value cell)) (joint (part-cell-joint cell)))
    (cond ((null lent))
          ((loc-p lent) (setf (loc-value lent) value))
          ((not (eq lent value)) (assign-into lent value)))
    (when (zerop (decf (cdr joint)))
      (guard-release (car joint)))))

;;; mem::discriminant: the number of a variant
(setf (get 'discriminant 'debug-writer)
      (lambda (number type stream indent)
        (declare (ignore type indent))
        (format stream "Discriminant(~D)" number)))

(defun guard-part (guard part &optional (joint (list* guard 1)))
  "Ref::map: a guard of PART, which is a part of what GUARD has borrowed."
  (make-cell-guard (make-part-cell part 1 joint)))

(defun guard-part-mut (guard part by-locative &optional (joint (list* guard 1)))
  "RefMut::map: a guard of what PART, a `&mut`, leads to. BY-LOCATIVE: it is a locative."
  (make-cell-guard (make-part-cell (if by-locative (loc-value part) part) -1 joint part)))

(defun guard-part-if (guard part)
  "Ref::filter_map: PART is an Option. => Ok(a guard of what is in it), or Err(GUARD)."
  (if (eq part :none) (err guard) (ok (guard-part guard (some-value part)))))

(defun guard-part-mut-if (guard part by-locative)
  "RefMut::filter_map"
  (if (eq part :none) (err guard) (ok (guard-part-mut guard (some-value part) by-locative))))

(defun guard-parts (guard parts)
  "Ref::map_split: a guard of each of PARTS, a pair."
  (let ((joint (list* guard 2)))
    (vector (guard-part guard (svref parts 0) joint) (guard-part guard (svref parts 1) joint))))

(defun guard-parts-mut (guard parts one-by-locative other-by-locative)
  "RefMut::map_split"
  (let ((joint (list* guard 2)))
    (vector (guard-part-mut guard (svref parts 0) one-by-locative joint)
            (guard-part-mut guard (svref parts 1) other-by-locative joint))))

(defun cell-read (cell)
  "What CELL holds, to be read for a moment: cloned, or compared."
  (when (minusp (ref-cell-borrows cell))
    (borrow-panic "RefCell already mutably borrowed"))
  (ref-cell-value cell))

(defun ref-cell-replace (cell value)
  "RefCell::replace => what CELL held, which holds VALUE now."
  (unless (zerop (ref-cell-borrows cell))
    (borrow-panic "RefCell already borrowed"))
  (shiftf (ref-cell-value cell) value))

(defun call-borrowing (function cell)
  "LocalKey::with_borrow: call FUNCTION with what CELL, a RefCell, holds,
which is borrowed meanwhile as by `borrow()`."
  (when (minusp (ref-cell-borrows cell))
    (borrow-panic "RefCell already mutably borrowed"))
  (incf (ref-cell-borrows cell))
  (unwind-protect (funcall function (ref-cell-value cell))
    (decf (ref-cell-borrows cell))))

(defun call-borrowing-mut (function cell by-locative)
  "LocalKey::with_borrow_mut: the same, with what CELL holds borrowed to be
written. BY-LOCATIVE: a `&mut` to a value of that type is a locative."
  (unless (zerop (ref-cell-borrows cell))
    (borrow-panic "RefCell already borrowed"))
  (setf (ref-cell-borrows cell) -1)
  (unwind-protect (funcall function (if by-locative
                                        (locative (ref-cell-value cell))
                                        (ref-cell-value cell)))
    (setf (ref-cell-borrows cell) 0)))

(defun ref-cell-swap (a b)
  "RefCell::swap: A is borrowed to be written, and then B."
  (unless (and (zerop (ref-cell-borrows a)) (zerop (ref-cell-borrows b)) (not (eq a b)))
    (borrow-panic "RefCell already borrowed"))
  (rotatef (ref-cell-value a) (ref-cell-value b))
  nil)

(defun ref-cell-clone (cell) (make-ref-cell (clone-value (cell-read cell))))

(defun ref-cell-equal (a b &optional (test #'rust-equal))
  "`==` of two RefCells, or of two Cells: of what they hold, by TEST."
  (and (ref-cell-p b) (funcall test (cell-read a) (cell-read b)) t))

(defun ref-cell-ordering (a b &optional compare)
  "The order of two RefCells, or of two Cells: that of what they hold, by
COMPARE (see ORDERING-BY)."
  (ordering-by compare (cell-read a) (cell-read b)))

(setf (get 'ref-cell 'rust-impls)
      (list :eq 'ref-cell-equal :cmp 'ref-cell-ordering :clone 'ref-cell-clone))

;;; {} and {:?}

(dolist (kind '(rc arc))
  (setf (get kind 'shown-as)
        (lambda (cell type) (values (rc-cell-value cell) (third type)))
        (get kind 'debug-writer)
        (lambda (cell type stream indent)
          (write-debug (rc-cell-value cell) (third type) stream indent))))

(dolist (kind '(weak sync-weak))
  (setf (get kind 'debug-writer)
        (lambda (weak type stream indent)
          (declare (ignore weak type indent))
          (write-string "(Weak)" stream))))

;;; a guard shows as what it has borrowed
(dolist (kind '(cell-ref cell-mut mutex-guard rw-read-guard rw-write-guard))
  (setf (get kind 'shown-as)
        (lambda (guard type) (values (guard-value guard) (third type)))
        (get kind 'debug-writer)
        (lambda (guard type stream indent)
          (write-debug (guard-value guard) (third type) stream indent))))

(setf (get 'peek-mut 'debug-writer)
      (lambda (guard type stream indent)
        (write-items stream indent "PeekMut(" ")" (list (debug-item (guard-value guard) (third type))))))

(setf (get :borrow-error 'display-text)
      (lambda (e) (declare (ignore e)) "RefCell already mutably borrowed")
      (get :borrow-mut-error 'display-text)
      (lambda (e) (declare (ignore e)) "RefCell already borrowed")
      (get :borrow-error 'debug-writer)
      (lambda (e stream indent) (declare (ignore e indent)) (write-string "BorrowError" stream))
      (get :borrow-mut-error 'debug-writer)
      (lambda (e stream indent) (declare (ignore e indent)) (write-string "BorrowMutError" stream)))

(setf (get 'ref-cell 'debug-writer)
      (lambda (cell type stream indent)
        (write-items stream indent "RefCell" "}"
                     (list (if (minusp (ref-cell-borrows cell))
                               ;; (lent out to be written: it is not looked at)
                               (cons "value" (lambda (stream indent)
                                               (declare (ignore indent))
                                               (write-string "<borrowed>" stream)))
                               (debug-item (ref-cell-value cell) (third type) "value")))
                     :braces t))
      (get 'cell 'debug-writer)
      (lambda (cell type stream indent)
        (write-items stream indent "Cell" "}"
                     (list (debug-item (ref-cell-value cell) (third type) "value"))
                     :braces t)))
