;;;; typeck.lisp -- the type checker: infrastructure, declarations, patterns
;;;;
;;;; Bidirectional inference with unification. Results land in two side tables
;;;; keyed on AST nodes: the node's type, and a plist of whatever name
;;;; resolution found out (which variable, which function, which variant...).

(in-package :clrust)

(defvar *node-types*)
(defvar *node-info*)
(defvar *scope* nil "Local variables in scope: a list of VARs, innermost first.")
(defvar *fn-ret* nil "Return type of the function (or closure) being checked.")
(defvar *loops* nil "Enclosing loops: a list of LP structs.")
(defvar *self-type* nil "What `Self` means here.")
(defvar *type-env* nil
  "Alist of the type names an impl brings into scope: the trait's type
parameters and associated types. Inside `impl Mul<f64> for V2`, with
`type Output = V2`, it is ((\"Rhs\" . :f64) (\"Self::Output\" . (:adt v2))).")
(defvar *int-literals* nil "(node type negated-p) for range checks after inference.")
(defvar *repl-level* nil "True while checking statements typed at the rust> prompt.")
(defvar *new-repl-vars* nil)
(defvar *or-vars* nil "While checking the later alternatives of `a | b`: the VARs of the first.")
(defvar *undo-log* nil "Thunks that roll the crate back if compilation fails.")
(defvar *warnings* nil)

(defstruct lp label kind result (breaks 0))

(defun ty-of (node) (gethash node *node-types*))
(defun (setf ty-of) (ty node) (setf (gethash node *node-types*) ty))
(defun info (node key) (getf (gethash node *node-info*) key))
(defun (setf info) (value node key) (setf (getf (gethash node *node-info*) key) value))

(defun rust-warn (where fmt &rest args)
  (let ((loc (node-loc where)))
    (push (format nil "warning: ~?~@[~%  --> ~{~A~^:~}~]" fmt args
                  (and loc (remove nil (list *source-name* (+ (car loc) *line-offset*) (cdr loc)))))
          *warnings*)))

(defmacro defcheck ((head &rest fields) &body body)
  "Define how to type-check the AST node (HEAD . FIELDS). NODE and EXPECTED
are bound in BODY, which returns the node's type."
  `(setf (get ,head 'checker)
         (lambda (node expected)
           (declare (ignorable node expected))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defmacro with-scope (&body body) `(let ((*scope* *scope*)) ,@body))

(defun type-mismatch (node expected actual)
  (rust-error node "mismatched types: expected `~A`, found `~A`"
              (type-string expected) (type-string actual)))

(defun must-unify (node expected actual)
  (unless (unify expected actual) (type-mismatch node expected actual)))

;;; ------------------------------------------------------------------
;;; Coercion: what an expression of one type may quietly become

(defun coerce-to (node actual expected)
  "Require the expression NODE, of type ACTUAL, to fit where EXPECTED is
wanted. A coercion that changes how the value is represented is noted in
NODE's info under :COERCE, for GEN to carry out."
  (let ((a (prune actual)) (x (prune expected)))
    (cond ((eq a :never) t)
          ((and (ref-type-p a) (ref-type-p x))
           (let ((am (second a)) (xm (second x))
                 (ai (prune (third a))) (xi (prune (third x))))
             (cond ((and xm (not am)) (type-mismatch node x a))
                   ((and (eq xi :str) (eq ai :string)))             ; &String -> &str
                   ((and (eq (type-head xi) :slice)                 ; &Vec<T> -> &[T]
                         (member (type-head ai) '(:vec :array))
                         (unify (second xi) (second ai))))
                   ((and (member (type-head xi) '(:dyn :iter))      ; &T -> &dyn Trait
                         (unsize-coercion node ai xi))
                    (return-from coerce-to t))
                   ((unify ai xi))
                   ((and (eq (type-head ai) :box) (unify (peel ai) xi))) ; &Box<T> -> &T
                   (t (type-mismatch node x a)))
             (when (and am (not xm))    ; &mut T -> &T
               (setf (info node :coerce) :shared))))
          ((and (ref-type-p a) (not (second a)) ; &F is callable where F is: apply(&f)
                (eq (type-head x) :fn)
                (eq (type-head (peel a)) :fn)
                (unify (peel a) x)))
          ;; T -> impl Trait, Box<T> -> Box<dyn Trait>
          ((and (member (type-head x) '(:dyn :iter)) (unsize-coercion node a x)))
          ((and (eq (type-head x) :box) (eq (type-head a) :box)
                (member (type-head (prune (second x))) '(:dyn :iter))
                (unsize-coercion node (prune (second a)) (prune (second x)))))
          ((unify a x))
          (t (type-mismatch node x a)))))

(defun check-expr (node &optional expected hint)
  "Infer the type of the expression NODE. With EXPECTED, NODE is also required
to fit that type (after coercion). HINT merely guides inference: the types of
literals, closures and so on. Returns NODE's own type."
  (let* ((checker (or (and (consp node) (keywordp (car node)) (get (car node) 'checker))
                      (rust-error node "this is not an expression I understand: ~S" node)))
         (ty (let ((*repl-level* (and *repl-level* t)))
               (funcall checker node (or expected hint)))))
    (setf (ty-of node) ty)
    (when expected
      (coerce-to node ty expected)
      ;; a coerced value has the type it was coerced to: whoever passes it on
      ;; (a block, a branch) must not coerce it a second time
      (when (info node :coerce) (setf ty expected)))
    ty))

;;; ------------------------------------------------------------------
;;; Variables

(defun lookup-var (name)
  (or (find name *scope* :key #'var-name :test #'string=)
      (and *repl-level* (gethash name (crate-repl-vars *crate*)))))

(defun bind-var (name type mut)
  (let ((existing (and *or-vars* (find name *or-vars* :key #'var-name :test #'string=))))
    (cond (existing
           (unless (unify (var-type existing) type)
             (rust-error nil "variable `~A` is bound with different types in the alternatives of an or-pattern" name))
           existing)
          (t
           (let* ((sym (local-symbol name))
                  ;; two Rust names must never share one Lisp variable
                  (sym (if (find-if (lambda (v) (and (eq (var-sym v) sym) (string/= (var-name v) name)))
                                    *scope*)
                           (make-symbol (symbol-name sym))
                           sym))
                  ;; a variable of the prompt lives in its symbol's value cell,
                  ;; and we may only use the cells of our own symbols
                  (sym (if (and (eq *repl-level* :top)
                                (not (eq (symbol-package sym) (crate-package *crate*))))
                           (make-symbol (symbol-name sym))
                           sym))
                  (var (make-var :name name :sym sym :type type :mut mut
                                 :kind (if (eq *repl-level* :top) :repl :local))))
             (when (eq (var-kind var) :repl) (push var *new-repl-vars*))
             (push var *scope*)
             var)))))

;;; ------------------------------------------------------------------
;;; Syntactic types -> types

(defun const-usize (expr)
  "Evaluate a constant expression used as an array length."
  (case (car expr)
    (:lit-int (second expr))
    (:path (let ((g (and (null (cdr (second expr))) (find-global (first (second expr))))))
             (if (and g (gvar-value g))
                 (const-usize (gvar-value g))
                 (rust-error expr "array lengths must be integer constants"))))
    (:binary (let ((a (const-usize (third expr))) (b (const-usize (fourth expr))))
               (ecase (second expr)
                 (:add (+ a b)) (:sub (- a b)) (:mul (* a b)) (:div (truncate a b)))))
    (:cast (const-usize (second expr)))
    (t (rust-error expr "array lengths must be integer constants"))))

(defstruct generic-alias
  "type Name<T, U> = ...: what the alias stands for depends on its arguments."
  name params syntax)

(defvar *aliases-being-expanded* '()
  "The aliases with parameters that are being written out, innermost first.")

(defun alias-type (name &optional args where)
  "The type that the alias NAME stands for, given the type arguments ARGS.
NIL if there is no such alias."
  (let ((alias (gethash name (crate-aliases *crate*))))
    (cond ((not (generic-alias-p alias)) alias)
          ((member alias *aliases-being-expanded*)
           (rust-error where "cycle detected when expanding type alias `~A`" name))
          (t
           (let ((params (generic-alias-params alias))
                 (*aliases-being-expanded* (cons alias *aliases-being-expanded*))
                 (env '()))
             (when (> (length args) (length params))
               (rust-error where "`~A` takes ~D type argument~:P, but ~D were given"
                           name (length params) (length args)))
             ;; the alias is written out again with its arguments in place; one
             ;; that is left out is its default, or else whatever fits
             (loop for (param default) in params
                   for i from 0
                   do (push (cons param
                                  (cond ((nth i args))
                                        (default (let ((*type-env* env) (*self-type* nil))
                                                   (resolve-type default)))
                                        (t (fresh))))
                            env))
             (let ((*type-env* env) (*self-type* nil))
               (resolve-type (generic-alias-syntax alias))))))))

(defun alias-string (name)
  "\"type Pair<T> = (T, T)\": the alias NAME, as it would be written."
  (let ((alias (gethash name (crate-aliases *crate*))))
    (if (generic-alias-p alias)
        (let* ((params (generic-alias-params alias))
               ;; the parameters stand for themselves
               (*type-env* (mapcar (lambda (param) (cons (first param) (first param))) params))
               (*self-type* nil)
               (*aliases-being-expanded* (list alias)))
          (flet ((written (syntax)
                   (handler-case (type-string (resolve-type syntax))
                     (rust-compile-error () "..."))))
            (format nil "type ~A<~{~A~^, ~}> = ~A" name
                    (loop for (param default) in params
                          collect (if default
                                      (format nil "~A = ~A" param (written default))
                                      param))
                    (written (generic-alias-syntax alias)))))
        (format nil "type ~A = ~A" name (type-string alias)))))

(defun imported-variant (name)
  "If a `use` brought an enum variant into scope under NAME: (values adt variant)."
  (let ((imports (crate-imports *crate*)))
    (flet ((look-in (enum-name variant-name)
             (let ((adt (gethash enum-name (crate-types *crate*))))
               (when (and adt (eq (adt-kind adt) :enum))
                 (let ((variant (find variant-name (adt-variants adt)
                                      :key #'variant-name :test #'string=)))
                   (when variant
                     (return-from imported-variant (values adt variant))))))))
      ;; use Stage::{Beginner, Advanced as Expert};
      (let ((explicit (gethash name imports)))
        (when explicit (look-in (car explicit) (cdr explicit))))
      ;; use Role::*;
      (loop for key being the hash-keys of imports
            do (when (consp key) (look-in (second key) name)))
      nil)))

(defun declare-use (item)
  "`use Stage::{Beginner, Advanced};` and `use Role::*;` bring the variants of
an enum into scope. Any other `use` names something that is found by its last
name anyway, so it has nothing to say here."
  (dolist (import (getf (cdr item) :imports))
    (destructuring-bind (segs alias glob) import
      (let* ((segs (member-if-not (lambda (seg) (member seg '("crate" "self" "super") :test #'string=))
                                  segs))
             (enum-name (if glob
                            (car (last segs))
                            (and (cdr segs) (nth (- (length segs) 2) segs))))
             (adt (and enum-name (gethash enum-name (crate-types *crate*)))))
        (when (and adt (eq (adt-kind adt) :enum))
          (cond (glob
                 (set-table (crate-imports *crate*) (list :all enum-name) t))
                ((find (car (last segs)) (adt-variants adt) :key #'variant-name :test #'string=)
                 (set-table (crate-imports *crate*) (or alias (car (last segs)))
                            (cons enum-name (car (last segs)))))))))))

(defun resolve-type (syn)
  (ecase (car syn)
    (:t-ref (list :ref (second syn) (resolve-type (third syn))))
    (:t-tuple (tuple-type (mapcar #'resolve-type (second syn))))
    (:t-array (list :array (resolve-type (second syn)) (const-usize (third syn))))
    (:t-slice (list :slice (resolve-type (second syn))))
    (:t-fn (list :fn (mapcar #'resolve-type (second syn)) (resolve-type (third syn))))
    (:t-never :never)
    (:t-infer (fresh))
    (:t-dyn (resolve-dyn-type syn))
    (:t-qpath
     (destructuring-bind (self-syn trait-syn name) (cdr syn)
       (let ((self-type (resolve-type self-syn)))
         (or (associated-type self-type name (and trait-syn (trait-named trait-syn)))
             (rust-error syn "cannot find the associated type `~A` of `~A`" name (type-string self-type))))))
    (:t-binding
     (rust-error syn "`~A = ...` only means something in a trait bound such as `impl Iterator<Item = u32>`"
                 (second syn)))
    (:t-path
     (let* ((segs (second syn))
            (name (car (last segs)))
            (head (and (cdr segs) (nth (- (length segs) 2) segs)))
            (args (mapcar #'resolve-type (third syn)))
            ;; std::result::Result is the standard library's, whatever the
            ;; crate calls `Result`; a bare `Result` or `crate::Result` is
            ;; the crate's own, if it has one
            (std-path (and (cdr segs) (member (first segs) '("std" "core" "alloc") :test #'string=)))
            (own-path (or (null (cdr segs))
                          (member (first segs) '("crate" "self" "super") :test #'string=))))
       (flet ((arg (i) (or (nth i args) (fresh)))
              (arity (n)
                (when (> (length args) n)
                  (rust-error syn "`~A` takes ~D type argument~:P, but ~D were given"
                              name n (length args)))))
         (or (and (equal head "Self")   ; Self::Output
                  (or (cdr (assoc (format nil "Self::~A" name) *type-env* :test #'string=))
                      (and *self-type* (associated-type *self-type* name nil))))
             (and (null (cdr segs)) (cdr (assoc name *type-env* :test #'string=)))
             (let ((prim (type-name-keyword name))) (and prim (progn (arity 0) prim)))
             ;; a name of your own hides the standard library's: `type Result<T> = ...`
             (and own-path
                  (or (alias-type name args syn)
                      (let ((adt (gethash name (crate-types *crate*))))
                        (and adt (progn (arity 0) (list :adt (adt-sym adt)))))))
             (string-case name
               ("String" (arity 0) :string)
               ("str" (arity 0) :str)
               ("ParseIntError" (arity 0) :parse-int-error)
               ("ParseFloatError" (arity 0) :parse-float-error)
               ("Vec" (arity 1) (list :vec (arg 0)))
               ("Option" (arity 1) (list :option (arg 0)))
               ("Result" (arity 2)
                (if (and (equal head "fmt") (null args))
                    (list :result :unit :fmt-error) ; fmt::Result
                    (list :result (arg 0) (arg 1))))
               ("Box" (arity 1) (list :box (arg 0)))
               ("Formatter" (arity 0) :formatter)
               ("Error" (and (equal head "fmt") :fmt-error))
               ("Self" (or *self-type* (rust-error syn "`Self` is only available inside an impl or a trait"))))
             (and (not std-path) (alias-type name args syn))
             (let ((adt (if std-path (gethash name *builtin-types*) (find-type-def name))))
               (and adt (progn (arity 0) (list :adt (adt-sym adt)))))
             (and (find-trait name)
                  (rust-error syn "`~A` is a trait, not a type: write `dyn ~:*~A` or `impl ~:*~A`" name))
             (rust-error syn "cannot find type `~A` in this scope" name)))))))

(defparameter *marker-traits* '("Send" "Sync" "Sized" "Unpin")
  "Bounds that say nothing a garbage-collected, single-threaded Rust needs to know.")

(defun resolve-dyn-type (syn)
  "dyn Shape, impl Shape + Send, impl Fn(i32) -> i32, impl Iterator<Item = T>"
  (destructuring-bind (bounds impl) (cdr syn)
    (let ((traits '()))
      (dolist (bound bounds)
        (unless (member (car bound) '(:t-fn :t-path))
          (rust-error bound "expected the name of a trait here"))
        (when (eq (car bound) :t-fn)    ; a closure type
          (return-from resolve-dyn-type (resolve-type bound)))
        (let ((name (car (last (second bound)))) (args (third bound)))
          (cond ((member name *marker-traits* :test #'string=))
                ((member name '("Iterator" "IntoIterator" "DoubleEndedIterator" "ExactSizeIterator")
                         :test #'string=)
                 (let ((item (find-if (lambda (a) (and (eq (car a) :t-binding) (string= (second a) "Item")))
                                      args)))
                   (return-from resolve-dyn-type
                     (list :iter (if item (resolve-type (third item)) (fresh))))))
                (t
                 (let ((trait (or (find-trait (if (string= name "ToString") "Display" name))
                                  (rust-error bound "cannot find trait `~A` in this scope" name))))
                   (when args
                     (rust-error bound "`~:[dyn~;impl~] ~A<..>` is not supported: a trait object ~
                                        cannot say what a trait's type parameters are~
                                        ~:[~;; `impl Into<T>` works as the type of a parameter~]"
                                 impl name (string= name "Into")))
                   (pushnew (trait-sym trait) traits))))))
      (unless traits
        (rust-error syn "a `~:[dyn~;impl~]` type needs at least one trait" impl))
      (list :dyn (nreverse traits) (and impl t)))))

;;; ------------------------------------------------------------------
;;; Declarations: structs, enums, signatures

(defun set-table (table key value)
  "SETF GETHASH that can be rolled back."
  (multiple-value-bind (old present) (gethash key table)
    (push (if present
              (lambda () (setf (gethash key table) old))
              (lambda () (remhash key table)))
          *undo-log*))
  (setf (gethash key table) value))

(defun unset-table (table key)
  "REMHASH that can be rolled back."
  (multiple-value-bind (old present) (gethash key table)
    (when present
      (push (lambda () (setf (gethash key table) old)) *undo-log*)
      (remhash key table))))

(defun derives-p (item what)
  (cl:some (lambda (attr) (and (equal (first attr) "derive") (member what (rest attr) :test #'string=)))
           (getf (cdr item) :attrs)))

(defun derived-traits (item)
  "The names in the item's #[derive(...)] attributes."
  (loop for attr in (getf (cdr item) :attrs)
        when (equal (first attr) "derive") append (rest attr)))

(defun field-specs (prefix rust-path fields where)
  "((rust-name type accessor-symbol) ...) for a struct or variant."
  (loop for (fname syn) in fields
        collect (list fname
                      (resolve (resolve-type syn))
                      (claim (global-symbol (format nil "~A-~A" prefix (lisp-name fname)))
                             :function (format nil "~A.~A" rust-path fname) where))))

(defun declare-adt-shell (item)
  "Phase 1: make the type's name known, so types can mention each other."
  (let* ((name (getf (cdr item) :name))
         (sym (claim (global-symbol (lisp-name name)) :type name item)))
    ;; an earlier compilation made this the name of a trait
    (when (gethash name (crate-traits *crate*))
      (rust-warn item "`~A` was a trait, and is now ~:[an enum~;a struct~]; what was compiled ~
                       with the trait keeps using it until it is compiled again"
                 name (eq (car item) :struct))
      (unset-table (crate-traits *crate*) name))
    (set-table (crate-types *crate*) name
               (or (gethash name (crate-types *crate*))
                   (make-adt :name name :sym sym :kind (if (eq (car item) :struct) :struct :enum))))))

(defun adt-description (item)
  "Phase 2: the full plain-data description of a struct or enum."
  (let* ((plist (cdr item))
         (name (getf plist :name))
         (lname (lisp-name name))
         (sym (global-symbol lname)))
    (flet ((internal (fmt &rest args) (global-symbol (apply #'format nil fmt args))))
      (ecase (car item)
        (:struct
         (list :name name :sym sym :kind :struct :style (getf plist :style)
               :copy (and (derives-p item "Copy") t)
               :derives (derived-traits item)
               :ctor (internal "%MAKE-~A" lname)
               :fields (field-specs lname name (getf plist :fields) item)))
        (:enum
         (let ((next-disc 0))
           (list :name name :sym sym :kind :enum
                 :copy (and (derives-p item "Copy") t)
                 :derives (derived-traits item)
                 :variants
                 (loop for v in (getf plist :variants)
                       collect
                       (let* ((vname (getf v :name))
                              (vlname (format nil "~A-~A" lname (lisp-name vname)))
                              (unit (eq (getf v :style) :unit))
                              (disc (if (getf v :disc)
                                        (const-int (getf v :disc))
                                        next-disc)))
                         (setf next-disc (1+ disc))
                         (list :name vname :style (getf v :style)
                               :sym (and (not unit)
                                         (claim (global-symbol vlname) :type
                                                (format nil "~A::~A" name vname) item))
                               :ctor (and (not unit) (internal "%MAKE-~A" vlname))
                               :keyword (and unit (intern (lisp-name vname) :keyword))
                               :disc disc
                               :default (and (attr-named (getf v :attrs) "default") t)
                               :fields (field-specs vlname (format nil "~A::~A" name vname)
                                                    (getf v :fields) item)))))))))))

(defun const-int (expr)
  (case (car expr)
    (:lit-int (second expr))
    (:unary (if (eq (second expr) :neg)
                (- (const-int (third expr)))
                (rust-error expr "enum discriminants must be integer literals")))
    (t (rust-error expr "enum discriminants must be integer literals"))))

(defun install-adt (item)
  (let* ((description (adt-description item))
         (sym (getf description :sym))
         (old (get sym 'adt))
         (old-variants (and old (mapcar #'variant-sym (adt-variants old)))))
    (push (lambda ()
            (setf (get sym 'adt) old)
            (dolist (v old-variants) (when v (setf (get v 'variant-of) old))))
          *undo-log*)
    (let ((adt (register-adt description)))
      (when (and old (not (eq old adt)))
        (rust-warn item "`~A` was redefined with a different shape; values made from the old ~
definition are now obsolete, and its methods must be compiled again" (adt-name adt)))
      (set-table (crate-types *crate*) (adt-name adt) adt)
      adt)))

(defun lisp-function-symbol (name)
  "The Lisp function named by the string NAME (\"gcd\", \"alexandria:flatten\",
\"my-helper\"...), read the way the crate's own package would read it."
  (let ((*package* (crate-package *crate*)) (*read-eval* nil))
    (let ((sym (ignore-errors (read-from-string name))))
      (if (and sym (symbolp sym))
          sym
          (rust-error nil "`~A` does not name a Lisp function" name)))))

(defun into-parameter (syn)
  "For a parameter declared `impl Into<T>`: the syntax of T. The conversion
happens where the function is called, so the function itself is handed a T."
  (and (eq (car syn) :t-dyn)
       (third syn)
       (null (cdr (second syn)))
       (let ((bound (first (second syn))))
         (and (eq (car bound) :t-path)
              (string= (car (last (second bound))) "Into")
              (= (length (third bound)) 1)
              (first (third bound))))))

(defun make-signature (item rust-path sym &key self-type extern (kind (if extern :extern :fn)))
  (let* ((plist (cdr item))
         (*self-type* self-type)
         (params (getf plist :params))
         (conv (mapcar (lambda (p) (and (into-parameter (second p)) :into)) params)))
    (make-fsig :name rust-path :sym sym
               :conv (and (member :into conv) conv)
               :params (mapcar (lambda (p)
                                 (resolve (resolve-type (or (into-parameter (second p)) (second p)))))
                               params)
               :param-names (mapcar (lambda (p)
                                      (if (eq (car (first p)) :p-bind) (second (first p)) "_"))
                                    params)
               :ret (if (getf plist :ret) (resolve (resolve-type (getf plist :ret))) :unit)
               :self-kind (getf plist :self)
               :self-type self-type
               :kind kind)))

(defun note-signature-change (old new item)
  (when (and old (not (equal (list (fsig-all-params old) (fsig-ret old))
                             (list (fsig-all-params new) (fsig-ret new)))))
    (rust-warn item "the signature of `~A` changed:~%    was ~A~%    now ~A~%  ~
functions compiled against the old one keep calling it the old way until they are recompiled"
               (fsig-name new) (fsig-string old) (fsig-string new))))

(defun declare-signatures (item)
  "Phase 3: function signatures, constants, statics."
  (let ((plist (cdr item)))
    (ecase (car item)
      (:fn
       (let* ((name (getf plist :name))
              (theirs (inherited-function (lisp-name name)))
              (sym (claim (global-symbol (lisp-name name)) :function name item))
              (sig (make-signature item name sym)))
         (when theirs
           (let ((home (symbol-package theirs)))
             (rust-warn item "`fn ~A` takes over the name ~A in the package ~A; ~
                              to call Lisp's own ~A there, write ~(~A:~A~)"
                        name (symbol-name theirs) (package-name (crate-package *crate*))
                        (symbol-name theirs)
                        (first (sort (cons (package-name home) (copy-list (package-nicknames home)))
                                     #'< :key #'length))
                        (symbol-name theirs))))
         (note-signature-change (find-fn name) sig item)
         (set-table (crate-fns *crate*) name sig)))
      (:impl
       (when (getf plist :trait)
         (return-from declare-signatures (declare-trait-impl item)))
       (let* ((self-type (let ((*self-type* nil)) (resolve-type (getf plist :type))))
              (adt (or (adt-of self-type)
                       (rust-error item "inherent impls are only supported on your own structs and enums, not on `~A`; ~
                                         to give it methods, implement a trait for it"
                                   (type-string self-type)))))
         (setf (info item :adt) adt)
         (dolist (member (getf plist :items))
           (let* ((mname (getf (cdr member) :name))
                  (path (format nil "~A::~A" (adt-name adt) mname)))
             (ecase (car member)
               (:fn
                (let* ((sym (claim (global-symbol (format nil "~A.~A" (lisp-name (adt-name adt))
                                                          (lisp-name mname)))
                                   :function path member))
                       (sig (make-signature member path sym :self-type self-type)))
                  (note-signature-change (gethash mname (adt-methods adt)) sig member)
                  (set-table (adt-methods adt) mname sig)))
               (:const
                (let ((*self-type* self-type))
                  (set-table (adt-consts adt) mname
                             (make-gvar :name path :kind :const
                                        :sym (global-symbol (format nil "+~A.~A+" (lisp-name (adt-name adt))
                                                                    (lisp-name mname)))
                                        :type (resolve (resolve-type (getf (cdr member) :type)))
                                        :value (getf (cdr member) :value))))))))))
      (:extern-lisp
       (dolist (f (getf plist :fns))
         (let* ((name (getf (cdr f) :name))
                (attr (or (attr-named (getf (cdr f) :attrs) "link_name")
                          (attr-named (getf (cdr f) :attrs) "lisp")))
                (sym (lisp-function-symbol (if attr (second attr) (lisp-name name)))))
           (set-table (crate-fns *crate*) name (make-signature f name sym :extern t)))))
      ((:const :static)
       (let ((name (getf plist :name)))
         (set-table (crate-globals *crate*) name
                    (make-gvar :name name :kind (car item) :mutable (getf plist :mut)
                               :sym (global-symbol (format nil (if (eq (car item) :const) "+~A+" "*~A*")
                                                           (lisp-name name)))
                               :type (resolve (resolve-type (getf plist :type)))
                               :value (getf plist :value)))))
      ((:struct :enum :use :type-alias :trait) nil))))

(defun hoist-nested-items (items)
  "fn items declared inside function bodies are compiled as crate-level items."
  (let ((found '()))
    (labels ((walk (x)
               (when (consp x)
                 (if (eq (car x) :item)
                     (progn (push (second x) found) (walk (second x)))
                     (loop for tail on x while (consp tail) do (walk (car tail)))))))
      (dolist (item items)
        (when (member (car item) '(:fn :impl :trait)) (walk item))))
    (append items (nreverse found))))

(defun declare-items (items)
  "Run the declaration phases over ITEMS; returns the full item list."
  (let ((items (hoist-nested-items items)))
    (dolist (item items)
      (when (eq (car item) :trait)
        (let ((name (getf (cdr item) :name)))
          (when (find-if (lambda (other)
                           (and (not (eq other item))
                                (member (car other) '(:struct :enum :trait :type-alias))
                                (string= (getf (cdr other) :name) name)))
                         items)
            (rust-error item "the name `~A` is defined multiple times" name)))))
    (dolist (item items)
      (case (car item)
        ((:struct :enum) (declare-adt-shell item))
        (:trait (declare-trait-shell item))))
    (dolist (item items)
      (when (eq (car item) :type-alias)
        (let ((name (getf (cdr item) :name))
              (params (getf (cdr item) :params))
              (syntax (getf (cdr item) :type)))
          (cond (params
                 (set-table (crate-aliases *crate*) name
                            (make-generic-alias :name name :params params :syntax syntax))
                 (alias-type name nil item)) ; a mistake in it is reported here, not where it is used
                (t
                 (set-table (crate-aliases *crate*) name (resolve (resolve-type syntax))))))))
    (dolist (item items)
      (when (member (car item) '(:struct :enum))
        (setf (info item :adt) (install-adt item))))
    (dolist (item items)
      (when (eq (car item) :use) (declare-use item)))
    (dolist (item items)
      (when (eq (car item) :trait) (declare-trait-members item)))
    (dolist (item items)
      (when (and (eq (car item) :impl) (getf (cdr item) :trait))
        (declare-trait-impl-shell item)))
    (dolist (item items) (declare-signatures item))
    (finish-traits items)
    items))

;;; ------------------------------------------------------------------
;;; Finishing a body: default the literals, run the deferred checks

(defun finish-inference ()
  (dolist (v *tvs*)
    (unless (tv-ref v)
      (case (tv-kind v)
        (:int (setf (tv-ref v) :i32))
        (:float (setf (tv-ref v) :f64)))))
  (dolist (check (reverse *deferred*)) (funcall check))
  (loop for (node ty negated) in *int-literals*
        do (let ((ty (prune ty)) (value (second node)))
             (when (and (int-type-p ty)
                        (> value (if (and negated (int-signed-p ty))
                                     (1+ (int-max ty))
                                     (int-max ty))))
               (rust-error node "literal out of range for `~A`" (type-string ty)))))
  (setf *tvs* nil *deferred* nil *int-literals* nil))

(defun known-type (node &optional (ty (ty-of node)))
  "NODE's fully resolved type; an error if inference never pinned it down."
  (let ((ty (resolve ty)))
    (when (type-vars-in ty)
      (rust-error node "type annotations needed: I could only infer `~A` here" (type-string ty)))
    ty))

;;; ------------------------------------------------------------------
;;; Patterns

(defun peel-for-pattern (ty mode)
  "Match ergonomics: look through references, adjusting the binding mode."
  (let ((ty (prune ty)))
    (loop while (member (type-head ty) '(:ref :box))
          do (when (eq (car ty) :ref)
               (setf mode (cond ((eq mode :ref) :ref) ((second ty) :ref-mut) (t :ref))))
             (setf ty (prune (if (eq (car ty) :ref) (third ty) (second ty)))))
    (values ty mode)))

(defun resolve-adt-path (segs where &key (want :any))
  "Resolve a path naming a struct, or an enum variant.
Returns (values adt variant-or-nil), or NIL if SEGS names neither."
  (declare (ignorable where want))
  (flet ((type-named (name)
           (if (string= name "Self")
               (adt-of *self-type*)
               (let ((alias (alias-type name)))
                 (if alias (adt-of alias) (find-type-def name))))))
    (let ((n (length segs)))
      (cond ((= n 1)
             (let ((adt (type-named (first segs))))
               (if (and adt (eq (adt-kind adt) :struct))
                   (values adt nil)
                   ;; a variant that `use` brought into scope
                   (imported-variant (first segs)))))
            (t
             (let* ((adt (type-named (nth (- n 2) segs)))
                    (variant (and adt (eq (adt-kind adt) :enum)
                                  (find (car (last segs)) (adt-variants adt)
                                        :key #'variant-name :test #'string=))))
               (and variant (values adt variant))))))))

(defun builtin-variant (segs)
  "Some / None / Ok / Err, optionally qualified."
  (let ((name (car (last segs))) (head (and (cdr segs) (nth (- (length segs) 2) segs))))
    (cond ((and (member name '("Some" "None") :test #'string=) (member head '(nil "Option") :test #'equal))
           (if (string= name "Some") :some :none))
          ((and (member name '("Ok" "Err") :test #'string=) (member head '(nil "Result") :test #'equal))
           (if (string= name "Ok") :ok :err)))))

(defun check-subpatterns (pat pats field-types mode what)
  "Check tuple-like sub-patterns against FIELD-TYPES, honouring one `..`."
  (let* ((rest-pos (position :p-rest pats :key #'car))
         (n (length field-types)))
    (when (and rest-pos (find :p-rest pats :key #'car :start (1+ rest-pos)))
      (rust-error pat "`..` can only be used once per pattern"))
    (unless (if rest-pos (<= (1- (length pats)) n) (= (length pats) n))
      (rust-error pat "this pattern has ~D field~:P, but ~A has ~D"
                  (- (length pats) (if rest-pos 1 0)) what n))
    (let ((indices (if rest-pos
                       (append (loop for i below rest-pos collect i)
                               (list nil)
                               (loop for i from (- n (- (length pats) rest-pos 1)) below n collect i))
                       (loop for i below n collect i))))
      (setf (info pat :indices) indices)
      (loop for p in pats for i in indices
            do (when i (check-pattern p (nth i field-types) mode))))))

(defun rest-pattern-p (pat)
  "`..` or `name @ ..`, the part of a slice pattern that takes any number of elements."
  (or (eq (car pat) :p-rest)
      (and (eq (car pat) :p-bind) (equal (fifth pat) '(:p-rest)))))

(defun check-pattern (pat ty &optional (mode :move))
  "Check PAT against a value of type TY, binding its variables into *SCOPE*."
  (setf (ty-of pat) ty (info pat :mode) mode)
  (ecase (car pat)
    (:p-wild nil)
    (:p-rest (rust-error pat "`..` is only allowed inside tuple, slice and struct patterns"))
    (:p-bind
     (destructuring-bind (name mut by-ref sub) (cdr pat)
       (cond
         ;; a bare identifier that names a unit variant, unit struct or const
         ((and (not mut) (not by-ref) (not sub) (not (lookup-var name))
               (or (eq (builtin-variant (list name)) :none)
                   (let ((adt (find-type-def name)))
                     (and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :unit)))
                   (let ((g (find-global name))) (and g (eq (gvar-kind g) :const)))
                   (imported-variant name)))
          (let ((path (list :p-path (list name))))
            (setf (gethash path *locs*) (node-loc pat))
            (setf (info pat :as-path) path)
            (check-pattern path ty mode)))
         (t
          (let* ((mode (or by-ref mode))
                 (var-type (ecase mode
                             (:move ty)
                             (:ref (list :ref nil ty))
                             (:ref-mut (list :ref t ty)))))
            (when sub (check-pattern sub ty mode))
            (setf (info pat :var) (bind-var name var-type mut)
                  (info pat :mode) mode))))))
    (:p-lit
     (multiple-value-bind (inner) (peel-for-pattern ty mode)
       (let ((lit (second pat)))
         (if (eq (car lit) :lit-str)
             (progn (check-expr lit)
                    (unless (member inner '(:str :string))
                      (must-unify pat ty (str-ref))))
             (check-expr lit inner)))))
    (:p-range
     (let ((inner (peel-for-pattern ty mode)))
       (when (second pat) (check-expr (second pat) inner))
       (when (third pat) (check-expr (third pat) inner))))
    (:p-ref
     (let ((inner (fresh)))
       (must-unify pat ty (list :ref (second pat) inner))
       (check-pattern (third pat) inner :move)))
    (:p-or
     (let ((before *scope*))
       (check-pattern (first (second pat)) ty mode)
       (let ((first-vars (ldiff *scope* before)))
         (dolist (alt (rest (second pat)))
           (let ((*scope* before) (*or-vars* first-vars))
             (check-pattern alt ty mode))))))
    (:p-tuple
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (let ((pats (second pat)))
         (when (tv-p inner)
           (when (find :p-rest pats :key #'car)
             (rust-error pat "type annotations needed for a tuple pattern with `..`"))
           (must-unify pat inner (tuple-type (loop repeat (length pats) collect (fresh))))
           (setf inner (prune inner)))
         (unless (or (eq (type-head inner) :tuple) (and (eq inner :unit) (null pats)))
           (type-mismatch pat ty (tuple-type (loop repeat (length pats) collect (fresh)))))
         (check-subpatterns pat pats (if (eq inner :unit) nil (cdr inner)) mode "the tuple"))))
    (:p-slice
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (let* ((pats (second pat))
              (rest (position-if #'rest-pattern-p pats))
              (fixed (- (length pats) (if rest 1 0))))
         (when (and rest (find-if #'rest-pattern-p pats :start (1+ rest)))
           (rust-error pat "`..` can only be used once per slice pattern"))
         (when (tv-p inner)
           (rust-error pat "type annotations needed: the type matched by this slice pattern must be known"))
         (unless (member (type-head inner) '(:slice :vec :array))
           (rust-error pat "expected an array or slice, found `~A`" (type-string ty)))
         (let ((elt (second inner))
               (len (and (eq (car inner) :array) (third inner))))
           (when (and len (if rest (> fixed len) (/= fixed len)))
             (rust-error pat "pattern requires ~D element~:P but the array has ~D" fixed len))
           (setf (info pat :rest) rest
                 (info pat :array) (and len t))
           (loop for p in pats
                 for i from 0
                 do (cond ((not (eql i rest)) (check-pattern p elt mode))
                          ((eq (car p) :p-bind)
                           ;; rest @ ..  binds what the others leave over
                           (let ((rest-type (if (and len (eq mode :move))
                                                (list :array elt (- len fixed))
                                                (list :ref nil (list :slice elt)))))
                             (setf (ty-of p) rest-type
                                   (info p :mode) mode
                                   (info p :var) (bind-var (second p) rest-type (third p)))))))))))
    (:p-path
     (multiple-value-bind (inner) (peel-for-pattern ty mode)
       (let* ((segs (second pat)) (builtin (builtin-variant segs)))
         (cond ((eq builtin :none)
                (must-unify pat inner (list :option (fresh)))
                (setf (info pat :kind) :none))
               (t
                (multiple-value-bind (adt variant) (resolve-adt-path segs pat)
                  (cond (variant
                         (unless (eq (variant-style variant) :unit)
                           (rust-error pat "`~{~A~^::~}` has fields; match it with `(..)` or `{ .. }`" segs))
                         (must-unify pat inner (list :adt (adt-sym adt)))
                         (setf (info pat :kind) :variant (info pat :variant) variant))
                        (adt
                         (must-unify pat inner (list :adt (adt-sym adt)))
                         (setf (info pat :kind) :unit-struct))
                        (t
                         (let ((g (and (null (cdr segs)) (find-global (first segs)))))
                           (unless g (rust-error pat "cannot find `~{~A~^::~}` in this scope" segs))
                           (must-unify pat inner (gvar-type g))
                           (setf (info pat :kind) :const (info pat :gvar) g))))))))))
    (:p-tuple-struct
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (let* ((segs (second pat)) (pats (third pat)) (builtin (builtin-variant segs)))
         (case builtin
           (:some (let ((a (fresh)))
                    (must-unify pat inner (list :option a))
                    (setf (info pat :kind) :some)
                    (check-subpatterns pat pats (list a) mode "`Some`")))
           ((:ok :err)
            (let ((a (fresh)) (b (fresh)))
              (must-unify pat inner (list :result a b))
              (setf (info pat :kind) builtin)
              (check-subpatterns pat pats (list (if (eq builtin :ok) a b)) mode "the variant")))
           (t
            (multiple-value-bind (adt variant) (resolve-adt-path segs pat)
              (unless adt (rust-error pat "cannot find tuple struct or variant `~{~A~^::~}`" segs))
              (must-unify pat inner (list :adt (adt-sym adt)))
              (let ((style (if variant (variant-style variant) (adt-style adt)))
                    (fields (if variant (variant-fields variant) (adt-fields adt))))
                (unless (eq style :tuple)
                  (rust-error pat "`~{~A~^::~}` is not a tuple struct or tuple variant" segs))
                (setf (info pat :kind) (if variant :variant :struct)
                      (info pat :variant) variant
                      (info pat :fields) fields)
                (check-subpatterns pat pats (mapcar #'field-type fields) mode
                                   (format nil "`~{~A~^::~}`" segs)))))))))
    (:p-struct
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (destructuring-bind (segs field-pats has-rest) (cdr pat)
         (multiple-value-bind (adt variant) (resolve-adt-path segs pat)
           (unless adt (rust-error pat "cannot find struct or variant `~{~A~^::~}`" segs))
           (must-unify pat inner (list :adt (adt-sym adt)))
           (let ((fields (if variant (variant-fields variant) (adt-fields adt))))
             (setf (info pat :kind) (if variant :variant :struct)
                   (info pat :variant) variant)
             (loop for (fname fpat) in field-pats
                   do (let ((field (find fname fields :key #'field-name :test #'string=)))
                        (unless field
                          (rust-error fpat "`~{~A~^::~}` has no field named `~A`" segs fname))
                        (setf (info fpat :field) field)
                        (check-pattern fpat (field-type field) mode)))
             (unless has-rest
               (let ((missing (remove-if (lambda (f) (assoc (field-name f) field-pats :test #'string=))
                                         fields)))
                 (when missing
                   (rust-error pat "pattern does not mention field~P ~{`~A`~^, ~}; add `..` to ignore ~:*~:*~[~;it~:;them~]"
                               (length missing) (mapcar #'field-name missing))))))))))))

;;; ------------------------------------------------------------------
;;; Statements and blocks

(defun check-statement (stmt)
  "Check one statement. Returns true if it diverges (never completes)."
  (ecase (car stmt)
    (:item nil)
    (:expr (eq (prune (check-expr (second stmt))) :never))
    (:let
     (destructuring-bind (pat syn init else-block) (cdr stmt)
       (let ((ty (if syn (resolve-type syn) (fresh)))
             (repl-level *repl-level*))
         (when init
           (let ((*repl-level* (and repl-level t)))
             (check-expr init ty)))
         (when else-block
           (let ((*repl-level* (and repl-level t)))
             (unless (eq (prune (check-expr else-block)) :never)
               (rust-error else-block "the `else` block of `let ... else` must diverge (return, break, panic...)"))))
         (check-pattern pat ty)
         (when (and (null init) (eq (car pat) :p-bind) (info pat :var))
           (setf (var-mut (info pat :var)) (or (var-mut (info pat :var)) :late)))
         (and init (eq (prune (ty-of init)) :never)))))))

(defun check-block-contents (stmts tail expected)
  "Returns the type of a block's contents."
  (let ((diverges nil))
    (dolist (stmt stmts)
      (when (check-statement stmt) (setf diverges t)))
    (cond (tail (let ((ty (check-expr tail expected)))
                  (if diverges :never ty)))
          (diverges :never)
          (t :unit))))
