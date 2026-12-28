;;;; contract.lisp -- what compiled code uses of the runtime (docs/adr/0018).
;;;; Every program of the tests and the examples is compiled to its Lisp, and
;;;; nothing is defined: those of tests/files with the files of their
;;;; modules, and those of tests/unit a second time as `clrust test` compiles
;;;; them, with their tests. A name of the runtime's package in that Lisp has
;;;; to be one that the runtime exports: its exports are its promise to
;;;; compiled code. And a name of the compiler's package there has to name
;;;; nothing, since compiled code may use nothing of the compiler's: it is a
;;;; variable that the compiler wrote, or a word of LOOP.
;;;;
;;;; Some Lisp is written only where something was defined before, which no
;;;; program compiled once into a package of its own shows: that is looked
;;;; at as well, case by case, at the end.
;;;;
;;;; The names of the runtime and of the interface that were found are written
;;;; down for tests/runtime-alone.lisp, which looks for each of them in a
;;;; Lisp that has the runtime and no compiler. Run by tests/run.sh:
;;;;
;;;;   CLRUST_CONTRACT=/tmp/names sbcl --non-interactive --load tests/contract.lisp

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-contract-test (:use :cl))
(in-package :clrust-contract-test)

(defvar *here* (merge-pathnames "../" (make-pathname :name nil :type nil :defaults *load-truename*)))

(defvar *runtime* (find-package :clrust.runtime))
(defvar *interface* (find-package :rust))
(defvar *compiler* (find-package :clrust.compiler))

(defvar *used* (make-hash-table :test 'eq)
  "A name of the runtime's, of the interface's or of the compiler's => the
first program whose Lisp has it.")

(defun note-names (form program)
  "Put every symbol of clrust's own that is anywhere in FORM into *USED*."
  (cond ((symbolp form)
         (when (and form
                    (member (symbol-package form) (list *runtime* *interface* *compiler*))
                    (not (gethash form *used*)))
           (setf (gethash form *used*) program)))
        ((consp form)
         (loop for tail = form then (cdr tail)
               while (consp tail)
               do (note-names (car tail) program)
               finally (note-names tail program)))
        ((and (vectorp form) (not (stringp form)))
         (map nil (lambda (part) (note-names part program)) form))))

(defun kind-of (symbol)
  "What SYMBOL names in this Lisp, as one word: \"symbol\" if it names nothing."
  (cond ((macro-function symbol) "macro")
        ((fboundp symbol) "function")
        ((or (boundp symbol) (not (eq (sb-int:info :variable :kind symbol) :unknown))) "variable")
        ((or (find-class symbol nil) (sb-int:info :type :kind symbol)) "type")
        (t "symbol")))

(defvar *programs* 0)
(defvar *failures* '())

(defun look-at (pattern &key tests)
  "Compile every program that PATTERN names, and note the names in its Lisp.
With TESTS, as `clrust test` compiles it: with its #[test] functions."
  (let ((files (directory (merge-pathnames pattern *here*))))
    (unless files
      (push (format nil "there is no program at ~A" pattern) *failures*))
    (dolist (file files)
      (incf *programs*)
      (handler-case
          (note-names (let ((rust:*cfg* (if tests (cons "test" rust:*cfg*) rust:*cfg*)))
                        (clrust::compiled-forms (clrust::read-file file)
                                                :package (make-package (format nil "CONTRACT-~D" *programs*)
                                                                       :use '(:cl))
                                                :file file))
                      (file-namestring file))
        (error (e)
          (push (format nil "~A was not compiled: ~A" (file-namestring file)
                        (remove #\Newline (princ-to-string e)))
                *failures*))))))

(look-at "tests/*.rs")
(look-at "tests/files/*.rs")
(look-at "tests/unit/*.rs")
(look-at "tests/unit/*.rs" :tests t)
(look-at "examples/*.rs")

;;; What is written only where something was defined before. An impl that
;;; takes the trait's own method, where an earlier one had a method of its
;;; own, is compiled to what takes that method away again.

(defun named-anywhere-p (name form)
  "Is a symbol called NAME anywhere in FORM?"
  (cond ((symbolp form) (and form (string= (symbol-name form) name)))
        ((consp form) (or (named-anywhere-p name (car form)) (named-anywhere-p name (cdr form))))))

(let ((package (make-package "CONTRACT-AGAIN" :use '(:cl))))
  (handler-case
      (handler-bind ((warning #'muffle-warning))
        (rust:eval "trait Mark { fn seen(&self) -> u8 { 1 } }
struct Buoy;
impl Mark for Buoy { fn seen(&self) -> u8 { 2 } }"
                   :package package)
        (let ((forms (clrust::compiled-forms "impl Mark for Buoy { }" :package package)))
          (unless (named-anywhere-p "FORGET-METHOD" forms)
            (push "an impl that has a method of its own no longer was compiled to nothing that takes the method away: this check looks at nothing"
                  *failures*))
          (note-names forms "an impl that has a method of its own no longer")))
    (error (e)
      (push (format nil "an impl that has a method of its own no longer was not compiled: ~A"
                    (remove #\Newline (princ-to-string e)))
            *failures*))))

(let ((names '()))
  (maphash (lambda (symbol program)
             (let ((home (symbol-package symbol)) (kind (kind-of symbol)))
               (cond ((eq home *compiler*)
                      (let ((theirs (find-symbol (symbol-name symbol) *runtime*)))
                        (cond ((not (string= kind "symbol"))
                               (push (format nil "~A names the ~A ~A, which is the compiler's own: if ~
                                                  it is a variable that a template of the compiler ~
                                                  binds, call the variable something else"
                                             program kind symbol)
                                     *failures*))
                              ;; (the compiler wrote a name that it took for the runtime's)
                              ((and theirs (not (string= (kind-of theirs) "symbol")))
                               (push (format nil "~A names ~A, and the runtime has a ~A of that name ~
                                                  which it does not export, so this is another: ~
                                                  export it in src/runtime/package.lisp if compiled code is ~
                                                  to use it, and if this is a variable that a ~
                                                  template of the compiler binds, call the variable ~
                                                  something else"
                                             program symbol (kind-of theirs))
                                     *failures*)))))
                     (t
                      (when (and (eq home *runtime*)
                                 (not (eq (nth-value 1 (find-symbol (symbol-name symbol) *runtime*))
                                          :external)))
                        (push (format nil "~A uses the ~A ~A, which the runtime does not export: ~
                                           see src/runtime/package.lisp"
                                      program kind symbol)
                              *failures*))
                      (push (list (symbol-name symbol) (package-name home) kind program) names)))))
           *used*)
  (setf names (sort names #'string< :key #'first))
  (with-open-file (out (or (sb-ext:posix-getenv "CLRUST_CONTRACT")
                           (error "CLRUST_CONTRACT is to name the file that the names are written to"))
                       :direction :output :if-exists :supersede)
    (with-standard-io-syntax
      (dolist (name names)
        (format out "~S~%" name))))
  (cond (*failures*
         (format t "FAIL contract~%~{  ~A~%~}" (reverse *failures*))
         (sb-ext:exit :code 1))
        (t
         (format t "ok   contract (the Lisp of ~D programs uses ~D names of the runtime, all exported)~%"
                 *programs* (length names)))))
