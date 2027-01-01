;;;; declare.lisp -- the standard library's own Rust, read when the compiler
;;;; is built
;;;;
;;;; src/library/std.rs declares what the library has that is said in Rust:
;;;; its traits, the types of its own that are ordinary structs, and which of
;;;; its types implement which of its traits (docs/adr/0021). This file reads
;;;; it, as the last thing that building the compiler does: everything that a
;;;; declaration calls is loaded by then, and so is what reads a program.

(in-package :clrust.compiler)

(defparameter *library-file*
  (macrolet ((beside-this-file ()
               (namestring (merge-pathnames "std.rs"
                                            (or *compile-file-truename* *load-truename*)))))
    (beside-this-file))
  "The file that declares what the standard library has in Rust itself.")

(defparameter *library-source*
  (with-open-file (in *library-file* :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in))))
  "The text of src/library/std.rs as it was when the compiler was loaded: the
root of the crate `std`, which declares its modules. The file of each is
read as that of a program's module is, when the declaration is come to.")

(defmacro with-library-declarations (&body body)
  "BODY declares what the library's own Rust has: in the crate `std`, with
nothing to undo, and with src/library/std.rs as what a message is about
where it is not about the file of a module. The inference variables that it
makes are its own, and so are the macros that its text defines: those that no
declaration keeps are gone with it, and not carried in every image."
  `(let ((*crate* *std-crate*)
         (*tvs* '())
         (*node-types* (make-hash-table :test 'eq))
         (*node-info* (make-hash-table :test 'eq))
         (*undo-log* '())
         (*warnings* '())
         (*source-text* *library-source*)
         (*source-name* "src/library/std.rs")
         (*line-offset* 0)
         (*macro-scope* '())
         (*macro-exports* '())
         (*macros-by-glob* '())
         (*macros-handed-on* '())
         (*macros-defined* '())
         (*names-used* '())
         (*macro-items* '())
         (*crate-names* '())
         (*macros-ahead* '())
         (*modules-in-doubt* '())
         (*objects* nil))
     ,@body))

(defun read-library ()
  "The items of the library's Rust, with those of its modules, each placed
in the module that it is in: what FLATTEN-MODULES gives for a program. The
second value is the `use` declarations among them.

std.rs is the file of `std`, as a program's `chart.rs` is the file of its
module `chart`: so the file of `std::ops` is std/ops.rs beside it, where
that of `chart::axis` would be chart/axis.rs."
  (let ((*library-text* t)
        (*source-file* (pathname *library-file*))
        (*module-names* (list "std"))
        (*module-home* (cons (folder-of (pathname *library-file*)) "std"))
        (*module-files* '()))
    (flatten-modules (parse-program *library-source*))))

(defun library-module (&rest names)
  "The module of the library at the path NAMES from the crate `std`, if it
declares one there."
  (let ((module (crate-root *std-crate*)))
    (dolist (name names module)
      (let ((binding (and module (gethash (cons :type name) (module-items module)))))
        (setf module (and binding
                          (eq (binding-kind binding) :module)
                          (binding-key binding)))))))

(defun lisp-own-p (item)
  "Is ITEM, a struct, an enum or a trait of the library's text, one that Lisp
says the meaning of? It is declared for its name, its parameters and its
variants, `#[lisp = \"hash-map\"] pub struct HashMap<K, V>;`, so that a path
can name it."
  (and (attr-named (getf (cdr item) :attrs) "lisp") t))

;;; ------------------------------------------------------------------
;;; A mistake in the library's text
;;;
;;; All of them are found before any is said, as far as one does not hide
;;; another: the compiler is not built with any, and building it once for
;;; each would be slow going.

