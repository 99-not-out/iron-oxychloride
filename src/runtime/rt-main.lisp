;;;; rt-main.lisp -- what a program of Rust starts with and ends with
;;;;
;;;; Calling `main`, what the process leaves with, and how much stack a thread
;;;; has. `clrust run` does this around a program that the compiler is beside,
;;;; and an executable does it alone (docs/adr/0043).

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; Calling `main`

(defun run-main (main &key error-type exit-code)
  "Call MAIN, which is a program's `main`, and return what the process leaves
with. That is 0, unless MAIN gives something else to go by: ERROR-TYPE is the
type of the error, if it gives a Result, and EXIT-CODE is true if it gives an
ExitCode, or a Result of one."
  ;; (whichever Lisp thread this is, it is the program's main thread)
  (let ((result (let ((*this-thread* **main-thread**)
                      (*thread-locals* (list nil)))
                  ;; (what `thread_local!` made for it is dropped when `main` is over,
                  ;; as rustc's program does on its way out)
                  (unwind-protect (funcall main)
                    (drop-thread-locals)))))
    (cond ((and error-type (err-p result))
           (format *error-output* "Error: ~A~%" (debug-string (err-value result) error-type))
           1)
          ((not exit-code) 0)
          (error-type (ok-value result))
          (t result))))

;;; ------------------------------------------------------------------
;;; The way out

(defun flush-quietly ()
  "Flush the standard streams. Whoever was reading may have gone away."
  (ignore-errors (finish-output-at-the-end *standard-output*))
  (ignore-errors (finish-output-at-the-end *error-output*)))

(defun words-of-trouble (condition)
  "How CONDITION is said, an error that is no panic of Rust's and that nothing
has handled: what FORMAT writes it by. Second value: what the process leaves
with."
  (declare (ignore condition))
  (values "error: ~A" 1))

(defun call-as-program (thunk &key quiet-pipe (trouble #'words-of-trouble))
  "Call THUNK the way a command-line program should behave: trouble is
reported on stderr and becomes an exit code, which is returned. THUNK's own
value is the code when all goes well. With QUIET-PIPE, a reader who stops
listening (as in `| head`) is no cause for comment. TROUBLE is called with an
error that is no panic: see WORDS-OF-TROUBLE."
  (let ((owned **program-owns-process**)
        (on-the-way-out nil))
    (unwind-protect
         (handler-case (let ((*panicking* nil))
                         ;; (the process is this program's, in every thread of it)
                         (setf **program-owns-process** t)
                         (handler-bind ((rust-panic
                                          (lambda (p)
                                            ;; It is said first, as rustc's program says it.
                                            ;; Then what the thread held is dropped, by a
                                            ;; thread that is on its way out with a panic:
                                            ;; and if what is dropped panics in its turn,
                                            ;; rustc's program gives up, and so does this.
                                            ;; (by the hook, if it has set one)
                                            (ignore-errors (finish-output-at-the-end *standard-output*))
                                            (report-thread-panic p)
                                            (when on-the-way-out (panic-in-cleanup))
                                            (setf on-the-way-out t
                                                  *panicking* t)
                                            (return-from call-as-program 101)))
                                        ;; out of stack, or of memory: rustc's program
                                        ;; ends there and then, and so does this one
                                        (storage-condition #'end-on-exhaustion))
                           (let ((code (funcall thunk)))
                             ;; output still buffered may have nowhere to go
                             (finish-output-at-the-end *standard-output*)
                             code)))
           (sb-sys:interactive-interrupt () 130)
           (sb-int:broken-pipe ()
             (cond (quiet-pipe 0)
                   (t ;; println! to a closed pipe is a panic in Rust, too
                    (ignore-errors
                     (format *error-output* "~&thread 'main' panicked:~%failed printing to stdout: ~
                                             Broken pipe (os error 32)~%"))
                    101)))
           (error (e)
             (multiple-value-bind (words code) (funcall trouble e)
               (ignore-errors (finish-output-at-the-end *standard-output*))
               (ignore-errors (format *error-output* "~&~?~%" words (list e)))
               code)))
      (setf **program-owns-process** owned))))

(defun program-toplevel (main &rest returns)
  "What an executable runs whose `main` is MAIN: a function of no arguments,
which does not return. RETURNS says what MAIN gives: see RUN-MAIN."
  (lambda ()
    (sb-ext:disable-debugger)
    (let ((code (call-as-program (lambda () (apply #'run-main main returns)))))
      (flush-quietly)
      (sb-ext:exit :code code :abort t))))

;;; ------------------------------------------------------------------
;;; How much stack a thread has
;;;
;;; The main thread of rustc's program has 8 MB, and each thread that the
;;; program starts has 2 MB. A Lisp that was saved -- the compiler behind
;;; bin/clrust, and a program that was built -- has the same. SBCL has the
;;; size of the next thread's stack in a variable of its runtime, which is
;;; saved with the image and is what the main thread is given when the image
;;; starts: so it is set before the image is saved, and again as soon as the
;;; image has started, for every thread but the main one.
;;;
;;; A stack is not free. Where SBCL's collector knows a pointer from a number
;;; (ARM64), it clears what is not in use of every thread's stack at every
;;; collection, so that the cost of one grows with what the stacks are
;;; allowed, used or not: which is why a thread is not given the main
;;; thread's 8 MB, let alone more.

(defparameter *main-stack-bytes* (* 8 1024 1024)
  "How much stack the main thread of a saved Lisp has.")

(defparameter *thread-stack-bytes* (* 2 1024 1024)
  "How much stack a thread has that is started in a saved Lisp.")

(defparameter *bytes-between-collections* (floor (expt 2 30) 20)
  "How much a saved Lisp makes before it looks for garbage. SBCL would have it
be a twentieth of the heap, and the heap has room for much more than most
programs ever use: what is used again soon is found in the processor's cache.")

(defparameter *stacks-of-two-sizes* (and (ignore-errors (sb-ext:assert-version->= 2 6 11) t) t)
  "Does this SBCL remember how much stack each thread has? 2.6.11 does. 2.5.2 takes it
that all of them have what the next is to have, and gives back memory that is not a
thread's when that was changed in between: there every thread has what the main one has.")

(defun new-thread-stack-bytes ()
  "How much stack SBCL gives the next thread that it starts."
  (sb-alien:extern-alien "thread_control_stack_size" sb-alien:unsigned-int))

(defun (setf new-thread-stack-bytes) (bytes)
  (setf (sb-alien:extern-alien "thread_control_stack_size" sb-alien:unsigned-int) bytes))

(defun stacks-for-running ()
  "A saved Lisp has started, and its main thread has its stack: the threads
that are started from here on have *THREAD-STACK-BYTES* each."
  (setf (new-thread-stack-bytes) *thread-stack-bytes*)
  nil)

(defun heap-for-running ()
  "A saved Lisp has started: see *BYTES-BETWEEN-COLLECTIONS*."
  (setf (sb-ext:bytes-consed-between-gcs) *bytes-between-collections*)
  nil)

(defun stacks-for-saving ()
  "This Lisp is about to be saved as an executable: the main thread of that
is to have *MAIN-STACK-BYTES* of stack, and every other thread of it
*THREAD-STACK-BYTES*."
  (pushnew 'heap-for-running sb-ext:*init-hooks*)
  ;; (On an Intel Mac, SBCL runs the main thread on the stack that the system
  ;; gave the process, which is 8 MB unless somebody has said otherwise, and
  ;; will not start at all if it is asked for as much as there is. There the
  ;; sizes are left as they were.)
  #-(and darwin x86-64)
  (when *stacks-of-two-sizes*
    (setf (new-thread-stack-bytes) *main-stack-bytes*)
    ;; (what SBCL calls when the image starts, before it starts a thread of
    ;; its own: the one that runs finalizers)
    (pushnew 'stacks-for-running sb-ext:*init-hooks*))
  nil)

;;; ------------------------------------------------------------------
;;; The interface without the compiler

(defvar *interface-of-the-runtime*
  (loop for symbol being the external-symbols of :rust
        when (or (fboundp symbol) (boundp symbol) (find-class symbol nil)) collect symbol)
  "The names of the package RUST that the runtime gives a meaning, by itself: this is
the last file of it, and the compiler comes after. An executable has no others.")
