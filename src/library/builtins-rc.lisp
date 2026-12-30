;;;; builtins-rc.lisp -- std::rc::Rc and Weak, std::sync::Arc and its Weak,
;;;; std::cell::RefCell and Cell: what a call of each of their functions
;;;; becomes. rt-rc.lisp does the work.
;;;;
;;;; `Rc<T>` is (:std rc T) and `Weak<T>` (:std weak T). Neither is a
;;;; container, in the sense of types.lisp: an Rc is the pointer, not what it
;;;; points at, so a `&mut Rc<T>` is a locative to where the pointer is kept.
;;;; `Arc<T>` is (:std arc T), and the Weak of std::sync (:std sync-weak T):
;;;; the same things at run time, and all that is said here of an Rc and its
;;;; Weak goes for them. They are told apart so that an Arc is not taken for
;;;; an Rc where it matters which it is: in what a thread may be given.
;;;; `RefCell<T>` is (:std ref-cell T) and `Cell<T>` (:std cell T); a `Ref<T>`,
;;;; which is what `borrow()` gives, is (:std cell-ref T), and a `RefMut<T>`
;;;; (:std cell-mut T).

(in-package :clrust.compiler)

(defun rc-type-p (ty) (std-kind-p ty 'rc))

;;; ------------------------------------------------------------------
;;; Methods
;;;
;;; They are declared in src/library/std/boxed.rs, rc.rs, sync.rs and cell.rs.
;;; Here is what a call of one becomes, where that is not a call of the
;;; function of the runtime's that the declaration names.

(defemit "std::boxed::Box::new" () (value) value) ; (a Box is what is in it)

(defmacro defcounted (name types lambda-list &body body)
  "What a call becomes of the function NAME of an Rc, and of an Arc. The rest
is as DEFEMIT has it."
  `(defemit (,(format nil "std::rc::Rc::~A" name) ,(format nil "std::sync::Arc::~A" name))
       ,types ,lambda-list
     ,@body))

(defcounted "ptr_eq" () (a b) `(eq ,a ,b))
(defcounted "get_mut" ((inner "T")) (place) `(rc-get-mut ,place ,(lent-in-place-p inner)))
(defcounted "make_mut" ((inner "T")) (place)
  `(rc-make-mut ,place ,(lent-in-place-p inner) ,@(clone-how inner)))
(defcounted "unwrap_or_clone" ((inner "T")) (rc) `(rc-unwrap-or-clone ,rc ,@(clone-how inner)))

;;; `borrow()` gives a `Ref<T>`, and `borrow_mut()` a `RefMut<T>`: guards,
;;; which are used as a `&T` and a `&mut T` are, and which the RefCell counts.
;;; The borrow is over when the guard is dropped, and a borrow that cannot be
;;; had meanwhile is a panic. A guard has no methods of its own: whatever it
;;; is asked, what it has borrowed answers. See rt-rc.lisp.

(defun cell-get-form (cell inner)
  "What the Cell computed by CELL holds, a value of the type INNER, copied."
  (if (needs-copy-p inner) `(copy-value (ref-cell-value ,cell)) `(ref-cell-value ,cell)))

(defun cell-replace-form (cell value)
  "What the Cell computed by CELL holds, and VALUE is there from then on."
  `(let ((cell ,cell)) (shiftf (ref-cell-value cell) ,value)))

(defemit ("std::cell::Cell::get_mut" "std::cell::RefCell::get_mut") ((inner "T")) (cell)
  (if (lent-in-place-p inner)
      `(let ((cell ,cell)) (locative (ref-cell-value cell)))
      `(ref-cell-value ,cell)))
(defemit "std::cell::Cell::get" ((inner "T")) (cell) (cell-get-form cell inner))
(defemit "std::cell::Cell::set" ((inner "T")) (cell value)
  (if (needs-drop-p inner)              ; what was there is dropped
      `(let ((cell ,cell) (value ,value))
         ,(drop-form '(shiftf (ref-cell-value cell) value) inner))
      `(progn (setf (ref-cell-value ,cell) ,value) nil)))
(defemit "std::cell::Cell::replace" () (cell value) (cell-replace-form cell value))
(defemit "std::cell::Cell::take" ((inner "T")) (cell)
  (cell-replace-form cell (default-form inner)))
(defemit "std::cell::Cell::swap" () (a b)
  `(let ((a ,a) (b ,b)) (rotatef (ref-cell-value a) (ref-cell-value b)) nil))
(defemit "std::cell::RefCell::take" ((inner "T")) (cell)
  `(ref-cell-replace ,cell ,(default-form inner)))

;;; What a trait gives them
