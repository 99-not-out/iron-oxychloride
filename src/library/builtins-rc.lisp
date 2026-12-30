;;;; builtins-rc.lisp -- std::rc::Rc and Weak, std::sync::Arc and its Weak,
;;;; std::cell::RefCell and Cell: what can be done with each, for the checker
;;;; and for codegen. rt-rc.lisp does it.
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

(defun rc-layer-p (ty)
  "Is there an Rc, or a guard, among the references and boxes that TY is?"
  (let ((ty (prune ty)))
    (loop
      (cond ((pointee ty) (return t))
            ((eq (type-head ty) :ref) (setf ty (prune (third ty))))
            ((eq (type-head ty) :box) (setf ty (prune (second ty))))
            (t (return nil))))))

(defun place-layer-p (ty)
  "Is there a `&mut` that is a place at run time (LOCATIVE-REF-P) among the
references and boxes that TY is? What is behind such a reference is not the
reference itself, as it is with a `&T`."
  (let ((ty (prune ty)))
    (loop
      (case (type-head ty)
        (:ref (when (locative-ref-p ty) (return t))
         (setf ty (prune (third ty))))
        (:box (setf ty (prune (second ty))))
        (t (return nil))))))

;;; ------------------------------------------------------------------
;;; Rc<T>

(defun rc-method (ty name)
  "What an Rc does as itself. Anything else it is asked, the value answers."
  (let ((inner (third ty)))
    (string-case name
      ("clone" (builtin :ref nil ty (rc) `(rc-clone ,rc)))
      ;; (two Rcs are equal when what they point to is)
      (("eq" "ne") (builtin :ref (list (list :ref nil ty)) :bool (a b)
                     (let ((same (held-equal-form a ty b ty)))
                       (if (string= name "eq") same `(not ,same)))))
      ("as_ref" (builtin :ref nil (list :ref nil inner) (rc) `(rc-cell-value ,rc)))
      ;; compared as what they point to; and an Rc, not what it points to, comes back
      ("cmp" (and (ordered-p inner)
                  (builtin :ref (list (list :ref nil ty)) (ordering-type) (a b)
                    (held-order-form :cmp a ty b ty))))
      ("partial_cmp" (and (orderable-p inner)
                          (builtin :ref (list (list :ref nil ty)) (list :option (ordering-type)) (a b)
                            (partial-cmp-form a ty b ty))))
      (("max" "min") (and (ordered-p inner)
                          (builtin :value (list ty) ty (a b)
                            (let ((less (held-less-form 'b ty 'a ty)))
                              `(let ((a ,a) (b ,b))
                                 (if ,(if (string= name "max") less `(not ,less))
                                     (progn ,(drop-form 'b ty) a)
                                     (progn ,(drop-form 'a ty) b))))))))))

(defun weak-method (ty name)
  (let ((inner (third ty))
        (rc (if (eq (second ty) 'sync-weak) 'arc 'rc)))
    (string-case name
      ("upgrade" (rt :ref nil (list :option (list :std rc inner)) 'weak-upgrade))
      ("clone" (rt :ref nil ty 'weak-clone))
      ("strong_count" (rt :ref nil :usize 'weak-strong-count))
      ("weak_count" (rt :ref nil :usize 'weak-weak-count))
      ("ptr_eq" (rt :ref (list (list :ref nil ty)) :bool 'weak-ptr-eq)))))

;;; ------------------------------------------------------------------
;;; RefCell<T> and Cell<T>
;;;
;;; `borrow()` gives a `Ref<T>`, and `borrow_mut()` a `RefMut<T>`: guards,
;;; which are used as a `&T` and a `&mut T` are, and which the RefCell counts.
;;; The borrow is over when the guard is dropped, and a borrow that cannot be
;;; had meanwhile is a panic. A guard has no methods of its own: whatever it
;;; is asked, what it has borrowed answers. See rt-rc.lisp.

(defun inner-mut-form (cell inner)
  "The `&mut` to what the RefCell or Cell computed by CELL holds, a value of the type INNER."
  (if (container-type-p inner)
      `(ref-cell-value ,cell)
      `(let ((cell ,cell)) (locative (ref-cell-value cell)))))

(defun held-method (ty name counted)
  "What a RefCell and a Cell both do. COUNTED: TY is a RefCell, which is
asked first whether what it holds has been lent out."
  (let ((inner (third ty)))
    (flet ((default ()
             (unless (has-default-p inner)
               (rust-error nil "`.take()` needs a type with a `Default`, and `~A` has none"
                           (type-string inner)))
             (default-form inner)))
      (string-case name
        ("into_inner" (builtin :value nil inner (cell) `(ref-cell-value ,cell)))
        ("get_mut" (builtin :mut nil (list :ref t inner) (cell) (inner-mut-form cell inner)))
        ("replace" (builtin :ref (list inner) inner (cell value)
                     (if counted
                         `(ref-cell-replace ,cell ,value)
                         `(let ((cell ,cell)) (shiftf (ref-cell-value cell) ,value)))))
        ("take" (asking (builtin :ref nil inner (cell) ; (in an `impl<T: Default> Cell<T>`)
                          (if counted
                              `(ref-cell-replace ,cell ,(default))
                              `(let ((cell ,cell)) (shiftf (ref-cell-value cell) ,(default)))))
                        :impl (list inner "Default")))
        ("swap" (builtin :ref (list (list :ref nil ty)) :unit (a b)
                  (if counted
                      `(ref-cell-swap ,a ,b)
                      `(let ((a ,a) (b ,b)) (rotatef (ref-cell-value a) (ref-cell-value b)) nil))))))))

