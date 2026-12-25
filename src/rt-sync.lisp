;;;; rt-sync.lisp -- std::sync at run time: Mutex, RwLock, Condvar, Barrier
;;;;
;;;; A Mutex is a LOCK-CELL (rt-rc.lisp): a RefCell whose count of borrows is
;;;; looked at and changed under a lock of Lisp's, and beside which a thread
;;;; waits that cannot have what it asks for yet. A guard is a RefCell's
;;;; guard, and is dropped as one is: by the drops that the compiler writes,
;;;; which run on the way out of a panic too. That is when a Mutex is
;;;; poisoned. An RwLock is the same thing, lent to any number who read.

(in-package :clrust)

;;; What `lock()` gives of a Mutex that is poisoned: the guard is in it.
(defstruct (poison-error (:include held-error) (:constructor make-poison-error (value))
                         (:copier nil)))

(defun lock-acquire (cell write &optional (wait t))
  "Have what CELL holds: to change it, with WRITE, or else to read it along
with any others who do. => true once it is had. Without WAIT, false at once
if it cannot be had now."
  (yield-output)
  (let ((me sb-thread:*current-thread*))
    (sb-thread:with-mutex ((lock-cell-monitor cell))
      (loop
        (let ((borrows (ref-cell-borrows cell)))
          (cond ((if write (zerop borrows) (not (minusp borrows)))
                 (setf (ref-cell-borrows cell) (if write -1 (1+ borrows)))
                 (when write (setf (lock-cell-owner cell) me))
                 (return t))
                ((not wait) (return nil))
                ((eq (lock-cell-owner cell) me)
                 ;; Rust says only that such a call does not return
                 (error 'rust-panic
                        :message "this thread has the lock already, and would wait for itself for ever"))
                (t (sb-thread:condition-wait (lock-cell-given-back cell)
                                             (lock-cell-monitor cell)))))))))

(defun lock-release (cell)
  "A guard of CELL is dropped. The thread that had it to write, and is on its
way out with a panic, leaves it poisoned."
  (yield-output)
  (sb-thread:with-mutex ((lock-cell-monitor cell))
    (cond ((minusp (ref-cell-borrows cell))
           (when *panicking* (setf (lock-cell-poisoned cell) t))
           (setf (ref-cell-borrows cell) 0
                 (lock-cell-owner cell) nil))
          (t (decf (ref-cell-borrows cell))))
    (sb-thread:condition-broadcast (lock-cell-given-back cell)))
  nil)

(defun lock-result (cell value)
  "A LockResult: Ok(VALUE), or Err(a PoisonError that VALUE is in) if CELL is poisoned."
  (if (lock-cell-poisoned cell)
      (err (make-poison-error value))
      (ok value)))

(defun mutex-lock (cell)
  "Mutex::lock, and RwLock::write => a LockResult with the guard in it."
  (lock-acquire cell t)
  (lock-result cell (make-lock-guard cell)))

(defun rw-lock-read (cell)
  "RwLock::read"
  (lock-acquire cell nil)
  (lock-result cell (make-lock-guard cell)))

(defun lock-try (cell write)
  "Mutex::try_lock, RwLock::try_write and try_read => Ok(a guard), or Err(a
TryLockError): WouldBlock, or Poisoned with the guard in it."
  (if (lock-acquire cell write nil)
      (lock-result cell (make-lock-guard cell))
      (err :would-block)))

(defun lock-poisoned-p (cell) (and (lock-cell-poisoned cell) t))

(defun lock-clear-poison (cell)
  (setf (lock-cell-poisoned cell) nil))

(defun lock-into-inner (cell)
  "Mutex::into_inner => a LockResult with what CELL held."
  (lock-result cell (ref-cell-value cell)))

(defun lock-free-p (cell write)
  "Could what CELL holds be had now, as {:?} asks before it shows it?"
  (let ((borrows (ref-cell-borrows cell)))
    (if write (zerop borrows) (not (minusp borrows)))))

(setf (get 'poison-error 'dropped-by) (lambda (e) (drop-value (held-error-value e))))

;;; ------------------------------------------------------------------
;;; Condvar

(defstruct (condvar (:constructor make-condvar ()) (:copier nil))
  (monitor (sb-thread:make-mutex :name "Condvar") :read-only t)
  (told (sb-thread:make-waitqueue) :read-only t))

