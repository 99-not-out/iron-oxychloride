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

;;; The rest is declared in src/library/std/process.rs. Here is what a call of
;;; one becomes, where that is not a call of one of the runtime's.

(defemit "std::env::args" () () '(both-ends (program-args)))
(defemit "std::process::id" () () '(sb-unix:unix-getpid))
(defemit "std::process::Stdio::piped" () () :piped)
(defemit "std::process::Stdio::null" () () :null)
(defemit "std::process::Stdio::inherit" () () :inherit)

(defemit "std::process::Command::env_remove" () (command name)
  `(command-set-env ,command ,name nil))
(defemit "std::process::Command::get_program" () (command) `(command-program ,command))
(defemit "std::process::Command::current_dir" () (command dir)
  `(let ((command ,command))
     (setf (command-dir command) (own-text ,dir))
     command))

(defmacro defstream (name accessor)
  "What a call becomes of the method NAME of a Command: ACCESSOR has what one
of the program's streams is to be, and the Command is given back."
  `(defemit ,(format nil "std::process::Command::~A" name) () (command what)
     `(let ((command ,command)) (setf (,',accessor command) ,what) command)))

(defstream "stdin" command-stdin)
(defstream "stdout" command-stdout)
(defstream "stderr" command-stderr)

(defemit "std::process::ExitStatus::success" () (status) `(zerop ,status))
