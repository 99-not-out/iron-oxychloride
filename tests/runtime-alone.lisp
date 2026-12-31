;;;; runtime-alone.lisp -- the runtime by itself (docs/adr/0018).
;;;; The files of the system clrust/runtime are compiled and loaded into a
;;;; Lisp that has nothing else of clrust's. That has to go without a
;;;; warning: a name that the runtime takes from the compiler is one. And
;;;; every name that tests/contract.lisp found in compiled code has to be
;;;; there. Run by tests/run.sh, after that file:
;;;;
;;;;   CLRUST_CONTRACT=/tmp/names sbcl --non-interactive --load tests/runtime-alone.lisp

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))

;; (the modules of SBCL's that it asks for)
(dolist (module (asdf:system-depends-on (asdf:find-system "clrust/runtime")))
  (asdf:load-system module))

(defpackage :clrust-runtime-alone-test (:use :cl))
(in-package :clrust-runtime-alone-test)

(defvar *said* '()
  "What was said while the runtime was compiled and loaded: there should be nothing.")

(defvar *scratch*
  (let ((dir (merge-pathnames (format nil "clrust-runtime-alone-~36R/"
                                      (random (expt 36 8) (make-random-state t)))
                              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    dir)
  "Where the compiled files go: not where ASDF keeps them, so that what the
rest of the suite loads is left as it was.")

(defvar *files*
  (mapcar #'asdf:component-pathname
          (asdf:required-components (asdf:find-system "clrust/runtime")
                                    :other-systems nil :component-type 'asdf:cl-source-file))
  "The files of the runtime, in the order that they are loaded in.")

(let ((text (with-output-to-string (*error-output*)
              (handler-bind ((warning (lambda (w)
                                        ;; (a macro that is compiled and then loaded is
                                        ;; defined twice, which SBCL does not speak of)
                                        (unless (typep w sb-ext:*muffled-warnings*)
                                          (push (remove #\Newline (princ-to-string w)) *said*))
                                        (muffle-warning w))))
                ;; (one unit, so that a function of a later file is not said
                ;; to be undefined in an earlier one)
                (with-compilation-unit (:override t)
                  (dolist (file *files*)
                    (let ((fasl (merge-pathnames (make-pathname :name (pathname-name file) :type "fasl")
                                                 *scratch*)))
                      (let ((*standard-output* (make-broadcast-stream)))
                        (compile-file file :output-file fasl))
                      (load fasl))))))))
  ;; (what is undefined when the unit ends is printed, and not signalled)
  (let ((undefined (search "Undefined" text)))
    (when undefined
      (push (substitute #\Space #\Newline (subseq text undefined)) *said*))))

(uiop:delete-directory-tree *scratch* :validate t)

(defvar *missing* '())
(defvar *names* 0)

(with-open-file (in (or (sb-ext:posix-getenv "CLRUST_CONTRACT")
                        (error "CLRUST_CONTRACT is to name the file that tests/contract.lisp wrote")))
  (with-standard-io-syntax
    (loop for entry = (read in nil)
          while entry
          do (destructuring-bind (name package kind program) entry
               (incf *names*)
               (let ((symbol (find-symbol name package)))
                 (unless (and symbol
                              (cond ((string= kind "macro") (macro-function symbol))
                                    ((string= kind "function") (fboundp symbol))
                                    ((string= kind "variable")
                                     (or (boundp symbol)
                                         (not (eq (sb-int:info :variable :kind symbol) :unknown))))
                                    ((string= kind "type")
                                     (or (find-class symbol nil) (sb-int:info :type :kind symbol)))
                                    (t t)))
                   (push (format nil "the ~A ~A, which ~A uses" kind name program) *missing*)))))))

;; (a file of names with no name in it says nothing about the runtime)
(when (zerop *names*)
  (push "any name at all: the file that tests/contract.lisp wrote has none" *missing*))

(cond ((or *said* *missing*)
       (format t "FAIL runtime alone~%")
       (dolist (line (reverse *said*))
         (format t "  said while it was loaded: ~A~%" line))
       (dolist (line (reverse *missing*))
         (format t "  not there: ~A~%" line))
       (sb-ext:exit :code 1))
      (t
       (format t "ok   runtime alone (~D files, and all ~D names that compiled code uses)~%"
               (length *files*) *names*)))
