;;;; builtins-once.lisp -- OnceLock, OnceCell, LazyLock, LazyCell and Once:
;;;; what the compiler knows
;;;;
;;;; `OnceLock<T>` is (:std once-lock T), `OnceCell<T>` (:std once-cell T):
;;;; one thing at run time. `LazyLock<T>` is (:std lazy-lock T) and
;;;; `LazyCell<T>` (:std lazy-cell T), which are looked through as an Rc is:
;;;; see POINTEE. A Once is an opaque type. rt-once.lisp does the work.

(in-package :clrust.compiler)

;;; Their methods are declared in src/library/std/cell.rs and sync.rs.

(defemit ("std::sync::OnceLock::get_mut" "std::cell::OnceCell::get_mut") ((inner "T")) (cell)
  (if (lent-in-place-p inner) `(once-get-mut ,cell) `(once-get ,cell)))

(defemit "std::sync::LazyLock::new" () (make) `(make-lazy ,make "LazyLock"))
(defemit "std::cell::LazyCell::new" () (make) `(make-lazy ,make "LazyCell"))
