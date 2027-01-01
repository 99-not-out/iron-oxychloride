;;;; rt-futures.lisp -- std::task: what wakes a future
;;;;
;;;; A future is polled with a Context, and that has a Waker in it and nothing
;;;; else: a Context is its Waker here. A Waker is an owner of the Arc that it
;;;; was made from, of a type that it does not say, and knows the two functions
;;;; that the type's `impl Wake` has. Lisp makes one of a function of its own:
;;;; FUNCTION-WAKER.

(in-package :clrust.runtime)

(defstruct (waker (:constructor make-waker (arc wake wake-by-ref)) (:copier nil))
  arc                                   ; NIL of one that wakes nothing
  (wake nil :type (or function null))   ; which takes the Arc, and is its owner then
  (wake-by-ref nil :type (or function null)))

(sb-ext:define-load-time-global **idle-waker** (make-waker nil nil nil))

(defun waker-noop ()
  "`Waker::noop()`: what it wakes is nothing."
  **idle-waker**)

;;; (one that is cloned is the same one again, whose Arc has an owner more)
(defun waker-clone (waker)
  "`Waker::clone`."
  (let ((arc (waker-arc waker)))
    (when arc (rc-clone arc)))
  waker)

(defun waker-drop (waker)
  (let ((arc (waker-arc waker)))
    (when arc (rc-release arc)))
  nil)

(defun waker-wake-up (waker)
  "`Waker::wake`, which takes the WAKER that it is called on."
  (let ((wake (waker-wake waker)))
    (when wake (funcall wake (waker-arc waker))))
  nil)

(defun waker-wake-up-by-ref (waker)
  "`Waker::wake_by_ref`."
  (let ((wake (waker-wake-by-ref waker)))
    (when wake (funcall wake (waker-arc waker))))
  nil)

(defun waker-will-wake (waker other)
  "`Waker::will_wake`: do the two wake the same?"
  (eq (waker-arc waker) (waker-arc other)))

(register-impl 'waker :clone 'waker-clone)
(setf (get 'waker 'dropped-by) #'waker-drop
      (get :waker 'debug-writer)
      (lambda (waker stream indent)
        (declare (ignore waker indent))
        (write-string "Waker { .. }" stream))
      (get :context 'debug-writer)
      (lambda (waker stream indent)
        (write-items stream indent "Context" "}"
                     (list (debug-item waker :waker "waker"))
                     :braces t)))
