;;;; rt-output.lisp -- one standard output for all the threads of a program
;;;;
;;;; `println!` is (format t ...), and FORMAT writes a line a piece at a time
;;;; to a stream that expects one writer. Rust promises more: whatever one
;;;; `println!` prints comes out whole, however many threads are printing.
;;;; So from the moment a program starts a second thread, its standard output
;;;; and its standard error are SHARED-OUTPUTs. Each thread's writing is kept
;;;; until it has a whole line, which is then written in one piece, by one
;;;; thread at a time.
;;;;
;;;; Rust keeps what is printed of a line that is not finished yet in one
;;;; buffer for all the threads, in the order it was printed. Here each thread
;;;; has its own; so it hands over what it has wherever another thread could
;;;; tell that it has got so far: before it starts a thread, joins one,
;;;; unlocks a Mutex, sends on a channel, sleeps. See YIELD-OUTPUT.
;;;;
;;;; A program with one thread never sees any of this.
;;;;
;;;; `io::stdout()` is whatever *STANDARD-OUTPUT* is when it is written to, so
;;;; that one taken before the second thread was started goes the same way as
;;;; one taken after. `io::stdout().lock()` is that too, and a lock is held
;;;; for it until it is dropped: the lock that a line is written under.

(in-package :clrust.runtime)

(defstruct (standard-lock (:constructor make-standard-lock (symbol)) (:copier nil))
  "The lock of one of the three standard streams, the one that SYMBOL has.
GUARD is what Rust's `lock()` gives for it, and COUNT how many of those the
thread that has the lock holds."
  (symbol nil :type symbol :read-only t)
  (guard (make-synonym-stream symbol) :type synonym-stream :read-only t)
  (mutex (sb-thread:make-mutex :name "standard stream") :type sb-thread:mutex :read-only t)
  (count 0 :type fixnum))

(declaim (type synonym-stream **stdin** **stdout** **stderr**)
         (type standard-lock **stdin-lock** **stdout-lock** **stderr-lock**))
