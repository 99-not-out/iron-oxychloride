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

(in-package :clrust.runtime)

(defclass shared-output (sb-gray:fundamental-character-output-stream)
  ((target :initarg :target :reader shared-output-target)
   (lock :initform (sb-thread:make-mutex :name "shared output") :reader shared-output-lock)
   (unfinished :initform (make-hash-table :test 'eq :weakness :key :synchronized t)
               :reader shared-output-unfinished))
  (:documentation "A stream that several threads write to, a line at a time:
TARGET is where the lines go, and UNFINISHED has, for each thread, what it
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
  (flet ((shared (stream)
           (if (typep stream 'shared-output)
               stream
               (make-instance 'shared-output :target stream))))
    (let ((one (eq *standard-output* *error-output*))
          (out (shared *standard-output*)))
      (setf *error-output* (if one out (shared *error-output*))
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
