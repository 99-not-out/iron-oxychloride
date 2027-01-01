;;;; driver.lisp -- the phases put together, and the API Lisp programs use

(in-package :clrust.compiler)

(defvar *debug-codegen* nil
  "When true, every generated Lisp form is printed before it is evaluated,
and the Lisp compiler's own warnings about that code are shown.")

(defvar *emit-registration* nil
  "True while expanding the RUST macro. Its expansion may be compiled to a file
and loaded into another image, so type definitions carry their own metadata.")

(defparameter *home*
  (macrolet ((source-directory ()
               (namestring
                (merge-pathnames "../../" (make-pathname :name nil :type nil :version nil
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

(defun reads-as-constant-p (symbol)
  "Is SYMBOL a variable of the generated code's own -- it is in no package --
whose name, written plainly, Lisp would read as the name of a constant?
`let t = 0.5;` makes such a one, and so do variables called `nil` and `pi`."
  (and (null (symbol-package symbol))
       (not (eq symbol *empty-list*))
       (multiple-value-bind (read there) (find-symbol (symbol-name symbol) *crate-package*)
         (and there (constantp read)))))

(defun print-symbol-plainly (stream symbol)
  (let ((name (symbol-name symbol))
        (prefix (module-symbol-prefix symbol))) ; `quarry:`, in a module of the crate
    (when (keywordp symbol) (write-char #\: stream))
    (when prefix (write-string prefix stream))
    (cond ((reads-as-constant-p symbol)
           ;; (between bars it is a name of its own, and is read back as one)
           (format stream "|~A|" (string-downcase name)))
          ((and (plusp (length name))
                (or (eq symbol *empty-list*)
                    (notany (lambda (c) (or (lower-case-p c) (find c " ()\"';|"))) name)))
           (write-string (string-downcase name) stream))
          (t (format stream "|~A|" name)))))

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

(defvar *compiled-tests* '()
  "The names of the #[test] functions that this compilation has defined.")

(defun no-outcome-type (type)
  "What keeps a test from returning a TYPE, if anything does: the type in it
that has not Rust's `Termination`. Nothing, a function that never returns,
and a Result of something that has it, have it: so of a Result it is what is
inside that is at fault, however far in that is."
  (let ((type (prune type)))
    (cond ((member type '(:unit :never :exit-code)) nil)
          ((eq (type-head type) :result) (no-outcome-type (second type)))
          (t type))))

(defun check-test-result (item sig)
  "Say so if ITEM, a #[test] function whose signature is SIG, returns
something that a test cannot be told the outcome of."
  (let ((at-fault (no-outcome-type (fsig-ret sig))))
    (when at-fault
      (coded-error (node-loc (getf (cdr item) :ret)) "E0277"
                   "the trait bound `~A: Termination` is not satisfied"
                   (type-string at-fault)))))

(defun test-registration (item sig)
  "The form that notes ITEM, a #[test] function whose signature is SIG, among
the tests of its crate: see rt-test.lisp."
  (let* ((plist (cdr item))
         (attrs (getf plist :attrs))
         (panics (attr-named attrs "should_panic"))
         (ignore (attr-named attrs "ignore"))
         (ret (resolve (fsig-ret sig)))
         (at (getf plist :at)))
    `(register-test ,(package-name (crate-package *crate*)) ,(fsig-name sig) ',(fsig-sym sig)
                    ;; #[should_panic], #[should_panic(expected = "...")]
                    ,@(when panics `(:should-panic ,(if (rest panics) (car (last panics)) t)))
                    ;; #[ignore], #[ignore = "..."]
                    ,@(when ignore `(:ignore ,(if (rest ignore) (car (last ignore)) t)))
                    ,@(when (eq (type-head ret) :result) `(:ret ',ret))
                    ,@(when at
                        `(:at ,(format nil "~@[~A:~]~D:~D" *source-name*
                                       (+ (car at) *line-offset*) (cdr at)))))))

(defun check-item-as-written (item)
  "Check what is generic in ITEM as it is written, by its bounds and with no
types in the place of its type parameters (docs/adr/0023): a generic
function, the functions and the constants of a generic impl, a method with
type parameters of its own, a method or a constant that a trait provides.
This is done of every item before anything is checked with types
\(CHECK-ITEM): what a body calls on a type parameter is decided here, and
each instance of it takes the decision. What a body asks of a type parameter
that no bound promises is refused here, used or not."
  (let ((plist (cdr item)))
    (case (car item)
      (:fn (let ((sig (gethash (getf plist :name) (crate-fns *crate*))))
             (when (gfn-p sig)
               (refusing-as-written item (lambda () (check-template-fn item sig))))))
      (:impl
       (if (info item :impl)
           (let ((impl (info item :impl)))
             (unless (built-in-impl-p impl)
               (dolist (member (getf plist :items))
                 (case (car member)
                   ;; (in an impl that has no type parameters, a method that
                   ;; has some of its own: `fn weigh<T: Area>(&self, x: &T)`)
                   (:fn (when (or (timpl-params impl)
                                  (gfn-p (gethash (getf (cdr member) :name) (timpl-methods impl))))
                          (refusing-as-written
                           member (lambda () (check-template-impl-fn impl member)))))
                   (:const (when (timpl-params impl)
                             (refusing-as-written
                              member (lambda () (check-template-impl-const impl member)))))))))
           (dolist (member (getf plist :items))
             (when (eq (car member) :fn)
               (let ((sig (info member :sig))
                     (*item-in-hand* member))
                 (when (gfn-p sig)
                   (refusing-as-written member (lambda () (check-template-fn member sig))))))
             (when (eq (car member) :const)
               (let ((gvar (info member :gvar)))
                 (when (gvar-template gvar)
                   (refusing-as-written member (lambda () (check-template-const gvar member)))))))))
      (:trait
       (let ((trait (info item :trait)))
         (when (and trait (not (trait-std trait)))
           (dolist (member (getf plist :items))
             ;; (one that the trait does not provide is its signature, or
             ;; its type, and that names something too)
             (case (car member)
               (:fn (refusing-as-written member (lambda () (check-provided-fn trait member))))
               (:const (refusing-as-written
                        member (lambda () (check-provided-const trait member))))))))))))

(defun check-item (item)
  "Check ITEM, where it is written. What is wrong with a function of it is
kept, and the rest of it is gone on with: see CONTAINING-ERRORS."
  (let ((plist (cdr item)))
    (ecase (car item)
      ;; (a generic function was checked as it is written, and is checked
      ;; again for each set of types it is used with: CHECK-ITEM-AS-WRITTEN)
      (:fn (let ((sig (gethash (getf plist :name) (crate-fns *crate*))))
             (when (fsig-p sig)
               (when (attr-named (getf plist :attrs) "test") (check-test-result item sig))
               (containing-errors (check-fn item sig)))))
      (:impl
       (if (info item :impl)
           ;; impl Trait for Type
           (containing-errors (check-work (info item :work)))
           (dolist (member (getf plist :items))
             (let ((*item-in-hand* member))
               (ecase (car member)
                 (:fn (let ((sig (info member :sig)))
                        (when (fsig-p sig) (containing-errors (check-fn member sig)))))
                 ;; (one that depends on a type parameter is checked for each
                 ;; set of types, as a generic function is)
                 (:const (unless (gvar-template (info member :gvar))
                           (containing-errors
                             (check-global (info member :gvar) (info item :self-type))))))))))
      (:trait (containing-errors (check-trait item)))
      (:const (containing-errors
                (check-global (gethash (getf plist :name) (crate-globals *crate*)))))
      (:static (let ((gvar (gethash (getf plist :name) (crate-globals *crate*))))
                 (containing-errors
                   (check-shared-static item gvar)
                   (check-global gvar))))
      (:extern-lisp
       (dolist (f (getf plist :fns))
         (let ((sig (gethash (getf (cdr f) :name) (crate-fns *crate*))))
           ;; (in a file being compiled, it may be defined a few lines up
           ;; and simply not loaded yet)
           (unless (or (fboundp (fsig-sym sig)) *compile-file-truename*)
             (rust-warn f "the Lisp function ~S is not defined (yet)" (fsig-sym sig))))))
      ;; what its `#[derive]`s ask of its fields
      ((:struct :enum) (containing-errors (check-derives item)))
      ((:use :type-alias) nil))))

;;; What is made from templates -- the Lisp function for `largest::<i32>`, the
;;; impl of Show for `Pair<i32>` -- is made while something else is checked,
;;; and is checked and compiled after it: see generics.lisp.

(defun instance-name (entry)
  (ecase (first entry)
    (:fn (fsig-name (third entry)))
    (:const (gvar-name (second entry)))
    (:impl (let ((impl (second entry)))
             (format nil "impl ~A for ~A" (impl-trait-string impl)
                     (type-string (timpl-self-type impl)))))
    (:impl-fn (fsig-name (fourth (fourth entry))))
    (:object (object-functions-string (second entry)))
    (:object-type (let ((made (second entry)))
                    (format nil "~A of `~A`" (object-functions-string (object-methods-functions made))
                            (type-string (object-methods-type made)))))))

(defun instance-lenient-p (entry)
  (ecase (first entry)
    (:fn (sixth entry))
    (:const (fifth entry))
    ((:impl :impl-fn :object :object-type) (third entry))))

(defmacro with-instance-context ((entry) &body body)
  "Run BODY, which compiles ENTRY of *PENDING*, where its template was written."
  (let ((e (gensym "ENTRY")))
    `(let* ((,e ,entry)
            (*crate* (ecase (first ,e)
                       (:fn (gfn-crate (fourth ,e)))
                       (:const (gconst-crate (gvar-template (third ,e))))
                       ((:impl :impl-fn) (timpl-crate (second ,e)))
                       ((:object :object-type) (object-functions-crate (entry-functions ,e)))))
            (*type-env* nil) (*self-type* nil) (*scope-bounds* nil)
            (*item-in-hand* (ecase (first ,e)
                              (:fn (second ,e))
                              (:const (gconst-item (gvar-template (third ,e))))
                              ((:impl :impl-fn) (timpl-item (second ,e)))
                              ((:object :object-type)
                               (trait-item (object-functions-trait (entry-functions ,e)))))))
       (with-source-context ((ecase (first ,e)
                               (:fn (gfn-source (fourth ,e)))
                               (:const (gconst-source (gvar-template (third ,e))))
                               ((:impl :impl-fn) (timpl-source (timpl-template (second ,e))))
                               ;; (the trait's own: see WITH-TRAIT-SCOPE)
                               ((:object :object-type) (source-context))))
         ,@body))))

(defun in-instance (e entry)
  "The error E, as an error in ENTRY, which was made from a template. What
the template asks of its type parameters was said where it is written
\(docs/adr/0023): this is of what is so for these types alone, a value that
is moved twice, or what is not carried out for them."
  (make-condition 'rust-compile-error
                  :message (format nil "~A~%  (in `~A`: something generic is compiled for each ~
                                        set of types it is used with~@[; this one is used at ~A~])"
                                   (compile-error-message e) (instance-name entry)
                                   (and (eq (first entry) :fn) (seventh entry)))
                  :line (compile-error-line e) :col (compile-error-col e)
                  :source (compile-error-source e) :excerpt (compile-error-excerpt e)
                  :code (compile-error-code e)
                  :unsaid (compile-error-unsaid-p e)
                  :label (compile-error-label e) :notes (compile-error-notes e)))

(defun check-instance (entry)
  "Check ENTRY, which was made from a template. True if it is to be compiled:
NIL if it is an old instance that the template, redefined, no longer allows."
  (handler-case
      (let ((found (list nil)))
        (let ((*move-errors* found))
          (with-instance-context (entry)
            (ecase (first entry)
              (:fn (let* ((gfn (fourth entry))
                          (impl (gfn-impl gfn))
                          ;; a default method of a trait, made for one impl
                          (*default-self*
                            (and impl
                                 (member (getf (cdr (gfn-item gfn)) :name) (timpl-defaults impl)
                                         :test #'string=)
                                 (list* (resolve (timpl-self-type impl)) (timpl-trait impl) impl))))
                     (check-fn (second entry) (third entry))))
              (:const (let ((*type-env* (third (gvar-home (second entry)))))
                        (check-global (second entry) (gvar-self-type (second entry)))))
              (:impl (check-work (timpl-work (second entry))))
              (:impl-fn (check-work (list (fourth entry))))
              (:object (check-object-defaults (second entry)))
              (:object-type (check-object-type (second entry))))))
        ;; a value used after it was moved: an error like any other for an
        ;; old instance, and otherwise one more to report at the end
        (when (car found)
          (if (instance-lenient-p entry)
              (error (car (last (car found))))
              (keep-move-errors (mapcar (lambda (e) (in-instance e entry)) (car found)))))
        t)
    (rust-compile-error (e)
      (forget-instance entry)
      (cond ((typep e 'quiet-failure) (error e)) ; what is wrong has been said
            ((instance-lenient-p entry)
             (rust-warn nil "`~A` can no longer be compiled, and keeps its old definition:~%  ~A"
                        (instance-name entry) (compile-error-message e))
             nil)
            (t (error (in-instance e entry)))))))

(defun check-pending ()
  "Check everything made from templates so far, and whatever that makes in
turn. Returns what there is to compile, oldest first."
  (let ((checked '()))
    (loop while *pending*
          do (let ((batch (reverse *pending*)))
               (setf *pending* '())
               (dolist (entry batch)
                 (when (check-instance entry) (push entry checked)))))
    (nreverse checked)))

(defun shown-symbol (symbol)
  "SYMBOL as ~S will write it once what is being compiled is kept: the package
of a module exports what is `pub` in it then, and nothing else."
  (let ((text (prin1-to-string symbol))
        (package (symbol-package symbol)))
    (if (and package (gethash package *module-packages*))
        (let* ((name (let ((*package* package)) (prin1-to-string symbol)))
               (prefix (string-right-trim ":" (subseq text 0 (- (length text) (length name))))))
          (if (string= prefix "")       ; (written in the module's own package)
              text
              (format nil "~A~:[::~;:~]~A" prefix (member symbol *shown-public*) name)))
        text)))

(defun generate-items (items &optional instances)
  "=> (values forms groups summaries). FORMS are in the order they must be
evaluated; GROUPS maps each defined Lisp name to its forms. INSTANCES are
the entries of *PENDING* to compile with them."
  (let ((types '()) (functions '()) (globals '()) (groups '()) (summaries '())
        (*shown-public* (public-symbols-in-sight)))
    (labels ((group (sym forms) (push (cons sym forms) groups) forms)
             (note (fmt &rest args) (push (apply #'format nil fmt args) summaries))
             (note-generic (gfn)
               (note "~A  =>  ~@[#'~A, and ~]a Lisp function for each set of types it is used with"
                     (gfn-string gfn) (and (gfn-late gfn) (shown-symbol (gfn-late gfn)))))
             (fn (item sig &optional told)
               (setf functions
                     (append functions
                             (group (fsig-sym sig)
                                    (append (gen-fn item sig)
                                            told
                                            ;; a #[test] is noted as one where it is defined
                                            (when (attr-named (getf (cdr item) :attrs) "test")
                                              (push (fsig-name sig) *compiled-tests*)
                                              (list (test-registration item sig)))))))
               (note "~A  =>  #'~A" (fsig-string sig) (shown-symbol (fsig-sym sig))))
             (global (gvar)
               (multiple-value-bind (form references calls) (gen-global gvar)
                 (group (gvar-sym gvar) (list form))
                 (setf globals (append globals (list (list gvar form references calls))))
                 (note "~:[static~;const~] ~A: ~A  =>  ~A" (eq (gvar-kind gvar) :const)
                       (gvar-name gvar) (type-string (gvar-type gvar)) (shown-symbol (gvar-sym gvar)))))
             (work (entries)
               ;; the functions and constants of trait implementations
               (dolist (entry entries)
                 (destructuring-bind (impl kind &rest data) entry
                   (let ((*type-env* (work-env impl kind data))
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
                                    (note "~A  =>  a method of #'~A" (fsig-string sig)
                                          (shown-symbol (fsig-sym sig)))
                                    (note "~A  =>  #'~A" (fsig-string sig)
                                          (shown-symbol (fsig-sym sig))))))))))))))
      (do-items (item items)
        (let ((plist (cdr item)))
          (case (car item)
            ((:struct :enum)
             (let ((adt (info item :adt)))
               (cond
                 ((adt-params adt)
                  ;; nothing to define: there is a struct for each `Pair<i32>` in use
                  (when *emit-registration*
                    (setf types (append types (list (adt-registration adt)))))
                  (note "~(~A~) ~A<~{~A~^, ~}>  =>  a Lisp ~:[type~;struct~] for each ~
                         ~:*~:[enum~;struct~] made from it, such as ~A<~{~A~^*~}>"
                        (adt-kind adt) (getf plist :name)
                        (params-shown adt)
                        (eq (adt-kind adt) :struct) (adt-sym adt)
                        (loop with consts = (adt-const-types (adt-sym adt))
                              repeat (length (adt-params adt))
                              collect (case (pop consts)
                                        ((nil) "I32")
                                        (:bool "TRUE")
                                        (:char "'a'")
                                        (t "4")))))
                 (t
                  (setf types (append types
                                      (group (adt-sym adt)
                                             (append (when *emit-registration*
                                                       (list (adt-registration adt)))
                                                     (gen-adt adt)))))
                  (note "~(~A~) ~A  =>  ~A" (string (adt-kind adt)) (getf plist :name)
                        (shown-symbol (adt-sym adt)))))))
            (:fn (let ((sig (gethash (getf plist :name) (crate-fns *crate*))))
                   (if (gfn-p sig)
                       (note-generic sig)
                       (fn item sig))))
            (:impl
             (if (info item :impl)
                 (let ((impl (info item :impl)))
                   (if (timpl-params impl)
                       (note "~A  =>  an impl for each type it is used with" (impl-heading impl))
                       (work (info item :work))))
                 (dolist (member (getf plist :items))
                   (let ((*item-in-hand* member))
                     (ecase (car member)
                       (:fn (let ((sig (info member :sig)))
                              (if (gfn-p sig)
                                  (note-generic sig)
                                  (fn member sig))))
                       (:const (let ((gvar (info member :gvar)))
                                 (if (gvar-template gvar)
                                     (note "const ~A: ~A  =>  a constant for each set of types it is used with"
                                           (gvar-name gvar) (type-string (gvar-type gvar)))
                                     (global gvar)))))))))
            (:trait
             (let* ((trait (info item :trait))
                    (generics (loop for tm in (trait-methods-in-order trait)
                                    when (tmethod-sym tm)
                                      collect (cons (tmethod-sym tm)
                                                    (gen-trait-function trait tm)))))
               ;; the generic functions come before any method on them
               (loop for (sym . forms) in generics
                     do (setf types (append types (group sym forms))))
               (note "trait ~A~@[  =>  ~{#'~A~^, ~}~]" (getf plist :name)
                     (mapcar (lambda (generic) (shown-symbol (car generic))) generics))
               (loop for tm in (trait-methods-in-order trait)
                     when (tmethod-default tm)
                       do (setf functions
                                (append functions (group (tmethod-sym tm) (gen-default-method tm)))))
               (work (info item :work))))
            ((:const :static) (global (gethash (getf plist :name) (crate-globals *crate*))))
            (:type-alias (note "~A" (alias-string (getf plist :name))))
            (:extern-lisp
             (dolist (f (getf plist :fns))
               (let ((sig (gethash (getf (cdr f) :name) (crate-fns *crate*))))
                 (note "extern \"Lisp\" ~A  =>  #'~A" (fsig-string sig)
                       (shown-symbol (fsig-sym sig)))))))))
      ;; what was made from templates for the types this code uses
      (dolist (entry instances)
        (with-instance-context (entry)
          (ecase (first entry)
            (:fn (destructuring-bind (item sig gfn types &rest more) (rest entry)
                   (declare (ignore more))
                   (let ((*type-env* (fsig-env sig))
                         (*self-type* (fsig-self-type sig))
                         (told (hash-registration sig gfn types)))
                     ;; (with what tells the runtime of it, if anything does)
                     (fn item sig (and told (list told))))))
            (:const (let* ((gvar (second entry))
                           (*type-env* (third (gvar-home gvar)))
                           (*self-type* (gvar-self-type gvar)))
                      (global gvar)))
            (:impl (work (timpl-work (second entry))))
            (:impl-fn (work (list (fourth entry))))
            ;; (the generic functions come before any method on them)
            (:object
             (let ((made (second entry)))
               (loop for (sym . forms) in (gen-object-functions made)
                     do (setf types (append types (group sym forms))))
               (loop for (sym . forms) in (gen-object-defaults made)
                     do (setf functions (append functions (group sym forms))))
               (note "~A  =>  ~{#'~A~^, ~}" (object-functions-string made)
                     (mapcar (lambda (entry) (shown-symbol (cdr entry)))
                             (object-functions-names made)))))
            (:object-type
             (loop for (sym . forms) in (gen-object-type (second entry))
                   do (setf functions (append functions (group sym forms)))))))))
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
        (multiple-value-bind (instance-forms instance-groups instance-summaries)
            (instance-type-forms)
          (values (append instance-forms
                          types
                          (order-globals early)
                          (when late
                            `((declaim (special ,@(mapcar (lambda (e) (gvar-sym (first e))) late)))))
                          functions
                          (order-globals late))
                  (append instance-groups (reverse groups))
                  (append instance-summaries (reverse summaries))))))))

(defun instance-type-forms ()
  "The forms defining the structs and enums made from generic definitions,
`Pair<i32>` and its like, that this compilation is the one to define. A
struct comes after the structs its fields are declared to hold.
=> (values forms groups summaries), as GENERATE-ITEMS has them."
  (let ((done '()) (forms '()) (groups '()) (summaries '()))
    (labels ((visit (adt)
               (unless (member adt done)
                 (push adt done)
                 (dolist (field (append (adt-fields adt)
                                        (loop for v in (adt-variants adt) append (variant-fields v))))
                   (dolist (inner (adts-in (field-type field)))
                     (when (member inner *new-adts*) (visit inner))))
                 (let* ((home (if (get (adt-sym adt) 'library-type)
                                  *std-crate*
                                  (second (get (first (adt-instance-of adt)) 'generic-definition))))
                        (own (append (when *emit-registration* (list (adt-registration adt)))
                                     (let ((*crate* (or home *crate*)))
                                       (gen-adt adt)))))
                   (setf forms (append forms own))
                   (push (cons (adt-sym adt) own) groups)
                   ;; (the standard library's own, PhantomData<T>, go unannounced)
                   (unless (eq home *std-crate*)
                     (push (format nil "~(~A~) ~A  =>  ~S" (adt-kind adt)
                                   (type-string (adt-type adt)) (adt-sym adt))
                           summaries)))))
             (adts-in (ty)
               (let ((ty (prune ty)))
                 (unless (atom ty)
                   (append (and (eq (car ty) :adt) (cddr ty) (concrete-type-p ty)
                                (let ((adt (adt-of ty))) (and adt (list adt))))
                           (loop for part in (type-parts ty) append (adts-in part)))))))
      ;; (defining one may be what makes the next)
      (loop for todo = (set-difference *new-adts* done)
            while todo
            do (mapc #'visit (reverse todo))))
    (values forms (reverse groups) (reverse summaries))))

(defun generate-body (stmts tail new-vars)
  "The forms for statements typed at the prompt. What the last of them made
on the way to its value, and gave to no variable, is dropped once it has that
value: the line is a statement."
  (with-codegen-state
    (let ((forms (in-frame (call-with-temps (lambda () (gen-body stmts tail t))))))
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
  drop                                  ; how its value is dropped once it has been shown, if it
                                        ; was made for the line and is in no variable: see DROP-AS
  new-vars                              ; variables the body adds to the prompt
  moves                                 ; what the body moves out of the prompt's variables
  public                                ; the symbols that its modules' packages export
  tests                                 ; the names of the #[test] functions among them
  late                                  ; what Lisp calls by one name whatever the types: *LATE-NAMES*
  tree                                  ; what the source was read into, as it is now that it
                                        ; is compiled: items, statements, the last expression
  warnings
  undo)                                 ; puts the crate's tables back as they were before it,
                                        ; until its definitions are all made: see INSTALL-DEFINITIONS

(defun file-there-p (path)
  "Is there a file at PATH? (A directory is not one.)"
  (let ((found (probe-file path)))
    (and found (or (pathname-name found) (pathname-type found)) t)))

(defun folder-of (file)
  "The folder that FILE, a pathname, is in."
  (make-pathname :name nil :type nil :version nil :defaults file))

(defun folder-inside (folder name)
  "The folder NAME in FOLDER."
  (make-pathname :directory (append (or (pathname-directory folder) (list :relative)) (list name))
                 :defaults folder))

(defun file-folder ()
  "The folder of the file that is being read, which a path that is written in
it is from. (Of what is typed at the prompt, the folder that Lisp is in.)"
  (cond (*file-folder*)
        (*source-file* (folder-of (pathname *source-file*)))
        (t (make-pathname))))

(defun path-from (folder path &optional as-folder)
  "The file, or the folder, that the string PATH names, from FOLDER."
  (merge-pathnames (sb-ext:parse-native-namestring path nil *default-pathname-defaults*
                                                   :as-directory as-folder)
                   folder nil))

;;; Where the files of modules are. A file that is found by the name of its
;;; module, `a.rs` of `mod a;`, has those of the modules that it declares in
;;; the folder `a` beside it. One that is a `mod.rs`, the file of the program
;;; and one that `#[path]` leads to have them beside it. A HOME is either: see
;;; *MODULE-HOME*. A module that is written out, `mod b { .. }`, adds a folder.

(defun module-home ()
  "Where the files of the modules declared where the parser is are looked for."
  (or *module-home* (list (file-folder))))

(defun home-folder (home)
  (if (cdr home) (folder-inside (car home) (cdr home)) (car home)))

(defun home-inside (home name path)
  "The home of the modules in `mod NAME { .. }`, which is where HOME is that of
its own. PATH is what a #[path] on it says, if one is: the folder itself."
  (list (if path (path-from (car home) path t) (folder-inside (home-folder home) name))))

(defun module-file-paths (name home)
  "Where the file of the module NAME is looked for, as rustc looks, if HOME is
where it is declared: two paths, `a/b.rs` and `a/b/mod.rs` for `a::b`."
  (let ((folder (home-folder home)))
    (values (make-pathname :name name :type "rs" :version nil :defaults folder)
            (make-pathname :name "mod" :type "rs" :version nil
                           :defaults (folder-inside folder name)))))

(defun module-file (name home path)
  "The file of the module NAME that is declared at HOME, `mod NAME;`, with PATH
what a #[path] on it says or NIL: that file, and the home of the modules that
it declares. NIL if there is none, or if there are two."
  (if path
      (let ((file (path-from (if (cdr home) (car home) (home-folder home)) path)))
        (and (file-there-p file) (values file (list (folder-of file)))))
      (multiple-value-bind (beside inside) (module-file-paths name home)
        (let ((beside-p (file-there-p beside)) (inside-p (file-there-p inside)))
          (cond ((eq (and beside-p t) (and inside-p t)) nil)
                (beside-p (values beside (cons (folder-of beside) name)))
                (t (values inside (list (folder-of inside)))))))))

(defun no-module-file-error (item home path)
  "Say why MODULE-FILE found none for ITEM, `mod name;`."
  (let ((name (getf (cdr item) :name)))
    (if path
        (module-file-error item nil '() "couldn't find file `~A`"
                           (sb-ext:native-namestring (path-from (car home) path)))
        (multiple-value-bind (beside inside) (module-file-paths name home)
          (let ((beside-name (sb-ext:native-namestring beside))
                (inside-name (sb-ext:native-namestring inside)))
            (if (file-there-p beside)
                (module-file-error
                 item "E0761" '("help: delete or rename one of them to remove the ambiguity")
                 "file for module `~A` found at both ~S and ~S" name beside-name inside-name)
                (module-file-error
                 item "E0583"
                 (list (format nil "help: to create the module `~A`, create file ~S or ~S"
                               name beside-name inside-name)
                       (format nil "if there is a `mod ~A` elsewhere in the crate already, ~
                                    import it with `use crate::...` instead"
                               name))
                 "file not found for module `~A`" name)))))))

(defparameter *not-utf-8-words* "couldn't read `~A`: stream did not contain valid UTF-8"
  "What rustc says of a file that is not UTF-8, which is named in it.")

(define-condition not-utf-8 (error)
  ((path :initarg :path :reader not-utf-8-path))
  (:report (lambda (c stream)
             (format stream "~?" *not-utf-8-words* (list (not-utf-8-path c)))))
  (:documentation "A file that was to be read as Rust is not UTF-8, and so is
no Rust: PATH is the file, as whoever asked for it named it."))

(defun module-file-error (item code notes fmt &rest args)
  "Something is wrong with the file of the module that ITEM, `mod name;`,
declares: an error that the compiler goes on after."
  (let ((loc (node-loc item)))
    (keep-move-errors (list (loc-error loc (apply #'format nil fmt args)
                                           :code code :notes (mapcar #'list notes))))))

(defun look-ahead-in-module-file (names home said)
  "NAMES name a module, the outermost first, that is declared further on to be
in a file of its own: at HOME, and with a #[path] on it that says SAID, if one
is. Before anything is read as a program, find the macros in that file that
are the crate's, and in the files of the modules that it declares in turn: see
NOTE-EXPORTED-MACROS. Nothing is said here of a file that is not there, or
cannot be read: that is said when the module is read, and so is what is wrong
with the macros that are found (see *FILES-AHEAD*)."
  (when (and *source-file* (listp *files-ahead*))
    (multiple-value-bind (file home) (module-file (car (last names)) home said)
      (when file
        (let* ((shown (sb-ext:native-namestring file))
               (true (ignore-errors (truename file)))
               (text (and true
                          (not (assoc true *files-ahead* :test #'equal))
                          (not (equal true (ignore-errors (truename *source-file*))))
                          (ignore-errors (read-file file)))))
          (when text
            (with-source ((list text shown 0))
              (let ((entry (list true text nil))
                    (*file-folder* (folder-of file))
                    (*module-home* home)
                    (*move-errors* (list nil)))
                (handler-case
                    (call-with-tokens text
                      (lambda ()
                        (setf (third entry) *toks*)
                        (push entry *files-ahead*)
                        (note-exported-macros names)
                        (setf (cdddr entry) (car *move-errors*))))
                  ;; (then it is read as if nobody had looked)
                  (rust-compile-error ()
                    (setf *files-ahead* (remove entry *files-ahead*))))))))))))

(defvar *module-file-stack* nil
  "The files of modules that are being read, and those that are included, the
innermost first, and after them the file of the program: each (truename . the
name it is shown by).")

(defun files-being-read ()
  "*MODULE-FILE-STACK*, with the program's file in it."
  (or *module-file-stack*
      (and *source-file*
           (list (cons (ignore-errors (truename *source-file*))
                       (sb-ext:native-namestring *source-file*))))))

(defun note-module-file (shown)
  "The file that is shown as SHOWN is one of those that the program is in."
  (unless (member shown *module-files* :test #'equal)
    (setf *module-files* (append *module-files* (list shown)))))

(defun read-module-file-here (item)
  "ITEM is `mod name;`, which the parser has just read, in the modules that
*MODULE-NAMES* names (its own name the first of them). Give it the items of
its file, read now as part of what is being read, in turn with what is around
the declaration; and the text of that file as its :SOURCE, for what is said
of those items."
  (let ((said (attr-named (getf (cdr item) :attrs) "path")))
    (cond ((and said (null (second said)))
           (setf (getf (cdr item) :file) nil)
           (module-file-error item nil '() "malformed `path` attribute input"))
          ;; (FLATTEN-MODULES says what is wrong with that)
          ((not (or *source-file* *file-folder*)))
          (t
           (setf (getf (cdr item) :file) nil)
           (let ((home (module-home)))
             (multiple-value-bind (file inner) (module-file (getf (cdr item) :name) home
                                                            (second said))
               (if file
                   (read-module-file item file inner)
                   (no-module-file-error item home (second said)))))))))

(defun read-module-file (item file home)
  "READ-MODULE-FILE-HERE, for ITEM, whose file is FILE. HOME is where those of
the modules are that it declares."
  (let* ((stack (files-being-read))
         (shown (sb-ext:native-namestring file))
         (true (truename file))
         (around (member true stack :key #'car :test #'equal)))
    (if around
        ;; the files from that one in to this, and that one again
        (module-file-error item nil '() "circular modules: ~{~A~^ -> ~}"
                           (append (reverse (mapcar #'cdr (ldiff stack (cdr around))))
                                   (list shown)))
        (let* ((ahead (and (listp *files-ahead*) (assoc true *files-ahead* :test #'equal)))
               (text (cond (ahead (second ahead))
                           ;; (a file that is not UTF-8 is a module with
                           ;; nothing in it, of which that has been said)
                           (t (handler-case (read-file file)
                                (not-utf-8 ()
                                  (module-file-error item nil '() *not-utf-8-words* shown)
                                  ""))))))
          ;; what was found wrong with its macros, looking ahead
          (when (cdddr ahead)
            (keep-move-errors (shiftf (cdddr ahead) nil)))
          (note-module-file shown)
          (with-source ((list text shown 0))
            ;; (the modules that this one declares are read as it is)
            (let* ((*module-file-stack* (cons (cons true shown) stack))
                   (*file-folder* (folder-of file))
                   (*module-home* home)
                   (*included-at* nil)
                   (items (parse-program text)))
              (setf (getf (cdr item) :items) items)
              ;; (after the rest: an item starts with its name)
              (nconc item (list :source (list text shown 0)))))))))

;;; ------------------------------------------------------------------
;;; What a file includes: `include!`, `include_str!` and `include_bytes!`

(defun text-of-file (path at)
  "The text of the file that the string PATH names, all that it holds, for
`include_str!` at the token AT. Or what stands in its place, if it cannot be
read, which is said."
  (let* ((file (path-from (file-folder) path))
         (shown (sb-ext:native-namestring file)))
    (handler-case (if (file-there-p file)
                      (file-characters file)
                      (no-such-file shown at))
      (not-utf-8 () (failed-expansion at "`~A` wasn't a utf-8 file" shown)))))

(defun bytes-of-file (path at)
  "TEXT-OF-FILE, of `include_bytes!`: a vector of the bytes."
  (let ((file (path-from (file-folder) path)))
    (if (file-there-p file)
        (with-open-file (in file :element-type '(unsigned-byte 8))
          (let ((bytes (make-array (file-length in))))
            (read-sequence bytes in)
            bytes))
        (no-such-file (sb-ext:native-namestring file) at))))

(defun no-such-file (shown at)
  (failed-expansion at "couldn't read `~A`: No such file or directory (os error 2)" shown))

(defun file-begins-with-item-p (path)
  "Is an item what comes first in the file that the string PATH names?"
  (let ((file (path-from (file-folder) path)))
    (and (file-there-p file)
         (handler-case (call-with-tokens (read-file file)
                         (lambda () (or (attribute-start-p) (item-start-p))))
           ((or not-utf-8 rust-compile-error) () nil)))))

(defun call-with-included-file (path at reader)
  "What READER makes of the text of the file that PATH names, for `include!` at
the token AT: NIL if that is wrong, or is not there to be read, which is said."
  (let* ((file (path-from (file-folder) path))
         (shown (sb-ext:native-namestring file))
         (true (ignore-errors (truename file)))
         (stack (files-being-read)))
    (flet ((wrong (fmt &rest args)
             (apply #'failed-expansion at fmt args)
             nil))
      (cond
        ((not (file-there-p file)) (wrong "couldn't find file `~A`" shown))
        ((member true stack :key #'car :test #'equal)
         (wrong "recursion limit reached while expanding `include!`"))
        (t
         (let ((text (handler-case (read-file file)
                       (not-utf-8 () (wrong *not-utf-8-words* shown)))))
           (when text
             (note-module-file shown)
             (with-source ((list text shown 0))
               (let ((*module-file-stack* (cons (cons true shown) stack))
                     (*file-folder* (folder-of file))
                     (*module-home* (list (folder-of file))))
                 (handler-case (funcall reader text)
                   (rust-compile-error (e)
                     (keep-expansion-error e)
                     nil)))))))))))

;;; ------------------------------------------------------------------
;;; When it is the compiler that goes wrong
;;;
;;; What is wrong with a program is a RUST-COMPILE-ERROR, which the compiler
;;; signals in rustc's words. Anything else that comes out of the compiler is
;;; a mistake of its own: a Lisp error that nothing in it was ready for, or a
;;; walk that never ends and takes all the stack there is. Whoever compiled
;;; the program is told so, as rustc tells of its own mistakes, and is told
;;; which item of the program the compiler was at work on.

(define-condition internal-compiler-error (rust-compile-error)
  ((cause :initarg :cause :initform nil :reader internal-error-cause)) ; what Lisp signalled
  (:documentation "The compiler went wrong, whether or not the program is."))

(defun item-words (item)
  "ITEM, an item of a program, in the few words that a person finds it by."
  (or (ignore-errors
       (let* ((plist (cdr item))
              (name (shown-name (getf plist :name)))
              (home (item-home item)))
         (ecase (car item)
           (:fn (format nil "the function `~A`~@[ of ~A~]" name (and home (item-words home))))
           (:struct (format nil "the struct `~A`" name))
           (:enum (format nil "the enum `~A`" name))
           (:trait (format nil "the trait `~A`" name))
           (:const (format nil "the constant `~A`" name))
           (:static (format nil "the static `~A`" name))
           (:type-alias (format nil "the type `~A`" name))
           (:mod (format nil "the module `~A`" name))
           (:impl (format nil "`impl ~@[~A for ~]~A`"
                          (and (getf plist :trait) (type-syntax-string (getf plist :trait)))
                          (type-syntax-string (getf plist :type))))
           (:use "a `use` declaration")
           (:extern-lisp "an `extern \"Lisp\"` block"))))
      "an item of the program"))

(defun fault-words (cause)
  "What went wrong in the compiler, on one line: CAUSE is what Lisp signalled."
  (typecase cause
    (sb-kernel::heap-exhausted-error "the compiler ran out of memory")
    (storage-condition "the compiler ran out of stack")
    (t (let ((text (handler-case
                       ;; (what was signalled may hold one of the compiler's own
                       ;; tables, and those lead to one another without end: a
                       ;; trait to its impls, an impl to its types. Printed whole,
                       ;; that is the stack or the heap gone)
                       (let ((*print-level* 3) (*print-length* 6) (*print-circle* nil)
                             (*print-pretty* nil) (*print-lines* nil))
                         (princ-to-string cause))
                     (serious-condition ()
                       (format nil "~A (and Lisp could not print what it says)"
                               (type-of cause))))))
         ;; (Lisp breaks its lines, and indents them, for a page of its own)
         (with-output-to-string (line)
           (let ((gap nil))
             (loop for c across (string-trim '(#\Space #\Tab #\Newline) text)
                   do (cond ((member c '(#\Space #\Tab #\Newline)) (setf gap t))
                            (t (when gap (write-char #\Space line))
                               (setf gap nil)
                               (write-char c line))))))))))

(defun internal-error (cause what)
  "The INTERNAL-COMPILER-ERROR for CAUSE, which Lisp signalled while the
compiler was at work on WHAT: an item of the program, or a string that says
what was being done, or NIL. It is made where *SOURCE-TEXT* and its like say
which text that item is written in, and is said to be where the item is."
  (let* ((item (and (consp what) what))
         (loc (and item (node-loc item)))
         (line (car loc)))
    (make-condition 'internal-compiler-error
                    :cause cause
                    :message (format nil "internal compiler error: ~A" (fault-words cause))
                    :line (and line (+ line *line-offset*)) :col (cdr loc)
                    :source *source-name* :excerpt (source-line line)
                    :notes (append
                            (cond (item (list (list (format nil "this happened as ~A was compiled"
                                                            (item-words item)))))
                                  ((stringp what) (list (list (format nil "this happened as ~A" what)))))
                            '(("the mistake is the compiler's, whether or not the program has one"))))))

(defun call-as-the-compiler (thunk &optional (the-compilers-p (constantly t)))
  "Call THUNK, which is the compiler at work. What comes out of it that is
neither something wrong with the program nor a panic is the compiler's own
mistake, and is signalled as an INTERNAL-COMPILER-ERROR: from where it
happened if it is a Lisp error, so that a debugger still has it all to show;
and from here if the compiler ran out of stack or of memory, when there is
no room left to say anything there. Where THUNK does more than compile,
THE-COMPILERS-P says of a condition whether the compiler was at work when
it was signalled: it is called there and then."
  (destructuring-bind (cause what source)
      (block exhausted
        (handler-bind
            ((storage-condition
               (lambda (c)
                 (when (funcall the-compilers-p c)
                   (return-from exhausted
                     (list c *item-in-hand* (list *source-text* *source-name* *line-offset*))))))
             (error
               (lambda (c)
                 (unless (typep c '(or rust-compile-error rust-panic))
                   (when (funcall the-compilers-p c)
                     (error (internal-error c *item-in-hand*)))))))
          (return-from call-as-the-compiler (funcall thunk))))
    (settle-stack)
    (with-source (source)
      (error (internal-error cause what)))))

(defmacro as-the-compiler (&body body)
  "Run BODY, which is the compiler at work: see CALL-AS-THE-COMPILER."
  `(call-as-the-compiler (lambda () ,@body)))

;;; One thread at a time compiles into a crate. What a crate knows is in
;;; tables that the compiler writes in as it goes, and puts back if it comes
;;; to nothing; and what was compiled is not kept for good until its
;;; definitions are made. So a thread has the crate to itself from when it
;;; begins to compile until those are made: another thread that would compile
;;; into the same crate waits, and one that compiles into another crate does
;;; not. Running what was compiled is no part of it: a loop that runs in one
;;; thread does not keep another from defining its functions again.

(defmacro with-crate-locked ((crate) &body body)
  "Run BODY with CRATE this thread's alone to compile into, and to make
definitions in. The thread that has it may ask again, as it does when what
it compiles has more compiled: a macro written in Lisp, or the value of a
static, that calls RUST:EVAL."
  `(sb-thread:with-recursive-lock ((crate-lock ,crate))
     ,@body))

(sb-ext:defglobal **definitions-kept** (list 0)
  "How many compilations have declared something so far, in any crate, in a list:
what is known of what a path means holds for as long as that is the same.")
(declaim (type (cons sb-ext:word) **definitions-kept**))

(defun compile-source (source &rest keys &key repl (keep t) declare-only wanted ask)
  "Parse, check and generate code for SOURCE in the crate of *CRATE-PACKAGE*.
Nothing is evaluated. If compilation fails, or KEEP is false, the crate's
tables are left exactly as they were. With DECLARE-ONLY, stop once the
crate knows the items' names, types and signatures; returns NIL then.

WANTED is a function that gives the type that the expression SOURCE ends with
is to be of: see CHECK-REPL. With ASK, a function, SOURCE is not read as Rust:
it is only what is shown of where something is wrong. ASK is called where
statements would be checked, and what it has made of something generic is
compiled."
  (declare (ignore repl keep declare-only wanted ask))
  (with-crate-locked ((crate-for *crate-package*))
    (apply #'compile-source-1 source keys)))

(defun compile-source-1 (source &key repl (keep t) declare-only wanted ask)
  "COMPILE-SOURCE, by the thread that has the crate."
  (let* ((*crate* (crate-for *crate-package*))
         (*node-types* (make-hash-table :test 'eq))
         (*node-info* (make-hash-table :test 'eq))
         (*warnings* '())
         (*undo-log* '())
         (*source-text* source)
         (*pending* '())
         ;; (those that are made outside of a function's body: nobody settles
         ;; them, and they would be kept for good)
         (*tvs* '())
         (*drop-memo* (make-hash-table :test 'equal))
         (*new-adts* '())
         (*move-errors* (list nil))
         (*tainted* nil)
         (*dropped* nil)
         (*module* nil)
         (*block-uses* nil)
         (*item-in-hand* nil)
         (*compiled-tests* '())
         (*late-names* '())
         (*module-files* '())
         (*scheduled* (and *emit-registration* (scheduled-table)))
         ;; the macros that were defined for the crate before now; and after
         ;; this, if it is kept, those that are defined in here too
         (*macro-scope* (crate-macros *crate*))
         (*macro-exports* (crate-macro-exports *crate*))
         (*macros-by-glob* (crate-macros-by-glob *crate*))
         (*macros-handed-on* (crate-macros-handed-on *crate*))
         (*recursion-limit* (crate-recursion-limit *crate*))
         (*macros-defined* '())
         (*names-used* '())
         (*macro-items* '())
         (*crate-names* '())
         (*macros-ahead* '())
         (*modules-in-doubt* '())
         (*files-ahead* '())
         (loose (loop for var being the hash-values of (crate-repl-vars *crate*)
                      append (type-vars-in (var-type var))))
         (*left-out-from-within* nil)
         (kept nil))
    (unwind-protect
         (as-the-compiler
           (multiple-value-bind (items stmts tail)
               (handler-case (let ((*item-in-hand* "the program was read"))
                               (cond (ask (values '() '() nil))
                                     (repl (parse-repl-input source))
                                     (t (parse-program source))))
                 (rust-compile-error (e)
                   ;; what the program could not be read past is said with
                   ;; what was found wrong with its macros before that
                   (let ((found (remove-if-not #'found-reading (car *move-errors*))))
                     (when (or (null found) (compile-error-incomplete-p e))
                       (error e))
                     (setf (car *move-errors*) found)
                     (keep-move-errors (list e))
                     (report-move-errors))))
             ;; (a call that matched no rule of its macro: rustc stops here,
             ;; and says only what is wrong with the macros and their calls)
             (let ((found (car *move-errors*)))
               (when (find :stop found :key #'found-reading)
                 (setf (car *move-errors*) (remove-if-not #'found-reading found))
                 (report-move-errors)))
             ;; (a lifetime that had to be written and was not: rustc says so
             ;; before it looks at anything else. What reading the program found
             ;; wrong with a #[test] is said with that, or else with what is
             ;; found from here on.)
             (let ((unwritten (written-lifetime-errors (list items stmts tail))))
               (when unwritten
                 (keep-move-errors unwritten)
                 (report-move-errors)))
             (handler-case
                 (let ((*checking* t))
                   (compile-parsed items stmts tail declare-only wanted ask))
               (rust-compile-error (e)
                 ;; what stopped the compiler is said with what was found wrong
                 ;; before it (unless it is only wrong because of that)
                 (let ((found (car *move-errors*)))
                   (cond ((null found) (error e)) ; nothing was: or this is all of it, already
                         ((consequence-p e) (report-move-errors))
                         (t (keep-move-errors (list e))
                            (report-move-errors)))))
               (:no-error (result)
                 (setf kept keep)
                 (when keep
                   (loop for (sym . entries) in (reverse *late-names*)
                         do (setf (gethash sym (crate-late *crate*)) entries)))
                 (when (and keep (or items stmts)) (sb-ext:atomic-incf (car **definitions-kept**)))
                 (when result
                   (setf (c-tree result) (append items stmts (and tail (list tail)))))
                 ;; the macros that it defined for all that comes after it
                 (when result
                   (setf (c-summaries result)
                         (append (loop for macro in (reverse (ldiff *macro-scope* (crate-macros *crate*)))
                                       ;; (another crate's was brought in, and not defined)
                                       when (eq (rmacro-crate macro) *crate*)
                                         collect (format nil "macro_rules! ~A" (rmacro-name macro)))
                                 (c-summaries result))))
                 (when keep
                   ;; What is kept here is kept for good once the definitions
                   ;; are made, which is not yet: until then the compilation
                   ;; knows how to put all of it back.
                   (when result
                     (let ((crate *crate*)
                           (log *undo-log*)
                           (macros (crate-macros *crate*))
                           (exports (crate-macro-exports *crate*))
                           (by-glob (crate-macros-by-glob *crate*))
                           (handed-on (crate-macros-handed-on *crate*))
                           (limit (crate-recursion-limit *crate*)))
                       (setf (c-undo result)
                             (lambda ()
                               (mapc #'funcall log)
                               (dolist (tv loose) (setf (tv-ref tv) nil))
                               (setf (crate-macros crate) macros
                                     (crate-macro-exports crate) exports
                                     (crate-macros-by-glob crate) by-glob
                                     (crate-macros-handed-on crate) handed-on
                                     (crate-recursion-limit crate) limit)
                               (sync-exports-in-sight crate)))))
                   (sync-exports-in-sight *crate*)
                   (setf (crate-macros *crate*) (latest-macros *macro-scope*)
                         (crate-macro-exports *crate*) (latest-macros *macro-exports*)
                         (crate-macros-by-glob *crate*) (latest-macros *macros-by-glob*)
                         (crate-macros-handed-on *crate*) (latest-macros *macros-handed-on*)
                         (crate-recursion-limit *crate*) *recursion-limit*))
                 result))))
      (unless kept
        (mapc #'funcall *undo-log*)
        (dolist (tv loose) (setf (tv-ref tv) nil))))))

(defun compile-parsed (items stmts tail declare-only wanted ask)
  "COMPILE-SOURCE, for what the source was parsed into."
  (let ((items (declare-items items)))
    (when declare-only
      ;; nothing is compiled: so nothing was made from a template, either
      (mapc #'forget-instance *pending*)
      (mapc #'forget-adt-instance *new-adts*)
      (report-move-errors)
      (return-from compile-parsed nil))
    (do-items (item items) (check-item-as-written item))
    (do-items (item items) (check-item item))
    (multiple-value-bind (type new-vars moves)
        (cond (ask (funcall ask) (values nil nil nil))
              ((or stmts tail)
               (let ((*item-in-hand* "the statements were compiled"))
                 (if wanted
                     (funcall wanted (lambda (type) (check-repl stmts tail type)))
                     (check-repl stmts tail))))
              (t (values nil nil nil)))
      (let ((instances (check-pending)))
        (report-move-errors)
        ;; (nothing was said of something, and nothing else was said)
        (when *dropped* (error *dropped*))
        (multiple-value-bind (forms groups summaries) (generate-items items instances)
          (let ((body (and (or stmts tail)
                           (let ((*item-in-hand* "the statements were compiled"))
                             (generate-body stmts tail new-vars)))))
            ;; writing the Lisp may be the first to ask for a `Pair<i32>`,
            ;; and with it for the impls a template gives that
            (loop while *pending*
                  do (let ((instances (check-pending)))
                       (report-move-errors)
                       (multiple-value-bind (more-forms more-groups more-summaries)
                           (generate-items '() instances)
                         (setf forms (append forms more-forms)
                               groups (append groups more-groups)
                               summaries (append summaries more-summaries)))))
            (make-compilation
             :definitions forms :groups groups :summaries summaries
             :body body
             :type type
             :drop (and body tail (temporary-p tail)
                        (drop-descriptor (ty-of tail)))
             :new-vars new-vars :moves moves
             :public (public-symbols-in-sight)
             :tests (reverse *compiled-tests*)
             :late *late-names*
             :warnings (reverse *warnings*))))))))

;;; ------------------------------------------------------------------
;;; Evaluating what was generated

(defvar *warning-output* nil
  "Where compiler warnings go; *ERROR-OUTPUT* when NIL.")

(defun struct-redefinition-p (condition)
  "Is CONDITION what SBCL signals when a DEFSTRUCT would give a structure
class another shape? It offers to go on with the new definition, and that
is its CONTINUE restart. (It has a second, to go on as if nothing had
changed, only where its collector could read the old values as it reads the
new ones: so that one is not what it is known by.)"
  (and (typep condition 'simple-error)
       (find-restart 'continue condition)
       (let ((arguments (simple-condition-format-arguments condition)))
         (and (consp arguments)
              (eq (first arguments) 'structure-object)
              (consp (rest arguments))
              (symbolp (second arguments))
              (typep (find-class (second arguments) nil) 'structure-class)))))

(defparameter *checked-policy*
  '(optimize (debug 2) (safety 1) (speed 1) (sb-c::preserve-single-use-debug-variables 0))
  "How Lisp is asked to compile a build that checks for overflow. (debug 2)
keeps each frame's arguments and variables for the debugger, and lets a frame
be returned from or started again. Left to itself it also keeps every
variable that is used once, which SBCL otherwise puts where it is used; and
the code that is written here is full of those, in what an index or an
arithmetic operator is compiled to. SBCL's compiler then keeps track of how
each is related to every other: a function with a few hundred indexed
assignments, the rounds of a cipher, took a minute to compile, and one twice
as long ran the compiler out of memory. So that one thing is turned off.
(It costs some speed where it need not have been: SBCL knows more of a value
that has a variable of its own, and two of the nine programs of bench/ run a
tenth to a sixth slower for it, as builds that check for overflow.)")

(defparameter *wrapping-policy* '(optimize (debug 0) (safety 1) (speed 2))
  "How Lisp is asked to compile a build in which overflow wraps.")

(defun call-with-lisp-compiler (thunk)
  "Call THUNK, which compiles generated code. SBCL's commentary on that code
is not the Rust programmer's business."
  (handler-bind ((sb-ext:compiler-note #'muffle-warning)
                 (style-warning #'muffle-warning)
                 (warning (lambda (w) (unless *debug-codegen* (muffle-warning w)))))
    (with-compilation-unit (:policy (if *overflow-checks* *checked-policy* *wrapping-policy*))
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
              forms))
    ;; (what had to be compiled again, and has been: see SETTLE-CALLERS)
    (when (get name 'stale)
      (setf (get name 'stale)
            (remove-if-not (lambda (entry) (member (car entry) (get name 'lisp-code) :test #'eq))
                           (get name 'stale))))))

(defun what-lisp-is-for (compilation)
  "A function that says of a form, one of the definitions of COMPILATION, what
the compiler is at work on while Lisp compiles it: a string, as *ITEM-IN-HAND*
has one."
  (let ((written-for (make-hash-table :test 'eq)))
    (loop for (name . forms) in (c-groups compilation)
          do (dolist (form forms) (setf (gethash form written-for) name)))
    (lambda (form)
      (format nil "Lisp compiled what was written~@[ for `~(~A~)`~]" (gethash form written-for)))))

(defun lisp-compiling-p (condition)
  "Was CONDITION signalled as Lisp compiled a definition, and not as the
definition was made? A constant's value is worked out when it is defined,
and what goes wrong in that is the program's."
  (or (boundp 'sb-c::*compilation*)
      (typep condition 'sb-int:compiled-program-error)))

(defun install-form (form what)
  "Evaluate FORM, a definition that the compiler wrote, or one that it wrote
before and kept. WHAT says what the compiler is at work on meanwhile, as
*ITEM-IN-HAND* does."
  (let ((*item-in-hand* what))
    (call-as-the-compiler
     (lambda ()
       (call-with-lisp-compiler
        (lambda ()
          ;; a struct whose fields changed: take the new definition
          (handler-bind ((error (lambda (e)
                                  (when (struct-redefinition-p e)
                                    (invoke-restart (find-restart 'continue e))))))
            (cl:eval form)))))
     #'lisp-compiling-p)))

(defun recorded-definitions (crate)
  "The Lisp names that the definitions of CRATE were made under, for which
their Lisp is kept: see RECORD-LISP-CODE."
  (let ((names '()))
    (dolist (package (remove-duplicates
                      (cons (crate-package crate)
                            (mapcar #'module-package (crate-modules crate)))))
      (when package
        (do-symbols (sym package)
          (when (and (eq (symbol-package sym) package) (get sym 'lisp-code))
            (push sym names)))))
    names))

(defun defines-function-p (form)
  (and (consp form) (member (car form) '(defun defmethod))))

(defun struct-forms (forms)
  (remove-if-not (lambda (form) (and (consp form) (eq (car form) 'defstruct))) forms))

(defun names-of-its-own (forms)
  "The symbols in FORMS that are neither Lisp's nor the compiler's: the names
that a definition gives to what it defines."
  (let ((names '())
        (ours (list* (find-package :cl) (find-package :keyword) nil *own-packages*)))
    (labels ((walk (tree)
               (cond ((consp tree) (walk (car tree)) (walk (cdr tree)))
                     ((and tree (symbolp tree) (not (member (symbol-package tree) ours)))
                      (pushnew tree names)))))
      (walk forms))
    names))

;;; A function tells its callers what it takes and what it gives: Lisp is
;;; told, in a DECLAIM, and compiles each call on trust. When a function is
;;; defined again and tells something else, what was compiled to call it as
;;; it was must not call it any more: it would be handed a string where it
;;; was promised a number, and would hand on something that is no Lisp object
;;; at all. The compiler cannot compile the callers again: it has the Lisp
;;; that it wrote for them, and not the Rust. So each of them is given a
;;; definition that says, in so many words, that it has to be compiled again;
;;; and gets its own back if the function it calls comes to tell what it told
;;; before.
;;;
;;; What is kept of this is the property STALE of the Lisp name of a
;;; definition: an entry (form . reasons) for each of its forms that has to
;;; be compiled again, a reason being (function . signature): what it was
;;; compiled to call, and what that told its callers then.

(defun signature-of (name forms)
  "What the definition FORMS of the function NAME tells its callers: a list
of its signature in Rust, as its documentation has it, and of its type in
Lisp. NIL if FORMS do not define NAME with DEFUN."
  (let ((definition (find-if (lambda (form)
                               (and (consp form) (eq (car form) 'defun) (eq (second form) name)))
                             forms)))
    (when definition
      (list (and (stringp (fourth definition)) (fourth definition))
            (loop for form in forms
                  when (and (consp form) (eq (car form) 'declaim)
                            (consp (second form)) (eq (car (second form)) 'ftype)
                            (member name (cddr (second form))))
                    return (second (second form)))))))

(defun rust-name-in (signature)
  "The name in SIGNATURE, which is one as a definition's documentation has
it: `Lead::cast` in \"fn Lead::cast(&self) -> i32\"."
  (let* ((start (if (uiop:string-prefix-p "fn " signature) 3 0))
         (depth 0)
         (end (loop for i from start below (length signature)
                    do (case (char signature i)
                         (#\< (incf depth))
                         (#\> (decf depth))
                         (#\( (when (zerop depth) (return i))))
                    finally (return (length signature)))))
    (subseq signature start end)))

(defun shown-definition (name form)
  "What the definition FORM, of the Lisp name NAME, is called for a person."
  (if (stringp (fourth form)) (fourth form) (format nil "~(~A~)" name)))

(defun stale-entry (name form)
  (assoc form (get name 'stale) :test #'eq))

(defun stale-words (entry)
  "Why the definition that ENTRY is of is not run, in plain words."
  (destructuring-bind (form . reasons) entry
    (format nil "`~A` was compiled to call ~{~A~^, and ~}: it has to be compiled again"
            (shown-definition (second form) form)
            (loop for (called . then) in (reverse reasons)
                  for now = (signature-of called (get called 'lisp-code))
                  collect (format nil "`~A`, which is `~A` now"
                                  (or (first then) (format nil "~(~A~)" called))
                                  (or (first now) (format nil "~(~A~)" called)))))))

(defun stale-call (entry)
  "What a function does whose definition has to be compiled again: it panics,
and does not come back, whatever a handler would have it do."
  (error 'rust-panic :message (stale-words entry)))

(defun stale-stub (entry)
  "The definition that stands in for the one ENTRY is of, until that is
compiled again."
  (destructuring-bind (definer name lambda-list &rest more) (car entry)
    `(,definer ,name ,lambda-list
       ,@(when (stringp (first more)) (list (first more)))
       (declare (ignorable ,@(loop for item in lambda-list
                                   unless (member item lambda-list-keywords)
                                     collect (if (consp item) (car item) item))))
       (stale-call ',entry))))

(defun function-calls (form names)
  "Those of NAMES, which are symbols, that the Lisp FORM calls or takes the
function of. FORM is read as Lisp's compiler reads it, so that a variable of
the same name is not taken for the function."
  (let ((found '()))
    (handler-case
        (sb-walker:walk-form
         form nil
         (lambda (subform context env)
           (declare (ignore env))
           (when (and (eq context :eval) (consp subform) (symbolp (car subform)))
             (let ((called (if (and (eq (car subform) 'function) (consp (cdr subform)))
                               (second subform)
                               (car subform))))
               (when (and called (symbolp called) (member called names))
                 (pushnew called found))))
           subform))
      ;; (what cannot be read that way is read as a list of names)
      (error ()
        (dolist (name names)
          (when (mentions-symbol-p name form) (pushnew name found)))))
    found))

(defun changed-signatures (compilation)
  "The functions that COMPILATION defines again and that tell their callers
something else than they did: an entry (name . signature-so-far) for each.
To be asked before its definitions are recorded."
  (loop for (name . forms) in (c-groups compilation)
        for was = (signature-of name (get name 'lisp-code))
        for now = (and was (signature-of name forms))
        when (and was now (not (equal was now)))
          collect (cons name was)))

(defun install-kept (name form)
  "Evaluate FORM, which is kept as part of the definition of NAME: or what
stands in for it while it has to be compiled again."
  (let ((entry (stale-entry name form)))
    (install-form (if entry (stale-stub entry) form) nil)))

(defun settle-callers (compilation changed)
  "The definitions of COMPILATION are made, and the functions of CHANGED,
entries as CHANGED-SIGNATURES gives them, tell their callers something else
from now on. What was compiled to call one of them as it was is given a
definition that says so; what was waiting for one of them to tell what it
told before has its own again. Returns the warnings there are to give."
  (let ((names (mapcar #'car changed))
        (fresh (c-definitions compilation))
        (warnings '()))
    (dolist (name (recorded-definitions (crate-for *crate-package*)))
      (dolist (form (get name 'lisp-code))
        (when (and (defines-function-p form) (not (member form fresh :test #'eq)))
          (let* ((entry (stale-entry name form))
                 (reasons (cdr entry))
                 (known (mapcar #'car reasons)))
            ;; a reason that there is no more
            (setf reasons
                  (remove-if (lambda (reason)
                               (and (member (car reason) names)
                                    (equal (cdr reason)
                                           (signature-of (car reason) (get (car reason) 'lisp-code)))))
                             reasons))
            ;; a reason that there was not
            (dolist (called (function-calls form (set-difference names known)))
              (let ((then (cdr (assoc called changed))))
                (push (cons called then) reasons)
                (push (format nil "warning: `~A` calls `~A` as it was: it has to be compiled again, ~
                                   and panics until it is"
                              (rust-name-in (shown-definition name form))
                              (rust-name-in (or (first then) (format nil "~(~A~)" called))))
                      warnings)))
            (cond ((and entry (null reasons))
                   (setf (get name 'stale) (remove entry (get name 'stale)))
                   (install-form form nil))
                  (entry
                   (setf (cdr entry) reasons))
                  (reasons
                   (let ((entry (cons form reasons)))
                     (push entry (get name 'stale))
                     (install-form (stale-stub entry) nil))))))))
    (sort warnings #'string<)))

(defun unmaker (form)
  "A function that undoes what FORM, which is about to be evaluated, defines:
it gives the name what it has now, or nothing if it has nothing. NIL if FORM
is not one that gives a name a function or a value."
  (when (and (consp form) (consp (cdr form)) (second form) (symbolp (second form)))
    (let ((name (second form)))
      (case (car form)
        ((defun defgeneric defmethod)
         (if (fboundp name)
             (let ((was (fdefinition name)))
               (lambda () (setf (fdefinition name) was)))
             (lambda () (when (fboundp name) (fmakunbound name)))))
        ((defparameter defvar)
         (if (boundp name)
             (let ((was (symbol-value name)))
               (lambda () (setf (symbol-value name) was)))
             (lambda () (makunbound name))))))))

(defun uninstall (compilation begun)
  "The definitions of COMPILATION could not all be made. BEGUN has an entry
for each of its forms that was evaluated, or was being, the last of them
first: (form . unmaker). The crate is put back as it was: its tables, and
the definitions that Lisp has."
  (let ((crate (crate-for *crate-package*))
        (undo (c-undo compilation))
        (groups '())                    ; those that BEGUN has something of, the first first
        (reshaped '()))                 ; the names that a struct's definition gave, which changed
    (when undo
      (setf (c-undo compilation) nil)
      (funcall undo))
    (loop for (form) in begun
          do (let ((group (find-if (lambda (group) (member form (cdr group)))
                                   (c-groups compilation))))
               (when group (pushnew group groups))))
    (dolist (group groups)
      (destructuring-bind (name . forms) group
        (let ((kept (get name 'lisp-code)))
          (cond (kept
                 ;; what it was before is defined again
                 (unless (equal (struct-forms kept) (struct-forms forms))
                   (setf reshaped (union reshaped
                                         (names-of-its-own (append (struct-forms kept)
                                                                   (struct-forms forms))))))
                 (dolist (form kept)
                   (ignore-errors (install-kept name form))))
                (t
                 ;; it was not there before, and is not now
                 (loop for (form . unmake) in begun
                       when (and unmake (member form forms))
                         do (ignore-errors (funcall unmake))))))))
    ;; A struct that was given another shape and has its own again is, to
    ;; Lisp, a third thing: what was compiled with the first has to be
    ;; compiled again, from the Lisp that it was written as.
    (when reshaped
      (dolist (name (recorded-definitions crate))
        (unless (member name groups :key #'car)
          (dolist (form (get name 'lisp-code))
            (when (and (defines-function-p form)
                       (cl:some (lambda (given) (mentions-symbol-p given form)) reshaped))
              (ignore-errors (install-kept name form)))))))))

(defun install-definitions (compilation)
  "Make the definitions of COMPILATION: all of them, or none. If one cannot
be made, those that were are unmade, and the crate is as it was before."
  (with-crate-locked ((crate-for *crate-package*))
    (let ((*package* *crate-package*)
          (begun '())
          (made nil)
          (what-for (what-lisp-is-for compilation)))
      (unwind-protect
           (progn
             (dolist (form (c-definitions compilation))
               (when *debug-codegen* (print-lisp form *trace-output*))
               (push (cons form (unmaker form)) begun)
               (install-form form (funcall what-for form)))
             (let ((changed (append (changed-signatures compilation)
                                    (define-late-functions (c-late compilation)))))
               (loop for (name . forms) in (c-groups compilation)
                     do (record-lisp-code name forms))
               (setf (c-undo compilation) nil
                     made t)
               (when changed
                 (format (or *warning-output* *error-output*) "~{~&~A~%~}"
                         (settle-callers compilation changed)))))
        (unless made
          (uninstall compilation begun))))))

(defun run-body (compilation &optional (runner #'funcall))
  "Run the loose statements of COMPILATION; returns their value."
  (when (c-body compilation)
    (let* ((*package* *crate-package*)
           (form `(lambda () ,@(c-body compilation)))
           (function (progn
                       (when *debug-codegen* (print-lisp form *trace-output*))
                       (let ((*item-in-hand* "Lisp compiled what was written for the statements"))
                         (as-the-compiler
                           (call-with-lisp-compiler (lambda () (compile nil form))))))))
      (multiple-value-prog1 (funcall runner function)
        (keep-prompt-vars compilation)))))

(defun keep-prompt-vars (compilation)
  "The loose statements of COMPILATION have run, or will have: the variables
they made are the prompt's from here on, and what they moved is gone."
  (let ((crate (crate-for *crate-package*)))
    (with-crate-locked (crate)
      ;; oldest first, so a variable bound twice ends up with its last binding
      (dolist (var (reverse (c-new-vars compilation)))
        (setf (var-type var) (resolve (var-type var)))
        (setf (gethash (var-name var) (crate-repl-vars crate)) var))
      (keep-prompt-moves crate (c-moves compilation)))))

(defmacro showing ((value compilation) &body body)
  "Run BODY, which shows VALUE: what the line of COMPILATION ended with. If
that was made for the line, and no variable has it, being shown was all it
was for, and it is dropped."
  `(unwind-protect (progn ,@body)
     (drop-as ,value (c-drop ,compilation))))

(defun report-warnings (compilation &optional (stream (or *warning-output* *error-output*)))
  (dolist (warning (c-warnings compilation))
    (format stream "~&~A~%" warning)))

(defun process (source &key repl (package *crate-package*) name file (line 1) (runner #'funcall))
  "Compile SOURCE, define its items and run its statements. FILE is the file
that it was read from, if it was read from one: the modules that it says are
in files of their own are looked for beside that. Returns (values value
compilation)."
  (let* ((crate (crate-for package))
         (*crate-package* (crate-package crate))
         (*source-name* name)
         (*source-file* file)
         (*line-offset* (1- line))
         ;; (compiled and defined with the crate in hand; run without it)
         (compilation (with-crate-locked (crate)
                        (let ((compilation (compile-source source :repl repl)))
                          (report-warnings compilation)
                          (install-definitions compilation)
                          compilation))))
    (values (run-body compilation runner) compilation)))

(defun shown-file-name (file)
  "What FILE, a file of Rust or one to write, is called where it is shown. Of
a pathname that is the system's name for it, in which a bracket is a bracket:
the command line makes pathnames of the names that it is given. A string is
a name of Lisp's, as it is to every function that is given one."
  (if (pathnamep file) (sb-ext:native-namestring file) (namestring file)))

(defun file-characters (path)
  "What the file at PATH holds, every character of it. One that is not UTF-8
is not read, by rustc or here: a NOT-UTF-8 is signalled, which says so as
rustc does."
  (handler-case
      (with-open-file (in path :external-format :utf-8)
        (let* ((text (make-string (file-length in)))
               (n (read-sequence text in)))
          (subseq text 0 n)))
    (sb-int:stream-decoding-error ()
      (error 'not-utf-8 :path (if (pathnamep path) (shown-file-name path) path)))))

(defun read-file (path)
  "What the file at PATH holds, as Rust to read: see SOURCE-TEXT, and
FILE-CHARACTERS for one that is not UTF-8."
  (source-text (file-characters path)))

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
      (process (read-file file) :package package :name (shown-file-name file) :file file)
    (declare (ignore value))
    (remove-duplicates (mapcar #'car (c-groups compilation)) :from-end t)))

(defun call-main (&optional (package *crate-package*))
  "Call the Rust `main` of PACKAGE. Returns a process exit code."
  (let ((sig (let ((crate (crate-for package)))
               (with-crate-locked (crate) (gethash "main" (crate-fns crate))))))
    (unless (fsig-p sig)
      (error "there is no `main` function in ~A" (package-name (find-package package))))
    ;; (whichever Lisp thread this is, it is the program's main thread)
    (let ((result (let ((*this-thread* **main-thread**)
                        (*thread-locals* (list nil)))
                    ;; (what `thread_local!` made for it is dropped when `main` is over,
                    ;; as rustc's program does on its way out)
                    (unwind-protect (funcall (fsig-sym sig))
                      (drop-thread-locals))))
          (ret (prune (fsig-ret sig))))
      (cond ((and (eq (type-head ret) :result) (err-p result))
             (format *error-output* "Error: ~A~%" (debug-string (err-value result) (third ret)))
             1)
            ((eq ret :exit-code) result)
            ((and (eq (type-head ret) :result) (eq (prune (second ret)) :exit-code)) (ok-value result))
            (t 0)))))

(defun run (file &rest options &key (package *crate-package*) &allow-other-keys)
  "Load the Rust source file FILE and call its `main`. FILE may be a directory
with a Cargo.toml in it: the program of that package is compiled then, after
the crates that it needs. OPTIONS are for that: :FEATURES, a list of names;
:NO-DEFAULT-FEATURES and :ALL-FEATURES; and :BIN, which program it is."
  (if (package-directory-p file)
      (apply #'load-program file package options)
      (load file :package package))
  (call-main package))

(defun test (file &rest options &key (package *crate-package*) filters exact ignored include-ignored
                                  (stream *standard-output*) &allow-other-keys)
  "Compile and load the Rust source file FILE as `rustc --test` compiles it,
with `test` set for #[cfg] and its #[test] functions kept, and run those
tests: see RUN-TESTS, which the other arguments are for, and whose values
these are. The program's `main` is not called. FILE may be a directory with a
Cargo.toml in it: see TEST-PACKAGE."
  (when (package-directory-p file)
    (return-from test (apply #'test-package file options)))
  (let ((compilation (let ((*cfg* (adjoin "test" *cfg* :test #'equal)))
                       (nth-value 1 (process (read-file file) :package package
                                                               :name (shown-file-name file) :file file)))))
    (run-tests :package package :names (c-tests compilation)
               :filters filters :exact exact :ignored ignored :include-ignored include-ignored
               :stream stream)))

(defun compiled-forms (source &key (package *crate-package*) file)
  "The Lisp forms that the Rust SOURCE compiles to, in PACKAGE. Nothing is
defined. FILE is the file that SOURCE was read from, if it was read from
one: see PROCESS. Second value: the compilation that they are of."
  (let* ((*crate-package* (crate-package (crate-for package)))
         (*source-name* nil)
         (*source-file* file)
         (*line-offset* 0)
         (compilation (compile-source source :repl t :keep nil)))
    (values (append (c-definitions compilation) (c-body compilation))
            compilation)))

(defun expand (source &key (package *crate-package*) (stream *standard-output*) file)
  "Print the Lisp code that the Rust SOURCE compiles to. Nothing is defined.
FILE is the file that SOURCE was read from, if it was read from one: see
PROCESS."
  (multiple-value-bind (forms compilation) (compiled-forms source :package package :file file)
    ;; (nothing was defined, so nothing is exported: but it would be)
    (let ((*shown-public* (c-public compilation)))
      (dolist (form forms)
        (print-lisp form stream))
      ;; something generic that nothing uses yet has no Lisp to show
      (unless forms
        (dolist (summary (c-summaries compilation))
          (format stream ";; ~A~%" summary)))
      (values))))

(defmacro asking-only ((source &optional (crate '(crate-for *crate-package*))) &body body)
  "Run BODY, which asks the compiler something about SOURCE, text of Rust's, in
CRATE. Nothing is defined, and everything is worked out in here: once this
returns, what the checker made is gone again."
  `(let* ((*crate* ,crate)
          (*node-types* (make-hash-table :test 'eq))
          (*node-info* (make-hash-table :test 'eq))
          (*warnings* '())
          (*undo-log* '())
          (*source-text* ,source)
          (*source-name* nil)
          (*line-offset* 0)
          (*pending* '())
          (*drop-memo* (make-hash-table :test 'equal))
          (*new-adts* '())
          (*scheduled* nil))
     (unwind-protect (progn ,@body)
       (mapc #'funcall *undo-log*))))

(defun resolve-path (source)
  "What the Rust path SOURCE means, by the compiler's own account. Three
values: the Lisp symbol of a function (`Point::new`, `<Circle as Shape>::area`,
`tally::<char>`) or of a constant; the struct, where the function is a
trait's method for one; and true if the path asks for something that is not
there yet, a generic function or struct for types that nothing has used it
with. NIL if SOURCE is no such path. Nothing is defined."
  (asking-only (source)
    (handler-case
        (multiple-value-bind (items stmts tail)
            (with-crate-macros (parse-repl-input source))
          (when (and tail (null items) (null stmts) (member (car tail) '(:path :qpath)))
            (check-repl nil tail)
            (case (info tail :kind)
              (:fn (let* ((sig (info tail :fsig))
                          (self (fsig-self-type sig)))
                     (values (fsig-sym sig)
                             (and self (struct-type-p self) (adt-sym (adt-of (resolve self))))
                             (and (or *pending* *new-adts*) t))))
              (:global (values (gvar-sym (info tail :gvar)) nil nil)))))
      (rust-compile-error () nil))))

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

(defun declare-source (source package &optional names)
  "Tell the compiler about the items in SOURCE without compiling them. Compiled
Rust loaded into a Lisp that never saw its source does this, so that Rust
compiled later can call it. NAMES is what the items were called in Lisp where
SOURCE was compiled, as NAMES-GIVEN lists them: the compiled file defines
them by those names, so they are called that here, whatever this Lisp would
have called them itself. Where one cannot be, because it has another name
here already or the name is another thing's, that is an error, and nothing
is declared: see COMPILED-ELSEWHERE."
  (let ((*crate-package* (crate-package (crate-for package)))
        (*source-name* nil)
        (*line-offset* 0)
        (*names-compiled-with* (and names (names-compiled-with names))))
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
         (*names-given* (make-hash-table :test 'equal))
         (source (format nil "~{~A~^~%~}" sources))
         (compilation (with-crate-locked ((crate-for *crate-package*))
                        (let ((compilation (compile-source source :repl t)))
                          (report-warnings compilation)
                          (loop for (name . forms) in (c-groups compilation)
                                do (record-lisp-code name forms))
                          (keep-prompt-vars compilation)
                          compilation))))
    `(progn
       ;; a fasl may be loaded where this macro never ran: what it defines
       ;; has there the names that it was given here
       (eval-when (:load-toplevel)
         (declare-source ,source ,(package-name *package*) ',(names-given)))
       ,@(c-definitions compilation)
       ,@(let ((late (remove-duplicates (mapcar #'car (c-late compilation)))))
           (and late `((define-late-functions-of ,(package-name *package*) ',late))))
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
    (let ((owned **program-owns-process**)
          (on-the-way-out nil))
      (unwind-protect
           (handler-case (let ((*panicking* nil))
                           ;; (the process is this program's, in every thread of it)
                           (setf **program-owns-process** t)
                           (handler-bind ((rust-panic
                                            (lambda (p)
                                              ;; It is said first, as rustc's program says it.
                                              ;; Then what the thread held is dropped, by a
                                              ;; thread that is on its way out with a panic:
                                              ;; and if what is dropped panics in its turn,
                                              ;; rustc's program gives up, and so does this.
                                              ;; (by the hook, if it has set one)
                                              (ignore-errors (finish-output *standard-output*))
                                              (report-thread-panic p)
                                              (when on-the-way-out (panic-in-cleanup))
                                              (setf on-the-way-out t
                                                    *panicking* t)
                                              (return-from call-with-exit-code 101)))
                                          ;; out of stack, or of memory: rustc's program
                                          ;; ends there and then, and so does this one
                                          (storage-condition #'end-on-exhaustion))
                             (let ((code (funcall thunk)))
                               ;; output still buffered may have nowhere to go
                               (finish-output *standard-output*)
                               code)))
             ;; (rustc leaves with 101 when the mistake is its own)
             (internal-compiler-error (e) (report "~A" e) 101)
             (rust-compile-error (e) (report "~A" e) 1)
             (sb-sys:interactive-interrupt () 130)
             (sb-int:broken-pipe ()
               (cond (quiet-pipe 0)
                     (t ;; println! to a closed pipe is a panic in Rust, too
                      (ignore-errors
                       (format *error-output* "~&thread 'main' panicked:~%failed printing to stdout: ~
                                               Broken pipe (os error 32)~%"))
                      101)))
             (error (e) (report "error: ~A" e) 1))
        (setf **program-owns-process** owned)))))

;;; How much stack a thread has. The main thread of rustc's program has 8 MB,
;;; and each thread that the program starts has 2 MB. A Lisp that was saved
;;; -- the compiler behind bin/clrust, and a program that was built -- has
;;; the same. SBCL has the size of the next thread's stack in a variable of
;;; its runtime, which is saved with the image and is what the main thread is
;;; given when the image starts: so it is set before the image is saved, and
;;; again as soon as the image has started, for every thread but the main one.
;;;
;;; A stack is not free. Where SBCL's collector knows a pointer from a number
;;; (ARM64), it clears what is not in use of every thread's stack at every
;;; collection, so that the cost of one grows with what the stacks are
;;; allowed, used or not: which is why a thread is not given the main
;;; thread's 8 MB, let alone more.

(defparameter *main-stack-bytes* (* 8 1024 1024)
  "How much stack the main thread of a saved Lisp has.")

(defparameter *thread-stack-bytes* (* 2 1024 1024)
  "How much stack a thread has that is started in a saved Lisp.")

(defparameter *bytes-between-collections* (floor (expt 2 30) 20)
  "How much a saved Lisp makes before it looks for garbage. SBCL would have it
be a twentieth of the heap, and the heap has room for much more than most
programs ever use: what is used again soon is found in the processor's cache.")

(defun new-thread-stack-bytes ()
  "How much stack SBCL gives the next thread that it starts."
  (sb-alien:extern-alien "thread_control_stack_size" sb-alien:unsigned-int))

(defun (setf new-thread-stack-bytes) (bytes)
  (setf (sb-alien:extern-alien "thread_control_stack_size" sb-alien:unsigned-int) bytes))

(defun stacks-for-running ()
  "A saved Lisp has started, and its main thread has its stack: the threads
that are started from here on have *THREAD-STACK-BYTES* each."
  (setf (new-thread-stack-bytes) *thread-stack-bytes*)
  nil)

(defun heap-for-running ()
  "A saved Lisp has started: see *BYTES-BETWEEN-COLLECTIONS*."
  (setf (sb-ext:bytes-consed-between-gcs) *bytes-between-collections*)
  nil)

(defun stacks-for-saving ()
  "This Lisp is about to be saved as an executable: the main thread of that
is to have *MAIN-STACK-BYTES* of stack, and every other thread of it
*THREAD-STACK-BYTES*."
  (pushnew 'heap-for-running sb-ext:*init-hooks*)
  ;; (On an Intel Mac, SBCL runs the main thread on the stack that the system
  ;; gave the process, which is 8 MB unless somebody has said otherwise, and
  ;; will not start at all if it is asked for as much as there is. There the
  ;; sizes are left as they were.)
  #-(and darwin x86-64)
  (progn
    (setf (new-thread-stack-bytes) *main-stack-bytes*)
    ;; (what SBCL calls when the image starts, before it starts a thread of
    ;; its own: the one that runs finalizers)
    (pushnew 'stacks-for-running sb-ext:*init-hooks*))
  nil)

(defun main-toplevel ()
  "What a built executable runs."
  (sb-ext:disable-debugger)
  (let ((code (call-with-exit-code #'call-main)))
    (flush-quietly)
    (sb-ext:exit :code code :abort t)))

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
  (unless (gethash "main" (crate-fns (crate-for *crate-package*)))
    (error "~A has no `main` function" (shown-file-name file)))
  ;; (SBCL takes a string for the system's name of the file to write, and a
  ;; string is a name of Lisp's here: so it is given a pathname)
  (let ((output (pathname output)))
    (format *error-output* "clrust: writing ~A~%" (shown-file-name output))
    (finish-output *error-output*)
    (forget-macro-crates (crate-for *crate-package*))
    (forget-what-was-read)
    (stacks-for-saving)
    (apply #'sb-ext:save-lisp-and-die output
           :executable t :toplevel #'main-toplevel :save-runtime-options t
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
