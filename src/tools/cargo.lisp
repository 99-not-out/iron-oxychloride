;;;; cargo.lisp -- what a Cargo.toml says: which crates a crate needs, which
;;;; versions of them, where they are, and with which of their features.
;;;;
;;;; Nothing is fetched (docs/adr/0029). A crate is found by the `path` that a
;;;; manifest gives, in a `vendor` directory beside the root's manifest, or
;;;; where cargo keeps what it has fetched. Features are resolved as cargo's
;;;; resolver 2 does it: those that only a build script, another machine or a
;;;; test would ask for are not asked for. (What a build script needs is looked
;;;; for by itself: see build-scripts.lisp.) tests/crates.py holds the choices
;;;; made here to those of `cargo tree`.

(in-package :clrust.compiler)

(define-condition cargo-error (error)
  ((message :initarg :message :reader cargo-error-message))
  (:report (lambda (e stream) (write-string (cargo-error-message e) stream))))

(defun cargo-error (fmt &rest args)
  (error 'cargo-error :message (apply #'format nil fmt args)))

;;; ------------------------------------------------------------------
;;; Versions: (major minor patch . pre), PRE a list of numbers and strings

(defun split-at (char string)
  (loop for start = 0 then (1+ end)
        for end = (position char string :start start)
        collect (subseq string start end)
        while end))