(sb-ext:define-load-time-global **stdin** (make-synonym-stream '*standard-input*)
  "What `io::stdin()` is.")
(sb-ext:define-load-time-global **stdout** (make-synonym-stream '*standard-output*)
  "What `io::stdout()` is.")
(sb-ext:define-load-time-global **stderr** (make-synonym-stream '*error-output*)
  "What `io::stderr()` is.")
(sb-ext:define-load-time-global **stdin-lock** (make-standard-lock '*standard-input*))
(sb-ext:define-load-time-global **stdout-lock** (make-standard-lock '*standard-output*))
(sb-ext:define-load-time-global **stderr-lock** (make-standard-lock '*error-output*))

(defun standard-stream-lock (stream)
  "`lock()` of STREAM, one of the three: waits until no other thread has it.
=> the StdoutLock, or the like, which STANDARD-STREAM-UNLOCK is called with
when it is dropped. A thread may lock what it has locked already."
  (let* ((lock (cond ((eq stream **stdout**) **stdout-lock**)
                     ((eq stream **stderr**) **stderr-lock**)
                     (t **stdin-lock**)))
         (mutex (standard-lock-mutex lock)))
    (unless (sb-thread:holding-mutex-p mutex)
      (sb-thread:grab-mutex mutex)
      ;; (whoever had it last may have gone without letting go of it)
      (setf (standard-lock-count lock) 0))
    (incf (standard-lock-count lock))
    (standard-lock-guard lock)))

(defun standard-guard-p (stream)
  "Is STREAM what `lock()` gave for a standard stream? => its lock"
  (cond ((eq stream (standard-lock-guard **stdout-lock**)) **stdout-lock**)
        ((eq stream (standard-lock-guard **stderr-lock**)) **stderr-lock**)
        ((eq stream (standard-lock-guard **stdin-lock**)) **stdin-lock**)))

(defun standard-stream-unlock (guard)
  "GUARD is dropped. What its thread has written of a line that is not
finished goes first. Nothing is done about a stream that is no such guard."
  (let ((lock (standard-guard-p guard)))
    (when (and lock (sb-thread:holding-mutex-p (standard-lock-mutex lock)))
      (when (zerop (decf (standard-lock-count lock)))
        (unwind-protect (yield-output)
          (sb-thread:release-mutex (standard-lock-mutex lock))))))
  nil)

(defclass shared-output (sb-gray:fundamental-character-output-stream)
  ((target :initarg :target :reader shared-output-target)
   (lock :initarg :lock :reader shared-output-lock)
   (unfinished :initform (make-hash-table :test 'eq :weakness :key :synchronized t)
               :reader shared-output-unfinished))
  (:documentation "A stream that several threads write to, a line at a time:
TARGET is where the lines go, LOCK is the mutex of Rust's own lock of the
stream (STANDARD-LOCK), and UNFINISHED has, for each thread, what it
has written since its last whole line."))

(defun unfinished-line (stream &optional make)
  "What this thread has written to STREAM, a SHARED-OUTPUT, of a line that is
not finished yet. With MAKE, somewhere to keep it if there is nowhere yet."
  (let ((table (shared-output-unfinished stream))
        (me sb-thread:*current-thread*))
    (or (gethash me table)
        (and make
             (setf (gethash me table)
                   (make-array 120 :element-type 'character :adjustable t :fill-pointer 0))))))

(defun hand-over (stream line end)
  "Write the first END characters of LINE, this thread's own, to what STREAM
is for, in one piece. The rest of LINE is kept."
  (when (plusp end)
    (sb-thread:with-recursive-lock ((shared-output-lock stream))
      (write-string line (shared-output-target stream) :end end))
    (let ((rest (- (length line) end)))
      (replace line line :start2 end)
      (setf (fill-pointer line) rest)))
  nil)

(defmethod sb-gray:stream-write-char ((stream shared-output) character)
  (let ((line (unfinished-line stream t)))
    (vector-push-extend character line)
    (when (char= character #\Newline)
      (hand-over stream line (length line))))
  character)

(defmethod sb-gray:stream-write-string ((stream shared-output) string &optional (start 0) end)
  (let* ((end (or end (length string)))
         (line (unfinished-line stream t))
         (before (length line))
         (newline (position #\Newline string :start start :end end :from-end t)))
    (loop for i from start below end
          do (vector-push-extend (char string i) line))
    (when newline
      (hand-over stream line (+ before (- newline start) 1))))
  string)

(defmethod sb-gray:stream-line-column ((stream shared-output))
  (let ((line (unfinished-line stream)))
    (if (and line (plusp (length line)))
        (length line)
        (sb-thread:with-recursive-lock ((shared-output-lock stream))
          (or (sb-kernel:charpos (shared-output-target stream)) 0)))))

(defun settle-output (stream then)
  "Hand over what this thread has written to STREAM, whole line or not, and
call THEN on what STREAM is for."
  (let ((line (unfinished-line stream)))
    (sb-thread:with-recursive-lock ((shared-output-lock stream))
      (when line (hand-over stream line (length line)))
      (funcall then (shared-output-target stream))))
  nil)

(defmethod sb-gray:stream-finish-output ((stream shared-output))
  (settle-output stream #'finish-output))

(defmethod sb-gray:stream-force-output ((stream shared-output))
  (settle-output stream #'force-output))

(defmethod sb-gray:stream-clear-output ((stream shared-output))
  (let ((line (unfinished-line stream)))
    (when line (setf (fill-pointer line) 0)))
  nil)

;;; bytes, as `io::stdout().write_all(..)` writes them where standard output
;;; takes bytes: they go after what the thread has printed so far
(defmethod sb-gray:stream-write-sequence ((stream shared-output) sequence &optional (start 0) end)
  (if (stringp sequence)
      (sb-gray:stream-write-string stream sequence start end)
      (settle-output stream (lambda (target) (write-sequence sequence target :start start :end end))))
  sequence)

(defun share-output ()
  "This thread is about to start another. From here on, what the two of them
print goes through one door: see the top of this file."
  (flet ((shared (stream lock)
           (if (typep stream 'shared-output)
               stream
               (make-instance 'shared-output :target stream :lock (standard-lock-mutex lock)))))
    (let ((one (eq *standard-output* *error-output*))
          (out (shared *standard-output* **stdout-lock**)))
      (setf *error-output* (if one out (shared *error-output* **stderr-lock**))
            *standard-output* out)))
  nil)

(defun yield-output ()
  "This thread is about to do something by which another can tell that it has
got so far. What it has printed of a line that is not finished yet is handed
over first: in Rust it would be in the one buffer already, ahead of whatever
the other thread prints next."
  (flet ((settle (stream)
           (when (typep stream 'shared-output)
             (let ((line (unfinished-line stream)))
               (when (and line (plusp (length line)))
                 (hand-over stream line (length line)))))))
    (settle *standard-output*)
    (settle *error-output*))
  nil)

(defun finish-output-at-the-end (stream)
  "FINISH-OUTPUT of STREAM, a standard stream of a program that is over. It
is not kept waiting by a thread that has locked the stream, and that may be
waiting for something itself: rustc's program ends all the same."
  (cond ((not (typep stream 'shared-output)) (finish-output stream))
        ((sb-thread:with-recursive-lock ((shared-output-lock stream) :timeout 0.1)
           (finish-output stream)
           t))
        (t (let ((line (unfinished-line stream)) (target (shared-output-target stream)))
             (when line (write-string line target))
             (finish-output target)))))