(defun condvar-wait (condvar guard &optional nanoseconds)
  "Condvar::wait(guard): give the Mutex back, wait to be told, and have the
Mutex again. => (values a LockResult with GUARD in it, whether the time ran
out first). Nobody can tell in between: to tell, they need the monitor."
  (let ((cell (cell-guard-cell guard)) (told t))
    (sb-thread:with-mutex ((condvar-monitor condvar))
      (lock-release cell)
      (setf told (if nanoseconds
                     (sb-thread:condition-wait (condvar-told condvar) (condvar-monitor condvar)
                                               :timeout (/ nanoseconds 1000000000))
                     (sb-thread:condition-wait (condvar-told condvar) (condvar-monitor condvar)))))
    ;; (told or not, with the monitor or without: it is not needed again)
    (lock-acquire cell t)
    (values (lock-result cell guard) (not told))))

(defun condvar-wait-timeout (condvar guard nanoseconds)
  "Condvar::wait_timeout => a LockResult with (the guard, a WaitTimeoutResult) in it."
  (let ((timed-out (nth-value 1 (condvar-wait condvar guard nanoseconds))))
    (lock-result (cell-guard-cell guard) (vector guard timed-out))))

(defun condvar-wait-while (condvar guard condition by-locative)
  "Condvar::wait_while: wait for as long as CONDITION is true of what the
Mutex holds. BY-LOCATIVE: a `&mut` to that is a locative."
  (let ((cell (cell-guard-cell guard)))
    (loop while (funcall condition (if by-locative
                                       (locative (ref-cell-value cell))
                                       (ref-cell-value cell)))
          do (condvar-wait condvar guard))
    (lock-result cell guard)))

(defun condvar-notify (condvar all)
  "Condvar::notify_one, and notify_all"
  (yield-output)
  (sb-thread:with-mutex ((condvar-monitor condvar))
    (if all
        (sb-thread:condition-broadcast (condvar-told condvar))
        (sb-thread:condition-notify (condvar-told condvar))))
  nil)

;;; ------------------------------------------------------------------
;;; Barrier

(defstruct (barrier (:constructor make-barrier (size)) (:copier nil))
  (size 1 :read-only t)
  (monitor (sb-thread:make-mutex :name "Barrier") :read-only t)
  (full (sb-thread:make-waitqueue) :read-only t)
  (waiting 0)
  (round 0))                            ; how many times it has let its threads go

(defun barrier-wait (barrier)
  "Barrier::wait: wait until as many threads are waiting as the barrier is
for. => a BarrierWaitResult: true for the one of them that came last."
  (yield-output)
  (sb-thread:with-mutex ((barrier-monitor barrier))
    (let ((round (barrier-round barrier)))
      (cond ((>= (incf (barrier-waiting barrier)) (barrier-size barrier))
             (setf (barrier-waiting barrier) 0)
             (incf (barrier-round barrier))
             (sb-thread:condition-broadcast (barrier-full barrier))
             t)
            (t (loop while (= round (barrier-round barrier))
                     do (sb-thread:condition-wait (barrier-full barrier) (barrier-monitor barrier)))
               nil)))))

;;; ------------------------------------------------------------------
;;; {:?} and {}