(defun digits-p (string)
  (and (plusp (length string)) (every #'digit-char-p string)))

(defun parse-version (string)
  "\"1.4.0-rc.1+build\" => (1 4 0 \"rc\" 1), and NIL of what is no version."
  (let* ((plain (subseq string 0 (position #\+ string)))
         (dash (position #\- plain))
         (numbers (split-at #\. (subseq plain 0 dash))))
    (and (= (length numbers) 3)
         (every #'digits-p numbers)
         (append (mapcar #'parse-integer numbers)
                 (and dash
                      (mapcar (lambda (part) (if (digits-p part) (parse-integer part) part))
                              (split-at #\. (subseq plain (1+ dash)))))))))

(defun version-before-p (a b)
  "Is the version A older than B? One that is not out yet is older than itself
when it is: 1.0.0-rc.1 than 1.0.0."
  (loop for x in (subseq a 0 3)
        for y in (subseq b 0 3)
        do (cond ((< x y) (return-from version-before-p t))
                 ((> x y) (return-from version-before-p nil))))
  (let ((a (nthcdr 3 a)) (b (nthcdr 3 b)))
    (cond ((null a) nil)
          ((null b) t)
          (t (loop
               (let ((x (pop a)) (y (pop b)))
                 (cond ((null y) (return nil))
                       ((null x) (return t))
                       ((equal x y))
                       ((and (integerp x) (integerp y)) (return (< x y)))
                       ((integerp x) (return t))
                       ((integerp y) (return nil))
                       (t (return (and (string< x y) t))))))))))

(defun comparator-holds-p (comparator version)
  "Does VERSION meet COMPARATOR, one of the parts of what a manifest asks for:
`1.2`, `^1.2`, `~1.2`, `=1.2.3`, `>=1`, `<2`, `1.*` or `*`?"
  (let* ((text (string-trim " " comparator))
         (start (or (position-if-not (lambda (c) (find c "^~=<>")) text) (length text)))
         (op (subseq text 0 start))
         (rest (string-left-trim " " (subseq text start)))
         (plain (subseq rest 0 (position #\+ rest)))
         (dash (position #\- plain))
         (parts (remove-if (lambda (part) (member part '("*" "x" "X" "") :test #'string=))
                           (split-at #\. (subseq plain 0 dash))))
         (star (/= (length parts) (length (split-at #\. (subseq plain 0 dash)))))
         (numbers (mapcar #'parse-integer
                          (if (every #'digits-p parts)
                              parts
                              (cargo-error "`~A` is no version that can be asked for" comparator))))
         (n (length numbers))
         (pre (and dash (nthcdr 3 (parse-version (format nil "0.0.0-~A" (subseq plain (1+ dash)))))))
         (low (append numbers (make-list (- 3 n) :initial-element 0) pre)))
    (labels ((next (k)                  ; the first version past those that begin with K of the numbers
               (append (subseq low 0 (1- k)) (list (1+ (nth (1- k) low)))
                       (make-list (- 3 k) :initial-element 0)))
             (from-to (low high)
               (and (not (version-before-p version low))
                    (version-before-p version high)
                    ;; (2.0.0-rc.1 comes before 2.0.0, and is not of 1)
                    (not (and (nthcdr 3 version) (equal (subseq version 0 3) (subseq high 0 3)))))))
      (cond ((= n 0) t)
            ((and star (member op '("" "=") :test #'string=)) (from-to low (next n)))
            ((string= op "=") (if (= n 3) (equal version low) (from-to low (next n))))
            ((string= op "~") (from-to low (next (min n 2))))
            ((string= op ">=") (not (version-before-p version low)))
            ((string= op ">") (if (= n 3)
                                  (version-before-p low version)
                                  (not (version-before-p version (next n)))))
            ((string= op "<") (version-before-p version low))
            ((string= op "<=") (if (= n 3)
                                   (not (version-before-p low version))
                                   (version-before-p version (next n))))
            ((member op '("" "^") :test #'string=)
             ;; up to the next change of the first number that is not 0
             (from-to low (next (let ((at (position-if #'plusp numbers))) (if at (1+ at) n)))))
            (t (cargo-error "`~A` is no version that can be asked for" comparator))))))

(defun version-meets-p (version requirement)
  "Does VERSION meet REQUIREMENT, as a manifest writes one: `>=1.2, <1.5`? One
that is not out yet meets only what names one of the same three numbers."
  (let ((comparators (split-at #\, requirement)))
    (and (every (lambda (comparator) (comparator-holds-p comparator version)) comparators)
         (or (null (nthcdr 3 version))
             (let ((start (format nil "~{~D~^.~}-" (subseq version 0 3))))
               (cl:some (lambda (comparator) (search start comparator)) comparators))))))

(defun version-string (version)
  (format nil "~{~D~^.~}~@[-~{~A~^.~}~]" (subseq version 0 3) (nthcdr 3 version)))

;;; ------------------------------------------------------------------
;;; Manifests

(defstruct dep
  "One dependency, as a manifest gives it."
  key                                   ; what it is called there, which features say
  package                               ; and what the crate is called, if it is renamed
  requirement                           ; "1.2"
  path                                  ; the directory that it is in, where that is said
  optional
  (default-features t)
  features
  kind)                                 ; :NORMAL; :DEV for one that only the tests need, and
                                        ; :BUILD for one that only the build script does

(defstruct pkg
  "A package: what its Cargo.toml says, and what is made of that."
  name version directory manifest
  version-text                          ; the version as the manifest has it, `+build` and all
  fetched                               ; true of one that is not the user's own: cargo's, or vendored
  read                                  ; (:file name . stamp), its Cargo.toml as it was read: see ENVIRONMENT-NOW
  dependencies                          ; its DEPs for this machine
  optional                              ; the keys of all that are optional, for any machine
  trouble                               ; why nothing can be made of it, if nothing can
  root                                  ; the directory with the lock, where `target` is
  told                                  ; what its build script said, when that was run
  ;; what is asked of it: see RESOLVE
  (enabled '())                         ; its features that are on
  (wanted '())                          ; the keys of the optional dependencies that are
  (asked '())                           ; (key . feature): what its features ask of its dependencies
  (edges '()))                          ; (dep . pkg) of each dependency that is on

(defmethod print-object ((pkg pkg) stream)
  (print-unreadable-object (pkg stream :type t)
    (format stream "~A ~A" (pkg-name pkg) (version-string (pkg-version pkg)))))

(defun directory-of (path)
  "PATH, a pathname or the system's name of a directory, as a directory."
  (let ((name (if (pathnamep path) (sb-ext:native-namestring path) path)))
    (sb-ext:parse-native-namestring name nil *default-pathname-defaults* :as-directory t)))

(defun file-in (directory name)
  "The file that NAME, which may go down through directories, is under
DIRECTORY; or that it is by itself, where it begins at the root."
  (sb-ext:parse-native-namestring
   (if (uiop:string-prefix-p "/" name)
       name
       (concatenate 'string (sb-ext:native-namestring (directory-of directory)) name))))

(defun file-in-p (directory name)
  "FILE-IN, if there is such a file."
  (let* ((file (file-in directory name)) (there (ignore-errors (probe-file file))))
    (and there (pathname-name there) file)))

(defvar *manifests* nil
  "While crates are looked for: the manifests that were read, by the names of
their files.")

(defun read-toml (file)
  "The table that FILE holds."
  (flet ((made ()
           (handler-case (parse-toml (read-file file))
             (toml-error (e)
               (setf (toml-error-file e) (sb-ext:native-namestring file))
               (error e)))))
    (if *manifests*
        (let ((name (sb-ext:native-namestring (truename file))))
          (or (gethash name *manifests*) (setf (gethash name *manifests*) (made))))
        (made))))

(defun truth (value) (eq value :true))

(defun workspace-of (directory)
  "The manifest of the workspace that the package in DIRECTORY is of, and the
directory that it is in; or NIL."
  (let* ((own (toml-get (read-toml (file-in directory "Cargo.toml")) "package" "workspace"))
         (from (if own (file-in directory own) directory)))
    (loop for up = (truename (directory-of from)) then (uiop:pathname-parent-directory-pathname up)
          for file = (file-in-p up "Cargo.toml")
          do (when file
               (let ((manifest (read-toml file)))
                 (when (toml-get manifest "workspace") (return (values manifest up)))))
          until (<= (length (pathname-directory up)) 1))))

(defun inherited (manifest directory &rest path)
  "What is at PATH in MANIFEST, or what the workspace says it is where
MANIFEST says `x.workspace = true`."
  (let ((value (apply #'toml-get manifest path)))
    (if (and (hash-table-p value) (truth (gethash "workspace" value)))
        (apply #'toml-get (workspace-of directory) "workspace" path)
        value)))

(defun host-triple ()
  "This machine as a manifest may name one: `aarch64-apple-darwin`."
  (flet ((is (name) (cdr (assoc name (remove-if-not #'consp *cfg*) :test #'string=))))
    (let ((os (is "target_os")) (env (is "target_env")))
      (format nil "~A-~A-~A~@[-~A~]" (is "target_arch") (is "target_vendor")
              (if (string= os "macos") "darwin" os)
              (and (plusp (length env)) env)))))

(defun target-here-p (target)
  "Is TARGET, which a manifest has dependencies for, this machine? It is the
name of one, or `cfg(...)`."
  (if (and (> (length target) 4) (string= "cfg(" target :end2 4))
      (cfg-holds-p (call-with-tokens (subseq target 4 (1- (length target))) #'parse-cfg-condition))
      (string= target (host-triple))))

(defun strings-of (value)
  "The strings of an array."
  (and (typep value 'simple-vector) (remove-if-not #'stringp (coerce value 'list))))

(defun read-dep (key value kind directory)
  "The dependency KEY of a manifest in DIRECTORY, which says VALUE of it: a
version, or a table."
  (let* ((shared (and (hash-table-p value) (truth (gethash "workspace" value))))
         (from directory)
         (said (cond ((not shared) value)
                     (t (multiple-value-bind (workspace up) (workspace-of directory)
                          (setf from up)
                          (or (toml-get workspace "workspace" "dependencies" key)
                              (cargo-error "`~A` is said to be a dependency of the workspace, which has ~
                                            none by that name" key))))))
         (path (toml-get said "path")))
    (when (and (toml-get said "git") (not path))
      (cargo-error "`~A` is a dependency from git, which is not looked for: ~
                    put it in a directory, and give its `path`" key))
    (make-dep :key key
              :package (or (toml-get said "package") key)
              :requirement (if (stringp said) said (or (toml-get said "version") "*"))
              :path (and path (file-in from path))
              :optional (or (truth (toml-get said "optional")) (truth (toml-get value "optional")))
              :default-features
              (flet ((off (table)
                       (cl:some (lambda (name) (eq (toml-get table name) :false))
                                '("default-features" "default_features"))))
                ;; (a member of a workspace may ask for them where that does not)
                (if shared
                    (or (not (off said)) (truth (toml-get value "default-features")))
                    (not (off said))))
              :features (append (strings-of (toml-get said "features"))
                                (and shared (strings-of (toml-get value "features"))))
              :kind kind)))

(defun read-deps (manifest directory)
  "The dependencies that MANIFEST, of the package in DIRECTORY, has for this
machine."
  (let ((found '()))
    (flet ((these (table)
             (loop for (names kind) in '((("dependencies") :normal)
                                         (("dev-dependencies" "dev_dependencies") :dev)
                                         (("build-dependencies" "build_dependencies") :build))
                   do (dolist (name names)
                        (loop for (key . value) in (toml-pairs (toml-get table name))
                              do (push (read-dep key value kind directory) found))))))
      (these manifest)
      (loop for (target . table) in (toml-pairs (toml-get manifest "target"))
            when (target-here-p target) do (these table)))
    (nreverse found)))

(defun optional-keys (manifest)
  "What the optional dependencies of MANIFEST are called, for whatever machine."
  (let ((keys '()))
    (flet ((these (table)
             (dolist (name '("dependencies" "build-dependencies" "build_dependencies"))
               (loop for (key . value) in (toml-pairs (toml-get table name))
                     when (and (hash-table-p value) (truth (gethash "optional" value)))
                       do (pushnew key keys :test #'string=)))))
      (these manifest)
      (loop for (nil . table) in (toml-pairs (toml-get manifest "target")) do (these table)))
    keys))

(defun read-package (directory &optional fetched)
  "The package whose manifest is in DIRECTORY."
  (let* ((directory (directory-of directory))
         (file (or (file-in-p directory "Cargo.toml")
                   (cargo-error "could not find `Cargo.toml` in `~A`"
                                (shown-directory directory))))
         (read (first (environment-now (list (list :file (sb-ext:native-namestring (truename file))))
                                       :read-since (seconds-now))))
         (manifest (read-toml file))
         (name (toml-get manifest "package" "name")))
    (unless name
      (cargo-error (if (toml-get manifest "workspace")
                       "`~A` is of a workspace, and of no package: say which of its packages is meant"
                       "`~A` names no package")
                   (sb-ext:native-namestring file)))
    (make-pkg :name name :directory directory :manifest manifest :fetched fetched :read read
              :version-text (or (inherited manifest directory "package" "version") "0.0.0")
              :version (or (parse-version (or (inherited manifest directory "package" "version") "0.0.0"))
                           (cargo-error "`~A` is no version, of `~A`"
                                        (toml-get manifest "package" "version") name))
              :dependencies (read-deps manifest directory)
              :optional (optional-keys manifest))))

(defun pkg-edition (pkg)
  (let ((edition (inherited (pkg-manifest pkg) (pkg-directory pkg) "package" "edition")))
    (if (and (stringp edition) (digits-p edition)) (parse-integer edition) 2015)))

(defun pkg-macros-p (pkg)
  "Is the library of PKG one of procedural macros?"
  (or (truth (toml-get (pkg-manifest pkg) "lib" "proc-macro"))
      (truth (toml-get (pkg-manifest pkg) "lib" "proc_macro"))))

(defun as-crate-name (name) (substitute #\_ #\- name))

(defun pkg-lib-name (pkg)
  "What a program calls the library of PKG, unless it renames it."
  (or (toml-get (pkg-manifest pkg) "lib" "name") (as-crate-name (pkg-name pkg))))

(defun pkg-lib-file (pkg)
  "The file of the library of PKG, or NIL if it has none."
  (let ((path (toml-get (pkg-manifest pkg) "lib" "path")))
    (if path
        (file-in (pkg-directory pkg) path)
        (file-in-p (pkg-directory pkg) "src/lib.rs"))))

(defun rust-files-in (directory)
  "The programs in DIRECTORY, as `src/bin` and `tests` hold them: each file, and
the `main.rs` of each directory. => ((name . file) ...), by name."
  (let ((directory (directory-of directory)) (found '()))
    (when (ignore-errors (probe-file directory))
      (dolist (entry (ignore-errors
                      (directory (merge-pathnames (make-pathname :name :wild :type :wild) directory)
                                 :resolve-symlinks nil)))
        (cond ((and (pathname-name entry) (equal (pathname-type entry) "rs"))
               (push (cons (pathname-name entry) entry) found))
              ((null (pathname-name entry))
               (let ((main (file-in-p entry "main.rs")))
                 (when main (push (cons (car (last (pathname-directory entry))) main) found)))))))
    (sort found #'string< :key #'car)))

(defun pkg-targets (pkg table where)
  "The programs of PKG of the kind that TABLE names, \"bin\" or \"test\": those
that its manifest lists, and those that are found WHERE they are looked for."
  (let* ((manifest (pkg-manifest pkg)) (directory (pkg-directory pkg))
         (found (append (and (string= table "bin")
                             (let ((main (file-in-p directory "src/main.rs")))
                               (and main (list (cons (pkg-name pkg) main)))))
                        (rust-files-in (file-in directory where))))
         (listed (loop for said across (or (toml-get manifest table) #())
                       for name = (toml-get said "name")
                       for path = (toml-get said "path")
                       when (every (lambda (feature) (member feature (pkg-enabled pkg) :test #'string=))
                                   (strings-of (toml-get said "required-features")))
                         collect (cons name (if path
                                                (file-in directory path)
                                                (or (cdr (assoc name found :test #'equal))
                                                    (cargo-error "can't find `~A` of `~A`"
                                                                 name (pkg-name pkg)))))))
         (left-out (loop for said across (or (toml-get manifest table) #())
                         collect (toml-get said "name")))
         (auto (toml-get manifest "package" (format nil "auto~As" table))))
    (append listed
            (and (not (eq auto :false))
                 (remove-if (lambda (target)
                              (or (member (car target) left-out :test #'equal)
                                  (member (cdr target) listed :key #'cdr :test #'equal)))
                            found)))))

(defun pkg-environment (pkg)
  "What cargo tells rustc of PKG, for `env!`."
  (flet ((said (name)
           (let ((value (inherited (pkg-manifest pkg) (pkg-directory pkg) "package" name)))
             (cond ((stringp value) value)
                   ((typep value 'simple-vector) (format nil "~{~A~^:~}" (coerce value 'list)))
                   (t "")))))
    (let ((directory (string-right-trim "/" (sb-ext:native-namestring
                                             (truename (pkg-directory pkg)))))
          (version (pkg-version pkg)))
      (list (cons "CARGO_MANIFEST_DIR" directory)
            (cons "CARGO_MANIFEST_PATH" (format nil "~A/Cargo.toml" directory))
            (cons "CARGO_PKG_NAME" (pkg-name pkg))
            (cons "CARGO_PKG_VERSION" (pkg-version-text pkg))
            (cons "CARGO_PKG_VERSION_MAJOR" (format nil "~D" (first version)))
            (cons "CARGO_PKG_VERSION_MINOR" (format nil "~D" (second version)))
            (cons "CARGO_PKG_VERSION_PATCH" (format nil "~D" (third version)))
            (cons "CARGO_PKG_VERSION_PRE" (format nil "~{~A~^.~}" (nthcdr 3 version)))
            (cons "CARGO_PKG_AUTHORS" (said "authors"))
            (cons "CARGO_PKG_DESCRIPTION" (said "description"))
            (cons "CARGO_PKG_HOMEPAGE" (said "homepage"))
            (cons "CARGO_PKG_REPOSITORY" (said "repository"))
            (cons "CARGO_PKG_LICENSE" (said "license"))
            (cons "CARGO_PKG_LICENSE_FILE" (said "license-file"))
            (cons "CARGO_PKG_RUST_VERSION" (said "rust-version"))
            (cons "CARGO_PKG_README" (said "readme"))))))

;;; ------------------------------------------------------------------
;;; Finding a dependency

(defstruct lookout
  "What is known while the crates that a package needs are looked for."
  root                                  ; the directory with the lock and `vendor`
  lock                                  ; ((name version . dependencies) ...), from Cargo.lock
  patches                               ; the root's `[patch]` tables, one after the other
  (packages (make-hash-table :test 'equal))) ; directory -> PKG

(defun read-lock (directory)
  "What the Cargo.lock in DIRECTORY says, if there is one."
  (let ((file (file-in-p directory "Cargo.lock")))
    (when file
      (loop for entry across (or (toml-get (read-toml file) "package") #())
            collect (list* (toml-get entry "name") (parse-version (toml-get entry "version"))
                           (loop for text in (strings-of (toml-get entry "dependencies"))
                                 for (name version) = (split-at #\Space text)
                                 collect (cons name (and version (parse-version version)))))))))

(defun cargo-home ()
  (let ((home (uiop:getenv "CARGO_HOME")))
    (if (plusp (length home))
        (directory-of home)
        (merge-pathnames ".cargo/" (user-homedir-pathname)))))

(defun directories-in (directory)
  (ignore-errors
   (directory (merge-pathnames (make-pathname :directory '(:relative :wild)) (directory-of directory)))))

(defun versions-there (name lookout)
  "The versions of the crate NAME that are here: ((version . directory) ...),
the newest first. Those that are vendored are the only ones, if any is."
  (flet ((called (directory)
           ;; the version in `NAME-1.2.3`, the name of a directory; T of `NAME`
           (let ((own (car (last (pathname-directory directory)))) (n (length name)))
             (cond ((string= own name) t)
                   ((and (> (length own) (1+ n)) (string= name own :end2 n) (char= (char own n) #\-))
                    (parse-version (subseq own (1+ n)))))))
         (newest-first (found) (sort found (lambda (a b) (version-before-p (car b) (car a))))))
    (or (newest-first
         (loop for directory in (directories-in (file-in (lookout-root lookout) "vendor"))
               when (and (called directory) (file-in-p directory "Cargo.toml"))
                 collect (cons (pkg-version (read-package directory t)) directory)))
        (newest-first
         (loop for registry in (directories-in (merge-pathnames "registry/src/" (cargo-home)))
               append (loop for directory in (directories-in registry)
                            for version = (called directory)
                            when (consp version) collect (cons version directory)))))))

(defun package-in (directory lookout &optional fetched)
  "The PKG in DIRECTORY: one for each, however often it is asked for."
  (let ((name (sb-ext:native-namestring (or (ignore-errors (truename (directory-of directory)))
                                            (directory-of directory)))))
    (or (gethash name (lookout-packages lookout))
        (let ((pkg (read-package directory fetched)))
          (setf (pkg-root pkg) (lookout-root lookout)
                (gethash name (lookout-packages lookout)) pkg)))))

(defun shown-directory (directory)
  (string-right-trim "/" (sb-ext:native-namestring (directory-of directory))))

(defun locked-version (name from requirement lookout)
  "The version of the crate NAME that the lock gives to the package FROM, if
there is a lock and it still meets REQUIREMENT."
  (let ((entry (find-if (lambda (entry)
                          (and (string= (first entry) (pkg-name from))
                               (equal (second entry) (pkg-version from))))
                        (lookout-lock lookout))))
    (loop for (other . version) in (cddr entry)
          ;; (which version is said only where there is more than one)
          for found = (and (string= other name)
                           (or version
                               (second (assoc name (lookout-lock lookout) :test #'string=))))
          when (and found (version-meets-p found requirement)) return found)))

(defun choose-version (fitting lookout)
  "Which of FITTING, as VERSIONS-THERE has them, to take: the newest, or one
that is in use already and that one who asks for it might be given the newest
in the place of."
  (or (find-if (lambda (entry)
                 (and (version-meets-p (car (first fitting)) (version-string (car entry)))
                      (gethash (sb-ext:native-namestring (cdr entry)) (lookout-packages lookout))))
               fitting)
      (first fitting)))

(defun not-here (name wanted requirement there lookout)
  "What stands for the crate NAME, which is not to be had: the version WANTED
of it, or one that meets REQUIREMENT. THERE are those that are here."
  (make-pkg :name name :version (or wanted '(0 0 0)) :fetched t
            :trouble
            (format nil "~A is not here~@[, only ~{~A~^, ~}~]: `cargo fetch` in `~A` gets it"
                    (cond (wanted (version-string wanted))
                          ((string= requirement "*") "")
                          (t (format nil "~S" requirement)))
                    (mapcar (lambda (entry) (version-string (car entry))) there)
                    (shown-directory (lookout-root lookout)))))

(defun find-package-for (dep from lookout)
  "The PKG that DEP, a dependency of FROM, is. One that is not to be had has
that for its TROUBLE."
  (let* ((name (dep-package dep))
         (requirement (dep-requirement dep))
         (path (or (dep-path dep)
                   (loop for table in (lookout-patches lookout)
                         for patch = (toml-get table name "path")
                           thereis (and patch (file-in (lookout-root lookout) patch))))))
    (if path
        (let ((pkg (if (file-in-p path "Cargo.toml")
                       (package-in path lookout)
                       (cargo-error "could not find `Cargo.toml` in `~A`, where `~A` is said to be"
                                    (shown-directory path) name))))
          (unless (string= (pkg-name pkg) name)
            (cargo-error "`~A` is not in `~A`: the package there is `~A`"
                         name (shown-directory path) (pkg-name pkg)))
          pkg)
        (let* ((wanted (locked-version name from requirement lookout))
               (there (versions-there name lookout))
               (chosen (choose-version (remove-if-not (lambda (entry)
                                                        (if wanted
                                                            (equal (car entry) wanted)
                                                            (version-meets-p (car entry) requirement)))
                                                      there)
                                       lookout)))
          (if chosen
              (package-in (cdr chosen) lookout t)
              (not-here name wanted requirement there lookout))))))

;;; ------------------------------------------------------------------
;;; Features

(defun pkg-feature (pkg name)
  "What the feature NAME of PKG turns on, a list of strings, and true if it
has such a feature. An optional dependency is one by its own name, unless a
feature says `dep:` of it."
  (let* ((features (toml-get (pkg-manifest pkg) "features"))
         (said (toml-get features name)))
    (cond (said (values (strings-of said) t))
          ((and (member name (pkg-optional pkg) :test #'string=)
                (not (and features
                          (loop for value being the hash-values of features
                                  thereis (member (format nil "dep:~A" name) (strings-of value)
                                                  :test #'string=)))))
           (values (list (format nil "dep:~A" name)) t)))))

(defun turn-on (pkg feature &optional from)
  "Turn FEATURE of PKG on, with what it turns on. FROM is the package that
asks for it."
  (unless (or (member feature (pkg-enabled pkg) :test #'string=) (pkg-missing-p pkg))
    (multiple-value-bind (items there) (pkg-feature pkg feature)
      (cond (there
             (push feature (pkg-enabled pkg))
             (dolist (item items) (turn-item-on pkg item)))
            ;; (a package need not have a `default`)
            ((string= feature "default"))
            (from (cargo-error "`~A` depends on `~A` with the feature `~A`, which it does not have"
                               (pkg-name from) (pkg-name pkg) feature))
            (t (cargo-error "the package `~A` does not have the feature `~A`"
                            (pkg-name pkg) feature))))))

(defun turn-item-on (pkg item)
  "Turn on what ITEM says, one of the things that a feature of PKG turns on:
another feature, `dep:NAME`, or `NAME/FEATURE` and `NAME?/FEATURE`, a feature
of a dependency, the second only if something else asks for that."
  (let ((slash (position #\/ item)))
    (cond ((and (> (length item) 4) (string= "dep:" item :end2 4))
           (pushnew (subseq item 4) (pkg-wanted pkg) :test #'string=))
          ((and slash (plusp slash))
           (let* ((weak (char= (char item (1- slash)) #\?))
                  (key (subseq item 0 (if weak (1- slash) slash))))
             (unless (find key (pkg-dependencies pkg) :key #'dep-key :test #'string=)
               (unless (dep-elsewhere-p pkg key)
                 (cargo-error "`~A` has no dependency `~A`, which `~A` is of" (pkg-name pkg) key item)))
             (pushnew (cons key (subseq item (1+ slash))) (pkg-asked pkg) :test #'equal)
             (unless weak
               (pushnew key (pkg-wanted pkg) :test #'string=)
               ;; (the feature by the dependency's name goes with it)
               (when (nth-value 1 (pkg-feature pkg key)) (turn-on pkg key)))))
          (t (turn-on pkg item)))))

(defun dep-elsewhere-p (pkg key)
  "Has the manifest of PKG the dependency KEY for another machine?"
  (flet ((names-it-p (table)
           (cl:some (lambda (name) (nth-value 1 (gethash key (or (toml-get table name) (make-hash-table)))))
                    '("dependencies" "dev-dependencies" "build-dependencies"))))
    (or (names-it-p (pkg-manifest pkg))
        (loop for (nil . table) in (toml-pairs (toml-get (pkg-manifest pkg) "target"))
                thereis (names-it-p table)))))

(defun pkg-missing-p (pkg) (null (pkg-directory pkg)))

(defun followed-p (dep pkg root kinds)
  "Is DEP, a dependency of PKG, one to look for where ROOT is to be compiled, and
of its own dependencies those of KINDS are needed?"
  (if (eq pkg root)
      (and (member (dep-kind dep) kinds) t)
      (eq (dep-kind dep) :normal)))

(defun resolve-dependencies (root lookout kinds)
  "Find what ROOT needs, and what that needs, with the features that are asked
of each: it is all in the PKGs then. Of its own dependencies those of KINDS are
needed. It goes on until a round of all of them asks for nothing more."
  (let ((count nil))
    (flet ((asked-for ()
             (loop for pkg being the hash-values of (lookout-packages lookout)
                   sum (+ (length (pkg-enabled pkg)) (length (pkg-wanted pkg))
                          (length (pkg-asked pkg)) (length (pkg-edges pkg))))))
      (loop until (eql count (setf count (asked-for)))
            do (let ((seen '()))
                 (labels ((visit (pkg)
                            (unless (member pkg seen)
                              (push pkg seen)
                              (dolist (dep (pkg-dependencies pkg))
                                (when (and (followed-p dep pkg root kinds)
                                           (or (not (dep-optional dep))
                                               (member (dep-key dep) (pkg-wanted pkg) :test #'string=)))
                                  (let ((other (or (cdr (assoc dep (pkg-edges pkg)))
                                                   (let ((found (find-package-for dep pkg lookout)))
                                                     (push (cons dep found) (pkg-edges pkg))
                                                     found))))
                                    (when (dep-default-features dep) (turn-on other "default" pkg))
                                    (dolist (feature (dep-features dep)) (turn-on other feature pkg))
                                    (loop for (key . feature) in (pkg-asked pkg)
                                          when (string= key (dep-key dep))
                                            do (turn-on other feature pkg))
                                    (visit other)))))))
                   (visit root)))
               ;; (count what this round came to, and go round again if it is more)
            finally (return root)))))

(defun trouble-with (pkg)
  "Why PKG cannot be compiled, if it cannot: what is the matter with it, or
with something that it needs. A string."
  (let ((seen '()))
    (labels ((look (pkg way)
               (unless (member pkg seen)
                 (push pkg seen)
                 (or (and (pkg-trouble pkg)
                          (format nil "`~A` ~A~@[ (it is needed by ~{`~A`~^, which is needed by ~})~]"
                                  (pkg-name pkg) (pkg-trouble pkg) way))
                     (loop for (nil . other) in (pkg-edges pkg)
                             thereis (look other (cons (pkg-name pkg) way)))))))
      (look pkg '()))))

(defun note-circle (root)
  "No crate may need itself: say so, if ROOT or something that it needs does.
(What only the tests of ROOT need may need ROOT.)"
  (let ((done '()))
    (labels ((visit (pkg above)
               (when (member pkg above)
                 (cargo-error "`~A` needs itself: ~{`~A`~^ -> ~}" (pkg-name pkg)
                              (append (mapcar #'pkg-name
                                              (reverse (ldiff above (rest (member pkg above)))))
                                      (list (pkg-name pkg)))))
               (unless (member pkg done)
                 (loop for (dep . other) in (pkg-edges pkg)
                       when (eq (dep-kind dep) :normal) do (visit other (cons pkg above)))
                 (push pkg done))))
      (visit root '())
      (loop for (nil . other) in (pkg-edges root) do (visit other '())))))

(defun resolve-package (directory &key features no-default-features all-features (kinds '(:normal)) root)
  "The package in DIRECTORY, a PKG, with all that it needs. FEATURES are the
names of those of its own to turn on, beside its default ones. KINDS says which
of its dependencies are meant. What its tests need is among it if :DEV is, but
for what cannot be had: that is left out, and is the second value, ((dep . why)
...). ROOT is the directory with the lock, where that is not the package's own or
its workspace's."
  (let* ((*manifests* (make-hash-table :test 'equal))
         (pkg (read-package directory)))
    (multiple-value-bind (workspace up) (workspace-of (or root directory))
      (let* ((top (or root up (truename (directory-of directory))))
             (manifest (cond (workspace)
                             (root (read-toml (file-in root "Cargo.toml")))
                             (t (pkg-manifest pkg))))
             (lookout (make-lookout :root top :lock (read-lock top)
                                    :patches (mapcar #'cdr (toml-pairs (toml-get manifest "patch"))))))
        (setf (gethash (sb-ext:native-namestring (truename (directory-of directory)))
                       (lookout-packages lookout))
              pkg
              (pkg-root pkg) top)
        (unless no-default-features (turn-on pkg "default"))
        (dolist (feature features) (turn-item-on pkg feature))
        (when all-features
          (loop for (name) in (toml-pairs (toml-get (pkg-manifest pkg) "features"))
                do (turn-on pkg name))
          (dolist (key (pkg-optional pkg))
            (when (nth-value 1 (pkg-feature pkg key)) (turn-on pkg key))))
        (resolve-dependencies pkg lookout kinds)
        (note-circle pkg)
        (let ((left-out '()))
          (when (pkg-trouble pkg) (cargo-error "`~A` ~A" (pkg-name pkg) (pkg-trouble pkg)))
          (loop for (dep . other) in (pkg-edges pkg)
                for trouble = (trouble-with other)
                when trouble
                  do (if (eq (dep-kind dep) :dev)
                         (push (cons dep trouble) left-out)
                         (cargo-error "~A" trouble)))
          (setf (pkg-edges pkg) (remove-if (lambda (edge) (assoc (car edge) left-out)) (pkg-edges pkg)))
          (values pkg (nreverse left-out)))))))
