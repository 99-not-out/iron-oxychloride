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

(defemit ("std::boxed::Box::new" "std::boxed::Box::pin") () (value) value) ; (a Box is what is in it)
(defemit "std::boxed::Box::leak" ((held "T")) (value)
  (if (lent-in-place-p held) `(let ((leaked ,value)) (locative leaked)) value))

(defmacro defcounted (name types lambda-list &body body)
  "What a call becomes of the function NAME, or of each of a list of them, of
an Rc, and of an Arc. The rest is as DEFEMIT has it."
  `(defemit ,(loop for name in (if (listp name) name (list name))
                   collect (format nil "std::rc::Rc::~A" name)
                   collect (format nil "std::sync::Arc::~A" name))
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

(defemit ("std::cell::Cell::get_mut" "std::cell::RefCell::get_mut" "std::cell::UnsafeCell::get_mut")
    ((inner "T")) (cell)
  (if (lent-in-place-p inner)
      `(let ((cell ,cell)) (locative (ref-cell-value cell)))
      `(ref-cell-value ,cell)))
(defemit "std::cell::Cell::get" ((inner "T")) (cell) (cell-get-form cell inner))
(defemit "std::cell::Cell::set" ((inner "T")) (cell value)
  (if (needs-drop-p inner)              ; what was there is dropped
      `(let ((cell ,cell) (given ,value))
         ,(drop-form '(shiftf (ref-cell-value cell) given) inner))
      `(progn (setf (ref-cell-value ,cell) ,value) nil)))
(defemit "std::cell::Cell::replace" () (cell value) (cell-replace-form cell value))
(defemit "std::cell::Cell::take" ((inner "T")) (cell)
  (cell-replace-form cell (default-form inner)))
(defemit "std::cell::Cell::swap" () (a b)
  `(let ((a ,a) (b ,b)) (rotatef (ref-cell-value a) (ref-cell-value b)) nil))
(defemit "std::cell::RefCell::take" ((inner "T")) (cell)
  `(ref-cell-replace ,cell ,(default-form inner)))

;;; A part of what a guard has borrowed, with a guard of its own

(defemit "std::cell::Ref::clone" () (guard) `(cell-borrow (cell-guard-cell ,guard)))
(defemit "std::cell::Ref::map" () (guard part)
  `(let ((guard ,guard)) (guard-part guard (funcall ,part (guard-value guard)))))
(defemit "std::cell::Ref::filter_map" () (guard part)
  `(let ((guard ,guard)) (guard-part-if guard (funcall ,part (guard-value guard)))))
(defemit "std::cell::Ref::map_split" () (guard parts)
  `(let ((guard ,guard)) (guard-parts guard (funcall ,parts (guard-value guard)))))

(defun lent-to-change (inner)
  "The form of a `&mut` to what the RefMut that GUARD holds has borrowed, of
the type INNER."
  (if (lent-in-place-p inner) '(locative (guard-value guard)) '(guard-value guard)))

(defemit "std::cell::RefMut::map" ((inner "T") (part-type "U")) (guard part)
  `(let ((guard ,guard))
     (guard-part-mut guard (funcall ,part ,(lent-to-change inner)) ,(lent-in-place-p part-type))))
(defemit "std::cell::RefMut::filter_map" ((inner "T") (part-type "U")) (guard part)
  `(let ((guard ,guard))
     (guard-part-mut-if guard (funcall ,part ,(lent-to-change inner))
                        ,(lent-in-place-p part-type))))
(defemit "std::cell::RefMut::map_split" ((inner "T") (one "U") (other "V")) (guard parts)
  `(let ((guard ,guard))
     (guard-parts-mut guard (funcall ,parts ,(lent-to-change inner))
                      ,(lent-in-place-p one) ,(lent-in-place-p other))))

;;; What a trait gives them
