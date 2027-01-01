;;;; kept.lisp -- the crates that a package needs and that do not change, those
;;;; that cargo fetched or that are vendored, are compiled once (docs/adr/0036).
;;;;
;;;; A Lisp that goes on knows what it has compiled: *KEPT-CRATES*. For the next
;;;; one that is asked for the package, what has compiled them is saved, and
;;;; that goes on from there, with the same table.
;;;;
;;;; A Lisp that saves itself is gone afterwards, so another does it. The one
;;;; that was asked starts that (KEEP-CRATES; CLI-KEEP-CRATES is what it does)
;;;; and waits. Then it becomes what was saved, with the words of its own
;;;; command line (BECOME): the same process, which has read nothing and
;;;; printed nothing yet.
;;;;
;;;; What is kept is in `target/clrust/kept/NAME-HASH/`: `image`, and `asked`,
;;;; which says what has to be as it was for the image to be of use.

(in-package :clrust.compiler)

(defvar *clrust-mark* nil
  "What tells the clrust in this image from any other that is built, sooner or
later: see SAVE-IMAGE. It is NIL in a Lisp that loaded clrust, which keeps
nothing: it could not take in what was kept.")

(defvar *command-line* nil
  "The words that clrust was given, as long as it could be started again with
them and nobody would know.")

(defvar *kept* nil
  "What this image was saved for, if it was: the text that KEPT-KEY-OF gives.")

(defstruct kept-crate
  "A crate as it was compiled once. Another may have been since, in its place."
  crate
  what                                  ; what it is: see WHAT-IT-IS
  needs                                 ; the KEPT-CRATEs of those that it needs
  asked                                 ; what has to be as it was: see ENVIRONMENT-NOW
  told)                                 ; what its build script said, if it has one

(defvar *kept-crates* (make-hash-table :test 'equal :synchronized t)
  "The directory of each package that does not change and was compiled -> the
KEPT-CRATE that it was compiled as last.")

(defparameter *images-of-a-package* 4
  "How many images are kept of one package: running it and testing it may need
different crates, and each may be for --release.")

(defun directory-name (pkg)
  "The system's name of the directory of PKG: one crate for each, in one package."
  (sb-ext:native-namestring (pkg-directory pkg)))

(defun packages-to-keep (root kinds)
  "Those that ROOT needs which do not change, nor anything that they need
themselves, each after those. Of ROOT's own dependencies those of KINDS are
meant."
  (let ((seen (make-hash-table :test 'eq)) (found '()))
    (labels ((visit (pkg kinds)         ; => may it be kept?
               (multiple-value-bind (keep known) (gethash pkg seen)
                 (if known
                     keep
                     (let ((all t))
                       (setf (gethash pkg seen) nil)
                       (loop for (dep . other) in (pkg-edges pkg)
                             when (and (member (dep-kind dep) kinds) (not (visit other '(:normal))))
                               do (setf all nil))
                       (when (and all (pkg-fetched pkg))
                         (push pkg found)
                         (setf (gethash pkg seen) t)))))))
      (visit root kinds))
    (nreverse found)))

(defun what-it-is (pkg)
  "What is to be compiled of PKG, as a text: which version, with which features,
with which others, and for what. Where any of that is another, so is the text."
  (with-standard-io-syntax
    (let ((*print-readably* nil))       ; (or two kinds of string would be told apart)
      (prin1-to-string
       (list (directory-name pkg) (pkg-version-text pkg)
             (sort (copy-list (pkg-enabled pkg)) #'string<)
             (sort (loop for (dep . other) in (pkg-edges pkg)
                         when (eq (dep-kind dep) :normal)
                           collect (format nil "~A=~A" (dep-key dep) (directory-name other)))
                   #'string<)
             (without-program-cfg)
             (if *overflow-checks* "debug" "release")
             (sb-ext:native-namestring (target-directory pkg)))))))

(defun kept-key-of (packages)
  "What all of PACKAGES are, as a text."
  (format nil "~{~A~%~}" (sort (mapcar #'what-it-is packages) #'string<)))

(defun environment-now (asked)
  "ASKED, a list of (:variable name . value) and (:file name . date), as it
would be if it were asked now."
  (loop for (what name) in asked
        collect (list* what name
                       (ecase what
                         (:variable (uiop:getenv name))
                         (:file (ignore-errors (file-write-date (sb-ext:parse-native-namestring name))))))))

(defun compiled-before (packages)
  "Those of PACKAGES, each of which comes after those that it needs, that this
Lisp has compiled and that would be the same if they were compiled again:
((package . KEPT-CRATE) ...)."
  (let ((found '()))
    (dolist (pkg packages found)
      (let ((kept (gethash (directory-name pkg) *kept-crates*)))
        (when (and kept
                   (eq kept (crate-kept (kept-crate-crate kept)))
                   (string= (kept-crate-what kept) (what-it-is pkg))
                   (equal (kept-crate-asked kept) (environment-now (kept-crate-asked kept)))
                   (loop for (dep . other) in (pkg-edges pkg)
                         always (or (not (eq (dep-kind dep) :normal))
                                    (let ((there (cdr (assoc other found))))
                                      (and there (member there (kept-crate-needs kept)))))))
          (push (cons pkg kept) found))))))

(defun compile-once (pkg externs taken)
  "Compile the library of PKG, which does not change, as COMPILE-LIBRARY does,
and know it again: see COMPILED-BEFORE. => its CRATE."
  (let* ((*environment-asked* '())
         (crate (compile-library pkg externs taken)))
    (setf (gethash (directory-name pkg) *kept-crates*)
          (setf (crate-kept crate)
                (make-kept-crate
                 :crate crate :what (what-it-is pkg) :told (pkg-told pkg)
                 :needs (loop for (nil . other) in externs when (crate-kept other) collect it)
                 :asked (append (loop for (name . value) in *environment-asked*
                                      collect (list* :variable name value))
                                (and (pkg-told pkg) (told-asked (pkg-told pkg)))))))
    crate))

;;; ------------------------------------------------------------------
;;; What is in `target/clrust/kept`

(defun kept-root (root)
  (directory-of (file-in (target-directory root) "clrust/kept/")))

(defun kept-directory (root key)
  "Where the image for ROOT is, if there is one, that has in it what KEY says."
  (directory-of (file-in (kept-root root) (format nil "~A-~(~36R~)/" (pkg-name root) (sxhash key)))))

(defun write-asked (directory key asked)
  "Say in DIRECTORY what its image is of: KEY, and ASKED, which has to be so still."
  (with-open-file (out (file-in directory "asked") :direction :output :if-exists :supersede
                                                   :external-format :utf-8)
    (with-standard-io-syntax
      (prin1 (list :clrust *clrust-mark* :key key :asked asked) out))))

(defun read-asked (directory)
  "What was written there, or NIL if that is nothing that can be read."
  (ignore-errors
   (with-open-file (in (file-in directory "asked") :external-format :utf-8)
     (with-standard-io-syntax
       (let ((*read-eval* nil)) (read in))))))

(defun ours-p (directory)
  "Was what is kept in DIRECTORY made by this very clrust?"
  (equal (getf (read-asked directory) :clrust) *clrust-mark*))

(defun of-use-p (directory key)
  "Can clrust go on from the image in DIRECTORY, for what KEY says?"
  (let* ((said (read-asked directory)) (asked (getf said :asked)))
    (and (equal (getf said :clrust) *clrust-mark*)
         (equal (getf said :key) key)
         (equal asked (environment-now asked))
         (file-in-p directory "image")
         t)))

(defun delete-kept (directory)
  "Delete DIRECTORY, and what clrust writes there. (A clrust that is running
from an image that is deleted runs on.)"
  (dolist (name '("image" "asked"))
    (ignore-errors (delete-file (file-in directory name))))
  (ignore-errors (sb-posix:rmdir (sb-ext:native-namestring directory))))

(defun delete-old-ones (root new)
  "NEW was made for ROOT: delete what else there is of ROOT that is of no more
use, which is all that another clrust made, and the oldest of more than
*IMAGES-OF-A-PACKAGE*."
  (let ((others '()))
    (dolist (directory (directories-in (kept-root root)))
      (let* ((name (car (last (pathname-directory directory))))
             (dash (position #\- name :from-end t))
             (made (ignore-errors (file-write-date directory))))
        (when (and dash made (string= (subseq name 0 dash) (pkg-name root))
                   (not (equal (truename directory) (truename new))))
          (cond ((find #\. name :start dash)
                 ;; (one that is being made, unless who made it was stopped)
                 (when (> (- (get-universal-time) made) 3600) (delete-kept directory)))
                ((ours-p directory) (push (cons made directory) others))
                (t (delete-kept directory))))))
    (loop for (nil . directory) in (nthcdr (1- *images-of-a-package*) (sort others #'> :key #'car))
          do (delete-kept directory))))

;;; ------------------------------------------------------------------
;;; Making one

(defun say-not-kept (root why)
  "Say that what ROOT needs is compiled, and will be again. => NIL."
  (format *error-output* "clrust: what `~A` needs is not kept: ~A~%" (pkg-name root) why)
  nil)

(defun keep-crates-process (root kinds key directory)
  "Start the clrust that compiles what ROOT needs and saves itself in DIRECTORY."
  (sb-ext:run-program
   sb-ext:*runtime-pathname* '("keep-crates")
   :input (make-string-input-stream
           (with-standard-io-syntax
             (let ((*package* (find-package :clrust.compiler)))
               (prin1-to-string
                (list :directory (sb-ext:native-namestring (truename (pkg-directory root)))
                      :root (sb-ext:native-namestring (pkg-root root))
                      :features (pkg-enabled root)
                      :kinds kinds
                      :release (not *overflow-checks*)
                      :key key
                      :into (sb-ext:native-namestring directory))))))
   ;; (SBCL has things to say as it saves itself)
   :output nil :error t :wait nil :external-format :utf-8))

(defun keep-crates (root kinds packages key directory)
  "Have PACKAGES, which ROOT needs, compiled and kept in DIRECTORY. => true if
they are. If one of them does not compile that has been said, and this does not
return."
  (let ((making (directory-of
                 (format nil "~A.~D/" (string-right-trim "/" (sb-ext:native-namestring directory))
                         (sb-posix:getpid))))
        (process nil))
    (handler-case (ensure-directories-exist making)
      (file-error () (return-from keep-crates
                       (say-not-kept root (format nil "`~A` cannot be written to"
                                                  (shown-directory (kept-root root)))))))
    (unwind-protect
         (progn
           (format *error-output* "clrust: compiling ~D crate~:P that `~A` needs~%"
                   (length packages) (pkg-name root))
           (finish-output *error-output*)
           ;; (an interrupt that came in between would leave it running)
           (sb-sys:without-interrupts
             (setf process (keep-crates-process root kinds key making)))
           (sb-ext:process-wait process)
           (let ((code (sb-ext:process-exit-code process)))
             (cond ((and (eql code 0) (file-in-p making "image"))
                    (put-in-place making directory key)
                    (delete-old-ones root directory)
                    t)
                   ;; (what was to be kept was compiled, and then it was not)
                   ((file-in-p making "asked") (say-not-kept root "no image could be written"))
                   ((eql code 3) (say-not-kept root "it is not what it was a moment ago"))
                   (t (delete-kept making)
                      (flush-quietly)
                      (sb-ext:exit :code (if (eq (sb-ext:process-status process) :exited) code 1)
                                   :abort t)))))
      ;; (it has a group of its own, so that Ctrl-C does not reach it)
      (when (and process (sb-ext:process-alive-p process))
        (sb-ext:process-kill process sb-posix:sigkill)
        (sb-ext:process-wait process))
      (delete-kept making))))

(defun put-in-place (making directory key)
  "What was made in MAKING is from now on what is kept in DIRECTORY, unless that
was made meanwhile."
  (unless (of-use-p directory key)
    (delete-kept directory)
    (ignore-errors (sb-posix:rename (string-right-trim "/" (sb-ext:native-namestring making))
                                    (string-right-trim "/" (sb-ext:native-namestring directory))))))

(defun compile-to-keep (order)
  "What the other clrust does, as ORDER says: compile the crates, and say what
they are and what they asked. => 0, or 3 if they are not those that were meant."
  (destructuring-bind (&key directory root features kinds release key into) order
    (let* ((*overflow-checks* (not release))
           (*lisp-callers* nil)
           (root (resolve-package directory :root root :features features :no-default-features t
                                            :kinds kinds))
           (packages (packages-to-keep root kinds)))
      (unless (string= key (kept-key-of packages)) (return-from compile-to-keep 3))
      (compile-dependencies root :only packages)
      (setf *kept* key)
      (write-asked (directory-of into) key
                   (remove-duplicates
                    (loop for (nil . kept) in (compiled-before packages) append (kept-crate-asked kept))
                    :test #'equal))
      0)))

(defun cli-keep-crates ()
  "Compile what the order on standard input says, and be saved."
  (let* ((order (with-standard-io-syntax
                  (let ((*package* (find-package :clrust.compiler)) (*read-eval* nil))
                    (read *standard-input*))))
         (code (call-with-exit-code (lambda () (compile-to-keep order)))))
    (flush-quietly)
    (unless (eql code 0) (sb-ext:exit :code code :abort t))
    (forget-what-was-read)
    (save-image (file-in (directory-of (getf order :into)) "image") :mark *clrust-mark*)))

(defun forget-what-was-read ()
  "This Lisp is about to be saved, and no text is being read: let go of what is
known of the texts that were, where that is for the reading alone or for what
is said of a mistake."
  (dolist (table '(*attribute-places* *attributes-written* *derive-paths* *ends* *use-leaves*))
    (clrhash (symbol-value table)))
  (forget-written-locs)
  (fit-node-tables))

;;; ------------------------------------------------------------------
;;; Going on from one

(defun become (image words)
  "Be the program IMAGE, a file, from here on, started with WORDS: this process
is that one then. It returns only if that cannot be."
  (let* ((words (cons (first sb-ext:*posix-argv*) words))
         (argv (sb-alien:make-alien sb-alien:c-string (1+ (length words)))))
    (loop for word in words for i from 0 do (setf (sb-alien:deref argv i) word))
    (setf (sb-alien:deref argv (length words)) nil)
    (flush-quietly)
    (sb-alien:alien-funcall
     (sb-alien:extern-alien "execv" (function sb-alien:int sb-alien:c-string (* sb-alien:c-string)))
     (sb-ext:native-namestring image) argv)
    nil))

(defun go-on-from-what-is-kept (root kinds packages)
  "PACKAGES are about to be compiled for ROOT. Where clrust could go on from an
image that has them, or from one that it can have made now, it does, and this
does not return."
  (let ((words (shiftf *command-line* nil)))
    (when (and words packages *clrust-mark* (not *kept*))
      (let* ((key (kept-key-of packages)) (directory (kept-directory root key)))
        (when (or (of-use-p directory key)
                  (keep-crates root kinds packages key directory))
          (become (file-in directory "image") words))))))

;;; ------------------------------------------------------------------
;;; What an executable does not need

(defun crates-of-the-program (crate)
  "CRATE, that of a program, and the crates that it needs as it runs: not one of
procedural macros, which were called as it was compiled, and not what only
those need."
  (let ((found (list *std-crate*)))
    (labels ((visit (crate)
               (unless (or (member crate found) (find-if #'rmacro-function (crate-macro-exports crate)))
                 (push crate found)
                 (loop for (nil . other) in (crate-externs crate) do (visit other)))))
      (visit crate))
    found))

(defun forget-crates (crates)
  "Nothing of CRATES is called or named any more: let go of all that was defined
for them, by taking it from the symbols that name it."
  (flet ((each-symbol (function)
           (dolist (crate crates)
             (dolist (module (crate-modules crate))
               (let ((package (module-package module)))
                 (when (and package (package-name package))
                   (do-symbols (symbol package)
                     (when (eq (symbol-package symbol) package) (funcall function symbol)))))))))
    ;; The functions of all of them go first: in the place of one that takes a
    ;; float Lisp compiles another, which names the types that it was declared with.
    (each-symbol (lambda (symbol)
                   (forget-for-all-types symbol)
                   (ignore-errors (fmakunbound symbol))))
    (each-symbol (lambda (symbol)
                   (ignore-errors (makunbound symbol))
                   (ignore-errors (setf (find-class symbol) nil))
                   (setf (symbol-plist symbol) '()))))
  (dolist (crate crates)
    (dolist (module (crate-modules crate))
      (let ((package (module-package module)))
        (when package
          ;; (the module holds the package, so this table would hold both)
          (remhash package *module-packages*)
          (ignore-errors (delete-package package)))))
    (remhash (crate-package crate) *crates*)))

(defun forget-macro-crates (crate)
  "CRATE is that of a program which is about to be saved as an executable: let
go of every crate that it does not need as it runs."
  (let* ((needed (crates-of-the-program crate))
         (others (loop for other being the hash-values of *crates*
                       unless (member other needed) collect other)))
    (setf *kept* nil)
    (clrhash *kept-crates*)
    (dolist (crate needed) (setf (crate-kept crate) nil))
    (flet ((theirs-p (thing crate-of) (member (funcall crate-of thing) others)))
      (dolist (crate needed)
        (loop for trait being the hash-values of (crate-traits crate)
              do (setf (trait-impls trait)
                       (delete-if (lambda (impl) (theirs-p impl #'timpl-crate)) (trait-impls trait))))
        (setf (crate-externs crate)
              (delete-if (lambda (extern) (theirs-p extern #'cdr)) (crate-externs crate)))
        (flet ((without-theirs (macros) (remove-if (lambda (macro) (theirs-p macro #'rmacro-crate)) macros)))
          (setf (crate-macros crate) (without-theirs (crate-macros crate))
                (crate-macro-exports crate) (without-theirs (crate-macro-exports crate))
                (crate-macros-by-glob crate) (without-theirs (crate-macros-by-glob crate))
                (crate-macros-handed-on crate) (without-theirs (crate-macros-handed-on crate))))))
    (when others
      (forget-crates others)
      ;; (so that the tables of FORGET-WHAT-WAS-READ have let go of them too)
      (sb-ext:gc :full t))))
