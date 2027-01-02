;;;; rt-process.lisp -- std::process at run time
;;;;
;;;; A Command is a description: a program, its arguments, what is to be
;;;; different in its environment, where it starts, and what it gets for its
;;;; three standard streams. Starting it is SB-EXT:RUN-PROGRAM, and the Child
;;;; holds the process that SBCL made.
;;;;
;;;; What a child reads and writes through a pipe is, at this end, a Lisp
;;;; stream on the pipe's descriptor, as a File is one on a file's: so all
;;;; that reads and writes a File reads and writes these. They differ in one
;;;; thing. A program waits for the end of what it reads, and the end comes
;;;; when the pipe is shut: so a ChildStdin is shut when its owner is done
;;;; with it, as Rust shuts it, and not whenever the garbage collector finds
;;;; it. See NEEDS-DROP-P, and DROP-VALUE.
;;;;
;;;; A program started to share this one's standard output writes straight
;;;; to the descriptor, where the output is on one. Where it is not -- under
;;;; SLIME, or inside WITH-OUTPUT-TO-STRING -- Lisp copies what the program
;;;; writes to the stream, and does that while the program is waited for.
;;;; Standard input can only be shared where it is on a descriptor: otherwise
;;;; the program has nothing to read.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; ExitStatus: what wait(2) said, as Rust keeps it. A program that ended by
;;; itself has its code in the second byte; one that a signal ended has the
;;; signal's number in the low seven bits, and the eighth says whether it
;;; left a core.

