;;;; crates.lisp -- a package of cargo's, compiled: each crate that it needs
;;;; once, in a Lisp package of its own, and then itself (docs/adr/0029).

(in-package :clrust.compiler)

(defun package-directory-p (file)
  "Is FILE, which was given where a file of Rust may be, a directory with a
Cargo.toml in it?"
  (let ((there (ignore-errors (probe-file file))))
    (and there
         (null (pathname-name there))
         (null (pathname-type there))
         (file-in-p there "Cargo.toml")
         t)))

(defun crate-package-name (called version taken)
  "What the Lisp package of the crate that Rust calls CALLED is called:
RUST.MINIZ-OXIDE. TAKEN are the names that other crates have. A second version
of one crate says which it is: RUST.BITFLAGS@1.3.2."
  (let ((name (format nil "RUST.~A" (string-upcase (lisp-name called)))))
    (if (member name taken :test #'string=)
        (format nil "~A@~A" name (version-string version))
        name)))

(defun without-program-cfg ()
  "*CFG* without what is said of the program alone: its features, and `test`."
  (remove-if (lambda (entry) (or (equal entry "test")
                                 (and (consp entry) (equal (car entry) "feature"))))
             *cfg*))

(defun package-cfg (pkg)
  "What *CFG* is for a crate of PKG, but for what its build script said."
  (append (loop for feature in (pkg-enabled pkg) collect (cons "feature" feature))
          (without-program-cfg)))

(defun call-with-package (pkg called thunk &key test)
  "Call THUNK where what is compiled is a crate of PKG that is called CALLED."
  (let* ((told (pkg-told pkg))
         (*cfg* (append (and test '("test")) (and told (told-cfg told)) (package-cfg pkg)))
         (*crate-environment* (acons "CARGO_CRATE_NAME" called
                                     (append (and told (told-environment told)) (pkg-environment pkg)))))
    (with-target ()
      (when told (hold-target pkg))     ; (it may take in what its script wrote)
      (funcall thunk))))

(defparameter *proc-macro-file*
  (macrolet ((the-file ()
               (namestring (merge-pathnames "../library/proc_macro.rs"
                                            (or *compile-file-truename* *load-truename*)))))
    (the-file))
  "The file of the crate `proc_macro`.")

(defparameter *proc-macro-source*
  (with-open-file (in *proc-macro-file* :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in))))
  "The text of src/library/proc_macro.rs as it was when the compiler was loaded.")

(defun proc-macro-crate ()
  "The crate `proc_macro`, which the macros of a crate are written with: it is
compiled where the first crate is that asks for it."
  (let ((crate (crate-for "RUST.PROC-MACRO")))
    (unless (crate-called crate)
      (let ((*cfg* (without-program-cfg)) (*crate-environment* '()) (*lisp-callers* nil))
        (process *proc-macro-source* :package (crate-package crate)
                                     :name "src/library/proc_macro.rs")
        (setf (crate-called crate) "proc_macro")))
    crate))

(defun proc-macro-named-p (pkg)
  "Is a crate of PKG to be given `proc_macro`? One of procedural macros is, and
one whose first file asks for it, as rustc has it: that may be a library that
such macros are written with."
  (or (pkg-macros-p pkg)
      (let ((file (pkg-lib-file pkg)))
        (and file (search "extern crate proc_macro" (read-file file)) t))))

(defun make-crate-ready (crate pkg called externs)
  "CRATE is about to be compiled, from PKG: say what it is, and which crates it
may name."
  (setf (crate-called crate) called
        (crate-externs crate) externs
        (crate-edition crate) (pkg-edition pkg)
        (crate-kept crate) nil
        ;; (what a crate of its own needs drops for is not looked into: see drops.lisp)
        (crate-drops crate) t)
  crate)

(defun compile-library (pkg externs taken)
  "Compile and define the library of PKG, whose dependencies are, EXTERNS. => its CRATE."
  (let* ((called (pkg-lib-name pkg))
         (file (or (pkg-lib-file pkg)
                   (cargo-error "`~A` has no library, and is a dependency" (pkg-name pkg))))
         (crate (make-crate-ready
                 (crate-for (crate-package-name called (pkg-version pkg) taken)) pkg called externs))
         ;; (what is worth a warning in a crate from elsewhere is not the user's to
         ;; mend, and its files are as they were)
         (*warning-output* (if (pkg-fetched pkg) (make-broadcast-stream) *warning-output*))
         (*files-read* (if (pkg-fetched pkg) nil *files-read*))
         (*lisp-callers* nil))
    (call-with-package pkg called
                       (lambda ()
                         (process (read-file file) :package (crate-package crate)
                                                   :name (shown-file-name file) :file file)))
    crate))

(defun say-left-out (dep why)
  "Say WHY the tests are compiled without DEP, which only they need. => NIL."
  (format *error-output* "clrust: the tests are compiled without `~A`: ~A~%" (dep-key dep) why))

(defun compile-dependencies (root &key library (kinds '(:normal)) (only nil only-p))
  "Compile what ROOT depends on, each crate after those that it needs itself and
after its build script was run; and with LIBRARY the library of ROOT as well, if
it has one. Of its own dependencies those of KINDS are meant, as it was resolved
with, and its build script is run unless they are those of the script. => what a crate of ROOT may
name: ((name . CRATE) ...).
What does not change is not compiled again: see kept.lisp. With ONLY, a list of
packages, no others are compiled, and nothing of ROOT itself."
  (with-target ()
    (let* ((fetched (packages-to-keep root kinds))
           (by-path (packages-by-path root kinds fetched))
           (may-keep (and (not only-p) (go-on-from-what-is-kept root kinds fetched by-path)))
           (kept (compiled-before (append fetched by-path)))
           (began (get-internal-real-time))
           (made '())
           (new '())                      ; those of BY-PATH that are compiled: (package . KEPT-CRATE)
           (taken (loop for (nil . there) in kept
                        collect (package-name (crate-package (kept-crate-crate there))))))
      (labels ((externs-of (pkg kinds)
                 (append
                  (loop for (dep . other) in (reverse (pkg-edges pkg))
                        for crate = (and (member (dep-kind dep) kinds)
                                         (handler-case (compiled other)
                                           ;; (the tests may do without, as far as they can)
                                           (needs-c (e)
                                             (unless (eq (dep-kind dep) :dev) (error e))
                                             (say-left-out dep e))))
                        when crate
                          collect (cons (if (string= (dep-key dep) (dep-package dep))
                                            (pkg-lib-name other)
                                            (as-crate-name (dep-key dep)))
                                        crate))
                  (and (proc-macro-named-p pkg) (list (cons "proc_macro" (proc-macro-crate))))))
               (told (pkg)
                 (handler-case (ensure-told pkg)
                   ;; (who needs it is said too)
                   (needs-c () (error 'needs-c :message (trouble-with root)))))
               (compiled (pkg)
                 (or (cdr (assoc pkg made))
                     (let ((there (cdr (assoc pkg kept))))
                       (when there
                         (setf (pkg-told pkg) (kept-crate-told there))
                         (write-string (kept-crate-warnings there) (or *warning-output* *error-output*))
                         (push (cons pkg (kept-crate-crate there)) made)
                         (kept-crate-crate there)))
                     (let* ((externs (externs-of pkg '(:normal)))
                            (crate (cond ((member pkg fetched) (compile-once (told pkg) externs taken))
                                         ((member pkg by-path)
                                          (let ((one (compile-by-path pkg externs taken #'told)))
                                            (push (cons pkg one) new)
                                            (kept-crate-crate one)))
                                         (t (compile-library (told pkg) externs taken)))))
                       (push (cons pkg crate) made)
                       (push (package-name (crate-package crate)) taken)
                       crate)))
               (worth-keeping-p ()
                 (and may-keep new (not (equal *kept* (kept-key-of (append fetched by-path))))
                      (> (- (get-internal-real-time) began)
                         (* *seconds-worth-keeping* internal-time-units-per-second)))))
        (when only-p
          (dolist (pkg only)
            ;; (one that is not to be had is met again, and said, where it is asked for)
            (handler-case (compiled pkg) (needs-c () nil)))
          (return-from compile-dependencies nil))
        ;; (what only its tests need may need PKG itself: its library, as others
        ;; have it, is compiled once then as well)
        (let ((externs (externs-of root kinds)))
          (when (worth-keeping-p)
            (keep-by-path root (append fetched by-path) (reverse new)))
          (unless (member :build kinds) (told root))
          (if (and library (pkg-lib-file root))
              (acons (pkg-lib-name root) (compiled root) externs)
              externs))))))

(defun load-crate (directory &key features (default-features t) (package *crate-package*))
  "Compile and define the library of the package in DIRECTORY, one with a
Cargo.toml, and before it every crate that it needs. FEATURES are the names of
features of its own to turn on, and with DEFAULT-FEATURES the `default` one is
too. What it is called is a name for the Rust of PACKAGE from then on:
`hull::build(4)`. Returns its Lisp package, whose exports are what is `pub` in
it. Each module of it is a package under that."
  (let ((pkg (resolve-package directory :features features
                                        :no-default-features (not default-features))))
    (unless (pkg-lib-file pkg) (cargo-error "`~A` has no library" (pkg-name pkg)))
    (let* ((externs (compile-dependencies pkg :library t))
           (own (first externs))
           (crate (crate-for package)))
      (setf (crate-externs crate) (cons own (remove (car own) (crate-externs crate)
                                                    :key #'car :test #'string=))
            (crate-drops crate) t)
      (crate-package (cdr own)))))

;;; ------------------------------------------------------------------
;;; Programs and tests

(defun the-program (pkg name)
  "The program of PKG to run: the one called NAME, or the only one, or the one
that its manifest says. => (name . file)."
  (let* ((programs (pkg-targets pkg "bin" "src/bin/"))
         (name (or name (toml-get (pkg-manifest pkg) "package" "default-run"))))
    (flet ((names () (format nil "~{`~A`~^, ~}" (mapcar #'car programs))))
      (cond ((null programs) (cargo-error "`~A` has no program to run" (pkg-name pkg)))
            (name (or (assoc name programs :test #'string=)
                      (cargo-error "`~A` has no program `~A`: it has ~A" (pkg-name pkg) name (names))))
            ((rest programs)
             (cargo-error "`~A` has more than one program: say which, with `--bin NAME` before the directory, of ~A"
                          (pkg-name pkg) (names)))
            (t (first programs))))))

(defun load-target (pkg target package externs &key test)
  "Compile the program or the file of tests TARGET, (name . file), of PKG into
the Lisp package PACKAGE, where it may name EXTERNS. => its compilation."
  (destructuring-bind (name . file) target
    (let ((called (as-crate-name name)))
      (make-crate-ready (crate-for package) pkg nil externs)
      (call-with-package pkg called
                         (lambda ()
                           (nth-value 1 (process (read-file file) :package package
                                                                  :name (shown-file-name file)
                                                                  :file file)))
                         :test test))))

(defun load-program (directory package &rest options &key bin &allow-other-keys)
  "Compile the program of the package in DIRECTORY into the Lisp package
PACKAGE. => its compilation, and what the program is called."
  (let* ((pkg (apply #'resolve-package directory :allow-other-keys t options))
         (target (the-program pkg bin)))
    (values (with-target () (load-target pkg target package (compile-dependencies pkg :library t)))
            (car target))))

(defun load-crate-with (directory options)
  "Have the package in DIRECTORY at hand, for the prompt: its library, or its
program where it has no library. OPTIONS are as RUN has them."
  (if (pkg-lib-file (read-package directory))
      (load-crate directory :features (getf options :features)
                            :default-features (not (getf options :no-default-features)))
      (apply #'load-program directory *crate-package* options)))

(defun expand-package (directory options)
  "Print the Lisp that the package in DIRECTORY compiles to: that of its
program, or of its library if it has no program, and not of what it needs."
  (let* ((pkg (apply #'resolve-package directory :allow-other-keys t options))
         (program (or (getf options :bin) (pkg-targets pkg "bin" "src/bin/")))
         (file (if program (cdr (the-program pkg (getf options :bin))) (pkg-lib-file pkg))))
    (unless file (cargo-error "`~A` has no program and no library" (pkg-name pkg)))
    (let ((crate (crate-for *crate-package*)))
      (make-crate-ready crate pkg nil (compile-dependencies pkg :library program))
      (call-with-package pkg (as-crate-name (pathname-name file))
                         (lambda () (expand (read-file file) :file file))))))

(defun fresh-package (name)
  "A Lisp package called NAME with nothing in it, for a crate."
  (when (find-package name)
    (remhash (find-package name) *crates*)
    (delete-package name))
  (make-package name :use '(:cl)))

(defun call-in-directory (directory thunk)
  "Call THUNK with DIRECTORY as the one that files are looked for from, and
that a program which is started inherits; then go back."
  (let ((before (sb-unix:posix-getcwd))
        (*default-pathname-defaults* *default-pathname-defaults*))
    (set-current-dir (sb-ext:native-namestring directory))
    (unwind-protect (funcall thunk)
      (set-current-dir before))))

(defun test-package (directory &rest options &key lib test bin (stream *standard-output*)
                                              filters exact ignored include-ignored no-fail-fast
                               &allow-other-keys)
  "Compile and run the tests of the package in DIRECTORY, as `cargo test` does:
those in its library, those in its programs, and then those of each file in
`tests`, which is a crate that uses the library. They run in DIRECTORY. What fails to compile has
failed. After one of these has failed the rest are left, unless NO-FAIL-FAST
is true. LIB, BIN and TEST say to run no more than those of the library, or of
the one program or file that is called so. => true if nothing failed."
  (multiple-value-bind (pkg left-out)
      (apply #'resolve-package directory :kinds '(:normal :dev) :allow-other-keys t options)
    (let* ((some-only (or lib test bin))
           (library (pkg-lib-file pkg))
           ;; (its own library is the first of them, if it has one)
           (externs (compile-dependencies pkg :library t :kinds '(:normal :dev)))
           (root (truename (pkg-directory pkg)))
           (failed nil))
      (loop for (dep . why) in left-out do (say-left-out dep why))
      (flet ((run-target (target what externs)
               (when (and failed (not no-fail-fast)) (return-from test-package nil))
               (format *error-output* "~&     Running ~A~%"
                       (format nil "~:[unittests ~;~]~A" (string= what "tests")
                               (enough-namestring (cdr target) root)))
               (finish-output *error-output*)
               (handler-case
                   (let* ((package (fresh-package (format nil "RUST-USER/~A-~A" (string-upcase what)
                                                          (string-upcase (car target)))))
                          (compilation (load-target pkg target package externs :test t)))
                     (unless (call-in-directory
                              root
                              (lambda ()
                                (run-tests :package package :names (c-tests compilation)
                                           :filters filters :exact exact :ignored ignored
                                           :include-ignored include-ignored :stream stream)))
                       (setf failed t)))
                 (rust-compile-error (e)
                   (format *error-output* "~A~%" e)
                   (setf failed t)))))
        (when (and library (or lib (not some-only)))
          (run-target (cons (pkg-lib-name pkg) library) "lib" (rest externs)))
        (dolist (target (sort (copy-list (pkg-targets pkg "bin" "src/bin/")) #'string< :key #'car))
          (when (or (equal bin (car target)) (not some-only))
            (run-target target "bin" externs)))
        (dolist (target (pkg-targets pkg "test" "tests/"))
          (when (or (equal test (car target)) (not some-only))
            (run-target target "tests" externs))))
      (not failed))))
