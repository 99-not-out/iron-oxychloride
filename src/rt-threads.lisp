;;;; rt-threads.lisp -- std::thread at run time
;;;;
;;;; A Rust thread is a Lisp thread. What it was started to do is a closure
;;;; that is the thread's own: it is called there, once, and what it took with
;;;; it is dropped there when it is done. A panic ends the thread and nothing
;;;; else: it is reported as the main thread's would be, and whoever joins the
;;;; thread gets an Err.
;;;;
;;;; A new Lisp thread sees the global value of every special variable, not
;;;; what the thread that started it had bound. So what a program can tell
;;;; from -- where it prints to and reads from, its arguments -- is handed
;;;; over when a thread is started.

(in-package :clrust)

(defstruct (rust-thread (:constructor make-rust-thread (id &optional name)) (:copier nil))
  (id 0 :type fixnum :read-only t)      ; its ThreadId
  (name nil :read-only t)               ; a string, for one that was given a name
  (lock (sb-thread:make-mutex :name "thread") :read-only t)
  (wake (sb-thread:make-waitqueue) :read-only t)
  (token nil)                           ; `unpark` was called, and no `park` has used it up
  (state :running)                      ; :DONE when it is
  (result nil)                          ; (ok value) or (err payload), from when it is done
  (unowned nil))                        ; its JoinHandle was dropped: (how its value is dropped)

;;; What `thread::spawn` gives: the one way to wait for the thread.
(defstruct (join-handle (:constructor make-join-handle (thread)) (:copier nil))
  (thread nil :read-only t))

;;; What a thread that panicked leaves for whoever joins it: a `Box<dyn Any + Send>`.
(defstruct (panic-payload (:constructor make-panic-payload (message)) (:copier nil))
  (message nil :read-only t))

(defstruct (thread-builder (:constructor make-thread-builder ()) (:copier nil))
  name)

(sb-ext:define-load-time-global **main-thread** (make-rust-thread 1 "main")
  "The thread that nothing of Rust's started.")

(declaim (type fixnum **thread-ids**))
(sb-ext:defglobal **thread-ids** 1
  "The ThreadId given out last.")