(deftype exit-status () '(unsigned-byte 32))

(defun exit-status-code (status)
  "ExitStatus::code => the Option"
  (if (zerop (logand status #x7f)) (some (ldb (byte 8 8) status)) :none))

(defparameter *signal-names*
  '((1 . "SIGHUP") (2 . "SIGINT") (3 . "SIGQUIT") (4 . "SIGILL") (5 . "SIGTRAP") (6 . "SIGABRT")
    (8 . "SIGFPE") (9 . "SIGKILL") (11 . "SIGSEGV") (13 . "SIGPIPE") (14 . "SIGALRM")
    (15 . "SIGTERM")
    #+darwin (10 . "SIGBUS") #-darwin (7 . "SIGBUS")
    #+darwin (12 . "SIGSYS") #-darwin (31 . "SIGSYS")
    #+darwin (30 . "SIGUSR1") #-darwin (10 . "SIGUSR1")
    #+darwin (31 . "SIGUSR2") #-darwin (12 . "SIGUSR2")
    #+darwin (17 . "SIGSTOP") #-darwin (19 . "SIGSTOP")
    #+darwin (19 . "SIGCONT") #-darwin (18 . "SIGCONT")
    #+darwin (20 . "SIGCHLD") #-darwin (17 . "SIGCHLD"))
  "The signals that Rust names when it says how a program ended.")

(defun exit-status-text (status)
  "`impl Display for ExitStatus`"
  (let ((signal (logand status #x7f)))
    (if (zerop signal)
        (format nil "exit status: ~D" (ldb (byte 8 8) status))
        (format nil "signal: ~D~@[ (~A)~]~:[~; (core dumped)~]"
                signal (cdr (assoc signal *signal-names*)) (logbitp 7 status)))))

(setf (get :exit-status 'display-text) 'exit-status-text
      (get :exit-status 'debug-writer)
      (lambda (status stream indent)
        (declare (ignore indent))
        (format stream "ExitStatus(unix_wait_status(~D))" status)))

(setf (get :exit-code 'debug-writer)    ; (an ExitCode is the number)
      (lambda (code stream indent)
        (declare (ignore indent))
        (format stream "ExitCode(unix_exit_status(~D))" code)))

;;; ------------------------------------------------------------------
;;; Pipes

(defvar *child-pipes* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "The streams that are this program's end of a pipe to a program it started.")

(defun child-pipe-p (stream) (values (gethash stream *child-pipes*)))

(defun shut-pipe (stream)
  "The owner of STREAM, a ChildStdin, a ChildStdout or a ChildStderr, is done
with it."
  (remhash stream *child-pipes*)
  (ignore-errors (close stream))
  nil)

(defun own-pipe (stream input)
  "A stream of this program's own on the pipe that STREAM, which SBCL made,
is on; STREAM itself is shut. What is written to this one is in the pipe at
once, as what is written to a File is in the file."
  (let ((fd (unix-call (sb-unix:unix-dup (sb-sys:fd-stream-fd stream)))))
    (close stream)
    (let ((pipe (sb-sys:make-fd-stream fd :input input :output (not input)
                                          :element-type :default :buffering :none
                                          :external-format :utf-8 :auto-close t
                                          :name (if input
                                                    "what a child process writes"
                                                    "what a child process reads"))))
      (setf (gethash pipe *child-pipes*) t)
      pipe)))

(dolist (entry '((:child-stdin . "ChildStdin") (:child-stdout . "ChildStdout")
                 (:child-stderr . "ChildStderr") (:stdio . "Stdio")))
  (let ((name (cdr entry)))
    (setf (get (car entry) 'debug-writer)
          (lambda (value stream indent)
            (declare (ignore value indent))
            (format stream "~A { .. }" name)))))

;;; ------------------------------------------------------------------
;;; Command
;;;
;;; What a standard stream is to be is NIL (nothing was said: how the
;;; program is started decides), :INHERIT, :NULL, :PIPED, or a Lisp stream:
;;; a File, or the end of a pipe from another program, that it is to have.

(defstruct (command (:constructor make-command (program)) (:copier nil))
  program                               ; as it was given: text
  (args '())                            ; the newest first
  (env '())                             ; (name . value), or (name) for one taken out; the newest first
  clear                                 ; true: nothing of this program's environment
  dir                                   ; where it starts, if not where this program is
  stdin stdout stderr)

(defun new-command (program)
  "Command::new"
  (make-command (own-text program)))

(defun command-arg (command arg)
  (push (own-text arg) (command-args command))
  command)

(defun command-args-from (command args)
  "Command::args: ARGS is anything that can be looped over."
  (do-iter (arg args) (push (own-text arg) (command-args command)))
  command)

(defun command-set-env (command name value)
  "Command::env; and env_remove, with no VALUE: after an `env_clear` there is
nothing that has to be taken out."
  (let* ((name (own-text name))
         (others (remove name (command-env command) :key #'car :test #'string=)))
    (setf (command-env command)
          (if (or value (not (command-clear command)))
              (acons name (and value (own-text value)) others)
              others)))
  command)

(defun command-envs-from (command pairs)
  "Command::envs: PAIRS is anything that can be looped over, of (name, value)."
  (do-iter (pair pairs) (command-set-env command (svref pair 0) (svref pair 1)))
  command)

(defun command-env-clear (command)
  (setf (command-env command) '()
        (command-clear command) t)
  command)

(defun command-variables (command)
  "What COMMAND was told of variables, ((name . value) ...), by their names."
  (sort (copy-list (command-env command)) #'string< :key #'car))

(defun command-args-told (command)
  "Command::get_args"
  (vec-iter (coerce (reverse (command-args command)) 'simple-vector)))

(defun command-envs-told (command)
  "Command::get_envs: each name, and Some of its value or, of one that is
taken out, None."
  (vec-iter (map 'simple-vector
                 (lambda (variable)
                   (vector (car variable) (if (cdr variable) (some (cdr variable)) :none)))
                 (command-variables command))))

(defun command-dir-told (command)
  "Command::get_current_dir"
  (if (command-dir command) (some (as-fs-path (command-dir command))) :none))

(defun command-environment (command)
  "What the program is to find around it: `NAME=value` for each variable."
  (let ((all (if (command-clear command) '() (copy-list (sb-ext:posix-environ)))))
    (loop for (name . value) in (reverse (command-env command))
          do (let ((prefix (concatenate 'string name "=")))
               (setf all (delete-if (lambda (entry)
                                      (and (>= (length entry) (length prefix))
                                           (string= prefix entry :end2 (length prefix))))
                                    all))
               (when value (setf all (nconc all (list (concatenate 'string prefix value)))))))
    all))

(defun command-release (command)
  "COMMAND's owner is done with it. A File, or the end of a pipe, that it was
given for the program to have was its own: that is shut."
  (dolist (slot (list (command-stdin command) (command-stdout command) (command-stderr command)))
    (when (streamp slot) (shut-pipe slot)))
  nil)

(setf (get 'command 'dropped-by) #'command-release)

(setf (get :command 'debug-writer)
      (lambda (command stream indent)
        (declare (ignore indent))
        ;; as a line for a shell, more or less: rustc's library does the same
        (let ((env (command-variables command)))
          (when (command-dir command)
            (format stream "cd ~A && " (debug-string (command-dir command) :str)))
          (cond ((command-clear command) (write-string "env -i " stream))
                ((find nil env :key #'cdr)
                 (write-string "env " stream)
                 (loop for (name . value) in env
                       do (unless value (format stream "-u ~A " name)))))
          (loop for (name . value) in env
                do (when value (format stream "~A=~A " name (debug-string value :str))))
          (format stream "~{~A~^ ~}"
                  (mapcar (lambda (text) (debug-string text :str))
                          (cons (command-program command) (reverse (command-args command))))))))

;;; ------------------------------------------------------------------
;;; How a program is started
;;;
;;; SBCL has two ways. One is fork(2), which takes the longer the more memory
;;; this process has: some 30 ms for a small Lisp, and 90 ms for what `clrust
;;; build` makes. The other is posix_spawn(3), which takes 1 ms, but where SBCL
;;; does it, it leaves out the directory to start in, and looks for the program
;;; along this process's PATH and not the one that it is to have. So that is
;;; asked for where neither matters.

(sb-ext:define-load-time-global **posix-spawn**
    (flet ((name-of (parameter) (if (consp parameter) (first parameter) parameter)))
      (and (find "USE-POSIX-SPAWN" (sb-kernel:%fun-lambda-list #'sb-ext:run-program)
                 :key #'name-of :test #'string=)
           t))
  "Has this SBCL posix_spawn(3)? It has on macOS, and where glibc is new enough.")

(defun path-of-its-own-p (command)
  "Is the program to have another PATH than this process?"
  (or (command-clear command)
      (and (assoc "PATH" (command-env command) :test #'string=) t)))

(defun posix-spawn-p (command)
  "Can COMMAND be started without a copy of this process?"
  (and **posix-spawn**
       (null (command-dir command))
       (or (find #\/ (command-program command))
           (not (path-of-its-own-p command)))
       t))

(defun fail-to-start (condition)
  "RUN-PROGRAM signalled CONDITION: an IO-FAILURE with what the system said,
which SBCL has as the last thing in its message."
  (let* ((said (and (typep condition 'simple-condition)
                    (first (last (simple-condition-format-arguments condition)))))
         (code (and (stringp said)
                    (loop for code from 1 below 200
                          when (string= said (sb-int:strerror code)) return code))))
    (if code
        (os-fail code)
        (io-fail (library-error :other (princ-to-string condition))))))

;;; ------------------------------------------------------------------
;;; Child, and Output: structs, with fields a program can take things out of

(defstruct (process-child (:include rust-object) (:conc-name nil)
                          (:constructor %make-process-child
                              (child-stdin child-stdout child-stderr &optional child-handle))
                          (:predicate nil) (:copier nil))
  (child-stdin (missing-field))         ; each an Option
  (child-stdout (missing-field))
  (child-stderr (missing-field))
  (child-handle nil))                   ; the process, as SBCL has it

(defstruct (process-output (:include rust-object) (:conc-name nil)
                           (:constructor %make-process-output
                               (output-status output-stdout output-stderr))
                           (:predicate nil) (:copier nil))
  (output-status (missing-field))
  (output-stdout (missing-field))
  (output-stderr (missing-field)))

(setf (get 'process-child 'debug-writer)
      (lambda (child type stream indent)
        (declare (ignore type))
        (write-items stream indent "Child" "}"
                     (list (debug-item (child-stdin child) '(:option :child-stdin) "stdin")
                           (debug-item (child-stdout child) '(:option :child-stdout) "stdout")
                           (debug-item (child-stderr child) '(:option :child-stderr) "stderr"))
                     :braces t :more t))
      (get 'process-output 'debug-writer)
      (lambda (output type stream indent)
        (declare (ignore type))
        (flet ((written (bytes label)
                 ;; as text, where it is text
                 (let ((text (ignore-errors (utf8-text (octets-of bytes)))))
                   (if text
                       (debug-item text :str label)
                       (debug-item bytes '(:vec :u8) label)))))
          (write-items stream indent "Output" "}"
                       (list (debug-item (output-status output) :exit-status "status")
                             (written (output-stdout output) "stdout")
                             (written (output-stderr output) "stderr"))
                       :braces t))))

(defun inherited-stream (stream input)
  "What a program that is started gets when it is to share STREAM, one of
this program's own three: see the top of this file."
  (let ((under (settled-stream stream input)))
    (when (typep under 'shared-output)
      (setf under (settled-stream (shared-output-target under) nil)))
    (cond ((typep under 'sb-sys:fd-stream) under)
          (input nil)
          (t stream))))

(defun terminal-ours-p ()
  "Is standard input a terminal, and one that is for this process's group? It
is not for a program that a shell has in the background."
  (let ((group (sb-alien:alien-funcall
                (sb-alien:extern-alien "tcgetpgrp" (function sb-alien:int sb-alien:int)) 0)))
    (and (plusp group) (= group (sb-posix:getpgrp)))))

(defun inherited-input (posix-spawn)
  "INHERITED-STREAM, for standard input. Given a stream, SBCL puts the program
in a process group of its own, and the system stops one that reads from a
terminal which is another group's. Given T, for the input that this process
was started with, it does not; but where it forks, which it does without
POSIX-SPAWN, it takes the terminal for this group then, and the system stops a
group that does so in the background."
  (let ((stream (inherited-stream *standard-input* t)))
    (if (and stream
             (eql (sb-sys:fd-stream-fd stream) 0)
             (or posix-spawn (terminal-ours-p)))
        t
        stream)))

(defun broken-pipe-noted (signal info context)
  "What this process does about SIGPIPE, once it has started a program: nothing."
  (declare (ignore signal info context))
  nil)

(defun let-children-end-at-a-broken-pipe ()
  "A Lisp process ignores SIGPIPE: writing to a pipe that nobody reads is an
error to it, as it is to a Rust program, and not the end of it. But what a
process ignores, the programs it starts ignore too, and `yes | head -n 3`
would complain of its pipe where it should end without a word. What a process
catches, they do not: so from here on this one catches SIGPIPE, and does
nothing about it, which is to it what ignoring was. The programs it starts
then find SIGPIPE as a Rust program's find it."
  (sb-sys:enable-interrupt sb-unix:sigpipe #'broken-pipe-noted))

(defun start-command (command default &optional (default-in default))
  "Start the program that COMMAND describes => the Child. Each standard
stream that COMMAND says nothing of is what DEFAULT says: DEFAULT-IN, for
standard input. What cannot be started is an IO-FAILURE."
  (let ((dir (command-dir command))
        (posix-spawn (posix-spawn-p command)))
    (let-children-end-at-a-broken-pipe)
    (flet ((given (what &optional shared)
             (case what
               (:null nil)
               (:piped :stream)
               (:inherit (if shared
                             (inherited-stream shared nil)
                             (inherited-input posix-spawn)))
               (t what))))
      (let* ((process
               (handler-case
                   ;; (SEARCH is for the system to find the program as it does for
                   ;; Rust: one with a `/` in it is where that says. On Linux a file that
                   ;; is no program is then given to `sh`, if this is done by fork(2),
                   ;; which Rust does not do there)
                   (apply #'sb-ext:run-program
                          (command-program command) (reverse (command-args command))
                          :search (or #-linux t
                                      posix-spawn
                                      (not (find #\/ (command-program command))))
                          :environment (command-environment command)
                          :input (given (or (command-stdin command) default-in))
                          :output (given (or (command-stdout command) default) *standard-output*)
                          :error (given (or (command-stderr command) default) *error-output*)
                          :wait nil
                          (append (and dir (list :directory dir))
                                  (and posix-spawn (list :use-posix-spawn t))))
                 (io-failure (failure) (error failure))
                 (error (condition) (fail-to-start condition))))
             (in (sb-ext:process-input process))
             (out (sb-ext:process-output process))
             (err (sb-ext:process-error process)))
        (%make-process-child (if in (some (own-pipe in nil)) :none)
                             (if out (some (own-pipe out t)) :none)
                             (if err (some (own-pipe err t)) :none)
                             process)))))

(defun command-spawn (command)
  "Command::spawn"
  (io-result (start-command command :inherit)))

(defun shut-child-stdin (child)
  "Whoever waits for CHILD shuts its standard input first: it may be waiting
for the end of that."
  (let ((in (child-stdin child)))
    (when (some-p in)
      (shut-pipe (some-value in))
      (setf (child-stdin child) :none))))

(defun process-exit (code)
  "process::exit: the program is over, here and now. Nothing that a variable
holds is dropped; what `thread_local!` made for this thread is. What was
printed of a line that never was finished is not lost."
  (drop-thread-locals)
  (yield-output)
  (ignore-errors (finish-output-at-the-end *standard-output*))
  (sb-ext:exit :code code :abort t))

(defun process-abort ()
  "process::abort: the program is over as after SIGABRT, by no signal (see
END-ON-EXHAUSTION); what was printed and not yet written is lost with it."
  (sb-ext:exit :code 134 :abort t))

(defun process-exit-status (process)
  "The ExitStatus of PROCESS, which is over."
  (let ((code (sb-ext:process-exit-code process)))
    (ecase (sb-ext:process-status process)
      (:exited (ash (logand code #xff) 8))
      (:signaled (logior (logand code #x7f) (if (sb-ext:process-core-dumped process) #x80 0))))))

(defun await-child (child)
  "Wait for CHILD to be over => its ExitStatus"
  (let ((process (child-handle child)))
    (sb-ext:process-wait process)
    (process-exit-status process)))

(defun child-wait (child)
  "Child::wait"
  (io-result (shut-child-stdin child)
             (await-child child)))

(defun child-try-wait (child)
  "Child::try_wait => Ok(None) while it runs"
  (io-result (let ((process (child-handle child)))
               (if (member (sb-ext:process-status process) '(:exited :signaled))
                   (some (process-exit-status process))
                   :none))))

(defun child-kill (child)
  "Child::kill. One that is over already is not there to kill, and that is no
error. Nor is it tried: its number may be another process's by now."
  (io-result (let ((process (child-handle child)))
               (unless (member (sb-ext:process-status process) '(:exited :signaled))
                 (sb-ext:process-kill process sb-unix:sigkill))
               nil)))

(defun child-id (child) (sb-ext:process-pid (child-handle child)))

(defun collect-child (child)
  "Wait for CHILD, with all that it writes to the pipes it was given => the Output"
  (shut-child-stdin child)
  (flet ((taken (place)
           (and (some-p place) (some-value place)))
         (all-of (stream)
           (unwind-protect (read-rest stream)
             (shut-pipe stream))))
    (let* ((out (taken (shiftf (child-stdout child) :none)))
           (err (taken (shiftf (child-stderr child) :none)))
           ;; (both at once: a program that fills one pipe waits there, and
           ;; would never get to the end of the other)
           (beside (and out err (sb-thread:make-thread (lambda () (all-of err))
                                                       :name "a child's standard error")))
           (written (if out (all-of out) #()))
           (complained (cond (beside (sb-thread:join-thread beside))
                             (err (all-of err))
                             (t #()))))
      (%make-process-output (await-child child) (vec-from written) (vec-from complained)))))

(defun child-wait-with-output (child)
  "Child::wait_with_output"
  (io-result (collect-child child)))

(defun command-output (command)
  "Command::output: what the program writes is kept, unless COMMAND says
where else it goes; and there is nothing for it to read, unless COMMAND says
what."
  (io-result (collect-child (start-command command :piped :null))))

(defun command-status (command)
  "Command::status"
  (io-result (let ((child (start-command command :inherit)))
               (shut-child-stdin child)
               (await-child child))))
