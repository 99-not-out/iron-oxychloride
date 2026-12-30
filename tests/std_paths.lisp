;;;; std_paths.lisp -- every path of the library's own modules, against rustc
;;;; (docs/adr/0024). The library is a crate with Rust's modules, declared in
;;;; src/library/std.rs and the files under src/library/std/: and what it
;;;; declares, Rust's library has to have, by the same path. So of each name
;;;; that a program may come to through the library's modules, rustc was
;;;; asked, and tests/std_paths.expected holds what it said (tests/std_paths.py
;;;; writes that file). Here the compiler is asked the same, as a program
;;;; asks it, and the two have to agree:
;;;;
;;;;     use std::collections::HashMap     a `use` of the path names something
;;;;     use core::collections::HashMap    by each of the three crates,
;;;;     use alloc::collections::HashMap   of which `alloc` wants its `extern crate`
;;;;     use HashMap                       and by the name alone, which is to
;;;;                                       say that the prelude has it
;;;;     type 0 2 std::collections::HashMap    a type, of so many lifetimes
;;;;                                           and so many types
;;;;     trait 1 std::ops::Add             a trait, of so many types
;;;;
;;;; rustc's answer is `yes`; or `no`, where the path names nothing; or
;;;; `unstable`, where it names what only a nightly rustc lets a program use;
;;;; or the number of another error, as of a module that is private. The
;;;; compiler has to compile what rustc compiles, and to refuse the rest. The
;;;; few of which the two do not say the same are listed here with the
;;;; reason, and docs/known-gaps.md has them: one that is listed and no
;;;; longer differs fails the check. Run by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/std_paths.lisp
;;;;
;;;; CLRUST_PATHS=questions prints the questions, each after `? `, and asks
;;;; nothing: that is what tests/std_paths.py gives to rustc.

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-paths-test (:use :cl))
(in-package :clrust-paths-test)

(defvar *here* (merge-pathnames "../" (make-pathname :name nil :type nil :defaults *load-truename*)))

;;; ------------------------------------------------------------------
;;; What the library declares

(defun public-p (vis) (eq vis :pub))

