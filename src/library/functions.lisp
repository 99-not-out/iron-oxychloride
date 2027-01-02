;;;; functions.lisp -- the functions of the library that its own Rust
;;;; declares (docs/adr/0025, 0026): where each is kept, how one is found for
;;;; a call, and what a call of it becomes.
;;;;
;;;;     impl<T> Vec<T> {
;;;;         #[lisp = "vec-push"]
;;;;         pub fn push(&mut self, value: T);
;;;;         pub fn clear(&mut self);
;;;;     }
;;;;
;;;; is in src/library/std/vec.rs, and declare.lisp reads it when the compiler
;;;; is built. Such a function is an FSIG or a GFN, as a program's is: a call
;;;; of it is checked by what checks a call of a program's function, and what
;;;; it lends is read from its signature. What it has that a program's has
;;;; not is no body. A call of `push` is a call of the runtime's VEC-PUSH with
;;;; the same arguments, which the declaration says; and a call of `clear` is
;;;; the form that a function here makes, which is written under the path of
;;;; `clear` (DEFEMIT):
;;;;
;;;;     (defemit "std::vec::Vec::clear" ((elt "T")) (v)
;;;;       (if (needs-drop-p elt) `(vec-clear-dropping ,v ...) `(vec-clear ,v)))
;;;;
;;;; Of a closure that it is given, such a function says with `#[drops]` that
;;;; the closure is its own from then on, to call and to drop, and with
;;;; `#[keeps]` that what it gives holds it as well: `LazyLock::new(|| ..)`.
;;;;
;;;; A function that has a body in the library's text has neither, and is
;;;; compiled for each set of types that a program calls it with, as a generic
;;;; function of a program's is.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; What a call becomes

(defstruct (emitter (:constructor make-emitter (function asks)))
  function                              ; given the types that the call settled, and then the forms
                                        ; of the arguments, the receiver's first: => the form
  asks                                  ; the type parameters of the declaration that it asks the
                                        ; types of, by their names; "Self" is the type itself
  declared)                             ; true once a declaration has been found for it

