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
;;;;
;;;; Each of these is made under a lock, and looked at without it once it has
;;;; been made. So what says that it has been made is put there as a store
;;;; with Release puts it, and read as a load with Acquire reads it (see
;;;; RELEASED and ACQUIRED, in rt-sync.lisp): a thread that finds the thing
;;;; made finds all that the closure did in making it.

(in-package :clrust.runtime)

(defstruct (once-cell (:include ref-cell (value '%unset))
                      (:constructor make-once-cell (&optional (value '%unset)))
                      (:copier nil))
  (lock (sb-thread:make-mutex :name "a OnceLock")))

(declaim (inline once-unset-p))
(defun once-unset-p (cell) (eq (ref-cell-value cell) '%unset))

(defun once-get (cell)
  "OnceLock::get => the Option"
  (let ((value (acquired (ref-cell-value cell))))
    (if (eq value '%unset) :none (some value))))

(defun once-get-mut (cell)
  "OnceLock::get_mut, of a value that a `&mut` cannot simply be: => the
Option, of a locative to where the value is kept."
  (if (once-unset-p cell) :none (some (locative (ref-cell-value cell)))))

(defun once-set (cell value)
  "OnceLock::set => Ok(()), or Err(VALUE) if something was there already."
  (sb-thread:with-mutex ((once-cell-lock cell))
    (cond ((once-unset-p cell)
           (released (ref-cell-value cell) value)
           (ok nil))
          (t (err value)))))

(defun once-get-or-init (cell make)
  "OnceLock::get_or_init: what CELL holds, which MAKE is called for if it
holds nothing yet. Another thread that comes meanwhile waits, and finds it
there. MAKE is dropped."
  (when (eq (acquired (ref-cell-value cell)) '%unset)
    (sb-thread:with-mutex ((once-cell-lock cell))
      (when (once-unset-p cell)
        (released (ref-cell-value cell) (funcall make))))
    (yield-output))
  (drop-value make)
  (ref-cell-value cell))

(defun once-clone (cell &optional (how t))
  "OnceCell::clone: a cell of its own, with a clone of what CELL holds, made
as HOW says (see CLONE-AS); or with nothing in it."
  (let ((value (acquired (ref-cell-value cell))))
    (if (eq value '%unset) (make-once-cell) (make-once-cell (clone-as value how)))))

(defun once-equal (a b &optional (test #'rust-equal))
  "`==` of two cells that are filled once: of what they hold, by TEST, where
both hold something."
  (let ((mine (acquired (ref-cell-value a))) (theirs (acquired (ref-cell-value b))))
    (cond ((eq mine '%unset) (eq theirs '%unset))
          ((eq theirs '%unset) nil)
          (t (and (funcall test mine theirs) t)))))

(setf (get 'once-cell 'rust-impls) (list :eq 'once-equal :clone 'once-clone))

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
            (released (lazy-held lazy)
                      (unwind-protect (funcall init)
                        (drop-value init)))))
        (lazy-held lazy))
    (yield-output)))

(declaim (inline lazy-value))
(defun lazy-value (lazy)
  "What LAZY holds: `*lazy`."
  (let ((held (acquired (lazy-held lazy))))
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
  (state nil)                           ; T once its closure has been called and has returned;
                                        ; :POISONED if that one panicked; NIL until then
  (lock (sb-thread:make-mutex :name "a Once")))

(defun once-completed-p (once)
  "Once::is_completed"
  (eq (acquired (once-state once)) t))

(defun once-call (once function)
  "Once::call_once: FUNCTION is called if nothing was, through ONCE, before;
and is dropped, called or not. A thread that comes while it runs waits until
it is over. If it panics, ONCE is poisoned: nothing was done, and nothing will
be, for to come to it again is a panic."
  (unwind-protect
       (unless (once-completed-p once)
         (sb-thread:with-mutex ((once-lock once))
           (case (once-state once)
             ((t))
             (:poisoned (panic "Once instance has previously been poisoned"))
             (t (let ((state :poisoned))
                  (unwind-protect (progn (funcall function)
                                         (setf state t))
                    (released (once-state once) state))))))
         (yield-output))
    (drop-value function))
  nil)

(setf (get :once 'debug-writer)
      (lambda (once stream indent)
        (declare (ignore once indent))
        (write-string "Once { .. }" stream)))