(sb-ext:define-load-time-global **lisp-threads**
    (make-hash-table :test 'eq :weakness :key :synchronized t)
  "For each Lisp thread that Rust did not start and that has asked who it
is: its RUST-THREAD.")

(defvar *this-thread* nil
  "In a thread that `thread::spawn` started: its RUST-THREAD. And while the
`main` of a program runs: the main thread's, whichever Lisp thread that is.")

(defun next-thread-id ()
  (1+ (sb-ext:atomic-incf **thread-ids**)))

(defvar *panicking* nil
  "True in a thread that is on its way out with a panic: what it holds is
being dropped. A Mutex that it had locked is poisoned by that.")

(defun current-thread ()
  "thread::current(). A Lisp thread that Rust did not start is a thread to
Rust all the same: the one that the Lisp itself started in is `main`, and any
other has its Lisp name and a ThreadId of its own."
  (or *this-thread*
      (let ((me sb-thread:*current-thread*))
        (cond ((eq me (sb-thread:main-thread)) **main-thread**)
              ((gethash me **lisp-threads**))
              (t (let ((name (sb-thread:thread-name me)))
                   (setf (gethash me **lisp-threads**)
                         (make-rust-thread (next-thread-id)
                                           (and name (coerce name 'simple-string))))))))))

(defun thread-panicking () (and *panicking* t))

(defun report-thread-panic (condition)
  "Say on standard error that this thread has panicked, as is said of the
main thread; in one piece, so that nothing another thread says gets into it."
  (let ((text (if (typep condition 'rust-panic)
                  (princ-to-string condition)
                  (format nil "thread '~A' panicked:~%~A"
                          (or (rust-thread-name (current-thread)) "<unnamed>")
                          condition))))
    (ignore-errors
     (write-string (format nil "~&~A~%" text) *error-output*)
     (force-output *error-output*)))
  nil)

(defun thread-outcome (function)
  "Call FUNCTION, as the whole of what a thread does, and drop it. => (ok its
value); or, if it panicked, (err what it panicked with). The panic is reported
first, and then what the thread held is dropped on the way out."
  (block nil
    (handler-bind ((error (lambda (e)
                            (report-thread-panic e)
                            (setf *panicking* t)
                            (return (err (make-panic-payload
                                          (if (typep e 'rust-panic)
                                              (panic-message e)
                                              (princ-to-string e))))))))
      (ok (unwind-protect (funcall function)
            (drop-value function))))))

(defun thread-finish (thread outcome)
  "THREAD is done, with OUTCOME. Whoever is waiting for it is told."
  (yield-output)
  (let ((unowned nil))
    (sb-thread:with-mutex ((rust-thread-lock thread))
      (setf unowned (rust-thread-unowned thread)
            (rust-thread-result thread) (if (and unowned (ok-p outcome)) nil outcome)
            (rust-thread-state thread) :done)
      (sb-thread:condition-broadcast (rust-thread-wake thread)))
    ;; nobody will ask for what it hands back
    (when (and unowned (ok-p outcome))
      (drop-as (ok-value outcome) (first unowned))))
  nil)

(defun thread-spawn (function &optional name)
  "thread::spawn(f) => a JoinHandle. FUNCTION is the new thread's from here on."
  (share-output)
  (yield-output)
  (let ((thread (make-rust-thread (next-thread-id)
                                  (and name (coerce name 'simple-string))))
        (out *standard-output*)
        (err *error-output*)
        (in *standard-input*)
        (args *args*)
        (package *package*))
    (sb-thread:make-thread
     (lambda ()
       (let ((*standard-output* out)
             (*error-output* err)
             (*standard-input* in)
             (*args* args)
             (*package* package)
             (*this-thread* thread)
             (*panicking* nil)
             (outcome (err (make-panic-payload "the thread was stopped"))))
         (unwind-protect (setf outcome (thread-outcome function))
           (thread-finish thread outcome))))
     :name (rust-thread-name thread))
    (make-join-handle thread)))

(defun thread-wait (thread)
  "Wait until THREAD is done. Its lock is held."
  (loop while (eq (rust-thread-state thread) :running)
        do (sb-thread:condition-wait (rust-thread-wake thread) (rust-thread-lock thread))))

(defun thread-join (handle)
  "JoinHandle::join => Ok(what the thread handed back), or Err(what it panicked with)."
  (yield-output)
  (let ((thread (join-handle-thread handle)))
    (sb-thread:with-mutex ((rust-thread-lock thread))
      (thread-wait thread)
      (shiftf (rust-thread-result thread) nil))))

(defun thread-finished-p (handle)
  "JoinHandle::is_finished"
  (not (eq (rust-thread-state (join-handle-thread handle)) :running)))

(defun join-handle-release (handle how)
  "HANDLE is dropped, and nobody has joined its thread: the thread goes on by
itself. What it hands back, which nobody will ask for now, is dropped as HOW
says: here, if the thread is done, and by the thread when it is."
  (let ((thread (join-handle-thread handle)) (left nil))
    (sb-thread:with-mutex ((rust-thread-lock thread))
      (cond ((eq (rust-thread-state thread) :running)
             (setf (rust-thread-unowned thread) (list how)))
            ((ok-p (rust-thread-result thread))
             (setf left (shiftf (rust-thread-result thread) nil)))))
    (when left (drop-as (ok-value left) how)))
  nil)

;;; (dropped by Lisp code, or as part of something whose type nobody gave)
(setf (get 'join-handle 'dropped-by) (lambda (handle) (join-handle-release handle t)))

(defun thread-yield ()
  "thread::yield_now()"
  (yield-output)
  (sb-thread:thread-yield)
  nil)

(defun deadline-after (nanoseconds)
  "The time, as GET-INTERNAL-REAL-TIME tells it, that is NANOSECONDS from now."
  (+ (get-internal-real-time)
     (ceiling (* nanoseconds internal-time-units-per-second) 1000000000)))

(defun wait-on (queue mutex &optional deadline)
  "Wait on QUEUE to be woken, with MUTEX held; and no later than DEADLINE, if
there is one. MUTEX is held again afterwards. => false, without waiting, if
DEADLINE has passed: so whoever waits looks again at what it waits for each
time, and gives up when this says to."
  (cond ((null deadline) (sb-thread:condition-wait queue mutex) t)
        (t (let ((left (- deadline (get-internal-real-time))))
             (and (plusp left)
                  (progn
                    ;; (when the time runs out, SBCL may come back without the mutex)
                    (unless (sb-thread:condition-wait
                             queue mutex :timeout (/ left internal-time-units-per-second))
                      (unless (sb-thread:holding-mutex-p mutex)
                        (sb-thread:grab-mutex mutex)))
                    t))))))

(defun thread-park (&optional nanoseconds)
  "thread::park(), and park_timeout(): wait until somebody unparks this
thread, or has done since it last parked, or the time is up."
  (yield-output)
  (let ((me (current-thread))
        (deadline (and nanoseconds (deadline-after nanoseconds))))
    (sb-thread:with-mutex ((rust-thread-lock me))
      (loop until (rust-thread-token me)
            while (wait-on (rust-thread-wake me) (rust-thread-lock me) deadline))
      (setf (rust-thread-token me) nil)))
  nil)

(defun thread-unpark (thread)
  "Thread::unpark"
  (yield-output)
  (sb-thread:with-mutex ((rust-thread-lock thread))
    (setf (rust-thread-token thread) t)
    (sb-thread:condition-broadcast (rust-thread-wake thread)))
  nil)

(defun thread-builder-named (builder name)
  "Builder::name"
  (setf (thread-builder-name builder) name)
  builder)

(defun thread-builder-spawn (builder function)
  "Builder::spawn => Ok(a JoinHandle)"
  (ok (thread-spawn function (thread-builder-name builder))))

;;; ------------------------------------------------------------------
;;; thread::scope
;;;
;;; The threads started in a scope may borrow from whoever made the scope:
;;; they are all waited for before `thread::scope` returns.

(defstruct (thread-scope (:constructor make-thread-scope ()) (:copier nil))
  (lock (sb-thread:make-mutex :name "scope") :read-only t)
  (threads '()))                        ; those started in it and not waited for yet

(defun scope-spawn (scope function)
  "Scope::spawn => a ScopedJoinHandle"
  (let ((handle (thread-spawn function)))
    (sb-thread:with-mutex ((thread-scope-lock scope))
      (push (join-handle-thread handle) (thread-scope-threads scope)))
    handle))

(defun scope-wait (scope)
  "Wait for every thread that was started in SCOPE, and for those they start
in it meanwhile. => true if one panicked that nobody had joined."
  (yield-output)
  (let ((panicked nil))
    (loop
      (let ((thread (sb-thread:with-mutex ((thread-scope-lock scope))
                      (pop (thread-scope-threads scope)))))
        (unless thread (return))
        (sb-thread:with-mutex ((rust-thread-lock thread))
          (thread-wait thread)
          (when (err-p (rust-thread-result thread))
            (setf panicked t)))))
    panicked))

(defun call-with-thread-scope (function)
  "thread::scope(f): call FUNCTION with a scope to start threads in, and wait
for them all. => what FUNCTION returned. A thread of the scope that panicked,
and that nobody joined, is a panic here."
  (let ((scope (make-thread-scope)) (returned nil))
    (unwind-protect (multiple-value-prog1 (funcall function scope)
                      (setf returned t))
      (when (and (scope-wait scope) returned)
        (error 'rust-panic :message "a scoped thread panicked")))))

;;; ------------------------------------------------------------------
;;; {:?}

(setf (get :thread-id 'debug-writer)
      (lambda (id stream indent)
        (declare (ignore indent))
        (format stream "ThreadId(~D)" id))
      (get :panic-payload 'debug-writer)
      (lambda (payload stream indent)
        (declare (ignore payload indent))
        (write-string "Any { .. }" stream))
      (get :thread 'debug-writer)
      (lambda (thread stream indent)
        (write-items stream indent "Thread" "}"
                     (list (debug-item (rust-thread-id thread) :thread-id "id")
                           (debug-item (option-of (rust-thread-name thread))
                                       '(:option (:ref nil :str)) "name"))
                     :braces t :more t)))

(dolist (kind '(join-handle scoped-join-handle))
  (setf (get kind 'debug-writer)
        (let ((name (if (eq kind 'join-handle) "JoinHandle" "ScopedJoinHandle")))
          (lambda (handle type stream indent)
            (declare (ignore handle type indent))
            (format stream "~A { .. }" name)))))
