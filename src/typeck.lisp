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
(defvar *closure-depth* 0 "How many closures the code being checked is inside.")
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

(defstruct lp
  label kind result (breaks 0)
  ctx                                   ; the macro expansions that wrote the label: see FIND-LOOP
  ribs)                                 ; what *MACRO-RIBS* was where the loop begins

(defun ty-of (node) (gethash node *node-types*))
(defun (setf ty-of) (ty node) (setf (gethash node *node-types*) ty))
(defun info (node key) (getf (gethash node *node-info*) key))
(defun (setf info) (value node key)
  ;; what is noted about a `Pair<_>` whose type arguments are still being
  ;; inferred is put right once they are known: see SETTLE-VIEWS
  (when (and (listp *view-infos*) (view-object-p value))
    (push (cons node key) *view-infos*))
  (note-chosen value)                   ; an impl whose function is called here is in use
  (setf (getf (gethash node *node-info*) key) value))

(defvar *scope-bounds* nil
  "The BOUNDs on the type parameters in scope, while a generic item is declared.")
(defvar *declaring* nil "True during the declaration phases of a compilation.")
(defvar *reinstantiate* nil
  "During the declaration phases: (new-template . types) for the impls made
from a template that has just been redefined.")

(defun source-context ()
  "Where the text being compiled comes from, and where in the crate it is
written. A template is compiled long after it is read: what goes wrong then
is reported against its own text, and its names mean what they mean in its
own module."
  (list *source-text* *source-name* *line-offset* *module* *block-uses*))

(defmacro with-source-context ((context) &body body)
  `(destructuring-bind (*source-text* *source-name* *line-offset* &optional *module* *block-uses*)
       (or ,context (source-context))
     ,@body))

(defmacro with-generic-scope ((item &optional (params (gensym)) (bounds (gensym))) &body body)
  "Run BODY with the type parameters of ITEM in scope. PARAMS is bound to
their names and BOUNDS to what they have to implement: see GENERIC-SCOPE."
  (let ((env (gensym "ENV")))
    `(multiple-value-bind (,env ,params ,bounds) (generic-scope ,item)
       (declare (ignorable ,params ,bounds))
       (let ((*type-env* (append ,env *type-env*))
             (*scope-bounds* (append ,bounds *scope-bounds*)))
         ,@body))))

(defun rust-warn (where fmt &rest args)
  (let ((loc (node-loc where)))
    (push (format nil "warning: ~?~@[~%  --> ~{~A~^:~}~]" fmt args
                  (and loc (remove nil (list *source-name* (+ (car loc) *line-offset*) (cdr loc)))))
          *warnings*)))