(flet ((writer (name write locked)
         (lambda (cell type stream indent)
           (write-items stream indent name "}"
                        (list (if (lock-free-p cell write)
                                  (debug-item (ref-cell-value cell) (third type) "data")
                                  ;; (had by somebody: it is not looked at)
                                  locked)
                              (debug-item (lock-poisoned-p cell) :bool "poisoned"))
                        :braces t :more t))))
  ;; (rustc's Mutex shows the word as a string, and its RwLock as it is)
  (setf (get 'mutex 'debug-writer)
        (writer "Mutex" t (debug-item "<locked>" :str "data"))
        (get 'rw-lock 'debug-writer)
        (writer "RwLock" nil (cons "data" (lambda (stream indent)
                                            (declare (ignore indent))
                                            (write-string "<locked>" stream))))))

;;; ------------------------------------------------------------------
;;; std::sync::mpsc: a queue with a lock, which knows how many Senders it has
;;; and whether its Receiver is there still. Both are dropped, as an Rc is:
;;; that is how the one finds out that the other has gone.

(defstruct (channel (:constructor make-channel (bound)) (:copier nil))
  (monitor (sb-thread:make-mutex :name "channel") :read-only t)
  (changed (sb-thread:make-waitqueue) :read-only t) ; something was sent or taken, or an end has gone
  (queue '())                           ; what was sent and has not been received, oldest first
  (tail '())                            ; the last cons of QUEUE
  (count 0 :type fixnum)                ; how many that is
  (bound nil :read-only t)              ; a sync_channel holds no more than this
  (senders 1 :type fixnum)              ; how many Senders there are
  (open t)                              ; is the Receiver there still?
  (sent 0 :type fixnum)                 ; how many messages have been sent, ever
  (taken 0 :type fixnum)                ; ... and received
  (waiting 0 :type fixnum))             ; how many calls are waiting to receive

(defstruct (sender (:constructor make-sender (channel)) (:copier nil))
  (channel nil :read-only t)
  (live t))                             ; false once it has been dropped

(defstruct (receiver (:constructor make-receiver (channel)) (:copier nil))
  (channel nil :read-only t))

;;; What `send` gives when nobody is left to receive, and `try_send` when
;;; there is no room either: what was to be sent is in it.
(defstruct (send-error (:include held-error) (:constructor make-send-error (value)) (:copier nil)))
(defstruct (try-send-error (:include held-error) (:constructor make-try-send-error (value full))
                           (:copier nil))
  (full nil :read-only t))

(defun channel-pair (&optional bound)
  "mpsc::channel(), and sync_channel(BOUND) => (a Sender, the Receiver)"
  (let ((channel (make-channel bound)))
    (vector (make-sender channel) (make-receiver channel))))

(defun channel-send (sender value &optional (wait t))
  "Sender::send, and SyncSender::send => Ok(()), or Err(SendError(VALUE)) if
the Receiver has gone. A channel with a bound makes the call wait for room;
one that holds nothing at all, until VALUE has been taken. Without WAIT,
SyncSender::try_send: Err(a TrySendError) at once where it would wait."
  (yield-output)
  (let* ((channel (sender-channel sender))
         (bound (channel-bound channel))
         (monitor (channel-monitor channel))
         (changed (channel-changed channel)))
    (flet ((refused (full)
             (err (if wait (make-send-error value) (make-try-send-error value full))))
           (room-p ()
             (cond ((null bound) t)
                   ((plusp bound) (< (channel-count channel) bound))
                   ;; from hand to hand: one at a time, and not in passing
                   ;; unless a hand is held out
                   (wait (zerop (channel-count channel)))
                   (t (> (channel-waiting channel) (channel-count channel))))))
      (sb-thread:with-mutex (monitor)
        (loop
          (cond ((not (channel-open channel)) (return (refused nil)))
                ((room-p)
                 (let ((cell (list value)))
                   (if (channel-queue channel)
                       (setf (cdr (channel-tail channel)) cell)
                       (setf (channel-queue channel) cell))
                   (setf (channel-tail channel) cell))
                 (incf (channel-count channel))
                 (let ((mine (incf (channel-sent channel))))
                   (sb-thread:condition-broadcast changed)
                   (when (and wait (eql bound 0))
                     (loop until (>= (channel-taken channel) mine)
                           do (unless (channel-open channel)
                                ;; (it is in the queue still, which nobody will look at again)
                                (return-from channel-send (refused nil)))
                              (sb-thread:condition-wait changed monitor))))
                 (return (ok nil)))
                ((not wait) (return (refused t)))
                (t (sb-thread:condition-wait changed monitor))))))))

(defun channel-receive (receiver &optional (wait t) deadline)
  "The next of what was sent to RECEIVER => (values it true). When there is
nothing, and no Sender left to send any, (values :disconnected false).
Otherwise the call waits: unless WAIT is false, which gives :empty; and until
DEADLINE at the latest, which gives :timeout."
  (yield-output)
  (let* ((channel (receiver-channel receiver))
         (monitor (channel-monitor channel))
         (changed (channel-changed channel)))
    (sb-thread:with-mutex (monitor)
      (loop
        (cond ((plusp (channel-count channel))
               (let ((value (pop (channel-queue channel))))
                 (decf (channel-count channel))
                 (incf (channel-taken channel))
                 (sb-thread:condition-broadcast changed)
                 (return (values value t))))
              ((zerop (channel-senders channel)) (return (values :disconnected nil)))
              ((not wait) (return (values :empty nil)))
              (t (incf (channel-waiting channel))
                 (let ((again (wait-on changed monitor deadline)))
                   (decf (channel-waiting channel))
                   (unless again (return (values :timeout nil))))))))))

(defun receiver-recv (receiver)
  "Receiver::recv => a Result<T, RecvError>"
  (multiple-value-bind (value got) (channel-receive receiver)
    (if got (ok value) (err :recv-error))))

(defun receiver-try-recv (receiver)
  "Receiver::try_recv => a Result<T, TryRecvError>"
  (multiple-value-bind (value got) (channel-receive receiver nil)
    (if got (ok value) (err value))))

(defun receiver-recv-timeout (receiver nanoseconds)
  "Receiver::recv_timeout => a Result<T, RecvTimeoutError>"
  (multiple-value-bind (value got) (channel-receive receiver t (deadline-after nanoseconds))
    (if got (ok value) (err value))))

(defun receiver-iter (receiver &optional (wait t))
  "Receiver::iter, and a `for` loop over one: what is sent, until there is no
Sender left. Without WAIT, Receiver::try_iter: what has been sent so far."
  (forward-only (lambda ()
                  (multiple-value-bind (value got) (channel-receive receiver wait)
                    (if got value '%done)))))

(defun sender-clone (sender)
  "Sender::clone: another Sender to the same channel."
  (let ((channel (sender-channel sender)))
    (sb-thread:with-mutex ((channel-monitor channel))
      (incf (channel-senders channel)))
    (make-sender channel)))

(defun sender-release (sender)
  "A Sender is dropped. When the last has gone, the Receiver is told: it may
be waiting for what will never come."
  (when (eq (sb-ext:cas (sender-live sender) t nil) t)
    (yield-output)
    (let ((channel (sender-channel sender)))
      (sb-thread:with-mutex ((channel-monitor channel))
        (decf (channel-senders channel))
        (sb-thread:condition-broadcast (channel-changed channel)))))
  nil)

(defun receiver-release (receiver how)
  "The Receiver is dropped, and with it what was sent and never received,
each as HOW says (see DROP-AS): but what a Sender is waiting to hand over
goes back to that Sender."
  (let ((channel (receiver-channel receiver)) (left '()))
    (sb-thread:with-mutex ((channel-monitor channel))
      (when (channel-open channel)
        (setf (channel-open channel) nil)
        (unless (eql (channel-bound channel) 0)
          (setf left (channel-queue channel)
                (channel-queue channel) '()
                (channel-tail channel) '()
                (channel-count channel) 0))
        (sb-thread:condition-broadcast (channel-changed channel))))
    (dolist (value left)
      (drop-as value how)))
  nil)

(setf (get 'sender 'dropped-by) #'sender-release
      (get 'receiver 'dropped-by) (lambda (receiver) (receiver-release receiver t))
      (get 'send-error 'dropped-by) (lambda (e) (drop-value (held-error-value e)))
      (get 'try-send-error 'dropped-by) (lambda (e) (drop-value (held-error-value e)))
      ;; (where a clone is made of whatever a value turns out to be)
      (getf (get 'sender 'rust-impls) :clone) #'sender-clone)

(flet ((says (&rest texts)
         (lambda (why formatter)
           (write-string (getf texts why) (formatter-stream formatter))
           (ok nil))))
  (setf (getf (get 'try-recv-error 'rust-impls) :display)
        (says :empty "receiving on an empty channel"
              :disconnected "receiving on a closed channel")
        (getf (get 'recv-timeout-error 'rust-impls) :display)
        (says :timeout "timed out waiting on channel"
              :disconnected "channel is empty and sending half is closed")))

(flet ((named (name)
         (lambda (end type stream indent)
           (declare (ignore end type indent))
           (format stream "~A { .. }" name))))
  (setf (get 'sender 'debug-writer) (named "Sender")
        (get 'sync-sender 'debug-writer) (named "SyncSender")
        (get 'receiver 'debug-writer) (named "Receiver")
        (get 'send-error 'debug-writer) (named "SendError")))

(setf (get 'send-error 'shown-as)
      (lambda (e type)
        (declare (ignore e type))
        (values "sending on a closed channel" :str))
      (get 'try-send-error 'debug-writer)
      (lambda (e type stream indent)
        (declare (ignore type indent))
        (format stream "TrySendError::~:[Disconnected~;Full~](..)" (try-send-error-full e)))
      (get 'try-send-error 'shown-as)
      (lambda (e type)
        (declare (ignore type))
        (values (if (try-send-error-full e)
                    "sending on a full channel"
                    "sending on a closed channel")
                :str))
      (get :recv-error 'debug-writer)
      (lambda (e stream indent)
        (declare (ignore e indent))
        (write-string "RecvError" stream))
      (get :recv-error 'display-text)
      (lambda (e)
        (declare (ignore e))
        "receiving on a closed channel"))

;;; ------------------------------------------------------------------
;;; std::sync::atomic: a place that is changed by compare-and-swap, so that
;;; no change is lost between two threads. (The orderings that a program asks
;;; for say how little it needs. Here it always gets the most.)

(defstruct (atomic (:constructor make-atomic (value)) (:copier nil))
  (value nil))

(defmacro atomic-change ((old atomic) new)
  "Put NEW into ATOMIC, a form: NEW is computed from OLD, which is what
ATOMIC holds, and again from what it holds then if another thread got in
between. => what it held."
  (let ((a (gensym "ATOMIC")))
    `(let ((,a ,atomic))
       (yield-output)
       (loop (let ((,old (atomic-value ,a)))
               (when (eq (sb-ext:cas (atomic-value ,a) ,old ,new) ,old)
                 (return ,old)))))))

(defun atomic-store (atomic new)
  (yield-output)
  (setf (atomic-value atomic) new)
  nil)

(defun atomic-swap (atomic new)
  (atomic-change (old atomic) new))

(defun atomic-compare-exchange (atomic current new)
  "compare_exchange => Ok(what ATOMIC held) if that was CURRENT, and now it
holds NEW; otherwise Err(what it holds)."
  (yield-output)
  (loop (let ((old (atomic-value atomic)))
          (cond ((not (eql old current)) (return (err old)))
                ((eq (sb-ext:cas (atomic-value atomic) old new) old) (return (ok old)))))))

(defun atomic-fetch-update (atomic change)
  "fetch_update: CHANGE is given what ATOMIC holds, and gives an Option:
what to put there, if anything. => Ok(what it held), or Err(what it holds)
if CHANGE gave None."
  (declare (type function change))
  (yield-output)
  (loop (let* ((old (atomic-value atomic))
               (new (funcall change old)))
          (cond ((not (some-p new)) (return (err old)))
                ((eq (sb-ext:cas (atomic-value atomic) old (some-value new)) old)
                 (return (ok old)))))))

(setf (get 'poison-error 'debug-writer)
      (lambda (e type stream indent)
        (declare (ignore e type indent))
        (write-string "PoisonError { .. }" stream))
      (get 'poison-error 'shown-as)
      (lambda (e type)
        (declare (ignore e type))
        (values "poisoned lock: another task failed inside" :str))
      (get 'try-lock-error 'debug-writer)
      (lambda (e type stream indent)
        (declare (ignore type indent))
        ;; (rustc shows the word as a string)
        (write-string (if (eq e :would-block) "\"WouldBlock\"" "\"Poisoned(..)\"") stream))
      (get 'try-lock-error 'shown-as)
      (lambda (e type)
        (declare (ignore type))
        (values (if (eq e :would-block)
                    "try_lock failed because the operation would block"
                    "poisoned lock: another task failed inside")
                :str)))

(setf (get :condvar 'debug-writer)
      (lambda (c stream indent)
        (declare (ignore c indent))
        (write-string "Condvar { .. }" stream))
      (get :barrier 'debug-writer)
      (lambda (b stream indent)
        (declare (ignore b indent))
        (write-string "Barrier { .. }" stream))
      (get :wait-timeout-result 'debug-writer)
      (lambda (timed-out stream indent)
        (declare (ignore indent))
        (format stream "WaitTimeoutResult(~:[false~;true~])" timed-out))
      (get :barrier-wait-result 'debug-writer)
      (lambda (leader stream indent)
        (write-items stream indent "BarrierWaitResult" "}"
                     (list (debug-item leader :bool "is_leader"))
                     :braces t)))
