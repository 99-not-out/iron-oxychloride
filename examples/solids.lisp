;;;; solids.lisp -- a Rust trait is a generic function, so Lisp can join in.
;;;;
;;;; The Rust half is examples/solids.rs. Load this from the Lisp REPL, or
;;;; compile it with C-c C-k in Emacs, and then run (solid-tour):
;;;;
;;;;   (load "examples/solids.lisp")

(in-package :rust-user)

;;; The Rust: trait Solid, with Sphere, Brick and f64 implementing it.
(rust:load #.(merge-pathnames "solids.rs" (or *compile-file-truename* *load-truename*)))

;;; 1. A Lisp class implements the Rust trait. No `impl` block: it defines
;;;    methods. `describe` it does not define, so it gets Rust's default.

(defclass cylinder ()
  ((radius :initarg :radius :reader radius)
   (height :initarg :height :reader height)))

(defmethod solid.volume ((c cylinder))
  (* pi (radius c) (radius c) (height c)))

(defmethod solid.name ((c cylinder))
  "cylinder")

;;; 2. Not only classes. Every Lisp list is a Solid now, and NIL too.

(defmethod solid.volume ((solids list))
  (reduce #'+ solids :key #'solid.volume :initial-value 0d0))

(defmethod solid.name ((solids list))
  (format nil "stack of ~D" (length solids)))

;;; 3. Method combination. Rust cannot wrap an impl it did not write; CLOS
;;;    can. While *SCALE* is bound, every sphere is that much bigger, to
;;;    Rust callers as well.

(defvar *scale* 1)

(defmethod solid.volume :around ((s sphere))
  (* (expt *scale* 3) (call-next-method)))

;;; 4. A trait's implementations can be listed, which Rust cannot do either.
;;;    (DESCRIBE does as much: try (describe 'solid.volume). The DYN-BOX in
;;;    the list is how a value that is not a struct travels as a `dyn Solid`:
;;;    it carries the f64, and the name of its Rust type.)

(defun implementors (generic-function)
  "The classes with a method of their own on GENERIC-FUNCTION."
  (sort (loop for method in (sb-mop:generic-function-methods generic-function)
              for class = (first (sb-mop:method-specializers method))
              when (and (null (method-qualifiers method)) (typep class 'class))
                collect (class-name class))
        #'string<))

(defun solid-tour ()
  (let* ((can (make-instance 'cylinder :radius 1d0 :height 2d0))
         (ball (make-sphere :radius 1d0))
         (everything (concatenate 'vector (shelf) (list can (list ball can)))))
    (format t "~&Rust's own solids~%")
    (loop for solid across (shelf) do (format t "  ~A~%" (label solid)))
    (format t "a Lisp class, through Rust's default method and Rust's label()~%")
    (format t "  ~A~%" (label can))
    (format t "a list of solids is a solid~%")
    (format t "  ~A~%" (label (list ball can)))
    (format t "Rust adds them all up: ~,2F~%" (total-volume everything))
    (format t "the largest on Rust's shelf is the ~A; with every sphere doubled, it is the ~A~%"
            (solid.name (largest (shelf)))
            (let ((*scale* 2)) (solid.name (largest (shelf)))))
    (format t "who implements Solid? ~{~(~A~)~^, ~}~%" (implementors #'solid.volume))
    ;; the standard library's traits are there as well
    (let ((price (make-money :pence 1250)))
      (format t "impl Display is what ~~A prints: ~A; ~~S prints ~S~%" price price)
      (format t "an operator is a function: ~A~%" (money.add.add price (money.from<i64>.from 3))))))
