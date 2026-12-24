;;;; rt-rc.lisp -- Rc and Weak at run time, and what it is to drop a value
;;;;
;;;; An `Rc<T>` is a cell: the value, and how many owners it has. Every clone
;;;; is that same cell with one more on its count, so EQ is `Rc::ptr_eq`.
;;;; A `Weak<T>` is a pointer to the cell that does not count as an owner.
;;;;
;;;; Lisp frees memory by itself, some time after the last reference is gone.
;;;; What Rust promises is more than that: a count that goes down, and a
;;;; `Drop::drop` that runs, at the moment an owner goes out of scope. So the
;;;; compiler says when that is (drops.lisp), and DROP-VALUE does it.

(in-package :clrust)

(defstruct (rc-cell (:constructor make-rc (value)) (:copier nil))
  value
  (strong 1 :type fixnum)               ; owners: Rc::strong_count
  (weak 0 :type fixnum))                ; Rc::weak_count

(defstruct (weak-ref (:constructor make-weak-ref (&optional cell)) (:copier nil))
  cell)                                 ; NIL for Weak::new(), which points at nothing

;;; A RefCell or a Cell: a value that can be changed through a `&`.
(defstruct (ref-cell (:constructor make-ref-cell (value)) (:copier nil))
  value)

(defun rc-clone (cell)
  "Rc::clone: one more owner of the same value."
  (incf (rc-cell-strong cell))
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
  "`.clone()` of a closure. One that owns nothing is its own clone: see the README."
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
  :weak              a Weak
  (:seq how)         a Vec, an array or a slice of such
  (:tuple how ...)   a tuple, part by part
  (:option how)      (:result how how)
  (:map how how)     a HashMap, by key and by value; a HashSet has no values
  (:cell how)        a RefCell or a Cell
What was moved out of a place left the symbol %MOVED there, which nothing is
done to."
  (cond ((or (null how) (symbolp x)) nil)
        ((eq how t) (drop-value x))
        ((eq how :weak) (let ((cell (weak-ref-cell x)))
                          (when cell (decf (rc-cell-weak cell)))))
        (t (let ((part (second how)))
             (ecase (first how)
               (:rc (rc-release x part))
               (:seq (when part (loop for item across x do (drop-as item part))))
               (:tuple (loop for part in (rest how)
                             for i from 0
                             do (when part (drop-as (svref x i) part))))
               (:option (when (some-p x) (drop-as (some-value x) part)))
               (:result (if (ok-p x)
                            (drop-as (ok-value x) part)
                            (drop-as (err-value x) (third how))))
               (:map (let ((value (third how)))
                       (maphash (lambda (k v) (drop-as k part) (drop-as v value)) x)))
               (:cell (drop-as (ref-cell-value x) part))))))
  nil)

(defun clone-as (x how)
  "A clone of X, made as the compiler said to (CLONE-DESCRIPTOR, in
drops.lisp). HOW is T (as CLONE-VALUE would: there is no reference in X to
tell from a value), :SHARE (X is a reference, and its clone refers to the
same thing), or the parts of X, as for DROP-AS."
  (cond ((eq how t) (clone-value x))
        ((or (eq how :share) (symbolp x)) x)
        (t (let ((part (second how)))
             (ecase (first how)
               (:seq (if (simple-vector-p x)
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
               (:result (if (ok-p x)
                            (ok (clone-as (ok-value x) part))
                            (err (clone-as (err-value x) (third how)))))
               (:map (let ((copy (make-table-like x))
                           (set (hash-set-p x))
                           (value-how (third how)))
                       (maphash (lambda (k v)
                                  ;; (a set's element is its own value: one clone serves as both)
                                  (let ((k* (clone-as k part)))
                                    (setf (gethash k* copy)
                                          (if set k* (clone-as v value-how)))))
                                x)
                       copy))
               (:cell (make-ref-cell (clone-as (ref-cell-value x) part))))))))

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
                (when cell (decf (rc-cell-weak cell)))))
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
    (ref-cell (drop-value (ref-cell-value x)))
    (buffered (drop-value (buffered-inner x))) ; a BufReader around a reader of your own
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
                 do (drop-as (funcall reader x) how))))))
  nil)

