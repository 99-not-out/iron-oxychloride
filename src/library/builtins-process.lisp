;;;; builtins-process.lisp -- std::process: what the compiler knows
;;;;
;;;; A Command, a Stdio, an ExitStatus, and the three ends of pipes that a
;;;; Child may hold, are opaque types. Child and Output are structs, as in
;;;; Rust, with fields that a program reads and takes things out of.
;;;; rt-process.lisp does the work.

(in-package :clrust.compiler)

(setf (gethash "Child" *builtin-types*)
      (register-adt '(:name "Child" :sym process-child :kind :struct :style :named
                      :ctor %make-process-child
                      :fields (("stdin" (:option :child-stdin) child-stdin)
                               ("stdout" (:option :child-stdout) child-stdout)
                               ("stderr" (:option :child-stderr) child-stderr))))
      (gethash "Output" *builtin-types*)
      (register-adt '(:name "Output" :sym process-output :kind :struct :style :named
                      :ctor %make-process-output
                      :derives ("Debug" "Clone" "PartialEq" "Eq")
                      :fields (("status" :exit-status output-status)
                               ("stdout" (:vec :u8) output-stdout)
                               ("stderr" (:vec :u8) output-stderr)))))

(defparameter *stdio-likes* '(:stdio :file :child-stdin :child-stdout :child-stderr)
  "What a Command can be given for one of the program's standard streams:
a Stdio, or what Rust makes one from.")

(defun require-stdio-like (node ty)
  "A value of the type TY is given where a Stdio is wanted, or what will make one."
  (flet ((verdict ()
           (let ((ty (prune ty)))
             (cond ((member ty *stdio-likes*) t)
                   ((unmet-argument-said node :stdio "From" (list ty) (and node (expr-start node))) t)
                   ((and (tv-p ty) (eq (tv-kind ty) :any)) nil)
                   ;; (what Rust has an impl for, and nothing here carries out)
                   (t (rust-error node "a `~A` is not taken for a `Stdio` here: a `File`, a ~
                                        `ChildStdin`, a `ChildStdout` or a `ChildStderr` will do"
                                  (type-string ty)))))))
    (unless (verdict)
      (defer (unless (verdict)
               (rust-error node "type annotations needed: a `Stdio` is wanted here, and nothing ~
                                 says what this is"))))))

(defun require-path-likes (node ty)
  "A value of the type TY is given where anything that can be looped over is
wanted, of what will do for a path: the arguments of a Command."
  (let ((item (fresh)))
    (fit-iterable node ty item)
    ;; (rustc says at the name of the method what no one argument is)
    (require-path-like node item t (method-name-place))))

(defun require-path-like-pairs (node ty)
  "The same, of pairs of them: names and values, for a Command's environment."
  (let ((name (fresh)) (value (fresh))
        (at (method-name-place)))
    (fit-iterable node ty (list :tuple name value))
    (require-path-like node name t at)
    (require-path-like node value t at)))

(defun process-function (segs)
  "The function of std::process that the path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit)))
      (string-case head
        ("Command"
         (string-case last
           ;; (what a Command was given to hand on is shut when it is dropped)
           ("new" (setf (crate-drops *crate*) t)
                  (fn (list '(:os-like)) :command (lambda (program) `(new-command ,program))))))
        ("Stdio"
         (string-case last
           ("piped" (fn nil :stdio (lambda () :piped)))
           ("null" (fn nil :stdio (lambda () :null)))
           ("inherit" (fn nil :stdio (lambda () :inherit)))
           ("from" (fn (list '(:stdio-like)) :stdio #'identity))))
        ("process"
         (string-case last
           ("id" (fn nil :u32 (lambda () '(sb-unix:unix-getpid))))
           ("exit" (fn (list :i32) :never (lambda (code) `(process-exit ,code))))))))))

(defun command-method (name)
  (flet ((more (params function &rest extra)
           ;; each gives the Command back, to say more of: `.arg("-l").current_dir("/")`
           (make-bm :mut params (list :ref t :command)
                    (lambda (command &rest arguments) `(,function ,command ,@arguments ,@extra))))
         (stream (accessor)
           (make-bm :mut (list '(:stdio-like)) (list :ref t :command)
                    (lambda (command what)
                      `(let ((command ,command)) (setf (,accessor command) ,what) command)))))
    (string-case name
      ("arg" (more (list '(:os-like)) 'command-arg))
      ("args" (more (list '(:path-likes)) 'command-args-from))
      ("env" (more (list '(:os-like) '(:os-like)) 'command-set-env))
      ("envs" (more (list '(:path-like-pairs)) 'command-envs-from))
      ("env_remove" (more (list '(:os-like)) 'command-set-env nil))
      ("env_clear" (more nil 'command-env-clear))
      ("current_dir" (make-bm :mut (list '(:path-like)) (list :ref t :command)
                              (lambda (command dir)
                                `(let ((command ,command))
                                   (setf (command-dir command) (own-text ,dir))
                                   command))))
      ("stdin" (stream 'command-stdin))
      ("stdout" (stream 'command-stdout))
      ("stderr" (stream 'command-stderr))
      ("spawn" (rt :mut nil (io-result-type (list :adt 'process-child)) 'command-spawn))
      ("output" (rt :mut nil (io-result-type (list :adt 'process-output)) 'command-output))
      ("status" (rt :mut nil (io-result-type :exit-status) 'command-status))
      ("get_program" (builtin :ref nil (list :ref nil :os-str) (command)
                       `(command-program ,command))))))

(defun child-method (name)
  "The methods of a Child."
  (string-case name
    ("wait" (rt :mut nil (io-result-type :exit-status) 'child-wait))
    ("try_wait" (rt :mut nil (io-result-type (list :option :exit-status)) 'child-try-wait))
    ("kill" (rt :mut nil (io-result-type :unit) 'child-kill))
    ("id" (rt :ref nil :u32 'child-id))
    ("wait_with_output" (rt :value nil (io-result-type (list :adt 'process-output))
                            'child-wait-with-output))))

(defun exit-status-method (name)
  (string-case name
    ("success" (builtin :ref nil :bool (status) `(zerop ,status)))
    ("code" (rt :ref nil (list :option :i32) 'exit-status-code))))
