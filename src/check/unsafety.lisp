;;;; unsafety.lisp -- what only `unsafe` code may do
;;;;
;;;; Rust lets three things be done in an `unsafe` block or an `unsafe fn` and
;;;; nowhere else (E0133): to look behind a raw pointer, to call a function
;;;; that is `unsafe`, and to use a `static mut` (to point at one is not to use
;;;; it). Nothing here is the more dangerous for being done outside of one: a
;;;; pointer is looked behind with as much care wherever that is
;;;; (docs/adr/0037). But a program that Rust refuses is not Rust, and is
;;;; refused here too.
;;;;
;;;; A body is gone over once its types are known, as it is written: what is
;;;; generic is not gone over again for each set of types that it is used with.
;;;; A closure is `unsafe` code where the code around it is; a function that is
;;;; written inside another is a function of its own.

(in-package :clrust.compiler)

(defun fsig-unsafe-p (sig)
  "Is the function with the signature SIG `unsafe` to call, in this crate?"
  (case (fsig-unsafe sig)
    ((nil) nil)
    (:since-2024 (and *crate* (>= (crate-edition *crate*) 2024)))
    (t t)))

(defun unsafe-callee (node)
  "What the call NODE calls, if that is `unsafe` to call: its signature, or T
of an `unsafe fn(..)` that is a value. NIL of a call that is safe."
  (let ((sig (info node (if (eq (car node) :method-call) :callee :fsig))))
    (cond ((fsig-p sig) (and (fsig-unsafe-p sig) sig))
          ((and (eq (car node) :call) (not (eq (car (second node)) :path)))
           (unsafe-fn-type-p (ty-of (second node))))
          ((eq (car node) :call) (unsafe-fn-type-p (ty-of (second node)))))))

(defun callee-said (sig)
  "How rustc names the function with the signature SIG, or nearly: one of a
type of the library's by the type, `Rc::<T>::from_raw`, and one that a raw
pointer has by the impl it is in."
  (let* ((name (fsig-name sig))
         (parts (uiop:split-string name :separator ":"))
         (type (and (> (length parts) 4) (string= (first parts) "std") (car (last parts 3)))))
    (when (and type (plusp (length type)) (upper-case-p (char type 0)))
      (return-from callee-said
        (format nil "~A::~A~A" type
                (cond ((string= type "Vec") "<T, A>::")
                      ((or (find type *std-generics* :key #'second :test #'equal)
                           (string= type "Box") (string= type "NonNull"))
                       "<T>::")
                      (t ""))
                (car (last parts)))))
    (loop for (kind . said) in '(("const-ptr::" . "std::ptr::const_ptr::<impl *const T>::")
                                 ("mut-ptr::" . "std::ptr::mut_ptr::<impl *mut T>::"))
          when (uiop:string-prefix-p kind name)
            return (concatenate 'string said (subseq name (length kind)))
          finally (return name))))

(defun check-transmute (node)
  "Say of the call NODE, if it is one of `mem::transmute`, that what it is
given and what it is to give are not as large as each other: E0512. Of a type
parameter nobody knows how large it is, and only itself is as large."
  (let ((sig (and (eq (car node) :call) (info node :fsig))))
    (when (and (fsig-p sig) (equal (fsig-name sig) "std::mem::transmute")
               (fsig-params sig))
      (let ((from (resolve (first (fsig-params sig)))) (to (resolve (fsig-ret sig))))
        (flet ((size (ty) (first (type-layout ty)))
               (param-p (ty) (eq (type-head ty) :param)))
          (when (and (not (equal from to))
                     (or (param-p from) (param-p to)
                         (and (size from) (size to) (/= (size from) (size to)))))
            (coded-error (expr-start (second node)) "E0512"
                         "cannot transmute between types of different sizes, or ~
                          dependently-sized types")))))))

(defun check-unsafety (body &optional unsafe)
  "Say what is done in BODY that only `unsafe` code may do, where the code is
not that: E0133, at each thing that is. BODY is an expression whose types are
known, or a list of statements; UNSAFE is true of the body of an `unsafe fn`."
  (labels ((refused (node what)
             (coded-error (expr-start node) "E0133"
                          "~A is unsafe and requires unsafe function or block" what))
           (walk (node unsafe)
             (when (consp node)
               (case (car node)
                 (:item (return-from walk nil))
                 ;; `&raw const *p` and `&raw mut STATIC` look at nothing
                 (:ref (when (fourth node)
                         (let ((place (third node)))
                           (if (and (eq (car place) :unary) (eq (second place) :deref))
                               (return-from walk (walk (third place) unsafe))
                               (loop while (eq (car place) :field) do (setf place (second place))))
                           (when (info place :gvar) (return-from walk nil)))))
                 (:block (setf unsafe (or unsafe (eq (fourth node) t))))
                 (:unary
                  (when (and (not unsafe) (eq (second node) :deref)
                             (eq (type-head (prune (ty-of (third node)))) :ptr))
                    (refused node "dereference of raw pointer")))
                 (:path
                  (let ((gvar (and (not unsafe) (info node :gvar))))
                    (when (and gvar (gvar-mutable gvar))
                      (refused node "use of mutable static"))))
                 ((:call :method-call)
                  (let ((callee (and (not unsafe) (unsafe-callee node))))
                    (when callee
                      (refused node (format nil "call to unsafe function~@[ `~A`~]"
                                            (and (fsig-p callee) (callee-said callee))))))
                  (check-transmute node)))
               (loop for tail on node
                     while (consp tail)
                     do (walk (car tail) unsafe)))))
    (walk body unsafe)))