(defvar *emitters* (make-hash-table :test 'equal)
  "What a call becomes of a function of the library's that has no body, and
whose declaration does not name one function of the runtime's: the path of
the function => an EMITTER.")

(defparameter *families*
  (flet ((those (test) (mapcar #'string-downcase (remove-if-not test *int-types*))))
    (list (cons "{integer}" (those #'int-type-p))
          (cons "{signed}" (those #'int-signed-p))
          (cons "{unsigned}" (those (complement #'int-signed-p)))
          (cons "{float}" '("f32" "f64"))
          (cons "{atomic}"
                (loop for name in '("I8" "I16" "I32" "I64" "Isize" "U8" "U16" "U32" "U64" "Usize")
                      collect (format nil "std::sync::atomic::Atomic~A" name)))))
  "The types that are declared alike, by a macro in the library's text, and
that an emitter is written for all at once: the path `{integer}::pow` is that
of `i8::pow` and of eleven more.")

(defun paths-of (path)
  "The paths that PATH stands for: itself, or one for each type of the family
that it begins with."
  (let ((family (assoc-if (lambda (name) (eql 0 (search name path))) *families*)))
    (if family
        (loop for type in (cdr family)
              collect (concatenate 'string type (subseq path (length (car family)))))
        (list path))))

(defun set-emitter (paths function asks)
  (dolist (path (mapcan #'paths-of (if (listp paths) (copy-list paths) (list paths))))
    (setf (gethash path *emitters*) (make-emitter function asks))))

(defun settled-type (call name)
  "The type that the type parameter NAME of a declaration is at CALL, a call
of the function declared: what an emitter is given first. `Self` is the type
that the function is a method of."
  (let ((binding (assoc name call :test #'string=)))
    (unless binding
      (error "an emitter asks what `~A` is, and its declaration has no such type parameter: ~
              it has~{ `~A`~}"
             name (mapcar #'car call)))
    (resolve (cdr binding))))

(defmacro defemit (path (&rest types) lambda-list &body body)
  "What a call becomes of the function of the library's that is declared at
PATH, a string, or of each of those at the paths of a list or of a family
(PATHS-OF): BODY makes the form, from the forms of the arguments, which
LAMBDA-LIST names, the receiver's first. TYPES are (VARIABLE NAME): the
variable is what the type parameter called NAME in the declaration is at the
call, and \"Self\" what the function is a method of.

A constant that the library declares is written the same way, as a function
of nothing: what BODY gives is its value."
  (let ((call (gensym "CALL")))
    `(set-emitter ',path
                  (lambda (,call ,@lambda-list)
                    (declare (ignorable ,call))
                    (let ,(loop for (variable name) in types
                                collect `(,variable (settled-type ,call ,name)))
                      ,@body))
                  ',(mapcar #'second types))))

(defun same-emitter (path &rest paths)
  "A call of each of the functions of the library's at PATHS becomes what a
call of the one at PATH does, which has its emitter already."
  (let ((emitter (or (gethash (first (paths-of path)) *emitters*)
                     (error "nothing says what a call of ~A becomes" path))))
    (set-emitter paths (emitter-function emitter) (emitter-asks emitter))))

(defun dropping-call (type function dropping &rest forms)
  "A call of the runtime's FUNCTION with FORMS, which throws values of the
type TYPE away; or of DROPPING, where those have to be dropped: it is told
how, after its other arguments (see DROP-DESCRIPTOR)."
  (if (needs-drop-p type)
      `(,dropping ,@forms ',(drop-descriptor type))
      `(,function ,@forms)))

(defvar *emitted-at* nil
  "While the form of a call of one of the library's functions is made: the
node that the function is named in, or NIL if that is not known.")

(defun refuse-call (fmt &rest args)
  "Refuse the call whose form is being made, which cannot be made."
  (error (loc-error (and *emitted-at* (name-loc *emitted-at*)) (apply #'format nil fmt args))))

(defun not-carried-out (what)
  "Refuse a use of WHAT that Rust compiles, and that nothing here makes a
form of."
  (refuse-call "~A is in Rust's library, and clrust does not carry it out yet" what))

(defun runtime-function (name where)
  "The function of the runtime's that a declaration names, `#[lisp = NAME]`:
it has to be one that compiled code may call, by the runtime's own package or
by RUST, which has what a Lisp program may call as well."
  (dolist (package '(:clrust.runtime :rust)
                   (rust-error where "`#[lisp = ~S]` names no function that the runtime exports"
                               name))
    (multiple-value-bind (symbol status) (find-symbol (string-upcase name) (find-package package))
      (when (eq status :external) (return symbol)))))

;;; ------------------------------------------------------------------
;;; Where they are kept, and how one is found

(defvar *library-methods* (make-hash-table :test 'equal)
  "The functions that the library's own text declares in an `impl` of a
type: (KIND . NAME) => the candidates, each an FSIG or a GFN for a `Self` of
its own. KIND is what Lisp calls that kind of type: see TYPE-KIND-NAME.")

(defun type-kind-name (ty)
  "What Lisp calls the kind of type that TY is, as a declaration writes it
after `#[lisp = `: \"hash-map\" for a (:std hash-map K V), \"duration\" for
:duration, \"vec\" for a (:vec T), \"ordering\" for the enum that Lisp makes.
NIL for a type that is not known yet."
  (let ((ty (prune ty)))
    (cond ((keywordp ty) (string-downcase (symbol-name ty)))
          ((atom ty) nil)
          ((eq (car ty) :ptr) (if (second ty) "mut-ptr" "const-ptr"))
          ((member (car ty) '(:std :adt))
           ;; (that of a type that is declared in full: see DECLARE-LIBRARY)
           (or (get (second ty) 'kind-name) (string-downcase (symbol-name (second ty)))))
          (t (string-downcase (symbol-name (car ty)))))))

(defvar *kind-paths* (make-hash-table :test 'equal)
  "What Lisp calls a kind of type => the path that the library declares it
at, as a string: \"vec\" => \"std::vec::Vec\". A type of the language's is
its name, \"u8\", \"str\"; and a slice and an array, which no path names,
are \"slice\" and \"array\".")

(defvar *kind-lifetimes* (make-hash-table :test 'equal)
  "What Lisp calls a kind of type => how many lifetimes its declaration has.")

(defun declare-library-method (self name entry)
  "ENTRY, an FSIG or a GFN, is the function NAME that the library declares
for the type SELF."
  (let* ((key (cons (type-kind-name self) name))
         (others (remove-if (lambda (other) (equal (entry-self-type other) self))
                            (gethash key *library-methods*))))
    (setf (gethash key *library-methods*) (append others (list entry)))))

(defun method-deref (ty)
  "Where a method that the type TY has not, and no trait gives it, is looked
for next: the type that TY dereferences to, as the library's `impl Deref` for
it says, where that is the same value when the program runs; and the slice
that an array is. It is the last step of the auto-deref. What a slice has is
declared once, for `[T]`, and a Vec and an array find it there."
  (let ((ty (prune ty)))
    (case ty
      (:string :str)
      (:path-buf :path)
      (:os-string :os-str)
      (:c-string :c-str)
      (t (and (member (type-head ty) '(:vec :array))
              (list :slice (second ty)))))))

;;; (LIBRARY-METHOD, which finds one for a type, is with INHERENT-METHOD in
;;; src/check/generics.lisp: it finds the same for a type of a program's.)

(defvar *library-constants* (make-hash-table :test 'equal)
  "The constants that the library's own text declares: the path of each,
`std::f64::consts::PI` or `f64::MAX`, => (TYPE . VALUE).")

(defun library-constant (segs)
  "The constant of the library's that the path SEGS names, as FOLD-PATH has
made it => (values type value). NIL of one that is declared for its name
alone, `#[unsupported]`."
  (let* ((owner (car (last segs 2)))
         (name (car (last segs)))
         (entry (or (gethash (format nil "~{~A~^::~}" segs) *library-constants*)
                    ;; a type of the language's by whatever path: `i32::MAX`,
                    ;; `std::primitive::i32::MAX`
                    (and (cdr segs)
                         (type-name-keyword owner)
                         (or (null (cddr segs))
                             (equal (nth (- (length segs) 3) segs) "primitive"))
                         (gethash (format nil "~A::~A" owner name) *library-constants*)))))
    (when entry (values (car entry) (cdr entry)))))

(defun iterator-uses-up-p (name)
  "Is NAME a method that every iterator has, and that takes the iterator
itself, `self`? rustc looks among those for one that a `&mut` to the receiver
would have, when it says why a method is not there."
  (cl:some (lambda (entry)
             (eq :value (fsig-self-kind (if (gfn-p entry) (gfn-sig entry) entry))))
           (gethash (cons (type-kind-name (list :iter :unit)) name) *library-methods*)))

(defun library-method-arity (ty name)
  "How many arguments the function NAME takes that the library's own text
declares for the kind of type that TY is, what it is called on being one of
them: NIL where it declares none. (Those of one name for one kind of type
take as many.)"
  (let* ((kind (type-kind-name ty))
         (entry (and kind (first (gethash (cons kind name) *library-methods*)))))
    (and entry
         (length (fsig-all-params (if (gfn-p entry) (gfn-sig entry) entry))))))

(defun library-constant-of (type name)
  "The constant NAME that the library declares for the type TYPE alone, of
those that its name makes, `NonZero<u8>::MAX`; or for a type that is asked for
it by another name of it, `Self::ZERO` of a Duration. => (values type value)"
  (let ((entry (if (consp type)
                   (gethash (list (resolve type) name) *library-constants*)
                   (and type (gethash (function-path type name) *library-constants*)))))
    (when entry (values (car entry) (cdr entry)))))

(defun library-function (segs)
  "The function that the path SEGS names, as FOLD-PATH has made it, where
the library's own text declares it and it is made here: an FSIG or a GFN."
  (and (library-path-p segs)
       (let ((entry (gethash (format nil "~{~A~^::~}" (rest segs)) (crate-fns *std-crate*))))
         (and (or (fsig-p entry) (gfn-p entry)) (used-from-library entry)))))

(defun used-from-library (entry)
  "ENTRY, a function that the library declares, FSIG or GFN, is used in the
crate being compiled. => ENTRY"
  (when (fsig-drops (if (gfn-p entry) (gfn-sig entry) entry))
    (setf (crate-drops *crate*) t))     ; see drops.lisp
  entry)

(defvar *library-trait-fns* (make-hash-table :test 'equal)
  "The functions that a trait of the library gives whatever implements it, and
that are carried out here: the name of each => ((TRAIT . GFN) ...). Each is
declared in the trait, and is a function of whatever `Self` is, of which it
asks that it implement the trait: `Clone::clone` is `fn clone<Self:
Clone>(&Self) -> Self`. Which types those are is the table's to say
\(docs/adr/0021), and what a call becomes the function's in Lisp, by the type.")

(defun library-trait-fn (trait name)
  "The function NAME of TRAIT, a trait of the library's: a GFN, or NIL where
it is not carried out here."
  (cdr (assoc trait (gethash name *library-trait-fns*))))

;;; ------------------------------------------------------------------
;;; A call of one

(defun emitter-for-use (gfn bindings self node)
  "What makes the form of one call of GFN, a function of the library's that
has no body, at NODE: BINDINGS is what its type parameters are at that call."
  (let ((emit (gfn-emit gfn)))
    (and emit
         (let ((call (if self (acons "Self" self bindings) bindings)))
           (lambda (&rest forms)
             (let ((*emitted-at* node)) (apply emit call forms)))))))

(defun in-line-p (callee)
  "Is CALLEE, what a call is of, a function of the library's whose call is a
form in line, and no call of a function that is compiled from Rust?"
  (and (fsig-p callee) (fsig-emit callee) t))