(defun ref-cell-method (ty name)
  (let ((inner (third ty)))
    (flet ((lent (kind) (setf (crate-drops *crate*) t) (list :std kind inner))) ; see drops.lisp
      (string-case name
        ("borrow" (rt :ref nil (lent 'cell-ref) 'cell-borrow))
        ("borrow_mut" (rt :ref nil (lent 'cell-mut) 'cell-borrow-mut))
        ("try_borrow" (rt :ref nil (list :result (lent 'cell-ref) :borrow-error) 'cell-try-borrow))
        ("try_borrow_mut"
         (rt :ref nil (list :result (lent 'cell-mut) :borrow-mut-error) 'cell-try-borrow-mut))
        (t (held-method ty name t))))))

(defun cell-method (ty name)
  (let ((inner (third ty)))
    (string-case name
      ("get" (asking (builtin :ref nil inner (cell) ; (in an `impl<T: Copy> Cell<T>`)
                       (if (needs-copy-p inner)
                           `(copy-value (ref-cell-value ,cell))
                           `(ref-cell-value ,cell)))
                     :impl (list inner "Copy")))
      ("set" (builtin :ref (list inner) :unit (cell value)
               (if (needs-drop-p inner) ; what was there is dropped
                   `(let ((cell ,cell) (value ,value))
                      ,(drop-form '(shiftf (ref-cell-value cell) value) inner))
                   `(progn (setf (ref-cell-value ,cell) ,value) nil))))
      (t (held-method ty name nil)))))

;;; ------------------------------------------------------------------
;;; Rc::new() and the like

(defun rc-function (segs targs)
  "The associated function of Rc, Arc, Weak, RefCell or Cell that the path SEGS names."
  (when (and (cdr segs)
             (member (nth (- (length segs) 2) segs) '("Rc" "Arc" "Weak") :test #'string=))
    (setf (crate-drops *crate*) t))     ; see drops.lisp
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (module (if (> n 2) (nth (- n 3) segs) (and head (imported-module head))))
         (inner (or (first targs) (fresh))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit))
           (by-locative () (not (container-type-p inner))))
      (cond ((member head '("Rc" "Arc") :test #'equal)
             (let* ((arc (equal head "Arc"))
                    (ty (list :std (if arc 'arc 'rc) inner))
                    (ref (list :ref nil ty))
                    (mut (list :ref t ty)))
               (string-case last
                 (("new" "from") (fn (list inner) ty (lambda (value) `(make-rc ,value))))
                 ("clone" (fn (list ref) ty (lambda (rc) `(rc-clone ,rc))))
                 ("strong_count" (fn (list ref) :usize (lambda (rc) `(rc-cell-strong ,rc))))
                 ("weak_count" (fn (list ref) :usize (lambda (rc) `(rc-cell-weak ,rc))))
                 ("ptr_eq" (fn (list ref ref) :bool (lambda (a b) `(eq ,a ,b))))
                 ("downgrade" (fn (list ref) (list :std (if arc 'sync-weak 'weak) inner)
                                  (lambda (rc) `(rc-downgrade ,rc))))
                 ("try_unwrap" (fn (list ty) (list :result inner ty) (lambda (rc) `(rc-try-unwrap ,rc))))
                 ("into_inner" (fn (list ty) (list :option inner) (lambda (rc) `(rc-into-inner ,rc))))
                 ("unwrap_or_clone" (asking
                                     (fn (list ty) inner
                                         (lambda (rc) `(rc-unwrap-or-clone ,rc ,@(clone-how inner))))
                                     :receiver (list inner "Clone")))
                 ("get_mut" (fn (list mut) (list :option (list :ref t inner))
                                (lambda (place) `(rc-get-mut ,place ,(by-locative)))))
                 ;; (rustc asks `CloneToUninit`, which is what is Clone)
                 ("make_mut" (asking
                              (fn (list mut) (list :ref t inner)
                                  (lambda (place)
                                    `(rc-make-mut ,place ,(by-locative) ,@(clone-how inner))))
                              :receiver (list inner "Clone"))))))
            ((equal head "Weak")
             (let* ((sync (equal module "sync"))
                    (ty (list :std (if sync 'sync-weak 'weak) inner))
                    (ref (list :ref nil ty)))
               (string-case last
                 ("new" (fn nil ty (lambda () '(make-weak-ref))))
                 ("clone" (fn (list ref) ty (lambda (weak) `(weak-clone ,weak))))
                 ("upgrade" (fn (list ref) (list :option (list :std (if sync 'arc 'rc) inner))
                                (lambda (weak) `(weak-upgrade ,weak))))
                 ("ptr_eq" (fn (list ref ref) :bool (lambda (a b) `(weak-ptr-eq ,a ,b)))))))
            ((equal head "RefCell")
             (string-case last
               (("new" "from") (fn (list inner) (list :std 'ref-cell inner)
                                   (lambda (value) `(make-ref-cell ,value))))))
            ((equal head "Cell")
             (string-case last
               (("new" "from") (fn (list inner) (list :std 'cell inner)
                                   (lambda (value) `(make-ref-cell ,value))))))))))
