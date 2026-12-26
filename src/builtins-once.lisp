;;;; builtins-once.lisp -- OnceLock, OnceCell, LazyLock, LazyCell and Once:
;;;; what the compiler knows
;;;;
;;;; `OnceLock<T>` is (:std once-lock T), `OnceCell<T>` (:std once-cell T):
;;;; one thing at run time. `LazyLock<T>` is (:std lazy-lock T) and
;;;; `LazyCell<T>` (:std lazy-cell T), which are looked through as an Rc is:
;;;; see POINTEE. A Once is an opaque type. rt-once.lisp does the work.

(in-package :clrust)

(defun once-function (segs targs)
  "The associated function of OnceLock, OnceCell, LazyLock, LazyCell or Once
that the path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (inner (or (first targs) (fresh))))
    (flet ((fn (params ret emit &optional keeps) (make-bm nil params ret emit keeps)))
      (string-case head
        (("OnceLock" "OnceCell")
         (let ((ty (list :std (if (equal head "OnceLock") 'once-lock 'once-cell) inner)))
           (string-case last
             ("new" (fn nil ty (lambda () '(make-once-cell))))
             ("from" (fn (list inner) ty (lambda (value) `(make-once-cell ,value)))))))
        (("LazyLock" "LazyCell")
         (let ((ty (list :std (if (equal head "LazyLock") 'lazy-lock 'lazy-cell) inner)))
           (string-case last
             ;; (the closure is the LazyLock's own from here on, to call and to drop)
             ("new" (setf (crate-drops *crate*) t)
                    (fn (list (list :fn nil inner)) ty (lambda (f) `(make-lazy ,f ,head)) :own))
             ("force" (fn (list (list :ref nil ty)) (list :ref nil inner)
                          (lambda (lazy) `(lazy-value ,lazy)))))))
        ("Once"
         (string-case last
           ("new" (fn nil :once (lambda () '(make-once))))))))))

(defun once-method (ty name)
  "The methods of a OnceLock<T>, and of a OnceCell<T>."
  (let ((inner (third ty)))
    (string-case name
      ("get" (rt :ref nil (list :option (list :ref nil inner)) 'once-get))
      ("get_mut" (rt :mut nil (list :option (list :ref t inner))
                     (if (container-type-p inner) 'once-get 'once-get-mut)))
      ("set" (rt :ref (list inner) (list :result :unit inner) 'once-set))
      ("get_or_init" (rt :ref (list (list :fn nil inner)) (list :ref nil inner) 'once-get-or-init))
      ("take" (rt :mut nil (list :option inner) 'once-take))
      ("into_inner" (rt :value nil (list :option inner) 'once-take)))))

(defun call-once-method (name)
  "The methods of a Once."
  (string-case name
    ("call_once" (rt :ref (list (list :fn nil :unit)) :unit 'once-call))
    ("is_completed" (builtin :ref nil :bool (once) `(and (once-done ,once) t)))))
