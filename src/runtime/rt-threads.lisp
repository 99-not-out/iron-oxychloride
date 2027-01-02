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

(in-package :clrust.runtime)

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

(defun carried-text (text)
  "TEXT, a String that was put together for a message, as what a panic carries."
  (make-dyn-box :string (own-text text) t))

(defun panic-carried (condition)
  "What the panic that CONDITION is carries. An error of Lisp's own is one that
has its report for a message."
  (cond ((not (typep condition 'rust-panic)) (carried-text (princ-to-string condition)))
        ((null (panic-payload condition)) (carried-text (panic-message condition)))
        ((eq (panic-payload condition) :text)
         (make-dyn-box '(:ref nil :str) (panic-message condition) t))
        (t (panic-payload condition))))

(defun payload-message (payload)
  "What is said of a panic that was raised with PAYLOAD: it, where it is text."
  (if (and (dyn-box-p payload) (member (dyn-box-type payload) '(:string (:ref nil :str)) :test #'equal))
      (dyn-value payload)
      "Box<dyn Any>"))

(defun panic-any (payload)
  "std::panic::panic_any(value): a panic that carries PAYLOAD, a `Box<dyn Any>`."
  (error 'rust-panic :message (payload-message payload) :payload payload))

(defun resume-unwind (payload)
  "std::panic::resume_unwind(payload): the same, of which nothing is told."
  (error 'rust-panic :message (payload-message payload) :payload payload :told t))

(defvar *called-from* '("" 0 0)
  "Where the `#[track_caller]` that is running was called from, as a
`std::panic::Location` is here: (file line column).")

(defmacro calling-from (place call)
  "CALL, which is at PLACE, and is told so."
  `(let ((*called-from* ',place)) ,call))

(defun called-from () *called-from*)
(defun location-file (location) (first location))
(defun location-line (location) (second location))
(defun location-column (location) (third location))

(setf (get :location 'display-text)
      (lambda (location) (format nil "~{~A:~D:~D~}" location))
      (get :location 'debug-writer)
      (lambda (location stream indent)
        (write-items stream indent "Location" "}"
                     (loop for part in location
                           for label in '("file" "line" "column")
                           for type in '(:str :u32 :u32)
                           collect (debug-item part type label))
                     :braces t)))

(sb-ext:defglobal **panic-hook** nil
  "What `set_hook` was given to be called for each panic; NIL for what tells of
one on standard error.")

(defun set-panic-hook (hook) (setf **panic-hook** hook) nil)

(defun take-panic-hook ()
  "std::panic::take_hook(): what was there; and it is as it was at the start."
  (or (shiftf **panic-hook** nil) #'say-panic))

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
  "This thread has panicked: tell of it, as the hook does if there is one."
  (unless (and (typep condition 'rust-panic) (panic-told-p condition))
    (if **panic-hook**
        (funcall (the function **panic-hook**) condition)
        (say-panic condition))))

(defun say-panic (condition)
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

;;; ------------------------------------------------------------------
;;; Out of stack, out of memory
;;;
;;; When a thread of rustc's program overflows its stack, or the program asks
;;; for memory that is not to be had, the program says so on standard error
;;; and aborts. Nothing is unwound and nothing is dropped, no other thread is
;;; waited for, and what was printed of a line that is not finished is lost.
;;; A shell gives 134 as the status of a program that ended so.
;;;
;;; Lisp signals a STORAGE-CONDITION for either, which is no ERROR: what is
;;; there for errors and for panics lets it pass. What becomes of it depends
;;; on whose the Lisp process is. Under the command line, and in a program
;;; that was built, the process is the Rust program's, and ends as rustc's
;;; does, with that status: see CALL-WITH-EXIT-CODE in driver.lisp. It is not
;;; killed by a signal, as rustc's is: the system would write a report of a
;;; crash for each. Anywhere else -- at the prompt, or under a Lisp program
;;; that called Rust code -- Lisp goes on. In a thread that Rust code started
;;; the thread ends there, as one that panicked does, and in any other the
;;; condition is Lisp's to handle.
;;;
;;; (SBCL writes to standard error itself before it signals: two lines about
;;; a guard page for a stack, more for the heap. Those are not ours to stop.)

(sb-ext:defglobal **program-owns-process** nil
  "True while this Lisp process is there to run one Rust program and for
nothing else: what ends rustc's program then ends the process.")

(defun exhaustion-words (condition)
  "What rustc's program says on standard error when it runs out of what
CONDITION says there is no more of. Two values: the lines that say what
happened; and the line that says the program aborts, if there is such a line.
NIL if CONDITION is not about that."
  (typecase condition
    ((or sb-kernel::control-stack-exhausted sb-kernel::binding-stack-exhausted
         sb-kernel::alien-stack-exhausted)
     (values (list ""
                   (format nil "thread '~A' has overflowed its stack"
                           (or (rust-thread-name (current-thread)) "<unknown>")))
             "fatal runtime error: stack overflow, aborting"))
    (sb-kernel::heap-exhausted-error
     ;; (SBCL has one condition for this, made before there was any need of
     ;; it, and says how much was asked for in a variable)
     (let ((asked 'sb-kernel::*heap-exhausted-error-requested-bytes*))
       (values (list (format nil "memory allocation~@[ of ~D bytes~] failed"
                             (and (boundp asked) (symbol-value asked))))
               nil)))))

(defun say-exhaustion (lines)
  "Write LINES to standard error, in one piece."
  (ignore-errors
   (write-string (format nil "~{~A~%~}" lines) *error-output*)
   (force-output *error-output*))
  nil)

(defun end-on-exhaustion (condition)
  "CONDITION was signalled in a thread of a Rust program that the process is
there for. If rustc's program ends on what it is about, so does this one,
there and then: this is called where it was signalled, and what the thread
was doing is not unwound. Returns only if CONDITION is about something else."
  (multiple-value-bind (lines fatal) (exhaustion-words condition)
    (when lines
      (say-exhaustion (if fatal (append lines (list fatal)) lines))
      (sb-ext:exit :code 134 :abort t))))

(defun panic-in-cleanup ()
  "A thread that was on its way out with a panic has panicked again: what it
dropped on the way did, and nothing in between caught that. rustc's program
says so and aborts, whichever of its threads it was. So does this one, where
the process is the Rust program's: with the status of a program that
aborted, and by no signal (see END-ON-EXHAUSTION). Anywhere else this
returns, and the thread goes on out with the panic that came last."
  (when **program-owns-process**
    (say-exhaustion (list (format nil "thread '~A' panicked:"
                                  (or (rust-thread-name (current-thread)) "<unnamed>"))
                          "panic in a destructor during cleanup"
                          "thread caused non-unwinding panic. aborting."))
    (sb-ext:exit :code 134 :abort t)))

(defun thread-outcome (function)
  "Call FUNCTION, as the whole of what a thread does, and drop it. => (ok its
value); or, if it panicked, (err what it panicked with). The panic is reported
first, and then what the thread held is dropped on the way out. A panic that
gets as far as here from that is one too many: see PANIC-IN-CLEANUP."
  (let ((on-the-way-out nil))
    (block nil
      (handler-bind ((error (lambda (e)
                              (report-thread-panic e)
                              (when on-the-way-out (panic-in-cleanup))
                              (setf on-the-way-out t
                                    *panicking* t)
                              (return (err (panic-carried e))))))
        (ok (unwind-protect (funcall function)
              (drop-value function)))))))

(defun settle-stack ()
  "This thread ran out of stack, and has unwound to where it can go on. What
it left of the stack is cleared, which puts the guard back at the end of it
there and then: SBCL says so on standard error, now and not at whatever
later moment its collector would come by."
  (sb-sys:scrub-control-stack)
  nil)

(defun spawned-outcome (function)
  "THREAD-OUTCOME of FUNCTION, for a thread that Rust code started. A thread
that runs out of stack, or of memory, ends the process where the process is
the program's, as it ends rustc's. Elsewhere the thread is unwound as one
that panicked is, what rustc's says first is said, and whoever joins the
thread gets an Err."
  (let ((lines (block exhausted
                 (handler-bind ((storage-condition
                                  (lambda (c)
                                    (when **program-owns-process** (end-on-exhaustion c))
                                    (let ((lines (exhaustion-words c)))
                                      (when lines
                                        (setf *panicking* t)
                                        (return-from exhausted lines))))))
                   (return-from spawned-outcome (thread-outcome function))))))
    (settle-stack)
    (say-exhaustion lines)
    (err (carried-text (car (last lines))))))

(defun catch-unwind (function)
  "std::panic::catch_unwind(f): call FUNCTION, and drop it. => what
THREAD-OUTCOME gives, for the thread is on its way out with a panic only as
far as here: what was held on the way to the panic is dropped as that of a
panicking thread is, and then the thread is what it was before."
  (let ((before *panicking*))
    (unwind-protect (thread-outcome function)
      (setf *panicking* before))))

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

;;; ------------------------------------------------------------------
;;; thread_local!
;;;
;;; What a `thread_local!` declares is a key, a `LocalKey<T>`, which has a
;;; value for each thread that has asked it for one: the value is made the
;;; first time the thread asks. A thread that is Rust's own, which is one
;;; that Rust code started, and the one that `main` runs in, lists what was
;;; made for it. It drops all of that as it ends, last made first, before
;;; anyone who waits for it goes on. What is dropped then may ask for another
;;; of them. One that had something to drop, in Rust, is gone once that was
;;; done, and asking for it is a panic, or the Err of `try_with`. One that had
;;; nothing to drop is there to the end. A Lisp thread that calls Rust code
;;; keeps what was made for it for as long as it lives, and nothing drops that.

(defstruct (local-key (:constructor make-local-key (init &optional mortal how)) (:copier nil))
  (init nil :type function :read-only t) ; makes a thread's value
  (mortal nil :read-only t)              ; is one gone when its thread has dropped it?
  (how nil :read-only t)                 ; how one is dropped (see DROP-AS), if it has to be
  (held (make-hash-table :test 'eq :weakness :key :synchronized t) :read-only t)) ; thread -> value

(defvar *thread-locals* nil
  "In a thread that is Rust's own, a cell whose car lists (key . value) for
each value that a `thread_local!` made for the thread, newest first. NIL in
any other thread.")

(defun local-key-install (key value)
  "VALUE is this thread's own of KEY from here on. => VALUE"
  (setf (gethash sb-thread:*current-thread* (local-key-held key)) value)
  (when *thread-locals*
    (push (cons key value) (car *thread-locals*)))
  value)

(defun local-key-value-or-gone (key)
  "This thread's own value of KEY: it is made, if this is the first time. It is
%GONE if the thread is ending and has dropped it."
  (multiple-value-bind (value found) (gethash sb-thread:*current-thread* (local-key-held key))
    (if found
        value
        (local-key-install key (funcall (local-key-init key))))))

(defun local-key-gone ()
  "A thread that is ending asked for what it has dropped."
  (panic "cannot access a Thread Local Storage value during or after destruction: AccessError"))

(defun local-key-value (key)
  "This thread's own value of KEY, made if this is the first time."
  (let ((value (local-key-value-or-gone key)))
    (if (eq value '%gone) (local-key-gone) value)))

(defun local-key-try (function key)
  "LocalKey::try_with: what FUNCTION makes of this thread's own value of KEY."
  (let ((value (local-key-value-or-gone key)))
    (if (eq value '%gone)
        (err :access-error)
        (ok (funcall (the function function) value)))))

(defun local-key-set (key value &optional how)
  "LocalKey::set, where KEY is to a Cell or to a RefCell: this thread's own
holds VALUE from here on, and what it held is dropped as HOW says. A thread
that had none yet gets one with VALUE in it: nothing else is made first."
  (multiple-value-bind (cell found) (gethash sb-thread:*current-thread* (local-key-held key))
    (cond ((not found) (local-key-install key (make-ref-cell value)))
          ((eq cell '%gone)
           (when how (drop-as value how))
           (local-key-gone))
          (t (let ((old (ref-cell-replace cell value)))
               (when how (drop-as old how))))))
  nil)

(defun drop-thread-locals ()
  "This thread is ending: what `thread_local!` made for it is dropped, last
made first, and it has none from here on. (What is dropped may ask for one
that was not made yet, which is then dropped in its turn.)"
  (let ((made *thread-locals*)
        (thread sb-thread:*current-thread*)
        (keys '()))
    (when made
      (unwind-protect
           (loop while (car made)
                 do (destructuring-bind (key . value) (pop (car made))
                      (push key keys)
                      (when (local-key-mortal key)
                        (setf (gethash thread (local-key-held key)) '%gone))
                      (when (local-key-how key)
                        (drop-as value (local-key-how key)))))
        ;; (a Lisp thread may run Rust's `main` a second time)
        (dolist (key keys) (remhash thread (local-key-held key))))))
  nil)

(setf (get 'local-key 'debug-writer)
      (lambda (key type stream indent)
        (declare (ignore key type indent))
        (write-string "LocalKey { .. }" stream)))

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
             (*thread-locals* (list nil))
             (outcome (err (carried-text "the thread was stopped"))))
         (unwind-protect
              (unwind-protect (setf outcome (spawned-outcome function))
                ;; what the thread had of its own goes before anyone hears that it is done
                (setf *panicking* nil)
                (handler-case (drop-thread-locals)
                  (error (e) (report-thread-panic e))))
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

(defun processors ()
  "How many processors this machine has to work with."
  (max 1 (or (ignore-errors
              (sb-alien:alien-funcall
               (sb-alien:extern-alien "sysconf" (function sb-alien:long sb-alien:int))
               #+darwin 58 #+linux 84 #-(or darwin linux) -1))
             1)))

(defun thread-parallelism ()
  "thread::available_parallelism()"
  (ok (processors)))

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
