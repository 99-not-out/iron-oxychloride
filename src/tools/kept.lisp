;;;; kept.lisp -- the crates that a package needs and that do not change, those
;;;; that cargo fetched or that are vendored, are compiled once (docs/adr/0036).
;;;; Those that it has by their path are compiled again when a file of theirs is
;;;; another (docs/adr/0042).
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
;;;; The crates by path are compiled by the one that was asked, as it always did.
;;;; Where that took long it has a copy of itself saved (KEEP-BY-PATH), which is a
;;;; fork of it and which nobody waits for, and runs the program. So there are two
;;;; kinds of image: of the crates that do not change, and of those and the crates
;;;; by path. GO-ON-FROM-WHAT-IS-KEPT takes the second where it is of use, and else
;;;; the first.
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
  told                                  ; what its build script said, if it has one
  (warnings ""))                        ; what was said of it, which is said again: of one given by path

(defvar *kept-crates* (make-hash-table :test 'equal :synchronized t)
  "The directory of each package that does not change and was compiled -> the
KEPT-CRATE that it was compiled as last.")

(defparameter *images-of-a-package* 4
  "How many images are kept of one package: running it and testing it may need
different crates, and each may be for --release.")

(defparameter *images-by-path* 2
  "How many are kept that have the crates in them that it has by their path.")

(defparameter *seconds-worth-keeping* 3
  "How long crates given by their path have to take for an image to be made of
them: each edit of one makes another.")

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

(defun packages-by-path (root kinds fetched)
  "Those that ROOT needs and that are not among FETCHED, each after those that it
needs itself: they are given by their path, or need one that is. There are none
if one of them needs ROOT, which is compiled each time."
  (let ((seen '()) (found '()))
    (labels ((visit (pkg kinds)
               (loop for (dep . other) in (pkg-edges pkg)
                     when (member (dep-kind dep) kinds)
                       do (when (eq other root) (return-from packages-by-path '()))
                          (unless (member other seen)
                            (push other seen)
                            (visit other '(:normal))
                            (unless (member other fetched) (push other found))))))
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
             (sb-ext:native-namestring (target-directory pkg))
             ;; (a workspace may say some of it for its crates)
             (unless (pkg-fetched pkg)
               (list (pkg-edition pkg) (pkg-environment pkg) (pkg-lib-name pkg)
                     (loop for file in (list (pkg-lib-file pkg) (pkg-script-file pkg))
                           collect (and file (sb-ext:native-namestring file))))))))))

(defun kept-key-of (packages)
  "What all of PACKAGES are, as a text."
  (format nil "~{~A~%~}" (sort (mapcar #'what-it-is packages) #'string<)))

(defun tree-stamp (directory &optional (stamp #'file-stamp))
  "What STAMP says of each file in DIRECTORY, by its name: ((name . stamp) ...).
What begins with a dot is left out, and so are `target` and what is another
package, as cargo has it."
  (let ((found '()))
    (labels ((visit (directory names)
               (dolist (name names)
                 (unless (or (char= (char name 0) #\.) (string= name "target"))
                   (let* ((path (concatenate 'string directory name))
                          ;; (what is linked to may lead back here)
                          (within (names-in path :follow nil)))
                     (cond ((not (listp within)) (push (cons path (funcall stamp path)) found))
                           ((not (member "Cargo.toml" within :test #'string=))
                            (visit (concatenate 'string path "/") within))))))))
      (let ((names (names-in directory)))
        (when (listp names)
          (visit (sb-ext:native-namestring (directory-of directory)) names))))
    (sort found #'string< :key #'car)))

(defun names-in (path &key (follow t))
  "The names in the directory that the system calls PATH, or :NONE if it is no
directory: a link to one is none without FOLLOW."
  (let ((stat (ignore-errors (if follow (sb-posix:stat path) (sb-posix:lstat path)))))
    (if (and stat (sb-posix:s-isdir (sb-posix:stat-mode stat)))
        (ignore-errors (directory-names path))
        :none)))

(defun environment-now (asked &key read-since)
  "ASKED, a list of (:variable name . value), (:file name . stamp) and
\(:tree directory . stamps), as it would be if it were asked now: see FILE-STAMP
and TREE-STAMP. With READ-SINCE, the second that the files were read from on:
see SETTLED."
  (flet ((stamp (name)
           (let ((stamp (file-stamp name)))
             (if read-since (settled stamp read-since) stamp))))
    (loop for (what name) in asked
          collect (list* what name
                         (ecase what
                           (:variable (uiop:getenv name))
                           (:file (stamp name))
                           (:tree (tree-stamp name #'stamp)))))))

(defun files-asked ()
  "*FILES-READ*, as ENVIRONMENT-NOW has it."
  (loop for name being the hash-keys of *files-read* using (hash-value stamp)
        collect (list* :file name stamp)))

(defun variables-asked ()
  "*ENVIRONMENT-ASKED*, as ENVIRONMENT-NOW has it."
  (loop for (name . value) in *environment-asked* collect (list* :variable name value)))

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

(defun know-again (pkg kept)
  "KEPT is what was made of PKG: have COMPILED-BEFORE find it."
  (let ((crate (kept-crate-crate kept)))
    (setf (kept-crate-needs kept) (loop for (nil . other) in (crate-externs crate)
                                        when (crate-kept other) collect it)
          (crate-kept crate) kept
          (gethash (directory-name pkg) *kept-crates*) kept)))

(defun compile-once (pkg externs taken)
  "Compile the library of PKG, which does not change, as COMPILE-LIBRARY does,
and know it again. => its CRATE."
  (let* ((*environment-asked* '())
         (crate (compile-library pkg externs taken)))
    (know-again pkg (make-kept-crate
                     :crate crate :what (what-it-is pkg) :told (pkg-told pkg)
                     :asked (append (variables-asked)
                                    (and (pkg-told pkg) (told-asked (pkg-told pkg))))))
    crate))

(defun compile-by-path (pkg externs taken told)
  "Compile the library of PKG, which may change, as COMPILE-LIBRARY does, after
TOLD was called to have its build script run. => a KEPT-CRATE, which nobody
knows yet: this Lisp compiles it again when it is asked to."
  (let* ((*environment-asked* '())
         (*files-read* (make-hash-table :test 'equal))
         (said (make-string-output-stream))
         (crate (let ((*warning-output* (make-broadcast-stream said (or *warning-output* *error-output*))))
                  (compile-library (funcall told pkg) externs taken))))
    (make-kept-crate :crate crate :what (what-it-is pkg) :told (pkg-told pkg)
                     :warnings (get-output-stream-string said)
                     :asked (append (variables-asked)
                                    (and (pkg-told pkg) (told-asked (pkg-told pkg)))
                                    (list (pkg-read pkg))
                                    (files-asked)))))

;;; ------------------------------------------------------------------
;;; What is in `target/clrust/kept`

(defun kept-root (root)
  (directory-of (file-in (target-directory root) "clrust/kept/")))

(defun kept-directory (root key)
  "Where the image for ROOT is, if there is one, that has in it what KEY says."
  (directory-of (file-in (kept-root root) (format nil "~A-~(~36R~)/" (pkg-name root) (sxhash key)))))

(defun write-form (form file)
  "Write FORM, which is of lists, keywords, numbers and strings, into FILE."
  (with-open-file (out file :direction :output :if-exists :supersede :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* nil))     ; (or two kinds of string would be told apart)
        (prin1 form out)))))

(defun read-form (file)
  "What WRITE-FORM wrote into FILE, or NIL if there is nothing that can be read."
  (ignore-errors
   (with-open-file (in file :external-format :utf-8)
     (with-standard-io-syntax
       (let ((*read-eval* nil)) (read in))))))

(defun write-asked (directory key crates by-path)
  "Say in DIRECTORY what its image is of: KEY, and what CRATES, which are
KEPT-CRATEs, asked, which has to be so still. BY-PATH is true if some of them
are given by their path."
  (write-form (list :clrust *clrust-mark* :key key :by-path by-path
                    :asked (remove-duplicates (loop for kept in crates append (kept-crate-asked kept))
                                              :test #'equal))
              (file-in directory "asked")))

(defun read-asked (directory) (read-form (file-in directory "asked")))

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
*IMAGES-OF-A-PACKAGE* of its kind, or *IMAGES-BY-PATH*."
  (let ((others '())
        (by-path (getf (read-asked new) :by-path)))
    (dolist (directory (directories-in (kept-root root)))
      (let* ((name (car (last (pathname-directory directory))))
             (dash (position #\- name :from-end t))
             (made (ignore-errors (file-write-date directory))))
        (when (and dash made (string= (subseq name 0 dash) (pkg-name root))
                   (not (equal (truename directory) (truename new))))
          (cond ((find #\. name :start dash)
                 ;; (one that is being made, unless who made it was stopped)
                 (when (> (- (get-universal-time) made) 3600) (delete-kept directory)))
                ((not (ours-p directory)) (delete-kept directory))
                ((eq by-path (getf (read-asked directory) :by-path))
                 (push (cons made directory) others))))))
    (loop for (nil . directory) in (nthcdr (1- (if by-path *images-by-path* *images-of-a-package*))
                                           (sort others #'> :key #'car))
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

(defun making-of (directory)
  "Where this process makes what is to be kept in DIRECTORY."
  (directory-of (format nil "~A.~D/" (string-right-trim "/" (sb-ext:native-namestring directory))
                        (sb-posix:getpid))))

(defun keep-crates (root kinds packages key directory)
  "Have PACKAGES, which ROOT needs, compiled and kept in DIRECTORY. => true if
they are. If one of them does not compile that has been said, and this does not
return."
  (let ((making (making-of directory))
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
      (write-asked (directory-of into) key (mapcar #'cdr (compiled-before packages)) nil)
      0)))

(defun cli-keep-crates ()
  "Compile what the order on standard input says, and be saved."
  (let* ((order (with-standard-io-syntax
                  (let ((*package* (find-package :clrust.compiler)) (*read-eval* nil))
                    (read *standard-input*))))
         (code (call-with-exit-code (lambda () (compile-to-keep order)))))
    (flush-quietly)
    (unless (eql code 0) (sb-ext:exit :code code :abort t))
    (forget-what-is-compiled)
    (forget-what-was-read)
    (save-image (file-in (directory-of (getf order :into)) "image") :mark *clrust-mark*)))

;;; The crates that are given by their path are compiled by whoever needs them,
;;; who does not wait for an image: that is made by another process, which is this
;;; one as it is then. And since nothing is left of a Lisp that saves itself, that
;;; one has a third do it, and puts what this made where it belongs.

(defun leave-the-terminal ()
  "This process goes on by itself: it is none of its parent's group, and has
nothing open that somebody may be waiting for the end of."
  (sb-posix:setsid)
  (let ((nowhere (sb-posix:open "/dev/null" sb-posix:o-rdwr)))
    (loop for fd from 0 to 2 do (sb-posix:dup2 nowhere fd)))
  (loop for fd from 3 to 255 do (ignore-errors (sb-posix:close fd))))

(defun save-aside (root packages crates)
  "Have an image made that has CRATES in it as well, and nothing changed in them:
\((package . KEPT-CRATE) ...), which this Lisp compiled last. PACKAGES are those
and all others that ROOT needs. Nothing is said if that cannot be done."
  (let* ((key (kept-key-of packages))
         (directory (kept-directory root key))
         (making (making-of directory)))
    (ensure-directories-exist making)
    (let ((saving (sb-posix:fork)))
      (when (zerop saving)
        (loop for (pkg . kept) in crates do (know-again pkg kept))
        (setf *kept* key)
        (write-asked making key (mapcar #'cdr (compiled-before packages)) t)
        (forget-what-is-compiled)
        (forget-what-was-read)
        (save-image (file-in making "image") :mark *clrust-mark*))
      (when (and (eql 0 (nth-value 1 (sb-posix:waitpid saving 0))) (file-in-p making "image"))
        (put-in-place making directory key)
        (delete-old-ones root directory))
      (delete-kept making))))

(defun keep-by-path (root packages crates)
  "SAVE-ASIDE, in another process, which nobody waits for; unless something that
CRATES were made of is not as it was when it was read."
  (when (loop for (nil . kept) in crates
              always (equal (kept-crate-asked kept) (environment-now (kept-crate-asked kept))))
    (flush-quietly)
    ;; (there is no other process for a Lisp that has more than one thread)
    (when (eql 0 (ignore-errors (sb-posix:fork)))
      (ignore-errors
       (leave-the-terminal)
       (save-aside root packages crates))
      (sb-ext:exit :code 1 :abort t))))

;;; ------------------------------------------------------------------
;;; What an image can do without

(defun forget-bodies ()
  "Let go of what each function does, if there is no type parameter to it: it is
compiled, and nothing more is made from it. (What is generic is compiled again
for other types, and what a trait provides for other impls.) What is known of
the parts of it, as where each was written, goes as well."
  (let ((generic (make-hash-table :test 'eq)))
    ;; (one that takes an `impl Trait` is generic, and is not written so)
    (sb-vm:map-allocated-objects
     (lambda (object type size)
       (declare (ignore type size))
       (when (gfn-p object) (setf (gethash (gfn-item object) generic) t)))
     :dynamic)
    ;; (every item has a place, and the table of those is the one that has them all)
    (maphash (lambda (item place)
               (declare (ignore place))
               (when (and (eq (car item) :fn)
                          (getf (cdr item) :body)
                          (not (getf (cdr item) :generics))
                          (not (gethash item generic))
                          (let ((home (item-home item)))
                            (or (null home)
                                (and (eq (car home) :impl) (not (getf (cdr home) :generics))))))
                 ;; (a kind of node that nothing compiles)
                 (setf (getf (cdr item) :body) '(:let-go))))
             *locs*))
  ;; (what was let go of is in the tables of nodes until it is collected, and they are
  ;; made again with room for what is in them: see FIT-NODE-TABLES)
  (sb-ext:gc :full t))

(defun forget-texts ()
  "Let go of the texts that were read, in what WITH-SOURCE and WITH-SOURCE-CONTEXT
are given: SOURCE-LINE reads the file again, if it is asked for a line. A text
stays that a token of a macro is from: what it says is read off that."
  (let ((own (make-hash-table :test 'eq)))
    (maphash (lambda (text source)
               (declare (ignore text))
               (setf (gethash source own) t))
             *text-sources*)
    (sb-vm:map-allocated-objects
     (lambda (object type size)
       (declare (ignore type size))
       (when (and (consp object) (stringp (car object)) (consp (cdr object)) (stringp (cadr object))
                  (gethash (car object) *text-sources*)
                  (not (gethash object own)))
         (setf (car object) nil)))
     :dynamic)))

(defun forget-what-is-compiled ()
  "This Lisp is about to be saved for the crates that it has compiled: let go of
what is only for compiling them, or for what is said of them meanwhile."
  (forget-bodies)
  (forget-texts))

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

(defun go-on-from-what-is-kept (root kinds fetched by-path)
  "FETCHED and BY-PATH are about to be compiled for ROOT: see PACKAGES-TO-KEEP and
PACKAGES-BY-PATH. Where clrust could go on from an image that has all of them, or
from one that has FETCHED, which it can have made now, it does, and this does not
return. => true if an image may be made of what is compiled next."
  (let ((words (shiftf *command-line* nil)))
    (when (and words *clrust-mark*)
      (flet ((kept (packages make)
               (when packages
                 (let* ((key (kept-key-of packages)) (directory (kept-directory root key)))
                   (when (or (of-use-p directory key)
                             (and make (keep-crates root kinds packages key directory)))
                     (become (file-in directory "image") words))))))
        (unless *kept*
          (when by-path (kept (append fetched by-path) nil))
          (kept fetched t)))
      t)))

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
