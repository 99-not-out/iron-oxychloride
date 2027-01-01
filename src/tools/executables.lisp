;;;; executables.lisp -- turning a program into an executable
;;;;
;;;; The image that compiled the program is saved (docs/adr/0015), and the
;;;; compiler is taken out of it first, with all that it knows of the program
;;;; (docs/adr/0043): what compiled code calls is in the runtime.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Taking the compiler out
;;;
;;; What a function, a variable or a type of the compiler's holds goes with it:
;;; the tables of crates, signatures and trees, which are nearly all there is.
;;; Three things are not the compiler's and lead to what it knows all the same,
;;; and are emptied: the record of a struct or an enum, the names by which Lisp
;;; calls generic Rust, and what the runtime writes the name of a type with.

(defun empty-late-name (symbol late)
  "Lisp calls something generic by SYMBOL, and nobody will: see late.lisp.
Where that is a method of a trait, its function is the trait's own, which the
program calls, and stays."
  (forget-for-all-types symbol)
  (let ((function (late-function late)))
    (when (and function (not (typep function 'generic-function))
               (fboundp symbol) (eq (fdefinition symbol) function))
      (fmakunbound symbol))))

(defun empty-type-record (adt)
  "Leave in ADT what it takes to show, compare, clone and drop a value of the
type: its name, its fields and its variants."
  (setf (adt-methods adt) nil
        (adt-consts adt) nil
        (adt-params adt) nil
        (adt-promised adt) nil
        (adt-derives adt) nil))

(defun empty-symbols ()
  "Take from every symbol what the compiler keeps on it and no program asks for."
  (let ((compiler (find-package :clrust.compiler)))
    (do-all-symbols (symbol)
      (when (symbol-plist symbol)
        (let ((late (get symbol 'late))
              (adt (get symbol 'adt))
              (of (get symbol 'variant-of))
              (made (get symbol 'adt-instances)))
          (when late (empty-late-name symbol late))
          (when adt (empty-type-record adt))
          (when of (empty-type-record of))
          (when made
            (loop for instance being the hash-values of made do (empty-type-record instance))))
        (loop for key in (loop for (key) on (symbol-plist symbol) by #'cddr collect key)
              when (and (symbolp key) (eq (symbol-package key) compiler))
                do (remprop symbol key))))))

(defun take-the-compiler-out ()
  "Nothing is compiled from here on, and nothing of the compiler's can be called
when this has returned. What does the work is named by what it takes out: so
it calls nothing but Lisp's own after the first lines."
  (empty-symbols)
  (setf *type-writer* nil)
  (let* ((compiler (find-package :clrust.compiler))
         (symbols (loop for symbol being the present-symbols of compiler
                        when (eq (symbol-package symbol) compiler) collect symbol)))
    ;; (the functions of the interface that are the compiler's: one that is called by a
    ;; name that nobody saw is to be missed by that name)
    (loop for symbol being the external-symbols of :rust
          unless (member symbol *interface-of-the-runtime*)
            do (when (fboundp symbol) (fmakunbound symbol)))
    (dolist (symbol symbols)
      (when (fboundp symbol) (fmakunbound symbol))
      (when (fboundp `(setf ,symbol)) (fmakunbound `(setf ,symbol)))
      (when (find-class symbol nil) (setf (find-class symbol) nil))
      (setf (symbol-plist symbol) '())
      ;; (a constant stays, and so does a global variable, which cannot be
      ;; without a value: there is one, and it is a number that counts)
      (when (and (boundp symbol) (eq (sb-int:info :variable :kind symbol) :special))
        ;; (one that is bound around this has the value that it is to have
        ;; afterwards as well, which is the one that is saved)
        (setf (sb-ext:symbol-global-value symbol) nil)
        (makunbound symbol)))
    (delete-package compiler)))

;;; ------------------------------------------------------------------
;;; Saving

(defun build-here (file output &key release compress options)
  "Load the Rust program FILE and turn this Lisp image into the executable
OUTPUT, which is called what the program is if that is NIL. FILE may be the
directory of a package: see RUN, which OPTIONS are for. Does not return: the
image is gone afterwards."
  (let ((*overflow-checks* (not release))
        ;; (what is made is a program, and nobody calls into it from Lisp:
        ;; see names.lisp)
        (*lisp-callers* nil)
        (name (pathname-name file)))
    (if (package-directory-p file)
        (setf name (nth-value 1 (apply #'load-program file *crate-package* options)))
        (load file))
    (unless output (setf output (merge-pathnames (make-pathname :name name)))))
  (let* ((crate (crate-for *crate-package*))
         (main (or (gethash "main" (crate-fns crate))
                   (error "~A has no `main` function" (shown-file-name file))))
         (toplevel (apply #'program-toplevel (fsig-sym main) (what-main-gives main)))
         (asked-for (cl:some #'crate-names-compiler (crates-of-the-program crate)))
         ;; (SBCL takes a string for the system's name of the file to write, and a
         ;; string is a name of Lisp's here: so it is given a pathname)
         (output (pathname output)))
    (format *error-output* "clrust: writing ~A~@[, with the compiler in it: the program names ~(~S~)~]~%"
            (shown-file-name output) asked-for)
    (finish-output *error-output*)
    (forget-macro-crates crate)
    (forget-what-was-read)
    (stacks-for-saving)
    (unless asked-for (take-the-compiler-out))
    (apply #'sb-ext:save-lisp-and-die output
           :executable t :toplevel toplevel :save-runtime-options t
           (when compress '(:compression t)))))

(defun build (file output &key release compress)
  "Compile the Rust program FILE, a file or the directory of a package, into
the standalone executable OUTPUT. The
work happens in a fresh Lisp process, so this one carries on."
  (let* ((asd (namestring (truename (merge-pathnames "clrust.asd" *home*))))
         (output (namestring (merge-pathnames output)))
         (process
           (sb-ext:run-program
            sb-ext:*runtime-pathname*
            (list "--dynamic-space-size" ; as much as this one has
                  (format nil "~DMB" (floor (sb-ext:dynamic-space-size) (expt 2 20)))
                  "--noinform" "--no-sysinit" "--no-userinit" "--non-interactive"
                  "--eval" "(require :asdf)"
                  "--eval" (format nil "(asdf:load-asd ~S)" asd)
                  "--eval" "(asdf:load-system :clrust)"
                  "--eval" (format nil "(clrust::build-here ~S ~S :release ~S :compress ~S)"
                                   (namestring (truename file)) output
                                   (and release t) (and compress t)))
            :input nil :output *standard-output* :error *error-output*)))
    (unless (and (zerop (sb-ext:process-exit-code process)) (probe-file output))
      (error "building ~A failed" output))
    (probe-file output)))
