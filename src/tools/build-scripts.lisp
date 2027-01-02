;;;; build-scripts.lisp -- what a package has done before it is compiled: the
;;;; program `build.rs`, which finds things out, writes files and answers with
;;;; lines that it prints (docs/adr/0035).
;;;;
;;;; A script is run in a process of its own, another bin/clrust: it may leave
;;;; whenever it likes, and the variables and the directory that it finds are
;;;; those of a process. What that other one is to do it reads from its
;;;; standard input, as one form: see SCRIPT-PROCESS, which starts it, and
;;;; CLI-BUILD-SCRIPT, which is what it does. The crates that a script needs are
;;;; compiled there too, with the features that are asked for there.
;;;;
;;;; Many a script asks rustc something. To those, clrust is rustc: AS-RUSTC.

(in-package :clrust.compiler)

(defparameter *rustc-version* "1.100.1"
  "The rustc that clrust is measured against, and says that it is.")
(defparameter *rustc-commit* '("20ddd01716a87c0fcf06ae4752d85a4abc15bcdf" . "2026-11-25")
  "The commit which that was made from, and its day.")

(defstruct told
  "What the build script of a package said."
  (cfg '())                             ; as *CFG* has it
  (environment '())                     ; what is there for `env!`, OUT_DIR among it
  (asked '())                           ; what it is to be run again for: see ENVIRONMENT-NOW
  (metadata '()))                       ; ((key . value) ...), for the scripts of those that need it

(define-condition needs-c (cargo-error) ()
  (:documentation "A package is linked with something that is not Rust."))

(defun needs-c (pkg fmt &rest args)
  "There is no making anything of PKG, which is linked with something else: FMT
and ARGS say what. It is kept as the trouble with it (see TROUBLE-WITH)."
  (setf (pkg-trouble pkg) (format nil "~?: clrust links nothing" fmt args))
  (error 'needs-c :message (trouble-with pkg)))

(defun pkg-script-file (pkg)
  "The file of the build script of PKG, or NIL if it has none."
  (let ((said (toml-get (pkg-manifest pkg) "package" "build")))
    (cond ((stringp said) (file-in (pkg-directory pkg) said))
          ((eq said :false) nil)
          (t (file-in-p (pkg-directory pkg) "build.rs")))))

(defun shown-package (pkg)
  (format nil "~A v~A" (pkg-name pkg) (pkg-version-text pkg)))

(defun refuse-c (pkg)
  "A script that is written with one of the crates that run a compiler of C has
something made that is to be linked: that is said before anything is run."
  (dolist (dep (pkg-dependencies pkg))
    (when (and (eq (dep-kind dep) :build)
               (member (dep-package dep) '("cc" "cmake" "bindgen") :test #'string=)
               (or (not (dep-optional dep)) (member (dep-key dep) (pkg-wanted pkg) :test #'string=)))
      (needs-c pkg "has a part that is not of Rust, which its build script makes with `~A`"
               (dep-package dep)))))

;;; ------------------------------------------------------------------
;;; What a script is told

(defun as-variable (name)
  "NAME as a part of the name of a variable: `deep-water` => DEEP_WATER."
  (string-upcase (substitute #\_ #\- name)))

(defun cfg-variables ()
  "*CFG* as cargo tells a script of it: a variable for each name, with the
values that it has."
  (let ((found '()))
    (dolist (entry *cfg*)
      (destructuring-bind (name . value) (if (consp entry) entry (cons entry nil))
        (let ((there (or (assoc name found :test #'string=)
                         (first (push (list name) found)))))
          (when value (push value (cdr there))))))
    (loop for (name . values) in found
          collect (cons (format nil "CARGO_CFG_~A" (as-variable name))
                        (format nil "~{~A~^,~}" (sort (copy-list values) #'string<))))))

(defun script-environment (pkg out)
  "What the build script of PKG finds in its environment, beside what is there
already: ((name . value) ...), and no value for what is not to be there. OUT is
the directory for what it writes."
  (let ((release (not *overflow-checks*)) (links (toml-get (pkg-manifest pkg) "package" "links")))
    (append
     (pkg-environment pkg)
     (and links (list (cons "CARGO_MANIFEST_LINKS" links)))
     (loop for feature in (pkg-enabled pkg)
           collect (cons (format nil "CARGO_FEATURE_~A" (as-variable feature)) "1"))
     (let ((*cfg* (package-cfg pkg))) (cfg-variables))
     ;; what the scripts of the crates that it needs said for it to know
     (loop for (nil . other) in (pkg-edges pkg)
           for name = (toml-get (pkg-manifest other) "package" "links")
           when (and name (pkg-told other))
             append (loop for (key . value) in (told-metadata (pkg-told other))
                          collect (cons (format nil "DEP_~A_~A" (as-variable name) (as-variable key))
                                        value)))
     (list (cons "OUT_DIR" out)
           (cons "TARGET" (host-triple))
           (cons "HOST" (host-triple))
           (cons "NUM_JOBS" (format nil "~D" (processors)))
           (cons "OPT_LEVEL" (if release "3" "0"))
           (cons "DEBUG" (if release "false" "true"))
           (cons "PROFILE" (if release "release" "debug"))
           (cons "RUSTC" (command-of-ours "clrust-rustc"))
           (cons "CARGO_ENCODED_RUSTFLAGS" "")
           ;; (what these say is for the rustc that is not asked)
           (list "RUSTFLAGS") (list "RUSTC_WRAPPER") (list "RUSTC_WORKSPACE_WRAPPER")))))

(defun command-of-ours (name)
  "The system's name of the command NAME, one of those in bin/."
  (let ((home (truename *home*)))
    (sb-ext:native-namestring (or (file-in-p home (format nil "bin/~A" name))
                                  (cargo-error "`bin/~A` is not in `~A`, and a build script needs it"
                                               name (shown-directory home))))))

(defun target-directory (pkg)
  "Where what is made of the package that PKG is compiled for goes."
  (let ((target (uiop:getenv "CARGO_TARGET_DIR")))
    (directory-of (if (plusp (length target)) target (file-in (pkg-root pkg) "target/")))))

(defun script-directory (pkg)
  "Where what the build script of PKG writes is kept: under `target/clrust` of
the package that is being compiled, and one for each choice of features."
  (directory-of
   (file-in (target-directory pkg)
            (format nil "clrust/~A-~A-~(~36R~)/" (pkg-name pkg) (pkg-version-text pkg)
                    (sxhash (format nil "~A ~A ~{~A~^,~}"
                                    (sb-ext:native-namestring (pkg-directory pkg)) *overflow-checks*
                                    (sort (copy-list (pkg-enabled pkg)) #'string<)))))))

;;; ------------------------------------------------------------------
;;; What it says

(defun read-cfg (text)
  "TEXT as a script writes what is to be set, `modern` or `berths=\"3\"`, and as
*CFG* has it."
  (let ((equals (position #\= text)))
    (if equals
        (cons (string-trim " " (subseq text 0 equals)) (string-trim " \"" (subseq text (1+ equals))))
        (string-trim " " text))))

(defun lines-of (file)
  "The lines of FILE, one that a program wrote."
  (with-open-file (in file :external-format '(:utf-8 :replacement #\ufffd))
    (loop for line = (read-line in nil)
          while line collect (string-right-trim '(#\Return) line))))

(defun obey (pkg lines out began)
  "What LINES, which the build script of PKG printed, come to: a TOLD. OUT is the
directory for what it wrote, and BEGAN the second that it was started in."
  (let ((told (make-told :environment (list (cons "OUT_DIR" out)))) (refused nil) (says-when nil))
    (labels ((split (text line)
               (let ((equals (position #\= text)))
                 (unless equals
                   (cargo-error "invalid output in build script of `~A`: `~A`" (shown-package pkg) line))
                 (values (subseq text 0 equals) (subseq text (1+ equals)))))
             (linked (name)
               ;; (`static:+whole-archive=winch:hoist`)
               (let ((name (subseq name (1+ (or (position #\= name) -1)))))
                 (needs-c pkg "is linked with the library `~A`, which is not of Rust"
                          (subseq name 0 (position #\: name)))))
             (note (key value line new)
               (string-case key
                 ("rustc-cfg" (push (read-cfg value) (told-cfg told)))
                 ("rustc-env" (multiple-value-bind (name value) (split value line)
                                (push (cons name value) (told-environment told))))
                 ("rustc-link-lib" (linked value))
                 ("rerun-if-env-changed"
                  (setf says-when t)
                  (push (list :variable value) (told-asked told)))
                 ("rerun-if-changed"
                  (setf says-when t)
                  ;; (what is in a package that was fetched is as it was, and the
                  ;; way to what is not begins with `/` or goes up)
                  (when (or (not (pkg-fetched pkg)) (uiop:string-prefix-p "/" value) (search ".." value))
                    (let ((file (file-in (pkg-directory pkg) value)))
                      (push (list (if (and (not (pkg-fetched pkg)) (listp (names-in (sb-ext:native-namestring file))))
                                      :tree
                                      :file)
                                  (sb-ext:native-namestring file))
                            (told-asked told)))))
                 ("rustc-flags" (loop for (word next) on (remove "" (split-at #\Space value) :test #'string=)
                                      when (uiop:string-prefix-p "-l" word)
                                        do (linked (if (string= word "-l") (or next "") (subseq word 2)))))
                 ("warning"
                  (unless (pkg-fetched pkg)
                    (format (or *warning-output* *error-output*) "warning: ~A@~A: ~A~%"
                            (pkg-name pkg) (pkg-version-text pkg) value)))
                 ("error"
                  (if new
                      (progn (setf refused t)
                             (format *error-output* "error: ~A@~A: ~A~%"
                                     (pkg-name pkg) (pkg-version-text pkg) value))
                      (push (cons key value) (told-metadata told))))
                 ("metadata"
                  (if new
                      (multiple-value-bind (key value) (split value line)
                        (push (cons key value) (told-metadata told)))
                      (push (cons key value) (told-metadata told))))
                 (t (cond ((cl:some (lambda (start) (uiop:string-prefix-p start key))
                                    ;; (what a linker is told, when to run the script
                                    ;; again, and which names rustc is not to wonder at)
                                    '("rustc-link-" "rustc-cdylib-link-" "rerun-if-" "rustc-check-cfg")))
                          (new (cargo-error "invalid output in build script of `~A`: `~A`~%unknown key: `~A`"
                                            (shown-package pkg) line key))
                          (t (push (cons key value) (told-metadata told))))))))
      (dolist (line lines)
        (cond ((uiop:string-prefix-p "cargo::" line)
               (multiple-value-bind (key value) (split (subseq line 7) line) (note key value line t)))
              ((uiop:string-prefix-p "cargo:" line)
               ;; (one of the old kind that says nothing is passed over)
               (when (find #\= line)
                 (multiple-value-bind (key value) (split (subseq line 6) line)
                   (note key value line nil)))))))
    (when refused (cargo-error "build script of `~A` logged errors" (shown-package pkg)))
    ;; (of one that does not say when it is to be run again, any file may be why)
    (unless (or says-when (pkg-fetched pkg))
      (push (list :tree (sb-ext:native-namestring (truename (pkg-directory pkg)))) (told-asked told)))
    (setf (told-asked told) (environment-now (told-asked told) :read-since (and (not (pkg-fetched pkg)) began)))
    told))

;;; ------------------------------------------------------------------
;;; One clrust at a time
;;;
;;; What a build script writes lies in `target/clrust`, for the package that is
;;; compiled to take in. Another clrust that compiles the same package would
;;; run the script again meanwhile, and write there. So the first to run one has
;;; the directory to itself, until it has compiled what needs it: it has locked the
;;; file `lock` there, and the others wait. (A lock goes with the process that has
;;; it, however that ends.)

(defvar *target-held* nil
  "While a package is compiled, a list of one: what HOLD-TARGET has opened, or T where
the clrust that started this one holds it, or NIL as long as nobody had to.")

(defun call-with-target (thunk)
  (if *target-held*
      (funcall thunk)
      (let ((*target-held* (list nil)))
        (unwind-protect (funcall thunk)
          (when (integerp (first *target-held*))
            (sb-posix:close (first *target-held*)))))))

(defmacro with-target (() &body body)
  "Do BODY, which compiles a package or a part of one. If HOLD-TARGET was called in it,
others may go on afterwards."
  `(call-with-target (lambda () ,@body)))

(defun hold-target (pkg)
  "Wait until no other clrust runs the build scripts that are for the package which is
compiled, PKG or one that needs it, or compiles what they wrote; and have none begin until
WITH-TARGET is over."
  (unless (first *target-held*)
    (let ((file (file-in (target-directory pkg) "clrust/lock")))
      (ensure-directories-exist file)
      (let ((fd (sb-posix:open file (logior sb-posix:o-creat sb-posix:o-rdwr) #o644)))
        (setf (first *target-held*) fd)
        (handler-case (sb-posix:lockf fd sb-posix:f-tlock 0)
          (sb-posix:syscall-error ()
            (format *error-output* "clrust: waiting for another clrust, which compiles this package~%")
            (finish-output *error-output*)
            (sb-posix:lockf fd sb-posix:f-lock 0)))))))

;;; ------------------------------------------------------------------
;;; Running one

(defun script-process (pkg directory out)
  "Compile the build script of PKG and run it, in another process. What it
prints is in the files `output` and `stderr` of DIRECTORY then, and `started` is
there if it was compiled, and says what was read for that, as ENVIRONMENT-NOW has
it. => the process, which is over."
  (flet ((the-file (name) (file-in directory name)))
    (let* ((started (the-file "started"))
           (order (list :directory (sb-ext:native-namestring (truename (pkg-directory pkg)))
                        :root (sb-ext:native-namestring (pkg-root pkg))
                        :features (pkg-enabled pkg)
                        :release (not *overflow-checks*)
                        :started (sb-ext:native-namestring (merge-pathnames started))
                        :environment (script-environment pkg out))))
      (when (probe-file started) (delete-file started))
      (sb-ext:run-program (command-of-ours "clrust") '("build-script")
                          :input (make-string-input-stream
                                  (with-standard-io-syntax
                                    (let ((*package* (find-package :clrust.compiler)))
                                      (prin1-to-string order))))
                          :output (the-file "output") :if-output-exists :supersede
                          :error (the-file "stderr") :if-error-exists :supersede
                          :external-format :utf-8))))

(defun run-script (pkg)
  "Run the build script of PKG, which needs what it needs itself compiled, and do
as it says. => a TOLD."
  (refuse-c pkg)
  (hold-target pkg)
  (let* ((directory (script-directory pkg))
         (out (file-in directory "out/")))
    (ensure-directories-exist (directory-of out))
    (let* ((out (string-right-trim "/" (sb-ext:native-namestring (truename (directory-of out)))))
           (began (seconds-now))
           (process (script-process pkg directory out))
           (code (sb-ext:process-exit-code process)))
      (flet ((text (name &optional (start "  "))
               (let ((lines (lines-of (file-in directory name))))
                 (and lines (format nil "~{~A~^~%~}"
                                    (mapcar (lambda (line) (concatenate 'string start line)) lines))))))
        (cond ((not (probe-file (file-in directory "started")))
               (cargo-error "the build script of `~A` was not compiled:~%~A" (shown-package pkg)
                            (text "stderr" "")))
              ((or (/= code 0) (not (eq (sb-ext:process-status process) :exited)))
               (cargo-error "failed to run custom build command for `~A`~%~%~
                             Caused by:~%  process didn't exit successfully: ~:[signal~;exit status~]: ~D~
                             ~@[~%  --- stdout~%~A~%~]~@[~%  --- stderr~%~A~]"
                            (shown-package pkg) (eq (sb-ext:process-status process) :exited) code
                            (text "output") (text "stderr")))
              (t (let ((told (obey pkg (lines-of (file-in directory "output")) out began)))
                   (unless (pkg-fetched pkg)
                     (setf (told-asked told)
                           (append (read-form (file-in directory "started")) (told-asked told))))
                   told)))))))

(defun ensure-told (pkg)
  "PKG, or what of it is asked for, is about to be compiled: its build script is
run first, if it has one and that was not done."
  (unless (or (pkg-told pkg) (null (pkg-script-file pkg)))
    (setf (pkg-told pkg) (run-script pkg)))
  pkg)

(defun cli-build-script ()
  "What the other process does: read what it is to do, compile the script, and
be the script from then on. => its exit code."
  (destructuring-bind (&key directory root features release started environment)
      (with-standard-io-syntax
        (let ((*package* (find-package :clrust.compiler)) (*read-eval* nil))
          (read *standard-input*)))
    (let* ((*overflow-checks* (not release))
           (*lisp-callers* nil)
           (*target-held* (list t))     ; (who started this has it, and waits)
           (pkg (resolve-package directory :root root :features features
                                           :no-default-features t :kinds '(:build)))
           (file (pkg-script-file pkg))
           (*files-read* (make-hash-table :test 'equal)))
      (load-target pkg (cons (format nil "build-script-~A" (pathname-name file)) file) *crate-package*
                   (compile-dependencies pkg :kinds '(:build)))
      (loop for (name . value) in environment
            do (if value (sb-posix:setenv name value 1) (sb-posix:unsetenv name)))
      (set-current-dir directory)
      (write-form (files-asked) (sb-ext:parse-native-namestring started))
      (setf *args* (list (sb-ext:native-namestring file)))
      (call-main))))

;;; ------------------------------------------------------------------
;;; rustc, as far as a build script asks for it

(defun rustc-says-who (verbose)
  "What `rustc --version` prints, or `rustc --version --verbose`."
  (destructuring-bind (hash . day) *rustc-commit*
    (format t "rustc ~A (~A ~A) (clrust)~%" *rustc-version* (subseq hash 0 9) day)
    (when verbose
      (format t "binary: rustc~%commit-hash: ~A~%commit-date: ~A~%host: ~A~%release: ~A~%"
              hash day (host-triple) *rustc-version*))
    0))

(defun rustc-options (words)
  "WORDS, which rustc was given, as (option . value) each, by the long name of
the option; a file is that of NIL. Of an option that clrust knows nothing of
there is an error: what it asks for is not done."
  (let ((found '()))
    (loop while words
          do (let* ((word (pop words))
                    (long (uiop:string-prefix-p "--" word))
                    (equals (and long (position #\= word)))
                    (name (subseq word 0 (if long equals (min 2 (length word)))))
                    (own (cond (equals (subseq word (1+ equals)))
                               ((and (not long) (> (length word) 2)) (subseq word 2)))))
               (cond ((or (string= word "-") (not (option-word-p word))) (push (cons nil word) found))
                     ((member word '("-vV" "-Vv") :test #'string=)
                      (push '("--version") found) (push '("--verbose") found))
                     ((assoc word '(("-V" . "--version") ("-v" . "--verbose") ("-O") ("-g") ("--version")
                                    ("--verbose"))
                             :test #'string=)
                      (push (list (or (cdr (assoc word '(("-V" . "--version") ("-v" . "--verbose"))
                                                  :test #'string=))
                                      word))
                            found))
                     ((member name '("--crate-name" "--crate-type" "--emit" "--out-dir" "-o" "--edition"
                                     "--cfg" "--check-cfg" "--cap-lints" "--target" "-C" "--codegen"
                                     "-A" "--allow" "-W" "--warn" "-D" "--deny" "-F" "--forbid" "-L"
                                     "--error-format" "--color")
                              :test #'string=)
                      (push (cons name (or own (pop words) (error "`~A` is followed by a value" name)))
                            found))
                     (t (error "clrust is asked here whether something compiles, and knows nothing of `~A`"
                               word)))))
    (nreverse found)))

(defun as-rustc (words)
  "What `rustc WORDS` does, as far as a build script asks: it says which rustc
it is, or whether a file compiles. It makes nothing of the file. => the exit
code."
  (let ((options (rustc-options words)))
    (labels ((given (name) (cdr (assoc name options :test #'equal)))
             (all (name) (loop for (option . value) in options
                               when (equal option name) collect value))
             (edition () (let ((said (or (given "--edition") "2015")))
                           (if (member said '("2015" "2018" "2021" "2024") :test #'string=)
                               (parse-integer said)
                               (error "there is no edition `~A`" said)))))
      (when (assoc "--version" options :test #'equal)
        (return-from as-rustc (rustc-says-who (and (assoc "--verbose" options :test #'equal) t))))
      (when (and (given "--target") (string/= (given "--target") (host-triple)))
        (error "there is no target here but `~A`" (host-triple)))
      (let* ((name (if (rest (all nil)) (error "one file is compiled") (given nil)))
             (text (cond ((null name) (error "no input filename given"))
                         ((string= name "-") (source-text (uiop:slurp-stream-string *standard-input*)))
                         (t (read-file (source-file "rustc" name)))))
             (crate (crate-for *crate-package*))
             (*stable-only* t)
             (*lisp-callers* nil)
             (*cfg* (append (mapcar #'read-cfg (all "--cfg")) *cfg*)))
        (setf (crate-edition crate) (edition)
              (crate-externs crate) (and (search "extern crate proc_macro" text)
                                         (list (cons "proc_macro" (proc-macro-crate)))))
        (let* ((file (and (string/= name "-") (source-file "rustc" name)))
               (items (c-tree (nth-value 1 (compiled-forms text :file file)))))
          (unless (or (string/= (or (given "--crate-type") "bin") "bin")
                      (find-if (lambda (item) (and (eq (first item) :fn) (equal (getf (rest item) :name) "main")))
                               items))
            (error "`main` function not found in crate"))
          0)))))
