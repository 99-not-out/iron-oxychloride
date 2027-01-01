;;;; cli.lisp -- the command line: clrust run / build / expand / eval / repl

(in-package :clrust.compiler)

(defparameter *usage* "clrust -- Rust, compiled to Common Lisp

  clrust                        start the rust> prompt
  clrust FILE.rs [ARGS...]      compile FILE.rs and run its main; std::env::args()
                                yields FILE.rs, then ARGS
  clrust run FILE.rs [ARGS...]  the same
  clrust repl FILE.rs ...       load files, then start the prompt
  clrust test FILE.rs [NAME...] [--exact] [--ignored] [--include-ignored]
                                compile FILE.rs with its #[test] functions and
                                run them, as `cargo test` would: those with NAME
                                in their names, if any is given
  clrust build FILE.rs [-o OUT] [--compress]
                                make a standalone executable
  clrust expand FILE.rs         print the Lisp that FILE.rs compiles to
  clrust eval 'RUST'            evaluate statements or an expression

  --release                     integer overflow wraps instead of panicking
                                (to run a file so, it goes before the file's name)

A package of cargo's is named by its directory, the one with its Cargo.toml,
wherever a file is: `clrust run DIR`. What it depends on is looked for beside
it and where cargo keeps what `cargo fetch` got. For a package there are also

  --features A,B                turn features of its own on
  --no-default-features         leave its default ones off
  --all-features                turn all of them on
  --bin NAME                    which of its programs is meant
  --lib, --test NAME            the tests of its library alone, or of one file
  --no-fail-fast                go on to its other tests after some have failed
")

(defun cli-arguments ()
  (let ((tail (member "--end-toplevel-options" sb-ext:*posix-argv* :test #'string=)))
    (if tail (rest tail) (rest sb-ext:*posix-argv*))))

(defun named-there (name)
  "What the file system has under NAME, a word of the command line: its true
name, or NIL. (The name is the system's own, so a star in it is a star.)"
  (ignore-errors (probe-file (sb-ext:parse-native-namestring name))))

(defun file-name-p (word)
  "Can WORD, where a command was looked for, be nothing but the name of a file?"
  (let ((length (length word)))
    (or (find #\/ word)
        (and (>= length 3) (string= ".rs" word :start2 (- length 3))))))

;;; A command line is understood whole, or it is refused: a word that the
;;; command does not take is never passed over. Whoever wrote it is told
;;; which word that is, and what the command does take.

(defun usage-of (command)
  "What COMMAND takes, as *USAGE* has it: `clrust expand FILE.rs`."
  (let ((start (search (format nil "~%  clrust ~A " command) *usage*)))
    (and start
         (let* ((from (+ start 3))
                (line (or (position #\Newline *usage* :start from) (length *usage*)))
                (gap (search "  " *usage* :start2 from :end2 line)))
           (string-right-trim " " (subseq *usage* from (or gap line)))))))

(defun misused (command control &rest arguments)
  "Refuse a command line on which COMMAND is given something that it does
not take: CONTROL and ARGUMENTS say what, and what it does take is added."
  (error "~A: ~?~@[~%usage: ~A~]" command control arguments (usage-of command)))

(defun option-word-p (word)
  "Is WORD, of a command line, written as an option is?"
  (and (> (length word) 1) (char= (char word 0) #\-)))

(defun no-option-p (word)
  "Is WORD written as an option is, where the name of a file is taken? (A
file that is there may be named as it likes.)"
  (and (option-word-p word) (not (named-there word))))

(defun refuse-options (command words)
  "WORDS are what COMMAND was given for the names of files: an option among
them is one that it does not have."
  (dolist (word words)
    (when (no-option-p word)
      (misused command "there is no option `~A` here" word))))

(defun one-file (command words)
  "The name of the file that COMMAND takes, of WORDS, which is what it was
given: NIL if that is nothing. It takes no more than the one."
  (refuse-options command words)
  (when (rest words)
    (misused command "`~A` is a word too many: it takes one file" (second words)))
  (first words))

(defun source-file (command name)
  "The file of Rust that COMMAND was given on the command line as NAME, where
there is such a file to read. Of one that is not there, and of a directory,
what rustc says is said. => a pathname, and not NAME itself: the name is the
system's own, in which a bracket is a bracket, and Lisp would read it as a
name of its own, in which `[aft]/wake.rs` is a pattern."
  (let ((there (and name (named-there name))))
    (cond ((null name) (error "~A: which file?" command))
          ((no-option-p name) (misused command "there is no option `~A` here" name))
          ((null there) (error "couldn't find file `~A`" name))
          ((package-directory-p there) there)
          ((not (or (pathname-name there) (pathname-type there)))
           (error "`~A` is a directory~@[, with no Cargo.toml in it~*~]" name
                  (member command '("run" "test" "build" "expand" "repl") :test #'string=)))
          (t (sb-ext:parse-native-namestring name)))))

(defvar *package-options* '()
  "What the command line says of the package that it names: as RUN has it, and
TEST. NIL where it says nothing.")

(defun cli-file-options (command file)
  "*PACKAGE-OPTIONS*, for COMMAND, which is given FILE: a file has none."
  (when (and *package-options* (not (package-directory-p file)))
    (misused command "`~A` is for a package, and `~A` is a file"
             (getf *package-options* :said) (shown-file-name file)))
  (loop for (key value) on *package-options* by #'cddr
        unless (eq key :said) collect key and collect value))

(defun cli-run (file &optional arguments)
  (let ((*args* (cons file arguments))
        ;; (nobody is there to call the program's functions from Lisp, and
        ;; what there is to say about a Lisp name is not said: see names.lisp)
        (*lisp-callers* nil))
    (call-with-exit-code (lambda ()
                           (let ((file (source-file "run" file)))
                             (apply #'run file (cli-file-options "run" file)))))))

(defparameter *cli-flags* '("--release" "--compress"))
(defparameter *package-flags*
  '(("--no-default-features" . :no-default-features) ("--all-features" . :all-features) ("--lib" . :lib)
    ("--no-fail-fast" . :no-fail-fast))
  "What is said of a package with a word alone.")
(defparameter *package-settings* '(("--features" . :features) ("--bin" . :bin) ("--test" . :test))
  "And with a word and a value: `--features A,B`, or `--features=A,B`.")

(defun package-setting (word)
  "If WORD is one of those that a value goes with: which, and the value if it
is in the word itself."
  (let* ((equals (and (option-word-p word) (position #\= word)))
         (setting (assoc (subseq word 0 equals) *package-settings* :test #'string=)))
    (and setting (values (cdr setting) (and equals (subseq word (1+ equals)))))))

(defun take-package-options (args)
  "ARGS without what is said there of a package; and that, as a property list
with the first such word as its :SAID."
  (let ((options '()) (rest '()) (said nil))
    (loop while args
          do (let ((word (pop args)))
               (multiple-value-bind (setting value) (package-setting word)
                 (let ((flag (cdr (assoc word *package-flags* :test #'string=))))
                   (when (or setting flag) (unless said (setf said word)))
                   (cond (flag (setf (getf options flag) t))
                         ((null setting) (push word rest))
                         (t (let ((value (or value
                                             (if args
                                                 (pop args)
                                                 (error "`~A` is followed by a name" word)))))
                              (if (eq setting :features)
                                  (setf (getf options :features)
                                        (append (getf options :features)
                                                (remove "" (split-at #\, (substitute #\, #\Space value))
                                                        :test #'string=)))
                                  (setf (getf options setting) value)))))))))
    (values (nreverse rest) (and said (list* :said said options)))))
(defparameter *cli-commands* '("repl" "run" "test" "build" "expand" "eval" "help" "-h" "--help"))

(defun split-command-line (args)
  "ARGS as (values clrust's program's). What follows the file in `clrust run
FILE ...`, or in `clrust FILE ...`, is for the program in that file, flags and
all; everything else is for clrust."
  (flet ((word-from (start)             ; where the first thing that is not a flag is
           (loop while (< start (length args))
                 do (let ((word (nth start args)))
                      (multiple-value-bind (setting value) (package-setting word)
                        (cond ((or (member word *cli-flags* :test #'string=)
                                   (assoc word *package-flags* :test #'string=)
                                   value)
                               (incf start))
                              (setting (incf start 2))
                              (t (return start))))))))
    (let* ((command (word-from 0))
           (file (cond ((null command) nil)
                       ((string= (nth command args) "run") (word-from (1+ command)))
                       ((member (nth command args) *cli-commands* :test #'string=) nil)
                       (t command))))
      (if file
          (values (subseq args 0 (1+ file)) (subseq args (1+ file)))
          (values args nil)))))

(defun cli-build (args release compress)
  "clrust build FILE.rs [-o OUT] [--compress]"
  (let ((file nil) (output nil))
    (loop while args
          do (let ((word (pop args)))
               (cond ((string= word "-o")
                      (when output
                        (misused "build" "`-o` is there twice: one executable is made"))
                      (unless args
                        (misused "build" "`-o` is followed by the name of the executable to make"))
                      (setf output (pop args)))
                     ((no-option-p word) (misused "build" "there is no option `~A` here" word))
                     (file (misused "build" "`~A` is a word too many: it takes one file" word))
                     (t (setf file word)))))
    (let ((file (source-file "build" file)))
      ;; (what follows `-o` is the system's name for a file too)
      (build-here file (and output (merge-pathnames (sb-ext:parse-native-namestring output)))
                  :release release :compress compress
                  :options (cli-file-options "build" file)))))

(defun cli-test (args)
  "clrust test FILE [NAME...] [--exact] [--ignored] [--include-ignored]: the
exit code, which is 101 if a test failed, as it is of Rust's own test runner."
  (let ((file nil) (filters '()) (exact nil) (ignored nil) (include-ignored nil))
    (dolist (arg args)
      (cond ((string= arg "--exact") (setf exact t))
            ((string= arg "--ignored") (setf ignored t))
            ((string= arg "--include-ignored") (setf include-ignored t))
            ;; (the tests are run one at a time here, however many are asked for)
            ((and (> (length arg) 15) (string= "--test-threads=" arg :end2 15)))
            ;; (Rust's test runner knows more options than these, and leaves
            ;; with 101 when it is given one that it does not know)
            ((and (plusp (length arg)) (char= (char arg 0) #\-))
             (format *error-output* "error: test: there is no option `~A` here~%usage: ~A~%"
                     arg (usage-of "test"))
             (return-from cli-test 101))
            ((null file) (setf file arg))
            (t (push arg filters))))
    (if (let ((*lisp-callers* nil))     ; (as `clrust run` has it)
          (let ((file (source-file "test" file)))
            (apply #'test file :filters (nreverse filters) :exact exact
                               :ignored ignored :include-ignored include-ignored
                               (cli-file-options "test" file))))
        0
        101)))

(defun cli (&optional (command-line (cli-arguments)))
  "The entry point of the clrust command."
  ;; (what these two are given is for clrust's own use: see build-scripts.lisp)
  (when (equal (first command-line) "keep-crates") ; (and this one: see kept.lisp)
    (sb-ext:disable-debugger)
    (cli-keep-crates))
  (let ((own (string-case (or (first command-line) "")
               ("rustc" (lambda () (as-rustc (rest command-line))))
               ("build-script" #'cli-build-script))))
    (when own
      (sb-ext:disable-debugger)
      (let ((code (call-with-exit-code own)))
        (flush-quietly)
        (sb-ext:exit :code code :abort t))))
  (multiple-value-bind (args program-args) (split-command-line command-line)
    (let ((*command-line* command-line))
      (cli-1 args program-args))))

(defun cli-1 (args program-args)
  (let* ((release (find "--release" args :test #'string=))
         (compress (find "--compress" args :test #'string=))
         (args (remove-if (lambda (a) (member a *cli-flags* :test #'string=)) args))
         (mistake nil)
         ;; (what is said to `clrust eval` is all Rust)
         (*package-options* (unless (equal (first args) "eval")
                              (handler-case
                                  (multiple-value-bind (rest options) (take-package-options args)
                                    (setf args rest)
                                    options)
                                (error (e) (setf mistake e) nil))))
         (command (first args))
         (*overflow-checks* (not release))
         (code
           (cond
             (mistake
              (sb-ext:disable-debugger)
              (call-with-exit-code (lambda () (error mistake))))
             ;; (only an executable is compressed)
             ((and compress (not (equal command "build")))
              (sb-ext:disable-debugger)
              (call-with-exit-code
               (lambda ()
                 (error "`--compress` is for `clrust build` alone~%usage: ~A" (usage-of "build")))))
             ((or (null command) (string= command "repl"))
              (let ((interactive (interactive-stream-p *standard-input*)))
                ;; The image was saved by a batch SBCL, debugger off. With a
                ;; person at the keyboard a panic should stop in it.
                (if interactive (sb-ext:enable-debugger) (sb-ext:disable-debugger))
                (let ((code (call-with-exit-code
                             (lambda ()
                               (refuse-options "repl" (rest args))
                               (dolist (file (rest args) 0)
                                 (let ((file (source-file "repl" file)))
                                   (if (package-directory-p file)
                                       (load-crate-with file (cli-file-options "repl" file))
                                       (load file)))
                                 ;; (from here on it would show if this began again)
                                 (setf *command-line* nil))))))
                  (setf *command-line* nil)
                  (when (zerop code)
                    (repl :debugger interactive :banner interactive))
                  code)))
             ((member command '("-h" "--help" "help") :test #'string=)
              (write-string *usage*)
              0)
             (t
              (sb-ext:disable-debugger)
              (string-case command
                ;; (what follows the file is the program's: see SPLIT-COMMAND-LINE)
                ("run" (cli-run (second args) program-args))
                ("test" (call-with-exit-code (lambda () (cli-test (rest args)))))
                ("build" (call-with-exit-code (lambda () (cli-build (rest args) release compress))))
                ("expand" (call-with-exit-code
                           (lambda ()
                             (let ((file (source-file "expand" (one-file "expand" (rest args)))))
                               (if (package-directory-p file)
                                   (expand-package file (cli-file-options "expand" file))
                                   (expand (read-file file) :file file))
                               0))
                           :quiet-pipe t))
                ("eval" (call-with-exit-code
                         (lambda () (repl-evaluate (format nil "~{~A~^ ~}" (rest args))) 0)))
                ;; (a word that can only be a file is one, there or not)
                (t (if (or (file-name-p command) (named-there command))
                       (cli-run command program-args)
                       (progn (format *error-output* "clrust: unknown ~:[command~;option~] `~A`~%~%~A"
                                      (option-word-p command) command *usage*)
                              2))))))))
    (flush-quietly)
    (sb-ext:exit :code (if (integerp code) code 0) :abort t)))

(defun save-image (path &key (mark (format nil "~(~36R~)" (random (expt 2 128) (make-random-state t)))))
  "Save this Lisp, compiler and all, as the executable behind bin/clrust. MARK
is what it is known by: see *CLRUST-MARK*."
  (stacks-for-saving)
  (setf *clrust-mark* mark)
  (sb-ext:save-lisp-and-die path :executable t :toplevel #'cli :save-runtime-options t))