(defvar *library-mistakes* '()
  "What was found wrong with the library's own Rust while it was declared:
RUST-COMPILE-ERRORs, the latest first.")

(defmacro do-library-items ((item items) &body body)
  "DO-ITEMS, but what is wrong with one item is kept, and the next is gone
on with."
  `(do-items (,item ,items)
     (handler-case (progn ,@body)
       (rust-compile-error (e) (push e *library-mistakes*)))))

(defun report-library-mistakes ()
  "Signal what was found wrong with the library's text, if anything was."
  (when *library-mistakes*
    (let ((mistakes (reverse (shiftf *library-mistakes* '()))))
      (error "~D mistake~:P in the library's own Rust, src/library/std.rs and std/:~%~%~{~A~%~}"
             (length mistakes) mistakes))))

;;; ------------------------------------------------------------------
;;; The types that Lisp says the meaning of
;;;
;;; `#[lisp = \"hash-map\"] pub struct HashMap<K, V>;` declares a name and
;;; its parameters, and types.lisp says what a HashMap<K, V> is: (:std
;;; hash-map K V). The two are held to each other here, both ways: a
;;; declaration has to name a type that Lisp has by that name of Lisp's, with
;;; as many parameters; and each type that Lisp has is declared somewhere.

(defun lisp-type-name (ty)
  "What Lisp calls the kind of type that TY is: see TYPE-KIND-NAME."
  (type-kind-name ty))

(defparameter *lisp-types-of-the-language*
  '("vec" "option" "result" "box" "string" "formatter" "fmt-error" "parse-int-error"
    "parse-float-error" "never" "iter")
  "The types of the library's that the compiler knows by itself, and no table
lists (RESOLVE-PATH-TYPE): each by its name of Lisp's.")

(defun check-lisp-own-type (item claimed)
  "ITEM declares a type that Lisp says the meaning of: hold the declaration
to what Lisp says. => the name of Lisp's that it claims, noted in CLAIMED."
  (let* ((plist (cdr item))
         (module (item-module item))
         (said (second (attr-named (getf plist :attrs) "lisp")))
         (binding (gethash (cons :type (key-name (getf plist :name))) (module-items module)))
         (path (library-path binding))
         (shown (format nil "~{~A~^::~}" path))
         (n (length (getf plist :generics))))
    (flet ((resolved (count)
             (let ((*tainted* nil) (*move-errors* :signal))
               (resolve-path-type
                (list :t-path path (loop repeat count collect (list :t-infer)))))))
      (unless said
        (rust-error item "`#[lisp]` on a type says which of Lisp's it is: `#[lisp = \"...\"]`"))
      (let* ((ty (resolved n))
             (name (lisp-type-name ty)))
        (unless (string= name said)
          (rust-error item "`~A` is declared as Lisp's `~A`, and it is `~A` there" shown said name))
        ;; as many parameters as Lisp has for it, and no fewer
        (when (handler-case (progn (resolved (1+ n)) t)
                (rust-compile-error () nil))
          (rust-error item "`~A` is declared with ~D type parameter~:P, and Lisp has more for it"
                      shown n))
        ;; an enum that Lisp makes has the variants that are declared
        (let ((adt (and (consp (prune ty)) (eq (car (prune ty)) :adt)
                        (get (second (prune ty)) 'adt))))
          (when (and adt (eq (car item) :enum))
            (let ((declared (mapcar (lambda (variant) (getf variant :name)) (getf plist :variants)))
                  (known (mapcar #'variant-name (adt-variants adt))))
              (unless (and (subsetp declared known :test #'string=)
                           (subsetp known declared :test #'string=))
                (rust-error item "the variants of `~A` are declared as ~{~A~^, ~}, and Lisp has ~
                                  ~{~A~^, ~}"
                            shown declared known)))))
        (setf (gethash name claimed) t)
        (note-kind-path name (rest path) item)
        ;; `HashMap<K, V, S = RandomState>`
        (when (cl:some #'third (getf plist :generics))
          (setf (get (second (prune ty)) 'argument-defaults)
                (let ((*module* module))
                  (loop for (nil nil default) in (getf plist :generics)
                        collect (and default (resolve (resolve-type default)))))))
        name))))

(defun check-lisp-types-declared (claimed in-rust)
  "Every type that Lisp has for the library is declared in the library's
text: CLAIMED has the names of Lisp's that a declaration gave, and IN-RUST
the names of the structs and enums that are declared in full."
  (flet ((want (name what)
           (unless (gethash name claimed)
             (push (make-condition 'rust-compile-error
                                   :message (format nil "Lisp has ~A `~A` for the library, and ~
                                                         nothing in the library's text declares ~
                                                         it with `#[lisp = ~S]`"
                                                    what name name))
                   *library-mistakes*))))
    (dolist (row *std-generics*)
      (want (string-downcase (symbol-name (first row))) "the generic type"))
    (dolist (row *opaque-types*)
      (want (string-downcase (symbol-name (car row))) "the type"))
    (dolist (name *lisp-types-of-the-language*)
      (want name "the type"))
    (maphash (lambda (name adt)
               (unless (member name in-rust :test #'string=)
                 (want (string-downcase (symbol-name (adt-sym adt))) "the struct or enum")))
             *builtin-types*)))

;;; ------------------------------------------------------------------
;;; The functions that the library's text declares (docs/adr/0025, 0026)
;;;
;;; A function with no body is the library's own to carry out, and a call of
;;; it is a form in line: of the function of the runtime's that the
;;; declaration names, `#[lisp = "vec-push"]`, or the form that an emitter
;;; makes (DEFEMIT, in functions.lisp), which is found by the path of the
;;; function. One that has a body is a template, as a generic function of a
;;; program's is, whether it has type parameters or not: it is compiled for
;;; each set of types that a program calls it with, and with the program.

(defun note-kind-path (kind names item)
  "The kind of type that Lisp calls KIND is declared by ITEM at the path NAMES,
from the crate `std`."
  (setf (gethash kind *kind-lifetimes*) (getf (cdr item) :lifetimes))
  (setf (gethash kind *kind-paths*)
        (if (and (cdr names) (null (cddr names)) (string= (first names) "primitive"))
            (second names)
            (format nil "std~{::~A~}" names))))

(defun function-path (self name)
  "The path of the function NAME that the library declares for the type
SELF: `std::vec::Vec::push`, `str::len`, `slice::len`. It is what an emitter
is written under."
  (let ((kind (type-kind-name self)))
    (format nil "~A::~A" (or (gethash kind *kind-paths*) kind) name)))

(defun declared-emitter (member path type-params)
  "What makes the form of a call of the fn MEMBER, which the library declares
at PATH with no body and with TYPE-PARAMS, its own and those of its `impl`: a
function of the types that the call settled and the forms of its arguments.
NIL where it is one that is not made here (SAID-IN-LISP-P)."
  (let ((named (attr-named (getf (cdr member) :attrs) "lisp"))
        (written (gethash path *emitters*)))
    (when (> (count "lisp" (getf (cdr member) :attrs) :key #'first :test #'equal) 1)
      (rust-error member "`~A` is said to be two functions of the runtime's" path))
    (when (and named written)
      (rust-error member "`~A` names a function of the runtime's, `#[lisp = ~S]`, and an ~
                          emitter is written for it as well"
                  path (second named)))
    (cond (named
           (let ((function (runtime-function (second named) member)))
             (lambda (call &rest forms)
               (declare (ignore call))
               `(,function ,@forms))))
          (written
           (setf (emitter-declared written) t)
           (dolist (name (emitter-asks written))
             (unless (or (string= name "Self") (member name type-params :test #'string=))
               (rust-error member "the emitter of `~A` asks what `~A` is, and the declaration ~
                                   has no such type parameter"
                           path name)))
           (emitter-function written)))))

(defun closure-kept (member)
  "For how long the fn MEMBER of the library's text keeps the closure that it
is given, if it does: the closure is then not dropped when the call is over
\(see WITH-CLOSURES-DROPPED). That is in what is asked of the closure's type.
:STATIC, where it is kept for as long as the program may run: `F: FnOnce() ->
T + Send + 'static`, of what a thread is started with. :SCOPE, where it is
kept until a scope of threads is over, `'scope`: see GIVEN-TO-A-THREAD, in
borrows.lisp. :OWN, where it is kept and no other thread is started with it,
as `LazyLock::new` keeps one: the declaration says so, `#[keeps]`."
  (let ((plist (cdr member)))
    (cond ((or (attr-named (getf plist :attrs) "keeps") (attr-named (getf plist :attrs) "drops"))
           :own)
          (t (loop for (name . bounds) in (getf plist :outlives)
                   do (when (find-if (lambda (param)
                                       (equal (second param) (list :t-path (list name) nil)))
                                     (getf plist :params))
                        (return (if (member "static" bounds :test #'equal)
                                    :static
                                    :scope))))))))

(defun refuse-own-borrow (of lent)
  "Refuse a call that takes a value of the type OF for the LENT that it lends,
where an `impl Borrow` of the program's says how. (A Cow lends what it
holds, and what goes by it looks there.)"
  (when (and (eq (type-head (prune of)) :adt)
             (not (cow-inner (prune of)))
             (not (equal (resolve of) (resolve lent))))
    (refuse-call "`~A` is to be taken for the `~A` that it lends by an `impl Borrow` of the ~
                  program's, and clrust does not carry that out yet"
                 (type-string of) (type-string lent))))

(defun asked-by-what-is-lent (bound call params forms bounds)
  "FORMS, the arguments of a CALL of a function of the library's with PARAMS for
the types of its parameters, one of whose BOUNDS is BOUND, a `K: Borrow<Q>`:
with the `&Q` that a map is asked for a key with as the runtime is to have it
\(ASKED-KEY-FORM). Where K lends by an `impl` of the program's what is no such
argument, the call is refused."
  (destructuring-bind (lent) (bound-args bound)
    (let ((key (subst-params (bound-subject bound) call))
          (wanted (subst-params lent call))
          (place (position (list :ref nil lent) params :test #'equal)))
      (unless place (refuse-own-borrow key wanted))
      (if place
          (loop with ordered = (find-if (lambda (other)
                                          (and (equal (bound-subject other) lent)
                                               (string= (trait-name (bound-trait other)) "Ord")))
                                        bounds)
                for form in forms
                for i from 0
                collect (if (= i place) (asked-key-form form key wanted (and ordered t)) form))
          forms))))

(defun seeing-emitter (emit sig bounds)
  "EMIT, of a function with the signature SIG whose type parameters have
BOUNDS, for the forms that it is handed: an argument that is asked for its
`AsRef<Path>`, `path: P` or the items of an `args: I`, is what that gives
(see SEEN-AS). What is asked for its `Borrow<Q>`, the keys of a map or the
items of a row, is at run time what it lends, but for a type of the program's
own that says otherwise: that is refused."
  (flet ((view-of (ty)
           ;; what a value of the type parameter TY is seen as, if it is
           ;; (`as_ref` itself is given what it is asked of)
           (let ((bound (and (eq (type-head ty) :param)
                             (not (equal ty '(:param "Self")))
                             (find-if (lambda (bound)
                                        (and (equal (bound-subject bound) ty)
                                             (string= (trait-name (bound-trait bound)) "AsRef")))
                                      bounds))))
             (and bound (first (bound-args bound))))))
    (let* ((params (fsig-all-params sig))
           (borrowed (remove "Borrow" bounds :test-not #'string=
                                             :key (lambda (bound) (trait-name (bound-trait bound)))))
           (emit (if borrowed
                     (lambda (call &rest forms)
                       (dolist (bound borrowed)
                         (setf forms (asked-by-what-is-lent bound call params forms bounds)))
                       (apply emit call forms))
                     emit))
           (seen (mapcar (lambda (param) (view-of (peel param))) params))
           ;; (what is gone through is handed over as it is: the runtime goes
           ;; through it, and looks at each)
           (through (loop for param in params
                          when (eq (type-head (peel param)) :iter)
                            append (remove-if-not #'view-of
                                                  (let ((item (second (peel param))))
                                                    (if (eq (type-head item) :tuple)
                                                        (rest item)
                                                        (list item)))))))
      (if (or through (cl:some #'identity seen))
          (lambda (call &rest forms)
            (dolist (item through)
              (let ((inner (peel (subst-params item call))))
                (when (eq (type-head inner) :adt)
                  (not-carried-out (format nil "going through what is `~A` and is taken for its `~A`"
                                           (type-string inner) (type-string (view-of item)))))))
            (apply emit call
                   (loop for form in forms
                         for param in params
                         for view in seen
                         collect (if view (seen-as form (subst-params param call) view) form))))
          emit))))

(defun library-signature (member path self-type generic)
  "The signature of the fn MEMBER of the library's text, declared at PATH for
the type SELF-TYPE, or in a module: with what the library says of it besides."
  (let ((sig (make-signature member path nil :self-type self-type :generic generic)))
    ;; (`impl Into<Box<dyn Error + Send + Sync>>`)
    (when (member :into (fsig-conv sig))
      (let ((error (list :box (trait-object-type (std-trait "Error")))))
        (setf (fsig-conv sig)
              (loop for how in (fsig-conv sig)
                    for param in (fsig-params sig)
                    collect (if (and (eq how :into) (equal param error)) :error-payload how)))))
    (setf (fsig-keeps sig) (closure-kept member)
          (fsig-drops sig) (cl:some #'dropped-type-in-p (cons (fsig-ret sig) (fsig-all-params sig))))
    sig))

(defun said-in-lisp-p (member path)
  "Does Lisp say what a call of the fn MEMBER becomes, which the library declares
at PATH with no body? If it does not, the declaration has to say why: the
function is known to be missing, and declared for its name, `#[unsupported]`; or
it is one of the conversions, `#[conversion]`, of which a call becomes what the two
types say, and is made sense of by itself (CONVERSION-SIGNATURE)."
  (flet ((marked (name) (attr-named (getf (cdr member) :attrs) name)))
    (let ((said (or (gethash path *emitters*) (marked "lisp")))
          (why (or (marked "unsupported") (marked "conversion"))))
      (cond ((and said why)
             (rust-error member "`~A` is marked `#[~A]`, and Lisp says what a call of it becomes"
                         path (first why)))
            ((not (or said why))
             (rust-error member "nothing says what a call of `~A` becomes: it has no body, names ~
                                 no function of the runtime's, `#[lisp = \"..\"]`, and no emitter ~
                                 is written for it" path)))
      (and said t))))

(defun declare-library-fn (member path self-type impl-params impl-bounds)
  "MEMBER is a fn of the library's text, declared at PATH: a function of the
type SELF-TYPE in an `impl` with the type parameters IMPL-PARAMS under
IMPL-BOUNDS, or a function of a module. => its FSIG or GFN; NIL where it is
one that is not made here."
  (multiple-value-bind (env own-params own-bounds) (generic-scope member)
    (declare (ignore env))
    (let* ((body (getf (cdr member) :body))
           (type-params (append impl-params own-params))
           (emit (and (not body) (said-in-lisp-p member path)
                      (declared-emitter member path type-params))))
      (when (and body (or (attr-named (getf (cdr member) :attrs) "lisp")
                          (gethash path *emitters*)))
        (rust-error member "`~A` has a body, and Lisp says what a call of it becomes as well"
                    path))
      (cond ((not (or body emit)) nil)
            ((or type-params body)
             (let ((sig (library-signature member path self-type t)))
               (make-gfn :name path :item member :params type-params
                         :own (length own-params)
                         :bounds (append impl-bounds own-bounds)
                         :own-bounds own-bounds
                         :sig sig :env (fsig-env sig) :self-type self-type
                         :crate *crate* :source (source-context)
                         :emit (and emit
                                    (seeing-emitter emit sig (append impl-bounds own-bounds))))))
            (t
             (let ((sig (library-signature member path self-type nil))
                   (call (and self-type (list (cons "Self" self-type)))))
               (setf (fsig-emit sig) (lambda (&rest forms) (apply emit call forms)))
               sig))))))

(defun declare-library-impl (item)
  "ITEM is an `impl` of a type in the library's text, of no trait: declare
its functions for the type. => those that have a body, each (MEMBER . GFN),
to be checked as written when everything is declared."
  (let ((plist (cdr item))
        (bodies '()))
    (multiple-value-bind (impl-env impl-params impl-bounds) (generic-scope item)
      (let* ((*type-env* (append impl-env *type-env*))
             (*scope-bounds* (append impl-bounds *scope-bounds*))
             (self-type (let ((*self-type* nil)) (resolve (resolve-type (getf plist :type))))))
        (setf (info item :self-type) self-type)
        (dolist (member (getf plist :items))
          (case (car member)
            (:fn
             (let* ((name (getf (cdr member) :name))
                    (entry (declare-library-fn member (function-path self-type name)
                                               self-type impl-params impl-bounds)))
               (when entry
                 (setf (info member :sig) entry)
                 (declare-library-method self-type name entry)
                 (when (getf (cdr member) :body) (push (cons member entry) bodies)))))
            (:const
             (declare-library-constant
              member (function-path self-type (getf (cdr member) :name)) self-type))
            (t (rust-error member "only functions and constants are declared in an `impl` of ~
                                   the library's"))))))
    (nreverse bodies)))

(defun declare-iterator-trait (item)
  "ITEM is the declaration of Iterator, or of one of the traits above it. An
iterator is of one type here, which says what it gives and nothing of what it
was made from: so what the trait gives whatever implements it is declared
once, as functions of that type, `Self::Item` being its parameter. (A range
and a type of the program's have them by being made one: ITERATOR-METHOD.)

What is marked `#[provided]` in it an impl of the program's need not have. In
Rust those are the functions of a trait that have a body; and here one of them
may have a body as well, in Rust. => those, each (MEMBER . GFN), to be checked
as written."
  (let ((bodies '())
        (self-type (list :iter (list :param "Self::Item")))
        (path (library-path (gethash (cons :type (key-name (getf (cdr item) :name)))
                                     (module-items (item-module item))))))
    (dolist (member (getf (cdr item) :items))
      (when (eq (car member) :fn)
        (let* ((name (getf (cdr member) :name))
               (*self-type* self-type)
               (path (format nil "~{~A~^::~}::~A" path name))
               (body (getf (cdr member) :body)))
          (when (or body (said-in-lisp-p member path))
            (let ((entry (declare-library-fn member path self-type (list "Self::Item") '())))
              (setf (info member :sig) entry)
              (declare-library-method self-type name entry)
              (when body
                ;; (what an instance of it is made with: `Self::Item` has a type there)
                (push (cons "Self::Item" (list :param "Self::Item")) (gfn-env entry))
                (push (cons member entry) bodies)))))))
    (nreverse bodies)))

(defun declare-library-trait (item)
  "ITEM is the declaration of a trait of the library's: declare its functions,
those that are carried out here, as functions of whatever implements it (see
*LIBRARY-TRAIT-FNS*). One that is not made here is a name: an impl of the
program's has it, and of a type of the library's it is said to be missing."
  (let* ((path (library-path (gethash (cons :type (key-name (getf (cdr item) :name)))
                                      (module-items (item-module item)))))
         (trait (gethash (format nil "~{~A~^::~}" (rest path)) (crate-traits *std-crate*)))
         (params (trait-param-names trait))
         (self (list :param "Self"))
         (bound (make-bound :subject self :trait trait
                            :args (mapcar (lambda (name) (list :param name)) params))))
    (dolist (member (getf (cdr item) :items))
      (when (eq (car member) :fn)
        (let* ((name (getf (cdr member) :name))
               (path (format nil "~{~A~^::~}::~A" path name)))
          (when (said-in-lisp-p member path)
            (let* ((*self-type* self)
                   (*type-env* (append (mapcar (lambda (name) (cons name (list :param name))) params)
                                       *type-env*))
                   (*scope-bounds* (cons bound *scope-bounds*))
                   (declared (copy-list member)))
              (carry-node-notes member declared)
              ;; (the body that the trait provides is what an impl of the
              ;; program's has. What a call of the library's becomes is not that)
              (setf (getf (cdr declared) :body) nil)
              (with-trait-scope (trait)
                (let ((gfn (declare-library-fn declared path self (cons "Self" params)
                                               (list bound))))
                  (setf (gfn-emit gfn) (trait-fn-emitter trait name gfn
                                                         (attr-named (getf (cdr member) :attrs)
                                                                     "lisp")))
                  (setf (gethash name *library-trait-fns*)
                        (append (gethash name *library-trait-fns*) (list (cons trait gfn)))))))))))))

(defun trait-fn-emitter (trait name gfn by-the-runtime)
  "What makes the form of a call of GFN, the function NAME that TRAIT gives
whatever implements it. Where the type that it turns out to be called for is
one of the program's, with an impl of the program's own, that is what is
called: `.map(ToString::to_string)`. BY-THE-RUNTIME: the declaration names a
function of the runtime's, which looks behind nothing, and is handed what is
behind the references that the receiver is lent by (BEHIND-FORM)."
  (let ((emit (gfn-emit gfn))
        (kind (fsig-self-kind (gfn-sig gfn)))
        (params (trait-param-names trait)))
    (lambda (call &rest forms)
      (let* ((self (settled-type call "Self"))
             (args (mapcar (lambda (param) (settled-type call param)) params))
             (theirs (program-method trait args self name)))
        (cond (theirs (apply #'call-form theirs forms))
              (by-the-runtime
               (let ((lent (if (eq kind :value) self (list :ref (eq kind :mut) self))))
                 (multiple-value-bind (form behind) (behind-form (first forms) lent t)
                   (let ((theirs (program-method trait args behind name)))
                     (if theirs
                         (apply #'call-form theirs form (rest forms))
                         (apply emit call (or (placed-form (first forms) lent) form)
                                (rest forms)))))))
              (t (apply emit call forms)))))))

(defun declare-library-alias (item)
  "ITEM is `pub type Result<T> = ...;` in a module of the library's: see
LIBRARY-ALIAS-TYPE."
  (let* ((params (mapcar #'first (getf (cdr item) :params)))
         (type (let ((*type-env* (loop for param in params
                                       collect (cons param (list :param param))))
                     (*self-type* nil))
                 (resolve (resolve-type (getf (cdr item) :type))))))
    (setf (gethash (getf (cdr item) :name) (crate-aliases *std-crate*))
          (list params type (dropped-type-in-p type)
                (const-types (getf (cdr item) :params) #'third)))))

(defun declare-library-constant (item path self-type)
  "ITEM is a constant that the library declares at PATH, of the type
SELF-TYPE or, where that is NIL, of a module. What it is is written in Lisp,
as what a call becomes is: see DEFEMIT."
  (let ((emit (declared-emitter item path '())))
    (when emit
      (let ((*self-type* self-type))
        ;; (one of `NonZero<u8>` is not that of every NonZero)
        (setf (gethash (if (and (consp self-type) (not (type-has-params-p self-type)))
                           (list self-type (getf (cdr item) :name))
                           path)
                       *library-constants*)
              (cons (resolve (resolve-type (getf (cdr item) :type)))
                    (funcall emit (and self-type (list (cons "Self" self-type))))))))))

(defun declare-library-function (item)
  "ITEM is a fn that a module of the library's declares. => (ITEM . GFN)
where it has a body, to be checked as written."
  (let* ((key (getf (cdr item) :name))
         (entry (declare-library-fn item (format nil "std::~A" key) nil nil nil)))
    (when entry
      (setf (gethash key (crate-fns *std-crate*)) entry)
      (and (getf (cdr item) :body) (cons item entry)))))

(defun check-emitters-declared ()
  "An emitter that no declaration is for is a mistake in the library."
  (maphash (lambda (path entry)
             (unless (emitter-declared entry)
               (push (make-condition 'rust-compile-error
                                     :message (format nil "an emitter is written for `~A`, and ~
                                                           the library's text declares no such ~
                                                           function without a body"
                                                      path))
                     *library-mistakes*)))
           *emitters*))

(defun declare-library ()
  "Declare what the library's own Rust says, in the crate `std`: its
modules, and in them its traits, the types of its own that are ordinary
structs and enums, and the impls of its traits for its types (docs/adr/0021,
0024). A mistake in that text is signalled, and stops the compiler from
being built."
  (with-library-declarations
    (clrhash (crate-traits *std-crate*))
    (clrhash *std-traits-by-name*)
    (setf *library-mistakes* '())
    (multiple-value-bind (items uses) (read-library)
      (setf *preludes* (list (cons 2024 (library-module "prelude" "rust_2024"))
                             (cons 0 (library-module "prelude" "rust_2021"))))
      (flet ((those (test) (remove-if-not test items)))
        ;; (what Rust has and is not made here is a name and no more)
        (let ((traits (those (lambda (item)
                               (and (eq (car item) :trait)
                                    (not (lisp-own-p item)) (not (unsupported-p item))))))
              (types (those (lambda (item)
                              (and (member (car item) '(:struct :enum))
                                   (not (lisp-own-p item)) (not (unsupported-p item))))))
              (lisp-types (those (lambda (item)
                                   (and (member (car item) '(:struct :enum)) (lisp-own-p item)))))
              (impls (those (lambda (item) (and (eq (car item) :impl) (getf (cdr item) :trait)))))
              (claimed (make-hash-table :test 'equal))
              (in-rust '()))
          ;; every name is where it is: does each `use` name one?
          (dolist (use uses)
            (handler-case (with-source ((getf (cdr (use-decl-item use)) :source))
                            (check-use use))
              (rust-compile-error (e) (push e *library-mistakes*))))
          (report-library-mistakes)
          (do-library-items (item traits) (declare-trait-shell item))
          (do-library-items (item traits) (declare-trait-members item))
          ;; the types that are ordinary structs
          (do-library-items (item types)
            (declare-adt-shell item)
            ;; the compiler knows such a type by its name alone, or the
            ;; second of a name after its module: see LIBRARY-TYPE-AT. (And
            ;; each by then, as the fields of one may be of another)
            (let* ((name (shown-name (getf (cdr item) :name)))
                   (known-as (if (member name in-rust :test #'string=)
                                 (format nil "~A::~A" (car (last (module-path (item-module item))))
                                         name)
                                 name)))
              (push known-as in-rust)
              (setf (info item :known-as) known-as
                    (gethash known-as *builtin-types*) (gethash (getf (cdr item) :name)
                                                                (crate-types *std-crate*)))))
          (do-library-items (item types)
            (let ((adt (install-adt item))
                  (known-as (info item :known-as)))
              (setf (get (adt-sym adt) 'kind-name) (string-downcase known-as))
              (note-kind-path (string-downcase known-as)
                              (append (module-path (item-module item)) (list (adt-name adt)))
                              item)
              (setf (gethash known-as *builtin-types*) adt)
              (derive-impls adt item)))
          ;; those that Lisp says the meaning of
          (do-library-items (item lisp-types) (check-lisp-own-type item claimed))
          (check-lisp-types-declared claimed in-rust)
          (clrhash (crate-aliases *std-crate*))
          (do-library-items (item (those (lambda (item) (eq (car item) :type-alias))))
            (declare-library-alias item))
          (report-library-mistakes)
          ;; and the impls that the library has for its own types
          ;; (docs/adr/0021): which of them implements which trait is the
          ;; table's to say, as it is of a type of a program's
          (do-library-items (item impls)
            (let* ((trait (trait-named (getf (cdr item) :trait)))
                   (before (length (trait-impls trait))))
              (declare-trait-impl-shell item)
              ;; (an impl for the same type and arguments takes the place of
              ;; the one before it, as a program's does when it is compiled
              ;; again: here that is the same impl written twice)
              (unless (> (length (trait-impls trait)) before)
                (let ((impl (info item :impl)))
                  (rust-error item "the library declares this impl twice: `~A` for `~A`"
                              (impl-trait-string impl) (type-string (timpl-self-type impl)))))))
          (report-library-mistakes)
          (do-library-items (item impls) (declare-trait-impl item))
          (report-library-mistakes)
          ;; (those whose functions are Rust, as a program's are)
          (do-library-items (item impls)
            (let ((impl (info item :impl)))
              (when (timpl-written impl) (setf (info item :work) (impl-work impl item)))))
          (report-library-mistakes)
          ;; the functions: those of a type, and those of a module. One that
          ;; has a body is checked as it is written, once all are declared
          (let ((bodies '()))
            (clrhash *library-methods*)
            (clrhash *library-constants*)
            (do-library-items (item (those (lambda (item)
                                             (and (eq (car item) :trait)
                                                  (member (shown-name (getf (cdr item) :name))
                                                          *iterator-traits* :test #'string=)))))
              (dolist (body (declare-iterator-trait item))
                (push (cons item body) bodies)))
            (clrhash *library-trait-fns*)
            (do-library-items (item traits)
              ;; (a method of one that is open is called as a program's is)
              (unless (or (gf-trait-p (info item :trait))
                          (member (shown-name (getf (cdr item) :name)) *iterator-traits*
                                  :test #'string=))
                (declare-library-trait item)))
            (do-library-items (item (those (lambda (item)
                                             (and (eq (car item) :impl)
                                                  (not (getf (cdr item) :trait))))))
              (dolist (body (declare-library-impl item))
                (push (cons item body) bodies)))
            (do-library-items (item (those (lambda (item)
                                             (and (eq (car item) :fn)
                                                  (not (unsupported-p item))))))
              (let ((body (declare-library-function item)))
                (when body (push (cons item body) bodies))))
            (do-library-items (item (those (lambda (item)
                                             (and (eq (car item) :const)
                                                  (not (unsupported-p item))))))
              (declare-library-constant item (format nil "std::~A" (getf (cdr item) :name)) nil))
            (check-emitters-declared)
            (report-library-mistakes)
            (loop for (item member . gfn) in (reverse bodies)
                  do (with-item-scope (item)
                       (let ((*item-in-hand* member)
                             (*self-type* (gfn-self-type gfn)))
                         (handler-case
                             (let ((*move-errors* :signal))
                               (check-template-fn member gfn))
                           (rust-compile-error (e) (push e *library-mistakes*))))))
            (do-library-items (item impls)
              (when (timpl-written (info item :impl))
                (let ((*move-errors* :signal)) (check-item-as-written item))))
            (report-library-mistakes)
            ;; the generic functions that the methods of an open trait are:
            ;; every executable is this compiler with a program in it, and has them
            (do-library-items (item traits)
              (when (gf-trait-p (info item :trait))
                (mapc #'cl:eval (gen-trait (info item :trait)))))
            (report-library-mistakes)))))
    ;; what is `pub` in a module is what its package exports
    (sync-module-exports *std-crate*)
    (values)))

(declare-library)

;;; What that reading leaves behind and nothing has a use for. An executable
;;; is the compiler with a program in it, and would carry all of it:
;;; tests/impls.lisp holds it to nothing.

(defun let-go-of-the-reading ()
  "Let go of what reading src/library/std.rs left in the compiler, and only
the reading needed."
  ;; An impl that is no template is all in the table: nothing is ever made
  ;; from its tree, as nothing is from that of an impl that a derive wrote.
  (loop for trait being the hash-values of (crate-traits *std-crate*)
        do (dolist (impl (trait-impls trait))
             (when (null (timpl-params impl))
               (setf (timpl-item impl) nil))))
  ;; A module is what it has by name, and what is said of it where it is
  ;; declared: all that was read in it, with every impl of every type, is
  ;; held by the tree of the `mod` no longer.
  (labels ((slim (module)
             (loop for binding being the hash-values of (module-items module)
                   do (when (and (eq (binding-kind binding) :module)
                                 (eq (binding-home binding) module))
                        (let ((item (binding-item binding)))
                          (when (getf (cdr item) :items)
                            (setf (binding-item binding)
                                  (carry-node-notes
                                   item
                                   (cons (car item)
                                         (loop for (key value) on (cdr item) by #'cddr
                                               unless (eq key :items)
                                                 collect key and collect value))))))
                        (slim (binding-key binding))))))
    (slim (root-module *std-crate*)))
  ;; Which call of a macro wrote what is said of a mistake in a program's
  ;; text: in the library's there is none left to make.
  (forget-written-locs)
  ;; An attribute knows the tokens of the file that it is in, for the macro of
  ;; a crate that may be given them: and there is none in the library.
  (clrhash *attribute-places*)
  (clrhash *attributes-written*)
  ;; And the tables that are keyed on a node made room for that text three
  ;; times over, and would keep it.
  (sb-ext:gc :full t)
  (fit-node-tables)
  (values))

(let-go-of-the-reading)

;;; (a range shows itself as it is written)
(dolist (name *range-types*)
  (setf (get (adt-sym (gethash name *builtin-types*)) 'debug-writer) 'write-range-debug))
;;; (a NonNull as the pointer that it is)
(setf (get (adt-sym (gethash "NonNull" *builtin-types*)) 'debug-writer) 'write-non-null-debug)
;;; (the entry of a map as what the map has there)
(dolist (name '("Entry" "hash_map::Entry"))
  (setf (get (adt-sym (gethash name *builtin-types*)) 'debug-writer) 'write-entry-debug))
;;; (a number in other clothes as the number)
(dolist (name '("Wrapping" "Saturating"))
  (let ((wrapper (adt-sym (gethash name *builtin-types*))))
    (setf (get wrapper 'shown-as) 'shown-as-first
          (get wrapper 'debug-writer) 'write-first-debug)))
;;; (and a Cow as what it holds)
(let ((cow (adt-sym (gethash "Cow" *builtin-types*))))
  (setf (get cow 'shown-as) 'shown-as-cow
        (get cow 'debug-writer) 'write-cow-debug))