(defun rc-release (cell &optional (how t))
  "An owner of CELL is gone. The last one takes the value with it, which is
dropped as HOW says."
  (when (zerop (decf (rc-cell-strong cell)))
    (drop-as (shiftf (rc-cell-value cell) '%dropped) how))
  nil)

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
  (multiple-value-bind (old found) (gethash key map)
    (declare (ignore old))
    (prog1 (hash-map-insert map key value)
      (when found (drop-as key how)))))

(defun hash-map-remove-dropping (map key how)
  (let ((mine (stored-key map key)))
    (prog1 (hash-map-remove map key)
      (drop-as mine how))))

(defun hash-set-remove-dropping (set item how)
  (let ((old (hash-map-remove set item)))
    (and (some-p old)
         (progn (drop-as (some-value old) how) t))))

;;; ------------------------------------------------------------------
;;; Rc<T>

(defun rc-try-unwrap (cell)
  "Rc::try_unwrap => Ok(the value) for the only owner, who is an owner no more."
  (cond ((= (rc-cell-strong cell) 1)
         (setf (rc-cell-strong cell) 0)
         (ok (shiftf (rc-cell-value cell) '%dropped)))
        (t (err cell))))

(defun rc-into-inner (cell)
  "Rc::into_inner => Some(the value) for the last owner; any other just goes."
  (cond ((= (rc-cell-strong cell) 1)
         (setf (rc-cell-strong cell) 0)
         (some (shiftf (rc-cell-value cell) '%dropped)))
        (t (decf (rc-cell-strong cell)) :none)))

(defun rc-unwrap-or-clone (cell &optional (how t))
  "HOW: how the value is cloned, if it has to be. See CLONE-AS."
  (cond ((= (rc-cell-strong cell) 1)
         (setf (rc-cell-strong cell) 0)
         (shiftf (rc-cell-value cell) '%dropped))
        (t (decf (rc-cell-strong cell))
           (clone-as (rc-cell-value cell) how))))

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
             (decf (rc-cell-strong cell))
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
      (list :eq 'rc-equal :cmp 'rc-ordering :clone 'rc-clone :hash 'rc-hash))

;;; ------------------------------------------------------------------
;;; Weak<T>

(defun rc-downgrade (cell)
  (incf (rc-cell-weak cell))
  (make-weak-ref cell))

(defun weak-clone (weak)
  (let ((cell (weak-ref-cell weak)))
    (when cell (incf (rc-cell-weak cell)))
    (make-weak-ref cell)))

(defun weak-upgrade (weak)
  "Weak::upgrade => Some(an Rc), while the value still has an owner."
  (let ((cell (weak-ref-cell weak)))
    (if (and cell (plusp (rc-cell-strong cell)))
        (some (rc-clone cell))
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

(defun ref-cell-clone (cell) (make-ref-cell (clone-value (ref-cell-value cell))))

(defun ref-cell-equal (a b)
  (and (ref-cell-p b) (rust-equal (ref-cell-value a) (ref-cell-value b))))

(defun ref-cell-ordering (a b)
  (ordering-of (rust-compare (ref-cell-value a) (ref-cell-value b))))

(setf (get 'ref-cell 'rust-impls)
      (list :eq 'ref-cell-equal :cmp 'ref-cell-ordering :clone 'ref-cell-clone))

;;; {} and {:?}

(setf (get 'rc 'shown-as)
      (lambda (cell type) (values (rc-cell-value cell) (third type))))

(setf (get 'rc 'debug-writer)
      (lambda (cell type stream indent)
        (write-debug (rc-cell-value cell) (third type) stream indent))
      (get 'weak 'debug-writer)
      (lambda (weak type stream indent)
        (declare (ignore weak type indent))
        (write-string "(Weak)" stream))
      (get 'ref-cell 'debug-writer)
      (lambda (cell type stream indent)
        (write-items stream indent "RefCell" "}"
                     (list (debug-item (ref-cell-value cell) (third type) "value"))
                     :braces t))
      (get 'cell 'debug-writer)
      (lambda (cell type stream indent)
        (write-items stream indent "Cell" "}"
                     (list (debug-item (ref-cell-value cell) (third type) "value"))
                     :braces t)))
