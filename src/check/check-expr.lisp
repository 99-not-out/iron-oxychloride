;;;; check-expr.lisp -- type-checking expressions: literals, paths, calls,
;;;; methods, fields, operators, assignment

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Literals

(defun numeric-hint (expected)
  (and expected (numeric-type-p expected) expected))

(defcheck (:lit-int value suffix)
  (let ((ty (or suffix (fresh :int))))
    (when (and (not suffix) expected (integral-type-p expected))
      (unify ty expected))
    (push (list node ty nil) *int-literals*)
    ty))

(defcheck (:lit-float value suffix)
  (let ((ty (or suffix (fresh :float))) (x (and expected (prune expected))))
    (when (and (not suffix) x (or (float-type-p x) (and (tv-p x) (eq (tv-kind x) :float))))
      (unify ty x))
    (push (list node ty nil) *int-literals*)
    ty))

(defcheck (:lit-bool value) :bool)
(defcheck (:lit-char value) :char)
(defcheck (:lit-str value) (str-ref))
;; b"tide" is a `&[u8; 4]`
(defcheck (:lit-bytes value) (list :ref nil (list :array :u8 (length value))))

;;; ------------------------------------------------------------------
;;; Paths

(defun builtin-type-name (ty)
  "What Rust code calls the built-in type TY in a path: i32, String, Vec.
NIL for any other type."
  (let ((ty (prune ty)))
    (cond ((or (int-type-p ty) (float-type-p ty) (member ty '(:bool :char)))
           (string-downcase (symbol-name ty)))
          ((eq ty :string) "String")
          ((eq ty :str) "str")
          ((opaque-type-p ty) (cdr (assoc ty *opaque-types*)))
          (t (case (type-head ty)
               (:vec "Vec")
               (:option "Option")
               (:result "Result")
               (:box "Box")
               ;; HashMap, Rc; and `rc::Weak`, which is not the Weak of `sync`
               (:std (destructuring-bind (&optional name arity module)
                         (cdr (assoc (second ty) *std-generics*))
                       (declare (ignore arity))
                       (cond ((null name) nil)
                             (module (format nil "~A::~A" module name))
                             ((eq (second ty) 'weak) "rc::Weak")
                             (t name)))))))))

(defun conversion-target (owner-name owner-type &optional type-targs)
  "The type that `T::from` and `T::try_from` make, where T is written OWNER-NAME:
OWNER-TYPE, if the name is known to stand for a type; else the type of the
library by that name, with what is written of what it holds, as in
`Vec::<u8>::from`. NIL where the name is no type's, and where it stands for
one that is not known in full where it is written, as `Self` is in what a
trait gives every type."
  (let ((to (or owner-type
                (let ((generic (and owner-name (library-generic-named owner-name))))
                  (when generic
                    (loop for given in type-targs
                          for arg in (if (eq (car generic) :std) (cddr generic) (cdr generic))
                          do (unify arg given))
                    generic)))))
    (and to (not (type-has-params-p to)) to)))

(defun library-generic-named (name &optional module)
  "The type of the standard library that is written NAME<..>, with nothing
said yet of what it holds: Vec, Option, Result, Rc. NIL if NAME names none of
them. MODULE is the one that it was written after, if any: `sync::Weak`."
  (cond ((string= name "Vec") (list :vec (fresh)))
        ((string= name "Option") (list :option (fresh)))
        ((string= name "Result") (list :result (fresh) (fresh)))
        ((string= name "Box") (list :box (fresh)))
        (t (let ((entry (std-generic-named name module)))
             (and entry
                  (list* :std (first entry) (loop repeat (third entry) collect (fresh))))))))

(defun check-library-default (node ty &optional at)
  "`Vec::default()`, `<Rc<Cell<u8>>>::default()`, `Pair::default()` of a
struct that derives it: the Default of TY, which has one where what it holds
has one. What that is may only be known later, so that is when it is looked
into. Where it has none, rustc says so in one of two ways. Of a type that is
written out where `default` is named, `Rc::<Lamp>::default()`, there is no
such function, by what the impl asks of what the type holds: E0599, at the
name. Of a type that is found out from what is wanted, `Rc::default()`, it is
the trait that is not implemented: E0277, where the path begins, of the type
that is the reason. So it is where the trait is named, `<Lamp as
Default>::default()`, and then at AT, where the type is written."
  (let ((trait (std-trait "Default"))
        (written-out (and (not at) (null (type-vars-in ty)))))
    (defer (case (implements ty trait)
             (:yes)
             (:no (if written-out
                      (say-kept (no-function-error node ty "default" trait))
                      (say-unmet (or at (expr-start node)) ty trait nil)))
             (t (rust-error node "type annotations needed for `~A`" (type-string ty)))))
    (setf (info node :call) :fn
          (info node :fsig) (default-signature ty))
    ty))

(defun type-said-of-path (ty)
  "TY as rustc writes it where the path of the type, `Vec::nope`, leads to
nothing. Rust's Vec has a second type parameter, which has a default: it is
written where what the path is of was left to be inferred, `Vec<_, _>`, and
nowhere else."
  (let ((ty (prune ty)))
    (if (and (eq (type-head ty) :vec) (tv-p (prune (second ty))))
        "Vec<_, _>"
        (type-said ty))))

(defun no-associated-error (node ty name)
  "The error that rustc reports of NODE, a call of a function NAME by the
path of the type TY, which has no function and no constant of that name:
E0599, at the name."
  (let* ((*as-rustc-names* t)
         (ty (prune ty))
         (said (type-said-of-path ty)))
    (loc-error
     (name-loc node)
     (format nil "no associated function or constant named `~A` found for ~A `~A` in the current scope"
             name (type-kind-word ty) said)
     :code "E0599"
     :label (format nil "associated function or constant not found in `~A`" said))))

(defun no-function-error (node ty name trait)
  "The error that rustc reports of NODE, a call of the function NAME of
TRAIT by a path that says in full what type it is of: TY, which does not
implement TRAIT. There is no such function for it, E0599: by what an impl
asks, where one is written for such a type, and for want of an impl."
  (let ((ty (prune ty)))
    (if (find-if (lambda (impl) (heading-fits-p impl ty nil)) (trait-impls trait))
        (impl-bounds-error node ty name (list (trait-bound ty trait))
                           "associated function or constant")
        (no-associated-error node ty name))))

(defun trait-method-the-long-way (node trait name kind self-again args expected
                                  &optional recv-type)
  "NODE is `Trait::name(recv, args...)`, of TRAIT of the standard library,
where no impl of the program's gives the function: a method that the library's
types have, which is called the long way round (METHOD-THE-LONG-WAY), after
what such a path asks and a method call does not. What the method is called
on is given as it is, and nothing is borrowed for it as it would be after a
dot; and the type of it has to have the trait.

KIND is how the method takes what it is called on, or NIL where that is not
known, and nothing is asked; SELF-AGAIN, whether it takes another `Self`
beside: rustc then says of the path what it otherwise says of what is handed
over. RECV-TYPE is the type of RECV if it has been checked already."
  (let* ((recv (first args))
         (recv-type (or recv-type (check-expr recv)))
         (given (prune recv-type))
         (lent (ref-type-p given))
         (unknown (or (null kind)
                      (eq given :never)
                      (let ((inner (peel given)))
                        (and (tv-p inner) (eq (tv-kind inner) :any))))))
    (flet ((nothing ()
             (let ((nothing (unknown-after-fault)))
               (dolist (arg (rest args)) (check-expr arg))
               (return-from trait-method-the-long-way nothing))))
      (unless unknown
        (when (case kind
                (:ref (not lent))
                (:mut (not (and lent (second given)))))
          (say-operand-mismatch recv (list :ref (eq kind :mut) (fresh)) given)
          (nothing))
        (let ((subject (if (eq kind :value) given (prune (third given))))
              (with (mapcar (lambda (param) (declare (ignore param)) (fresh))
                            (trait-params trait))))
          (when (eq (implements subject trait with) :no)
            (say-unmet (if self-again (expr-start node) recv) subject trait with)
            (nothing)))))
    (method-the-long-way node recv name (rest args) expected recv-type (expr-start recv))))

(defun library-trait-use (node ty name targs &key trait args)
  "The function NAME that a trait of the library's gives the type TY, named by
a path at NODE: `Clone::clone`, `u8::cmp`, `<Peg as ToString>::to_string`. =>
its signature for this one use, an FSIG, or NIL. TY is NIL where the path
says the trait alone; TRAIT and ARGS are the trait that it says and what that
is given, `AsRef::<str>::as_ref`, or NIL. (A path needs no `use` of the
trait.)"
  (loop for (candidate . gfn) in (gethash name *library-trait-fns*)
        do (when (and (or (null trait) (eq candidate trait))
                      (or (null ty) (may-implement-p ty candidate args)))
             (let* ((sig (use-gfn gfn node :targs targs :self ty))
                    (bound (first (use-bounds (fsig-use sig)))))
               (when (and args bound) (mapc #'unify (bound-args bound) args))
               ;; (of which of the trait's impls it is, a bound may have said, and
               ;; the types of an instance need not say: `S: AsRef<str>`)
               (when (and *as-written* bound (bound-args bound))
                 (defer (let ((said (mapcar #'resolve (bound-args bound))))
                          (when (and (type-has-params-p (bound-subject bound))
                                     (notany #'type-vars-in said))
                            (decide node candidate 0 nil said)))))
               (return (used-from-library sig))))))

(defun settle-by-handing-over (sig expected)
  "SIG is a method of a trait's, handed over by its path where something of
the type EXPECTED is wanted: `names.iter().map(AsRef::as_ref)`. If that says
what the method will be called on, so much is known of it now, and what its
bounds say then: that a `&S` is seen as a `&str`."
  (let ((wanted (and expected (prune expected)))
        (params (fsig-all-params sig)))
    (when (and (fsig-self-kind sig)
               (eq (type-head wanted) :fn)
               (= (length (second wanted)) (length params))
               (could-unify (first params) (first (second wanted))))
      (unify (first params) (first (second wanted)))
      (settle-by-receiver sig))))

(defun check-library-trait-call (node sig args expected &optional recv-type)
  "NODE calls, by a path, the function that SIG is of, one that a trait of the
library's gives (LIBRARY-TRAIT-USE), with ARGS. RECV-TYPE is the type of the
first of them, if that has been checked already. => the type of the call."
  (let ((what (format nil "function `~A`" (fsig-name sig)))
        (params (fsig-all-params sig))
        (conversions (fsig-all-conv sig)))
    (setf (info node :call) :fn (info node :fsig) sig)
    (cond ((or (null args) (/= (length args) (length params)))
           (check-args node args params what conversions)) ; (which says so)
          ((null (fsig-self-kind sig)) ; `Vec::from_iter(items)`: it is called on nothing
           (check-args node args params what conversions))
          (t (let ((recv (first args)))
               ;; what it is called on is given as it is, and nothing is
               ;; borrowed for it as it would be after a dot
               (coerce-operand recv (or recv-type (check-expr recv nil (first params)))
                               (first params))
               (settle-by-receiver sig)
               ;; (what no type that the trait may be given makes right is said
               ;; before the rest is looked at)
               (settle-bounds-of-self sig)
               (check-args node (rest args) (rest params) what (rest conversions)))))
    (settle-use sig)
    (settle-by-wanted sig expected)
    (fsig-ret sig)))

(defun library-generic-of (name type-targs node &optional module)
  "LIBRARY-GENERIC-NAMED, of a NAME that the path of the call NODE has: with
the types that are written after it there, as in `HashMap::<u8, u8>::new`."
  (let ((ty (library-generic-named name module)))
    (loop for given in type-targs
          for arg in (cond ((atom ty) '())
                           ((eq (car ty) :std) (cddr ty))
                           (t (cdr ty)))
          do (must-unify node arg given))
    ;; (where some are written, those that are not are what they are by default)
    (when (and type-targs (consp ty) (eq (car ty) :std))
      (loop for default in (nthcdr (length type-targs) (type-argument-defaults (second ty)))
            for arg in (nthcdr (length type-targs) (cddr ty))
            when default do (unify arg default)))
    ty))

(defun within-a-number-p (segs)
  "Is SEGS, a path that names nothing, one that goes on through a type of
number: `f64::consts::PI`, where no `use std::f64;` has made a module of
`f64`? Then rustc takes `f64::consts` for a type that some trait gives f64."
  (and (cddr segs)
       (not (library-path-p segs))
       (let ((type (type-name-keyword (first segs)))) (and type (numeric-type-p type)))))

(defun say-ambiguous-associated-type (node)
  "What rustc says of NODE, a path that is WITHIN-A-NUMBER-P."
  (coded-error (expr-start node) "E0223" "ambiguous associated type"))

(defun builtin-path (segs owner-type)
  "SEGS is a path such as `T::MAX`, where the type parameter T (or Self, or
an alias: `type Word = u64`) stands for OWNER-TYPE. If that is a built-in
type, the path as it would be written for it, `u64::MAX`: what the library's
constants are found by."
  (let* ((n (length segs))
         (owner-name (and (> n 1) (nth (- n 2) segs)))
         (known (and owner-name owner-type
                     (or (string= owner-name "Self")
                         (assoc owner-name *type-env* :test #'string=)
                         (alias-at owner-name))
                     (builtin-type-name owner-type))))
    (if known
        (append (butlast segs 2)
                (let ((cut (search "::" known))) ; io::Error is two names
                  (if cut (list (subseq known 0 cut) (subseq known (+ cut 2))) (list known)))
                (last segs))
        segs)))

(defun path-for-builtins (segs)
  "SEGS, the path of a constant, as it would be written for the built-in type
that its owner stands for, where that is `Self`, an alias or a type that an
impl gives its trait: `Word::MAX` is `u64::MAX` after `type Word = u64`, and so
is `Self::Value::MAX` where `type Value = u64`. An alias of the library's is
one as well: `c_int::MAX`."
  (let* ((n (length segs))
         (owner-name (and (> n 1) (nth (- n 2) segs))))
    (cond ((null owner-name) segs)
          ((or (and (string= owner-name "Self") *self-type*)
               (alias-at owner-name)
               (associated-type-named owner-name))
           (builtin-path segs (type-named owner-name)))
          ((and (library-path-p segs) (library-alias (butlast segs)))
           (let ((of (library-alias-type (butlast segs) nil (constantly nil))))
             (if (keywordp of) (list (builtin-type-name of) (car (last segs))) segs)))
          (t segs))))

(defun owner-arguments (segs syns)
  "What SYNS stand for, which SEGS, a folded path, gives the type or the trait
that its last name is of: `Vec::<u8>::new`, `Ring::<u8, 4>::new`."
  (and syns
       (arguments-for syns (and (cdr segs) (not (library-path-p segs))
                                (own-const-types (nth (- (length segs) 2) segs))))))

(defun path-owner-type (segs type-targs)
  "The type that SEGS, the path of a function, says it belongs to: the Vec of
`Vec::new`. `io::Error::new` is the standard library's, whatever else the
program calls Error, and so is `std::time::Duration::new`."
  (let ((written (butlast segs)))
    (if (library-path-p segs)
        (or (and (cdr written)
                 (opaque-type-named (car (last written)) (nth (- (length written) 2) written)))
            (library-owner-type written type-targs))
        (type-named (car (last written)) type-targs))))

(defun library-owner-type (path &optional targs)
  "The type that PATH names in an expression, where it is the path at which
the library declares a type that is known by its name alone: `String`, a type
of the language by `std::primitive`, or a struct or an enum of the library's.
Nothing of the program's is looked at, whatever it has called by the name.
TARGS are the types of a turbofish on it."
  (let ((name (car (last path)))
        (module (and (cdr path) (nth (- (length path) 2) path))))
    (cond ((string= name "String") :string)
          ((and (string= name "Error") (equal module "fmt")) :fmt-error)
          ((equal module "primitive")
           (or (type-name-keyword name) (and (string= name "str") :str)))
          ;; (these are types of the compiler's own: see TYPE-PARTS)
          ((library-generic-named name module) (library-generic-of name targs nil module))
          ((library-opaque-type name module))
          ;; another name of one of them: `NonZeroU8`
          ((library-alias-type path targs (constantly nil)))
          (t (let ((adt (library-type-at path)))
               (and adt
                    (let ((ty (adt-type adt)))
                      (loop for given in targs
                            for arg in (cddr ty)
                            do (unify arg given))
                      ty)))))))

(defun library-opaque-type (name module)
  "The type of the library's that is a keyword here and is called NAME in
MODULE, of those whose functions the library declares: NIL if there is none."
  (if (string= name "Formatter") :formatter (opaque-type-named name module)))

(defun associated-type-named (name)
  "The type that NAME is, where FOLD-VALUE-PATH made it of a type and one that
is associated with it: `Self::Unit`, `G::Unit`. NIL of any other name."
  (let* ((at (search "::" name))
         (subject (and at (subseq name 0 at)))
         (type (and at (if (string= subject "Self")
                           *self-type*
                           (cdr (assoc subject *type-env* :test #'string=))))))
    (and type
         (or (cdr (assoc name *type-env* :test #'string=))
             (projection type (subseq name (+ at 2)) nil)))))

(defun type-named (name &optional targs)
  "The type a path segment names: Self, a primitive, an alias, a struct or
enum. TARGS are the types of a turbofish on it, as in `Pair::<i32>::new`; the
type arguments of a generic struct or enum are otherwise left to inference."
  (cond ((string= name "Self") *self-type*)
        ((type-name-keyword name))
        ((string= name "str") :str)
        ((cdr (assoc name *type-env* :test #'string=)))
        ((associated-type-named name))
        ((alias-type name targs))
        ;; (one of the library's is named by the path that it is declared
        ;; at: see LIBRARY-OWNER-TYPE)
        ((own-type name)
         (let ((ty (adt-type (own-type name))))
           (loop for given in targs
                 for arg in (cddr ty)
                 do (unify arg given))
           ty))
        ((opaque-type-named name))))

(defun fn-value-type (sig)
  (list* :fn (fsig-all-params sig) (fsig-ret sig) (fn-trait-mark nil (fsig-unsafe-p sig))))

(defun trait-before-last (segs)
  "The trait that SEGS names before its last name, where it names one:
`From`, of `From::from`. SEGS is a path that FOLD-PATH has seen to."
  (let ((before (butlast segs)))
    (cond ((library-path-p segs) (library-trait-at before))
          ((and before (null (cdr before))) (own-trait (first before))))))

;;; A function of a trait that is named and not called: `.map(Clone::clone)`,
;;; `.unwrap_or_else(Peg::default)`, `.sort_by(u8::cmp)`. Which function that
;;; is, is known where it is called, of what it is called with: so the path is
;;; the closure that calls it, `|a| Clone::clone(a)`, and is checked and
;;; compiled as that. What is wrong is then said where the path stands.

(defun handed-over-arity (segs owner-type name expected)
  "How many arguments the function takes that the path SEGS names, where it
is one of a trait, `Clone::clone`, or one that a trait or the library gives
OWNER-TYPE, the type that the path says: `Peg::default`, `u8::cmp`. NIL if no
such function is known. EXPECTED is the type that is wanted where the path
stands: what a function of the library's that is not declared here takes, is
what is wanted."
  (let* ((n (length segs))
         (owner-name (nth (- n 2) segs))
         (trait (and (null owner-type) (trait-before-last segs)))
         (owner (or owner-type
                    (and (null trait) (library-generic-named owner-name))))
         (wanted (let ((x (and expected (prune expected))))
                   (and (eq (type-head x) :fn) (length (second x))))))
    (flet ((taken (tm)
             (+ (if (tmethod-self-kind tm) 1 0)
                (length (getf (cdr (tmethod-item tm)) :params)))))
      (cond (trait
             (let ((tm (gethash name (trait-methods trait))))
               (cond (tm (taken tm))
                     ((trait-std trait) wanted))))
            (owner
             (or (loop for trait in (all-traits)
                       for tm = (gethash name (trait-methods trait))
                       when (and tm (not (eq (implements owner trait) :no)))
                         return (taken tm))
                 ;; (a `clone` is Clone's whatever the type is: see METHOD-BY-PATH)
                 (and (own-type-p owner)
                      (cdr (assoc name *clone-family* :test #'string=)))
                 ;; (what text is read as is no method that is declared: see
                 ;; PARSE-METHOD)
                 (and (eq owner :str) (string= name "parse") 1)
                 ;; a method of the library's own, or one of a trait's that
                 ;; is not declared with it here
                 (and (not (own-type-p owner)) (library-method-arity owner name))
                 (and (find-if (lambda (giver) (not (eq (implements owner (car giver)) :no)))
                               (method-givers name))
                      wanted)))))))

(defun path-as-closure (node arity expected)
  "NODE is a path that names a function, and is not called: the closure
that calls it with ARITY arguments, checked where the path stands. => its
type."
  (destructuring-bind (segs &optional targs type-targs) (cdr node)
    (let* ((at (node-loc node))
           (names (loop for i below arity collect (format nil "arg#~D" i)))
           (args (mapcar (lambda (name) (list :path (list name) nil nil)) names))
           (callee (list :path segs targs type-targs))
           (call (list :call callee args))
           (closure (list :closure
                          (mapcar (lambda (name) (list (list :p-bind name nil nil nil) nil)) names)
                          nil call nil))
           (ctx (node-hygiene node)))
      (dolist (part (list* closure call callee args))
        (setf (gethash part *locs*) at))
      (stand-for call node)
      (stand-for callee node)
      (when ctx (setf (gethash callee *hygiene*) ctx))
      (setf (info node :kind) :rewrite
            (info node :rewrite) closure)
      (check-expr closure expected))))

(defun converts-what-is-wanted-p (sig expected)
  "Is the function of SIG, which is handed over where EXPECTED is wanted, to be
called there with something that it makes of another type first? Its type is
that of a function that takes what it makes of it: a String, of an `impl
Into<String>`, and an object, of an `impl Debug`."
  (let ((wanted (and expected (prune expected))) (conv (fsig-all-conv sig)))
    (and (eq (type-head wanted) :fn)
         (= (length (second wanted)) (length (fsig-all-params sig)))
         (loop for given in (second wanted)
               for param in (fsig-all-params sig)
               for how = (pop conv)
               thereis (or (and (member how '(:into :iter :error-payload))
                                (not (tv-p (prune given)))
                                (not (equal (resolve given) (resolve param))))
                           (and (some-impl-p param)
                                (not (equal (resolve given) (resolve param)))))))))

(defun some-impl-p (ty)
  "Is TY what an `impl Debug` in a parameter's place is, or a reference to one?"
  (let ((ty (behind-references ty)))
    (and (eq (type-head ty) :dyn) (third ty) t)))

(defun resolve-value-path (node segs &optional expected)
  "Type of a path used as a value (not a local variable); sets NODE's info.
EXPECTED is the type that is wanted of it, if that is known."
  (let* ((n (length segs)) (name (car (last segs))) (builtin (builtin-variant segs))
         (*call-site* (cons node (and (eq (car node) :path) (mapcar #'resolve-type-argument (third node))))))
    (labels ((found (kind &rest more)
               (setf (info node :kind) kind)
               (loop for (k v) on more by #'cddr do (setf (info node k) v)))
             (handed-over (sig)
               ;; .map_err(io::Error::other), .map(Tag::new): one that takes an
               ;; `impl Into<String>` makes that a String where it is called
               (when (converts-what-is-wanted-p sig expected)
                 (return-from resolve-value-path
                   (path-as-closure node (length (fsig-all-params sig)) expected)))
               (found :fn :fsig sig)
               (fn-value-type sig))
             (shown ()
               ;; the path as it was written, for saying what is wrong with it
               (if (eq (car node) :path) (second node) (written-path segs)))
             (turbofish (ty)
               ;; Wrapper::<i32>(5), Shape::<f64>::Dot
               (give-arguments node ty (or (fourth node) (third node))))
             (variant-value (variant ty)
               (ecase (variant-style variant)
                 (:unit (found :variant :variant variant) (turbofish ty))
                 (:tuple (found :variant-fn :variant variant)
                  (list :fn (mapcar #'field-type (variant-fields variant)) (turbofish ty)))
                 (:named (rust-error node "`~{~A~^::~}` is a struct-like variant; write `~:*~{~A~^::~} { .. }`"
                                     (shown)))))
             (struct-value (adt ty)
               ;; a struct with no fields is its own value; one whose fields
               ;; have no names is the function that makes it. ADT is LOCATED,
               ;; and TY is its type.
               (ecase (adt-style adt)
                 (:unit (found :unit-struct :adt adt) (turbofish ty))
                 (:tuple
                  (when (constructor-private-p adt)
                    (say-constructor-private (name-loc node) adt))
                  (found :struct-fn :adt adt)
                  (list :fn (mapcar #'field-type (adt-fields adt)) (turbofish ty))))))
      (cond
        (builtin
         ;; None::<u8> and Option::<u8>::None, Some::<u8>, Result::<u8, String>::Ok:
         ;; what is in it is of the types written, after either name
         (let* ((named (mapcar #'resolve-type
                               (and (eq (car node) :path) (or (fourth node) (third node)))))
                (a (or (first named) (fresh)))
                (b (or (second named) (fresh))))
           (cond ((eq builtin :none)
                  (found :none)
                  (list :option a))
                 (t
                  (found :ctor-fn :ctor builtin)
                  (ecase builtin
                    (:some (list :fn (list a) (list :option a)))
                    (:ok (list :fn (list a) (list :result a b)))
                    (:err (list :fn (list b) (list :result a b))))))))
        ((and (= n 1) (const-parameter name))
         ;; the `N` of `const N: usize`: a constant of its type, whose value is
         ;; known in what is made for each value
         (multiple-value-bind (meaning type) (const-parameter name)
           (if (const-value-p meaning)
               (found :literal :value (case meaning (:true t) (:false nil) (t meaning)))
               (found :const-parameter))
           type))
        ((= n 1)
         ;; One name: something of the crate's own, by its key. (What the
         ;; library has is named by the path that it is declared at, below,
         ;; whatever was written: so a name that is left, and is no key, is
         ;; nothing that is in sight here.)
         (let ((g (find-global name)) (f (find-fn name)) (adt (own-type name)))
           (cond (g (found :global :gvar g) (gvar-type g))
                 (f (let ((sig (if (gfn-p f)  ; largest::<i32>, or just `largest`
                                   (use-gfn f node :targs (mapcar #'resolve-type-argument (third node)))
                                   f)))
                      (handed-over sig)))
                 ((and adt (eq (adt-kind adt) :struct) (member (adt-style adt) '(:unit :tuple)))
                  (when (and (eq (adt-style adt) :tuple) (constructor-private-p adt))
                    (say-constructor-private (name-loc node) adt))
                  (multiple-value-bind (adt variant ty) (located adt nil)
                    (declare (ignore variant))
                    (ecase (adt-style adt)
                      (:unit
                       (found :unit-struct :adt adt)
                       (turbofish ty))
                      (:tuple (found :struct-fn :adt adt)
                       (list :fn (mapcar #'field-type (adt-fields adt)) (turbofish ty))))))
                 ;; `Self`, of a tuple struct the function that makes it: .map(Self)
                 ((and (string= name "Self") *self-type* (adt-of *self-type*)
                       (eq (adt-kind (adt-of *self-type*)) :struct)
                       (member (adt-style (adt-of *self-type*)) '(:unit :tuple)))
                  (struct-value (adt-of *self-type*) *self-type*))
                 ((folded-p name)
                  ;; a struct with named fields, a trait, an alias
                  (rust-error node "expected a value, found `~A`" (shown-name name)))
                 (t (unresolved-name node segs :value)))))
        (t
         (multiple-value-bind (const-type const-value) (library-constant (path-for-builtins segs))
           (if const-type
               (progn (found :literal :value const-value) const-type)
               (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs node)
                 (cond
                   (variant (variant-value variant adt-type))
                   ;; `std::marker::PhantomData`, and `Reverse` after its `use`:
                   ;; a struct of the library's, by the path that it is declared at
                   ((and adt (eq (adt-kind adt) :struct) (member (adt-style adt) '(:unit :tuple)))
                    (struct-value adt adt-type))
                   ;; .for_each(drop): a function of the library's, handed over
                   ((let* ((f (library-function segs))
                           (sig (if (gfn-p f)
                                    (use-gfn f node :targs (mapcar #'resolve-type-argument (third node)))
                                    f)))
                      (and sig (handed-over sig))))
                   (t
                    (let* ((owner-type (path-owner-type segs (owner-arguments segs (fourth node))))
                           (owner (and (not (default-self-path-p (nth (- n 2) segs)))
                                       (or (adt-of owner-type) (inherent-holder owner-type))))
                           ;; what a bound decided of the path where it was written, if
                           ;; this is an instance of something generic: `T::N` is the
                           ;; trait's, whatever the type has of that name (docs/adr/0023)
                           (decided (decided-trait node))
                           (method (and (not decided)
                                        (let ((targs (mapcar #'resolve-type-argument (third node))))
                                          (or (and owner
                                                   (inherent-method owner-type name node targs))
                                              (and owner-type
                                                   (library-method owner-type name node
                                                                   targs))))))
                           (by nil)     ; the impl of a trait that gives the constant
                           ;; Lorry::WHEELS may be the trait's: `impl Vehicle for Lorry`
                           (const (or (and owner (not decided) (inherent-const owner-type name))
                                      (and owner-type
                                           (multiple-value-bind (const impl)
                                               (trait-const owner-type name node decided
                                                            (decided-arguments node))
                                             (setf by impl)
                                             const))))
                           ;; .map(String::from), .map(Arc::from): what the
                           ;; conversions make of each, handed over
                           (target (and (not method) (not const) (string= name "from")
                                        (not (default-self-path-p (nth (- n 2) segs)))
                                        (conversion-target (nth (- n 2) segs) owner-type
                                                           (mapcar #'resolve-type (fourth node)))))
                           ;; (the impls of a type of the library's are not
                           ;; gone through for it: to look at the one that is
                           ;; for what has a size would say that it has one)
                           (candidates (and owner-type (not method) (not const)
                                            (or (not target) (eq (type-head target) :adt))
                                            (candidates-with
                                             (trait-functions-by-path node owner-type name decided)
                                             (decided-arguments node)))))
                      ;; (of a type parameter, it is the bound's trait that is asked)
                      (when (parameter-type-p owner-type)
                        (cond ((and const by) (decide node (timpl-trait by) 0 nil (timpl-args by)))
                              ((and (not method) (not const) candidates (null (cdr candidates)))
                               (decide node (timpl-trait (car (first candidates))) 0 nil
                                       (timpl-args (car (first candidates)))))))
                      (cond (method (handed-over method))
                            ;; NonZeroU8::MAX, NonZero::<u8>::MAX
                            ((multiple-value-bind (type value) (library-constant-of owner-type name)
                               (when type
                                 (found :literal :value value)
                                 type)))
                            (const (check-member-privacy const node name)
                                   (found :global :gvar const) (gvar-type const))
                            ((and candidates (null (cdr candidates)))
                             (require-provided (cdr (first candidates)) (path-type-loc node))
                             (handed-over (cdr (first candidates))))
                            ((and (null owner-type) (string= name "from")
                                  (eq (trait-before-last segs) (std-trait "From")))
                             ;; .map_err(From::from)
                             (let ((sig (from-function node (fresh) (node-loc node))))
                               (found :fn :fsig sig)
                               (fn-value-type sig)))
                            (target
                             (let ((sig (from-function node target (path-type-loc node))))
                               (found :fn :fsig sig)
                               (fn-value-type sig)))
                            ;; Clone::clone, u8::cmp, String::clone
                            ((let ((sig (library-trait-use
                                         node owner-type name (mapcar #'resolve-type-argument (third node))
                                         :trait (or decided
                                                    (and (null owner-type) (trait-before-last segs)))
                                         :args (or (decided-arguments node)
                                                   (and (null owner-type)
                                                        (owner-arguments segs (fourth node)))))))
                               (when (and sig (or owner-type (trait-before-last segs)))
                                 ;; (what is gone through can be of many types, and
                                 ;; which it is the call says: `.map(String::from_iter)`)
                                 (when (member :iter (fsig-all-conv sig))
                                   (return-from resolve-value-path
                                     (path-as-closure node (length (fsig-all-params sig))
                                                      expected)))
                                 (settle-by-handing-over sig expected)
                                 (found :fn :fsig sig)
                                 (fn-value-type sig))))
                            (t
                             ;; Peg::default: handed over
                             (let ((arity (handed-over-arity segs owner-type name expected)))
                               (when arity
                                 (return-from resolve-value-path
                                   (path-as-closure node arity expected))))
                             ;; a type of the program's that has no function
                             ;; of that name; or one of the library's, whose
                             ;; it is only of what that leads to
                             (let ((e (and owner-type
                                           (or (no-function-by-path-error node node owner-type name)
                                               (and (only-by-deref-p owner-type name)
                                                    (no-associated-error node owner-type name))))))
                               (when e
                                 (say-kept e)
                                 (return-from resolve-value-path (unknown-after-fault))))
                             (let* ((trait (and (null owner-type) (trait-before-last segs)))
                                    (tm (and trait (gethash name (trait-methods trait)))))
                               ;; Solid::volume, not called: whose volume?
                               (when tm
                                 (rust-error node "`~{~A~^::~}` cannot be used as a value here, only called; write ~
                                                   ~:[`<Type as ~A>::~A`~;a closure, `|x| x.~*~A()`~]"
                                             (shown) (tmethod-self-kind tm)
                                             (trait-name trait) name)))
                             (when (within-a-number-p segs)
                               (say-ambiguous-associated-type node)
                               (return-from resolve-value-path (unknown-after-fault)))
                             (rust-error node "cannot find `~{~A~^::~}` in this scope" (shown)))))))))))))))

(defcheck (:path segs targs &optional type-targs)
  (let ((var (and (null (cdr segs)) (lookup-var (first segs) (node-hygiene node)))))
    (cond (var (setf (info node :var) var) (var-type var))
          ;; what the path means where it is written: see modules.lisp
          (t (resolve-value-path node (fold-value-path segs :value) expected)))))

;;; ------------------------------------------------------------------
;;; Calls

(defun refuse-iterating (node ty)
  "Say that NODE, of type TY, is nothing to go through."
  (let ((said (let ((*as-rustc-names* t)) (type-said ty))))
    (error (loc-error (expr-start node) (format nil "`~A` is not an iterator" said)
                      :code "E0277"
                      :label (format nil "`~A` is not an iterator~:[~;; try calling `.chars()` or `.bytes()`~]"
                                     said (member (peel ty) '(:str :string)))))))

(defun fit-iterable (arg ty item)
  "ARG, of type TY, stands where anything `for` could loop over is wanted,
with items of the type ITEM."
  (let ((ty (prune ty)))
    ;; (a collection of other things: rustc says it of what the collection is
    ;; gone through for)
    (let ((given (and (not (eq (type-head (peel ty)) :iter)) (gone-through-item ty))))
      (when (and given (not (could-unify item given)))
        (say-mismatch arg ty (std-trait "IntoIterator") nil "Item" item)
        (return-from fit-iterable)))
    (loop while (eq (type-head ty) :box) do (setf ty (prune (second ty))))
    (let ((entries (hash-iteration ty))) ; a HashMap or a HashSet, or a reference to one
      (when entries
        (must-unify arg item entries)
        (setf (info arg :coerce) (list :hash-iter ty))
        (return-from fit-iterable)))
    (let ((promised (promised-item ty))) ; what a bound says: `&'b B: IntoIterator<Item = E>`
      (when promised
        (must-unify arg item promised)
        (return-from fit-iterable)))
    (case (type-head ty)
      ((:iter :vec :array :slice :option :result) (must-unify arg item (second ty)))
      (:ref (let ((inner (prune (third ty))))
              (cond ((member (type-head inner) '(:vec :array :slice :option :result))
                     ;; (behind a `&mut`, each thing is there to be changed)
                     (must-unify arg item (list :ref (second ty) (second inner)))
                     (when (second ty) (setf (info arg :coerce) (list :lent-items inner))))
                    ((fit-lent-iterator arg ty item))
                    ((fit-gone-into arg ty item)) ; impl IntoIterator for &Locker
                    (t (refuse-iterating arg ty)))))
      (t (let ((impl (iterator-impl ty)))  ; a type of yours with `impl Iterator`
           (multiple-value-bind (kind held) (and (not impl) (range-kind ty))
             (cond (impl
                    (must-unify arg item (item-given impl arg))
                    (setf (info arg :coerce) (list :iter impl)))
                   ((fit-gone-into arg ty item)) ; or with `impl IntoIterator`
                   ((and kind (stepped-type-p held)) ; a `Range<T>` that is a value of its own
                    (must-unify arg item held)
                    (note-range-struct ty)
                    (setf (info arg :coerce) (list :range-iter ty)))
                   (t (refuse-iterating arg ty)))))))))

(defun fit-gone-into (arg ty item)
  "ARG, of type TY, stands where something to go through is wanted, with
items of the type ITEM. If TY is a type of yours with an `impl IntoIterator`,
or a reference with one, that is how: its `into_iter` is called where ARG
stands. True if so."
  (let ((impl (into-iterator-impl ty)))
    (when impl
      (unify (timpl-self-type impl) ty)
      (must-unify arg item (item-given impl arg))
      (setf (info arg :coerce) (list :into-iter impl))
      t)))

(defun check-arg (arg param)
  (cond ((and (or (equal param '(:range-bounds)) (eq (type-head param) :key-range))
              (not (eq (car arg) :range)))
         ;; ... or a value that has bounds: a range that was kept, a pair of `Bound`s
         (let* ((ty (prune (check-expr arg)))
                (item (bounds-item ty))
                (wanted (if (equal param '(:range-bounds)) :usize (second param))))
           ;; (both of a pair are of one type: what the one is of, the other is)
           (when (and item (eq (type-head ty) :tuple))
             (must-unify arg item (bound-item (second ty))))
           (cond ((null item)
                  (say-unmet (expr-start arg) ty (std-trait "RangeBounds") (list wanted)))
                 ((eq item t))          ; a `..`
                 ;; (a range of references is one of what they are to)
                 ((and (ref-type-p item) (not (tv-p (prune wanted))) (not (ref-type-p (prune wanted))))
                  (must-unify arg wanted (third item)))
                 (t (must-unify arg wanted item)))
           (when item
             (when (range-kind ty) (note-range-struct ty))
             (setf (info arg :coerce)
                   (list (if (equal param '(:range-bounds)) :range-bounds :key-bounds) ty)))))
        ((equal param '(:range-bounds))
         ;; the range of indices given to Vec::drain: 1..3, 2.., ..
         (destructuring-bind (lo hi inclusive) (cdr arg)
           (declare (ignore inclusive))
           (when lo (check-expr lo :usize))
           (when hi (check-expr hi :usize))
           (setf (ty-of arg) (list :iter :usize)
                 (info arg :bounds) t)))
        ((and (consp param) (eq (car param) :key-range))
         ;; the range of keys given to BTreeMap::range: 'a'..'m', 3.., ..
         (destructuring-bind (lo hi inclusive) (cdr arg)
           (declare (ignore inclusive))
           (let ((key (second param)))
             (flet ((check-end (end)
                      ;; (a key; or, where it is known what is looked for and
                      ;; that is no reference, a reference to one:
                      ;; `range::<str, _>`)
                      (let* ((lent (not (or (tv-p (prune key)) (ref-type-p (prune key)))))
                             (ty (check-expr end (if (and lent (eq (car end) :ref))
                                                     (list :ref nil key)
                                                     key))))
                        (must-unify end key (if (and lent (ref-type-p ty)) (third (prune ty)) ty)))))
               (when lo (check-end lo))
               (when hi (check-end hi)))
             (setf (ty-of arg) (list :iter key)
                   (info arg :bounds) :keys))))
        ;; a reference to whatever it is, `text: &S`: where it is none, that is
        ;; said in rustc's words, and the body is gone on with
        ((and (ref-type-p (prune param)) (unknown-type-p (third (prune param))))
         (coerce-operand arg (check-expr arg nil param) param))
        (t (check-expr arg param))))

(defun coerce-args (args params &optional conversions wanted)
  "ARGS were checked already, with nothing expected of them (to see which of
several functions they fit). Hold each to its parameter type. CONVERSIONS and
WANTED are CHECK-ARGS's: an argument that is to be gone through is fitted as
one."
  (loop for arg in args
        for param in params
        for how = (pop conversions)
        for into = (pop wanted)
        do (cond ((eq how :iter) (fit-iter-argument arg (ty-of arg) param))
                 ((eq how :error-payload) (check-error-payload arg))
                 ((and (consp how) (eq (first how) :then))
                  (must-unify arg param (ty-of arg))
                  (funcall (second how)))
                 ((consp how) (fit-closure-argument arg (ty-of arg) param (second how)))
                 ((or (equal param '(:range-bounds)) (eq (type-head param) :key-range))
                  (check-arg arg param))
                 (into (coerce-to arg (ty-of arg) into)
                       (must-unify arg param into))
                 (t (coerce-to arg (ty-of arg) param)))))

(defun check-iter-argument (arg param)
  "ARG is passed for a parameter declared to take anything that can be looped
over, `impl IntoIterator<Item = T>`: the function gets an iterator."
  (fit-iter-argument arg (check-expr arg (gone-through arg)) param))

(defun fit-iter-argument (arg ty param)
  "CHECK-ITER-ARGUMENT, of an ARG that has been checked: it is of the type TY."
  (fit-iterable arg ty (second (prune param)))
  (unless (or (info arg :coerce) (eq (type-head (peel ty)) :iter))
    (setf (info arg :coerce) (list :as-iter))))

(defun check-closure-argument (arg param as)
  "ARG is given for PARAM, a type parameter that is bound by a trait which
closures have besides other types: `P: Pattern`. A closure that is written
there is checked as the trait's impl for them has it, AS, a `fn(char) ->
bool`, so that what it is given is known in its body. (rustc finds that out
from the same impl.)"
  (fit-closure-argument arg (check-expr arg (and (eq (car arg) :closure) as)) param as))

(defun fit-closure-argument (arg ty param as)
  "CHECK-CLOSURE-ARGUMENT, of an ARG that has been checked: it is of the type TY."
  (when (eq (type-head (peel ty)) :fn) (must-unify arg as (peel ty)))
  (must-unify arg param ty)
  ;; a closure that is lent to be changed, `&mut dyn FnMut(char) -> bool`, is
  ;; a locative: the function to call is what is in it
  (flet ((note ()
           (when (and (locative-ref-p ty) (eq (type-head (peel ty)) :fn))
             (setf (info arg :coerce) (list :lent-fn)))))
    (if (unknown-type-p ty) (defer (note)) (note))))

(defun unsized-at-the-end-p (ty)
  "Is TY a type with no size, or something that holds one: `dyn Hull`,
`RefCell<dyn Hull>`? What points at one has a size, an `Rc<dyn Hull>`."
  (let ((ty (prune ty)))
    (or (unsized-type-p ty)
        (and (consp ty)
             (or (eq (car ty) :adt)
                 (and (eq (car ty) :std) (member (second ty) *cells*)))
             (cddr ty)
             (unsized-at-the-end-p (car (last ty)))))))

(defun wanted-arguments (params returns expected)
  "What the arguments of a call are to be, where EXPECTED is wanted of the
call and its signature takes PARAMS and gives RETURNS: PARAMS, with what
EXPECTED says of the types in RETURNS. Of `RefCell::new(value: T)`, where a
`RefCell<Box<dyn Hull>>` is wanted, that is a `Box<dyn Hull>`. Nothing is
settled by it: NIL, where EXPECTED says nothing, or is not what the call gives,
which is for the caller to say.

A parameter that would be of a type with no size is left as it is. `Box::new`
is not handed a `dyn Hull`, nor `Rc::new` a `RefCell<dyn Hull>`: it is the box,
or the Rc, that becomes one of those."
  (let ((expected (and expected (prune expected))))
    (when (and expected (not (tv-p expected)) returns (type-vars-in returns)
               (not (unsized-at-the-end-p expected)))
      (with-trial-unification
        (when (unify returns expected)
          (loop for param in params
                for wanted = (and (not (equal param '(:range-bounds)))
                                  (not (eq (type-head param) :key-range))
                                  (resolve param))
                collect (if (or (null wanted) (unsized-at-the-end-p wanted)) param wanted)))))))

(defun check-wanted (arg param wanted)
  "Check ARG, which is of the type PARAM and is to become WANTED: see
WANTED-ARGUMENTS."
  (check-arg arg wanted)
  (must-unify arg param wanted))

(defun check-args (node args params what &optional conversions wanted)
  "Check the arguments ARGS of the call NODE against the parameter types
PARAMS. CONVERSIONS says which parameters were declared `impl Into<T>`, which
`impl IntoIterator`, and which take what a closure can be; and of what is to be
converted, what there is to do when it has been checked. WANTED is what
WANTED-ARGUMENTS makes of PARAMS. A closure that is written there is checked
after the others, as rustc has it: what they are may say what it is given."
  (unless (= (length args) (length params))
    (rust-error node "~A takes ~D argument~:P but ~D ~:*~[were~;was~:;were~] supplied"
                what (length params) (length args)))
  (if (info node :args-checked)
      (coerce-args args params conversions wanted)
      (flet ((check (arg param how into)
               (case (if (consp how) (first how) how)
                 (:closure (check-closure-argument arg param (second how)))
                 (:then (must-unify arg param (check-expr arg))
                  (funcall (second how)))
                 (:into (check-into-argument arg param))
                 (:iter (check-iter-argument arg param))
                 (:error-payload (check-error-payload arg))
                 (t (if into (check-wanted arg param into) (check-arg arg param))))))
        (let ((closures '()))
          (loop for arg in args
                for param in params
                for how = (pop conversions)
                for into = (pop wanted)
                do (if (eq (car arg) :closure)
                       (push (list arg param how into) closures)
                       (check arg param how into)))
          (loop for (arg param how into) in (nreverse closures)
                do (settle-for-closure node param)
                   (check arg param how into))))))

(defun check-indirect-call (node callee args)
  "Calling a closure or function value, or what derefs to one."
  (let* ((given (check-expr (setf callee (as-it-was-written node 1))))
         (ty (or (find :fn (deref-chain given) :key #'type-head) (peel given))))
    (when (eq (type-head ty) :fn)
      (put-through-derefs node 1 given ty))
    (cond ((eq (type-head ty) :fn)
           (check-args node args (second ty) "this function")
           (setf (info node :call) :funcall)
           (third ty))
          ((tv-p ty)
           (let ((ret (fresh)))
             (must-unify node ty (list :fn (mapcar #'check-expr args) ret))
             (setf (info node :call) :funcall)
             ret))
          (t (rust-error node "expected a function, found `~A`" (type-string ty))))))

(defun check-path-call (node callee args expected)
  (let* ((written (second callee))
         ;; what the path means where it is written (see modules.lisp), unless
         ;; it is a variable
         (hygiene (node-hygiene callee))
         (segs (if (and (null (cdr written)) (lookup-var (first written) hygiene))
                   written
                   (fold-value-path written :function)))
         (n (length segs))
         (name (car (last segs)))
         (targs (mapcar #'resolve-type-argument (third callee)))
         (type-targs (owner-arguments segs (fourth callee)))
         (builtin (builtin-variant segs))
         (x (and expected (prune expected)))
         (*call-site* (cons node targs)))
    (flet ((called (kind &rest more)
             (setf (info node :call) kind)
             (loop for (k v) on more by #'cddr do (setf (info node k) v))))
      (cond
        ((and (= n 1) (lookup-var name hygiene)) (check-indirect-call node callee args))
        ;; Some::<u64>(n) and Option::<u64>::Some(n), Ok::<u8, String>(n) and
        ;; Result::<u8, String>::Ok(n): what is in it is of the types written,
        ;; after either name
        ((eq builtin :some)
         (let* ((named (or type-targs targs))
                (a (cond (named (first named))
                         ((eq (type-head x) :option) (second x))
                         (t (fresh)))))
           (check-args node args (list a) "`Some`")
           (called :some)
           (list :option a)))
        ((member builtin '(:ok :err))
         (let* ((named (or type-targs targs))
                (a (cond (named (first named))
                         ((eq (type-head x) :result) (second x))
                         (t (fresh))))
                (b (cond ((second named))
                         ((eq (type-head x) :result) (third x))
                         (t (fresh)))))
           (check-args node args (list (if (eq builtin :ok) a b)) "this variant")
           (called builtin)
           (list :result a b)))
        ((or (and (= n 1) (find-fn name)) (library-function segs))
         (let* ((f (or (and (= n 1) (find-fn name)) (library-function segs)))
                ;; a generic function: its signature for the types of this call
                (sig (if (gfn-p f) (use-gfn f node :targs targs) f)))
           (check-args node args (fsig-params sig) (format nil "function `~A`" (car (last written)))
                       (fsig-conv sig)
                       (wanted-arguments (fsig-params sig) (fsig-ret sig) x))
           (settle-use sig)
           (called :fn :fsig sig)
           (fsig-ret sig)))
        (t
         (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs node)
           ;; Wrapper::<i32>(5), Shape::<f64>::Circle(1.0)
           (when adt
             (give-arguments node adt-type (or (fourth callee) (third callee)))
             (when (and x (eq (type-head x) :adt)) ; what is wanted says what the fields are
               (unify adt-type x)))
           (cond
             (variant
              (unless (eq (variant-style variant) :tuple)
                (rust-error node "`~{~A~^::~}` is not a tuple variant" written))
              (check-args node args (mapcar #'field-type (variant-fields variant))
                          (format nil "variant `~{~A~^::~}`" written))
              (called :variant :variant variant)
              adt-type)
             (adt
              (unless (eq (adt-style adt) :tuple)
                (rust-error node "`~A` is not a tuple struct; build it with `~:*~A { .. }`"
                            (car (last written))))
              ;; it cannot be made by someone who may not name all of it
              (when (constructor-private-p adt)
                (say-constructor-private (name-loc callee) adt))
              (check-args node args (mapcar #'field-type (adt-fields adt))
                          (format nil "struct `~A`" (car (last written))))
              (called :struct :adt adt)
              adt-type)
             (t
              (let* ((owner-name (and (> n 1) (nth (- n 2) segs)))
                     (owner-type (and owner-name (path-owner-type segs type-targs)))
                     (owner (and (not (default-self-path-p owner-name)) (adt-of owner-type)))
                     ;; what a bound decided of the path where it was written, if
                     ;; this is an instance of something generic: `T::new()` is the
                     ;; trait's, whatever the type has of that name (docs/adr/0023)
                     (decided (decided-trait node))
                     (method (and (not decided)
                                  (or (and (not (default-self-path-p owner-name))
                                           (inherent-holder owner-type)
                                           (inherent-method owner-type name node targs))
                                      ;; what the library declares for the type
                                      (and owner-type
                                           (library-method owner-type name node targs)))))
                     ;; Shape::area(&c): the path names a trait. std::io::Write is
                     ;; the library's, whatever the program calls Write
                     (trait (and owner-name (not owner-type) (trait-before-last segs)))
                     ;; String::from(x), Gauge::try_from(x): what the conversions
                     ;; make of x, whatever the type is
                     (made (and (not method) (not trait)
                                (member name '("from" "try_from") :test #'string=)
                                ;; (`Self::from(1)` in what a trait gives, for one
                                ;; set of types, is a number's or an impl's)
                                (or (not (default-self-path-p owner-name))
                                    (and (string= name "from") (numeric-type-p owner-type)))
                                (conversion-target owner-name owner-type type-targs)))
                     ;; Point::origin(), Lorry::parked("LRY 1"): a function of one of the type's traits
                     (candidates (and owner-type (not method) (not made)
                                      (unless-the-librarys
                                       (candidates-with
                                        (trait-functions-by-path node owner-type name decided)
                                        (decided-arguments node))
                                       owner-type name x)))
                     (chosen (and candidates
                                  (choose-candidate node args candidates
                                                    (format nil "function `~{~A~^::~}`" written)
                                                    :expected x))))
                (cond
                  (made
                   (let ((sig (if (string= name "from")
                                  (from-function node made (path-type-loc callee))
                                  (try-from-function node made (path-type-loc callee)))))
                     (check-args node args (fsig-params sig) (format nil "`~{~A~^::~}`" written)
                                 (fsig-conv sig))
                     (called :fn :fsig sig)
                     (fsig-ret sig)))
                  (method
                   (expect-closure args (fsig-all-params method) (fsig-ret method) x)
                   (check-args node args (fsig-all-params method)
                               (format nil "function `~A`" (fsig-name method))
                               (fsig-all-conv method)
                               (wanted-arguments (fsig-all-params method) (fsig-ret method) x))
                   (settle-use method)
                   (called :fn :fsig method)
                   (fsig-ret method))
                  (chosen
                   (when (parameter-type-p owner-type) ; (it is the bound's trait that is called)
                     (decide node (timpl-trait (car chosen)) 0 nil (timpl-args (car chosen))))
                   (unify (timpl-self-type (car chosen)) owner-type)
                   (settle-use (cdr chosen))
                   (require-provided (cdr chosen) (path-type-loc callee) args)
                   (called :fn :fsig (cdr chosen))
                   (fsig-ret (cdr chosen)))
                  ((and owner-name (not owner-type) (not trait) args
                        (member owner-name *iterator-bounds* :test #'string=))
                   ;; DoubleEndedIterator::next_back(&mut it): the same, of what
                   ;; an iterator is, which no trait is declared for here
                   (method-the-long-way node (first args) name (rest args) expected))
                  (trait (check-trait-call node trait name args expected type-targs targs))
                  ((and owner-name (not owner-type) (null args) (string= name "default")
                        (not trait) (library-generic-named owner-name))
                   ;; Vec::default(), Rc::default(): of what, is to be seen; and
                   ;; Rc::<Lamp>::default(), of what is written
                   (let ((ty (library-generic-named owner-name)))
                     (loop for given in type-targs
                           for arg in (cond ((atom ty) '())
                                            ((eq (car ty) :std) (cddr ty))
                                            (t (cdr ty)))
                           do (must-unify node arg given))
                     (check-library-default node ty)))
                  ((and owner-type (null args) (string= name "default")
                        (or (may-implement-p owner-type (std-trait "Default"))
                            ;; (one that an impl is written for, and asks more of)
                            (find-if (lambda (impl) (heading-fits-p impl owner-type nil))
                                     (trait-impls (std-trait "Default")))))
                   ;; Settings::default(), by way of #[derive(Default)]: and
                   ;; Tagged::default(), of a `Tagged<T>` whose T is to be seen
                   (check-library-default node owner-type))
                  ;; u8::cmp(&a, &b), String::clone(&text), Vec::clone(&row):
                  ;; what a trait of the library's gives the type
                  ((let* ((ty (or owner-type
                                  (and owner-name (library-generic-named owner-name)
                                       (library-generic-of owner-name type-targs node))))
                          (sig (and ty (library-trait-use node ty name targs :trait decided
                                                          :args (decided-arguments node)))))
                     (and sig (check-library-trait-call node sig args expected))))
                  ((and owner-type args)
                   ;; Peg::map(peg, ..): a method call in disguise
                   (method-by-path node callee owner-type name args expected))
                  ((and owner-name (not owner-type) (not trait) args
                        (library-generic-named owner-name))
                   ;; HashMap::insert(&mut stock, key, n): and of a type of the
                   ;; library that is written without what it holds
                   (method-by-path node callee (library-generic-of owner-name type-targs node)
                                   name args expected))
                  ((and (= n 1) (not (folded-p name)))
                   (unresolved-name callee written :function))
                  ((and (= n 1) (not (lookup-var name hygiene)))
                   ;; a struct with named fields, a constant, a trait
                   (rust-error node "expected a function, found `~A`" (car (last written))))
                  (t (cond
                       ;; a type of the program's, whose functions are all in
                       ;; sight, has none of that name
                       ((and (or owner (and *as-written* (parameter-type-p owner-type)))
                             (no-function-by-path node callee owner-type name args)))
                       ;; (or it has a method, and there is nothing here to
                       ;; call it on)
                       ((and owner (own-type-p owner-type))
                        (rust-error node "`~{~A~^::~}` takes the value to call it on as its ~
                                          first argument" written))
                       ((within-a-number-p segs)
                        (say-ambiguous-associated-type node)
                        (dolist (arg args) (check-expr arg))
                        (unknown-after-fault))
                       (t (rust-error node "cannot find function `~{~A~^::~}` in this scope"
                                      written))))))))))))))

(defun expect-closure (args params ret wanted)
  "A call of a function that takes PARAMS and gives RET is made with ARGS
where the type WANTED is asked for. What is a closure among ARGS, for a
parameter whose type is all that the function says of it, is written for
what is wanted: `Box::new(|n| ..)`, where that is a `Box<dyn Fn(u8) -> u8>`."
  (let ((wanted (prune wanted)))
    (loop for arg in args
          for param in params
          do (when (and (eq (car arg) :closure) (tv-p (prune param))
                        (consp ret) (consp wanted)
                        (eq (type-head ret) (type-head wanted)))
               (loop for part in (type-parts ret)
                     for theirs in (type-parts wanted)
                     do (when (and (eq (prune part) (prune param))
                                   (eq (type-head theirs) :fn))
                          (unify part theirs)))))))

(defcheck (:call callee args)
  (setf (info node :args-checked) nil)
  (case (car callee)
    (:path (check-path-call node callee args expected))
    (:qpath (if (open-path-p callee)
                (check-path-call node callee args expected)
                (check-qualified-call node callee args expected))) ; <Lorry as Vehicle>::parked("LRY 1")
    (t (check-indirect-call node callee args))))

;;; ------------------------------------------------------------------
;;; Places and mutability

(defun through-refs (ty &optional pointer)
  "How a value of type TY reaches what it refers to, or what is of the type
POINTER on the way there: :mut, :shared or :owned."
  (let ((ty (prune ty)) (pointer (and pointer (resolve pointer))))
    (loop
      (case (type-head ty)
        (:ref (return (if (second ty) :mut :shared)))
        (:box (setf ty (prune (second ty))))
        (t (cond
             ((and pointer (equal (resolve ty) pointer)) (return :owned))
             ;; what a RefMut has borrowed is changed by whoever may change the RefMut
             ((lent-to-change-p ty) (setf ty (prune (pointee ty))))
             ;; what an Rc holds has other owners, who do not expect it to
             ;; change; and what a Ref has borrowed was lent to be read
             (t (return (if (pointee ty) :shared :owned)))))))))

(defun place-problem (expr)
  "NIL if EXPR's own storage may be mutated; otherwise a string saying why not."
  (case (car expr)
    (:path
     (let ((var (info expr :var)) (g (info expr :gvar)))
       (cond (var (and (not (var-mut var))
                       (format nil "`~A` is not declared as mutable (write `let mut ~:*~A`)" (var-name var))))
             (g (and (not (gvar-mutable g))
                     (format nil "`~A` is not a `static mut`" (gvar-name g))))
             ;; (`Louder.visit_mut(&mut tree)`, of a `struct Louder;`: a value)
             (t nil))))
    ((:field :index) (reach-problem (second expr)))
    (:unary (and (eq (second expr) :deref) (deref-problem (third expr))))
    (t nil)))

(defun lent-to-deref (call)
  "The place that CALL, a DEREF-CALL, lends."
  (third (first (third call))))

(defun not-to-be-changed (node place problem how)
  "Refuse what NODE does to PLACE: HOW is :ASSIGN or :BORROW, and PROBLEM says
why it may not be done, as PLACE-PROBLEM does."
  (if (search "`*const` pointer" problem)
      (let ((text (let ((found (expr-place place))) (and found (describe-place found nil)))))
        (ecase how
          (:assign (coded-error (expr-start place) "E0594"
                                "cannot assign to `~A`, which is behind a `*const` pointer"
                                (or text "_")))
          (:borrow (coded-error (expr-start node) "E0596"
                                "cannot borrow `~A` as mutable, as it is behind a `*const` pointer"
                                (or text "_")))))
      (rust-error node (ecase how
                         (:assign "cannot assign to this: ~A")
                         (:borrow "cannot borrow as mutable: ~A"))
                  problem)))

(defun deref-problem (expr)
  "NIL if what EXPR points at may be mutated: what `*EXPR` names, one step on
and no further. (`*slot = Rc::clone(&b)` puts another Rc where `slot` points,
whatever may be done through an Rc.)"
  (let ((ty (prune (ty-of expr))) (own (info expr :own-deref)))
    (cond (own
           ;; (whoever may change what is lent to a `deref_mut` may change
           ;; what it gives: and if there is none, that is said further on)
           (and (own-deref own t) (place-problem (lent-to-deref expr))))
          ((eq (type-head ty) :ref) (and (not (second ty)) "it is behind a `&` reference"))
          ((eq (type-head ty) :ptr) (and (not (second ty)) "it is behind a `*const` pointer"))
          ;; what an Rc holds has other owners, and what a Ref has borrowed
          ;; was lent to be read
          ((and (pointee ty) (not (lent-to-change-p ty))) "it is behind a `&` reference")
          ;; a Box owns what it points at, and a RefMut may change what it has
          ;; borrowed: for whoever may change the Box, or the RefMut
          (t (place-problem expr)))))

(defun reach-problem (expr &optional pointer)
  "NIL if what EXPR leads to (through any references) may be mutated: with
POINTER, the type of an Rc, say, that Rc itself and not what it points at."
  (ecase (through-refs (ty-of expr) pointer)
    (:mut nil)
    (:shared "it is behind a `&` reference")
    (:owned (place-problem expr))))

(defun place-expr-p (expr)
  (or (member (car expr) '(:field :index))
      (and (eq (car expr) :path) (or (info expr :var) (info expr :gvar)) t)
      (and (eq (car expr) :unary) (eq (second expr) :deref))))

;;; ------------------------------------------------------------------
;;; Method calls

(defun promised-target (ty)
  "What a value of the type TY points at, where TY is a type parameter or
something of one and a bound in scope promises it a `Deref`, in a body that
is checked as written: the u8 of `T: Deref<Target = u8>`, and of a `P: Deref`
that says no more its `P::Target`. NIL of any other type."
  (let ((ty (prune ty)))
    (and *as-written* (parameter-type-p ty)
         (let ((to (promised-type ty (std-trait "Deref") "Target")))
           (and to (not (equal (resolve to) ty)) to)))))

;;; A `Deref` of the program's own (docs/adr/0030). Where rustc goes through
;;; one -- for a `*`, a method, a field, an index, or a reference that is
;;; wanted to something else -- it calls it: and here the call is written into
;;; the tree, `*Deref::deref(&x)` in the place of `x`, for all that comes after
;;; the checker to see. It is a `deref_mut` if what is come to is then
;;; changed, which is known a little later: see REQUIRE-INDEX-MUT-THROUGH.

(defun own-deref (ty &optional mut)
  "What a value of the type TY points at by an `impl Deref` of the program's,
or a `dyn Deref`, and the `deref` of that; with MUT, its `deref_mut`. NIL of
any other type."
  (let ((ty (prune ty))
        (trait (std-trait (if mut "DerefMut" "Deref"))))
    (when (and (case (type-head ty)
                 ;; (one of the library's has one of its own if that is written in Rust)
                 (:adt (or (not (library-symbol-p (second ty))) (written-impls-for trait ty)))
                 (:dyn t))
               (may-implement-p ty trait))
      (let ((sig (values (trait-method (first *call-site*) ty (if mut "deref_mut" "deref") nil
                                       (list (if mut :mut :ref)) trait))))
        (when sig
          (settle-use sig)
          (values (prune (third (prune (fsig-ret sig)))) sig))))))

(defun deref-step (ty)
  "What a value of the type TY points at, whatever says so; and the `deref`
to call, where that is one of the program's. NIL if TY is no pointer."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:ref (prune (third ty)))
      (:box (prune (second ty)))
      ;; (a type parameter that is promised a `Deref`: what it is promised to
      ;; point at)
      ((:param :proj) (promised-target ty))
      (t (let ((to (pointee ty)))
           (cond (to (prune to))
                 ;; (a Pin of a type parameter, or of a type of the program's)
                 ((pin-inner ty) (deref-step (pin-inner ty)))
                 (t (own-deref ty))))))))

(defparameter *most-derefs* 128 "How many steps rustc takes before it gives up.")

(defun deref-chain (ty)
  "TY, then what each auto-deref step reaches."
  (loop for at = (prune ty) then (deref-step at)
        repeat *most-derefs*
        while at collect at))

(defun check-derefs-end (at chain)
  "Say so AT that place if CHAIN, an auto-deref, has no end: that of a type
whose `Target` is itself."
  (when (>= (length chain) *most-derefs*)
    (error (loc-error at
                      (format nil "reached the recursion limit while auto-dereferencing `~A`"
                              (type-said (first chain)))
                      :code "E0055" :label "deref recursion limit reached"))))

(defun node-made (node ty at)
  "NODE, which was made for something of the type TY that is written AT."
  (setf (ty-of node) ty
        (gethash node *locs*) (expr-start at))
  node)

(defun deref-call (place ty sig)
  "`Deref::deref(&PLACE)`, SIG being that function for TY, the type of PLACE."
  (let ((call (node-made (list :call (list :path (list "Deref" "deref") nil)
                               (list (node-made (list :ref nil place) (list :ref nil ty) place)))
                         (fsig-ret sig) place)))
    (setf (info call :call) :fn
          (info call :fsig) sig
          (info call :own-deref) ty)
    call))

(defun through-derefs (expr ty goal)
  "EXPR, an expression of the type TY, is gone through as far as GOAL, one of
the steps of its auto-deref. => the expression to go on from, with a call for
each step up to there that is a `Deref` of the program's: EXPR itself if none is."
  (let ((at expr) (made expr) (goal (resolve goal)))
    (loop until (or (null ty) (equal (resolve ty) goal))
          do (multiple-value-bind (to sig) (deref-step ty)
               (when to
                 (setf at (node-made (list :unary :deref (if sig (deref-call at (prune ty) sig) at))
                                     to expr))
                 (when sig (setf made at)))
               (setf ty to)))
    made))

(defun as-it-was-written (node nth)
  "The NTH of what NODE is made of, as the program has it: NODE may have been
checked before, and have a call written there since."
  (let ((written (assoc nth (info node :written))))
    (if written
        (setf (nth nth node) (cdr written))
        (nth nth node))))

(defun put-through-derefs (node nth ty goal)
  "The NTH of what NODE is made of, of the type TY, is gone through as far as
GOAL: write the calls that this takes into NODE. => what stands there now."
  (let* ((written (nth nth node))
         (through (through-derefs written ty goal)))
    (unless (eq through written)
      (push (cons nth written) (info node :written))
      (setf (nth nth node) through))
    through))

(defun lent-to-reference-method (ty)
  "What a method of an impl for a reference is lent, when it is found for TY:
TY without the `&`s that it begins with. (A `&T` is the T when the program
runs.)"
  (let ((ty (prune ty)))
    (if (and (ref-type-p ty) (not (second ty)))
        (lent-to-reference-method (third ty))
        ty)))

;;; ------------------------------------------------------------------
;;; Which method `x.name(..)` is
;;;
;;; The order is rustc's own. The receiver is dereferenced step by step, as
;;; far as that goes, and what it comes to is, last of all, what a Vec, an
;;; array or a String is a view of: `&Rc<Vec<T>>`, `Rc<Vec<T>>`, `Vec<T>`,
;;; `[T]`. At each step U a method is looked for that takes a U as its
;;; `self`; then one that takes a `&U`, the receiver being borrowed for it;
;;; then one that takes a `&mut U`. Of each of these, a method that the type
;;; has of its own comes before one that a trait gives it.
;;;
;;; What takes a U is a method of U's that takes `self`; where U is a `&T`,
;;; so is a method of T's that takes `&self`, and where it is a `&mut T`, one
;;; that takes `&mut self`. So with `impl Clone for &T`, which is there for
;;; every T: of a `&T` whose T is Clone, `.clone()` is T's, found at the first
;;; step; and of another it is the reference's, which is found next, `&&T`.

(defun trait-in-scope-p (trait)
  "Is TRAIT in scope where what is being checked is written: declared there,
brought in by a `use`, by whatever name or by none (`as _`), or in the
prelude; or is this inside an impl of it? rustc looks for a method among those
only."
  (let ((item (trait-item trait))
        (name (shown-name (getf (cdr (trait-item trait)) :name))))
    (labels ((it-p (binding)
               (and binding
                    (eq (binding-kind binding) :trait)
                    (eq (binding-item binding) item)))
             (among-p (uses)
               (cl:some (lambda (use)
                          (it-p (if (use-decl-glob use)
                                    (glob-member use name :type)
                                    (use-target use :type))))
                        uses)))
      (or (and *trait-implemented* (eq trait *trait-implemented*))
          (cl:some #'among-p (frames))
          (it-p (module-member (here) name :type))
          (among-p (module-uses (here)))
          (it-p (outside-member name :type nil))))))

(defun library-trait-method (node ty name kinds targs &key trait args out-of-scope)
  "The method NAME that a trait of the library's gives the type TY, and that
is carried out here: its signature for this one use, at NODE, and the trait.
KINDS: only one that takes `self` in one of these ways. TRAIT: only of that
trait, and of it with the type arguments ARGS where they are given. Whether a
TY has the trait is the table's to say (IMPLEMENTS), and what its impl asks
of the types is asked as every bound of a function is.

A trait that is not in scope is passed over, and with OUT-OF-SCOPE nothing
else is looked for. The third value is true where one was passed over."
  (let ((passed-over nil))
    (loop for (candidate . gfn) in (gethash name *library-trait-fns*)
          do (when (and (or (null trait) (eq candidate trait))
                        (taken-by-p gfn kinds)
                        (may-implement-p ty candidate args)
                        ;; (an object that is given something of the trait has a
                        ;; function for it: see HAS-FUNCTIONS-P)
                        (not (and (eq (type-head (prune ty)) :dyn)
                                  (object-impls-of candidate ty))))
               (if (or trait
                       (if (trait-in-scope-p candidate)
                           (not out-of-scope)
                           (progn (setf passed-over t) out-of-scope)))
                   (let ((sig (use-gfn gfn node :targs targs :self ty)))
                     (when args
                       (let ((bound (first (use-bounds (fsig-use sig)))))
                         (when bound (mapc #'unify (bound-args bound) args))))
                     (used-from-library gfn)
                     (return-from library-trait-method (values sig candidate nil))))))
    (values nil nil passed-over)))

(defun own-deref-behind-p (ty name)
  "Is NAME `deref` or `deref_mut`, and TY a reference to a type of the
program's, or to a type parameter, that has a Deref of its own? Of a `&mut D`,
`x.deref()` is the reference's in Rust, and gives the `&D`: which leads on to
what the D dereferences to. Here nothing is looked for behind a Deref of the
program's, so it is that Deref that is called."
  (and (ref-type-p ty)
       (member name '("deref" "deref_mut") :test #'string=)
       (let ((inner (peel ty)))
         (and (or (own-type-p inner) (parameter-type-p inner))
              (may-implement-p inner (std-trait "Deref"))))))

(defun of-a-parameter-p (ty)
  "Is TY a type parameter of what is being checked as written, or a reference
to one? What is called on it is the trait's that promises it."
  (let ((ty (prune ty)))
    (or (parameter-type-p ty)
        (and (ref-type-p ty) (of-a-parameter-p (third ty))))))

(defun decided-method (node chain decision name targs expected)
  "The method NAME for a call that a bound decided where it was written
\(DECIDE), in an instance of that body: CHAIN is the auto-deref of the
receiver here, and DECISION says which trait's method it is and for which
step of it. It is the method of that trait's impl for the type that stands
there now, whatever the type has of that name itself. => what LOOKUP-METHOD
gives; NIL where nothing here answers, and the call is then looked up as any
other is."
  (destructuring-bind (trait steps route &optional args) decision
    (declare (ignore args))             ; (DECIDED-ARGUMENTS has them for these types)
    (let* ((step (nth steps chain))
           (*called-on* (and step (eq route :pointer) (nth (1- steps) chain)))
           (self (and step (ecase route
                             ((nil :pointer) step)
                             (:reference (list :ref nil step))
                             (:mut-reference (list :ref t step))))))
      (cond
        ((null step) nil)
        ;; (what an iterator is asked is found on the one type that every
        ;; iterator is, whatever it is lent by)
        ((and (trait-std trait) (member (trait-name trait) *iterator-traits* :test #'string=))
         (loop for at in (nthcdr steps chain)
               for method = (or (and (not (member (type-head at) '(:ref :box)))
                                     (values (trait-method node at name expected nil trait)))
                                (library-method at name node targs)
                                (iterator-method at name node targs))
               when method return (values method at)))
        (t
         (let* ((args (mapcar (lambda (arg) (if (type-vars-in arg) (fresh) arg))
                              (decided-arguments node)))
                (theirs (or
                         ;; (in a method that a trait provides, made for an impl:
                         ;; that impl's own comes first, the type may have another
                         ;; of the same trait)
                         (and *default-self*
                              (equal (resolve self) (car *default-self*))
                              (member trait (trait-closure (list (trait-sym (cadr *default-self*)))))
                              (default-self-method self name))
                         ;; (of the trait as the bound had it: `X: Convert<String>`
                         ;; is not the type's `Convert<f64>`)
                         (values (trait-method node self name expected nil trait args))))
                (found (or theirs
                           (and (trait-std trait)
                                (values (library-trait-method node self name '(:value :ref :mut) targs
                                                              :trait trait :args args))))))
           (and found
                (if *called-on*
                    (values found *called-on* nil)
                    (method-as-found found self step route (and theirs t))))))))))

(defun method-as-found (sig self step route theirs)
  "SIG is a method for the type SELF, which is STEP, a step of the auto-deref,
or by ROUTE a reference to that. THEIRS: it is of an impl of the program's.
=> (values callee self-type lent), as LOOKUP-METHOD gives them."
  (let ((self (prune self)))
    (cond ((eq route :mut-reference) (values sig step :mut))
          ;; (of an impl for a reference: it is lent what the reference is to;
          ;; but one that takes `&mut self` could change the reference)
          ((or (eq route :reference)
               (and theirs (ref-type-p self) (not (second self))
                    (not (eq (fsig-self-kind (if (gfn-p sig) (gfn-sig sig) sig)) :mut))))
           (values sig (lent-to-reference-method self) :ref))
          (t (values sig self nil)))))

(defun lookup-method (node recv-type name targs expected)
  "Returns (values callee self-type lent): CALLEE is the signature of the
method that `recv.NAME(..)` calls, NODE being the call; and SELF-TYPE, the
type that it is a method of. LENT, :REF or :MUT: the method is one that takes
`self`, of an impl for a reference to SELF-TYPE, and so is lent the receiver.

Where there is no such method, and that is sure, CALLEE is NIL and the
second value is rustc's error, which is for the caller to say: see
NO-METHOD-ERROR."
  (let* ((chain (let ((chain (deref-chain recv-type)))
                  (check-derefs-end (name-loc node) chain)
                  chain))
         (inner (car (last chain)))
         ;; (by the path of its type a method is one of that type, and of
         ;; nothing that it leads to: there is no `String::trim`)
         (view (and (not (named-by-path node)) (method-deref inner)))
         (steps (if view (append chain (list view)) chain))
         ;; what a bound decided of this call where it was written, if this is
         ;; an instance of something generic (docs/adr/0023)
         (decision (decision-of node))
         (*impl-bounds-unmet* (list nil))
         (passed-over nil)              ; a trait has it that is not in scope
         (associated nil))              ; a function of the type's own that takes no `self`
    ;; (where the body is checked as written: no bound has decided it yet)
    (decide node :own)
    (when (and (member name '("into" "try_into") :test #'string=)
               (or (eq (first decision) :conversion)
                   (not (or (let ((adt (adt-of inner))) (and adt (gethash name (adt-methods adt))))
                            ;; (an `impl Into<String>` that a function returned)
                            (and (eq (type-head inner) :dyn)
                                 (object-impls-of (std-trait (if (string= name "into") "Into" "TryInto"))
                                                  inner))))))
      ;; which conversion this is depends on the type wanted, not on the receiver's
      (when (parameter-type-p inner) (decide node :conversion))
      ;; (what is converted is x as it is, and where that is a slice, what
      ;; it is lent as: see RECEIVER-AS-TAKEN)
      (return-from lookup-method
        (values (conversion-method node recv-type name expected)
                (prune recv-type)
                (and (unsized-type-p recv-type) :ref))))
    (when (and (string= name "parse") (member inner '(:str :string)))
      ;; and what text is read as, likewise
      (return-from lookup-method
        (values (parse-method node targs expected) inner)))
    (when (and decision (trait-p (first decision)))
      (multiple-value-bind (callee self-type lent)
          (decided-method node chain decision name targs expected)
        (when callee (return-from lookup-method (values callee self-type lent)))))
    (labels
        ((own (ty kinds)
           ;; a method that TY has of its own: what its impls declare, and what
           ;; the library declares for it in Rust (docs/adr/0025)
           (let ((sig (or
                       ;; (in a method that a trait provides, made for an impl: of
                       ;; a body that was not checked as written, a value of the
                       ;; type that `Self` is has the trait's methods)
                       (and (not decision)
                            (let ((sig (default-self-method ty name)))
                              (and sig (taken-by-p sig kinds) sig)))
                       (inherent-method ty name node targs kinds)
                       (library-method ty name node targs kinds))))
             (when sig (return-from lookup-method (values sig (or *called-on* ty) nil)))
             (unless associated (setf associated (associated-only ty name)))))
         (given (self kinds step index route out-of-scope)
           ;; one that a trait gives SELF, which is STEP, the one with INDEX,
           ;; or by ROUTE a reference to that
           (flet ((found (sig trait args theirs)
                    ;; (of a type parameter, it is the bound's trait that is
                    ;; called: and of the trait with the type arguments that the
                    ;; bound gives it, where a type may implement it with others)
                    (when (of-a-parameter-p self)
                      (decide node trait index (if *called-on* :pointer route) args))
                    (return-from lookup-method
                      (if *called-on*
                          (values sig *called-on* nil)
                          (method-as-found sig self step route theirs)))))
             (flet ((the-librarys ()
                      (multiple-value-bind (sig trait passed)
                          (and (not (own-deref-behind-p self name))
                               (library-trait-method node self name kinds targs
                                                     :out-of-scope out-of-scope))
                        (when passed (setf passed-over t))
                        (when sig
                          (found sig trait (bound-args (first (gfn-bounds (library-trait-fn trait name))))
                                 nil))))
                    (theirs ()
                      (multiple-value-bind (sig impl passed)
                            (trait-method node self name expected kinds nil nil
                                          (if out-of-scope :out :in))
                          (when passed (setf passed-over t))
                          (when sig
                            (found sig (and impl (timpl-trait impl)) (and impl (timpl-args impl)) t)))))
               (theirs)
               (let ((itself (and (null route) (own-iterator-itself self name kinds))))
                 (when itself (return-from lookup-method (values itself self nil))))
               (the-librarys)
               ;; what an iterator is asked, of a range or of a type of the
               ;; program's that is one
               (when (null route)
                 (let ((sig (iterator-method self name node targs kinds)))
                   (when sig (return-from lookup-method (values sig self nil))))))))
         (by-pointer (step next kinds index out-of-scope)
           ;; a method of what STEP points at, which is called on the pointer
           (when (and next (or (eq (type-head step) :box) (rc-inner step) (pin-inner step)))
             (let ((*called-on* step))
               (own next kinds)
               (given next kinds next (1+ index) nil out-of-scope))))
         (go-over (out-of-scope)
           (loop with above = nil
                 for step in steps
                 for index from 0
                 for next = (nth (1+ index) steps)
                 do (when (and (tv-p step) (eq (tv-kind step) :any))
                      (rust-error node "type annotations needed: the receiver's type must be known to call `.~A()`" name))
                    ;; a `&T` or a `&mut T`, as it is: what T's methods take
                    (let ((to (and (ref-type-p step)
                                   ;; (an iterator is one through a `&mut` to it)
                                   (cond ((not (second step)) '(:ref))
                                         ((or (eq (type-head next) :iter)
                                              (range-kind next) (iterator-impl next))
                                          '(:mut :value))
                                         (t '(:mut)))))
                          (come-to (and above (ref-type-p above) (if (second above) :mut :ref))))
                      (own step '(:value))
                      (by-pointer step next '(:value) index out-of-scope)
                      (when to
                        (own next to)
                        (by-pointer next (nth (+ index 2) steps) to (1+ index) out-of-scope))
                      (given step '(:value) step index nil out-of-scope)
                      (when to (given next to next (1+ index) nil out-of-scope))
                      ;; borrowed, and borrowed to be changed: but for what has
                      ;; been looked for at the step before
                      (dolist (kind '(:ref :mut))
                        (unless (eq kind come-to)
                          (own step (list kind))
                          (by-pointer step next (list kind) index out-of-scope)
                          (given step (list kind) step index nil out-of-scope)
                          (given (list :ref (eq kind :mut) step) '(:value) step index
                                 (if (eq kind :ref) :reference :mut-reference)
                                 out-of-scope))))
                    (setf above step))))
      (let ((*private-passed-over* (list nil)))
        (go-over nil)
        (when (car *private-passed-over*)
          ;; (there is no other: it is the one that is meant)
          (setf *private-passed-over* nil)
          (go-over nil)))
      ;; (a trait that no `use` has brought in: rustc refuses the call, and it is
      ;; let through here)
      (when passed-over (go-over t)))
    (when associated
      (rust-error node "`~A` is an associated function, not a method; call it as `~A(..)`"
                  name associated))
    (when (index-by-name-p recv-type name (fifth node))
      (return-from lookup-method nil))  ; (the caller makes an index of it)
    (let* ((by-path (named-by-path node)) ; `Peg::clone(&peg)`: see METHOD-BY-PATH
           (e (and (not (written-for-any-type-p)) ; (whose types rustc never saw)
                   (cond ((null (car *impl-bounds-unmet*))
                          (and (or (surely-no-method-p chain name)
                                   (and by-path (only-by-deref-p inner name)))
                               (no-method-error node recv-type name chain)))
                         (by-path
                          (impl-bounds-error node (second by-path) name (car *impl-bounds-unmet*)
                                             "associated function or constant"
                                             (name-loc (third by-path))))
                         (t (impl-bounds-error node recv-type name
                                               (car *impl-bounds-unmet*)))))))
      (cond (e (values nil e))
            ;; (which may as well be a method of the library's that is
            ;; missing here, and is said in words of this compiler's own)
            ((and by-path (eq (car (third by-path)) :path))
             (rust-error node "cannot find function `~{~A~^::~}` in this scope"
                         (written-path (second (third by-path)))))
            (by-path                    ; <[u8]>::missing(..)
             (rust-error node "cannot find function `~A` in `<~A>`" name
                         (type-string (second by-path))))
            (t (rust-error node "no method named `~A` found for type `~A`" name
                           (type-string recv-type)))))))

(defun associated-only (ty name)
  "What the function NAME of the type TY is called, where TY has one of its
own by that name that takes no `self`, and so is no method."
  (let* ((ty (prune ty))
         (adt (inherent-holder ty)))
    (dolist (entry (append (and adt (inherent-candidates adt name))
                           (gethash (cons (type-kind-name ty) name) *library-methods*)))
      (let ((sig (if (gfn-p entry) (gfn-sig entry) entry)))
        (when (null (fsig-self-kind sig)) (return (fsig-name sig)))))))

;;; ------------------------------------------------------------------
;;; A method that is not there
;;;
;;; rustc says E0599 of a method that a type has not got, at the method's
;;; name, in one of three ways: that there is none; that there is one, in an
;;; impl which asks of the type what the type has not got; or, where the one
;;; thing that is asked is of the type itself and the trait has words for
;;; that, in those words. Which, follows from the impls of the table that
;;; are written for the type, as rustc goes through them: for each step of
;;; the auto-deref, and for a method that takes `self` a reference to each
;;; step as well.
;;;
;;; It is said so here only where it is sure that Rust has no such method.
;;; That is sure of a method that only traits give, where the table says
;;; that the type implements none of them; and of any other name where the
;;; type is one of the program's own, whose methods are all in sight. A type
;;; of the library has methods that are not carried out here, and of one of
;;; those this compiler says in its own words that it found none.

(defun method-givers (name)
  "The traits that have a method called NAME, each with how the method takes
`self`, or :POINTER where that is a pointer to a `Self`, `self: Rc<Self>`:
((trait . self-kind) ...). Those of the program are among them; and
those of the library, which declare the methods that are not carried out here
as well."
  (let ((givers '()))
    (dolist (trait (all-traits))
      (let ((method (gethash name (trait-methods trait))))
        (when (and method (tmethod-self-kind method))
          (push (cons trait (if (getf (cdr (tmethod-item method)) :self-pointer)
                                :pointer
                                (tmethod-self-kind method)))
                givers))))
    (nreverse givers)))

(defun selves-of (chain self-kind)
  "The types that the `Self` of a method may be, where it is called on a
receiver that derefs through CHAIN: each step, which is borrowed for a method
that takes `&self` or `&mut self`; for one that takes `self`, each step
and then a `&` and a `&mut` to it, as rustc tries them; and for one that takes
a pointer, what each pointer among them points at."
  (if (eq self-kind :pointer)
      (loop for (step next) on chain
            when (and next (or (eq (type-head step) :box) (rc-inner step))) collect next)
      (loop for step in chain
            collect step
            unless (member self-kind '(:ref :mut))
              collect (list :ref nil step) and collect (list :ref t step))))

(defun own-type-p (ty)
  "Is TY a struct or an enum of the program's own, or a trait object of
traits of its own: a type whose methods are all in sight?"
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:adt (not (library-symbol-p (second ty))))
      (:dyn (notany #'library-symbol-p (second ty))))))

(defun surely-no-method-p (chain name)
  "Is it sure that Rust has no method NAME for a receiver that derefs through
CHAIN, no method having been found for it here? Not where the table says
that some step implements a trait which has one, or may: the method is one
that is missing here. Nor where a step is a type of the program's of which
it is not known yet whether it has a `Deref` of its own. And
of a name that no trait gives every type, only where every step is the
program's own, or a reference: the library's types have methods of their own
that are not carried out."
  (flet ((implemented-p (trait selves)
           (cl:some (lambda (self) (not (eq (implements self trait) :no))) selves)))
    (and (loop for (trait . self-kind) in (method-givers name)
               never (implemented-p trait (selves-of chain self-kind)))
         (notany (lambda (step)
                   (and (own-type-p step) (not (own-deref step))
                        (implemented-p (std-trait "Deref") (list step))))
                 chain)
         (if (gethash name *library-trait-fns*)
             ;; (an iterator has a `cmp`, a `max` and an `eq` of its own)
             (not (and (iterator-uses-up-p name)
                       (implemented-p (std-trait "Iterator") chain)))
             (every (lambda (step)
                      (or (ref-type-p step) (own-type-p step)
                          ;; (what these have takes no `self`: `Rc::clone(&rc)`)
                          (eq (type-head step) :box) (rc-inner step)
                          ;; (a type parameter where it is written: what
                          ;; its bounds promise is all that it has)
                          (and *as-written* (parameter-type-p step))))
                    chain)))))

(defun only-by-deref-p (ty name)
  "Is it sure that the type TY of the library's has no function NAME, because
that is one of what TY dereferences to: `trim`, of a String?"
  (let ((next (method-deref ty)))
    (and next
         (library-method-arity next name)
         (not (library-method-arity ty name)))))

(defun bounds-unmet-of (self trait)
  "What the impls of TRAIT that are written for the type SELF ask of it and
do not get: a list of (subject trait args). An impl is written for a type
whatever its bounds say: `impl<T: Clone> Clone for Vec<T>` is, for a Vec of
anything. Where more than one is written for it, `[T]: ToOwned` and `T:
ToOwned`, rustc says nothing of what either asks."
  (let* ((unmet '())
         (written (remove-if-not (lambda (impl) (heading-fits-p impl self nil))
                                 (trait-impls trait))))
    (dolist (impl (if (cdr written) '() written) (nreverse unmet))
      (let* ((bindings (matched-params (timpl-self-type impl) self))
             ;; (a parameter of the impl that the type says nothing of: the
             ;; B of `impl<A: PartialEq<B>, B> PartialEq<&B> for &A`)
             (open (loop for name in (timpl-params impl)
                         unless (assoc name bindings :test #'string=)
                           collect (cons name (fresh)))))
        (dolist (bound (timpl-bounds impl))
          (when (every (lambda (name) (assoc name bindings :test #'string=))
                       (params-named-in (bound-subject bound)))
            (let ((of (subst-params (bound-subject bound) bindings))
                  (with (mapcar (lambda (arg) (subst-params arg (append bindings open)))
                                (bound-args bound))))
              (when (eq (implements of (bound-trait bound) with) :no)
                (push (list of (bound-trait bound) with) unmet)))))))))

(defun method-bounds-unmet (chain name &optional by-path)
  "Why a receiver that derefs through CHAIN has no method NAME, where an impl
that would give it one is written for its type and asks what the type has
not got: a list of (SUBJECT TRAIT ARGS SELF OF), in which `SUBJECT:
TRAIT<ARGS>` is what is not met and `SELF: OF` the impl that asks it. An
iterator has its methods through a `&mut` to it as well (`impl<I: Iterator>
Iterator for &mut I`), so what is not one lacks that, where the name is one
of an iterator's (ITERATOR-USES-UP-P), or `into_iter`, which every iterator
has. BY-PATH: of a method that is named by the path of its type, for which
rustc tries the type and a `&` and a `&mut` to it, however the method takes
what it is called on: so a `next` is an iterator's there as well."
  (let ((unmet '()))
    (flet ((unmet (subject trait args self of)
             (pushnew (list subject trait args self of) unmet :test #'equal)))
      (loop for (trait . self-kind) in (method-givers name)
            do (dolist (self (selves-of chain (if by-path :value self-kind)))
                 (loop for (subject asked args) in (bounds-unmet-of self trait)
                       do (unmet subject asked args self trait))))
      (when (or (iterator-uses-up-p name)
                (string= name "into_iter")
                (and by-path (string= name "next")))
        (let ((iterator (std-trait "Iterator")))
          (dolist (step chain)
            (when (eq (implements step iterator) :no)
              (unmet step iterator nil (list :ref t step) iterator))))))
    (nreverse unmet)))

(defun receiver-as-declared (recv)
  "How rustc writes the type RECV where it says that the type has no method
of some name at all: a struct or an enum that has type parameters, with
those as it declares them (`Shelf<T>`, of a `Shelf<u8>`); any other type as
it is. NIL where that cannot be written here: of a type of the library's
with parameters, which may be more than are ever written (`VecDeque<T, A>`),
and of one that is declared with lifetimes, whose names are not kept."
  (let ((ty (prune recv)))
    (case (type-head ty)
      (:adt (cond ((null (cddr ty)) (type-said ty))
                  ((library-symbol-p (second ty)) nil)
                  (t (let* ((adt (find-adt (second ty)))
                            (item (and adt (adt-item adt))))
                       (and item
                            (eql (getf (cdr item) :lifetimes) 0)
                            (format nil "~A<~{~A~^, ~}>" (adt-name adt)
                                    (mapcar #'first (getf (cdr item) :generics))))))))
      ((:option :result :std) nil)
      (t (type-said ty)))))

(defun no-method-error (node recv-type name chain)
  "The error that rustc reports of NODE, a call of the method NAME on a
receiver of the type RECV-TYPE, which derefs through CHAIN, where it is sure
that the type has no such method (SURELY-NO-METHOD-P). NIL where the type
cannot be written as rustc writes it there: see RECEIVER-AS-DECLARED.

Of a method that was called by the path of its type (METHOD-BY-PATH) it is
the type that is said to have no such function, where its name stands."
  (let* ((by-path (named-by-path node))
         (recv (prune (if by-path (second by-path) recv-type)))
         (place (if by-path (name-loc (third by-path)) (name-loc node)))
         (what (if by-path "associated function or constant" "method"))
         (said (type-said recv))
         (kind (type-kind-word recv))
         (*as-rustc-names* t))
    (flet ((none (written &rest keys)
             (apply #'loc-error place
                    (format nil "no ~A named `~A` found for ~A `~A` in the current scope"
                            what name kind written)
                    :code "E0599" keys)))
      (cond
        ;; a number that nothing has given a type yet has the methods of
        ;; none of the types that it may be
        ((and (not by-path) (literal-type-p recv))
         (loc-error place
                    (format nil "can't call method `~A` on ambiguous numeric type `~A`" name said)
                    :code "E0689"))
        ;; what a `for` goes through, asked for what an iterator does
        ((and (not by-path)
              (iterator-uses-up-p name)
              (implements-p recv (std-trait "IntoIterator")))
         (none said :label (format nil "`~A` is not an iterator" said)
                    :notes (list (list "help: call `.into_iter()` first"))))
        (t
         (let ((unmet (method-bounds-unmet chain name (and by-path t))))
           (if (null unmet)
               (let ((written (if (and by-path (eq (type-head recv) :vec))
                                  (type-said-of-path recv)
                                  (receiver-as-declared recv))))
                 (and written
                      (none written :label (format nil "~A not found in `~A`" what
                                                   (if by-path (type-said-of-path recv) said)))))
               (let* ((traits (remove-duplicates (mapcar #'second unmet)))
                      (trait (first traits))
                      (own (find-if (lambda (bound) (equal (resolve (first bound)) (resolve recv)))
                                    unmet))
                      ;; the one trait that is asked, and asked of the type
                      ;; itself, may have its own way of saying so
                      (spoken (and own (null (cdr traits))
                                   (notany (lambda (v) (eq (tv-kind v) :any)) (type-vars-in recv))))
                      (words (and spoken (first (trait-words trait "message" recv (third own)))))
                      (label (and words (first (trait-words trait "label" recv (third own))))))
                 (loc-error
                  place
                  (if words
                      (fill-words words recv trait (third own))
                      (format nil "the ~A `~A` exists for ~A `~A`, but its trait bounds ~
                                   were not satisfied"
                              what name kind said))
                  :code "E0599"
                  :label (if label
                             (fill-words label recv trait (third own))
                             (format nil "~A cannot be called on `~A` due to unsatisfied ~
                                          trait bounds"
                                     what said))
                  :notes (list (list (format nil "the following trait bounds were not ~
                                                  satisfied:~{~%`~A`~%which is required by `~A`~}"
                                             (loop for (subject asked args self of) in unmet
                                                   collect (format nil "~A: ~A" (type-said subject)
                                                                   (trait-said asked args subject))
                                                   collect (format nil "~A: ~A" (type-said self)
                                                                   (trait-said of nil self)))))))))))))))

(defun impl-bounds-error (node recv-type name unmet &optional (what "method") (at (name-loc node)))
  "The error that rustc reports of NODE, a call of the method NAME on a
receiver of the type RECV-TYPE, where the library has such a method in an
impl block that asks of the type what it has not got: UNMET, a list of
BOUND (see IN-A-BLOCK-THAT-FITS). Each is said by what is the reason for it,
as an unmet bound is anywhere: a Vec of what is not compared is not compared.
WHAT is what rustc calls the thing where it is no method: a function that is
called by the path of its type. AT is where the name stands."
  (let* ((recv (prune recv-type))
         (said (type-said recv))
         (*as-rustc-names* t))
    (loc-error
     at
     (format nil "the ~A `~A` exists for ~A `~A`, but its trait bounds were not satisfied"
             what name (type-kind-word recv) said)
     :code "E0599"
     :label (format nil "~A cannot be called on `~A` due to unsatisfied trait bounds" what said)
     :notes (list (list (format nil "the following trait bounds were not satisfied:~{~%~A~}"
                                (loop for bound in unmet
                                      collect (unmet-bound-said (bound-subject bound)
                                                                (bound-trait bound)
                                                                (bound-args bound)))))))))

(defun unmet-bound-said (subject trait args)
  "`SUBJECT: TRAIT<ARGS>`, which is not met, as rustc lists it under a method
that is not there for it: by its reason, and then by itself where that is
another type's failing."
  (flet ((said (subject trait args)
           (format nil "`~A: ~A`" (type-said subject) (trait-said trait args subject))))
    (multiple-value-bind (of leaf with) (unmet-leaf subject trait args)
      (if (and (eq leaf trait) (equal (resolve of) (resolve subject)))
          (said subject trait args)
          (format nil "~A~%which is required by ~A" (said of leaf with) (said subject trait args))))))

(defun require-index-mut (place how at)
  "PLACE is `base[index]`, and what it names is about to be assigned to (HOW
is :ASSIGN) or borrowed to be changed (:BORROW): that takes IndexMut of what
is indexed, as the table has it. Where the impl is one of the program's, its
`index_mut` is what the backend calls, and is noted. Where there is none,
rustc says so at AT, once the types of the body are right: a map is read by
`map[key]`, and nothing is written through it."
  (let ((of (info place :indexed))
        (by (info place :index-by))
        (trait (std-trait "IndexMut")))
    (when by
      (let ((impl (find-if (lambda (impl)
                             (and (not (built-in-impl-p impl))
                                  (could-unify (timpl-self-type impl) (timpl-self-type by))
                                  (could-unify (first (timpl-args impl)) (first (timpl-args by)))))
                           (impls-of trait (timpl-self-type by)))))
        (when impl
          ;; (which of those made from a generic one it is)
          (unify (timpl-self-type impl) (timpl-self-type by))
          (unify (first (timpl-args impl)) (first (timpl-args by)))
          (setf (info place :index-mut-impl) (gethash "index_mut" (timpl-methods impl))))))
    (when of
      (destructuring-bind (subject . index-type) of
        (once-types-hold
          (when (eq (implements subject trait (list index-type)) :no)
            (let ((said (type-said subject)))
              (keep-move-errors
               (list (loc-error
                      at
                      (format nil (ecase how
                                    (:assign "cannot assign to data in an index of `~A`")
                                    (:borrow "cannot borrow data in an index of `~A` as mutable"))
                              said)
                      :code (ecase how (:assign "E0594") (:borrow "E0596"))
                      :label (ecase how (:assign "cannot assign") (:borrow "cannot borrow as mutable"))
                      :notes (list (list (format nil "trait `IndexMut` is required to modify ~
                                                      indexed content, but it is not ~
                                                      implemented for `~A`"
                                                 said)))))))))))))

(defun say-no-deref-mut (ty how at)
  "What TY, a type with a `Deref` of the program's and no `DerefMut`, leads to
is to be changed, as for REQUIRE-INDEX-MUT: say so AT that place, as rustc does."
  (let ((said (type-said ty)))
    (once-types-hold
      (keep-move-errors
       (list (loc-error
              at
              (format nil (ecase how
                            (:assign "cannot assign to data in dereference of `~A`")
                            (:borrow "cannot borrow data in dereference of `~A` as mutable"))
                      said)
              :code (ecase how (:assign "E0594") (:borrow "E0596"))
              :label (ecase how (:assign "cannot assign") (:borrow "cannot borrow as mutable"))
              :notes (list (list (format nil "trait `DerefMut` is required to modify ~
                                              through a dereference, but it is not ~
                                              implemented for `~A`"
                                         said)))))))))

(defun require-deref-mut (call how at)
  "What CALL, a `Deref::deref(&place)` that the compiler wrote, gives is about
to be assigned to or borrowed to be changed, as for REQUIRE-INDEX-MUT: so it is
the type's `deref_mut` that is called, and rustc says so at AT if it has none."
  (let* ((ty (info call :own-deref))
         (sig (nth-value 1 (own-deref ty t)))
         (lent (first (third call))))
    (if sig
        (setf (second lent) t
              (ty-of lent) (list :ref t ty)
              (info call :fsig) sig
              (ty-of call) (fsig-ret sig))
        (say-no-deref-mut ty how at))))

(defun require-index-mut-through (expr how at)
  "EXPR is about to be assigned to (HOW is :ASSIGN) or borrowed to be
changed (:BORROW), which rustc would say at AT. Wherever it goes through
`x[i]`, that takes IndexMut of what is indexed: and what is indexed is then
borrowed to be changed itself, whatever was to be done with the element. The
same goes for a `Deref` of the program's, which takes DerefMut."
  (loop
    (case (car expr)
      (:field (setf expr (second expr)))
      (:index (require-index-mut expr how at)
       (setf expr (second expr)
             how :borrow
             at (expr-start expr)))
      (:unary
       (unless (eq (second expr) :deref) (return))
       (setf expr (third expr))
       (when (info expr :own-deref)
         (require-deref-mut expr how at)
         (setf expr (lent-to-deref expr)
               how :borrow
               at (expr-start expr))))
      (t (return)))))

(defparameter *asked-of-a-range-value* '("is_empty" "start" "end" "into_inner" "clone" "hash")
  "The methods that a range has as the value it is, and not as an iterator.")

(defun receiver-step (recv-type self-type)
  "The step of the auto-deref of RECV-TYPE that a method of SELF-TYPE was found
at: which is one of them, or what the last of them is lent as (METHOD-DEREF)."
  (let ((chain (deref-chain recv-type)) (self (resolve self-type)))
    (or (find self chain :key #'resolve :test #'equal)
        (let ((view (method-deref (car (last chain)))))
          (and view (equal (resolve view) self) (car (last chain))))
        (first chain))))

(defun index-by-name-p (recv-type name args)
  "Is a call of the method NAME with ARGS, on a value of RECV-TYPE that no
method was found for, what Rust writes as an index: `map.index(\"a\")`?"
  (and (member name '("index" "index_mut") :test #'string=)
       (= (length args) 1)
       (trait-in-scope-p (std-trait (if (string= name "index") "Index" "IndexMut")))
       (cl:some (lambda (step) (may-implement-p step (std-trait "Index"))) (deref-chain recv-type))))

(defun check-index-by-name (node expected recv recv-type mut index)
  "NODE, a method call that is INDEX-BY-NAME-P, is `&recv[index]` from here on,
or `&mut recv[index]` where MUT: what an index asks of the types, and of what
is borrowed and changed, is then asked of this as well."
  (let ((place (list :index recv index)))
    (setf (gethash place *locs*) (node-loc node)
          (car node) :ref
          (cdr node) (list mut place))
    (let ((*checked-receiver* (cons recv recv-type)))
      (check-expr node expected))))

(defun check-method-call (node expected recv name targs args)
  (setf (info node :args-checked) nil
        recv (as-it-was-written node 1))
  (let ((recv-type (cond ((eq (car *checked-receiver*) recv) (cdr *checked-receiver*))
                         ;; `(1..n).map(..)`: the range is gone through here;
                         ;; `(1..n).is_empty()` asks the value
                         ((member name *asked-of-a-range-value* :test #'string=) (check-expr recv))
                         (t (check-expr recv (gone-through recv)))))
        (targs (mapcar #'resolve-type-argument targs))
        (by-path (named-by-path node)))
    ;; (`i64::pow(2, 40)`: a number that is given to a method by the path of
    ;; its type is of that type, whatever it might have been)
    (when (and by-path (literal-type-p recv-type) (could-unify recv-type (second by-path)))
      (unify recv-type (second by-path)))
    (let ((open (type-vars-in recv-type)))
      (when open (settle-iterators open)))
    ;; (after a mistake that has been said, what a value is may be anybody's
    ;; guess, and so is what is called on it: rustc says nothing more of it)
    (when (and *tainted*
               (let ((inner (peel recv-type))) (and (tv-p inner) (eq (tv-kind inner) :any))))
      (dolist (arg args) (check-expr arg))
      (return-from check-method-call (fresh)))
    (multiple-value-bind (callee self-type lent)
        (let ((*call-site* (cons node targs)))
          (lookup-method node recv-type name targs expected))
      (when (and (null callee) (index-by-name-p recv-type name args))
        (return-from check-method-call
          (check-index-by-name node expected recv recv-type (string= name "index_mut") (first args))))
      (unless callee
        ;; there is no such method, and SELF-TYPE is the error that says so:
        ;; the call is of nothing, and what it gives is anybody's guess.
        ;; (After a mistake in a name it may be no mistake of the program's:
        ;; what a trait that was not found would have given.)
        (if (name-at-fault-p)
            (unless *dropped* (setf *dropped* self-type))
            (say-kept self-type))
        (dolist (arg args) (check-expr arg))
        (return-from check-method-call (unknown-after-fault)))
      ;; (what a Deref of the program's leads to is called on what that gives)
      (let ((through (put-through-derefs node 1 recv-type
                                         (receiver-step recv-type self-type))))
        (unless (eq through recv)
          (setf recv through
                recv-type (ty-of through))))
      (let* (             ;; (`impl Tally for &Grid`: the reference is what it takes)
             (self-kind (or lent (fsig-self-kind callee))))
        (when (eq self-kind :mut)
          (let ((problem (if (or (and (ref-type-p self-type) (eq self-type (prune recv-type)))
                                 ;; (`cow.to_mut()`, of the Cow and not of what is behind it)
                                 (and (cow-inner (prune recv-type)) (cow-inner self-type)))
                             ;; `impl Read for &[u8]`: it is the reference itself that
                             ;; changes, so that is what has to be mutable
                             (place-problem recv)
                             ;; (`rc.clone_from(&other)`, of the Rc as well)
                             (reach-problem recv (and (pointee self-type) self-type)))))
            (when problem
              (rust-error node "cannot call `.~A()`, which needs `&mut self`: ~A" name problem)))
          (require-index-mut-through recv :borrow (expr-start recv)))
        (settle-by-receiver callee)
        (check-args node args (fsig-params callee) (format nil "method `~A`" name)
                    (fsig-conv callee)
                    (wanted-arguments (fsig-params callee) (fsig-ret callee) expected))
        (settle-use callee)
        (when (fsig-emit callee) (settle-by-wanted callee expected))
        (require-provided callee (name-loc node))
        (setf (info node :callee) callee
              (info node :self-type) self-type
              (info node :self-kind) self-kind)
        (fsig-ret callee)))))

(defcheck (:method-call recv name targs args)
  ;; a range is an iterator here, and has forgotten its ends by the time it
  ;; is one: `contains` is answered where the range is written
  (if (and (eq (car recv) :range) (string= name "contains") (= (length args) 1))
      (check-range-contains node recv (first args))
      (check-method-call node expected recv name targs args)))

;;; ------------------------------------------------------------------
;;; Fields and indexing

(defun field-home (base-type chain name)
  "The type whose field NAME `base.NAME` is, BASE being of BASE-TYPE: the first
that its auto-deref, CHAIN, comes to which has one that may be named here; or else the
first that has one, or the first that there is."
  (let ((stops (remove-if (lambda (step) (or (member (type-head step) '(:ref :box)) (pointee step)))
                          chain)))
    (flet ((has-p (ty private-too)
             (if (eq (type-head ty) :tuple)
                 (let ((i (parse-integer name :junk-allowed t)))
                   (and i (< i (length (cdr ty)))))
                 (let ((adt (adt-of ty)))
                   (and adt (eq (adt-kind adt) :struct)
                        (find name (adt-fields adt) :key #'field-name :test #'string=)
                        (or private-too (not (field-private-p adt name))))))))
      (or (find-if (lambda (ty) (has-p ty nil)) stops)
          (find-if (lambda (ty) (has-p ty t)) stops)
          (first stops)
          (peel base-type)))))

(defun no-field-error (node base-type name method)
  "NODE names the field NAME of a value of BASE-TYPE, which has none; METHOD:
what it has is a method of that name. (rustc has a number for each.)"
  (let ((said (type-said base-type)))
    (multiple-value-bind (code message label)
        (cond ((or (numeric-type-p base-type) (member (prune base-type) '(:bool :char)))
               (values "E0610" (format nil "`~A` is a primitive type and therefore doesn't have ~
                                            fields" said)))
              (method
               (values "E0615" (format nil "attempted to take value of method `~A` on type `~A`"
                                       name said)
                       "method, not a field"))
              (t (values "E0609" (format nil "no field `~A` on type `~A`" name said)
                         "unknown field")))
      (say-kept (loc-error (name-loc node) message :code code :label label))
      (unknown-after-fault))))

(defcheck (:field base name)
  (let* ((base (as-it-was-written node 1))
         (base-type (check-expr base))
         (chain (deref-chain base-type))
         (inner (progn (check-derefs-end (expr-start base) chain)
                       (prune (field-home base-type chain name)))))
    (put-through-derefs node 1 base-type inner)
    (cond ((open-type-p inner)
           (rust-error node "type annotations needed: the type of this value must be known to access `.~A`" name))
          ((eq (type-head inner) :tuple)
           (let ((i (parse-integer name :junk-allowed t)))
             (cond ((and i (< i (length (cdr inner))))
                    (setf (info node :tuple-index) i)
                    (nth i (cdr inner)))
                   (t (no-field-error node base-type name nil)))))
          (t
           (let* ((adt (adt-of inner))
                  (field (and adt (eq (adt-kind adt) :struct)
                              (find name (adt-fields adt) :key #'field-name :test #'string=))))
             (cond (field
                    (when (field-private-p adt name)
                      (coded-error (name-loc node) "E0616" "field `~A` of struct `~A` is private"
                                   name (adt-name adt)))
                    (setf (info node :field) field)
                    (field-type field))
                   (t (no-field-error node base-type name
                                      (and adt (gethash name (adt-methods adt)))))))))))

;;; ------------------------------------------------------------------
;;; Indexing
;;;
;;; `base[index]` is the trait Index, and what is indexed by what is the
;;; table's to say (docs/adr/0021): the library's types have their impls in
;;; src/library/std.rs, as a program's have theirs. What the checker adds is
;;; what rustc does around the trait: it tries the base as it is and then
;;; what it leads to; one impl for the base says what the index is to be,
;;; and what that impl asks of it is asked when it is known.

(defun index-steps (ty)
  "The types that `[]` is tried on for a base of the type TY, in order: TY
as it is, and then what each reference, Box, Rc and guard of it leads to, and
each type with a `Deref` of the program's; and a type parameter that a bound
promises one, where it is written (PROMISED-TARGET)."
  (deref-chain ty))

(defun written-index-type (index &optional hint)
  "The type of INDEX, what is written between the brackets of `base[..]`,
which is checked here. A range that is written there is of the type that its
ends make it, `2..` a `RangeFrom` of what the 2 is: it says which part is
meant, and is neither gone through nor kept. HINT: what an index is to be,
where that is known."
  (if (eq (car index) :range)
      (destructuring-bind (lo hi inclusive) (cdr index)
        (let* ((of (fresh))
               (name (written-range-name lo hi inclusive))
               (sym (adt-sym (gethash name *builtin-types*))))
          (when lo (check-expr lo of))
          (when hi (check-expr hi of))
          (if (or lo hi) (list :adt sym of) (list :adt sym))))
      (check-expr index nil hint)))

(defun index-method (node subject index-type)
  "Note at NODE, `base[index]` on SUBJECT by an impl of the program's, the
`index` of that impl: of the one for an index of the type INDEX-TYPE, which
it settles."
  (let* ((impl (find-if (lambda (impl)
                          (and (not (built-in-impl-p impl))
                               (could-unify (timpl-self-type impl) subject)
                               (could-unify (first (timpl-args impl)) index-type)))
                        (impls-of (std-trait "Index") subject)))
         (method (and impl (gethash "index" (timpl-methods impl)))))
    (when method
      (unify (timpl-self-type impl) subject)
      (unify (first (timpl-args impl)) index-type)
      ;; (a range that is written there is a value to an `index` of the program's,
      ;; which is handed it: see the check of a RANGE)
      (let ((index (third node)) (ty (prune index-type)))
        (when (and (eq (car index) :range) (range-type-p ty))
          (setf (info index :adt) (adt-of ty)
                (ty-of index) ty)))
      (setf (info node :index-impl) method
            (info node :index-by) impl))))

(defun note-library-index (node subject index-type)
  "Note at NODE, `base[index]` on SUBJECT, one of the library's types, by an
index of the type INDEX-TYPE, how it is carried out, for the backend: the
types are known by now. A row or a text by a range is a part of it; a map
and a queue have their own ways; anything else is an element of a row."
  (let* ((subject (prune subject))
         (index-type (prune index-type))
         (index (third node))
         (text (and (member subject '(:str :string :os-string)) t)))
    (cond ((map-type-p subject) (setf (info node :map-index) (list subject index-type)))
          ((deque-type-p subject) (setf (info node :deque-index) t))
          ;; (an index that is no range is a place in a row: of text, it is
          ;; what REQUIRE-INDEX refuses)
          ((or (range-type-p index-type) (bounds-item index-type))
           (setf (info node :slice) (if text :str :vec))
           (unless (eq (car index) :range)
             ;; by a range that is a value of its own
             (when (range-type-p index-type) (note-range-struct index-type))
             (setf (info node :sliced-by) index-type))))))

(defun require-index (node subject index-type)
  "Once the types are settled: say so if SUBJECT is not indexed by a value
of the type INDEX-TYPE, at NODE, which is `base[index]`. rustc points at the
index where the base has no impl for it, or where it is no index of a row or
of text; and at the whole of NODE for anything else that the impl asks of
it (`String: Borrow<{integer}>`, of a map). True if something was said."
  (let ((trait (std-trait "Index")))
    (when (eq (implements subject trait (list index-type)) :no)
      (let ((reason (nth-value 1 (unmet-leaf subject trait (list index-type)))))
        (say-unmet (expr-start (if (member reason (list trait (std-trait "SliceIndex")))
                                   (third node)
                                   node))
                   subject trait (list index-type)))
      t)))

(defun check-index (node base index)
  "NODE is `BASE[INDEX]`. => the type of what it names."
  (let ((base-type (if (eq (car *checked-receiver*) base)
                       (cdr *checked-receiver*) ; (it was `base.index(..)`)
                       (check-expr base)))
        (trait (std-trait "Index"))
        (subject nil)
        (fitting nil))
    ;; the first of the base's layers that has an impl of Index at all
    (dolist (ty (index-steps base-type))
      (let ((impls (operator-impls trait ty)))
        (cond ((and (eq impls :unknown) (tv-p ty))
               ;; (after a mistake that has been said, what the base is may be
               ;; anybody's guess, and rustc says nothing more of it)
               (when *tainted*
                 (written-index-type index)
                 (return-from check-index (unknown-after-fault)))
               (rust-error node "type annotations needed: the type of this value must be known ~
                                 to index it"))
              ;; (a type parameter where it is written: by the impl that a
              ;; bound promises it, `C: Index<usize, Output = T>`)
              ((and (eq impls :unknown) *as-written* (parameter-type-p ty))
               (let ((promised (promised-impls trait ty)))
                 (when promised
                   (setf subject ty
                         fitting promised)))
               ;; (one that is promised no Index and is promised a Deref: what
               ;; it points at is tried, the next of the steps)
               (when (or fitting (not (promised-target ty)))
                 (return)))
              ((eq impls :unknown) (return))
              (impls
               (setf subject ty
                     fitting impls)
               ;; (an array is indexed by whatever its row is)
               (when (eq (type-head ty) :array)
                 (let* ((row (list :slice (second ty)))
                        (its (operator-impls trait row)))
                   (when (and (consp its) (notevery #'built-in-impl-p its))
                     (setf subject row
                           fitting its))))
               (return)))))
    (flet ((by-impl (impl actual)
             ;; IMPL is the one for SUBJECT and this index: what it takes is
             ;; what the index is to be. ACTUAL: the index's type, where it
             ;; was checked to find IMPL.
             (multiple-value-bind (wanted none written) (operator-types impl subject nil)
               (declare (ignore none))
               (if actual
                   (unify wanted actual)
                   (coerce-operand index (written-index-type index wanted) wanted))
               ;; (the index says what the impl's own parameters are: a
               ;; number that nothing gave a type is the usize that a row is
               ;; indexed by)
               (dolist (bound (timpl-bounds impl))
                 (settle-by-impl (bound-trait bound) (funcall written (bound-subject bound))
                                 (mapcar written (bound-args bound))))
               ;; an index that nothing says the type of is a place, where
               ;; SUBJECT is indexed by places
               (let ((by (prune wanted)))
                 (when (and (tv-p by) (eq (tv-kind by) :any)
                            (not (eq (implements subject trait (list :usize)) :no)))
                   (unify by :usize)))
               (put-through-derefs node 1 base-type subject)
               (setf (info node :indexed) (cons subject wanted))
               (cond ((require-index node subject wanted)
                      (unknown-after-fault))
                     (t
                      (if (built-in-impl-p impl)
                          (defer (note-library-index node subject wanted))
                          (index-method node subject wanted))
                      ;; (and again when everything is known, if it is not yet)
                      (defer (require-index node subject wanted))
                      (funcall written
                               (cdr (assoc "Output" (timpl-assoc impl) :test #'string=))))))))
      (cond ((null fitting)
             ;; an impl that is written for the base, of which the base does
             ;; not meet what it asks: rustc says what is not met, at the
             ;; whole of it, a map of keys that are not Eq or not Hash. With
             ;; no impl at all it is no type to index
             (let* ((actual (written-index-type index))
                    (asked (find-if (lambda (ty)
                                      (and (not (eq (operator-impls trait ty) :unknown))
                                           (find-if (lambda (impl)
                                                      (heading-fits-p impl ty (list actual)))
                                                    (trait-impls trait))))
                                    (index-steps base-type))))
               (if asked
                   (say-unmet (expr-start node) asked trait (list actual))
                   (say-kept (loc-error (node-loc node)
                                        (format nil "cannot index into a value of type `~A`"
                                                (type-said base-type))
                                        :code "E0608"))))
             (unknown-after-fault))
            ((null (cdr fitting)) (by-impl (first fitting) nil))
            (t
             ;; several impls: the index says which. The library's for a row is
             ;; for an index of any type, and asks more of it than its heading
             ;; says: so one of the program's goes before it, `impl<T>
             ;; Index<Id> for [T]`, unless nothing says what the index is
             (let* ((actual (written-index-type index))
                    (for-it (flet ((fits-p (impl) (heading-fits-p impl subject (list actual))))
                              (or (and (not (open-type-p actual))
                                       (find-if (lambda (impl)
                                                  (and (not (built-in-impl-p impl)) (fits-p impl)))
                                                fitting))
                                  (find-if #'fits-p fitting)))))
               (cond (for-it (by-impl for-it actual))
                     (t (say-unmet (expr-start index) subject trait (list actual))
                        (unknown-after-fault)))))))))

(defcheck (:index base index)
  (check-index node (as-it-was-written node 1) index))

;;; ------------------------------------------------------------------
;;; Operators

(defun orderable-p (ty)
  "Can values of TY be compared with `<`? Yes if it is PartialOrd."
  (let ((ty (prune ty)))
    (implements-p ty (std-trait "PartialOrd") (list ty))))

(defun unknown-after-fault ()
  "The type of an expression of which it has been said that it has none: what
it was to be is anybody's guess, and so is what is wrong with the rest of the
body because of it, of which nothing is said (CONSEQUENCE-P)."
  (unless *tainted* (setf *tainted* :fault))
  (fresh))

(defun type-described (ty)
  "The type TY as rustc names one that was expected, or found: in backticks;
but a number that nothing has given a type yet in words."
  (let ((known (prune ty)))
    (cond ((and (tv-p known) (eq (tv-kind known) :int)) "integer")
          ((and (tv-p known) (eq (tv-kind known) :float)) "floating-point number")
          (t (format nil "`~A`" (type-said ty))))))

(defun say-operand-mismatch (node expected actual &optional (at (expr-start node)))
  "Say that NODE, what is on the right of an operator, is of the type ACTUAL
where EXPECTED is taken: as rustc says it, E0308 where the operand begins, or
AT. The body is gone on with."
  (say-kept (loc-error at "mismatched types"
                       :code "E0308"
                       :label (format nil "expected ~A, found ~A"
                                      (type-described expected) (type-described actual)))))

(defun coerce-operand (node actual expected &optional (at (expr-start node)))
  "As COERCE-TO, for what is on the right of an operator, NODE: but where it
does not fit, that is said as rustc says it (SAY-OPERAND-MISMATCH), and the
body is gone on with. => true if it fits."
  (let ((thrown (catch 'mismatch
                  (let ((*mismatch-thrown* t))
                    (coerce-to node actual expected))
                  nil)))
    (when thrown (say-operand-mismatch node (first thrown) (second thrown) at))
    (not thrown)))

(defun scalar-type-p (ty)
  "Is TY a number, a bool or a char? Two of those that are compared are of
one type: rustc holds them to that before it asks any trait."
  (let ((ty (prune ty)))
    (or (numeric-type-p ty) (and (member ty '(:bool :char)) t))))

(defun same-kind-of-number-p (l r)
  "Are L and R both types of integer, or both of float?"
  (let ((l (prune l)) (r (prune r)))
    (or (and (int-type-p l) (int-type-p r))
        (and (float-type-p l) (float-type-p r)))))

(defun operator-not-carried (node op left right assign)
  "The table has an impl for the operator OP at NODE, and nothing here says
how it is carried out: of a `dyn Trait` whose trait asks its implementors
for the operator, as a default method has `self`, there is no one way."
  ;; (of a type parameter, in a body that is only checked as written, nothing
  ;; is compiled: each instance has its own way)
  (when (and *as-written*
             (or (type-has-params-p left) (and right (type-has-params-p right))))
    (return-from operator-not-carried nil))
  (rust-error node "`~A` ~:[of~;between~] `~A`~@[ and `~A`~] is not something that clrust can compile"
              (operator-said op assign) right (type-string left)
              (and right (type-string right))))

(defun settle-operator (node op left right result assign)
  "The body that the operator OP at NODE is in has been gone through, and
the types of what is on its two sides are known as far as they will be. Say
so if the table has no impl for them. And where they have turned out to be
something that the backend does not write the operator for, as it does for
numbers, find what carries it out, which was not to be known where the
operator is written: RESULT is what was taken to come of it then."
  (unless (require-operator node op left right assign)
    (unless (or (info node :op-method) (info node :op) (info node :library-op)
                (and (primitive-operand-p (peel left))
                     (or (null right) (primitive-operand-p (peel right)))))
      (let ((rule (note-operator node op left right assign)))
        (cond ((null rule) (operator-not-carried node op left right assign))
              ((and (fsig-p rule) (not assign))
               (must-unify node result (fsig-ret rule))))))))

(defun check-unary-operator (node op operand hint)
  "`-x` or `!x`: the method of the trait Neg or Not, of the type that X is of
as it is. A method of the program's is called; for a number the backend
writes it. What the table has no impl for is said as rustc says it, now or
once the type is known. => the type of what comes of it."
  (let* ((as-it-is (check-expr operand nil hint))
         (ty (peel as-it-is))
         (method (and (not (primitive-operand-p ty)) (operator-method op as-it-is))))
    (when (and (eq op :neg) (eq (car operand) :lit-int))
      (let ((entry (assoc operand *int-literals*))) (when entry (setf (third entry) node))))
    (cond (method                       ; your `impl Neg`, `impl Not`
           (setf (info node :op-method) method)
           (fsig-ret method))
          ((require-operator node op as-it-is) (unknown-after-fault))
          (t (defer (settle-operator node op as-it-is nil ty nil))
             ty))))

(defcheck (:unary op operand)
  (ecase op
    (:neg (check-unary-operator node op operand (numeric-hint expected)))
    (:not (check-unary-operator node op operand
                                (and expected (not (eq (type-head (prune expected)) :ref))
                                     expected)))
    (:deref
     (let ((ty (prune (check-expr (as-it-was-written node 2)))))
       (case (type-head ty)
         ((:ref :ptr) (third ty))
         (:box (second ty))
         (t (cond
              ((pointee ty))
              ;; a type of the program's that says what it points at
              ((multiple-value-bind (to sig) (own-deref ty)
                 (when to
                   (let ((written (third node)))
                     (push (cons 2 written) (info node :written))
                     (setf (third node) (deref-call written ty sig))
                     to))))
              ;; a String is the str that it holds, a Vec is its slice
              ((deref-target ty))
              ;; a type parameter, where it is written: what a bound says it
              ;; points at, `T: Deref<Target = u8>`
              ((promised-target (unpinned ty)))
              ((tv-p ty)
                (rust-error node "type annotations needed: cannot dereference a value of unknown type"))
              (t
               (coded-error (expr-start node) "E0614" "type `~A` cannot be dereferenced"
                            (type-said ty))
               (unknown-after-fault)))))))))

(defcheck (:ref mut operand &optional raw)
  (let* ((x (and expected (prune expected)))
         (inner (check-expr operand nil (and (ref-type-p x)
                                             ;; (no expression is a `Lid<dyn Shape>`)
                                             (not (holds-unsized-p (third x)))
                                             (third x)))))
    (when mut
      (let ((problem (and (place-expr-p operand) (place-problem operand))))
        (when problem (not-to-be-changed node operand problem :borrow)))
      (require-index-mut-through operand :borrow (expr-start node)))
    (list :ref mut inner)))

(defun sequence-type-p (ty)
  (member (type-head ty) '(:vec :array :slice)))

(defun held-comparable-p (l r)
  "May what one Vec, array or slice holds, of the type L, be compared for
equality with what another holds, of the type R? What is of one type may;
and so may a String and a &str, and two rows of things that may, each
borrowed or not: a `Vec<String>` is equal to a `Vec<&str>`, and a
`Vec<Vec<u8>>` to a `Vec<&[u8]>`."
  (let ((l (prune l)) (r (prune r)))
    (if (could-unify l r)
        (unify l r)
        (let ((bare-l (prune (peel l))) (bare-r (prune (peel r))))
          (or (and (member bare-l '(:str :string)) (member bare-r '(:str :string)))
              (and (sequence-type-p bare-l) (sequence-type-p bare-r)
                   (comparable-p bare-l bare-r)))))))

(defun comparison-hint (ty)
  "What TY, the type of the left of an `==`, says of the type of the right:
the same, but that what a Vec, an array or a slice on the right holds is its
own to say, as it is for rustc. The impl of PartialEq for a Vec of one thing
and a Vec of another asks that the one thing compares with the other, and the
table answers that when both are known (CHECK-COMPARISON): a `vec![\"a\"]`
is compared with a Vec<String>, and a `vec![1u32]` with a Vec<Feet> where the
program has an `impl PartialEq<u32> for Feet`. And of a struct or an enum of
the program's, or a reference to one, nothing is said."
  (let ((ty (prune ty)))
    (case (if (own-type-p (peel ty)) :own (type-head ty))
      (:own (fresh))
      ((:vec :slice) (list (car ty) (fresh)))
      (:array (list :array (fresh) (third ty)))
      (:ref (list :ref (second ty) (comparison-hint (third ty))))
      (t ty))))

(defun comparable-p (l r &optional (equality t))
  "May a value of the type L be compared with one of the type R, both with
their references taken off? Settles what that says about the two types. A
String compares with a str, a PathBuf with a Path, and an OsString with an
OsStr or a str; and, for EQUALITY, a Vec, an array and a slice of things that
compare do so in any pairing (but two arrays are of one length)."
  (let ((l (prune l)) (r (prune r)))
    (or (and (member l '(:str :string)) (member r '(:str :string)))
        (and (member l '(:path :path-buf)) (member r '(:path :path-buf)))
        (and (member l '(:os-str :os-string)) (member r '(:os-str :os-string :str :string)))
        (and (member l '(:str :string)) (member r '(:os-str :os-string)))
        (and equality
             (sequence-type-p l)
             (sequence-type-p r)
             (or (not (and (eq (car l) :array) (eq (car r) :array)))
                 (eql (third l) (third r)))
             (held-comparable-p (second l) (second r)))
        ;; a VecDeque, with a Vec, an array or a slice on its right
        (and equality
             (deque-type-p l)
             (member (type-head r) '(:vec :array :slice))
             (comparable-p (peel (third l)) (peel (second r))))
        (unify l r))))

(defun note-comparison (node op left right)
  "Note at NODE, a comparison of a LEFT with a RIGHT, the method of the
program's that carries it out, where it is one: the `eq` of its `impl
PartialEq<R> for L`, or the `partial_cmp` of its `impl PartialOrd<R> for L`;
or the method that OP itself is, where the impl writes that again, which is
then noted as answering for OP as it is (COMPARISON-METHOD). What two
references refer to is what is compared, and what two boxes hold: unless the
program has an impl for the types as they are, `impl PartialEq<R> for &L`."
  (unless (info node :cmp-method)
    (flet ((try (left right)
             (multiple-value-bind (method as-it-is) (comparison-method op left right)
               (when method
                 (setf (info node :cmp-method) method
                       (info node :cmp-as-it-is) as-it-is)
                 t))))
      (or (loop for l = (prune left) then (prune (third l))
                for r = (prune right) then (prune (third r))
                thereis (and (not (tv-p r)) (try l r))
                while (and (ref-type-p l) (ref-type-p r)))
          (try (peel left) (peel right))))))

(defun settle-comparison (trait left right final)
  "The body that a comparison of a LEFT with a RIGHT is in has been gone
through, and it was not to be told where the comparison is written which impl
of TRAIT answers for it. If one impl and no other is written for the two
types as they are known now, they are what it is written for. If several
still are and this is the last call, FINAL, then nothing else in the body
says what the two are, and they are taken to be of one type. => true when
there is no more to find out."
  (let ((both (remove-if-not (lambda (impl) (heading-fits-p impl left (list right)))
                             (trait-impls trait))))
    (cond ((null both) t)
          ((null (cdr both)) (settle-by-impl trait left (list right)) t)
          (final (unify left right) t)
          (t nil))))

(defun check-comparison (node op lhs rhs &key (at (node-loc node)) (mismatch-at (expr-start rhs))
                                              (unlike-at mismatch-at))
  "`a == b`, `a < b` and their kind, at NODE: the `eq` of PartialEq, or the
`partial_cmp` of PartialOrd, of the type that A is of as it is, with the type
of B for the trait's own argument. `&a == &b` asks for an `impl PartialEq<&B>
for &A`, which the library has where A has one for B. Which impl it is, the
table says, as it does for `a + b` (CHECK-OPERATOR, docs/adr/0021):

- nothing compares a value of the type of A: that is said;
- one impl does: B is to be what it takes;
- several do: the one among them that takes the type of B, if that is one;
  none, and that is said; and where the types are not known well enough to
  tell yet, the table is asked again when the body has been gone through.

A number, a bool or a char that is compared with another of those is of the
type that the other is of: rustc holds them to that before it asks any trait,
and says so where they are not.

`assert_eq!(a, b)` is checked here too, as the `a == b` that it is. AT is the
place where what there is to say of the two types is said, MISMATCH-AT where
it is said that B is not what the one impl takes, and UNLIKE-AT that a number
is not a bool: those are the operator's and where B begins, unless given.
=> the types of A and B as they are, two values."
  (let* ((trait (operator-trait op))
         (left (check-expr lhs))
         (fitting (operator-impls trait left)))
    (flet ((by-impl (impl right)
             (let ((wanted (operator-types impl left t right)))
               (if right
                   (unify wanted right)
                   (coerce-operand rhs (check-expr rhs nil wanted) wanted mismatch-at))
               ;; (and what the impl asks of its own type parameters, now
               ;; that what is on the right is known: a `Vec<u8>` is equal to
               ;; a `[{integer}; 2]` where a u8 is to the number, so that is a u8.
               ;; Where the body says only further on what the one or the
               ;; other holds, it is asked again when that has been read)
               (settle-by-impl trait left (list wanted))
               (when (or (type-vars-in left) (type-vars-in wanted))
                 (before-defaults (final)
                   (settle-by-impl trait left (list wanted))
                   (not (or (type-vars-in left) (type-vars-in wanted)))))
               (note-comparison node op left wanted)
               (defer (require-operator node op left wanted nil at))
               wanted)))
      (values
       left
       (cond ((null fitting)
              (let ((right (check-expr rhs)))
                (say-operator-unmet node op left right nil at)
                right))
             ((and (consp fitting) (null (cdr fitting)))
              (by-impl (first fitting) nil))
             (t
              (let ((right (check-expr rhs nil (if (member op '(:eq :ne))
                                                   (comparison-hint left)
                                                   left))))
                (when (and (scalar-type-p left) (scalar-type-p right) (not (unify left right)))
                  (say-operand-mismatch rhs left right unlike-at))
                (let* ((candidates (if (consp fitting) fitting (trait-impls trait)))
                       (both (remove-if-not (lambda (impl) (heading-fits-p impl left (list right)))
                                            candidates)))
                  (cond ((and (consp fitting) (null both))
                         (say-operator-unmet node op left right nil at))
                        ((and both (null (cdr both)))
                         (by-impl (first both) right))
                        (t
                         ;; not enough is known yet: of the type on the left,
                         ;; or of the type on the right where several impls
                         ;; would take it
                         (unless (and (scalar-type-p left) (scalar-type-p right))
                           (before-defaults (final)
                             (settle-comparison trait left right final)))
                         (defer (note-comparison node op left right)
                                (require-operator node op left right nil at)))))
                right)))))))

(defun check-operator (node op lhs rhs expected assign)
  "`a + b`, `a << b`, `a += b` and their kind: the method of a trait of
`std::ops`, of the type that A is of as it is, with the type of B for the
trait's own argument: `&a + &b` asks for an `impl Add<&B> for &A`. Which impl
that is, the table says (docs/adr/0021):

- nothing implements the trait for the type of A: that is said;
- one impl does: B is to be what it takes, as an argument is what a function
  takes, and what comes of the operator is the impl's `Output`;
- several do: the one among them that takes the type of B, if that is one;
  none, and that is said; and where the types are not known well enough to
  tell yet, two numbers are taken to be of one type, as they have to be, and
  the table is asked again when the body has been gone through.

How it is carried out is noted at NODE for the backend (NOTE-OPERATOR). =>
the type of what comes of it; with ASSIGN the operator is `+=` or one of its
kind, and nothing comes of it."
  (let* ((trait (operator-trait op assign))
         (shift (member op '(:shl :shr)))
         (left (if assign (check-expr lhs) (check-expr lhs nil (numeric-hint expected))))
         (l (peel left))
         (fitting (operator-impls trait left)))
    ;; (`n += 1` assigns to a number; of anything else it is a method that
    ;; borrows what is on its left to change it)
    (when assign (check-assignable node lhs (if (primitive-operand-p l) :assign :borrow)))
    (flet ((by-impl (impl right)
             ;; IMPL is the one for the two: RIGHT is what it takes
             (multiple-value-bind (wanted output) (operator-types impl left t right)
               (if right
                   (unify wanted right)
                   (coerce-operand rhs (check-expr rhs nil wanted) wanted))
               (let ((rule (note-operator node op left wanted assign)))
                 (unless rule (operator-not-carried node op left wanted assign))
                 (defer (require-operator node op left wanted assign))
                 (if (fsig-p rule) (fsig-ret rule) output)))))
      (cond
        ((null fitting)
         (say-operator-unmet node op left (check-expr rhs) assign)
         (unknown-after-fault))
        ((and (consp fitting) (null (cdr fitting)))
         (by-impl (first fitting) nil))
        (t
         (let* ((right (check-expr rhs nil (and (not shift) (if assign (prune left) l))))
                (r (peel right))
                (candidates (if (consp fitting) fitting (trait-impls trait)))
                (both (remove-if-not (lambda (impl) (heading-fits-p impl left (list right)))
                                     candidates)))
           (cond
             ((and (consp fitting) (null both))
              (say-operator-unmet node op left right assign)
              ;; (rustc says of two numbers that they are not of one type, as well)
              (when (and (not shift) (same-kind-of-number-p l r))
                (say-operand-mismatch rhs l r))
              (unknown-after-fault))
             ((and both (null (cdr both)))
              (by-impl (first both) right))
             (t
              ;; not enough is known to tell which impl it is
              (let ((method (and (not (and (primitive-operand-p l) (primitive-operand-p r)))
                                 (operator-method op left :r right :assign assign))))
                (cond (method           ; your `impl Add<R> for L`
                       (setf (info node :op-method) method)
                       (defer (require-operator node op left right assign))
                       (fsig-ret method))
                      (t
                       (let ((again (remove-if-not
                                     (lambda (impl) (heading-fits-p impl left (list right)))
                                     both)))
                         (cond ((and again (null (cdr again))
                                     (not (and (primitive-operand-p l) (primitive-operand-p r))))
                                ;; (looking for a method has settled which it is)
                                (by-impl (first again) right))
                               (t
                                ;; (two numbers are of one type, one of them
                                ;; behind a `&` or not. A `&str` is added to a
                                ;; String or to a Cow, and to no other `&str`)
                                (unless (or shift
                                            (and again
                                                 (notany (lambda (impl)
                                                           (or (heading-fits-p impl right (list right))
                                                               (heading-fits-p impl r (list r))))
                                                         (trait-impls trait)))
                                            (unify l r))
                                  (unless (require-operator node op left right assign)
                                    (type-mismatch rhs l r)))
                                (defer (settle-operator node op left right l assign))
                                l))))))))))))))

(defcheck (:binary op lhs rhs)
  (progn
    (case op
      ((:and :or) (check-expr lhs :bool) (check-expr rhs :bool) :bool)
      ((:eq :ne :lt :gt :le :ge) (check-comparison node op lhs rhs) :bool)
      (t (check-operator node op lhs rhs expected nil)))))

;;; ------------------------------------------------------------------
;;; Assignment

(defun check-assignable (node lhs &optional (how :assign))
  "LHS is what NODE assigns to: it has to be a place that may be changed.
HOW: see REQUIRE-INDEX-MUT-THROUGH."
  (unless (place-expr-p lhs)
    (rust-error node "invalid left-hand side of assignment"))
  (let ((problem (place-problem lhs)))
    (when problem (not-to-be-changed node lhs problem :assign)))
  (require-index-mut-through lhs how (expr-start node)))

(defcheck (:assign lhs rhs)
  (cond ((equal lhs '(:path ("_") nil))
         (check-expr rhs)
         (setf (info node :discard) t))
        (t
         (let ((ty (check-expr lhs)))
           (check-assignable node lhs)
           (check-expr rhs ty))))
  :unit)

(defcheck (:op-assign op lhs rhs)
  (check-operator node op lhs rhs nil t)
  :unit)
