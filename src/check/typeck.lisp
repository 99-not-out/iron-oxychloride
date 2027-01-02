;;;; typeck.lisp -- the type checker: infrastructure, declarations, patterns
;;;;
;;;; Bidirectional inference with unification. Results land in two side tables
;;;; keyed on AST nodes: the node's type, and a plist of whatever name
;;;; resolution found out (which variable, which function, which variant...).

(in-package :clrust.compiler)

(defvar *node-types*)
(defvar *node-info*)
(defvar *scope* nil "Local variables in scope: a list of VARs, innermost first.")
(defvar *fn-ret* nil "Return type of the function (or closure) being checked.")
(defvar *untyped-lets* '()
  "((type . pattern) ...), the last first: what each `let` of the body being
checked declares and gives no type.")
(defvar *into-parameters* '()
  "While the body of a function is checked: the variables of its parameters
that were declared `impl Into<T>`. Each was made a T where the function was
called (INTO-PARAMETER), and that is what `.into()` gives of it in the body.")
(defvar *fn-ret-at* nil
  "Where the function being checked says what it returns, if it says so: what
is wrong with an `impl Trait` there is said there. NIL in a closure.")
(defvar *loops* nil "Enclosing loops: a list of LP structs.")
(defvar *closure-depth* 0 "How many closures the code being checked is inside.")
(defvar *self-type* nil "What `Self` means here.")
(defvar *trait-implemented* nil
  "The trait that the code being checked is in an impl of, if it is in one: its
methods can be called there with no `use` of it.")
(defvar *type-env* nil
  "Alist of the type names an impl brings into scope: the trait's type
parameters and associated types. Inside `impl Mul<f64> for V2`, with
`type Output = V2`, it is ((\"Rhs\" . :f64) (\"Self::Output\" . (:adt v2))).")
(defvar *int-literals* nil
  "(node type negation) for each literal of a number, an integer or a float:
whether it fits its type is asked after inference. NEGATION is the `-` that
an integer is written after, the node of it, or NIL. See SETTLE-LITERALS.")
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

(defvar *params-as-promised* nil
  "True where a declaration is gone over, and not what it is used with: there
a type parameter implements what the declaration asks of it, and what an impl
for every type gives it, and nothing else. Elsewhere what a type parameter
implements is not known until a type is put in its place.")

(define-node-table *copied-from*
  "A node that COPY-AST made, of the kinds that something is noted of where
it is written -> the node that was written, of which it is a copy or a copy's
copy.")

(define-node-table *refused-as-written*
  "A fn or a const of something generic, as it was written -> true, where it
was refused when it was checked as written: see REFUSED-AS-WRITTEN-P.")

(defun refuse-as-written (item)
  (setf (gethash item *refused-as-written*) t))

(defun refused-as-written-p (item)
  "Was ITEM, a fn or a const of something generic, refused where it is
written, or is it a copy of one that was (docs/adr/0023)? What is wrong with
it has been said there, once and of its type parameters: it is not checked
again for each set of types that it is used with."
  (and (consp item)
       (or (gethash item *refused-as-written*)
           (let ((written (gethash item *copied-from*)))
             (and written (gethash written *refused-as-written*))))
       t))

(define-node-table *decided*
  "A node as it was written in something generic -> what a bound decided
that it calls: see DECIDE.")

(defun decision-of (node)
  "What was decided of NODE where it was written, NODE being that node or a
copy of it in an instance: (trait steps route), or NIL. See DECIDE. Nothing
is read while a body is checked as written: that is where it is decided."
  (and (not *as-written*)
       (or (gethash node *decided*)
           (let ((written (gethash node *copied-from*)))
             (and written (gethash written *decided*))))))

(defun decide (node trait &optional (steps 0) route args)
  "NODE, in a body that is checked as written, calls what a bound promises:
a method, a function or a constant of TRAIT, asked of a type parameter that
is STEPS dereferences away from the receiver. It is noted of the node as it
was written, and every instance of the body reads it there, and takes the
impl of TRAIT for its own type (docs/adr/0023). ROUTE is :REFERENCE where
the method is one of an impl for a reference to the parameter, :POINTER where it
takes a pointer to one, `self: Rc<Self>`, and :COPIED
where a `.clone()` copies a reference, the type behind it not being promised
to be Clone; TRAIT is :CONVERSION for an `.into()`, which is the trait's
whatever the type has of that name. TRAIT is :OWN of a method call that no
bound decides: it is of a type that is known there, and is whatever that
type has in an instance too, though the type be the one that `Self` is.
ARGS: the type arguments that the bound gives TRAIT, as they are written,
where they say more than the types of an instance do (DECIDED-ARGUMENTS)."
  (when *as-written*
    (setf (gethash (or (gethash node *copied-from*) node) *decided*)
          (list trait steps route args))))

(defun stand-for (made node)
  "MADE is a node that is made while NODE is checked, for what NODE comes to:
the method call that `Into::into(x)` is, the call in the closure that a path
handed over is. It is made again each time NODE is checked, in each instance
of something generic, and so what a bound decides of it is noted of NODE, as
that was written. => MADE."
  (setf (gethash made *copied-from*) (or (gethash node *copied-from*) node))
  made)

(defun number-type-named-p (ty)
  "Is TY one of the types of numbers, by its name: and not the type of a
number that has still to be given one?"
  (let ((ty (prune ty)))
    (and (keywordp ty) (numeric-type-p ty))))

(defun arguments-here (args)
  "ARGS, types that were written with type parameters in them, for the types
that those are in the instance that this is."
  (let ((bindings (if *self-type* (acons "Self" *self-type* *type-env*) *type-env*)))
    (mapcar (lambda (arg) (subst-params arg bindings)) args)))

(define-node-table *projected-by*
  "A path `T::Name` as it was written, where T is a type parameter -> (trait .
its type arguments), whose associated type a bound decided that it is. In an
instance T is a type that may have a Name in another trait as well: an Output
of `Add` and one of `Mul`.")

(defun note-projected-by (node trait args)
  (setf (gethash (or (gethash node *copied-from*) node) *projected-by*) (cons trait args)))

(defun projected-by (node)
  "=> the trait whose associated type the path NODE was where it was written,
and what the type arguments of the trait are here; NIL where nothing noted it."
  (let ((noted (or (gethash node *projected-by*)
                   (let ((written (gethash node *copied-from*)))
                     (and written (gethash written *projected-by*))))))
    (and noted (values (car noted) (arguments-here (cdr noted))))))

(defun decided-arguments (node)
  "The type arguments of the trait that a bound decided NODE calls, for the
types that this instance is of: an f32, of the `T::from(0.1)` of a body
under `T: From<f32>`. NIL where nothing was decided, or the bound said none."
  (let ((args (fourth (decision-of node))))
    (and args (arguments-here args))))

(defun decided-trait (node)
  "The trait whose function or constant the path NODE names, where a bound
decided it (DECISION-OF): NIL where none did."
  (let ((trait (first (decision-of node))))
    (and (trait-p trait) trait)))

(defun parameter-type-p (ty)
  "Is TY a type parameter or something of one, `T` or `T::Item`: a type of
which the bounds are all that is known, where it is written?"
  (let ((ty (prune ty)))
    (and (consp ty) (member (car ty) '(:param :proj)) t)))

(defvar *scope-bounds* nil
  "The BOUNDs on the type parameters in scope, while a generic item is declared.")
(defvar *scope-claims* nil
  "What the item that is being read asks of its type parameters, as it is written:
((type . syntax) ...), one for each bound. A `T::Output` is that of a trait which
something in the item asks of T, before or after: see TRAIT-CLAIMED.")
(defvar *kept-apart* nil
  "(ITEM . NAMES): the fn whose type parameters NAMES go by another name now: see
NAME-KEPT-APART.")
(defvar *trait-read* nil
  "The trait whose text is being read, if it is that of one.")

(defvar *promises* nil
  "While a body is checked as written: ((bound . impls) ...), the impls that
stand for each bound in scope that has been asked. See PROMISED-IMPLS.")
(defvar *implied* nil
  "While a body is checked as written: ((type . bounds) ...), what a trait
asks of an associated type where it declares it, for each `<T as Trait>::Name`
that has been asked about. See IMPLIED-BOUNDS.")
(defvar *declaring* nil "True during the declaration phases of a compilation.")
(defvar *from-template* nil
  "True while the code being checked was made from a template for one set of
types: see WRITTEN-FOR-ANY-TYPE-P.")
(defvar *reinstantiate* nil
  "During the declaration phases: (new-template . types) for the impls made
from a template that has just been redefined.")

(defun source-context ()
  "Where the text being compiled comes from, and where in which crate it is
written. A template is compiled long after it is read: what goes wrong then
is reported against its own text, and its names mean what they mean in its
own module."
  (list *source-text* *source-name* *line-offset* *module* *block-uses* *crate*))

(defmacro with-source-context ((context) &body body)
  `(destructuring-bind (*source-text* *source-name* *line-offset*
                        &optional *module* *block-uses* (*crate* *crate*))
       (or ,context (source-context))
     ,@body))

(defun constant-home ()
  "Where the constant being declared is written, for a GVAR to keep: what its
value is, as it is written, can then be worked out wherever the constant is
named in a pattern. See WITH-CONSTANT-HOME."
  (list (source-context) *self-type* *type-env*))

(defmacro with-constant-home ((gvar) &body body)
  "Run BODY where names mean what they mean where the constant GVAR is declared."
  (let ((home (gensym "HOME")))
    `(let ((,home (gvar-home ,gvar)))
       (with-source-context ((first ,home))
         (let ((*self-type* (second ,home))
               (*type-env* (third ,home)))
           ,@body)))))

(defmacro with-generic-scope ((item &optional (params (gensym)) (bounds (gensym))) &body body)
  "Run BODY with the type parameters of ITEM in scope. PARAMS is bound to
their names and BOUNDS to what they have to implement: see GENERIC-SCOPE."
  (let ((env (gensym "ENV")))
    `(multiple-value-bind (,env ,params ,bounds) (generic-scope ,item)
       (declare (ignorable ,params ,bounds))
       (let ((*type-env* (append ,env *type-env*))
             (*scope-bounds* (append ,bounds *scope-bounds*)))
         ,@body))))

(defun said-at (kind where fmt args)
  "What is said of WHERE, a warning or a note, as rustc lays one out."
  (let ((loc (node-loc where)))
    (format nil "~A: ~?~@[~%  --> ~{~A~^:~}~]" kind fmt args
            (and loc (remove nil (list *source-name* (+ (car loc) *line-offset*) (cdr loc)))))))

(defun rust-warn (where fmt &rest args)
  (push (said-at "warning" where fmt args) *warnings*))

(defun rust-note (where fmt &rest args)
  "Say something that is no fault of the program's: once in a compilation,
however often what it is said of is come to."
  (pushnew (said-at "note" where fmt args) *warnings* :test #'string=))

(defvar *move-errors* :signal
  "What is done with a use of a moved value, when one is found: see
moves.lisp. A cons whose CAR is the list of the errors found so far, which
are reported together once the whole program has been checked; or :SIGNAL,
and the first is signalled there and then, as any other compile error is.")

(defmacro defcheck ((head &rest fields) &body body)
  "Define how to type-check the AST node (HEAD . FIELDS). NODE and EXPECTED
are bound in BODY, which returns the node's type. FIELDS are the fields of
that kind of node, as it is declared: see NODE-TAKEN-APART."
  (node-taken-apart 'defcheck head fields)
  `(setf (get ,head 'checker)
         (lambda (node expected)
           (declare (ignorable node expected))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defmacro with-scope (&body body) `(let ((*scope* *scope*)) ,@body))

(defvar *mismatch-thrown* nil
  "True where whoever asked whether a type fits says that it does not in a
way of its own: TYPE-MISMATCH then says nothing, and throws the two types to
the tag MISMATCH. See COERCE-OPERAND.")

(defun type-mismatch (node expected actual)
  (when *mismatch-thrown* (throw 'mismatch (list expected actual)))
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

(defun deref-step-to-coerce (ty mut)
  "What a reference to a value of the type TY may be taken for a reference
to, by a `Deref` that is not the library's own, and the function to call: one
of the program's (OWN-DEREF), its `deref_mut` if the reference is a `&mut`. In
a body that is checked as written it may be one that a bound promises."
  (let ((promised (promised-target ty)))
    (if promised
        (prune promised)
        (multiple-value-bind (to sig) (own-deref ty mut)
          (values to sig)))))

(defun note-steps (node steps ty)
  "Note at NODE, a reference that is to become one of the type TY, the STEPS
by which it does. Those that are pointers of the library's alone are one
step, (:deref type mut layers), and nothing else; where a `Deref` of the
program's is called among them, (:own-deref function type), they are all
noted, each with the type of the reference that it begins with. And so they
are after (:through type places): of a `&mut &mut T`, which is the place of a
place, that many are gone through for the reference that is wanted."
  (when steps
    (setf (info node :coerce)
          (if (and (null (rest steps)) (eq (car (first steps)) :deref))
              (first steps)
              (list* :steps ty steps)))))

(defun array-as-row (node actual expected)
  "NODE, a Box, an Rc or an Arc of an array, of the type ACTUAL, where one of a
row of any length is EXPECTED. True if that is what the two are. What such a
Box holds is a Vec here, and is made of the array; an Rc goes on sharing it."
  (flet ((held (ty)
           (case (type-head ty)
             (:box (prune (second ty)))
             (:std (and (member (second ty) '(rc arc)) (prune (third ty)))))))
    (let ((from (held actual)) (to (held expected)))
      (and from to
           (eq (type-head actual) (type-head expected))
           (or (eq (type-head actual) :box) (eq (second actual) (second expected)))
           (eq (type-head from) :array)
           (eq (type-head to) :slice)
           (unify (second from) (second to))
           (progn (when (eq (type-head actual) :box) (setf (info node :coerce) (list :row)))
                  t)))))

(defun coerce-to (node actual expected)
  "Require the expression NODE, of type ACTUAL, to fit where EXPECTED is
wanted. A coercion that changes how the value is represented is noted in
NODE's info under :COERCE, for GEN to carry out."
  (let ((a (prune actual)) (x (prune expected)))
    (cond ((eq a :never)
           (when (open-type-p x)
             (push (cons x (if (place-expr-p node) :never :unit)) *never-given*))
           t)
          ((and (ref-type-p a) (ref-type-p x))
           (let ((am (second a)) (xm (second x))
                 (ai (prune (third a))) (xi (prune (third x)))
                 (from a)               ; what is left of A: see :THROUGH, in NOTE-STEPS
                 (places 0) (relent nil)
                 (looked-through nil)   ; true once the :DEREF below is noted
                 (unboxed nil))         ; true once AI is what was in a box
             ;; a `&mut` where a reference is asked for by name is not given
             ;; away: what it refers to is lent anew, as by `&mut *r`, or by
             ;; `&*r` if a `&` is what is wanted. (Nothing is done about that
             ;; at run time: the borrow checker is told.)
             ;; (So is what a `&` refers to: which only a closure can tell, by
             ;; what it takes. See LENT-AGAIN, in borrows.lisp.)
             (if am
                 (setf (info node :reborrow) (if xm :mut :shared))
                 (setf (info node :lent-again) t))
             ;; &&T -> &T: a reference to a shared reference does where the
             ;; reference itself is wanted, and at run time is the same thing.
             ;; (Where a number is wanted that has still to be given its type,
             ;; it is no reference that is wanted: `a.cmp(&b)`.) Nor is there
             ;; more to a `&&mut T`, or to a `&mut &mut T` where a `&mut T` is
             ;; wanted, but that what the inner one refers to is lent anew.
             (unless (or (and (tv-p xi) (eq (tv-kind xi) :any))
                         (member (type-head xi) '(:dyn :iter)))
               (loop while (and (ref-type-p ai) (or (second ai) (not xm))
                                (> (ref-depth ai) (ref-depth xi)))
                     do (when (second ai) (setf relent t))
                        (when (locative-ref-p from) (incf places))
                        (setf from ai
                              ai (prune (third ai))))
               (when (and xm am (ref-type-p ai) (> (ref-depth ai) (ref-depth xi)))
                 (coded-error (expr-start node) "E0596" "cannot borrow data in a `&` reference as mutable")
                 (return-from coerce-to t))
               (unless (or relent (eq from a))
                 ;; (what is taken is the inner reference, which was not lent
                 ;; what the outer one was: the borrow checker is told so)
                 (setf (info node :seen-as) x
                       from a)))
             ;; &Rc<T> -> &T: what the Rc points at does where a reference to
             ;; it is wanted, and so does what a guard has borrowed; a `&mut
             ;; RefMut<T>` where a `&mut T` is. (Not where a trait object is:
             ;; that is made of the Rc, if the trait is implemented for it,
             ;; and of nothing if not.) And no further than is wanted: a
             ;; `&Ref<Rc<T>>` is looked through once where a `&Rc<T>` is.
             ;; &Box<T> -> &T on the way, so that an Rc in a box is come to:
             ;; a box is what is in it at run time, and there is nothing to
             ;; note of it. A type of the program's with a `Deref` of its own
             ;; is gone through by a call of that: see NOTE-STEPS.
             (let ((layers 0) (steps '()))
               (flet ((leave-pointers ()
                        (when (plusp layers)
                          (push (list :deref from (and xm t) layers) steps))))
                 ;; (what has no size is made no trait object, and is looked
                 ;; through for the one that is in it)
                 (loop until (or (tv-p xi)
                                 (and (member (type-head xi) '(:dyn :iter))
                                      (not (and (eq (type-head xi) :dyn) (holds-unsized-p ai)))))
                       do (cond ((eq (type-head ai) :box)
                                 (when (eq (type-head xi) :box) (return))
                                 (setf ai (prune (second ai))
                                       unboxed t))
                                ((pointee ai)
                                 (when (and (or (pointee xi) (pin-inner xi)) (eq (second xi) (second ai)))
                                   (return))
                                 (when (and xm (not (lent-to-change-p ai)))
                                   (type-mismatch node x a))
                                 (setf ai (prune (pointee ai))
                                       looked-through t)
                                 (incf layers))
                                ((could-unify ai xi) (return))
                                (t
                                 (multiple-value-bind (to sig) (deref-step-to-coerce ai xm)
                                   (when (and xm (null to) (own-deref ai))
                                     (say-no-deref-mut ai :borrow (expr-start node))
                                     (return-from coerce-to))
                                   (unless to (return))
                                   (when sig
                                     (leave-pointers)
                                     (push (list :own-deref sig (if steps (list :ref xm ai) from))
                                           steps)
                                     (setf from (list :ref xm to)
                                           layers 0))
                                   (setf ai to
                                         looked-through t)))))
                 (leave-pointers)
                 (when relent
                   (when (and (not xm) (not looked-through) (locative-ref-p from)) (incf places))
                   (setf steps (nreverse steps))
                   (when (plusp places) (push (list :through a places) steps))
                   (setf steps (nreverse steps)))
                 (note-steps node (nreverse steps) (list :ref xm ai))))
             (cond ((and xm (not am)) (type-mismatch node x a))
                   ((and (eq xi :str) (eq ai :string)))             ; &String -> &str
                   ((and (eq xi :path) (eq ai :path-buf)))          ; &PathBuf -> &Path
                   ((and (eq xi :os-str) (eq ai :os-string)))       ; &OsString -> &OsStr
                   ((and (eq xi :c-str) (eq ai :c-string)))         ; &CString -> &CStr
                   ((and (eq (type-head xi) :slice)                 ; &Vec<T> -> &[T]
                         (member (type-head ai) '(:vec :array))
                         (unify (second xi) (second ai))))
                   ((and (member (type-head xi) '(:dyn :iter))      ; &T -> &dyn Trait
                         (unsize-coercion node ai xi (cons a x)))
                    ;; (a `&mut Box<dyn Trait>` says where the box is kept, and
                    ;; the trait object is what is kept there)
                    (when (and (locative-ref-p a)
                               (eq (type-head ai) :box)
                               (eq (type-head (prune (second ai))) :dyn))
                      (setf (info node :coerce) (list :deref a)))
                    (return-from coerce-to t))
                   ((held-as-object node ai xi (cons a x)) ; &Lid<T> -> &Lid<dyn Trait>
                    (when xm
                      (rust-error node "`~A` as `~A` is not supported: of these, only one in a Box ~
                                        or behind a `&` loses sight of what it holds"
                                  (type-string a) (type-string x)))
                    (return-from coerce-to t))
                   ((unify ai xi))
                   ((and (or unboxed (eq (type-head ai) :box)) ; &Box<&T> -> &T
                         (unify (peel ai) xi)))
                   (t (type-mismatch node x a)))
             ;; &mut T -> &T. (A node has room for one note. Where an Rc or a
             ;; guard was looked through, that note stays: what looks through
             ;; them reads what the `&mut` refers to first, as this would.)
             (when (and am (not xm) (not looked-through) (not relent))
               (setf (info node :coerce) :shared))))
          ;; Pin<Box<T>> -> Pin<Box<dyn Trait>>, and of any other pointer
          ((and (consp a) (consp x) (pin-inner a) (pin-inner x)
                (let ((to (pointee x))) (and to (unsized-type-p to))))
           (coerce-to node (pin-inner a) (pin-inner x)))
          ((and (ref-type-p a) (ptr-type-p x)) ; &T -> *const T, &mut T -> *mut T
           (when (and (second x) (not (second a))) (type-mismatch node x a))
           (let ((lent (list :ref (second x) (third x))))
             (coerce-to node a lent)
             (setf (info node :coerce) (list :pointer lent x (info node :coerce)))))
          ((and (ptr-type-p a) (ptr-type-p x) (second a) (not (second x)) ; *mut T -> *const T
                (unify (third a) (third x))))
          ((and (ref-type-p a)          ; &F is callable where F is: apply(&f), feed(&mut f)
                (eq (type-head x) :fn)
                (eq (type-head (peel a)) :fn)
                (unify (peel a) x))
           ;; (what is kept there is the reference, and not what the closure owns)
           (setf (info node :coerce) (list :lent-fn)))
          ;; AssertUnwindSafe<F> is callable where F is, as an FnOnce
          ((and (vouched-for a) (eq (type-head x) :fn) (not (fn-pointer-type-p x))
                (member (fourth x) '(nil :once)))
           (coerce-to node (vouched-for a) x)
           (setf (info node :coerce) (list :vouched-for a (info node :coerce))))
          ;; Box<dyn Fn()> is callable where an `F: Fn()` is wanted, and is
          ;; what it holds. (It is no `fn()`.)
          ((and (boxed-fn a) (eq (type-head x) :fn) (not (fn-pointer-type-p x))
                (could-unify (boxed-fn a) x))
           (unless (called-as-p (boxed-fn a) x)
             (let ((*as-rustc-names* t) (found (boxed-fn a)))
               (flet ((kind (ty)
                        (ecase (fourth ty) (:shared "Fn") (:mut "FnMut") (:once "FnOnce")))
                      (said (types) (format nil "~{~A~^, ~}" (mapcar #'type-said types))))
                 (error (loc-error (expr-start node)
                                   (format nil "expected an `~A(~A)` closure, found `dyn ~A(~A)~:[ -> ~A~;~]`"
                                           (kind x) (said (second found))
                                           (kind found) (said (second found))
                                           (eq (prune (third found)) :unit)
                                           (type-said (third found)))
                                   :code "E0277")))))
           (unify (boxed-fn a) x))
          ;; T -> impl Trait, Box<T> -> Box<dyn Trait>
          ((and (member (type-head x) '(:dyn :iter)) (unsize-coercion node a x)))
          ((and (eq (type-head x) :box) (eq (type-head a) :box)
                (member (type-head (prune (second x))) '(:dyn :iter))
                (unsize-coercion node (prune (second a)) (prune (second x)) (cons a x))))
          ((shared-as-object node a x)) ; Rc<T> -> Rc<dyn Trait>
          ((array-as-row node a x))     ; Box<[T; 3]> -> Box<[T]>, and of an Rc
          ((and (eq (type-head x) :box) (eq (type-head a) :box) ; Box<Lid<T>> -> Box<Lid<dyn Trait>>
                (held-as-object node (prune (second a)) (prune (second x)) (cons a x))))
          ((unify a x))
          (t (type-mismatch node x a)))))

(defun holds-unsized-p (ty)
  "Has TY, which is no reference, no size of its own, since what it holds last
has none: a `ManuallyDrop<dyn Trait>`, a `Lid<[u8]>`?"
  (let* ((ty (prune ty))
         (adt (and (eq (type-head ty) :adt)
                   (find-if (lambda (arg) (or (unsized-type-p arg) (holds-unsized-p arg))) (cddr ty))
                   (adt-of ty)))
         (held (or (kept-inner ty)
                   (and adt (eq (adt-kind adt) :struct) (adt-fields adt)
                        (field-type (car (last (adt-fields adt))))))))
    (and held (or (unsized-type-p held) (holds-unsized-p held)))))

(defun held-as-object (node actual wanted cast)
  "NODE, a Box or a reference, is to a struct of the type ACTUAL, and WANTED is
the same struct of a type that has no size, `Lid<Slate>` and `Lid<dyn Shape>`.
True if what it holds last is the one, and can be the other. The two are two
structs here, each with functions of its own, so another is made with what is in
the first: which is right for a Box, which is given away, and for a `&`, while
nothing changes. CAST is as for UNSIZE-COERCION."
  (labels ((how (from to)
             ;; what is made of a value of the type FROM that is a part: :AS-IS,
             ;; or a coercion as GEN is told of one; NIL if FROM does not do for TO
             (let ((from (prune from)) (to (prune to)))
               (cond ((eq (type-head to) :dyn)
                      (and (not (open-type-p from))
                           (unsize-coercion node from to cast)
                           (shiftf (info node :coerce) nil)))
                     ((eq (type-head to) :slice)
                      (and (eq (type-head from) :array) (unify (second from) (second to)) :as-is))
                     ((and (kept-inner from) (kept-inner to)) (how (kept-inner from) (kept-inner to)))
                     (t (within from to)))))
           (within (from to)
             (when (and (eq (type-head from) :adt) (eq (type-head to) :adt)
                        (eq (second from) (second to))
                        (holds-unsized-p to) (not (holds-unsized-p from)))
               (let ((last (lambda (ty) (field-type (car (last (adt-fields (adt-of ty))))))))
                 (loop for (theirs . ours) in (mapcar #'cons (cddr from) (cddr to))
                       unless (or (unsized-type-p ours) (holds-unsized-p ours))
                         do (must-unify node ours theirs))
                 (let ((how (how (funcall last from) (funcall last to))))
                   (and how (list :held from to how)))))))
    (let ((found (within (prune actual) (prune wanted))))
      (when found (setf (info node :coerce) found) t))))

(defun shared-as-object (node actual wanted)
  "NODE is of the type ACTUAL, an `Rc<T>`, an `Arc<T>` or a Weak of one, and
WANTED is the same of a trait object: `Rc<dyn Trait>`. Or both have a RefCell
or a lock between: `Rc<RefCell<dyn Trait>>`. => true if T is one, and what it
takes is noted for GEN. A struct is its own trait object, so it takes nothing:
the two are one cell."
  (when (and (counted-pointer-p actual) (counted-pointer-p wanted) (eq (second actual) (second wanted)))
    (when (and (holds-unsized-p (third wanted)) (not (holds-unsized-p (third actual)))
               (eq (type-head (prune (third wanted))) :adt))
      (rust-error node "`~A` as `~A` is not supported: of these, only one in a Box or behind a `&` ~
                        loses sight of what it holds"
                  (type-string actual) (type-string wanted)))
    (let* ((from (prune (third actual))) (to (prune (third wanted)))
           (cell (and (eq (type-head from) :std) (eq (type-head to) :std)
                      (eq (second from) (second to))
                      (member (second from) '(ref-cell mutex rw-lock)) t)))
      (when cell (setf from (prune (third from)) to (prune (third to))))
      (when (and (eq (type-head to) :dyn)
                 (not (open-type-p from))
                 (unsize-coercion node from to (cons actual wanted)))
        (when (eq (car (info node :coerce)) :dyn)
          (setf (info node :coerce) (list :shared-dyn from))
          (when (or cell (member (second actual) '(weak sync-weak)))
            (defer
              (unless (struct-type-p from)
                (rust-error node "`~A` as `~A` is not supported: of these, only what holds a ~
                                  struct is a trait object here"
                            (type-string actual) (type-string wanted))))))
        t))))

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
  "The constants whose values are being worked out as array lengths, the
innermost first: each the item that declares it, with what `Self` is there.")

(defvar *impls-with-constants* '()
  "While the items of a program are declared: the impls among them that may give
a type a constant, which are those with one, and any of a trait.")

(defvar *impls-being-read* '()
  "Those of *IMPLS-WITH-CONSTANTS* of which it is being asked what type they are for.")

(defun const-item-at (segs)
  "The `const` item that the path SEGS names where it is written, if it names
one: whether or not it has been declared yet."
  (multiple-value-bind (binding rest) (walk-path segs (here) :value :frames (frames))
    (and binding (null rest) (eq (binding-kind binding) :const) (binding-item binding))))

;;; Const parameters (docs/adr/0028).
;;;
;;; `const N: usize` is an entry among the type parameters, and what it stands
;;; for an entry among the types: (:param "N") where a body is checked as it is
;;; written, and else the value itself (CONST-VALUE-P). *TYPE-ENV* says what N
;;; stands for, as of a type parameter, and beside it what its values are of,
;;; under the name that CONST-KEY makes, which no type can have.

(defun const-key (name) (concatenate 'string "const " name))

(defun const-key-p (name) (eql (mismatch "const " name) 6))

(defun const-parameter-type (syn)
  "The type of the values of a const parameter, which SYN is, as written."
  (let ((ty (resolve (resolve-type syn))))
    (unless (or (int-type-p ty) (member ty '(:bool :char)))
      (error (loc-error (node-loc syn)
                        (format nil "`~A` is forbidden as the type of a const generic parameter"
                                (type-string ty)))))
    ty))

(defun const-entries (params &optional (syntax #'third))
  "What *TYPE-ENV* has beside of those of PARAMS that are const parameters:
what their values are of. SYNTAX finds that in a parameter as it was read."
  (loop for param in params
        for syn = (funcall syntax param)
        when syn collect (cons (const-key (first param)) (const-parameter-type syn))))

(defun const-parameter (name)
  "If NAME is a const parameter's, where this is: (values meaning type), what
it stands for, and the type of that if it is known."
  (let ((entry (and (stringp name) (assoc name *type-env* :test #'string=))))
    (when entry
      (let ((type (assoc (const-key name) *type-env* :test #'string=)))
        (when (or type (const-value-p (cdr entry)))
          (values (cdr entry) (cdr type)))))))

(defun const-parameter-named (expr)
  "The same of EXPR, if it is the name of one and nothing more."
  (and (eq (car expr) :path) (null (cdr (second expr))) (null (third expr))
       (const-parameter (first (second expr)))))

(defun stands-for-parameter-p (ty)
  "Is TY what a type parameter stands for, where this is?"
  (find-if (lambda (entry) (and (equal (cdr entry) ty) (not (const-key-p (car entry)))))
           *type-env*))

(defun value-mismatch (place wanted given)
  (error (loc-error (or (node-loc place) (expr-start place)) "mismatched types" :code "E0308"
                    :label (format nil "expected `~A`, found ~A" (type-string wanted) given))))

(defun number-as-value (n type)
  "What the number N that CONSTANT-NUMBER made of a constant of TYPE is among the types."
  (case type
    (:bool (if (eql n 1) :true :false))
    (:char (code-char n))
    (t n)))

(defun const-value (expr type
                    &optional (unknown "this cannot be worked out here: what a const parameter is ~
                                        given is a literal, a constant, or what arithmetic or the ~
                                        library makes of those"))
  "What EXPR, which is written where a value stands among the types, comes
to: how long an array is, or what a const parameter is given. TYPE is the type
that is wanted of it; NIL if it is not known yet for what it is given, and then
nothing is said of its type. UNKNOWN is what is said of an EXPR that is more
than can be followed here."
  ;; (braces around it say nothing more)
  (loop while (and (eq (car expr) :block) (null (second expr)) (third expr))
        do (setf expr (third expr)))
  (when (equal expr '(:path ("_") nil))
    (return-from const-value (fresh)))
  (multiple-value-bind (meaning of) (const-parameter-named expr)
    (cond
      (meaning
       (when (and type of (not (eq type of)))
         (error (loc-error (node-loc expr)
                           (format nil "the constant `~A` is not of type `~A`" (first (second expr))
                                   (type-string type)))))
       meaning)
      ((and (eq (car expr) :lit-int) (null (third expr)) (member type '(:bool :char)))
       (value-mismatch expr type "integer"))
      ((and type (eq (car expr) :lit-float)) (value-mismatch expr type "floating-point number"))
      ((and type (eq (car expr) :lit-str)) (value-mismatch expr type "`&str`"))
      ((and (eq (car expr) :path) (null (cdr (second expr))) (null (third expr))
            (lookup-var (first (second expr)) (node-hygiene expr)))
       (error (loc-error (node-loc expr) "attempt to use a non-constant value in a constant"
                         :code "E0435")))
      ((and (eq (car expr) :unary) (eq (second expr) :neg) (int-type-p type)
            (not (int-signed-p type)))
       (error (loc-error (node-loc expr)
                         (format nil "cannot apply unary operator `-` to type `~A`" (type-string type))
                         :code "E0600")))
      (t
       (multiple-value-bind (n of) (catch 'constant-unknown (constant-number expr type))
         (cond ((null n)
                (if (eq type :usize)
                    (rust-error expr "array lengths must be integer constants")
                    (rust-error expr unknown)))
               ((and type of (not (eq type of)))
                (value-mismatch expr type (format nil "`~A`" (type-string of))))
               ((and (int-type-p (or type of)) (not (<= (int-min (or type of)) n (int-max (or type of)))))
                (rust-error expr "literal out of range for `~A`" (type-string (or type of))))
               (t (number-as-value n (or type of)))))))))

(defun const-usize (expr)
  "How long an array is, whose length is written EXPR."
  (const-value expr :usize))

(defstruct generic-alias
  "type Name<T, U> = ...: what the alias stands for depends on its arguments."
  name params syntax
  context)                              ; where it is written: see SOURCE-CONTEXT

(defvar *aliases-being-expanded* '()
  "The aliases with parameters that are being written out, innermost first.")

(defvar *aliases-being-declared* '()
  "The `type` items that are being declared, innermost first.")

(defmacro unless-unmet (form &body otherwise)
  "=> what FORM gives. Where it asks for an associated type that no impl in the
table gives, which is E0277, it is left, and what OTHERWISE gives is it. While a
program is being declared that impl may be one that is further on."
  `(handler-case ,form
     (rust-compile-error (e)
       (if (equal (compile-error-code e) "E0277")
           (progn ,@otherwise)
           (error e)))))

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
          (flet ((written-out-where-used ()
                   (set-table (crate-aliases *crate*) name
                              (make-generic-alias :name name :params params :syntax syntax
                                                  :context (source-context)))))
            ;; a mistake in it is reported here, not where it is used: but that
            ;; there is no impl for a `<Ink as Shade>::Tone` is said where it is,
            ;; and no impl of the program's is in the table yet
            (cond (params
                   (written-out-where-used)
                   (unless-unmet (alias-type (marked name) nil item) nil))
                  (t
                   (unless-unmet
                       (set-table (crate-aliases *crate*) name (resolve (resolve-type syntax)))
                     (written-out-where-used)))))))
      (setf (info item :declared) t))))

(defun alias-at (name)
  "The alias that NAME means here, if it means one: what it stands for, or a
GENERIC-ALIAS. While the items of a program are being declared, that may be
one that is written further on, which is declared now."
  (multiple-value-bind (key crate) (scoped name :type)
    (when key
      (or (gethash key (crate-aliases crate))
          (and *declaring*
               (eq crate *crate*)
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
             ;; What no impl gives of it is said of where the alias is named.
             (handler-case
                 (destructuring-bind (&optional text file offset *module* *block-uses* (*crate* *crate*))
                     (generic-alias-context alias)
                   (declare (ignore text file offset))
                   (let ((*type-env* nil)) (setf env (const-entries params)))
                   (loop for (param default const) in params
                         for i from 0
                         do (push (cons param
                                        (cond ((nth i args))
                                              (default
                                               (let ((*type-env* env) (*self-type* nil))
                                                 (argument-for default
                                                               (and const (const-parameter-type const)))))
                                              (t (fresh))))
                                  env))
                   (let ((*type-env* env) (*self-type* nil))
                     (resolve-type (generic-alias-syntax alias))))
               (rust-compile-error (e)
                 (error (if (and where (equal (compile-error-code e) "E0277"))
                            (loc-error (node-loc where) (compile-error-message e)
                                       :code "E0277" :label (compile-error-label e))
                            e)))))))))

(defun library-alias (segs)
  (gethash (format nil "~{~A~^::~}" (rest segs)) (crate-aliases *std-crate*)))

(defun library-alias-type (segs args arity)
  "The type that the path SEGS stands for, given the type arguments ARGS, where
the library declares it as another name of a type, as `io::Result<T>` is. ARITY
is told how many arguments it takes. NIL of any other path. What the crate's
table has of such a name is (PARAMS TYPE DROPS CONSTS): the names of its
parameters, the type with them in it, whether values in it are dropped, and
CONST-TYPES of the parameters."
  (let ((alias (library-alias segs)))
    (when alias
      (destructuring-bind (params type drops consts) alias
        (declare (ignore consts))
        (funcall arity (length params))
        (when drops
          (setf (crate-drops *crate*) t)) ; see drops.lisp
        (subst-params type (loop for param in params
                                 for i from 0
                                 collect (cons param (or (nth i args) (fresh)))))))))

(defun alias-string (name)
  "\"type Pair<T> = (T, T)\": the alias NAME, as it would be written."
  (let ((alias (gethash name (crate-aliases *crate*))))
    (if (generic-alias-p alias)
        (let* ((params (generic-alias-params alias))
               ;; the parameters stand for themselves
               (*type-env* (append (mapcar (lambda (param) (cons (first param) (first param))) params)
                                   (const-entries params)))
               (*self-type* nil)
               (*aliases-being-expanded* (list alias)))
          (flet ((written (syntax)
                   (handler-case (type-string (resolve-type syntax))
                     (rust-compile-error () "..."))))
            (format nil "type ~A<~{~A~^, ~}> = ~A" name
                    (loop for (name default const) in params
                          for param = (if const
                                          (format nil "const ~A: ~A" name (type-syntax-string const))
                                          name)
                          collect (if default
                                      (format nil "~A = ~A" param (type-syntax-string default))
                                      param))
                    (written (generic-alias-syntax alias)))))
        (format nil "type ~A = ~A" name (type-string alias)))))

;;; What a `use` brings into scope is found by modules.lisp, which knows
;;; where each `use` is written. These say what that means here.

(defun binding-adt (binding)
  "The struct or the enum that BINDING is of, or is of a variant of: one of
the crate's, or one that the library declares. NIL of anything else, and of a
type of the library's whose values are Lisp's own."
  (let ((variant (eq (binding-kind binding) :variant)))
    (cond ((library-binding-p binding)
           (let ((path (library-path binding)))
             (library-type-at (if variant (butlast path) path))))
          ((or variant (member (binding-kind binding) '(:struct :enum)))
           (values (gethash (binding-key binding) (crate-types (binding-crate binding))))))))

(defun imported-variant (name)
  "If NAME, written here alone, is the variant of an enum that a `use`
brought into scope: (values adt variant). The enum may be the program's, or
one of the standard library's: `Equal`, after `use std::cmp::Ordering::Equal;`
or `use std::cmp::Ordering::*;`."
  (let ((binding (and *crate* (stringp name) (not (folded-p name)) (scope-lookup name :value))))
    (when (and binding (eq (binding-kind binding) :variant))
      (let* ((adt (binding-adt binding))
             (variant (and adt (find (binding-variant binding) (adt-variants adt)
                                     :key #'variant-name :test #'string=))))
        (and variant (values adt variant))))))

(defun matched-by-name-p (name)
  "Is NAME, alone in a pattern, something that a value is matched against,
and no new variable: a variant, a constant, or a struct with no fields, that
is in sight where it is written?"
  (let ((binding (and *crate* (stringp name) (not (folded-p name)) (scope-lookup name :value))))
    (and binding
         (case (binding-kind binding)
           ((:variant :const) t)
           (:struct (let ((adt (binding-adt binding)))
                      (and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :unit))))))))

(defun parameter-defaults (adt from args)
  "The defaults of the type parameters of the generic definition ADT, from
the one numbered FROM on, given the arguments ARGS for the ones before: a list
as long as its parameters, with NIL where there is no default."
  ;; (an impl may be of one that is no more than a name yet: what it was read as
  ;; is all that is asked)
  (let ((item (get (adt-sym adt) 'rust-item)))
    (let ((env '()) (types '()) (crate (and item (item-crate item))))
      (loop for (name nil default const) in (and item (getf (cdr item) :generics))
            for i from 0
            do (let ((ty (cond ((< i from) (nth i args))
                               (default (let ((*crate* crate) (*type-env* env) (*self-type* nil)
                                              (*module* (getf (cdr item) :module))
                                              (*block-uses* (getf (cdr item) :frames)))
                                          (resolve (argument-for
                                                    default
                                                    (and const (const-parameter-type const)))))))))
                 (push ty types)
                 (when ty (push (cons name ty) env))))
      (nreverse types))))

(defun iterator-item (ty name syn)
  "What TY yields, given that it stands inside NAME<..>, one of the standard
library's own names for an iterator: std::iter::Rev<I>, Chain<A, B>, ..."
  (let ((iterator (std-trait "Iterator")) (item (fresh)))
    (cond ((and (not (tv-p (prune ty))) (unify ty (list :iter item))) item)
          ((eq (implements ty iterator) :no)
           (rust-error syn "`~A<..>` is made from an iterator, and `~A` is not one" name (type-string ty)))
          (t (project ty iterator "Item")))))

(defun closure-gives (ty params ret name syn)
  "The type TY stands inside NAME<..>, one of the standard library's names for
an iterator, for the closure that it calls: with PARAMS, and what it gives is
of the type RET."
  (unless (unify ty (list :fn params ret))
    (rust-error syn "`~A<..>` is made with a function, and `~A` is not one that it can call"
                name (type-string ty))))

(defmacro compiles-p (&body body)
  "Run BODY, which type-checks something that is allowed not to. True if it
did; otherwise nothing it settled stays settled, and nothing is reported."
  `(let ((*trail* (list nil)) (*warnings* nil) (done nil) (found (list nil)))
     (unwind-protect
          (setf done (handler-case (let ((*move-errors* found)) ,@body t)
                       (rust-compile-error () nil)))
       (unless done
         (dolist (v (car *trail*)) (setf (tv-ref v) nil))))
     ;; what checks, and uses a value it has moved, is wrong all the same
     (when done (keep-move-errors (car found)))
     done))

(defun value-named-by (syn)
  "If SYN, an argument that was read as a type, is a path that names a const
parameter or a constant: that path, as an expression."
  (when (and (eq (car syn) :t-path) (null (third syn)))
    (let ((segs (second syn)))
      (when (if (and (null (cdr segs)) (assoc (first segs) *type-env* :test #'string=))
                (const-parameter (first segs))
                (and *crate* (not (folded-p (first segs))) (const-item-at segs)
                     ;; (a name may be both, and `fmt::Error` is: it is the type then)
                     (null (walk-path segs (here) :type :frames (frames)))))
        (mark syn (list :path segs nil))))))

(defun resolve-type-argument (syn)
  "One of the types that something was given by name, as in `parse::<u8>()`,
or a value, as in `first_chunk::<4>()`: where it is not known yet for what
parameter it is. See ARGUMENT-FOR."
  (let ((value (if (eq (car syn) :t-const) (second syn) (value-named-by syn)))
        (made nil))
    (cond ((null value) (resolve-type syn))
          ;; (what is wrong with it is said when it is known what it is for)
          ((compiles-p (setf made (const-value value nil))) made)
          (t (fresh)))))

(defun argument-for (syn type)
  "What SYN, one of the arguments that a path is given, stands for: a type,
for a type parameter. TYPE is not NIL for a const parameter, and is the type
of its values: then it is a value."
  (flet ((wrong (given wanted)
           (coded-error (node-loc syn) "E0747" "~A provided when a ~A was expected" given wanted)
           (setf *tainted* t)
           (fresh)))
    (cond ((eq (car syn) :t-infer) (fresh))
          (type
           (let ((value (if (eq (car syn) :t-const) (second syn) (value-named-by syn))))
             (cond (value (const-value value type))
                   (t (resolve-type syn) ; (which says so, if it is nothing at all)
                      (wrong "type" "constant")))))
          ((or (eq (car syn) :t-const) (value-named-by syn)) (wrong "constant" "type"))
          (t (resolve-type syn)))))

(defun arguments-for (syns types)
  "ARGUMENT-FOR each of SYNS. TYPES has for each parameter what the values of
a const parameter are of, and NIL for a type parameter; it is NIL if there is
none of the first kind. (There may be more of SYNS than that: how many there
are is looked at later.)"
  (loop with some = types
        for syn in syns
        for more = types then (rest more)
        collect (if (and some (null more))
                    (resolve-type-argument syn)
                    (argument-for syn (first more)))))

(defun const-types (params syntax)
  "What ARGUMENTS-FOR asks of PARAMS, parameters as they were read: NIL if all
of them are type parameters. SYNTAX finds in one what the values are of."
  (and (cl:some syntax params)
       (loop for param in params
             for syn = (funcall syntax param)
             collect (and syn (const-parameter-type syn)))))

(defun adt-const-types (sym)
  "CONST-TYPES of the parameters of the struct or enum SYM."
  (let* ((item (get sym 'rust-item))
         (generics (getf (cdr item) :generics)))
    (and (cl:some #'fourth generics)
         (with-item-scope (item) (const-types generics #'fourth)))))

(defun give-arguments (node ty syns)
  "TY is the type of a struct or an enum, for which nothing has said yet what
it is made of, and NODE names it with SYNS: `Wrapper::<i32>(5)`. => TY."
  (when (and syns (eq (type-head ty) :adt))
    (loop for given in (arguments-for syns (adt-const-types (second ty)))
          for arg in (cddr ty)
          do (must-unify node arg given)))
  ty)

(defun resolve-type (syn)
  (ecase (car syn)
    (:t-ref (list :ref (second syn) (resolve-type (third syn))))
    (:t-ptr (list :ptr (second syn) (resolve-type (third syn))))
    (:t-async (list :std 'async-block (resolve-type (second syn))))
    (:t-tuple (tuple-type (mapcar #'resolve-type (second syn))))
    (:t-array (list :array (resolve-type (second syn)) (const-usize (third syn))))
    (:t-slice (list :slice (resolve-type (second syn))))
    (:t-fn (list* :fn (mapcar #'resolve-type (second syn)) (resolve-type (third syn))
                  (fn-trait-mark (fourth syn) (fifth syn))))
    (:t-never :never)
    (:t-infer (fresh))
    ;; (where a constant may stand, RESOLVE-TYPE-ARGUMENT is asked)
    (:t-const (coded-error (node-loc syn) "E0747" "constant provided when a type was expected")
     (setf *tainted* t)
     (fresh))
    (:t-dyn (resolve-dyn-type syn))
    (:t-qpath
     (destructuring-bind (self-syn trait-syn name &optional own) (cdr syn)
       (let* ((self-type (resolve-type self-syn))
              (trait (and trait-syn (trait-named trait-syn))))
         (or (projection self-type name trait syn
                         ;; `<[T] as Index<I>>::Output`: of the trait with that argument
                         (and trait (trait-params trait)
                              (trait-arguments trait trait-syn self-type))
                         (mapcar #'resolve-type own))
             (if (and trait (member name (trait-assoc-types trait) :test #'string=))
                 (error (unmet-error (node-loc (if *fn-ret* self-syn syn)) self-type trait
                                     (and (trait-params trait)
                                          (trait-arguments trait trait-syn self-type))))
                 (rust-error syn "cannot find the associated type `~A` of `~A`"
                             name (type-string self-type)))))))
    (:t-binding
     (rust-error syn "`~A = ...` only means something in a trait bound such as `impl Iterator<Item = u32>`"
                 (second syn)))
    (:t-path (resolve-path-type syn))))

(defun no-such-trait (where segs go-on rust-has-it)
  "The path SEGS, where a trait is named at WHERE, names no trait that is
known here: an error. If it names nothing at all, that is said as rustc says
it; and with GO-ON it is no more than said, for the compiler to go on with
nothing in the trait's place: => NIL. With RUST-HAS-IT the path names a trait
that the library declares for its name, and that nothing is made of here: it
is not for this to say that Rust would refuse it, and nothing can be made of
what names it."
  (let ((name (car (last segs))))
    (cond (rust-has-it
           (let ((path (let ((*path-use* :trait)) (fold-path segs :type))))
             (rust-error where "the standard library's `~{~A~^::~}` is not supported" path)))
          (go-on
           (coded-error (or (segment-loc segs 0) (node-loc where)) (no-trait-code name)
                        "cannot find trait `~A` in this scope" name)
           (setf *tainted* t)
           nil)
          (t (unresolved-name where segs :trait)))))

(defun own-const-types (key)
  "CONST-TYPES of the parameters of the type, the alias or the trait of the
program's that KEY, the first name of a folded path, is of."
  (let ((adt (own-type key)) (alias (alias-at key)))
    (cond ((generic-alias-p alias)
           (and (cl:some #'third (generic-alias-params alias))
                (destructuring-bind (&optional text file offset *module* *block-uses* (*crate* *crate*))
                    (generic-alias-context alias)
                  (declare (ignore text file offset))
                  (const-types (generic-alias-params alias) #'third))))
          (adt (adt-const-types (adt-sym adt)))
          (t (let ((trait (own-trait key)))
               (and trait (trait-const-types trait)))))))

(defun resolve-path-type (syn)
  "The type that the path SYN names: `Tree`, `orchard::Tree`, `Vec<Tree>`,
`io::Result<()>`, `T::Item`."
  (multiple-value-bind (folded failed) (let ((*path-use* :type)) (fold-path (second syn) :type))
    (when failed
      ;; nothing can be made of it, which has been said: anything will do
      (setf *tainted* t)
      (return-from resolve-path-type (fresh)))
    (let* ((own (folded-p (first folded)))
           (segs folded)
           (name (car (last segs)))
           (head (and (cdr segs) (nth (- (length segs) 2) segs)))
           ;; What the library has is named by a path that FOLD-PATH made of
           ;; what was written: `Result` with no `use` is the prelude's, and
           ;; `HashMap` with none is nothing.
           (library (library-path-p segs))
           (args (arguments-for (third syn)
                                (and (third syn)
                                     (cond (own (own-const-types (first segs)))
                                           (library (fourth (library-alias segs))))))))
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
                     (let ((said (cdr (assoc (format nil "Self::~A" name) *type-env*
                                             :test #'string=))))
                       (cond (said
                              (when (and (null args) (unplaced-p said name))
                                (coded-error (segment-loc (second syn) 1) "E0107"
                                             "missing generics for associated type `~A::~A`"
                                             (trait-name (get (third said) 'trait)) name))
                              (given-its-own said name args))
                             (*self-type* (projection *self-type* name nil syn nil args)))))
                (and (null (cdr segs)) (const-parameter name)
                     (error (loc-error (node-loc syn) (format nil "cannot find type `~A` in this scope" name)
                                       :code "E0573"
                                       :label "this is a const parameter, and no type")))
                (and (null (cdr segs)) (cdr (assoc name *type-env* :test #'string=)))
                ;; T::Item, for a type parameter T
                (and head (null (cddr segs))
                     (let ((subject (assoc head *type-env* :test #'string=)))
                       (and subject
                            (or (projection (cdr subject) name nil syn nil args)
                                (rust-error syn "cannot find the associated type `~A` of `~A`"
                                            name (type-string (cdr subject)))))))
                ;; a type of the language, by its name alone or as the
                ;; library has it, `std::primitive::u8`
                (let ((prim (and (or (null (cdr segs))
                                     (and (library-path-p segs) (equal head "primitive")))
                                 (type-name-keyword name))))
                  (and prim (progn (arity 0) prim)))
                (and (or (null (cdr segs)) (and (library-path-p segs) (equal head "primitive")))
                     (string= name "str")
                     (progn (arity 0) :str))
                (and (string= name "Self") (null (cdr segs))
                     (or *self-type* (rust-error syn "`Self` is only available inside an impl or a trait")))
                (and library (library-type-named syn segs name head args #'arg #'arity #'applied))
                (cond ((cdr segs)
                       (rust-error syn "cannot find type `~A` in this scope" name))
                      (t
                       ;; one name that means nothing here: say so, and go on
                       (coded-error (or (segment-loc (second syn) 0) (node-loc syn)) "E0425"
                                    "cannot find type `~A` in this scope" name)
                       (setf *tainted* t)
                       (fresh)))))))))

(defun library-type-named (syn segs name head args arg arity applied)
  "The type of the library's that is called NAME, in the module or after the
type HEAD: SEGS is the path, and ARGS the types written after it. ARG, ARITY
and APPLIED are RESOLVE-PATH-TYPE's. NIL if the library has none of the name."
  (declare (ignorable args))
  (flet ((arg (i) (funcall arg i))
         (arity (n) (funcall arity n))
         (applied (adt) (funcall applied adt)))
            (or
                ;; io::Result<T>, LockResult<T> ...
                (library-alias-type segs args #'arity)
                ;; Path, OsString, path::Display ...
                (let ((opaque (opaque-type-named name head)))
                  (when (member opaque *dropped-opaque-types*)
                    (setf (crate-drops *crate*) t)) ; see drops.lisp
                  (and opaque (progn (arity 0) opaque)))
                ;; BufReader<File>
                (let ((generic (std-generic-named name head)))
                  (when (member (first generic) *dropped-kinds*)
                    (setf (crate-drops *crate*) t)) ; see drops.lisp
                  (and generic
                       (let ((defaults (type-argument-defaults (first generic))))
                         (arity (third generic))
                         (list* :std (first generic)
                                (loop for i below (third generic)
                                      collect (or (nth i args) (nth i defaults) (arg i)))))))
                (io-iterator-type name head #'arity)
                (string-case name
                  ("String" (arity 0) :string)
                  ("str" (arity 0) :str)
                  ("ParseIntError" (arity 0) :parse-int-error)
                  ;; (what a conversion that cannot fail has for its error is `!`)
                  ("Infallible" (arity 0) :never)
                  ("ParseFloatError" (arity 0) :parse-float-error)
                  ("Vec" (arity 1) (list :vec (arg 0)))
                  ("Option" (arity 1) (list :option (arg 0)))
                  ("Result" (arity 2) (list :result (arg 0) (arg 1)))
                  ("Box" (arity 1) (list :box (arg 0)))
                  ("Formatter" (arity 0) :formatter)
                  ("Error" (and (equal head "fmt") (progn (arity 0) :fmt-error)))
                  ;; the iterators by their own names: std::vec::IntoIter<T>, std::iter::Rev<I> ...
                  ("IntoIter" (arity 1) (list :iter (arg 0)))
                  ("Iter" (arity 1) (list :iter (list :ref nil (arg 0))))
                  ("Chars" (arity 0) (list :iter :char))
                  ("Components" (arity 0)
                   (list :iter (list :adt (adt-sym (gethash "Component" *builtin-types*)))))
                  (("ChunksExact" "RChunksExact") (arity 1)
                   (list :iter (list :ref nil (list :slice (arg 0)))))
                  (("ChunksExactMut" "RChunksExactMut") (arity 1)
                   (list :iter (list :ref t (list :slice (arg 0)))))
                  (("Cycle" "Rev" "Skip" "Take" "StepBy" "Peekable")
                   (arity 1)
                   (list :iter (iterator-item (arg 0) name syn)))
                  ("Enumerate" (arity 1) (list :iter (list :tuple :usize (iterator-item (arg 0) name syn))))
                  ("Chain"              ; (`io::Chain` is a struct)
                   (unless (equal head "io")
                     (arity 2)
                     (let ((item (iterator-item (arg 0) name syn)))
                       (unless (unify item (iterator-item (arg 1) name syn))
                         (rust-error syn "the two iterators of `Chain<~A, ~A>` yield different things"
                                     (type-string (arg 0)) (type-string (arg 1))))
                       (list :iter item))))
                  ;; what the closure gives: the item, or that in an Option
                  (("Map" "FilterMap" "MapWhile")
                   (arity 2)
                   (let ((item (fresh)))
                     (closure-gives (arg 1) (list (iterator-item (arg 0) name syn))
                                    (if (string= name "Map") item (list :option item)) name syn)
                     (list :iter item)))
                  ("Scan"
                   (arity 3)
                   (let ((item (fresh)))
                     (closure-gives (arg 2) (list (list :ref t (arg 1)) (iterator-item (arg 0) name syn))
                                    (list :option item) name syn)
                     (list :iter item)))
                  (("FromFn" "RepeatWith" "OnceWith")
                   (unless (equal head "fmt") ; (std::fmt has a FromFn, which is none)
                     (arity 1)
                     (let ((item (fresh)))
                       (closure-gives (arg 0) '() (if (string= name "FromFn") (list :option item) item)
                                      name syn)
                       (list :iter item))))
                  ("Zip" (arity 2) (list :iter (list :tuple (iterator-item (arg 0) name syn)
                                                     (iterator-item (arg 1) name syn)))))
                (let ((adt (library-type-at segs)))
                  (and adt (applied adt)))
                (and (std-trait name)
                     (rust-error syn "`~A` is a trait, not a type: write `dyn ~:*~A` or `impl ~:*~A`" name)))))

(defparameter *marker-traits* '("Send" "Sync" "Sized" "Unpin" "UnwindSafe" "RefUnwindSafe")
  "Bounds that say nothing a garbage-collected, single-threaded Rust needs to know.")

(defvar *impls-for-objects* '()
  "While the items of a program are declared: (trait type markers item) for each
impl that is for a trait object's type. See NOTE-IMPL-FOR-OBJECT.")

(defparameter *gone-through-traits*
  '("Iterator" "DoubleEndedIterator" "ExactSizeIterator" "FusedIterator" "IntoIterator")
  "The traits of what a `for` goes through: every iterator is one type here.")

(defvar *objects* nil
  "What has been worked out of the object types of what is being compiled: a
table from a type to a list of (bound . impls), one for each of its traits.
Made when it is first wanted: see OBJECT-IMPLS.")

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
  "dyn Shape, dyn Listener<Knock>, impl Shape + Send, impl Fn(i32) -> i32,
impl Iterator<Item = T>. The first two are written out in objects.lisp."
  (destructuring-bind (bounds impl) (cdr syn)
    (let ((traits '())
          (given '()))                  ; what each of them is given
      (flet ((among (trait bound)
               (unless (or impl (check-object-of trait bound syn))
                 ;; (which has been said: anything will do in its place)
                 (return-from resolve-dyn-type (fresh)))
               ;; (`impl PartialEq<str> + PartialEq<u8>` is of the one trait twice)
               (let ((gives (object-trait-given bound trait impl)))
                 (unless (loop for sym in traits
                               for other in given
                                 thereis (and (eq sym (trait-sym trait)) (equal other gives)))
                   (push (trait-sym trait) traits)
                   (push gives given)))))
        (dolist (bound bounds)
          (unless (member (car bound) '(:t-fn :t-path))
            (rust-error bound "expected the name of a trait here"))
          (when (eq (car bound) :t-fn)  ; a closure type
            (return-from resolve-dyn-type (closure-type-among bound bounds)))
          (multiple-value-bind (own library) (trait-path (second bound))
            ;; (LIBRARY: the name of the library's trait, if it is one)
            (let ((name (or library (car (last (second bound))))))
              (cond (own (among own bound))
                    ((and library (member name *marker-traits* :test #'string=)))
                    ((and library (member name *gone-through-traits* :test #'string=))
                     (let ((item (find "Item" (bindings-of bound) :key #'second :test #'string=)))
                       (return-from resolve-dyn-type
                         (list :iter (if item (resolve-type (third item)) (fresh))))))
                    (t
                     (among (or (and library
                                     (std-trait (if (string= name "ToString") "Display" name)))
                                (no-such-trait bound (second bound) t (and library t))
                                (return-from resolve-dyn-type (fresh)))
                            bound))))))
        (unless traits
          (rust-error syn "a `~:[dyn~;impl~]` type needs at least one trait" impl))
        (list* :dyn (nreverse traits) (and impl t) (apply #'append (nreverse given)))))))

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

(defun field-specs (prefix rust-path fields where &optional template)
  "((rust-name type accessor-symbol) ...) for a struct or variant. A TEMPLATE,
which is a struct or an enum with type parameters, has no accessors: what is
made from it has, each its own (PAIR<U8>-P). So its fields have none, and the
names are left to whatever else wants them."
  (loop for (fname syn) in fields
        collect (list fname
                      (resolve (resolve-type syn))
                      (and (not template)
                           (lisp-symbol (format nil "~A-~A" prefix (lisp-name fname)) :function
                                        (format nil "~A.~A" rust-path fname) where)))))

(defun declare-adt-shell (item)
  "Phase 1: make the type's name known, so types can mention each other."
  (let* ((name (getf (cdr item) :name)) ; its key: see modules.lisp
         (sym (lisp-symbol (lisp-name (key-name name)) :type name item))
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
    (let ((shell (if (and old (equal (adt-params old) params))
                     old
                     (make-adt :name (shown-name name) :sym sym :params params
                               :kind (if (eq (car item) :struct) :struct :enum)))))
      (set-table (crate-types *crate*) name shell)
      ;; (which an impl may be of before it has its fields: INSTALL-ADT)
      (unless (get sym 'adt)
        (push (lambda () (setf (get sym 'adt) nil)) *undo-log*)
        (setf (get sym 'adt) shell)))))

(defun with-records-of-the-runtime (name variants)
  "VARIANTS, the descriptions of the variants of an enum of the library's that
is declared with `#[records = NAME]`: each that has a field is a struct that
the runtime has, `cow-borrowed`, whatever type arguments the enum is made
for, and NAME-value is what every one of them holds."
  (flet ((called (control &rest arguments)
           (let ((wanted (string-upcase (apply #'format nil control arguments))))
             (or (find-symbol wanted :clrust.runtime)
                 (error "the runtime has no `~A`" wanted)))))
    (loop for variant in variants
          for vname = (getf variant :name)
          collect (if (getf variant :fields)
                      (list* :sym (called "~A-~A" name vname)
                             :ctor (called "MAKE-~A-~A" name vname)
                             :fields (loop for (fname type) in (getf variant :fields)
                                           collect (list fname type (called "~A-VALUE" name)))
                             (loop for (key value) on variant by #'cddr
                                   unless (member key '(:sym :ctor :fields))
                                     append (list key value)))
                      ;; (one that has none is a keyword, as in any enum)
                      variant))))

(defun adt-description (item &optional instance-of)
  "Phase 2: the full plain-data description of a struct or enum. For a
generic one that is its definition, over its type parameters; INSTANCE-OF,
\(pair :i32), asks for the struct made from it for those type arguments,
which are what the parameters mean in *TYPE-ENV*."
  (let* ((plist (cdr item))
         (name (shown-name (getf plist :name)))
         ;; (the name that it was given when it was declared, or for a struct
         ;; made from a generic one the name that it is given now: what is
         ;; made for the type is named after that, whichever it is)
         (sym (if instance-of
                  (lisp-symbol (type-own-name (cons :adt instance-of)) :type
                               (type-string (cons :adt instance-of)) item)
                  (lisp-symbol (lisp-name (key-name (getf plist :name))) :type
                               (getf plist :name) item)))
         (lname (symbol-name sym))
         (phantom (and (eq *crate* *std-crate*) (string= name "PhantomData")))
         ;; (the standard library's PhantomData<T> is Copy whatever T is)
         (copy (and (derives-p item "Copy")
                    (or phantom
                        (null instance-of)
                        (every #'copy-type-p (type-arguments (find-adt (first instance-of))
                                                             (rest instance-of))))))
         ;; ... and prints as `PhantomData<f32>`
         (shown (if (and instance-of phantom)
                    (type-string (cons :adt instance-of))
                    name))
         (generic (cond (instance-of (list :instance-of instance-of))
                        ((getf plist :generics)
                         (list :params (mapcar #'first (getf plist :generics))))))
         ;; (with type parameters and none of them chosen: no Lisp type itself)
         (template (and (getf generic :params) t))
         ;; #[repr(C)], #[repr(u8)]: what std::mem::size_of goes by
         (repr (loop for attr in (getf plist :attrs)
                     when (equal (first attr) "repr") append (rest attr)))
         ;; (a number cannot say that it is to be dropped: see NUMBER-FIELD)
         (repr (if (dropped-by-impl-p (if instance-of (first instance-of) sym))
                   (remove "transparent" repr :test #'string=)
                   repr))
         (generic (if repr (list* :repr repr generic) generic))
         ;; (what a derive writes for it, each a function: see DERIVED-FUNCTIONS.
         ;; A struct of the library's own that takes no type arguments is
         ;; defined by no compilation, and so nothing is written for it)
         (functions (and (not template)
                         (or instance-of (not (eq *crate* *std-crate*)))
                         (derived-functions item lname shown)))
         (generic (if functions (list* :functions functions generic) generic)))
    (flet ((maker (lisp rust)           ; %MAKE-POINT: what compiled code makes one with
             (lisp-symbol (format nil "%MAKE-~A" lisp) :function (cons "what makes a" rust) item)))
      (ecase (car item)
        (:struct
         (list* :name shown :sym sym :kind :struct :style (getf plist :style)
                :copy copy
                :derives (derived-traits item)
                :ctor (maker lname name)
                :fields (field-specs lname name (getf plist :fields) item template)
                generic))
        (:enum
         (let ((next-disc 0)
               (disc-type (or (repr-integer repr) :isize))
               (records (second (attr-named (getf plist :attrs) "records"))))
           (when records (setf (get sym 'runtime-record) records))
           (list* :name name :sym sym :kind :enum
                 :copy copy
                 :derives (derived-traits item)
                 :variants
                 (funcall
                  (if records
                      (lambda (variants) (with-records-of-the-runtime records variants))
                      #'identity)
                 (loop for v in (getf plist :variants)
                       collect
                       (let* ((vname (getf v :name))
                              (path (format nil "~A::~A" name vname))
                              (unit (eq (getf v :style) :unit))
                              ;; A unit variant is its keyword, and nothing else:
                              ;; the enum's own, whatever it is an enum of. One
                              ;; with fields is a struct, named after the enum.
                              (keyword (and unit (variant-keyword-for (getf plist :name) name vname item)))
                              (vsym (and (not unit)
                                         (lisp-symbol (format nil "~A-~A" lname (lisp-name vname))
                                                      :type path item)))
                              (vlname (and vsym (symbol-name vsym)))
                              (disc (if (getf v :disc)
                                        (discriminant-number (getf v :disc) disc-type next-disc)
                                        next-disc)))
                         (setf next-disc (1+ disc))
                         (list :name vname :style (getf v :style)
                               :sym vsym
                               :ctor (and vsym (maker vlname path))
                               :keyword keyword
                               :disc disc
                               :default (and (attr-named (getf v :attrs) "default") t)
                               :fields (and vsym (field-specs vlname path (getf v :fields) item
                                                              template))))))
                 generic)))))))

(defun dropped-by-impl-p (sym)
  "Is there an `impl Drop` of the struct or the enum whose symbol is SYM?"
  (let ((drop (std-trait "Drop")))
    (and drop (find sym (trait-impls drop) :key #'impl-of-type) t)))

(defun impl-of-type (impl)
  "The symbol of the struct or the enum that IMPL is of, or NIL."
  (let ((of (prune (timpl-self-type impl))))
    (and (eq (type-head of) :adt) (second of))))

(defun check-dropped-numbers (items)
  "Refuse an `impl Drop` among ITEMS of a struct that an earlier compilation made
the number that is in it: nothing that was compiled then would drop one."
  (do-items (item items)
    (when (and (eq (car item) :impl) (info item :impl))
      (let* ((impl (info item :impl)) (of (timpl-self-type impl)))
        (when (and (eq (timpl-trait impl) (std-trait "Drop")) (number-struct-p of))
          (rust-error item "`~A` is the number in it, for it is marked `#[repr(transparent)]`, and ~
                            was compiled without this: write its `impl Drop` where the struct is"
                      (type-string of)))))))

(defun with-copier (description item)
  "DESCRIPTION, of the struct or enum that ITEM declares, with the name of the
function that copies one among its :FUNCTIONS, as :COPY, where Rust copies
such a value and there is something in it to copy. It is written where the type
is defined: see COPIER-FORM."
  (destructuring-bind (&key name sym copy fields variants functions params instance-of
                       &allow-other-keys)
      description
    (when (and copy
               (or fields (cl:some (lambda (variant) (getf variant :sym)) variants))
               (not (get sym 'runtime-record))
               ;; (as for what a derive writes: such a one is defined by no compilation)
               (null params)
               (or instance-of (not (eq *crate* *std-crate*))))
      (setf (getf description :functions)
            (list* :copy (copier-name sym name item) functions)))
    description))

(defparameter *derived-functions*
  '(("PartialEq" :eq "eq") ("PartialOrd" :partial-cmp "partial_cmp") ("Ord" :cmp "cmp")
    ("Clone" :clone "clone") ("Hash" :hash "hash"))
  "The traits for which a `#[derive]` writes a function (docs/adr/0022): the
name of each, the key that its function has in what the struct or the enum
knows of itself and in what the runtime knows (REGISTER-IMPL), and the method
that the function is.")

(defun any-hasher ()
  "What the `hash<H: Hasher>` of an impl is made for when the impl is
declared: its H, which is `impl Hasher`. That is any hasher there is, the
library's own or one of the program's (rt-hash.lisp), and so the function is
the type's `hash`, whatever a map hashes with (TYPE-FUNCTION)."
  (list (list :dyn (list (trait-sym (std-trait "Hasher"))) t)))

(defun derived-functions (item lisp rust)
  "The functions that the `#[derive]`s of ITEM write for the struct or enum
that it declares, which is LISP in Lisp and RUST in Rust: (:eq POINT.PARTIAL-EQ.EQ
:clone POINT.CLONE.CLONE). Each is named as the function of an impl of the
program's would be, and is written where the type is defined: see
DERIVED-FORMS."
  (let ((derived (derived-traits item)))
    (loop for (trait key method) in *derived-functions*
          for declared = (and (member trait derived :test #'string=) (std-trait trait))
          when declared
            append (list key
                         (lisp-symbol (format nil "~A.~A.~A" lisp
                                              (symbol-key-name (trait-sym declared))
                                              (lisp-name method))
                                      :function (format nil "<~A as ~A>::~A" rust trait method)
                                      item)))))

(defun repr-integer (repr)
  "The integer type that REPR names, the words of the #[repr] of an enum: the
one that the numbers of its variants are of. NIL where it names none, and
they are each an isize."
  (loop for word in repr
        for type = (type-name-keyword word)
        when (and type (int-type-p type)) return type))

(defun discriminant-number (expr type next)
  "The number that EXPR gives a variant: `Late = BASE as i8 + 3`. TYPE is the
integer type that the numbers of its enum are of. Where EXPR is none, that is
said, and the variant has NEXT, the one after the variant before it."
  (handler-case
      (const-value expr type
                   "this cannot be worked out here: the number of a variant is a literal, a ~
                    constant, or what arithmetic or the library makes of those")
    (rust-compile-error (e)
      (unless (compile-error-code e) (error e))
      (say-kept e)
      next)))

(defun check-discriminants (item variants type)
  "VARIANTS are those of the enum ITEM, each with its number, which is one of
the integer type TYPE: is there room for it, and is it no other's? TYPE is NIL
where the enum does not say what it is: then only an enum of which no variant
has fields may number them."
  (when (and (null type)
             (find-if (lambda (v) (getf v :disc)) (getf (cdr item) :variants))
             (find :unit variants :key (lambda (v) (getf v :style)) :test-not #'eq))
    (coded-error (node-loc item) "E0732"
                 "`#[repr(inttype)]` must be specified for enums with explicit discriminants and ~
                  non-unit variants"))
  (unless type (setf type :isize))
  (loop for v in variants
        for written in (getf (cdr item) :variants)
        when (> (getf v :disc) (int-max type))
          do (coded-error (node-loc written) "E0370" "enum discriminant overflowed")
             (return))
  (loop for (v . later) on variants
        for n = (getf v :disc)
        when (and (find n later :key (lambda (v) (getf v :disc)))
                  (eq v (find n variants :key (lambda (v) (getf v :disc)))))
          do (coded-error (node-loc item) "E0081" "discriminant value `~D` assigned more than once" n)))

(defun note-called-in-full (sym item)
  "Remember what rustc calls the struct, the enum or the trait ITEM, whose
symbol is SYM, where it is asked by a program, and how many lifetimes it
has: see TYPE-IN-FULL."
  (unless (eq *crate* *std-crate*)
    (setf (get sym 'called-in-full)
          ;; (one that a function declares has that before it: see OWN-NAME)
          (destructuring-bind (name &optional inside again)
              (uiop:split-string (key-name (getf (cdr item) :name)) :separator "#")
            (declare (ignore again))
            (cons (format nil "~A~{::~A~}~@[::~A~]::~A" (or (crate-called *crate*) (crate-name))
                          (module-path (item-module item))
                          (and inside (substitute-string "::" "." inside))
                          name)
                  (getf (cdr item) :lifetimes))))))

(defun install-adt (item)
  (let* ((params (mapcar #'first (getf (cdr item) :generics)))
         (own (mapcar (lambda (name) (list :param name)) params))
         (env (append (mapcar #'cons params own)
                      (const-entries (getf (cdr item) :generics) #'fourth)))
         (description (let ((*type-env* (append env *type-env*))
                            (*self-type* (list* :adt
                                                 (adt-sym (gethash (getf (cdr item) :name)
                                                                   (crate-types *crate*)))
                                                 own))
                            ;; (which trait's `Item` an `I::Item` is)
                            (*scope-bounds* (adt-own-bounds item env t)))
                        ;; (what a type parameter is when it is left out,
                        ;; `struct Shelf<T = Crate>`, names something where it
                        ;; is written, used or not)
                        (loop for (nil nil default const) in (getf (cdr item) :generics)
                              when default
                                do (argument-for default (and const (const-parameter-type const))))
                        (with-copier (adt-description item) item)))
         (sym (getf description :sym))
         (known (get sym 'adt))
         (old (and known (adt-shape known) known)) ; (and not what DECLARE-ADT-SHELL made)
         (old-variants (and old (mapcar #'variant-sym (adt-variants old)))))
    (push (lambda ()
            (setf (get sym 'adt) known)
            (dolist (v old-variants) (when v (setf (get v 'variant-of) old))))
          *undo-log*)
    (when (eq (car item) :enum)
      (check-discriminants item (getf description :variants)
                           (repr-integer (getf description :repr))))
    (let ((promised (adt-promised (gethash (getf (cdr item) :name) (crate-types *crate*))))
          (adt (register-adt description)))
      ;; (as an `unsafe impl Send` of the program's was)
      (when promised (setf (adt-promised adt) promised))
      (when (and old (not (eq old adt)))
        (rust-warn item "`~A` was redefined with a different shape; values made from the old ~
definition are now obsolete, and its methods must be compiled again" (adt-name adt)))
      (set-table (crate-types *crate*) (getf (cdr item) :name) adt)
      (note-generic-definition adt item (and old (not (eq old adt))))
      (when (and (eq *crate* *std-crate*) (null params)) (setf (get sym 'library-type) t))
      (note-called-in-full sym item)
      ;; (an `impl Copy` of the program's was declared before it)
      (when (find-if (lambda (impl)
                       (and (not (timpl-derived impl))
                            (let ((of (prune (timpl-self-type impl))))
                              (and (eq (type-head of) :adt) (eq (second of) sym)))))
                     (trait-impls (std-trait "Copy")))
        (setf (adt-copy-p adt) t))
      adt)))

;;; ------------------------------------------------------------------
;;; A type that would have no size
;;;
;;; A value of a struct or an enum has its fields in it, and not pointers to
;;; them: so a type that has itself for a field, with no pointer in between,
;;; would have no size. rustc refuses it (E0072), whether or not a value of it
;;; is ever made; and it has to be refused here, where whatever goes over the
;;; fields of a type, to ask what its values are made of, would never be done.

(defparameter *std-kinds-holding*
  '((buf-reader 0) (buf-writer 0) (cursor 0) (take 0) (ref-cell 0) (cell 0)
    (mutex 0) (rw-lock 0) (poison-error 0) (try-lock-error 0)
    (send-error 0) (try-send-error 0)
    (once-lock 0) (once-cell 0) (lazy-lock 0) (lazy-cell 0)
    (manually-drop 0) (maybe-uninit 0) (unsafe-cell 0) (pin 0))
  "Those of *STD-GENERICS* whose values have a value of a type argument in
them, each with which of its arguments: a `Cell<T>` has a T in it, where an
`Rc<T>` and a `HashMap<K, V>` have pointers to what they hold.")

(defun held-types (ty)
  "The types that a value of the type TY has values of in it, where TY is no
struct or enum: what a tuple, an array, an Option or a Result is of, and what
a RefCell holds. A Box, a Vec and a reference have a pointer. TY is pruned."
  (case (type-head ty)
    (:tuple (cdr ty))
    ((:array :option) (list (second ty)))
    (:result (list (second ty) (third ty)))
    (:std (loop for i in (cdr (assoc (second ty) *std-kinds-holding*))
                collect (nth i (cddr ty))))))

(defun held-parameters (def known)
  "Which of its type parameters the values of DEF, a struct or an enum, have
values of in them: where each is among the parameters. `struct Case<T> {
inside: T }` has a T in it, and `struct Stamp<T> { of: PhantomData<T> }` has
none. KNOWN is a table of what has been asked: a struct or an enum => those."
  (multiple-value-bind (held asked) (gethash def known)
    (if asked
        held
        (let ((held '()))
          ;; (a type that is asked about in itself would have no size, which
          ;; is said; and it has no more in it than it was found to have)
          (setf (gethash def known) '())
          (labels ((walk (ty)
                     (let ((ty (prune ty)))
                       (case (type-head ty)
                         (:param (let ((i (position (second ty) (adt-params def) :test #'equal)))
                                   (when i (pushnew i held))))
                         (:adt (let ((inner (find-adt (second ty))))
                                 (when inner
                                   (dolist (i (held-parameters inner known))
                                     (when (nth i (cddr ty)) (walk (nth i (cddr ty))))))))
                         (t (mapc #'walk (held-types ty)))))))
            (mapc #'walk (adt-field-types def)))
          (setf (gethash def known) (sort held #'<))))))

(defun library-type-name-p (name)
  "Has the standard library a type called NAME, as far as it is known here?"
  (and (or (std-generic-named name)
           (opaque-type-named name)
           (gethash name *builtin-types*)
           (member name '("String" "Vec" "Option" "Result" "Box") :test #'string=))
       t))

(defun type-said-in-full (key)
  "The struct or the enum whose key is KEY, as rustc names it when it says
what is wrong with it: by its name alone, or with the modules it is in where
that name could be another type's, of the program or of the library."
  (let ((name (shown-name key)))
    (if (or (library-type-name-p name)
            (loop for other being the hash-keys of (crate-types *crate*)
                    thereis (and (string/= other key) (string= (shown-name other) name))))
        (subseq key 0 (position #\# key))
        name)))

(defun check-sizes (items)
  "Say of the structs and enums among ITEMS, which are all declared, which
would have no size: E0072, as rustc says it, once for each ring of types that
hold each other, where the first of them is written. => true if any would.

It goes as rustc goes, which asks each type in turn, and each field of it in
turn, until one is found that has no size: so a type in two rings is said
once, and of a type that only holds one that has no size nothing is said.

The compiler goes on after it, to say what names mean nothing: with nothing
in each field that made a ring, so that the types it goes on with have an end."
  (let ((state (make-hash-table :test 'eq))   ; a struct or an enum => :ASKING, :SIZED or :UNSIZED
        (known (make-hash-table :test 'eq))   ; see HELD-PARAMETERS
        (written (make-hash-table :test 'eq)) ; a struct or an enum => the item that declares it
        (asking '())                          ; those that are being asked about, the latest first
        (said nil)
        (refused nil))
    (dolist (item items)
      (when (and (member (car item) '(:struct :enum)) (info item :adt))
        (setf (gethash (info item :adt) written) item)))
    (labels ((sized-p (ty)
               (let ((ty (prune ty)))
                 (if (eq (type-head ty) :adt)
                     (let ((def (find-adt (second ty))))
                       (or (null def)
                           (and (def-sized-p def)
                                (loop for i in (held-parameters def known)
                                      for arg = (nth i (cddr ty))
                                      always (or (null arg) (sized-p arg))))))
                     (every #'sized-p (held-types ty)))))
             (def-sized-p (def)
               (ecase (gethash def state :unasked)
                 (:sized t)
                 (:unsized nil)
                 (:asking
                  (unless said
                    (refuse (reverse (ldiff asking (cdr (member def asking))))))
                  nil)
                 (:unasked
                  (setf (gethash def state) :asking)
                  (push def asking)
                  (let ((sized (every #'sized-p (adt-field-types def))))
                    (pop asking)
                    (setf (gethash def state) (if sized :sized :unsized))
                    sized))))
             (place (item)
               ;; (the program's own file is before those of its modules)
               (let ((source (getf (cdr item) :source))
                     (loc (node-loc item)))
                 (list (or (and source (position (second source) *module-files* :test #'equal))
                           -1)
                       (or (car loc) 0)
                       (or (cdr loc) 0))))
             (written-before-p (a b)
               (let ((x (gethash a written)) (y (gethash b written)))
                 (cond ((null x) nil)
                       ((null y) t)
                       (t (loop for p in (place x)
                                for q in (place y)
                                do (cond ((< p q) (return t))
                                         ((> p q) (return nil))))))))
             (name (def)
               (let ((item (gethash def written)))
                 (if item
                     (type-said-in-full (getf (cdr item) :name))
                     (adt-name def))))
             (names (ring)
               ;; (rustc names five, and counts the rest)
               (with-output-to-string (out)
                 (loop with n = (length ring)
                       for def in ring
                       for i from 0
                       do (format out "`~A`" (name def))
                          (cond ((and (= i 4) (> n 5))
                                 (format out " and ~D more" (- n 5))
                                 (return))
                                ((< i (- n 2)) (write-string ", " out))
                                ((= i (- n 2)) (write-string " and " out))))))
             (refuse (ring)
               ;; RING: the types that hold each other, each before the one
               ;; it holds. It is said from the first that is written.
               (let* ((first (reduce (lambda (a b) (if (written-before-p b a) b a)) ring))
                      (ring (append (member first ring) (ldiff ring (member first ring))))
                      (item (gethash first written)))
                 (setf refused t)
                 (with-item-scope (item)
                   (coded-error (node-loc item) "E0072"
                                "recursive type~P ~A ~:[have~;has~] infinite size"
                                (length ring) (names ring) (null (cdr ring)))))))
      (dolist (item items)
        (when (and (member (car item) '(:struct :enum)) (info item :adt))
          (def-sized-p (info item :adt))))
      (when refused
        (setf said t)
        (dolist (item items)
          (let ((def (and (member (car item) '(:struct :enum)) (info item :adt))))
            (when (and def (eq (gethash def state) :unsized))
              (flet ((cut (syntax fields)
                       (loop for written in syntax
                             for field in fields
                             unless (sized-p (field-type field))
                               do (let ((field field) (type (field-type field)))
                                    (push (lambda () (setf (field-type field) type)) *undo-log*)
                                    (setf (field-type field) :unit
                                          (second written) (list :t-tuple '()))))))
                (cut (getf (cdr item) :fields) (adt-fields def))
                (loop for syntax in (getf (cdr item) :variants)
                      for variant in (adt-variants def)
                      do (cut (getf syntax :fields) (variant-fields variant))))))))
      refused)))

(defun lisp-function-symbol (name)
  "The Lisp function named by the string NAME (\"gcd\", \"alexandria:flatten\",
\"my-helper\"...), read the way the crate's own package would read it."
  (let ((*package* (crate-package *crate*)) (*read-eval* nil))
    (let ((sym (ignore-errors (read-from-string name))))
      (unless (and sym (symbolp sym))
        (rust-error nil "`~A` does not name a Lisp function" name))
      (note-names-of-the-compiler sym)
      sym)))

(defun note-names-of-the-compiler (form)
  "FORM is Lisp that is in the program. If it names anything of the interface's
or of the compiler's, the program may ask for the compiler as it runs, and an
executable of it is made with that in it: see src/tools/executables.lisp."
  (cond ((consp form)
         (loop for tail = form then (cdr tail)
               while (consp tail)
               do (note-names-of-the-compiler (car tail))
               finally (note-names-of-the-compiler tail)))
        ((and form (symbolp form)
              (member (symbol-package form) (list (find-package :rust) (find-package :clrust.compiler))))
         (setf (crate-names-compiler *crate*) form))))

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

(defun becomes-what-is-said-p (bound)
  "Does BOUND, as it is written, say what iterator a thing becomes:
`IntoIterator<IntoIter = I>`? That is an I then, and not just any iterator."
  (find-if (lambda (given)
             (and (eq (car given) :t-binding) (string= (second given) "IntoIter")))
           (third bound)))

(defun handed-alone-p (item name)
  "Are there parameters of the fn ITEM whose type is its type parameter NAME,
`things: I`, and none whose type only has that in it, `things: Vec<I>`? Nor may
the fn give one back, `-> Kept<I>`: what it gives is what it was handed then,
and not what that was made. (An `I::IntoIter` is.)"
  (let ((mentions (remove-if-not (lambda (param) (type-parameter-mentioned (second param) (list name)))
                                 (getf (cdr item) :params))))
    (labels ((itself-in-p (syn)
               (and (consp syn)
                    (or (simple-path-p syn name)
                        (loop for tail on syn
                              while (consp tail)
                                thereis (itself-in-p (car tail)))))))
      (and mentions
           (every (lambda (param) (simple-path-p (second param) name)) mentions)
           (not (itself-in-p (getf (cdr item) :ret)))))))

(defun iterable-parameter-p (item syn)
  "Is SYN, the type of a parameter of the fn ITEM, anything that can be
looped over: `impl IntoIterator<Item = T>`, or a type parameter of ITEM that
is bounded by IntoIterator? The function itself is then handed an iterator,
which is made where it is called. (Not where the bound says what it becomes:
see BECOMES-WHAT-IS-SAID-P.)"
  (flet ((into-iterator-p (bound)
           (and (eq (car bound) :t-path)
                (equal (library-trait-name (second bound)) "IntoIterator")
                (not (becomes-what-is-said-p bound)))))
    (case (car syn)
      (:t-dyn (and (third syn) (cl:some #'into-iterator-p (second syn))))
      (:t-path
       (let ((name (and (null (cdr (second syn))) (null (third syn)) (first (second syn)))))
         (and name
              (handed-alone-p item name)
              (or (cl:some (lambda (generic)
                             (and (string= (first generic) name)
                                  (cl:some #'into-iterator-p (second generic))))
                           (getf (cdr item) :generics))
                  (cl:some (lambda (clause)
                             (and (equal (first clause) (list :t-path (list name) nil))
                                  (cl:some #'into-iterator-p (second clause))))
                           (getf (cdr item) :where)))))))))

(defun closure-impl (trait)
  "The impl of TRAIT that is for whatever can be called in some way, `impl<F:
FnMut(char) -> bool> Pattern for F`, if it has one."
  (find-if (lambda (impl)
             (and (null (timpl-params impl)) (eq (type-head (timpl-self-type impl)) :fn)))
           (trait-impls trait)))

(defun closure-parameter (syn bounds)
  "SYN is the type of a parameter of a fn whose type parameters have BOUNDS.
Where it is one of those, bound by a trait that closures have besides other
types, `P: Pattern`: (:closure TYPE), of which TYPE is what the trait's impl
for them is written for, a `fn(char) -> bool`. See CHECK-CLOSURE-ARGUMENT."
  (let ((name (and (eq (car syn) :t-path) (null (cdr (second syn))) (null (third syn))
                   (first (second syn)))))
    (when name
      (dolist (bound bounds)
        (let ((impl (and (equal (bound-subject bound) (list :param name))
                         (closure-impl (bound-trait bound)))))
          (when impl
            (return (list :closure (subseq (timpl-self-type impl) 0 3)))))))))

(defun written-receiver (syn self-type)
  "SYN is the type of a `self: Rc<Self>`, in what is of the type SELF-TYPE: that
type. It has to be a pointer that leads to a SELF-TYPE, and of those that Rust
has for it, none of the program's own."
  (let ((ty (resolve (resolve-type syn))) (self (resolve self-type)))
    (loop for at = ty then (prune (case (type-head at)
                                    (:ref (third at))
                                    (:box (second at))
                                    (t (or (rc-inner at) (pin-inner at)
                                           (return (refuse-receiver syn ty))))))
          when (equal (resolve at) self) return ty)))

(defun refuse-receiver (syn ty)
  "Say that TY, written as SYN, is no type for a `self`."
  (coded-error (node-loc syn) "E0307" "invalid `self` parameter type: `~A`" (type-said ty))
  nil)

(defun make-signature (item rust-path sym &key self-type extern (kind (if extern :extern :fn)) generic)
  "The signature of the fn ITEM. A type parameter of its own that stands for
a closure or an iterator is simply that type; any other makes the function
generic, which the caller says it is ready for with GENERIC: the signature is
then over (:param ...) types."
  (multiple-value-bind (env type-params bounds)
      (let ((*self-type* self-type)) (generic-scope item))
    (when (and type-params (not generic))
      (rust-error item "`~A` cannot have type parameters of its own here (`~A`): only ones that stand ~
                        for closures or iterators, as in `F: Fn(i32) -> i32`, are supported for ~
                        the methods of a trait"
                  rust-path (first type-params)))
    (let* ((plist (cdr item))
           (*self-type* self-type)
           (*type-env* (append env *type-env*))
           (*scope-bounds* (append bounds *scope-bounds*))
           (*scope-claims* (append (claims-of item env self-type) *scope-claims*))
           (params (getf plist :params))
           (conv (mapcar (lambda (p)
                           (cond ((into-parameter (second p)) :into)
                                 ((iterable-parameter-p item (second p)) :iter)
                                 ((closure-parameter (second p) bounds))))
                         params)))
      (make-fsig :name rust-path :sym sym
                 :conv (and (cl:some #'identity conv) conv)
                 :params (mapcar (lambda (p)
                                   (resolve (resolve-type (or (into-parameter (second p))
                                                              (second p)))))
                                 params)
                 :param-names (mapcar (lambda (p)
                                        (if (eq (car (first p)) :p-bind) (second (first p)) "_"))
                                      params)
                 :ret (if (getf plist :ret) (resolve (resolve-type (getf plist :ret))) :unit)
                 :self-kind (getf plist :self)
                 :self-type self-type
                 :receiver (and (getf plist :self-pointer)
                                (written-receiver (getf plist :self-pointer) self-type))
                 :kind kind
                 :unsafe (and (getf plist :unsafe)
                              (if (attr-named (getf plist :attrs) "safe_before_2024") :since-2024 t))
                 :tracks (and (attr-named (getf plist :attrs) "track_caller") t)
                 :env *type-env*
                 :flow (signature-flow item :library (eq *crate* *std-crate*))))))

(defun note-signature-change (old new item)
  (when (and (fsig-p old)
             (not (equal (list (fsig-all-params old) (fsig-ret old))
                               (list (fsig-all-params new) (fsig-ret new)))))
    (rust-warn item "the signature of `~A` changed:~%    was ~A~%    now ~A~%  ~
what was compiled to call it the old way has to be compiled again"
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

(defun fn-symbol (item)
  "The Lisp function that the fn ITEM is; or, of one that is generic, the one
that Lisp calls it by, whatever the types: see LATE-NAME. It is named when the
program's items are declared, before anything that is made for a struct is (see
DECLARE-ITEMS), and asked for again when its signature is. That it takes over a
name of Lisp's is said when it does, in the crate's package: that is where Lisp
is read, and nobody is in a module's to be surprised by it."
  (with-fields (name) (:fn item)        ; (its key: see modules.lisp)
    (let* ((lisp (lisp-name (key-name name)))
           (theirs (inherited-function lisp))
           (sym (lisp-symbol lisp :function name item)))
      (when (and theirs *lisp-callers*
                 (string= (symbol-name sym) lisp)
                 (eq (here-package) (crate-package *crate*)))
        (let ((home (symbol-package theirs)))
          (rust-warn item "`fn ~A` takes over the name ~A in the package ~A; ~
                           to call Lisp's own ~A there, write ~(~A:~A~)"
                     (shown-name name) (symbol-name theirs) (package-name (here-package))
                     (symbol-name theirs)
                     (first (sort (cons (package-name home) (copy-list (package-nicknames home)))
                                  #'< :key #'length))
                     (symbol-name theirs))))
      sym)))

(defun declare-signatures (item)
  "Phase 3: function signatures, constants, statics."
  (let ((plist (cdr item)))
    (ecase (car item)
      (:fn
       (let* ((name (getf plist :name)) ; its key: see modules.lisp
              (old (gethash name (crate-fns *crate*))))
         (multiple-value-bind (env type-params bounds) (generic-scope item)
           (declare (ignore env))
           (if type-params
               ;; fn largest<T: PartialOrd>(..): a Lisp function for each T it is used with
               (let ((gfn (make-gfn :name name :item item :params type-params :own (length type-params)
                                    :bounds bounds :sig (make-signature item name nil :generic t)
                                    :crate *crate* :source (source-context))))
                 (setf (gfn-env gfn) (fsig-env (gfn-sig gfn)))
                 (unless (eq *crate* *std-crate*)
                   (setf (gfn-late gfn) (late-name (fn-symbol item) (lambda () (list gfn)))))
                 (replace-template old gfn item)
                 (set-table (crate-fns *crate*) name gfn))
               (let* ((sym (fn-symbol item))
                      (sig (make-signature item name sym)))
                 (note-signature-change old sig item)
                 (set-table (crate-fns *crate*) name sig))))))
      (:impl
       (when (getf plist :trait)
         (return-from declare-signatures (declare-trait-impl item)))
       (multiple-value-bind (impl-env impl-params impl-bounds) (generic-scope item)
         (let* ((*type-env* (append impl-env *type-env*))
                (*scope-bounds* (append impl-bounds *scope-bounds*))
                (self-type (let ((*self-type* nil)) (resolve (resolve-type (getf plist :type)))))
                (adt (or (inherent-holder self-type)
                         (rust-error item "inherent impls are only supported on your own structs, enums and ~
                                           trait objects, not on `~A`; to give it methods, implement a ~
                                           trait for it"
                                     (type-string self-type))))
                ;; impl Pair<i32> {..} names its functions after that one struct
                (prefix (if (and (eq (type-head self-type) :adt) (null (adt-params adt)))
                            (symbol-name (adt-sym adt))
                            (type-own-name self-type)))
                ;; (and they are named where the type is, whatever module the impl is in)
                (package (symbol-package (adt-sym adt))))
           (setf (info item :adt) adt
                 (info item :self-type) self-type)
           (when (eq (type-head self-type) :dyn) (note-impl-for-object nil self-type item))
           (dolist (member (getf plist :items))
             (let* ((mname (getf (cdr member) :name))
                    (path (format nil "~A::~A" (adt-name adt) mname)))
               (ecase (car member)
                 (:fn
                  ;; (`F: FnOnce(&mut Self)`: what a parameter is may say Self)
                  (multiple-value-bind (env own-params own-bounds)
                      (let ((*self-type* self-type)) (generic-scope member))
                    (declare (ignore env))
                    (let* ((type-params (append impl-params own-params))
                           (entry
                             (if type-params
                                 ;; impl<T> Stack<T> { fn push(&mut self, item: T) }
                                 (let ((sig (make-signature member path nil :self-type self-type :generic t)))
                                   (make-gfn :name path :item member :params type-params
                                             :own (length own-params)
                                             :bounds (append impl-bounds own-bounds)
                                             :own-bounds own-bounds
                                             :sig sig :env (fsig-env sig) :self-type self-type
                                             :crate *crate* :source (source-context)))
                                 (make-signature
                                  member path
                                  (lisp-symbol (format nil "~A.~A" prefix (lisp-name mname)) :function
                                               (format nil "~A::~A" (type-string self-type) mname)
                                               member :package package)
                                  :self-type self-type))))
                      ;; (`impl Pair<i32> { fn sum(&self) -> i32 }` is generic to
                      ;; Lisp, which has PAIR.SUM for whatever Pair it is)
                      (when (and (or type-params (adt-params adt)) (not (eq *crate* *std-crate*)))
                        (let ((late (late-name (lisp-symbol (format nil "~A.~A" (symbol-name (adt-sym adt))
                                                                    (lisp-name mname))
                                                            :function path member :package package)
                                               (lambda () (inherent-candidates adt mname)))))
                          (if type-params (setf (gfn-late entry) late) (setf (fsig-late entry) late))))
                      (setf (info member :sig) entry)
                      (note-privacy entry member)
                      (declare-inherent adt mname entry member))))
                 (:const
                  ;; impl<T> Bag<T> { const LIMIT: usize = 3; }: one constant,
                  ;; whatever T is. impl Bag<i32> { .. }: a constant of that one.
                  ;; impl<const N: usize> Ring<N> { const MASK: usize = N - 1; }:
                  ;; one for each N, which is made when it is used
                  (let* ((*self-type* self-type)
                         (of-any (every (lambda (arg) (eq (type-head arg) :param)) (cddr self-type)))
                         (template (and impl-params
                                        (type-parameter-mentioned
                                         (list (getf (cdr member) :type) (getf (cdr member) :value))
                                         (cons "Self" impl-params))
                                        (make-gconst :name mname :item member :params impl-params
                                                     :bounds impl-bounds :crate *crate*
                                                     :source (source-context) :adt adt)))
                         (gvar (make-gvar :name path :kind :const
                                          :sym (and (not template)
                                                    (lisp-symbol (format nil "+~A.~A+"
                                                                         (if of-any
                                                                             (symbol-name (adt-sym adt))
                                                                             prefix)
                                                                         (lisp-name mname))
                                                                 :constant path member :package package))
                                          :type (resolve (resolve-type (getf (cdr member) :type)))
                                          :value (getf (cdr member) :value)
                                          :home (constant-home)
                                          :template template)))
                    (note-privacy gvar member)
                    (setf (info member :gvar) gvar)
                    (declare-inherent-const adt mname gvar)))))))))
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
                                 :sym (lisp-symbol (format nil (if (eq (car item) :const) "+~A+" "*~A*")
                                                           (lisp-name (key-name name)))
                                                   :constant name item)
                                 ;; (what a `thread_local!` declares is the key to a thread's own)
                                 :type (if local (list :std 'local-key ty) ty)
                                 :local local
                                 :value (getf plist :value)
                                 :home (constant-home))))))
      ((:struct :enum :use :type-alias :trait) nil))))

(defun leave-open-p (bounds)
  "Do BOUNDS, those of an `impl Trait`, leave a type open: has one of their
traits an associated type that is not said, as `impl ToSocketAddrs` does not
say its `Iter`; or a method, of a trait of the program's, that has type
parameters of its own, which no object has?"
  (labels ((generic-p (trait)
             (and (not (trait-std trait))
                  (or (cl:some (lambda (member)
                                 (and (eq (car member) :fn) (generic-method-p member)))
                               (getf (cdr (trait-item trait)) :items))
                      (cl:some (lambda (super)
                                 (and (not (marker-bound-p super))
                                      (generic-p (super-trait trait super))))
                               (trait-supers trait)))))
           (open-p (bound)
             (and (not (marker-bound-p bound))
                  (let ((trait (trait-named bound)))
                    (or (set-difference (mapcar #'car (open-types trait))
                                        (mapcar #'second (bindings-of bound))
                                        :test #'string=)
                        (generic-p trait))))))
    ;; (a trait that there is not is spoken of where the bound is looked at)
    (handler-case (cl:some #'open-p bounds)
      (rust-compile-error () nil))))

(defun name-open-parameters (item)
  "Make each parameter of the functions of ITEM that is an `impl Trait`, and
that leaves a type open (see LEAVE-OPEN-P), the type parameter with no name
that it is in Rust. An object of the trait would do for one that leaves nothing
open, and takes one Lisp function for all; but what a method of this one gives
or takes depends on what was handed over. The parser cannot tell the two apart, since
it knows no traits: the rest of what UNNAMED-PARAMETERS does is done there."
  (flet ((name-in (fn)
           (multiple-value-bind (params more)
               (unnamed-parameters (getf (cdr fn) :params) #'leave-open-p)
             (when more
               (setf (getf (cdr fn) :params) params
                     (getf (cdr fn) :generics) (append (getf (cdr fn) :generics) more))))))
    (case (car item)
      (:fn (name-in item))
      ((:impl :trait)
       (dolist (member (getf (cdr item) :items))
         (when (eq (car member) :fn) (name-in member)))))))

(defun declare-items (items)
  "Run the declaration phases over ITEMS, the items of a program; returns the
full item list: those of its modules too, and those that are inside its
functions (see FLATTEN-MODULES)."
  (multiple-value-bind (items uses) (flatten-modules items)
    (let ((*declaring* t)
          (*impls-with-constants*
            (remove-if-not (lambda (item)
                             (and (eq (car item) :impl)
                                  (or (getf (cdr item) :trait)
                                      (find :const (getf (cdr item) :items) :key #'car))))
                           items))
          (*reinstantiate* '())
          (*impls-for-objects* '())
          (unsized nil))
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
      (do-items (item items) (name-open-parameters item))
      ;; What the program wrote is named before what is made for it is: so a
      ;; `fn point_x` is POINT-X, and it is the accessor of `Point.x` that
      ;; moves aside (names.lisp). The types and the traits have their names.
      (do-items (item items)
        (when (and (eq (car item) :fn)
                   (not (and (template-fn-p item) (eq *crate* *std-crate*))))
          (fn-symbol item)))
      (do-items (item items)
        (when (eq (car item) :trait) (declare-trait-members item)))
      (do-items (item items)
        (when (member (car item) '(:struct :enum)) (check-bound-names item)))
      ;; what each `#[derive]` writes is in the table before any impl of the
      ;; program's is looked at
      (do-items (item items)
        (when (member (car item) '(:struct :enum))
          (derive-impls (gethash (getf (cdr item) :name) (crate-types *crate*)) item)))
      ;; (an impl of a trait that there is not: that is said, and the rest of
      ;; the program is gone over without the impl)
      (let ((without '())
            (waiting (remove-if-not (lambda (item)
                                      (and (eq (car item) :impl) (getf (cdr item) :trait)))
                                    items)))
        (flet ((declare-it (item)
                 (handler-case
                     (let ((marker (marker-impl item)))
                       ;; (which there is nothing more to do with)
                       (cond (marker (declare-marker-impl item marker) (push item without))
                             (t (declare-trait-impl-shell item))))
                   (rust-compile-error (e)
                     (unless (no-trait-error-p e) (error e))
                     (keep-move-errors (list e))
                     (setf *tainted* t)
                     (push item without)))))
          ;; (an impl may ask what another says that is further on, `type Tone =
          ;; <Ink as Shade>::Tone;`, and is then looked at again after the rest)
          (loop
            (let ((left '()))
              (do-items (item waiting)
                (unless-unmet (declare-it item) (push item left)))
              (setf left (nreverse left))
              (when (= (length left) (length waiting))
                (do-items (item left) (declare-it item))
                (return))
              (setf waiting left))))
        (setf items (remove-if (lambda (item) (member item without :test #'eq)) items)))
      ;; what a field is may hang on an impl, `Peekable<Words>` or
      ;; `<Words as Iterator>::Item`: so they are all in the table by now
      (do-items (item items)
        (when (member (car item) '(:struct :enum))
          (setf (info item :adt) (install-adt item))))
      (setf unsized (check-sizes items))
      (check-dropped-numbers items)
      (do-items (item items) (declare-signatures item))
      (finish-traits items)
      (finish-generics)
      ;; (of a program with a type that has no size, rustc says what is wrong
      ;; with its items, and with the names in its functions, and no more)
      (when unsized (setf *tainted* t))
      ;; (what was worked out of an object's type before all was declared)
      (setf *objects* nil)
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

(defun float-literal-infinite-p (value ty)
  "Is VALUE, what the literal of a float says, too big to be a float of the
type TY: as near to the power of two that comes after the biggest of them as
to that one, or nearer, and so an infinity when it is rounded?"
  (>= value (if (eq ty :f32)
                (- (expt 2 128) (expt 2 103))
                (- (expt 2 1024) (expt 2 970)))))

(defun settle-literals ()
  "Each literal of a number has to fit the type that it turned out to be of.
That is a lint, `overflowing_literals`, which rustc denies unless the program
says otherwise: see *LITERAL-LINTS*. Where it does, the number is what is
left of it in the bits that the type has, and a float is an infinity; that
is noted as :WRAPPED, for the generator to write in place of what was read.
Of an integer with a `-` before it, the whole is what has to fit, and the
note is the negation's: -128 is an i8, though 128 is not."
  ;; (in the order they were read: the first that does not fit is what is said)
  (loop for (node ty minus) in (reverse *int-literals*)
        do (let* ((ty (prune ty))
                  (value (second node))
                  (float (eq (car node) :lit-float))
                  ;; (a `-` before an unsigned number is refused as what it is)
                  (negation (and minus (not float) (int-type-p ty) (int-signed-p ty) minus))
                  (whole (if negation (- value) value)))
             (when (if float
                       (and (float-type-p ty) (float-literal-infinite-p value ty))
                       (and (int-type-p ty) (not (<= (int-min ty) whole (int-max ty)))))
               (let ((where (or negation node))
                     (level (gethash node *literal-lints*)))
                 (cond ((and (null level) (info node :cast-to-char) (eq ty :u8))
                        (rust-error node "only `u8` can be cast into `char`"))
                       ((null level)
                        (rust-error where "literal out of range for `~A`" (type-string ty)))
                       (t
                        (when (eq level :warn)
                          (rust-warn where "literal out of range for `~A`" (type-string ty)))
                        (setf (info where :wrapped)
                              (cond ((not float) (wrapped-integer whole ty))
                                    ((eq ty :f32) sb-ext:single-float-positive-infinity)
                                    (t sb-ext:double-float-positive-infinity))))))))))

(defun finish-inference ()
  ;; `n.into()`, where n is a number and a Knot is wanted: a Knot is made From
  ;; a u32, so that is what n is. And `collect()`, of which what it is to
  ;; make was said afterwards. And what a bound says of a number, once the rest
  ;; is known: of `map.get(&1)`, that the 1 is what the keys turned out to be
  (settle-bounds)
  (settle-before-defaults)
  (settle-iterators)
  (settle-bounds)
  (setf *faulted-before-defaults* *type-faults*)
  (dolist (v *tvs*)
    (unless (tv-ref v)
      (case (tv-kind v)
        (:any (when (tv-called v) (setf (tv-ref v) (tv-called v))))
        (:int (setf (tv-ref v) :i32 (tv-defaulted v) t))
        (:float (setf (tv-ref v) :f64 (tv-defaulted v) t)))))
  (loop for (given . otherwise) in (shiftf *never-given* '())
        do (when (tv-p (prune given)) (unify given otherwise)))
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
  (settle-literals)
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
                 ((associated-type-named name) (adt-of (associated-type-named name)))
                 ;; (one of the library's is found by the path that it is
                 ;; declared at, below: a name that is left is the crate's own)
                 (t (let ((alias (alias-type name)))
                      (if alias (adt-of alias) (own-type name))))))
         (library-type (owner)
           ;; std::io::ErrorKind::NotFound is the standard library's, whatever
           ;; the program has called ErrorKind
           (and (cdr owner)
                (library-path-p owner)
                (library-type-at owner))))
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

(defvar *pattern-names* :none
  "While a pattern is checked: the names that it has bound so far, each
\(name . the macro expansions that wrote it), the latest first. :NONE where
no pattern is being checked. The parameters of a function or of a closure
are checked as one, with *PARAMETER-NAMES* true: see CHECKING-PARAMETERS.")

(defvar *parameter-names* nil
  "True while the patterns checked are the parameters of one function.")

(defvar *pattern-faults* nil
  "Set true when something is found wrong with the patterns of the body being
checked that is said and gone on after: T for a name bound twice or a `match`
that leaves a case out, and rustc has gone on to nothing of such a body's
moves; :UNBOUND where a name that the alternatives of a `|` do not all bind
is all that is wrong. See PATTERNS-AT-FAULT-P.")

(defmacro checking-parameters (&body body)
  "Run BODY, which checks the patterns of the parameters of one function or
closure: a name may be bound once among them all (E0415)."
  `(let ((*pattern-names* '()) (*parameter-names* t))
     ,@body))

(defun note-pattern-name (pat name)
  "The pattern PAT binds NAME. Once is all that a pattern may (E0416), or a
list of parameters (E0415): rustc says so, at the second, and goes on."
  (let ((entry (cons name (node-hygiene pat))))
    (when (and (listp *pattern-names*) (member entry *pattern-names* :test #'equal))
      (setf *pattern-faults* t)
      (if *parameter-names*
          (coded-error (node-loc pat) "E0415"
                       "identifier `~A` is bound more than once in this parameter list" name)
          (coded-error (node-loc pat) "E0416"
                       "identifier `~A` is bound more than once in the same pattern" name)))
    (when (listp *pattern-names*) (push entry *pattern-names*))))

(defun check-alternatives (pat ty mode)
  "Check PAT, `a | b | ...`, against a value of type TY. Each alternative has
to bind the names that the others bind (E0408): what the pattern binds is
whatever any of them does, and rustc goes on with that."
  (let* ((before *scope*)
         (names *pattern-names*)
         (alts (second pat))
         (bound '())                    ; of each alternative: the names it binds
         (extra '()))                   ; the variables of those after the first
    (flet ((alternative (alt)
             (let ((*pattern-names* names))
               (check-pattern alt ty mode)
               (push (ldiff *pattern-names* names) bound))))
      (alternative (first alts))
      (let ((first-vars (ldiff *scope* before)))
        (dolist (alt (rest alts))
          ;; a name is the one variable in each of them: and in a `|` inside
          ;; one of them, which has the variables of this one to bind as well
          (let ((*scope* before) (*or-vars* (append extra first-vars *or-vars*)))
            (alternative alt)
            (setf extra (append (ldiff *scope* before) extra))))))
    (setf bound (nreverse bound))
    (let ((all '()))
      (dolist (entries bound)
        (dolist (entry (reverse entries))
          (pushnew entry all :test #'equal)))
      (dolist (entry (reverse all))
        (let ((lacking (loop for alt in alts
                             for entries in bound
                             unless (member entry entries :test #'equal)
                               return alt)))
          (when lacking
            (unless *pattern-faults* (setf *pattern-faults* :unbound))
            (coded-error (node-loc lacking) "E0408"
                         "variable `~A` is not bound in all patterns" (car entry)))))
      ;; what only a later alternative binds is a variable of the pattern all the same
      (dolist (var (reverse extra))
        (unless (find-if (lambda (v) (and (string= (var-name v) (var-name var))
                                          (equal (var-ctx v) (var-ctx var))))
                         (ldiff *scope* before))
          (push var *scope*)))
      (when (listp names)
        (setf *pattern-names* (append all names))))))

(defun constant-fits (pat ty type)
  "PAT names a constant of the type TYPE, and is matched against a value of
the type TY: or against what that refers to, as far as it takes for the
types to be one."
  (let ((ty (prune ty)))
    (loop
      (when (could-unify type ty)
        (return (unify type ty)))
      (case (type-head ty)
        (:ref (setf ty (prune (third ty))))
        (:box (setf ty (prune (second ty))))
        (t (return (type-mismatch pat ty type)))))))

(defun constant-by-path (pat written)
  "PAT is a path that names no variant and no struct. If it names a constant
-- `i32::MAX`, `Self::FULL`, `Gauge::FULL`, or `<Gauge as Limits>::TOP`,
which the parser keeps as the expression that it is -- that is what PAT
matches: => true, with the constant noted. Otherwise NIL, and nothing said."
  (let* ((expr (or (third pat)
                   (let ((path (list :path written nil)))
                     (setf (gethash path *locs*) (node-loc pat))
                     path)))
         (found (list nil))
         (tainted *tainted*)
         (type (handler-case (let ((*move-errors* found)) (check-expr expr))
                 (rust-compile-error () nil))))
    (cond ((and type
                (case (info expr :kind)
                  (:literal t)
                  (:global (eq (gvar-kind (info expr :gvar)) :const))))
           ;; (who may name it, is said of it here as anywhere)
           (keep-move-errors (car found))
           (setf (info pat :kind) :const
                 (info pat :const) expr
                 (info pat :gvar) (and (eq (info expr :kind) :global) (info expr :gvar)))
           type)
          ;; (nothing came of asking: the caller says what is wrong)
          (t (setf *tainted* tainted)
             nil))))

(defun settle-pattern-fields (type variant fields)
  "FIELDS are those of a struct, or of the variant VARIANT of an enum, as a
pattern of it has them, and what the pattern is of has turned out to be a
TYPE. A field that is declared with an associated type of a type parameter,
`Owned(<B as ToOwned>::Owned)` or a `Vec` of those, is what it is of that
TYPE: now, before what is in it is asked for."
  (when (and (cl:some (lambda (field) (type-vars-in (field-type field))) fields)
             (null (type-vars-in type)))
    (let* ((adt (adt-of type))
           (known (if variant
                      (variant-fields (nth (variant-index variant) (adt-variants adt)))
                      (adt-fields adt))))
      (loop for field in fields
            for as in known
            do (unify (field-type field) (field-type as))))))

(defun check-pattern (pat ty &optional (mode :move))
  "Check PAT against a value of type TY, binding its variables into *SCOPE*."
  (if (eq *pattern-names* :none)
      (let ((*pattern-names* '()) (*parameter-names* nil))
        (check-pattern-1 pat ty mode))
      (check-pattern-1 pat ty mode)))

(defun say-parameter-in-pattern (node)
  (coded-error (node-loc node) "E0158" "constant parameters cannot be referenced in patterns"))

(defun check-pattern-1 (pat ty mode)
  (setf (ty-of pat) ty (info pat :mode) mode)
  (ecase (car pat)
    (:p-wild nil)
    (:p-rest (rust-error pat "`..` is only allowed inside tuple, slice and struct patterns"))
    (:p-bind
     (destructuring-bind (name mut by-ref sub) (cdr pat)
       (when (const-parameter name) (say-parameter-in-pattern pat))
       (cond
         ;; a bare identifier that names a unit variant, unit struct or const
         ((and (not mut) (not by-ref) (not sub) (not (lookup-var name (node-hygiene pat)))
               (matched-by-name-p name))
          (let ((path (list :p-path (list name))))
            (setf (gethash path *locs*) (node-loc pat))
            (setf (info pat :as-path) path)
            (check-pattern path ty mode)))
         (t
          ;; (one with a `mut` is the part itself, a copy of it, also where
          ;; what is matched is lent)
          (let* ((mode (or by-ref (if mut :move mode)))
                 (var-type (ecase mode
                             (:move ty)
                             (:ref (list :ref nil ty))
                             (:ref-mut (list :ref t ty)))))
            (note-pattern-name pat name)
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
       (dolist (end (list (second pat) (third pat)))
         (when end
           (when (const-parameter-named end) (say-parameter-in-pattern end))
           (check-expr end inner)))))
    (:p-ref
     (let ((inner (fresh)))
       (must-unify pat ty (list :ref (second pat) inner))
       (check-pattern (third pat) inner :move)))
    (:p-or (check-alternatives pat ty mode))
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
         ;; (`let [a, b] = part.try_into()?`: an array of so many, if nothing has said)
         (when (and (tv-p inner) (null rest))
           (unify inner (list :array (fresh) fixed))
           (setf inner (prune inner)))
         (when (tv-p inner)
           (rust-error pat "type annotations needed: the type matched by this slice pattern must be known"))
         (unless (member (type-head inner) '(:slice :vec :array))
           (rust-error pat "expected an array or slice, found `~A`" (type-string ty)))
         (let ((elt (second inner))
               (len (and (eq (car inner) :array) (prune (third inner)))))
           ;; (an array of a length that nothing has said: as many as there are here)
           (when (tv-p len)
             (when rest
               (rust-error pat "cannot pattern-match on an array without a fixed length"))
             (unify len fixed)
             (setf len fixed))
           ;; (or of one that is a parameter of the function's)
           (when (and len (not (integerp len)))
             (error (if rest
                        (loc-error (node-loc pat)
                                   "cannot pattern-match on an array without a fixed length"
                                   :code "E0730")
                        (loc-error (node-loc pat) "mismatched types" :code "E0308"
                                   :label (format nil "expected an array with a size of ~D, found ~
                                                       one with a size of ~A"
                                                  fixed (type-string len))))))
           (when (and len (if rest (> fixed len) (/= fixed len)))
             (rust-error pat "pattern requires ~D element~:P but the array has ~D" fixed len))
           (setf (info pat :rest) rest
                 (info pat :array) (and len t))
           (loop for p in pats
                 for i from 0
                 do (cond ((not (eql i rest)) (check-pattern p elt mode))
                          ((eq (car p) :p-bind)
                           ;; rest @ ..  binds what the others leave over: lent as
                           ;; what is matched is lent, a `&mut [T]` out of a `&mut [T]`;
                           ;; and an array out of an array. (A `ref` and a `mut` say
                           ;; of it what they say of any name.)
                           (let* ((mode (or (fourth p) (if (and len (third p)) :move mode)))
                                  (left (if len (list :array elt (- len fixed)) (list :slice elt)))
                                  (rest-type (if (and len (eq mode :move))
                                                 left
                                                 (list :ref (eq mode :ref-mut) left))))
                             (note-pattern-name p (second p))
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
                           (rust-error pat "`~{~A~^::~}` has fields; match it with `(..)` or `{ .. }`"
                                       (second pat)))
                         (must-unify pat inner adt-type)
                         (setf (info pat :kind) :variant (info pat :variant) variant))
                        (adt
                         (must-unify pat inner adt-type)
                         (setf (info pat :kind) :unit-struct))
                        (t
                         ;; a constant: matched as its value is, against what is
                         ;; there or what that refers to, whichever is of its type
                         (let ((g (and (null (cdr segs)) (null (third pat))
                                       (find-global (first segs)))))
                           (cond (g
                                  (constant-fits pat ty (gvar-type g))
                                  (setf (info pat :kind) :const (info pat :gvar) g))
                                 (t
                                  (let ((type (constant-by-path pat (second pat))))
                                    (unless type
                                      (rust-error pat "cannot find `~{~A~^::~}` in this scope"
                                                  (second pat)))
                                    (constant-fits pat ty type)))))))))))))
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
                (if (cdr written)
                    (rust-error pat "cannot find tuple struct or variant `~{~A~^::~}`" written)
                    (unresolved-name pat written :tuple-pattern)))
              (must-unify pat inner adt-type)
              (settle-pattern-fields adt-type variant
                                     (if variant (variant-fields variant) (adt-fields adt)))
              (let ((style (if variant (variant-style variant) (adt-style adt)))
                    (fields (if variant (variant-fields variant) (adt-fields adt))))
                (unless (eq style :tuple)
                  (rust-error pat "`~{~A~^::~}` is not a tuple struct or tuple variant" written))
                ;; it cannot be taken apart by someone who may not name all of it
                (when (and (not variant) (constructor-private-p adt))
                  (say-constructor-private (name-loc pat) adt t))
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
             (if (cdr written)
                 (rust-error pat "cannot find struct or variant `~{~A~^::~}`" written)
                 (unresolved-name pat written :struct)))
           (must-unify pat inner adt-type)
           (let ((fields (if variant (variant-fields variant) (adt-fields adt))))
             (setf (info pat :kind) (if variant :variant :struct)
                   (info pat :variant) variant)
             (settle-pattern-fields adt-type variant fields)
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
         (unless syn (push (cons ty pat) *untyped-lets*))
         ;; (with no `else` there is nowhere to go if it does not match)
         (unless else-block (binding-must-match pat ty "local binding"))
         (unless init                   ; `let x;`, `let (a, b);`: given a value later
           (dolist (binder (pattern-binders pat))
             (let ((var (info binder :var)))
               (when var (setf (var-mut var) (or (var-mut var) :late))))))
         (and init (eq (prune (ty-of init)) :never)))))))

(defun only-behind-a-pointer-p (ty)
  "Is TY a type that no expression can be of, `str` or `[T]`? Where one is
wanted, of `&if long { text } else { String::new() }` as a `&str`, what is
behind the `&` only has to lead to that: a String does."
  (or (unsized-type-p ty) (and (member (prune ty) '(:path :os-str)) t)))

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
    (cond (tail (let ((ty (if (and expected (only-behind-a-pointer-p expected))
                              (check-expr tail nil expected)
                              (check-expr tail expected))))
                  (if diverges :never ty)))
          (diverges :never)
          (t :unit))))
