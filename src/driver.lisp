;;;; driver.lisp -- the phases put together, and the API Lisp programs use

(in-package :clrust)

(defvar *debug-codegen* nil
  "When true, every generated Lisp form is printed before it is evaluated,
and the Lisp compiler's own warnings about that code are shown.")

(defvar *emit-registration* nil
  "True while expanding the RUST macro. Its expansion may be compiled to a file
and loaded into another image, so type definitions carry their own metadata.")

(defparameter *home*
  (macrolet ((source-directory ()
               (namestring
                (merge-pathnames "../" (make-pathname :name nil :type nil :version nil
                                                      :defaults (or *compile-file-truename*
                                                                    *load-truename*))))))
    (source-directory))
  "The directory clrust lives in.")

;;; ------------------------------------------------------------------
;;; Showing generated code the way a person would have typed it

(defvar *empty-list* (make-symbol "()")
  "Stands for NIL where a reader would expect to see an empty list.")

(defun mark-empty-lists (form)
  "(function nil t) is correct, but nobody writes it that way."
  (cond ((atom form) form)
        ((and (eq (car form) 'function) (consp (cdr form)) (null (second form)) (cddr form))
         (list* 'function *empty-list* (mapcar #'mark-empty-lists (cddr form))))
        (t (cons (mark-empty-lists (car form)) (mark-empty-lists (cdr form))))))

(defun print-symbol-plainly (stream symbol)
  (let ((name (symbol-name symbol)))
    (when (keywordp symbol) (write-char #\: stream))
    (if (and (plusp (length name))
             (or (eq symbol *empty-list*)
                 (notany (lambda (c) (or (lower-case-p c) (find c " ()\"';|"))) name)))
        (write-string (string-downcase name) stream)
        (format stream "|~A|" name))))

(defvar *code-pprint-dispatch*
  (let ((table (copy-pprint-dispatch nil)))
    (set-pprint-dispatch 'symbol 'print-symbol-plainly 0 table)
    table))

(defun print-lisp (form &optional (stream *standard-output*))
  "Pretty-print FORM as code, without package prefixes."
  (let ((*print-pprint-dispatch* *code-pprint-dispatch*)
        (*print-pretty* t) (*print-escape* t) (*print-readably* nil)
        (*print-right-margin* 90) (*print-miser-width* nil)
        (*print-length* nil) (*print-level* nil) (*print-lines* nil) (*print-circle* nil))
    (fresh-line stream)
    (write (mark-empty-lists form) :stream stream)
    (terpri stream)))

;;; ------------------------------------------------------------------
;;; Checking and generating a batch of items

(defun check-item (item)
  (let ((plist (cdr item)))
    (ecase (car item)
      (:fn (check-fn item (find-fn (getf plist :name))))
      (:impl
       (if (info item :impl)
           (check-work (info item :work)) ; impl Trait for Type
           (let* ((adt (info item :adt))
                  (self-type (list :adt (adt-sym adt))))
             (dolist (member (getf plist :items))
               (let ((name (getf (cdr member) :name)))
                 (ecase (car member)
                   (:fn (check-fn member (gethash name (adt-methods adt))))
                   (:const (check-global (gethash name (adt-consts adt)) self-type))))))))
      (:trait (check-trait item))
      ((:const :static) (check-global (find-global (getf plist :name))))
      (:extern-lisp
       (dolist (f (getf plist :fns))
         (let ((sig (find-fn (getf (cdr f) :name))))
           ;; (in a file being compiled, it may be defined a few lines up
           ;; and simply not loaded yet)
           (unless (or (fboundp (fsig-sym sig)) *compile-file-truename*)
             (rust-warn f "the Lisp function ~S is not defined (yet)" (fsig-sym sig))))))
      ((:struct :enum :use :type-alias) nil))))

(defun generate-items (items)
  "=> (values forms groups summaries). FORMS are in the order they must be
evaluated; GROUPS maps each defined Lisp name to its forms."
  (let ((types '()) (functions '()) (globals '()) (groups '()) (summaries '()))
    (labels ((group (sym forms) (push (cons sym forms) groups) forms)
             (note (fmt &rest args) (push (apply #'format nil fmt args) summaries))
             (fn (item sig)
               (setf functions (append functions (group (fsig-sym sig) (gen-fn item sig))))
               (note "~A  =>  #'~S" (fsig-string sig) (fsig-sym sig)))
             (global (gvar)
               (multiple-value-bind (form references calls) (gen-global gvar)
                 (group (gvar-sym gvar) (list form))
                 (setf globals (append globals (list (list gvar form references calls))))
                 (note "~:[static~;const~] ~A: ~A  =>  ~S" (eq (gvar-kind gvar) :const)
                       (gvar-name gvar) (type-string (gvar-type gvar)) (gvar-sym gvar))))
             (work (entries)
               ;; the functions and constants of trait implementations
               (dolist (entry entries)
                 (destructuring-bind (impl kind &rest data) entry
                   (let ((*type-env* (impl-env impl))
                         (*self-type* (timpl-self-type impl)))
                     (ecase kind
                       (:const (global (first data)))
                       (:fn
                        (destructuring-bind (member sig tm) data
                          (if (inherited-default-p impl sig tm)
                              ;; a struct inherits the default through the generic function
                              (setf functions (append functions (gen-inherited-default impl sig)))
                              (let ((forms (gen-impl-fn impl member sig tm)))
                                (setf functions (append functions (group (fsig-sym sig) forms)))
                                (if (eq (car (first forms)) 'defmethod)
                                    (note "~A  =>  a method of #'~S" (fsig-string sig) (fsig-sym sig))
                                    (note "~A  =>  #'~S" (fsig-string sig) (fsig-sym sig)))))))))))))
      (dolist (item items)
        (let ((plist (cdr item)))
          (case (car item)
            ((:struct :enum)
             (let ((adt (info item :adt)))
               (setf types (append types
                                   (group (adt-sym adt)
                                          (append (when *emit-registration*
                                                    (list (adt-registration adt)))
                                                  (gen-adt adt)))))
               (note "~(~A~) ~A  =>  ~S" (adt-kind adt) (adt-name adt) (adt-sym adt))))
            (:fn (fn item (find-fn (getf plist :name))))
            (:impl
             (if (info item :impl)
                 (work (info item :work))
                 (let ((adt (info item :adt)))
                   (dolist (member (getf plist :items))
                     (let ((name (getf (cdr member) :name)))
                       (ecase (car member)
                         (:fn (fn member (gethash name (adt-methods adt))))
                         (:const (global (gethash name (adt-consts adt))))))))))
            (:trait
             (let* ((trait (info item :trait))
                    (generics (loop for tm in (trait-methods-in-order trait)
                                    when (tmethod-sym tm)
                                      collect (cons (tmethod-sym tm)
                                                    (gen-trait-function trait tm)))))
               ;; the generic functions come before any method on them
               (loop for (sym . forms) in generics
                     do (setf types (append types (group sym forms))))
               (note "trait ~A~@[  =>  ~{#'~S~^, ~}~]" (trait-name trait) (mapcar #'car generics))
               (loop for tm in (trait-methods-in-order trait)
                     for default = (tmethod-default tm)
                     when default
                       do (setf functions
                                (append functions
                                        (group (tmethod-sym tm)
                                               (gen-method (car default) (cdr default) t)))))
               (work (info item :work))))
            ((:const :static) (global (find-global (getf plist :name))))
            (:type-alias (note "~A" (alias-string (getf plist :name))))
            (:extern-lisp
             (dolist (f (getf plist :fns))
               (let ((sig (find-fn (getf (cdr f) :name))))
                 (note "extern \"Lisp\" ~A  =>  #'~S" (fsig-string sig) (fsig-sym sig)))))))))
    ;; A global whose initializer calls Rust functions has to wait for them;
    ;; so does anything that reads such a global.
    (let ((late (remove-if-not #'fourth globals)))
      (loop
        (let ((more (remove-if-not
                     (lambda (entry)
                       (and (not (member entry late))
                            (cl:some (lambda (g) (member g late :key #'first)) (third entry))))
                     globals)))
          (if more (setf late (append more late)) (return))))
      (let ((early (remove-if (lambda (entry) (member entry late)) globals))
            (late (remove-if-not (lambda (entry) (member entry late)) globals)))
        (values (append types
                        (order-globals early)
                        (when late
                          `((declaim (special ,@(mapcar (lambda (e) (gvar-sym (first e))) late)))))
                        functions
                        (order-globals late))
                (reverse groups)
                (reverse summaries))))))

(defun generate-body (stmts tail new-vars)
  "The forms for statements typed at the prompt."
  (with-codegen-state
    (let ((forms (gen-body stmts tail)))
      (when *uses-lisp*
        ;; lisp!(...) may mention the prompt's variables by name
        (let ((names (remove-duplicates
                      (remove-if-not #'symbol-package
                                     (mapcar #'var-sym
                                             (append new-vars
                                                     (loop for var being the hash-values
                                                             of (crate-repl-vars *crate*)
                                                           collect var)))))))
          (when names
            (setf forms `((locally (declare (special ,@names)) ,@forms))))))
      (float-safe forms))))

;;; ------------------------------------------------------------------
;;; Compiling source text

(defstruct (compilation (:conc-name c-))
  definitions                           ; forms defining the items
  groups                                ; (lisp-name . forms) per definition
  summaries                             ; one line of text per definition
  body                                  ; forms for loose statements, or NIL
  type                                  ; the body's Rust type
  new-vars                              ; variables the body adds to the prompt
  warnings)

(defun compile-source (source &key repl (keep t) declare-only)
  "Parse, check and generate code for SOURCE in the crate of *CRATE-PACKAGE*.
Nothing is evaluated. If compilation fails, or KEEP is false, the crate's
tables are left exactly as they were. With DECLARE-ONLY, stop once the
crate knows the items' names, types and signatures; returns NIL then."
  (let* ((*crate* (crate-for *crate-package*))
         (*node-types* (make-hash-table :test 'eq))
         (*node-info* (make-hash-table :test 'eq))
         (*warnings* '())
         (*undo-log* '())
         (*source-text* source)
         (loose (loop for var being the hash-values of (crate-repl-vars *crate*)
                      append (type-vars-in (var-type var))))
         (kept nil))
    (unwind-protect
         (multiple-value-bind (items stmts tail)
             (if repl (parse-repl-input source) (parse-program source))
           (let ((items (declare-items items)))
             (when declare-only
               (setf kept keep)
               (return-from compile-source nil))
             (mapc #'check-item items)
             (multiple-value-bind (type new-vars)
                 (if (or stmts tail) (check-repl stmts tail) (values nil nil))
               (multiple-value-bind (forms groups summaries) (generate-items items)
                 (let ((result (make-compilation
                                :definitions forms :groups groups :summaries summaries
                                :body (and (or stmts tail) (generate-body stmts tail new-vars))
                                :type type :new-vars new-vars
                                :warnings (reverse *warnings*))))
                   (setf kept keep)
                   result)))))
      (unless kept
        (mapc #'funcall *undo-log*)
        (dolist (tv loose) (setf (tv-ref tv) nil))))))

;;; ------------------------------------------------------------------
;;; Evaluating what was generated

(defun struct-redefinition-p (condition)
  (and (typep condition 'simple-error)
       (find 'sb-kernel::recklessly-continue (compute-restarts condition) :key #'restart-name)))

(defun call-with-lisp-compiler (thunk)
  "Call THUNK, which compiles generated code. SBCL's commentary on that code
is not the Rust programmer's business."
  (handler-bind ((sb-ext:compiler-note #'muffle-warning)
                 (style-warning #'muffle-warning)
                 (warning (lambda (w) (unless *debug-codegen* (muffle-warning w)))))
    (with-compilation-unit (:policy (if *overflow-checks*
                                        '(optimize (debug 2) (safety 1) (speed 1))
                                        '(optimize (debug 0) (safety 1) (speed 2))))
      (funcall thunk))))

(defun method-specializer (form)
  "The class a (defmethod name ((self class) ...) ...) form is for; T if any."
  (let ((self (first (third form))))
    (if (consp self) (second self) t)))

(defun record-lisp-code (name forms)
  "Remember FORMS as the Lisp that NAME was defined with. The methods of a
generic function arrive one impl at a time, and add up."
  (flet ((method-p (form) (and (consp form) (eq (car form) 'defmethod))))
    (setf (get name 'lisp-code)
          (if (and forms (every #'method-p forms))
              (append (remove-if (lambda (old)
                                   (and (method-p old)
                                        (member (method-specializer old) forms
                                                :key #'method-specializer :test #'equal)))
                                 (get name 'lisp-code))
                      forms)
              forms))))

(defun install-definitions (compilation)
  (let ((*package* *crate-package*))
    (dolist (form (c-definitions compilation))
      (when *debug-codegen* (print-lisp form *trace-output*))
      (call-with-lisp-compiler
       (lambda ()
         ;; a struct whose fields changed: take the new definition
         (handler-bind ((error (lambda (e)
                                 (when (struct-redefinition-p e)
                                   (invoke-restart (find-restart 'continue e))))))
           (cl:eval form))))))
  (loop for (name . forms) in (c-groups compilation)
        do (record-lisp-code name forms)))

(defun run-body (compilation &optional (runner #'funcall))
  "Run the loose statements of COMPILATION; returns their value."
  (when (c-body compilation)
    (let* ((*package* *crate-package*)
           (form `(lambda () ,@(c-body compilation)))
           (function (progn
                       (when *debug-codegen* (print-lisp form *trace-output*))
                       (call-with-lisp-compiler (lambda () (compile nil form))))))
      (multiple-value-prog1 (funcall runner function)
        (let ((crate (crate-for *crate-package*)))
          ;; oldest first, so a variable bound twice ends up with its last binding
          (dolist (var (reverse (c-new-vars compilation)))
            (setf (var-type var) (resolve (var-type var)))
            (setf (gethash (var-name var) (crate-repl-vars crate)) var)))))))

(defvar *warning-output* nil
  "Where compiler warnings go; *ERROR-OUTPUT* when NIL.")

(defun report-warnings (compilation &optional (stream (or *warning-output* *error-output*)))
  (dolist (warning (c-warnings compilation))
    (format stream "~&~A~%" warning)))

(defun process (source &key repl (package *crate-package*) name (line 1) (runner #'funcall))
  "Compile SOURCE, define its items and run its statements.
Returns (values value compilation)."
  (let* ((*crate-package* (crate-package (crate-for package)))
         (*source-name* name)
         (*line-offset* (1- line))
         (compilation (compile-source source :repl repl)))
    (report-warnings compilation)
    (install-definitions compilation)
    (values (run-body compilation runner) compilation)))

(defun read-file (path)
  (with-open-file (in path :external-format :utf-8)
    (let* ((text (make-string (file-length in)))
           (n (read-sequence text in)))
      (subseq text 0 n))))

;;; ------------------------------------------------------------------
;;; The API

(defun eval (source &key (package *crate-package*) name (line 1))
  "Compile and run Rust SOURCE: any mix of items, statements and a final
expression, as at the rust> prompt. Returns the value of the final
expression and, as a second value, its Rust type as a string."
  (multiple-value-bind (value compilation)
      (process source :repl t :package package :name name :line line)
    (values value (and (c-type compilation) (type-string (c-type compilation))))))

(defun load (file &key (package *crate-package*))
  "Compile and load the Rust source file FILE into PACKAGE. Returns the Lisp
names it defined."
  (multiple-value-bind (value compilation)
      (process (read-file file) :package package :name (namestring file))
    (declare (ignore value))
    (remove-duplicates (mapcar #'car (c-groups compilation)) :from-end t)))

(defun call-main (&optional (package *crate-package*))
  "Call the Rust `main` of PACKAGE. Returns a process exit code."
  (let ((sig (gethash "main" (crate-fns (crate-for package)))))
    (unless sig (error "there is no `main` function in ~A" (package-name (find-package package))))
    (let ((result (funcall (fsig-sym sig)))
          (ret (prune (fsig-ret sig))))
      (cond ((and (eq (type-head ret) :result) (err-p result))
             (format *error-output* "Error: ~A~%" (debug-string (err-value result) (third ret)))
             1)
            (t 0)))))

(defun run (file &key (package *crate-package*))
  "Load the Rust source file FILE and call its `main`."
  (load file :package package)
  (call-main package))

(defun expand (source &key (package *crate-package*) (stream *standard-output*))
  "Print the Lisp code that the Rust SOURCE compiles to. Nothing is defined."
  (let* ((*crate-package* (crate-package (crate-for package)))
         (*source-name* nil)
         (*line-offset* 0)
         (compilation (compile-source source :repl t :keep nil)))
    (dolist (form (append (c-definitions compilation) (c-body compilation)))
      (print-lisp form stream))
    (values)))

(defun resolve-path (source)
  "What the Rust path SOURCE means, by the compiler's own account: the FSIG of
a function (`Point::new`, `<Circle as Shape>::area`) or the GVAR of a constant;
NIL if it is neither. Nothing is defined."
  (let* ((*crate* (crate-for *crate-package*))
         (*node-types* (make-hash-table :test 'eq))
         (*node-info* (make-hash-table :test 'eq))
         (*warnings* '())
         (*undo-log* '())
         (*source-text* source)
         (*source-name* nil)
         (*line-offset* 0))
    (unwind-protect
         (handler-case
             (multiple-value-bind (items stmts tail) (parse-repl-input source)
               (when (and tail (null items) (null stmts) (member (car tail) '(:path :qpath)))
                 (check-repl nil tail)
                 (case (info tail :kind)
                   (:fn (info tail :fsig))
                   (:global (info tail :gvar)))))
           (rust-compile-error () nil))
      (mapc #'funcall *undo-log*))))

(defun lisp-code-of (sym &optional class)
  "The Lisp that the Rust item named by the Lisp symbol SYM became. For a
trait, its generic functions and all their methods; with CLASS, only the
method for that class, where SYM is a generic function that has one."
  (flet ((method-for-class-p (form)
           (and (consp form) (eq (car form) 'defmethod)
                (eq (method-specializer form) class))))
    (let ((code (get sym 'lisp-code))
          (trait (get sym 'trait)))
      (cond ((and class (find-if #'method-for-class-p code))
             (remove-if-not #'method-for-class-p code))
            (code)
            (trait
             (loop for tm in (trait-methods-in-order trait)
                   when (tmethod-sym tm)
                     append (get (tmethod-sym tm) 'lisp-code)))))))

(defun disassemble-item (sym &optional class)
  "Disassemble the Rust function behind SYM. With CLASS, where SYM is a
generic function with a method for that class, that method's own code."
  (let ((method (and class (own-method sym class))))
    (disassemble (if method
                     (let ((function (sb-mop:method-function method)))
                       (or (ignore-errors (sb-pcl::%method-function-fast-function function))
                           function))
                     sym))))

(defun declare-source (source package)
  "Tell the compiler about the items in SOURCE without compiling them. Compiled
Rust loaded into a Lisp that never saw its source does this, so that Rust
compiled later can call it."
  (let ((*crate-package* (crate-package (crate-for package)))
        (*source-name* nil)
        (*line-offset* 0))
    (compile-source source :repl t :declare-only t)
    (values)))

(defmacro rust (&rest sources)
  "Compile Rust source, given as literal strings, into the current package:

  (rust:rust \"fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }\")
  (add 1 2) => 3

Items become ordinary definitions; loose statements run, and the value of a
final expression is returned."
  (unless (every #'stringp sources)
    (error "RUST:RUST takes literal strings of Rust source; use RUST:EVAL for computed ones."))
  (let* ((*crate-package* *package*)
         (*emit-registration* t)
         (*source-name* nil)
         (*line-offset* 0)
         (source (format nil "~{~A~^~%~}" sources))
         (compilation (compile-source source :repl t)))
    (report-warnings compilation)
    (loop for (name . forms) in (c-groups compilation)
          do (record-lisp-code name forms))
    (let ((crate (crate-for *package*)))
      (dolist (var (reverse (c-new-vars compilation)))
        (setf (var-type var) (resolve (var-type var)))
        (setf (gethash (var-name var) (crate-repl-vars crate)) var)))
    `(progn
       ;; a fasl may be loaded where this macro never ran
       (eval-when (:load-toplevel)
         (declare-source ,source ,(package-name *package*)))
       ,@(c-definitions compilation)
       ,@(c-body compilation))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rust-macro-name (name)
    (if (stringp name)
        name
        (substitute #\_ #\- (string-downcase (symbol-name name))))))

(defmacro define-rust-macro (name lambda-list &body body)
  "Define NAME!(...) for Rust code, in Lisp. The macro's arguments arrive as
Rust syntax trees -- s-expressions, as RUST:PARSE shows them -- and it returns
the tree (or a string of Rust source) to compile in its place:

  (rust:define-rust-macro square (x) `(:binary :mul ,x ,x))"
  ;; like DEFMACRO, known to the compiler from here on in the same file
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setf (gethash ,(rust-macro-name name) *rust-macros*)
           (lambda ,lambda-list ,@body))
     ',name))

;;; ------------------------------------------------------------------
;;; Standalone executables

(defun flush-quietly ()
  "Flush the standard streams. Whoever was reading may have gone away."
  (ignore-errors (finish-output *standard-output*))
  (ignore-errors (finish-output *error-output*)))

(defun call-with-exit-code (thunk &key quiet-pipe)
  "Call THUNK the way a command-line program should behave: trouble is
reported on stderr and becomes an exit code, which is returned. THUNK's own
value is the code when all goes well. With QUIET-PIPE, a reader who stops
listening (as in `| head`) is no cause for comment."
  (flet ((report (fmt &rest args)
           (ignore-errors (finish-output *standard-output*))
           (ignore-errors (format *error-output* "~&~?~%" fmt args))))
    (handler-case (let ((code (funcall thunk)))
                    ;; output still buffered may have nowhere to go
                    (finish-output *standard-output*)
                    code)
      (rust-compile-error (e) (report "~A" e) 1)
      (rust-panic (p) (report "~A" p) 101)
      (sb-sys:interactive-interrupt () 130)
      (sb-int:broken-pipe ()
        (cond (quiet-pipe 0)
              (t ;; println! to a closed pipe is a panic in Rust, too
               (ignore-errors
                (format *error-output* "~&thread 'main' panicked:~%failed printing to stdout: ~
                                        Broken pipe (os error 32)~%"))
               101)))
      (error (e) (report "error: ~A" e) 1))))

(defun main-toplevel ()
  "What a built executable runs."
  (sb-ext:disable-debugger)
  (let ((code (call-with-exit-code #'call-main)))
    (flush-quietly)
    (sb-ext:exit :code code :abort t)))

(defun build-here (file output &key release compress)
  "Load the Rust program FILE and turn this Lisp image into the executable
OUTPUT. Does not return: the image is gone afterwards."
  (let ((*overflow-checks* (not release)))
    (load file))
  (unless (gethash "main" (crate-fns (crate-for *crate-package*)))
    (error "~A has no `main` function" file))
  (format *error-output* "clrust: writing ~A~%" output)
  (finish-output *error-output*)
  (apply #'sb-ext:save-lisp-and-die output
         :executable t :toplevel #'main-toplevel :save-runtime-options t
         (when compress '(:compression t))))

(defun build (file output &key release compress)
  "Compile the Rust program FILE into the standalone executable OUTPUT. The
work happens in a fresh Lisp process, so this one carries on."
  (let* ((asd (namestring (truename (merge-pathnames "clrust.asd" *home*))))
         (output (namestring (merge-pathnames output)))
         (process
           (sb-ext:run-program
            sb-ext:*runtime-pathname*
            (list "--noinform" "--no-sysinit" "--no-userinit" "--non-interactive"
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