(defun names-through (module &optional seen)
  "The names that a program may write after the path of MODULE, a module of
the library's: what it declares `pub`, and what a `pub use` of its hands on."
  (let ((names '()))
    (maphash (lambda (key binding)
               (when (public-p (clrust::binding-vis binding))
                 (pushnew (cdr key) names :test #'string=)))
             (clrust::module-items module))
    (dolist (use (clrust::module-uses module))
      (when (public-p (clrust::use-decl-vis use))
        (if (clrust::use-decl-glob use)
            (let ((target (clrust::walk-path (clrust::use-decl-segs use) (clrust::use-decl-home use)
                                             :type :seen (list use) :whole t)))
              (when target
                (case (clrust::binding-kind target)
                  (:module
                   (let ((from (clrust::binding-key target)))
                     (unless (member from seen)
                       (dolist (name (names-through from (cons module seen)))
                         (pushnew name names :test #'string=)))))
                  (:enum
                   (dolist (variant (getf (cdr (clrust::binding-item target)) :variants))
                     (pushnew (getf variant :name) names :test #'string=))))))
            (let ((name (clrust::use-decl-name use)))
              (when name (pushnew name names :test #'string=))))))
    (sort names #'string<)))

(defun own-items (module)
  "The items that MODULE itself declares `pub`: each (name binding), once."
  (let ((found '()))
    (maphash (lambda (key binding)
               (when (and (public-p (clrust::binding-vis binding))
                          (not (assoc (cdr key) found :test #'string=)))
                 (push (list (cdr key) binding) found)))
             (clrust::module-items module))
    (sort found #'string< :key #'first)))

(defun spelled (path) (format nil "~{~A~^::~}" path))

(defun kind-question (path binding)
  "What is asked of the type or the trait that BINDING is of, declared at
PATH: by how many lifetimes and types it is written. None for what is
declared for its name alone, and for the three traits that are written
`Fn(A) -> B`."
  (let ((item (clrust::binding-item binding)))
    (unless (or (null item) (clrust::unsupported-p item))
      (case (clrust::binding-kind binding)
        ((:struct :enum)
         (format nil "type ~D ~D ~A"
                 (or (getf (cdr item) :lifetimes) 0) (length (getf (cdr item) :generics))
                 (spelled path)))
        (:trait
         (unless (member (car (last path)) '("Fn" "FnMut" "FnOnce") :test #'string=)
           (format nil "trait ~D ~A" (length (getf (cdr item) :params)) (spelled path))))))))

(defun library-questions ()
  "Every question that the library's declarations give rise to, in order."
  (let ((asked (make-hash-table :test 'equal))
        (bare (make-hash-table :test 'equal))
        (questions '()))
    (labels ((ask (question)
               (unless (gethash question asked)
                 (setf (gethash question asked) t)
                 (push question questions)))
             (ask-use (path)
               (dolist (crate '("std" "core" "alloc"))
                 (ask (format nil "use ~A" (spelled (cons crate path)))))
               (setf (gethash (car (last path)) bare) t))
             (walk (module path)
               (when path (ask-use path))
               (unless (clrust::module-unsupported module)
                 (dolist (name (names-through module))
                   (ask-use (append path (list name))))
                 (loop for (name binding) in (own-items module)
                       for here = (append path (list name))
                       do (when (eq (clrust::binding-kind binding) :enum)
                            (dolist (variant (getf (cdr (clrust::binding-item binding)) :variants))
                              (ask-use (append here (list (getf variant :name))))))
                          (let ((kind (kind-question (cons "std" here) binding)))
                            (when kind (ask kind)))
                          (when (and (eq (clrust::binding-kind binding) :module)
                                     (eq (clrust::binding-home binding) module))
                            (walk (clrust::binding-key binding) here))))))
      (walk (clrust::root-module clrust::*std-crate*) '())
      ;; by its name alone: what the prelude has, and no more
      (dolist (name (sort (loop for name being the hash-keys of bare collect name) #'string<))
        (ask (format nil "use ~A" name))))
    (nreverse questions)))

;;; ------------------------------------------------------------------
;;; What the compiler says

(defvar *probe* "CLRUST-PATHS-PROBE")

(defun compiler-says (question)
  "The compiler's answer to QUESTION: \"yes\", or \"no\" where it refuses the
program that asks it. A type and a trait are what the library declares them
as, by as many names as it says: there is nothing to ask."
  (if (string= (subseq question 0 4) "use ")
      (handler-case (progn (rust:eval (format nil "~A as _;" question) :package *probe*) "yes")
        (rust:rust-compile-error () "no"))
      "yes"))

;;; ------------------------------------------------------------------
;;; Where the two differ, and why

(defun differing (reason &rest questions)
  (loop with words = (format nil reason)
        for question in questions collect (list question words)))

(defparameter *differences*
  (append
   (differing "what an error of the system may be: the runtime has to make it, and to print it ~
               by its name, so the library declares it. A stable rustc refuses a program ~
               that names it, and here the program is compiled"
              "use std::io::ErrorKind::FilesystemLoop" "use std::io::ErrorKind::InProgress"
              "use std::io::ErrorKind::TooManyOpenFiles" "use std::io::ErrorKind::InputOutputError"
              "use std::io::ErrorKind::Uncategorized")
   (differing "the macro `env!`, which is not made here: `core` has no module of the name, ~
               and rustc lets a `use` name the macro"
              "use core::env")
   (differing "a macro of the library's by its name alone, which rustc lets a `use` name: ~
               here a macro is called by its name, and no `use` renames it"
              "use env" "use format" "use panic" "use vec" "use write")
   (differing "a derive by its name alone, which rustc lets a `use` name: here it is known ~
               in a `#[derive]`, and as a trait by its `use`"
              "use Debug" "use Hash")
   (differing "an attribute of the language's, `#[marker]` and `#[path]`, which rustc lets a ~
               `use` name"
              "use marker" "use path")
   (differing "a type of the language's by its name alone, which rustc lets a `use` name: ~
               here it is a type wherever a type is read, and nothing that a `use` renames"
              "use bool" "use char" "use f32" "use f64" "use i128" "use i16" "use i32" "use i64"
              "use i8" "use isize" "use str" "use u128" "use u16" "use u32" "use u64" "use u8"
              "use usize"))
  "Each (question reason): a question of which rustc and the compiler do not
say the same, and why that stays. docs/known-gaps.md has each.")

(defun read-expected ()
  "What tests/std_paths.expected has: a table of question -> rustc's answer."
  (let ((table (make-hash-table :test 'equal)))
    (with-open-file (in (merge-pathnames "tests/std_paths.expected" *here*) :if-does-not-exist nil)
      (when in
        (loop for line = (read-line in nil)
              while line
              do (let ((tab (position #\Tab line)))
                   (when tab
                     (setf (gethash (subseq line (1+ tab)) table) (subseq line 0 tab)))))))
    table))

(defun run ()
  (let* ((questions (library-questions))
         (expected (read-expected))
         (failures '())
         (asked (make-hash-table :test 'equal))
         (unasked 0))
    (rust:eval "extern crate alloc;" :package *probe*)
    (dolist (question questions)
      (setf (gethash question asked) t)
      (multiple-value-bind (rustc known) (gethash question expected)
        (let ((ours (compiler-says question))
              (listed (assoc question *differences* :test #'string=)))
          (cond ((not known) (incf unasked))
                ((string= (if (string= rustc "yes") "yes" "no") ours)
                 (when listed
                   (push (format nil "`~A` is listed as a difference (~A), and rustc and the ~
                                      compiler both say ~A" question (second listed) ours)
                         failures)))
                ((not listed)
                 (push (format nil "`~A`: rustc says ~A, and the compiler says ~A"
                               question rustc ours)
                       failures))))))
    (when (plusp unasked)
      (push (format nil "~D question~:P that rustc was not asked: python3 tests/std_paths.py" unasked)
            failures))
    (let ((stale (loop for question being the hash-keys of expected
                       count (not (gethash question asked)))))
      (when (plusp stale)
        (push (format nil "tests/std_paths.expected has ~D answer~:P to what the library no longer ~
                           asks: python3 tests/std_paths.py" stale)
              failures)))
    (dolist (entry *differences*)
      (unless (gethash (first entry) asked)
        (push (format nil "`~A` is listed as a difference, and it is not asked" (first entry))
              failures)))
    (cond (failures
           (format t "FAIL std_paths (~D of ~D)~%" (length failures) (length questions))
           (let ((all (equal (sb-ext:posix-getenv "CLRUST_PATHS") "all")))
             (loop for failure in (reverse failures)
                   for i from 0
                   while (or all (< i 40))
                   do (format t "  ~A~%" failure)))
           (sb-ext:exit :code 1))
          (t
           (format t "ok   std_paths (~:D questions of what the library declares, answered as rustc ~
                      answers them~@[; ~D listed as differing, with the reason~])~%"
                   (length questions) (and *differences* (length *differences*)))))))

(if (equal (sb-ext:posix-getenv "CLRUST_PATHS") "questions")
    (dolist (question (library-questions))
      (format t "? ~A~%" question))
    (run))
