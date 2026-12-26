;;;; rt-once.lisp -- what is made once: OnceLock and OnceCell, LazyLock and
;;;; LazyCell, and Once
;;;;
;;;; A OnceLock is a cell that is empty until something is put in it, and
;;;; holds that from then on. Here it is a RefCell with a lock beside it: so
;;;; it is dropped, and what it holds with it, as a RefCell is. A OnceCell is
;;;; the same thing; only the compiler knows that one thread keeps it.
;;;;
;;;; A LazyLock has a closure, until it is first looked at, and what the
;;;; closure made from then on. Looking at it is a dereference, `*TABLE` or
;;;; `TABLE.len()`: the compiler writes LAZY-VALUE wherever it looks through
;;;; one, as it writes RC-CELL-VALUE to look through an Rc. See POINTEE.

(in-package :clrust)

(defstruct (once-cell (:include ref-cell (value '%unset))
                      (:constructor make-once-cell (&optional (value '%unset)))
                      (:copier nil))
  (lock (sb-thread:make-mutex :name "a OnceLock")))

(declaim (inline once-unset-p))
(defun once-unset-p (cell) (eq (ref-cell-value cell) '%unset))

(defun once-get (cell)
  "OnceLock::get => the Option"
  (if (once-unset-p cell) :none (some (ref-cell-value cell))))

(defun once-get-mut (cell)
  "OnceLock::get_mut, of a value that a `&mut` cannot simply be: => the
Option, of a locative to where the value is kept."
  (if (once-unset-p cell) :none (some (locative (ref-cell-value cell)))))

(defun once-set (cell value)
  "OnceLock::set => Ok(()), or Err(VALUE) if something was there already."
  (sb-thread:with-mutex ((once-cell-lock cell))
    (cond ((once-unset-p cell)
           (setf (ref-cell-value cell) value)
           (ok nil))
          (t (err value)))))

(defun once-get-or-init (cell make)
  "OnceLock::get_or_init: what CELL holds, which MAKE is called for if it
holds nothing yet. Another thread that comes meanwhile waits, and finds it
there. MAKE is dropped."
  (when (once-unset-p cell)
    (sb-thread:with-mutex ((once-cell-lock cell))
      (when (once-unset-p cell)
        (setf (ref-cell-value cell) (funcall make))))
    (yield-output))
  (drop-value make)
  (ref-cell-value cell))

(defun once-take (cell)
  "OnceLock::take, and into_inner => the Option; CELL is left empty."
  (sb-thread:with-mutex ((once-cell-lock cell))
    (let ((value (shiftf (ref-cell-value cell) '%unset)))
      (if (eq value '%unset) :none (some value)))))

(defun write-once (name value type stream indent)
  "{:?} of a OnceLock, a LazyLock and the like: NAME, and in brackets what is there."
  (write-items stream indent (format nil "~A(" name) ")"
               (list (if (eq value '%unset)
                         (cons nil (lambda (stream indent)
                                     (declare (ignore indent))
                                     (write-string "<uninit>" stream)))
                         (debug-item value (third type))))))

(dolist (entry '((once-lock . "OnceLock") (once-cell . "OnceCell")))
  (let ((name (cdr entry)))
    (setf (get (car entry) 'debug-writer)
          (lambda (cell type stream indent)
            (write-once name (ref-cell-value cell) type stream indent)))))

;;; ------------------------------------------------------------------
;;; LazyLock, LazyCell

(defstruct (lazy (:constructor make-lazy (init name)) (:copier nil))
  (held '%unset)                        ; what INIT made
  init                                  ; the closure, until it is called
  name                                  ; "LazyLock" or "LazyCell", for what is said of it
  (lock (sb-thread:make-mutex :name "a LazyLock")))

(defun lazy-force (lazy)
  "Have LAZY make what it holds, unless another thread has by now. A closure
that panicked leaves it with nothing, for good: to look again is a panic."
  (multiple-value-prog1
      (sb-thread:with-mutex ((lazy-lock lazy))
        (when (eq (lazy-held lazy) '%unset)
          (let ((init (shiftf (lazy-init lazy) nil)))
            (unless init
              (panic "~A instance has previously been poisoned" (lazy-name lazy)))
            (setf (lazy-held lazy)
                  (unwind-protect (funcall init)
                    (drop-value init)))))
        (lazy-held lazy))
    (yield-output)))

(declaim (inline lazy-value))
(defun lazy-value (lazy)
  "What LAZY holds: `*lazy`."
  (let ((held (lazy-held lazy)))
    (if (eq held '%unset) (lazy-force lazy) held)))

(defun lazy-release (lazy how)
  "LAZY's owner is done with it: what it made is dropped, as HOW says, or the
closure that never was called."
  (let ((held (lazy-held lazy)) (init (lazy-init lazy)))
    (cond ((not (eq held '%unset)) (drop-as held how))
          (init (drop-value init))))
  nil)

(setf (get 'lazy 'dropped-by) (lambda (lazy) (lazy-release lazy t)))

(dolist (kind '(lazy-lock lazy-cell))
  (setf (get kind 'debug-writer)
        (lambda (lazy type stream indent)
          (write-once (lazy-name lazy) (lazy-held lazy) type stream indent))))

;;; ------------------------------------------------------------------
;;; Once

(defstruct (once (:constructor make-once ()) (:copier nil))
  (done nil)
  (lock (sb-thread:make-mutex :name "a Once")))

(defun once-call (once function)
  "Once::call_once: FUNCTION is called if nothing was, through ONCE, before;
and is dropped. A thread that comes while it runs waits until it is over."
  (unless (once-done once)
    (sb-thread:with-mutex ((once-lock once))
      (unless (once-done once)
        (funcall function)
        (setf (once-done once) t)))
    (yield-output))
  (drop-value function)
  nil)

(setf (get :once 'debug-writer)
      (lambda (once stream indent)
        (declare (ignore once indent))
        (write-string "Once { .. }" stream)))