(defvar *move-errors* :signal
  "What is done with a use of a moved value, when one is found: see
moves.lisp. A cons whose CAR is the list of the errors found so far, which
are reported together once the whole program has been checked; or :SIGNAL,
and the first is signalled there and then, as any other compile error is.")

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

(defun ref-depth (ty)
  "How many references deep TY is: 2 for `&&T`."
  (loop for inner = (prune ty) then (prune (third inner))
        while (ref-type-p inner)
        count t))

(defun coerce-to (node actual expected)
  "Require the expression NODE, of type ACTUAL, to fit where EXPECTED is
wanted. A coercion that changes how the value is represented is noted in
NODE's info under :COERCE, for GEN to carry out."
  (let ((a (prune actual)) (x (prune expected)))
    (cond ((eq a :never) t)
          ((and (ref-type-p a) (ref-type-p x))
           (let ((am (second a)) (xm (second x))
                 (ai (prune (third a))) (xi (prune (third x))))
             ;; a `&mut` where a reference is asked for by name is not given
             ;; away: what it refers to is lent anew, as by `&mut *r`, or by
             ;; `&*r` if a `&` is what is wanted. (Nothing is done about that
             ;; at run time: the borrow checker is told.)
             (when am
               (setf (info node :reborrow) (if xm :mut :shared)))
             ;; &&T -> &T: a reference to a shared reference does where the
             ;; reference itself is wanted, and at run time is the same thing
             (unless (or (tv-p xi) (member (type-head xi) '(:dyn :iter)))
               (loop while (and (ref-type-p ai) (not (second ai))
                                (> (ref-depth ai) (ref-depth xi)))
                     do (setf ai (prune (third ai))
                              ;; (what is taken is the inner reference, which
                              ;; was not lent what the outer one was: the
                              ;; borrow checker is told so)
                              (info node :seen-as) x)))
             ;; &Rc<T> -> &T: what the Rc points at does where a reference to
             ;; it is wanted, and so does what a guard has borrowed; a `&mut
             ;; RefMut<T>` where a `&mut T` is. (Not where a trait object is:
             ;; that is made of the Rc, if the trait is implemented for it,
             ;; and of nothing if not.) And no further than is wanted: a
             ;; `&Ref<Rc<T>>` is looked through once where a `&Rc<T>` is.
             (loop for layers from 1
                   while (and (pointee ai) (not (tv-p xi))
                              (not (and (pointee xi) (eq (second xi) (second ai))))
                              (not (member (type-head xi) '(:dyn :iter))))
                   do (when (and xm (not (mut-guard-p ai)))
                        (type-mismatch node x a))
                      (setf ai (prune (pointee ai))
                            (info node :coerce) (list :deref a (and xm t) layers)))
             (cond ((and xm (not am)) (type-mismatch node x a))
                   ((and (eq xi :str) (eq ai :string)))             ; &String -> &str
                   ((and (eq xi :path) (eq ai :path-buf)))          ; &PathBuf -> &Path
                   ((and (eq xi :os-str) (eq ai :os-string)))       ; &OsString -> &OsStr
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
          ((and (ref-type-p a)          ; &F is callable where F is: apply(&f), feed(&mut f)
                (eq (type-head x) :fn)
                (eq (type-head (peel a)) :fn)
                (unify (peel a) x))
           ;; (what is kept there is the reference, and not what the closure owns)
           (setf (info node :coerce) (list :lent-fn)))
          ;; T -> impl Trait, Box<T> -> Box<dyn Trait>
          ((and (member (type-head x) '(:dyn :iter)) (unsize-coercion node a x)))
          ((and (eq (type-head x) :box) (eq (type-head a) :box)
                (member (type-head (prune (second x))) '(:dyn :iter))
                (unsize-coercion node (prune (second a)) (prune (second x)))))
          ((unify a x))
          (t (type-mismatch node x a)))))

(defvar *call-site* nil
  "(node . type arguments): the expression being checked, with the types its
turbofish gave once the checker of a call has worked them out. A method with
type parameters of its own that is found for it is used there.")

(defun check-expr (node &optional expected hint)
  "Infer the type of the expression NODE. With EXPECTED, NODE is also required
to fit that type (after coercion). HINT merely guides inference: the types of
literals, closures and so on. Returns NODE's own type."
  (when (gethash node *poisoned*)
    ;; a macro call that wrote nothing, of which enough has been said: what
    ;; type it was to have is anybody's guess, and so is what is wrong with
    ;; the rest because of it
    (setf *tainted* t)
    (return-from check-expr (setf (ty-of node) (or expected (fresh)))))
  (let* ((checker (or (and (consp node) (keywordp (car node)) (get (car node) 'checker))
                      (rust-error node "this is not an expression I understand: ~S" node)))
         (ty (let ((*repl-level* (and *repl-level* t))
                   (*call-site* (list node)))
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

(defvar *macro-ribs* '()
  "The macros that are defined among the statements of the blocks being
checked, the latest first: each (macro . scope), with SCOPE what *SCOPE* was
where the macro is defined.")

(defun written-by-p (ctx macro)
  "Is the last of the expansions CTX one of MACRO?"
  (and ctx (eq (expansion-macro (car (last ctx))) macro)))

(defun lookup-var (name &optional ctx)
  "The variable that NAME means here, if it means one. CTX is the macro
expansions that wrote the name, the latest last: none, for a name of the
program's own text. A name means a variable only if the same expansions
wrote both: so what a macro declares for itself and what its caller declares
are two variables, though they be spelled alike.

But a macro that is defined among the statements of a block may name the
variables that are there where it is defined. So, going outwards from here
through the variables in scope, where the definition of the macro that wrote
NAME is passed, NAME is from there on the name that the definition has in it:
one that the last of those expansions did not write."
  (flet ((pass-definitions (scope)
           (loop for (macro . defined) in *macro-ribs*
                 do (when (and (eq defined scope) (written-by-p ctx macro))
                      (setf ctx (butlast ctx))))))
    (or (loop for scope on *scope*
              do (pass-definitions scope)
                 (let ((var (car scope)))
                   (when (and (string= (var-name var) name) (equal (var-ctx var) ctx))
                     (return var))))
        (and *repl-level*
             (progn
               (pass-definitions nil)
               ;; a macro that was defined at the prompt may name the
               ;; variables of the prompt, whenever they were declared
               (loop while (and ctx (rmacro-prompt (expansion-macro (car (last ctx)))))
                     do (setf ctx (butlast ctx)))
               (null ctx))
             (gethash name (crate-repl-vars *crate*))))))

(defun bind-var (name type mut &optional ctx)
  "Declare the variable NAME, whose name the macro expansions CTX wrote."
  (let ((existing (and *or-vars*
                       (find-if (lambda (v) (and (string= (var-name v) name) (equal (var-ctx v) ctx)))
                                *or-vars*))))
    (cond (existing
           (unless (unify (var-type existing) type)
             (rust-error nil "variable `~A` is bound with different types in the alternatives of an or-pattern" name))
           existing)
          (t
           (let* ((sym (local-symbol name))
                  ;; two Rust names must never share one Lisp variable: and a
                  ;; name of a macro's own is another name than its caller's.
                  ;; Nor may this variable have the Lisp name of one that it
                  ;; hides, if a macro was defined in between: for what that
                  ;; macro writes still means the hidden one.
                  (sym (if (or (and ctx *repl-level*)
                               (find-if (lambda (v)
                                          (and (eq (var-sym v) sym)
                                               (or (string/= (var-name v) name)
                                                   (not (equal (var-ctx v) ctx))
                                                   (and (not (eq *repl-level* :top))
                                                        (loop for (nil . defined) in *macro-ribs*
                                                              thereis (member v defined))))))
                                        *scope*))
                           (make-symbol (symbol-name sym))
                           sym))
                  ;; a variable of the prompt lives in its symbol's value cell,
                  ;; and we may only use the cells of our own symbols
                  (sym (if (and (eq *repl-level* :top)
                                (not (eq (symbol-package sym) (crate-package *crate*))))
                           (make-symbol (symbol-name sym))
                           sym))
                  ;; (what a macro declares for itself at the prompt is
                  ;; gone with the line that called it)
                  (var (make-var :name name :sym sym :type type :mut mut :ctx ctx
                                 :kind (if (and (eq *repl-level* :top) (null ctx)) :repl :local)
                                 :depth *closure-depth*)))
             (when (eq (var-kind var) :repl) (push var *new-repl-vars*))
             (push var *scope*)
             var)))))

;;; ------------------------------------------------------------------
;;; Syntactic types -> types

(defvar *lengths-being-worked-out* '()
  "The `const` items whose values are being worked out as array lengths, the
innermost first.")

(defun const-item-at (segs)
  "The `const` item that the path SEGS names where it is written, if it names
one: whether or not it has been declared yet."
  (multiple-value-bind (binding rest) (walk-path segs (here) :value :frames (frames))
    (and binding (null rest) (eq (binding-kind binding) :const) (binding-item binding))))

(defun const-usize (expr)
  "Evaluate a constant expression used as an array length."
  (flet ((fail () (rust-error expr "array lengths must be integer constants")))
    (case (car expr)
      (:lit-int (second expr))
      (:path
       (let* ((segs (second expr))
              (item (and *crate* (not (folded-p (first segs))) (const-item-at segs)))
              (g (and (null item) (null (cdr segs)) (find-global (first segs)))))
         (cond (item
                ;; a constant of the program's, which may be declared further on: its
                ;; value, as it is written where the constant is
                (when (member item *lengths-being-worked-out*)
                  (rust-error expr "cycle detected when evaluating the constant `~A`"
                              (shown-name (getf (cdr item) :name))))
                (let ((*lengths-being-worked-out* (cons item *lengths-being-worked-out*)))
                  (with-item-scope (item)
                    (const-usize (getf (cdr item) :value)))))
               ((and g (gvar-value g)) (const-usize (gvar-value g)))
               ;; u64::BITS, and the like
               (t (multiple-value-bind (type value) (builtin-const segs)
                    (if (and type (integerp value)) value (fail)))))))
      (:binary (let ((a (const-usize (third expr))) (b (const-usize (fourth expr))))
                 (case (second expr)
                   (:add (+ a b)) (:sub (- a b)) (:mul (* a b))
                   (:div (if (zerop b) (fail) (truncate a b)))
                   (:rem (if (zerop b) (fail) (rem a b)))
                   (:shl (ash a b)) (:shr (ash a (- b)))
                   (:bit-and (logand a b)) (:bit-or (logior a b)) (:bit-xor (logxor a b))
                   (t (fail)))))
      (:cast (const-usize (second expr)))
      (t (fail)))))

(defstruct generic-alias
  "type Name<T, U> = ...: what the alias stands for depends on its arguments."
  name params syntax
  context)                              ; where it is written: see SOURCE-CONTEXT

(defvar *aliases-being-expanded* '()
  "The aliases with parameters that are being written out, innermost first.")

(defvar *aliases-being-declared* '()
  "The `type` items that are being declared, innermost first.")

(defun declare-alias (item)
  "ITEM is `type Name = ...;`: say what Name stands for. Once for an item, in
the module that the item is written in."
  (unless (info item :declared)
    (when (member item *aliases-being-declared*)
      (rust-error item "cycle detected when expanding type alias `~A`"
                  (shown-name (getf (cdr item) :name))))
    (let ((*aliases-being-declared* (cons item *aliases-being-declared*))
          (name (getf (cdr item) :name))
          (params (getf (cdr item) :params))
          (syntax (getf (cdr item) :type)))
      (with-item-scope (item)
        (let ((*type-env* nil) (*self-type* nil))
          (cond (params
                 (set-table (crate-aliases *crate*) name
                            (make-generic-alias :name name :params params :syntax syntax
                                                :context (source-context)))
                 (alias-type (marked name) nil item)) ; a mistake in it is reported here, not where it is used
                (t
                 (set-table (crate-aliases *crate*) name (resolve (resolve-type syntax)))))))
      (setf (info item :declared) t))))

(defun alias-at (name)
  "The alias that NAME means here, if it means one: what it stands for, or a
GENERIC-ALIAS. While the items of a program are being declared, that may be
one that is written further on, which is declared now."
  (let ((key (scoped name :type)))
    (when key
      (or (gethash key (crate-aliases *crate*))
          (and *declaring*
               (let ((binding (binding-at key :type)))
                 (when (and binding (eq (binding-kind binding) :alias)
                            (not (info (binding-item binding) :declared)))
                   (declare-alias (binding-item binding))
                   (values (gethash key (crate-aliases *crate*))))))))))

(defun alias-type (name &optional args where)
  "The type that the alias NAME stands for, given the type arguments ARGS.
NIL if there is no such alias."
  (let ((alias (alias-at name)))
    (cond ((not (generic-alias-p alias)) alias)
          ((member alias *aliases-being-expanded*)
           (rust-error where "cycle detected when expanding type alias `~A`"
                       (shown-name (generic-alias-name alias))))
          (t
           (let ((params (generic-alias-params alias))
                 (*aliases-being-expanded* (cons alias *aliases-being-expanded*))
                 (env '()))
             (when (> (length args) (length params))
               (rust-error where "`~A` takes ~D type argument~:P, but ~D were given"
                           (shown-name (generic-alias-name alias)) (length params) (length args)))
             ;; the alias is written out again with its arguments in place; one
             ;; that is left out is its default, or else whatever fits. What
             ;; it is written with means what it means where the alias is.
             (destructuring-bind (&optional text file offset *module* *block-uses*)
                 (generic-alias-context alias)
               (declare (ignore text file offset))
               (loop for (param default) in params
                     for i from 0
                     do (push (cons param
                                    (cond ((nth i args))
                                          (default (let ((*type-env* env) (*self-type* nil))
                                                     (resolve-type default)))
                                          (t (fresh))))
                              env))
               (let ((*type-env* env) (*self-type* nil))
                 (resolve-type (generic-alias-syntax alias)))))))))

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

;;; What a `use` brings into scope is found by modules.lisp, which knows
;;; where each `use` is written. These say what that means here.

(defun imported-variant (name)
  "If a `use` brought an enum variant into scope under NAME: (values adt variant).
The enum may be the program's, or one of the standard library's: `Equal`, after
`use std::cmp::Ordering::Equal;` or `use std::cmp::Ordering::*;`."
  (let ((binding (and *crate* (stringp name) (not (folded-p name)) (scope-lookup name :value))))
    (cond ((and binding (eq (binding-kind binding) :variant))
           (let* ((adt (gethash (binding-key binding) (crate-types *crate*)))
                  (variant (and adt (find (binding-variant binding) (adt-variants adt)
                                          :key #'variant-name :test #'string=))))
             (and variant (values adt variant))))
          ((and *crate* (stringp name) (not (folded-p name))
                (or (null binding) (eq (binding-kind binding) :library)))
           (dolist (full (import-expansions (list name)))
             (let* ((adt (and (cddr full) (library-type-at (butlast full))))
                    (variant (and adt (eq (adt-kind adt) :enum)
                                  (find (car (last full)) (adt-variants adt)
                                        :key #'variant-name :test #'string=))))
               (when variant (return (values adt variant)))))))))

(defun import-expansions (segs)
  "The paths in the standard library that SEGS, as written, may stand for by
way of a `use`: what its first name was imported as, and then SEGS in each
module that was imported whole. `use std::mem::swap as exchange;` makes
`exchange` mean `std::mem::swap`; `use std::f64::consts::*;` makes `PI` mean
`std::f64::consts::PI`, if there is such a thing."
  (let ((named (and (not (folded-p (first segs))) (library-import (first segs))))
        (found '()))
    (when named (push (append named (rest segs)) found))
    (dolist (module (library-globs))
      (push (append module segs) found))
    (nreverse found)))

(defun imported-path (segs)
  "SEGS as written, or the path its first name was imported as."
  (let ((named (and *crate* segs (not (folded-p (first segs))) (library-import (first segs)))))
    (if named (append named (rest segs)) segs)))

(defun imported-module (name)
  "The module of the standard library that NAME was imported from by name,
if it was: \"sync\", after `use std::sync::Weak;`."
  (let ((path (and *crate* name (not (folded-p name)) (library-import name))))
    (and (cddr path) (nth (- (length path) 2) path))))

(defun parameter-defaults (adt from args)
  "The defaults of the type parameters of the generic definition ADT, from
the one numbered FROM on, given the arguments ARGS for the ones before: a list
as long as its parameters, with NIL where there is no default."
  (destructuring-bind (&optional item crate) (get (adt-sym adt) 'generic-definition)
    (let ((env '()) (types '()))
      (loop for (name nil default) in (and item (getf (cdr item) :generics))
            for i from 0
            do (let ((ty (cond ((< i from) (nth i args))
                               (default (let ((*crate* crate) (*type-env* env) (*self-type* nil)
                                              (*module* (getf (cdr item) :module))
                                              (*block-uses* (getf (cdr item) :frames)))
                                          (resolve (resolve-type default)))))))
                 (push ty types)
                 (when ty (push (cons name ty) env))))
      (nreverse types))))

(defun iterator-item (ty name syn)
  "What TY yields, given that it stands inside NAME<..>, one of the standard
library's own names for an iterator: std::iter::Rev<I>, Chain<A, B>, ..."
  (let ((item (fresh)))
    (unless (unify ty (list :iter item))
      (rust-error syn "`~A<..>` is made from an iterator, and `~A` is not one" name (type-string ty)))
    item))

(defun resolve-type (syn)
  (ecase (car syn)
    (:t-ref (list :ref (second syn) (resolve-type (third syn))))
    (:t-tuple (tuple-type (mapcar #'resolve-type (second syn))))
    (:t-array (list :array (resolve-type (second syn)) (const-usize (third syn))))
    (:t-slice (list :slice (resolve-type (second syn))))
    (:t-fn (list* :fn (mapcar #'resolve-type (second syn)) (resolve-type (third syn))
                  (fn-trait-mark (fourth syn))))
    (:t-never :never)
    (:t-infer (fresh))
    (:t-dyn (resolve-dyn-type syn))
    (:t-qpath
     (destructuring-bind (self-syn trait-syn name) (cdr syn)
       (let ((self-type (resolve-type self-syn)))
         (or (projection self-type name (and trait-syn (trait-named trait-syn)) syn)
             (rust-error syn "cannot find the associated type `~A` of `~A`" name (type-string self-type))))))
    (:t-binding
     (rust-error syn "`~A = ...` only means something in a trait bound such as `impl Iterator<Item = u32>`"
                 (second syn)))
    (:t-path (resolve-path-type syn))))

(defun type-name-known-p (name)
  "Does NAME, alone, name a type here: one of the crate's, or one of the
standard library's? (What else may be wrong with writing it alone is not
asked.)"
  (let ((*move-errors* (list nil)) (*tainted* nil) (*tvs* *tvs*))
    (handler-case (progn (resolve-type (list :t-path (list name)))
                         (null (car *move-errors*)))
      (rust-compile-error () t))))

(defparameter *prelude-traits*
  '("AsMut" "AsRef" "Clone" "Copy" "Default" "DoubleEndedIterator" "Drop" "Eq"
    "ExactSizeIterator" "Extend" "Fn" "FnMut" "FnOnce" "From" "FromIterator" "Into"
    "IntoIterator" "Iterator" "Ord" "PartialEq" "PartialOrd" "Send" "Sized" "Sync"
    "ToOwned" "ToString" "TryFrom" "TryInto" "Unpin")
  "The traits that Rust knows by these names with no `use`: those of its
prelude, in the 2021 edition. Not all of them are known here.")

(defun unresolved-path (written)
  "Nothing is known that the path WRITTEN could mean. If it has several names
and the first is nothing that is known here, that is what is wrong with it:
an error, as rustc words it. (If not, the caller says what it can.) A trait
of the prelude is known to Rust whether or not it is known here: of a path
that starts with one, it is not for this to say that Rust would refuse it."
  (let ((first (first written)))
    (when (and (cdr written)
               (not (folded-p first))
               (not (library-root-p first))
               (not (member first '("Self" "self" "crate" "super") :test #'string=))
               (not (library-import first))
               (null (library-globs))
               (not (member first *prelude-traits* :test #'string=))
               (not (type-name-known-p first)))
      (let ((loc (segment-loc written 0)))
        (when loc
          (error (loc-error loc
                                (format nil "cannot find ~:[module or crate~;type~] `~A` in this scope"
                                        (upper-case-p (char first 0)) first)
                                :code "E0433")))))))

(defun rust-has-no-trait-p (segs)
  "Is the path SEGS, which names no trait that is known here, one name that
Rust knows no trait by either? A trait of the standard library may be known
to Rust and not here: one of its prelude, or one that a `use` brought in."
  (let ((name (first segs)))
    (not (or (cdr segs)
             (member name *prelude-traits* :test #'string=)
             (library-import name)
             (library-globs)))))

(defun no-such-trait (where segs &optional go-on)
  "The path SEGS, where a trait is named at WHERE, names no trait that is
known here: an error. If it is one name that Rust knows no trait by either,
that is said as rustc says it; and with GO-ON it is no more than said, for the
compiler to go on with nothing in the trait's place: => NIL. Of a trait that
Rust may know (see RUST-HAS-NO-TRAIT-P) it is not for this to say that Rust
would refuse it, and nothing can be made of what names it."
  (let ((name (car (last segs))))
    (cond ((not (rust-has-no-trait-p segs))
           (rust-error where "cannot find trait `~A` in this scope" name))
          (go-on
           (coded-error (or (segment-loc segs 0) (node-loc where)) "E0405"
                        "cannot find trait `~A` in this scope" name)
           (setf *tainted* t)
           nil)
          (t (unresolved-name where segs :trait)))))

(defun resolve-path-type (syn)
  "The type that the path SYN names: `Tree`, `orchard::Tree`, `Vec<Tree>`,
`io::Result<()>`, `T::Item`."
  (multiple-value-bind (folded failed) (let ((*path-use* :type)) (fold-path (second syn) :type))
    (when failed
      ;; nothing can be made of it, which has been said: anything will do
      (setf *tainted* t)
      (return-from resolve-path-type (fresh)))
    (let* ((own (folded-p (first folded)))
           (segs (if own folded (imported-path folded))) ; `use std::io::Result;` makes `Result<T>` that one
           (name (car (last segs)))
           (head (and (cdr segs) (nth (- (length segs) 2) segs)))
           (args (mapcar #'resolve-type (third syn)))
           ;; std::result::Result is the standard library's, whatever the
           ;; crate calls `Result`
           (std-path (and (cdr segs) (member (first segs) '("std" "core" "alloc") :test #'string=))))
      (labels ((arg (i) (or (nth i args) (fresh)))
               (arity (n)
                 (when (> (length args) n)
                   (rust-error syn "`~A` takes ~D type argument~:P, but ~D were given"
                               (shown-name name) n (length args))))
               (applied (adt)
                 ;; Pair<i32>; an argument left out is the parameter's default,
                 ;; as in `struct Wrapper<T = i32>`, or else whatever fits
                 (let ((n (length (adt-params adt)))
                       (defaults (and (< (length args) (length (adt-params adt)))
                                      (parameter-defaults adt (length args) args))))
                   (arity n)
                   (list* :adt (adt-sym adt)
                          (loop for i below n
                                collect (or (nth i args) (nth i defaults) (fresh)))))))
        (if own
            ;; a name of your own, which hides the standard library's: the
            ;; path has been folded into the key of what it names
            (let ((key (first segs)))
              (cond ((cdr segs)
                     (rust-error syn "`~{~A~^::~}` is not a type" (second syn)))
                    ((alias-type key args syn))
                    ((own-type key) (applied (own-type key)))
                    ((own-trait key)
                     (rust-error syn "`~A` is a trait, not a type: write `dyn ~:*~A` or `impl ~:*~A`"
                                 (shown-name key)))
                    (t (rust-error syn "expected a type, found `~{~A~^::~}`" (second syn)))))
            (or (and (equal head "Self")   ; Self::Output
                     (or (cdr (assoc (format nil "Self::~A" name) *type-env* :test #'string=))
                         (and *self-type* (projection *self-type* name nil syn))))
                (and (null (cdr segs)) (cdr (assoc name *type-env* :test #'string=)))
                ;; T::Item, for a type parameter T
                (and head (null (cddr segs))
                     (let ((subject (assoc head *type-env* :test #'string=)))
                       (and subject
                            (or (projection (cdr subject) name nil syn)
                                (rust-error syn "cannot find the associated type `~A` of `~A`"
                                            name (type-string (cdr subject)))))))
                (let ((prim (type-name-keyword name))) (and prim (progn (arity 0) prim)))
                ;; Path, OsString, path::Display ...
                (let ((opaque (opaque-type-named name head)))
                  (when (member opaque *dropped-opaque-types*)
                    (setf (crate-drops *crate*) t)) ; see drops.lisp
                  (and opaque (progn (arity 0) opaque)))
                ;; BufReader<File>
                (let ((generic (std-generic-named name (or head (imported-module name)))))
                  (when (or (member (first generic) '(rc weak arc sync-weak sender sync-sender receiver))
                            (member (first generic) *guard-kinds*))
                    (setf (crate-drops *crate*) t)) ; see drops.lisp
                  (and generic
                       (progn (arity (third generic))
                              (list* :std (first generic)
                                     (loop for i below (third generic) collect (arg i))))))
                (io-iterator-type name head #'arity)
                (string-case name
                  ("String" (arity 0) :string)
                  ("str" (arity 0) :str)
                  ("ParseIntError" (arity 0) :parse-int-error)
                  ("ParseFloatError" (arity 0) :parse-float-error)
                  ("Vec" (arity 1) (list :vec (arg 0)))
                  ("Option" (arity 1) (list :option (arg 0)))
                  ("Result"
                   (cond ((and (equal head "fmt") (null args))
                          (list :result :unit :fmt-error)) ; fmt::Result
                         ((equal head "io") (arity 1) (list :result (arg 0) :io-error)) ; io::Result<T>
                         (t (arity 2) (list :result (arg 0) (arg 1)))))
                  ("Box" (arity 1) (list :box (arg 0)))
                  ("Formatter" (arity 0) :formatter)
                  ("Error" (and (equal head "fmt") :fmt-error))
                  ;; the iterators by their own names: std::vec::IntoIter<T>, std::iter::Rev<I> ...
                  ("IntoIter" (arity 1) (list :iter (arg 0)))
                  ("Iter" (arity 1) (list :iter (list :ref nil (arg 0))))
                  ("Chars" (arity 0) (list :iter :char))
                  (("Cycle" "Rev" "Skip" "Take" "StepBy" "Peekable")
                   (arity 1)
                   (list :iter (iterator-item (arg 0) name syn)))
                  ("Enumerate" (arity 1) (list :iter (list :tuple :usize (iterator-item (arg 0) name syn))))
                  ("Chain"
                   (arity 2)
                   (let ((item (iterator-item (arg 0) name syn)))
                     (unless (unify item (iterator-item (arg 1) name syn))
                       (rust-error syn "the two iterators of `Chain<~A, ~A>` yield different things"
                                   (type-string (arg 0)) (type-string (arg 1))))
                     (list :iter item)))
                  ("Zip" (arity 2) (list :iter (list :tuple (iterator-item (arg 0) name syn)
                                                     (iterator-item (arg 1) name syn))))
                  ("Self" (or *self-type* (rust-error syn "`Self` is only available inside an impl or a trait"))))
                (let ((adt (if std-path (library-type-at segs) (gethash name *builtin-types*))))
                  (and adt (applied adt)))
                (and (std-trait name)
                     (rust-error syn "`~A` is a trait, not a type: write `dyn ~:*~A` or `impl ~:*~A`" name))
                (cond ((cdr segs)
                       (unresolved-path (second syn))
                       (rust-error syn "cannot find type `~A` in this scope" name))
                      (t
                       ;; one name that means nothing here: say so, and go on
                       (coded-error (or (segment-loc (second syn) 0) (node-loc syn)) "E0425"
                                    "cannot find type `~A` in this scope" name)
                       (setf *tainted* t)
                       (fresh)))))))))

(defparameter *marker-traits* '("Send" "Sync" "Sized" "Unpin")
  "Bounds that say nothing a garbage-collected, single-threaded Rust needs to know.")

(defun closure-type-among (bound bounds)
  "The type of what BOUND, an `Fn(..)`, an `FnMut(..)` or an `FnOnce(..)`
among BOUNDS, is a bound on. Where `Copy` is another of them there is no more
to say of it than what it takes and gives: it can be passed on and called as
often as you like, for calling a copy of it uses up the copy."
  (let ((ty (resolve-type bound)))
    (if (cl:some (lambda (other)
                   (and (eq (car other) :t-path) (string= (car (last (second other))) "Copy")))
                 bounds)
        (list :fn (second ty) (third ty))
        ty)))

(defun resolve-dyn-type (syn)
  "dyn Shape, impl Shape + Send, impl Fn(i32) -> i32, impl Iterator<Item = T>"
  (destructuring-bind (bounds impl) (cdr syn)
    (let ((traits '()))
      (dolist (bound bounds)
        (unless (member (car bound) '(:t-fn :t-path))
          (rust-error bound "expected the name of a trait here"))
        (when (eq (car bound) :t-fn)    ; a closure type
          (return-from resolve-dyn-type (closure-type-among bound bounds)))
        (let* ((own (own-trait-at (second bound)))
               (name (car (last (second bound)))) (args (third bound)))
          (cond (own
                 (when args
                   (rust-error bound "`~:[dyn~;impl~] ~A<..>` is not supported: a trait object ~
                                      cannot say what a trait's type parameters are"
                               impl name))
                 (pushnew (trait-sym own) traits))
                ((member name *marker-traits* :test #'string=))
                ((member name '("Iterator" "IntoIterator" "DoubleEndedIterator" "ExactSizeIterator")
                         :test #'string=)
                 (let ((item (find-if (lambda (a) (and (eq (car a) :t-binding) (string= (second a) "Item")))
                                      args)))
                   (return-from resolve-dyn-type
                     (list :iter (if item (resolve-type (third item)) (fresh))))))
                (t
                 (let ((trait (or (std-trait (if (string= name "ToString") "Display" name))
                                  (no-such-trait bound (second bound) t)
                                  ;; (which has been said: anything will do in its place)
                                  (return-from resolve-dyn-type (fresh)))))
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
  (let* ((name (getf (cdr item) :name)) ; its key: see modules.lisp
         (sym (claim (global-symbol (lisp-name (key-name name))) :type name item))
         (params (mapcar #'first (getf (cdr item) :generics)))
         (old (gethash name (crate-types *crate*))))
    ;; an earlier compilation made this the name of a trait
    (when (gethash name (crate-traits *crate*))
      (rust-warn item "`~A` was a trait, and is now ~:[an enum~;a struct~]; what was compiled ~
                       with the trait keeps using it until it is compiled again"
                 (shown-name name) (eq (car item) :struct))
      (unset-table (crate-traits *crate*) name))
    ;; (who may name its fields is asked of the item: see FIELD-PRIVATE-P)
    (let ((previous (get sym 'rust-item)))
      (push (lambda () (setf (get sym 'rust-item) previous)) *undo-log*)
      (setf (get sym 'rust-item) item))
    (set-table (crate-types *crate*) name
               (if (and old (equal (adt-params old) params))
                   old
                   (make-adt :name (shown-name name) :sym sym :params params
                             :kind (if (eq (car item) :struct) :struct :enum))))))

(defun adt-description (item &optional instance-of)
  "Phase 2: the full plain-data description of a struct or enum. For a
generic one that is its definition, over its type parameters; INSTANCE-OF,
\(pair :i32), asks for the struct made from it for those type arguments,
which are what the parameters mean in *TYPE-ENV*."
  (let* ((plist (cdr item))
         (name (shown-name (getf plist :name)))
         (lname (if instance-of
                    (type-own-name (cons :adt instance-of))
                    (lisp-name (key-name (getf plist :name)))))
         (sym (global-symbol lname))
         (phantom (and (eq *crate* *std-crate*) (string= name "PhantomData")))
         ;; (the standard library's PhantomData<T> is Copy whatever T is)
         (copy (and (derives-p item "Copy")
                    (or phantom (every #'copy-type-p (rest instance-of)))))
         ;; ... and prints as `PhantomData<f32>`
         (shown (if (and instance-of phantom)
                    (type-string (cons :adt instance-of))
                    name))
         (generic (cond (instance-of (list :instance-of instance-of))
                        ((getf plist :generics)
                         (list :params (mapcar #'first (getf plist :generics))))))
         ;; #[repr(C)], #[repr(u8)]: what std::mem::size_of goes by
         (repr (loop for attr in (getf plist :attrs)
                     when (equal (first attr) "repr") append (rest attr)))
         (generic (if repr (list* :repr repr generic) generic)))
    (flet ((internal (fmt &rest args) (global-symbol (apply #'format nil fmt args))))
      (ecase (car item)
        (:struct
         (list* :name shown :sym sym :kind :struct :style (getf plist :style)
                :copy copy
                :derives (derived-traits item)
                :ctor (internal "%MAKE-~A" lname)
                :fields (field-specs lname name (getf plist :fields) item)
                generic))
        (:enum
         (let ((next-disc 0))
           (list* :name name :sym sym :kind :enum
                 :copy copy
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
                                                    (getf v :fields) item))))
                 generic)))))))

(defun const-int (expr)
  (case (car expr)
    (:lit-int (second expr))
    (:unary (if (eq (second expr) :neg)
                (- (const-int (third expr)))
                (rust-error expr "enum discriminants must be integer literals")))
    (t (rust-error expr "enum discriminants must be integer literals"))))

(defun install-adt (item)
  (let* ((params (mapcar #'first (getf (cdr item) :generics)))
         (description (let ((*type-env* (append (mapcar (lambda (name) (cons name (list :param name)))
                                                        params)
                                                *type-env*)))
                        (adt-description item)))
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
      (set-table (crate-types *crate*) (getf (cdr item) :name) adt)
      (note-generic-definition adt item (and old (not (eq old adt))))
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

(defun iterable-parameter-p (item syn)
  "Is SYN, the type of a parameter of the fn ITEM, anything that can be
looped over: `impl IntoIterator<Item = T>`, or a type parameter of ITEM that
is bounded by IntoIterator? The function itself is then handed an iterator,
which is made where it is called."
  (flet ((into-iterator-p (bound)
           (and (eq (car bound) :t-path)
                (string= (car (last (second bound))) "IntoIterator")
                (not (own-trait-at (second bound))))))
    (case (car syn)
      (:t-dyn (and (third syn) (cl:some #'into-iterator-p (second syn))))
      (:t-path
       (let ((name (and (null (cdr (second syn))) (null (third syn)) (first (second syn)))))
         (and name
              (or (cl:some (lambda (generic)
                             (and (string= (first generic) name)
                                  (cl:some #'into-iterator-p (second generic))))
                           (getf (cdr item) :generics))
                  (cl:some (lambda (clause)
                             (and (equal (first clause) (list :t-path (list name) nil))
                                  (cl:some #'into-iterator-p (second clause))))
                           (getf (cdr item) :where)))))))))

(defun make-signature (item rust-path sym &key self-type extern (kind (if extern :extern :fn)) generic)
  "The signature of the fn ITEM. A type parameter of its own that stands for
a closure or an iterator is simply that type; any other makes the function
generic, which the caller says it is ready for with GENERIC: the signature is
then over (:param ...) types."
  (multiple-value-bind (env type-params bounds) (generic-scope item)
    (when (and type-params (not generic))
      (rust-error item "`~A` cannot have type parameters of its own here (`~A`): only ones that stand ~
                        for closures or iterators, as in `F: Fn(i32) -> i32`, are supported for ~
                        the methods of a trait"
                  rust-path (first type-params)))
    (let* ((plist (cdr item))
           (*self-type* self-type)
           (*type-env* (append env *type-env*))
           (*scope-bounds* (append bounds *scope-bounds*))
           (params (getf plist :params))
           (conv (mapcar (lambda (p)
                           (cond ((into-parameter (second p)) :into)
                                 ((view-parameter (second p)) :view)
                                 ((iterable-parameter-p item (second p)) :iter)))
                         params)))
      (make-fsig :name rust-path :sym sym
                 :conv (and (cl:some #'identity conv) conv)
                 :params (mapcar (lambda (p)
                                   (let ((view (view-parameter (second p))))
                                     (resolve (resolve-type (cond (view (list :t-ref nil view))
                                                                  ((into-parameter (second p)))
                                                                  (t (second p)))))))
                                 params)
                 :param-names (mapcar (lambda (p)
                                        (if (eq (car (first p)) :p-bind) (second (first p)) "_"))
                                      params)
                 :ret (if (getf plist :ret) (resolve (resolve-type (getf plist :ret))) :unit)
                 :self-kind (getf plist :self)
                 :self-type self-type
                 :kind kind
                 :env *type-env*
                 :flow (signature-flow item)))))

(defun note-signature-change (old new item)
  (when (and (fsig-p old)
             (not (equal (list (fsig-all-params old) (fsig-ret old))
                               (list (fsig-all-params new) (fsig-ret new)))))
    (rust-warn item "the signature of `~A` changed:~%    was ~A~%    now ~A~%  ~
functions compiled against the old one keep calling it the old way until they are recompiled"
               (fsig-name new) (fsig-string old) (fsig-string new))))

(defun type-parameter-mentioned (ast names)
  "The first of NAMES, type parameters, that the syntax AST names as a type
or at the head of a path, as in `T::default()`. NIL if it names none."
  (labels ((walk (x)
             (when (consp x)
               (when (and (member (car x) '(:t-path :path))
                          (consp (cdr x)) (consp (second x)) (stringp (first (second x))))
                 (let ((found (find (first (second x)) names :test #'string=)))
                   (when found (return-from type-parameter-mentioned found))))
               (loop for tail on x
                     while (consp tail)
                     do (walk (car tail))))))
    (walk ast)
    nil))

(defun declare-signatures (item)
  "Phase 3: function signatures, constants, statics."
  (let ((plist (cdr item)))
    (ecase (car item)
      (:fn
       (let* ((name (getf plist :name)) ; its key: see modules.lisp
              (lisp (lisp-name (key-name name)))
              (old (gethash name (crate-fns *crate*))))
         (multiple-value-bind (env type-params bounds) (generic-scope item)
           (declare (ignore env))
           (if type-params
               ;; fn largest<T: PartialOrd>(..): a Lisp function for each T it is used with
               (let ((gfn (make-gfn :name name :item item :params type-params :own (length type-params)
                                    :bounds bounds :sig (make-signature item name nil :generic t)
                                    :crate *crate* :source (source-context))))
                 (setf (gfn-env gfn) (fsig-env (gfn-sig gfn)))
                 (replace-template old gfn item)
                 (set-table (crate-fns *crate*) name gfn))
               (let* ((theirs (inherited-function lisp))
                      (sym (claim (global-symbol lisp) :function name item))
                      (sig (make-signature item name sym)))
                 ;; (in the crate's package, which is where Lisp is read: nobody
                 ;; is in a module's to be surprised by it)
                 (when (and theirs (eq (here-package) (crate-package *crate*)))
                   (let ((home (symbol-package theirs)))
                     (rust-warn item "`fn ~A` takes over the name ~A in the package ~A; ~
                                      to call Lisp's own ~A there, write ~(~A:~A~)"
                                (shown-name name) (symbol-name theirs) (package-name (here-package))
                                (symbol-name theirs)
                                (first (sort (cons (package-name home) (copy-list (package-nicknames home)))
                                             #'< :key #'length))
                                (symbol-name theirs))))
                 (note-signature-change old sig item)
                 (set-table (crate-fns *crate*) name sig))))))
      (:impl
       (when (getf plist :trait)
         (return-from declare-signatures (declare-trait-impl item)))
       (multiple-value-bind (impl-env impl-params impl-bounds) (generic-scope item)
         (let* ((*type-env* (append impl-env *type-env*))
                (*scope-bounds* (append impl-bounds *scope-bounds*))
                (self-type (let ((*self-type* nil)) (resolve (resolve-type (getf plist :type)))))
                (adt (or (and (eq (type-head self-type) :adt) (find-adt (second self-type)))
                         (rust-error item "inherent impls are only supported on your own structs and enums, not on `~A`; ~
                                           to give it methods, implement a trait for it"
                                     (type-string self-type))))
                ;; impl Pair<i32> {..} names its functions after that one struct
                (prefix (if (adt-params adt) (type-own-name self-type) (symbol-name (adt-sym adt))))
                ;; (and they are named where the type is, whatever module the impl is in)
                (package (symbol-package (adt-sym adt))))
           (setf (info item :adt) adt
                 (info item :self-type) self-type)
           (dolist (member (getf plist :items))
             (let* ((mname (getf (cdr member) :name))
                    (path (format nil "~A::~A" (adt-name adt) mname)))
               (ecase (car member)
                 (:fn
                  (multiple-value-bind (env own-params own-bounds) (generic-scope member)
                    (declare (ignore env))
                    (let* ((type-params (append impl-params own-params))
                           (entry
                             (if type-params
                                 ;; impl<T> Stack<T> { fn push(&mut self, item: T) }
                                 (let ((sig (make-signature member path nil :self-type self-type :generic t)))
                                   (make-gfn :name path :item member :params type-params
                                             :own (length own-params)
                                             :bounds (append impl-bounds own-bounds)
                                             :sig sig :env (fsig-env sig) :self-type self-type
                                             :crate *crate* :source (source-context)))
                                 (make-signature
                                  member path
                                  (claim (global-symbol (format nil "~A.~A" prefix (lisp-name mname)) package)
                                         :function (format nil "~A::~A" (type-string self-type) mname)
                                         member)
                                  :self-type self-type))))
                      (setf (info member :sig) entry)
                      (note-privacy entry member)
                      (declare-inherent adt mname entry member))))
                 (:const
                  ;; impl<T> Bag<T> { const LIMIT: usize = 3; }: one constant, whatever T is
                  (when (adt-params adt)
                    (unless (and impl-params
                                 (every (lambda (arg) (eq (type-head arg) :param)) (cddr self-type)))
                      (rust-error member "an associated constant in an impl for one particular `~A`, ~
                                          as `impl ~A` is, is not supported yet: put it in ~
                                          `impl<~{~A~^, ~}> ~A<~{~A~^, ~}>`, or make it an ordinary `const`"
                                  (adt-name adt) (type-string self-type)
                                  (adt-params adt) (adt-name adt) (adt-params adt)))
                    (let ((named (type-parameter-mentioned
                                  (list (getf (cdr member) :type) (getf (cdr member) :value))
                                  impl-params)))
                      (when named
                        (rust-error member "an associated constant that depends on a type parameter, ~
                                            as `~A` does on `~A`, is not supported yet"
                                    mname named))))
                  (let* ((*self-type* self-type)
                         (gvar (make-gvar :name path :kind :const
                                          :sym (global-symbol (format nil "+~A.~A+" (symbol-name (adt-sym adt))
                                                                      (lisp-name mname))
                                                              package)
                                          :type (resolve (resolve-type (getf (cdr member) :type)))
                                          :value (getf (cdr member) :value))))
                    (note-privacy gvar member)
                    (set-table (adt-consts adt) mname gvar)))))))))
      (:extern-lisp
       (dolist (f (getf plist :fns))
         (let* ((name (getf (cdr f) :name))
                (attr (or (attr-named (getf (cdr f) :attrs) "link_name")
                          (attr-named (getf (cdr f) :attrs) "lisp")))
                (sym (lisp-function-symbol (if attr (second attr) (lisp-name (key-name name))))))
           (set-table (crate-fns *crate*) name (make-signature f name sym :extern t)))))
      ((:const :static)
       (let ((name (getf plist :name)))
         (set-table (crate-globals *crate*) name
                    (let ((ty (resolve (resolve-type (getf plist :type))))
                          (local (getf plist :thread-local)))
                      (make-gvar :name name :kind (car item) :mutable (getf plist :mut)
                                 :sym (global-symbol (format nil (if (eq (car item) :const) "+~A+" "*~A*")
                                                             (lisp-name (key-name name))))
                                 ;; (what a `thread_local!` declares is the key to a thread's own)
                                 :type (if local (list :std 'local-key ty) ty)
                                 :local local
                                 :value (getf plist :value))))))
      ((:struct :enum :use :type-alias :trait) nil))))

(defun declare-items (items)
  "Run the declaration phases over ITEMS, the items of a program; returns the
full item list: those of its modules too, and those that are inside its
functions (see FLATTEN-MODULES)."
  (multiple-value-bind (items uses) (flatten-modules items)
    (let ((*declaring* t)
          (*reinstantiate* '()))
      (do-items (item items)
        (when (eq (car item) :trait)
          (let ((name (getf (cdr item) :name)))
            (when (find-if (lambda (other)
                             (and (not (eq other item))
                                  (member (car other) '(:struct :enum :trait :type-alias))
                                  (string= (getf (cdr other) :name) name)))
                           items)
              (rust-error item "the name `~A` is defined multiple times" (shown-name name))))))
      (do-items (item items)
        (case (car item)
          ((:struct :enum) (declare-adt-shell item))
          (:trait (declare-trait-shell item))))
      ;; every name is where it is: does each `use` name one?
      (dolist (use uses)
        (with-source ((getf (cdr (use-decl-item use)) :source))
          (check-use use)))
      (dolist (item items)
        (when (eq (car item) :type-alias) (declare-alias item)))
      (do-items (item items)
        (when (member (car item) '(:struct :enum))
          (setf (info item :adt) (install-adt item))))
      (do-items (item items)
        (when (eq (car item) :trait) (declare-trait-members item)))
      (do-items (item items)
        (when (member (car item) '(:struct :enum)) (check-bound-names item)))
      ;; (an impl of a trait that there is not: that is said, and the rest of
      ;; the program is gone over without the impl)
      (let ((without '()))
        (do-items (item items)
          (when (and (eq (car item) :impl) (getf (cdr item) :trait))
            (handler-case (declare-trait-impl-shell item)
              (rust-compile-error (e)
                (unless (equal (compile-error-code e) "E0405") (error e))
                (keep-move-errors (list e))
                (setf *tainted* t)
                (push item without)))))
        (setf items (remove-if (lambda (item) (member item without :test #'eq)) items)))
      (do-items (item items) (declare-signatures item))
      (finish-traits items)
      (finish-generics)
      items)))

;;; ------------------------------------------------------------------
;;; Finishing a body: default the literals, run the deferred checks

(defun settle-before-defaults ()
  "Call what BEFORE-DEFAULTS has kept: all of them, time after time, while
any of them finishes; then the first that is left has its last call, and the
rest are gone through again, since what it settled may be what they wanted."
  (let ((pending '()))
    (loop
      (setf pending (append pending (reverse *before-defaults*))
            *before-defaults* nil)
      (when (null pending) (return))
      (loop
        (let ((left '()))
          (dolist (attempt pending)
            (unless (funcall attempt nil) (push attempt left)))
          (setf left (nreverse left))
          (when (and (= (length left) (length pending)) (null *before-defaults*))
            (return))
          (setf pending (append left (reverse *before-defaults*))
                *before-defaults* nil)))
      (when pending (funcall (pop pending) t)))))

(defun finish-inference ()
  ;; `n.into()`, where n is a number and a Knot is wanted: a Knot is made From
  ;; a u32, so that is what n is. And `collect()`, of which what it is to
  ;; make was said afterwards
  (settle-before-defaults)
  (dolist (v *tvs*)
    (unless (tv-ref v)
      (case (tv-kind v)
        (:int (setf (tv-ref v) :i32 (tv-defaulted v) t))
        (:float (setf (tv-ref v) :f64 (tv-defaulted v) t)))))
  ;; what the bounds of the generic functions used here say about the types;
  ;; then the checks that were waiting for the types (which may ask for more)
  (loop
    (settle-bounds)
    (let ((checks (reverse *deferred*)))
      (setf *deferred* nil)
      (when (null checks) (return))
      (dolist (check checks) (funcall check))))
  (link-uses)
  (settle-views)
  (loop for (node ty negated) in *int-literals*
        do (let ((ty (prune ty)) (value (second node)))
             (when (and (int-type-p ty)
                        (> value (if (and negated (int-signed-p ty))
                                     (1+ (int-max ty))
                                     (int-max ty))))
               (rust-error node "literal out of range for `~A`" (type-string ty)))))
  (setf *tvs* nil *deferred* nil *before-defaults* nil *int-literals* nil *uses* nil
        *view-infos* nil))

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
Returns (values adt variant-or-nil type), or NIL if SEGS names neither. For a
generic struct or enum, the type has type arguments still to be inferred, and
the fields of what is returned have the types that go with them."
  (declare (ignorable where want))
  (flet ((type-named (name)
           (cond ((string= name "Self") (adt-of *self-type*))
                 ((assoc name *type-env* :test #'string=)
                  (adt-of (cdr (assoc name *type-env* :test #'string=))))
                 (t (let ((alias (alias-type name)))
                      (if alias (adt-of alias) (find-type-def name))))))
         (library-type (owner)
           ;; std::io::ErrorKind::NotFound is the standard library's, whatever
           ;; the program has called ErrorKind
           (let ((full (imported-path owner)))
             (and (cdr full)
                  (not (folded-p (first full)))
                  (member (first full) '("std" "core") :test #'string=)
                  (library-type-at full)))))
    (multiple-value-bind (adt variant)
        (let ((n (length segs)))
          (cond ((= n 1)
                 (let ((adt (type-named (first segs))))
                   (if (and adt (eq (adt-kind adt) :struct))
                       (values adt nil)
                       ;; a variant that `use` brought into scope
                       (imported-variant (first segs)))))
                (t
                 (let ((whole (library-type segs)))
                   (if (and whole (eq (adt-kind whole) :struct))
                       ;; std::cmp::Reverse, a struct of the library's by its full name
                       (values whole nil)
                       (let* ((adt (or (library-type (butlast segs))
                                       (type-named (nth (- n 2) segs))))
                              (variant (and adt (eq (adt-kind adt) :enum)
                                            (find (car (last segs)) (adt-variants adt)
                                                  :key #'variant-name :test #'string=))))
                         (and variant (values adt variant))))))))
      (and adt (located adt variant)))))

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
         ((and (not mut) (not by-ref) (not sub) (not (lookup-var name (node-hygiene pat)))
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
            (setf (info pat :var) (bind-var name var-type mut (node-hygiene pat))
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
                                   (info p :var) (bind-var (second p) rest-type (third p)
                                                           (node-hygiene p)))))))))))
    (:p-path
     (multiple-value-bind (inner) (peel-for-pattern ty mode)
       (let* ((segs (fold-value-path (second pat) :unit-pattern)) (builtin (builtin-variant segs)))
         (cond ((eq builtin :none)
                (must-unify pat inner (list :option (fresh)))
                (setf (info pat :kind) :none))
               (t
                (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs pat)
                  (cond (variant
                         (unless (eq (variant-style variant) :unit)
                           (rust-error pat "`~{~A~^::~}` has fields; match it with `(..)` or `{ .. }`" segs))
                         (must-unify pat inner adt-type)
                         (setf (info pat :kind) :variant (info pat :variant) variant))
                        (adt
                         (must-unify pat inner adt-type)
                         (setf (info pat :kind) :unit-struct))
                        (t
                         (let ((g (and (null (cdr segs)) (find-global (first segs)))))
                           (unless g
                             (unresolved-path (second pat))
                             (rust-error pat "cannot find `~{~A~^::~}` in this scope" (second pat)))
                           (must-unify pat inner (gvar-type g))
                           (setf (info pat :kind) :const (info pat :gvar) g))))))))))
    (:p-tuple-struct
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (let* ((written (second pat))
              (segs (fold-value-path written :tuple-pattern))
              (pats (third pat)) (builtin (builtin-variant segs)))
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
            (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs pat)
              (unless adt
                (unresolved-path written)
                (if (cdr written)
                    (rust-error pat "cannot find tuple struct or variant `~{~A~^::~}`" written)
                    (unresolved-name pat written :tuple-pattern)))
              (must-unify pat inner adt-type)
              (let ((style (if variant (variant-style variant) (adt-style adt)))
                    (fields (if variant (variant-fields variant) (adt-fields adt))))
                (unless (eq style :tuple)
                  (rust-error pat "`~{~A~^::~}` is not a tuple struct or tuple variant" written))
                ;; it cannot be taken apart by someone who may not name all of it
                (when (and (not variant) (constructor-private-p adt))
                  (coded-error (name-loc pat) "E0603" "tuple struct constructor `~A` is private"
                               (adt-name adt)))
                (setf (info pat :kind) (if variant :variant :struct)
                      (info pat :variant) variant
                      (info pat :fields) fields)
                (check-subpatterns pat pats (mapcar #'field-type fields) mode
                                   (format nil "`~{~A~^::~}`" written)))))))))
    (:p-struct
     (multiple-value-bind (inner mode) (peel-for-pattern ty mode)
       (destructuring-bind (written field-pats has-rest) (cdr pat)
         (multiple-value-bind (adt variant adt-type)
             (resolve-adt-path (fold-value-path written :struct :type) pat)
           (unless adt
             (unresolved-path written)
             (if (cdr written)
                 (rust-error pat "cannot find struct or variant `~{~A~^::~}`" written)
                 (unresolved-name pat written :struct)))
           (must-unify pat inner adt-type)
           (let ((fields (if variant (variant-fields variant) (adt-fields adt))))
             (setf (info pat :kind) (if variant :variant :struct)
                   (info pat :variant) variant)
             (dolist (given field-pats)
               (destructuring-bind (fname fpat) given
                 (let ((field (find fname fields :key #'field-name :test #'string=)))
                   (unless field
                     (rust-error fpat "`~{~A~^::~}` has no field named `~A`" written fname))
                   ;; a field that may not be named cannot be taken out, either
                   (when (and (not variant) (field-private-p adt fname))
                     (coded-error (or (node-loc given) (node-loc fpat)) "E0451"
                                  "field `~A` of struct `~A` is private" fname (adt-name adt)))
                   (setf (info fpat :field) field)
                   (check-pattern fpat (field-type field) mode))))
             (unless has-rest
               (let ((missing (remove-if (lambda (f) (assoc (field-name f) field-pats :test #'string=))
                                         fields)))
                 (when missing
                   (rust-error pat "pattern does not mention field~P ~{`~A`~^, ~}; add `..` to ignore ~:*~:*~[~;it~:;them~]"
                               (length missing) (mapcar #'field-name missing))))))))))))

;;; ------------------------------------------------------------------
;;; Statements and blocks

(defun pattern-binders (pat)
  "The `:p-bind` nodes of the pattern PAT, in the order they are written."
  (cond ((atom pat) nil)
        ((eq (car pat) :p-bind) (cons pat (pattern-binders (fifth pat))))
        (t (loop for part in pat append (pattern-binders part)))))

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
         (unless init                   ; `let x;`, `let (a, b);`: given a value later
           (dolist (binder (pattern-binders pat))
             (let ((var (info binder :var)))
               (when var (setf (var-mut var) (or (var-mut var) :late))))))
         (and init (eq (prune (ty-of init)) :never)))))))

(defun check-block-contents (stmts tail expected)
  "Returns the type of a block's contents."
  (let ((diverges nil)
        ;; (a `use` in a block holds for all of the block)
        (*block-uses* (block-uses stmts))
        (*macro-ribs* *macro-ribs*))
    (flet ((pass-definitions (node)
             ;; the macros that are defined before NODE know the variables
             ;; that there are so far: see LOOKUP-VAR
             (dolist (macro (gethash node *defs-before*))
               (push (cons macro *scope*) *macro-ribs*))))
      (dolist (stmt stmts)
        (pass-definitions stmt)
        (when (eq (car stmt) :expr) (pass-definitions (second stmt)))
        (when (check-statement stmt) (setf diverges t)))
      (when tail (pass-definitions tail)))
    (cond (tail (let ((ty (check-expr tail expected)))
                  (if diverges :never ty)))
          (diverges :never)
          (t :unit))))
