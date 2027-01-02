;;;; traits.lisp -- traits and their implementations
;;;;
;;;; A trait of yours becomes generic functions, one per method:
;;;;
;;;;   trait Shape { fn area(&self) -> f64; }      (defgeneric shape.area (self))
;;;;   impl Shape for Circle { ... }               (defmethod shape.area ((self circle)) ...)
;;;;
;;;; So Lisp can do to a Rust trait whatever it does to a generic function:
;;;; put an :around method on it, or have a class of its own join in.
;;;;
;;;; An impl for anything that is not a struct (i32, Vec<T>, an enum) is a
;;;; plain function, I32.DESCRIBE.DESCRIBE, called directly where the type is
;;;; known. Such a value says nothing about its Rust type, so as a trait
;;;; object it travels in a DYN-BOX that does, and the generic function looks
;;;; the implementation up by that type.
;;;;
;;;; A default method is compiled once for every impl that does not replace
;;;; it, as rustc would; and once more for any `Self` at all, where its body
;;;; allows, which is what a Lisp class that joins the trait inherits.
;;;;
;;;; The traits of the standard library (Display, Add, PartialEq, Iterator...)
;;;; are declared in Rust, in src/library/std.rs, which is read when the
;;;; compiler is built. Their impls are plain functions as well:
;;;; V2.ADD.ADD, CITY.DISPLAY.FMT. The compiler calls them where it sees the
;;;; types; the runtime's own equality, ordering, cloning and formatting find
;;;; them in a registry (see rt-format.lisp).

(in-package :clrust.compiler)

;;; (*STD-CRATE*, where the standard library's traits are declared, is defined
;;; in types.lisp: the type checker asks about it before this file is loaded.)

;;; ------------------------------------------------------------------
;;; Finding traits

(defvar *std-traits-by-name* (make-hash-table :test 'equal)
  "The traits of the standard library, each by its name alone: \"Clone\" =>
the TRAIT. The crate has them by their keys, `clone::Clone`, as any crate has
what its modules declare; the compiler asks for one by name where it is the
compiler that knows the trait, and not a path of a program's that names it.
Of two with the same name one says what it is known as here instead, by a
`#[known_as = \"fmt::Write\"]`: \"Write\" is the one of std::io.")

(defun std-trait (name)
  "The trait of the standard library that is called NAME, or known as NAME."
  (values (gethash name *std-traits-by-name*)))

(defmacro with-trait-scope ((trait) &body body)
  "Run BODY where a name means what it means where TRAIT is declared. In a
trait of the standard library, `Result` is the standard library's, whatever
the crate being compiled calls `Result`; and in a trait of a module, a name
is what it is in that module."
  (let ((tr (gensym "TRAIT")))
    `(let* ((,tr ,trait)
            (*trait-read* ,tr)
            (*crate* (if (trait-std ,tr) *std-crate* (item-crate (trait-item ,tr))))
            (*module* (getf (cdr (trait-item ,tr)) :module))
            (*block-uses* (getf (cdr (trait-item ,tr)) :frames)))
       (with-source ((getf (cdr (trait-item ,tr)) :source))
         ,@body))))

(defun trait-named (syn)
  "The trait that the path SYN names: `Shape`, `fmt::Display`, `Mul<f64>`.
A path that begins `std::` means the standard library's, whatever the crate
has given the same name to."
  (unless (eq (car syn) :t-path)
    (rust-error syn "expected the name of a trait here"))
  (let ((segs (second syn)))
    (multiple-value-bind (own name) (trait-path segs)
      (or own
          (and name (std-trait name))
          (no-such-trait syn segs nil (and name t))))))

(defun all-traits ()
  "Every trait in sight, the crate's own first."
  (let ((traits '()))
    (dolist (crate (reverse (crates-in-sight)))
      (maphash (lambda (name trait) (declare (ignore name)) (push trait traits))
               (crate-traits crate)))
    traits))

(defun marker-bound-p (syn)
  (and (eq (car syn) :t-path)
       (member (car (last (second syn))) *marker-traits* :test #'string=)))

(defun gf-trait-p (trait)
  "Do the methods of TRAIT become generic functions? Those of your own traits
do, unless the trait takes type parameters."
  (and (not (trait-std trait)) (null (trait-params trait))))

(defun adt-definition (ty)
  "The struct or enum that TY is, as it is declared, whatever types it is
given: none is made for those (see ADT-OF), which would be too early where
only the names of the program's types are known."
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt) (find-adt (second ty)))))

(defun struct-type-p (ty)
  "Is TY a struct that is an object of its own when the program runs, whose class
says what it is?"
  (let ((adt (adt-definition ty)))
    (and adt (eq (adt-kind adt) :struct) (not (number-struct-p ty)))))

(defun super-trait (trait super)
  "The trait that SUPER names, one of those that TRAIT is written after: `trait
Error: Debug + Display`. A name there means what it means where TRAIT is
declared, and not where an impl of it is written."
  (with-trait-scope (trait) (trait-named super)))

(defun trait-closure (trait-syms)
  "The traits named by TRAIT-SYMS, and all their supertraits."
  (let ((seen '()))
    (labels ((visit (trait)
               (unless (member trait seen)
                 (push trait seen)
                 (dolist (super (trait-supers trait))
                   (unless (marker-bound-p super)
                     (visit (super-trait trait super)))))))
      (dolist (sym trait-syms)
        (let ((trait (get sym 'trait)))
          (when trait (visit trait)))))
    (nreverse seen)))

(defun copy-ast (node)
  "A copy of the syntax tree NODE that knows all that NODE does of itself:
where in the source it came from, which of its names a macro wrote, and the
rest of what is kept beside a tree (see DEFINE-NODE-TABLE). What the checker
learns about a tree is keyed on the tree itself, so a default method compiled
for three impls is three trees."
  (if (consp node)
      (let ((copy (carry-node-notes node (cons (copy-ast (car node)) (copy-ast (cdr node))))))
        ;; (what a bound decides of a call is noted of the node as it was
        ;; written, and so is a body that is refused there: a copy knows
        ;; which node that is. See DECIDE and REFUSED-AS-WRITTEN-P.)
        ;; (and what a `T::Name` is: see *PROJECTED-BY*)
        (when (and (or (member (car node) '(:method-call :call :path :fn :const))
                       ;; (a `write!` is a call as well: see OWN-WRITE-FMT-P)
                       (and (eq (car node) :macro)
                            (member (second node) '("write" "writeln") :test #'equal))
                       (and (eq (car node) :t-path) (cdr (second node))))
                   (not (gethash copy *copied-from*)))
          (setf (gethash copy *copied-from*) node))
        copy)
      node))

;;; ------------------------------------------------------------------
;;; Declaring a trait

(defun signature-syntax (fn-item)
  (let ((plist (cdr fn-item)))
    (list (getf plist :self) (getf plist :self-pointer) (mapcar #'second (getf plist :params)) (getf plist :ret))))

(defun generic-method-p (fn-item)
  "Does the fn FN-ITEM have type parameters that stand for types still to be
chosen, rather than for closures or for iterators of known items? Such a
method of a trait is never called through a trait object: there is a Lisp
function for each set of types it is used with, as for any generic function."
  (let ((generics (getf (cdr fn-item) :generics))
        (where (getf (cdr fn-item) :where)))
    (flet ((bounds-on (name)
             (append (second (assoc name generics :test #'string=))
                     (loop for (subject syns) in where
                           when (simple-path-p subject name) append syns))))
      (loop for (name) in generics
            thereis (let ((bounds (bounds-on name)))
                      (or (not (standing-bound-p fn-item name bounds))
                          (dolist (bound bounds)
                            (cond ((eq (car bound) :t-fn) (return nil))
                                  ((iterator-bound-p bound)
                                   ;; an iterator whose items are a type of their own
                                   (return (notany (lambda (arg)
                                                     (and (eq (car arg) :t-binding)
                                                          (string= (second arg) "Item")))
                                                   (third bound))))))))))))

(defun declare-trait-shell (item)
  "Phase 1: make the trait's name known."
  (let* ((plist (cdr item))
         (key (getf plist :name))       ; see modules.lisp
         (name (shown-name key))
         (sym (lisp-symbol (lisp-name (key-name key)) :type key item))
         (old (gethash key (crate-traits *crate*)))
         (known-as (or (and (eq *crate* *std-crate*)
                            (second (attr-named (getf plist :attrs) "known_as")))
                       name))
         (trait (make-trait :name name :sym sym :params (getf plist :params)
                            :supers (getf plist :supers) :item item
                            :assoc-types (loop for member in (getf plist :items)
                                               when (eq (car member) :assoc-type)
                                                 collect (getf (cdr member) :name))
                            :assoc-given (loop for member in (getf plist :items)
                                               when (and (eq (car member) :assoc-type)
                                                         (getf (cdr member) :generics))
                                                 collect (cons (getf (cdr member) :name)
                                                               (getf (cdr member) :generics)))
                            :std (and (eq *crate* *std-crate*)
                                      ;; (what the functions of one that is open do is
                                      ;; Rust, as that of a trait of the program's is)
                                      (not (attr-named (getf plist :attrs) "open")))
                            :known-as known-as)))
    ;; (what `impl dyn Trait` gave its objects before, they still have)
    (when old (setf (trait-own trait) (trait-own old)))
    ;; an earlier compilation made this the name of a struct or an enum
    (let ((adt (gethash key (crate-types *crate*))))
      (when adt
        (rust-warn item "`~A` was ~:[an enum~;a struct~], and is now a trait; what was compiled ~
                         with the ~:*~:[enum~;struct~] keeps using it until it is compiled again"
                   name (eq (adt-kind adt) :struct))
        (unset-table (crate-types *crate*) key)))
    (let ((previous (get sym 'trait)))
      (push (lambda () (setf (get sym 'trait) previous)) *undo-log*))
    (note-called-in-full sym item)
    (setf (get sym 'trait) trait
          (info item :trait) trait
          (info item :old) old)
    (when (eq *crate* *std-crate*)
      ;; (the compiler asks for a trait of the library's by its name alone)
      (let ((other (gethash known-as *std-traits-by-name*)))
        (when (and other (not (eq other old)))
          (rust-error item "the library declares two traits called `~A`, and the compiler ~
                            knows one of its traits by the name alone: say what the other is ~
                            known as, `#[known_as = \"...\"]`"
                      known-as)))
      (setf (gethash known-as *std-traits-by-name*) trait))
    (set-table (crate-traits *crate*) key trait)))

(defun declare-trait-members (item)
  "Phase 2: the trait's methods, constants and associated types."
  (let* ((trait (info item :trait))
         (old (info item :old))
         (name (trait-name trait)))
    ;; (a trait above it that there is not: that is said, and the trait is
    ;; gone on with as if nothing had been asked of it there)
    (setf (trait-supers trait)
          (remove-if (lambda (super)
                       (and (not (marker-bound-p super))
                            (handler-case (progn (trait-named super) nil)
                              (rust-compile-error (e)
                                (unless (no-trait-error-p e) (error e))
                                (keep-move-errors (list e))
                                (setf *tainted* t)
                                t))))
                     (trait-supers trait)))
    (dolist (member (getf (cdr item) :items))
      (let ((mname (getf (cdr member) :name)))
        (ecase (car member)
          (:fn
           (when (gethash mname (trait-methods trait))
             (rust-error member "duplicate definitions with name `~A` in trait `~A`" mname name))
           (let* ((sym (and (getf (cdr member) :self) (not (trait-std trait))
                            (lisp-symbol (format nil "~A.~A"
                                                 ;; (after the trait: as it is called,
                                                 ;; where it moved aside for another)
                                                 (if (moved-aside-p (trait-sym trait))
                                                     (symbol-name (trait-sym trait))
                                                     (lisp-name name))
                                                 (lisp-name mname))
                                         :function (format nil "~A::~A" name mname) member)))
                  (tm (make-tmethod
                       :name mname :item member :self-kind (getf (cdr member) :self)
                       :sym (and (gf-trait-p trait) (not (generic-method-p member)) sym))))
             (when sym
               (setf (tmethod-late tm) (late-name sym (lambda () (list (cons trait tm))))))
             (setf (gethash mname (trait-methods trait)) tm)))
          (:const (setf (gethash mname (trait-consts trait)) member))
          (:assoc-type
           ;; (what it is asked to implement, `type Item: Display;`, is read
           ;; where it is needed: DECLARED-BOUNDS. A bound that names no trait
           ;; is said here)
           (say-unknown-bounds (getf (cdr member) :bounds))))))
    (say-unknown-bounds (loop for (nil bounds) in (getf (cdr item) :where) append bounds))
    ;; The trait was defined before, and has implementations: they carry over.
    (when old
      (let ((changed nil))
        (maphash (lambda (mname tm)
                   (let ((now (gethash mname (trait-methods trait))))
                     (unless (and now (equal (signature-syntax (tmethod-item tm))
                                             (signature-syntax (tmethod-item now))))
                       (setf changed t))))
                 (trait-methods old))
        (when (and changed (trait-impls old))
          (rust-warn item "the methods of trait `~A` changed; its implementations were compiled ~
                           against the old ones, and must be compiled again" name)))
      (dolist (impl (trait-impls old))
        (install-impl (refresh-impl impl trait))))))

;;; ------------------------------------------------------------------
;;; Declaring an impl

(defun trait-param-names (trait) (mapcar #'first (trait-params trait)))

(defun trait-const-types (trait)
  "CONST-TYPES of the parameters of TRAIT."
  (and (cl:some #'third (trait-params trait))
       (with-trait-scope (trait)
         (let ((*type-env* nil)) (const-types (trait-params trait) #'third)))))

(defun trait-const-entries (trait)
  "CONST-ENTRIES of the parameters of TRAIT."
  (and (cl:some #'third (trait-params trait))
       (with-trait-scope (trait) (let ((*type-env* nil)) (const-entries (trait-params trait))))))

(defun trait-env (trait args)
  "What the names of TRAIT's parameters mean, where they are ARGS."
  (append (mapcar #'cons (trait-param-names trait) args) (trait-const-entries trait)))

(defun wrong-trait-arguments (trait syn given)
  "SYN names TRAIT and gives it GIVEN type arguments, which is not as many as
it takes: that is said, as rustc's E0107, and what is missing may be anything."
  (let* ((params (trait-params trait))
         (most (length params))
         (least (count nil params :key #'second)))
    (flet ((so-many (n) (format nil "~D generic argument~:P" n)))
      (coded-error (trait-name-loc syn) "E0107" "~A"
                   (if (zerop given)
                       (format nil "missing generics for trait `~A`" (trait-name trait))
                       (format nil "trait takes ~:[~:[at most~;at least~] ~;~*~]~A but ~A ~:[were~;was~] supplied"
                               (= least most) (< given least)
                               (so-many (if (< given least) least most)) (so-many given) (= given 1))))
      (setf *tainted* t))))

(defun enough-arguments-p (trait given)
  "Can GIVEN type arguments be written for TRAIT, the others having a default?"
  (let ((params (trait-params trait)))
    (and (<= given (length params))
         (every #'second (nthcdr given params)))))

(defun trait-arguments (trait syn self-type)
  "The type arguments of TRAIT in `impl Trait<A> for Self`, defaults filled
in. Returns (values arguments how-many-were-written). In a default, `Self` is
SELF-TYPE, as in `Rhs = Self`. In an argument that is written it is what it
is where that is written: in `where u64: From<Self>` it is not the u64."
  (let* ((given (remove :t-binding (third syn) :key #'car))
         (params (trait-params trait))
         (written-self (or *self-type* self-type))
         (*self-type* self-type)
         (env (trait-const-entries trait)) (args '()))
    (unless (enough-arguments-p trait (length given))
      (wrong-trait-arguments trait syn (length given)))
    (loop for (name default) in params
          for i from 0
          for const = (cdr (assoc (const-key name) env :test #'string=))
          do (let ((ty (cond ((nth i given)
                              (let ((*self-type* written-self))
                                (resolve (argument-for (nth i given) const))))
                             ((null default) (fresh))
                             (t
                              (let ((*type-env* env)) (resolve (argument-for default const)))))))
               (push ty args)
               (push (cons name ty) env)))
    (values (nreverse args) (length given))))

;;; An associated type may be given types of its own, `type Of<T>;` (a
;;; "generic associated type"). What an impl says that it is, `type Of<T> =
;;; Vec<T>;`, is kept with a parameter for each, which is named after its place:
;;; (:vec (:param "Of.0")). So is `<F as Family>::Of`, where that is all that is
;;; known. Whoever names one, `F::Of<u8>`, puts what it is given in their place
;;; (GIVEN-ITS-OWN).

(defun placeholder-name (name i) (format nil "~A.~D" name i))

(defun own-placeholders (trait name)
  "What stands for each type that the associated type NAME of TRAIT is given."
  (loop for nil in (cdr (assoc name (trait-assoc-given trait) :test #'string=))
        for i from 0
        collect (list :param (placeholder-name name i))))

(defun given-its-own (type name args)
  "TYPE, which is what the associated type NAME is, of ARGS."
  (let ((places (loop for nil in args
                      for i from 0
                      collect (placeholder-name name i))))
    (cond ((null args) type)
          ;; (no more is known of it than which it is)
          ((and (eq (type-head type) :proj) (string= (fourth type) name)
                (equal (mapcar #'second (sixth type)) places))
           (append (subseq type 0 5) (list args)))
          (t (subst-params type (mapcar #'cons places args))))))

(defun unplaced-p (type name)
  "Is TYPE the associated type NAME of something of which no more is known, and
which has still to be given its own?"
  (and (eq (type-head type) :proj) (string= (fourth type) name)
       (sixth type)
       (equal (mapcar #'second (sixth type))
              (loop for nil in (sixth type)
                    for i from 0 collect (placeholder-name name i)))))

(defun own-given-env (trait name member)
  "What the type parameters mean that MEMBER, the `type NAME<T>` of an impl of
TRAIT or of TRAIT itself, has: for *TYPE-ENV*."
  (let ((generics (getf (cdr member) :generics))
        (declared (cdr (assoc name (trait-assoc-given trait) :test #'string=))))
    (when (cl:some #'fourth generics)
      (rust-error member "a const parameter of an associated type, as `~A` has, is not supported yet"
                  name))
    (unless (= (length generics) (length declared))
      (coded-error (or (node-loc generics)
                       ;; (where there are none, it is right after the name)
                       (destructuring-bind (line . col) (name-loc member)
                         (cons line (+ col (length name)))))
                   "E0049"
                   "associated type `~A` has ~D type parameter~:P but its trait declaration has ~D type parameter~:P"
                   name (length generics) (length declared)))
    (loop with placeholders = (own-placeholders trait name)
          for (name) in generics
          collect (cons name (or (pop placeholders) (fresh))))))

(defun projection-type (subject trait name args)
  "`<SUBJECT as TRAIT<ARGS>>::NAME`, of which no more is known."
  (let ((own (own-placeholders trait name)))
    (list* :proj subject (trait-sym trait) name
           (cond (own (list args own))
                 (args (list args))))))

(defun assoc-env (assoc)
  (mapcar (lambda (entry) (cons (format nil "Self::~A" (car entry)) (cdr entry))) assoc))

(defun impl-env (impl &optional own)
  "The type names that `impl Trait<Args> for Type` brings into scope: the
trait's parameters, its associated types, and those of its supertraits'
impls (IndexMut speaks of Self::Output, which is Index's). That is for what
the trait wrote, a default method, where the names of the impl's parameters
mean nothing: the `Error` of `type Error: Error;` is a trait, whatever an
`impl<Error> Seq for Held<Error>` calls so. OWN: for what the impl block says
itself, where the names of the trait's parameters mean nothing: the `T` of
`impl<T> From<Vec<T>> for Stack<T>` is the impl's own, and the `T` of
`impl From<u32> for T` is a type of the program's, and neither is the `T`
of `From<T>`."
  (let* ((trait (timpl-trait impl))
         (self-type (timpl-self-type impl))
         (theirs (trait-env trait (timpl-args impl)))
         (named (assoc-env (timpl-assoc impl)))
         (supers '()))
    (dolist (super (trait-supers trait))
      (unless (marker-bound-p super)
        (let* ((super-trait (super-trait trait super))
               ;; (`trait IndexMut<Idx>: Index<Idx>`: the trait's own words)
               (given (let ((*type-env* (append theirs named)) (*self-type* self-type))
                        (mapcar (lambda (arg) (resolve (resolve-type-argument arg)))
                                (remove :t-binding (third super) :key #'car))))
               (super-impl (find-if (lambda (candidate)
                                      (and (could-unify (timpl-self-type candidate) self-type)
                                           (every #'could-unify given (timpl-args candidate))))
                                    (impls-of super-trait self-type))))
          (when super-impl
            (setf supers (append supers (assoc-env (timpl-assoc super-impl))))))))
    (if own
        (append named (timpl-env impl) supers) ; impl<T> ...: what T is
        (append theirs named supers))))

(defun work-env (impl kind data)
  "IMPL-ENV for the function or the constant that an entry of an impl's work
is, as EXPLICIT-WORK and INSTANTIATE-DEFAULTS list them: KIND and DATA. The
impl's own, unless the trait wrote it."
  (let ((name (ecase kind
                (:fn (tmethod-name (third data)))
                (:const (loop for name being the hash-keys of (timpl-consts impl)
                                using (hash-value gvar)
                              when (eq gvar (first data)) return name)))))
    (impl-env impl (not (member name (timpl-defaults impl) :test #'string=)))))

(defparameter *operator-traits*
  '(:add ("Add" "add") :sub ("Sub" "sub") :mul ("Mul" "mul") :div ("Div" "div") :rem ("Rem" "rem")
    :bit-and ("BitAnd" "bitand") :bit-or ("BitOr" "bitor") :bit-xor ("BitXor" "bitxor")
    :shl ("Shl" "shl") :shr ("Shr" "shr") :neg ("Neg" "neg") :not ("Not" "not")))

(defparameter *op-names*
  '(:add "+" :sub "-" :mul "*" :div "/" :rem "%" :bit-and "&" :bit-or "|" :bit-xor "^"
    :shl "<<" :shr ">>" :eq "==" :ne "!=" :lt "<" :gt ">" :le "<=" :ge ">=" :and "&&" :or "||"))

(defun associated-type (self-type name trait &optional args)
  "The type that SELF-TYPE's implementation of TRAIT (of any trait, when
TRAIT is NIL) gives the associated type NAME. With ARGS, its implementation
of TRAIT with those type arguments: what a `usize` gives the Output of
`SliceIndex<[u8]>` is a u8. NIL where that hangs on a type that is not known,
or on what a type parameter is: `<[X] as Join<S>>::Output` is a String for
some, and a Vec for others."
  (let ((self-type (prune self-type)))
    (labels ((open-p (ty) (or (type-has-params-p ty) (type-vars-in ty)))
             (with-args-p (impl) (and args (= (length args) (length (timpl-args impl)))))
             (fits-p (impl)
               (and (assoc name (timpl-assoc impl) :test #'string=)
                    (could-unify (timpl-self-type impl) self-type)
                    (or (not (with-args-p impl))
                        (every #'could-unify (timpl-args impl) args))))
             (said (impl) (cdr (assoc name (timpl-assoc impl) :test #'string=))))
      (or (associated-type-by-nature self-type name trait)
          (dolist (candidate (if trait (list trait) (all-traits)))
            (when (member name (trait-assoc-types candidate) :test #'string=)
              (let* ((impls (impls-of candidate self-type
                                      (and (= (length args) (length (trait-params candidate))) args)))
                     (rest (member-if #'fits-p impls))
                     (impl (first rest)))
                (when impl
                  (when (and (or (open-p self-type) (cl:some #'open-p args))
                             (cl:some (lambda (other)
                                        (and (fits-p other)
                                             (not (equal (resolve (said other))
                                                         (resolve (said impl))))))
                                      (rest rest)))
                    (return nil))
                  (when (timpl-use impl)
                    (unify (timpl-self-type impl) self-type)
                    (when (with-args-p impl) (mapc #'unify (timpl-args impl) args))
                    ;; (the Output of a row by an I is what I's own impl says)
                    (settle-what-says (said impl) (timpl-use impl)))
                  (return (said impl))))))
          ;; (the `I::Item` of a struct whose I is an IntoIterator, and a Vec)
          (and (null trait) (associated-type-by-nature self-type name (std-trait "IntoIterator")))))))

(defun promised-iterator-p (ty)
  "Is TY a type parameter, or something of one, that is asked to be an
iterator where this is? It is one that a `for` goes through, then."
  (and (member (type-head ty) '(:param :proj))
       (promised-p ty (std-trait "Iterator"))))

(defun associated-type-by-nature (self-type name trait)
  "The associated types that a type has with no impl to say so, which are
those of the iterators (IMPLEMENTS-BY-NATURE-P): the Item of an iterator, and
what `IntoIterator` has of a Vec, of a reference to one, of a map."
  (let ((self-type (prune self-type)))
    (cond ((and (eq (type-head self-type) :iter) (string= name "Item"))
           (second self-type))
          ;; (a `Range<u8>`, which is an iterator as it stands)
          ((and (or (null trait) (eq trait (std-trait "Iterator")))
                (string= name "Item") (range-kind self-type))
           (gone-through-item self-type))
          ;; (a `&mut I` and a `Box<I>`, where that is an iterator)
          ((and (or (null trait) (eq trait (std-trait "Iterator"))) (string= name "Item")
                (iterator-behind self-type)
                (implements-by-nature-p self-type (std-trait "Iterator")))
           (let* ((behind (iterator-behind self-type)) (own (iterator-impl behind)))
             (if own
                 (iterator-item-type own)
                 (associated-type behind name (std-trait "Iterator")))))
          ((and (if trait
                    (and (eq trait (std-trait "IntoIterator"))
                         (member name '("Item" "IntoIter") :test #'string=))
                    (string= name "IntoIter"))
                (let ((item (gone-through-item self-type)) (own (iterator-impl self-type))
                      (behind (iterator-behind self-type)))
                  (cond (item (if (string= name "Item") item (list :iter item)))
                        ;; (one that is asked to be an iterator, `I: Iterator`)
                        ((promised-iterator-p self-type)
                         (if (string= name "Item")
                             (projection self-type "Item" (std-trait "Iterator"))
                             self-type))
                        ;; (a type of the program's that is an iterator is its own)
                        (own (if (string= name "Item") (iterator-item-type own) self-type))
                        ;; and so is a `&mut` of an iterator, and a Box of one
                        ((and behind
                              (or (eq (type-head behind) :iter) (iterator-impl behind)))
                         (if (string= name "Item")
                             (if (eq (type-head behind) :iter)
                                 (second behind)
                                 (iterator-item-type (iterator-impl behind)))
                             self-type)))))))))

(defun operator-of-trait (trait)
  "The operator that the standard TRAIT overloads: :add for Add. NIL if none."
  (loop for (op (name)) on *operator-traits* by #'cddr
        when (string= name (trait-name trait)) return op))

(defun library-impl-p (impl)
  "Is IMPL one that the library has for a type (src/library/std.rs)? Such an
impl says that the type implements the trait, for which types and with what
associated types. It has no functions of its own: what the trait's methods
do for the type is built in (src/library/builtins*.lisp), and nothing is
compiled for it. But one that is written with functions, in Rust, has those,
as an impl of the program's has."
  (and (eq (timpl-crate impl) *std-crate*)
       (not (timpl-written impl))))

(defun built-in-impl-p (impl)
  "Has IMPL no functions of its own? One of the library's for a type has
none (LIBRARY-IMPL-P), and neither has one that a `#[derive]` wrote
\(DERIVE-IMPLS): what the trait's methods do for the type is built in."
  (or (timpl-derived impl) (library-impl-p impl)))

(defun same-impl-p (a b)
  (and (equal (timpl-self-type a) (timpl-self-type b))
       (equal (timpl-args a) (timpl-args b))))

(defun install-impl (impl)
  "Make IMPL an implementation of its trait, in place of any earlier one for
the same type."
  (let* ((trait (timpl-trait impl))
         (old (trait-impls trait)))
    (push (lambda () (setf (trait-impls trait) old)) *undo-log*)
    (setf (trait-impls trait)
          (append (remove-if (lambda (other)
                               (when (same-impl-p other impl)
                                 (replace-impl-template other impl)
                                 (when (timpl-item impl)
                                   (setf (info (timpl-item impl) :replaces) other))
                                 t))
                             old)
                  (list impl)))
    (when (eq trait (std-trait "Copy"))
      (let ((adt (let ((self (prune (timpl-self-type impl))))
                   ;; impl<T> Copy for Pair<T>: the generic definition
                   (and (eq (type-head self) :adt) (find-adt (second self))))))
        (when (and adt (not (adt-copy-p adt)))
          (push (lambda () (setf (adt-copy-p adt) nil)) *undo-log*)
          (setf (adt-copy-p adt) t))))
    impl))

(defun refresh-impl (impl trait)
  "IMPL was made for an earlier definition of TRAIT: the same impl for this
one, less whatever it had taken from the old trait's defaults."
  (let ((new (make-timpl :trait trait :self-type (timpl-self-type impl) :args (timpl-args impl)
                         :explicit-args (timpl-explicit-args impl) :assoc (timpl-assoc impl)
                         :item (timpl-item impl)
                         :params (timpl-params impl) :bounds (timpl-bounds impl)
                         :unsized (timpl-unsized impl)
                         :env (timpl-env impl) :crate (timpl-crate impl)
                         :source (timpl-source impl))))
    (flet ((keep (from to)
             (maphash (lambda (name value)
                        (unless (member name (timpl-defaults impl) :test #'string=)
                          (setf (gethash name to) value)))
                      from)))
      (keep (timpl-methods impl) (timpl-methods new))
      (keep (timpl-consts impl) (timpl-consts new)))
    new))

(defun in-order-of-use (members)
  "MEMBERS, the associated types of an impl, each after those that it names:
`type IntoIter = Box<dyn Iterator<Item = Self::Item>>` after `Item`."
  (let ((placed '()) (begun '()))
    (labels ((named-p (member syn)
               (if (consp syn)
                   (or (equal syn (list "Self" (getf (cdr member) :name)))
                       (cl:some (lambda (part) (named-p member part)) syn))))
             (place (member)
               (unless (member member begun)
                 (push member begun)
                 (dolist (other members)
                   (when (named-p other (getf (cdr member) :type)) (place other)))
                 (push member placed))))
      (mapc #'place members)
      (nreverse placed))))

(defun check-impl-safety (item trait unsafe)
  "ITEM is an impl of the trait called TRAIT: is it an `unsafe impl` where the
trait is UNSAFE to implement, and only there?"
  (cond ((and unsafe (not (getf (cdr item) :unsafe)))
         (coded-error (node-loc item) "E0200" "the trait `~A` requires an `unsafe impl` declaration"
                      trait))
        ((and (getf (cdr item) :unsafe) (not unsafe))
         (coded-error (node-loc item) "E0199" "implementing the trait `~A` is not unsafe" trait))))

(defun marker-impl (item)
  "\"Send\" or \"Sync\", where ITEM is an impl of that trait of the library's, or
the name of another that says nothing here; or NIL. There is nothing for the
impl to hold."
  (let ((syn (getf (cdr item) :trait)))
    (when (and syn (eq (car syn) :t-path) (marker-bound-p syn))
      (multiple-value-bind (own name) (trait-path (second syn))
        (and (null own) (car (member name '("Send" "Sync" "Unpin" "UnwindSafe" "RefUnwindSafe")
                                     :test #'equal)))))))

(defun declare-marker-impl (item name)
  "`unsafe impl<T: Send> Send for Slot<T> {}`: note of the type what the impl
of the trait NAME promises, for THREAD-FAULTS to go by. That is (NAME . asked),
ASKED being what is asked for it of each type argument in its turn: a list with
:SEND and :SYNC in it, or neither."
  (unless (member name '("Send" "Sync") :test #'string=)
    (check-impl-safety item name nil)
    (return-from declare-marker-impl nil))
  (check-impl-safety item name t)
  (multiple-value-bind (env type-params bounds) (generic-scope item)
    (declare (ignore type-params bounds))
    (let* ((*type-env* env)
           (plist (cdr item))
           (self (let ((*self-type* nil)) (resolve (resolve-type (getf plist :type)))))
           (adt (adt-definition self)))
      (flet ((asked (arg)
               (let ((clauses
                       (append (loop for (param bounds) in (getf plist :generics)
                                     when (equal arg (list :param param)) append bounds)
                               (loop for (subject bounds) in (getf plist :where)
                                     when (equal (second subject) (rest arg)) append bounds))))
                 (loop for (marker . said) in '(("Send" . :send) ("Sync" . :sync))
                       when (cl:some (lambda (bound)
                                       (and (eq (car bound) :t-path)
                                            (string= (car (last (second bound))) marker)))
                                     clauses)
                         collect said))))
        (when adt
          (push (cons name (mapcar #'asked (cddr self))) (adt-promised adt)))))))

(defun impl-function-named (item)
  "The function of the runtime's that ITEM, an impl block of the library's,
says does what the one function of its trait does: `#[lisp =
\"ipv4-from-octets\"] impl From<[u8; 4]> for Ipv4Addr {}`. It is IDENTITY
where nothing is to be done, and NIL where the impl says none."
  (let ((named (second (attr-named (getf (cdr item) :attrs) "lisp"))))
    (cond ((null named) nil)
          ((string= named "identity") 'identity)
          (t (runtime-function named item)))))

(defun declare-trait-impl-shell (item)
  "Phase 3a, for `impl Trait<Args> for Type`: who implements what, and the
associated types. Signatures come later, when every impl is known this far.
`impl<T> Trait for Wrapper<T>` is a template, over its type parameters: see
generics.lisp, which also sends the impl made from one for some types through
here (the item then says which template it comes from)."
  (multiple-value-bind (env type-params bounds) (generic-scope item)
    (let* ((plist (cdr item))
           (trait-syn (getf plist :trait))
           (trait (trait-named trait-syn))
           (template (info item :template))
           ;; (an impl of the library's for one of its own types says who
           ;; implements what and no more: the limits below are on what has
           ;; functions to compile)
           (written (and (eq *crate* *std-crate*)
                         (cl:some (lambda (member) (and (eq (car member) :fn) (getf (cdr member) :body)))
                                  (getf plist :items))))
           (library (and (eq *crate* *std-crate*) (not written)))
           (*type-env* env)
           (*scope-bounds* bounds)
           (self-type (let ((*self-type* nil))
                        (resolve (resolve-type (getf plist :type))))))
      (when (and written (null type-params) (null template))
        (rust-error item "an impl of the library's that has functions is a generic one: it is ~
                          compiled with the program that uses it"))
      (unless (or template library)
        (check-impl-safety item (trait-name trait) (getf (cdr (trait-item trait)) :unsafe)))
      (when (type-vars-in self-type)
        (rust-error item "cannot implement a trait for `~A`: say which types, or make it generic ~
                          with a type parameter, as in `impl<T> ~A for Wrapper<T>`"
                    (type-string self-type) (trait-name trait)))
      ;; (every iterator of the library's is one type here, so which of them
      ;; has which function could not be told. A trait without functions asks
      ;; for nothing to be told: all of them then have the mark)
      (when (and (eq (type-head self-type) :iter) (not template) (not library)
                 (plusp (hash-table-count (trait-methods trait))))
        (rust-error item "implementing a trait for `~A` is not supported" (type-string self-type)))
      (when (and (eq (type-head self-type) :dyn) (not template) (not library))
        (already-given trait self-type item)
        (note-impl-for-object trait self-type item))
      ;; `impl Add for &Grid`, `impl Named for &mut T`: an operator's trait or
      ;; one of the program's own, for a reference. (What the library does with
      ;; a value -- prints it, compares it -- it does by what the value is, and
      ;; would never come here.) And `impl IntoIterator for &Grid`, which is how
      ;; a `for` loop goes through a `&Grid`; and `impl PartialEq<Word> for
      ;; &Name`, of two types, which is what `&name == word` asks for, and
      ;; `impl PartialEq<Word> for &str`. And what is made of another thing, or
      ;; of nothing, may be a reference: `impl From<Found<'t>> for &'t str`,
      ;; `impl Default for &Name`. (The library's own are what they say, `impl<T:
      ;; AsFd> AsFd for &T`.)
      (when (and (eq (type-head self-type) :ref) (not template) (not (eq *crate* *std-crate*))
                 (trait-std trait) (not (operator-of-trait trait))
                 (not (member trait (mapcar #'std-trait '("From" "TryFrom" "Default"))))
                 (not (and (eq trait (std-trait "IntoIterator"))
                           (eq (type-head (prune (third self-type))) :adt)))
                 (not (and (member trait (list (std-trait "PartialEq") (std-trait "PartialOrd")))
                           (let ((with (written-trait-arguments trait trait-syn self-type)))
                             (and with (not (could-unify (behind-references (first with))
                                                       (behind-references self-type))))))))
        (rust-error item "implementing `~A` for `~A` is not supported"
                    (trait-name trait) (type-string self-type)))
      (when (eq trait (std-trait "Drop"))
        (let ((adt (adt-definition self-type)))
          ;; (as it is written: it has no variants yet)
          (when (and adt (cl:some (lambda (variant) (eq (getf variant :style) :unit))
                                  (getf (cdr (adt-item adt)) :variants)))
            (rust-error item "`impl Drop` for an enum with a variant that has no fields is not ~
                              supported: such a variant is a Lisp keyword, which does not know ~
                              what enum it belongs to")))
        (setf (crate-drops *crate*) t)) ; see drops.lisp
      (when (and (eq trait (std-trait "Iterator")) (not (adt-definition self-type)) (not library))
        (rust-error item "`Iterator` can only be implemented for a struct or an enum here, not for `~A`"
                    (type-string self-type)))
      ;; rt-io.lisp finds a reader's `read` and a writer's `write` by what the
      ;; object is, and only a struct or an enum has any of its own there
      (when (and (member trait (mapcar #'std-trait '("Read" "BufRead" "Write" "Seek" "fmt::Write")))
                 (not (adt-definition self-type))
                 (not library))
        (rust-error item "`~A` can only be implemented for a struct or an enum here, not for `~A`"
                    (trait-known-as trait) (type-string self-type)))
      (multiple-value-bind (args explicit) (trait-arguments trait trait-syn self-type)
        (let ((impl (make-timpl :trait trait :self-type self-type :args args
                                :explicit-args explicit :item item
                                :params type-params :bounds bounds :env env :crate *crate*
                                :unsized (getf plist :unsized)
                                :function (and library (impl-function-named item))
                                :written written
                                :source (source-context) :template template))
              ;; (what the impl says of an associated type is in its own
              ;; words, as in ENV: see IMPL-ENV)
              (*self-type* self-type))
          (dolist (member (in-order-of-use (remove :assoc-type (getf plist :items)
                                                   :key #'car :test-not #'eq)))
            (let ((name (getf (cdr member) :name)))
              (unless (member name (trait-assoc-types trait) :test #'string=)
                (rust-error member "type `~A` is not a member of trait `~A`" name (trait-name trait)))
              (unless (getf (cdr member) :type)
                (rust-error member "the associated type `~A` needs a definition: `type ~:*~A = ...;`" name))
              (push (cons name (let ((*type-env* (append (own-given-env trait name member)
                                                         (assoc-env (timpl-assoc impl)) *type-env*)))
                                 (resolve (resolve-type (getf (cdr member) :type)))))
                    (timpl-assoc impl))))
          (let ((missing (remove-if (lambda (name) (assoc name (timpl-assoc impl) :test #'string=))
                                    (trait-assoc-types trait))))
            (when missing
              (rust-error item "not all trait items implemented, missing: ~{`~A`~^, ~}" missing)))
          ;; one made from a template is found through the template
          (unless template (install-impl impl))
          (setf (info item :impl) impl))))))

;;; ------------------------------------------------------------------
;;; A type as part of a Lisp name
;;;
;;; What `impl Stamp for Rc<Batch>` defines is named after the type, and so is
;;; what is made from `fn label<T>` for it: RC<BATCH>.STAMP.STAMP,
;;; LABEL<RC<BATCH>>. Such a name is short, and leaves out what tells some
;;; types apart: the module that the `Batch` in an `Rc` is in, the `mut` of a
;;; `&mut`, that an `Option` is the program's own and a `Unit` its struct. So
;;; a crate keeps which type has which name (in its table of names). The first type
;;; that comes to a name has it. Another type that comes to it afterwards is
;;; written in full, RC<LOOM.BATCH>, &MUT.I32, CRATE.UNIT: two types never have
;;; one name, and where no two would have, every name is the short one.

(defun library-symbol-p (sym)
  "Does SYM name a struct, an enum or a trait of the standard library?"
  (let ((package (symbol-package sym)))
    (or (own-package-p package) (library-package-p package))))

(defun symbol-full-name (sym)
  "SYMBOL-KEY-NAME, for a type that is written in full: what the crate itself
declares, in no module, is in CRATE, and what another crate declares so is in
that crate's package. The library's are what they are called."
  (let ((package (symbol-package sym)))
    (cond ((or (null package) (gethash package *module-packages*) (library-symbol-p sym))
           (symbol-key-name sym))
          ((eq package (crate-package *crate*)) (format nil "CRATE.~A" (symbol-name sym)))
          (t (format nil "~A.~A" (package-name package) (symbol-name sym))))))

(defun spell-value (value)
  "VALUE, which a const parameter stands for, as part of a Lisp name: 16, TRUE, 'x'."
  (if (characterp value) (format nil "'~A'" value) (format nil "~A" value)))

(defun spell-type (ty full)
  "The type TY as part of a Lisp name: I32, VEC<I32>, TUPLE<I32*BOOL>, &STR,
RC<BATCH>, each part of it by the name that it has (see TYPE-KEY-NAME). With
FULL, nothing is left out that tells it from another type, in any part."
  (let ((ty (prune ty)))
    (cond ((eq ty :unit) "UNIT")
          ((const-value-p ty) (spell-value ty))
          ((keywordp ty) (symbol-name ty))
          ((tv-p ty) "_")
          (t (labels ((part (ty) (if full (spell-type ty t) (type-key-name ty)))
                      (named (sym) (if full (symbol-full-name sym) (symbol-key-name sym)))
                      (of (head &rest parts)
                        (format nil "~A<~{~A~^*~}>" head (mapcar #'part parts))))
               (case (car ty)
                 (:adt (if (cddr ty)    ; PAIR<I32*STRING>
                           (apply #'of (named (second ty)) (cddr ty))
                           (named (second ty))))
                 (:fn (format nil "FN<~{~A~^*~}>~@[->~A~]" (mapcar #'part (second ty))
                              (and (not (eq (prune (third ty)) :unit)) (part (third ty)))))
                 (:iter (of "ITER" (second ty)))
                 (:dyn (format nil "DYN<~{~A~^+~}>"
                               (loop for sym in (second ty)
                                     for (args . assoc) in (object-arguments ty)
                                     for given = (remove :unsaid (append args (mapcar #'cdr assoc)))
                                     collect (if given (apply #'of (named sym) given) (named sym)))))
                 (:vec (of "VEC" (second ty)))
                 (:option (of "OPTION" (second ty)))
                 (:slice (of "SLICE" (second ty)))
                 (:array (format nil "ARRAY<~A*~D>" (part (second ty)) (third ty)))
                 (:result (of "RESULT" (second ty) (third ty)))
                 (:tuple (apply #'of "TUPLE" (cdr ty)))
                 (:box (of "BOX" (second ty)))
                 (:ref (format nil "&~:[~;MUT.~]~A" (and full (second ty)) (part (third ty))))
                 (:ptr (format nil "*~:[CONST~;MUT~].~A" (second ty) (part (third ty))))
                 (t (if (and full (eq (car ty) :std))
                        ;; (as TYPE-STRING writes it, but for its parts)
                        (format nil "~A<~:[~;'_,~]~{~A~^,~}>"
                                (string-upcase (or (cdr (assoc (second ty) *written-with-module*))
                                                   (second (assoc (second ty) *std-generics*))))
                                (guard-inner ty) (mapcar #'part (arguments-shown ty)))
                        (string-upcase (remove #\Space (type-string ty)))))))))))

(defun type-as-named (ty)
  "TY, as what a name is the name of: in full, and without what two types
may differ in and still be one type to what is named after them. (That is how
an `Fn` may be called, and whether a trait object was written `impl Trait`.)"
  (let ((ty (prune ty)))
    (cond ((atom ty) ty)
          ((eq (car ty) :fn)
           (list :fn (mapcar #'type-as-named (second ty)) (type-as-named (third ty))))
          ((eq (car ty) :dyn)
           (list* :dyn (second ty) nil (mapcar #'type-as-named (cdddr ty))))
          (t (map-type #'type-as-named ty)))))

(defun type-key-name (ty)
  "A Rust type as part of a Lisp function name: I32, VEC<I32>, TUPLE<I32*BOOL>,
&STR (so that `impl From<&Name>` and `impl From<Name>` get a name each). It is
the name of this type alone, in this crate. A type that would have the name
of another is written in full instead; one of the library, for which that is
no other name, as STD.OPTION<U8>; and with a number after it, should even
that be the name of another type."
  (let ((short (spell-type ty nil)))
    (if (and *crate* (concrete-type-p ty) (not (const-value-p ty)))
        (let ((ty (type-as-named ty)))
          ;; (the crate's one table of names keeps which type has which: see
          ;; NAME-IN-CRATE, in names.lisp)
          (values
           (name-in-crate ty :type-key short
                          :otherwise
                          (lambda ()
                            (let ((full (spell-type ty t)))
                              (if (and (string= full short)
                                       (or (atom ty)
                                           (case (car ty)
                                             (:ref nil)
                                             (:adt (library-symbol-p (second ty)))
                                             (t t))))
                                  (format nil "STD.~A" full)
                                  full))))))
        short)))

(defun type-own-name (ty)
  "TYPE-KEY-NAME for a name in the package that the struct or enum TY is in
itself: the module that it is in goes without saying there."
  (let ((ty (prune ty)))
    (if (and (consp ty) (eq (car ty) :adt))
        (format nil "~A~@[<~{~A~^*~}>~]" (symbol-name (second ty)) (mapcar #'type-key-name (cddr ty)))
        (type-key-name ty))))

(defun impl-name-prefix (impl)
  "CIRCLE.SHAPE, V2.MUL<F64>: what the functions of an impl are named after."
  (format nil "~A.~A~@[<~{~A~^*~}>~]"
          (type-key-name (timpl-self-type impl))
          (symbol-key-name (trait-sym (timpl-trait impl)))
          (and (plusp (timpl-explicit-args impl))
               (mapcar #'type-key-name (subseq (timpl-args impl) 0 (timpl-explicit-args impl))))))

(defun impl-trait-string (impl)
  (format nil "~A~@[<~{~A~^, ~}>~]"
          (trait-name (timpl-trait impl))
          (and (plusp (timpl-explicit-args impl))
               (mapcar #'type-string (subseq (timpl-args impl) 0 (timpl-explicit-args impl))))))

(defun impl-path (impl name)
  (format nil "<~A as ~A>::~A" (type-string (timpl-self-type impl)) (impl-trait-string impl) name))

(defun declared-pointer (trait tm)
  "The type that TM, a method of TRAIT, is written with for its `self`, where
that is a pointer to a `Self`, `self: Rc<Self>`; or NIL. Self is a type
parameter in it."
  (let ((syn (getf (cdr (tmethod-item tm)) :self-pointer)))
    (and syn
         (call-with-trait-names
          trait (lambda ()
                  (let ((*self-type* (list :param "Self")))
                    (with-trait-scope (trait) (prune (resolve-type syn)))))))))

(defun pointed-self (trait tm ty)
  "What Self is where TM, a method of TRAIT that takes a pointer to one, is
given a TY by the trait's own name: the `Kite` of a `Pin<&mut Kite>`. NIL where
TM takes no pointer, and where TY is not the one that it takes."
  (let ((declared (declared-pointer trait tm)))
    (and declared (cdr (assoc "Self" (matched-params declared ty) :test #'equal)))))

(defun called-on-a-cell-p (trait tm)
  "Does TM, a method of TRAIT, take an Rc or an Arc, `self: Rc<Self>`? What is
there when the program runs is then no object of a class of its own, and says
by what it holds which function is meant: see SHARED-IMPL."
  (let ((ty (declared-pointer trait tm)))
    (and ty (rc-inner ty) (not (eq (type-head ty) :box)))))

(defun impl-method-symbol (impl tm where)
  "The Lisp function for IMPL's version of the trait method TM: the trait's
generic function when a struct implements a trait of yours, else a function
of the impl's own."
  (cond ((timpl-params impl) nil)       ; a template: each impl made from it has its own
        ((and (tmethod-sym tm) (struct-type-p (timpl-self-type impl))
              (not (called-on-a-cell-p (timpl-trait impl) tm)))
         (tmethod-sym tm))
        (t (lisp-symbol (format nil "~A.~A" (impl-name-prefix impl) (lisp-name (tmethod-name tm)))
                        :function (impl-path impl (tmethod-name tm)) where))))

(defun trait-signature (tm impl)
  "The signature that TM, a method of IMPL's trait, has in IMPL."
  (let ((*type-env* (impl-env impl))
        (*self-type* (timpl-self-type impl)))
    (with-trait-scope ((timpl-trait impl))
      (make-signature (tmethod-item tm)
                      (format nil "~A::~A" (trait-name (timpl-trait impl)) (tmethod-name tm))
                      nil :self-type (timpl-self-type impl) :generic t))))

(defun method-template (impl member name params bounds)
  "The method NAME of IMPL, written as the fn MEMBER, has type parameters of
its own, PARAMS: a GFN, from which a Lisp function is made for each set of
types the method is called with. (In an impl that is itself a template, it
only says what the method looks like: see TENTATIVE-IMPL.)"
  (let* ((path (impl-path impl name))
         (sig (make-signature member path nil :self-type (timpl-self-type impl) :generic t)))
    (make-gfn :name path :item member :params params :own (length params) :bounds bounds
              :sig sig :env (fsig-env sig) :self-type (timpl-self-type impl) :impl impl
              :crate *crate* :source (source-context))))

(defun check-conformance (member sig wanted)
  (when (and (fsig-self-kind sig) (fsig-self-kind wanted)
             (not (if (fsig-receiver wanted)
                      (and (fsig-receiver sig)
                           (could-unify (fsig-receiver sig) (fsig-receiver wanted)))
                      (null (fsig-receiver sig)))))
    (coded-error (node-loc (or (getf (cdr member) :self-pointer) member)) "E0053"
                 "method `~A` has an incompatible type for trait" (getf (cdr member) :name))
    (return-from check-conformance nil))
  (unless (and (eq (fsig-self-kind sig) (fsig-self-kind wanted))
               (= (length (fsig-params sig)) (length (fsig-params wanted)))
               (every #'could-unify (fsig-params sig) (fsig-params wanted))
               (could-unify (fsig-ret sig) (fsig-ret wanted)))
    (rust-error member "method `~A` has an incompatible type for the trait~%  the trait says: ~A~%   the impl says: ~A"
                (getf (cdr member) :name) (fsig-string wanted) (fsig-string sig)))
  ;; (whoever calls it knows it by the trait, and goes by what that says)
  (when (fsig-tracks wanted) (setf (fsig-tracks sig) t))
  (unless (eq (fsig-unsafe sig) (fsig-unsafe wanted))
    (coded-error (node-loc member) "E0053" "method `~A` has an incompatible type for trait"
                 (getf (cdr member) :name))))

(defun impl-const (impl name type-syn value where)
  "The constant NAME of IMPL, an impl of a trait. WHERE: what declares it."
  (let* ((path (impl-path impl name))
         ;; (a template has no constant, and each impl made from it has its
         ;; own: what a template's would be called is its own name all the same)
         (sym (lisp-symbol (format nil "+~A.~A+" (impl-name-prefix impl) (lisp-name name))
                           :constant path where)))
    (make-gvar :name path :kind :const :sym sym
               :type (resolve (resolve-type type-syn))
               :value value
               :home (constant-home))))

(defun declare-trait-impl (item)
  "Phase 3b: the signatures of the functions and constants of
`impl Trait for Type`, each held against what the trait says."
  (let* ((impl (info item :impl))
         (trait (timpl-trait impl))
         (self-type (timpl-self-type impl))
         (*self-type* self-type)
         (*type-env* (impl-env impl t))
         (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*)))
    (dolist (member (getf (cdr item) :items))
      (let ((name (getf (cdr member) :name)))
        (ecase (car member)
          (:assoc-type nil)
          (:fn
           (let ((tm (or (gethash name (trait-methods trait))
                         (rust-error member "method `~A` is not a member of trait `~A`"
                                     name (trait-name trait)))))
             (multiple-value-bind (env own bounds) (generic-scope member)
               (declare (ignore env))
               (let* (;; (the trait's B is not the impl's: see NAME-KEPT-APART)
                      (*kept-apart* (cons (tmethod-item tm) (timpl-params impl)))
                      (theirs (let ((*type-env* (impl-env impl))) ; (the trait's words)
                                (with-trait-scope (trait)
                                  (nth-value 1 (generic-scope (tmethod-item tm))))))
                      (wanted (trait-signature tm impl))
                      (entry (if own
                                 ;; fn visit<T: Debug>(&mut self, item: &T)
                                 (method-template impl member name own bounds)
                                 (make-signature member (impl-path impl name)
                                                 (impl-method-symbol impl tm member)
                                                 :self-type self-type))))
                 (unless (= (length own) (length theirs))
                   (rust-error member "method `~A` has ~D type parameter~:P but its trait declaration ~
                                       has ~D type parameter~:P"
                               name (length own) (length theirs)))
                 (check-conformance member
                                    (if own (gfn-sig entry) entry)
                                    ;; (the impl may call them by other names)
                                    (if own
                                        (subst-sig wanted
                                                   (loop for theirs-name in theirs
                                                         for mine in own
                                                         collect (cons theirs-name (list :param mine))))
                                        wanted))
                 (when own
                   ;; an earlier definition of the same impl: what was made from it
                   (let* ((replaced (info item :replaces))
                          (old (and replaced (gethash name (timpl-methods replaced)))))
                     (when (gfn-p old) (replace-template old entry member))))
                 (setf (gethash name (timpl-methods impl)) entry)
                 ;; `hash<H: Hasher>` is the type's function (docs/adr/0022), and
                 ;; that is the one for any hasher there is: it is made now,
                 ;; whether or not the program calls it by name
                 ;; (not of an impl that is itself a template: of each made from it)
                 (when (and own (eq trait (std-trait "Hash")) (null (timpl-params impl))
                            (not (library-impl-p impl)))
                   (fn-instance entry (any-hasher)))))))
          (:const
           (let ((declared (or (gethash name (trait-consts trait))
                               (rust-error member "const `~A` is not a member of trait `~A`"
                                           name (trait-name trait))))
                 (gvar (impl-const impl name (getf (cdr member) :type) (getf (cdr member) :value)
                                   member)))
             ;; (what the trait says of its type is in the trait's words)
             (unless (could-unify (gvar-type gvar)
                                  (let ((*type-env* (impl-env impl)))
                                    (with-trait-scope (trait)
                                      (resolve (resolve-type (getf (cdr declared) :type))))))
               (rust-error member "const `~A` has an incompatible type for the trait" name))
             (setf (gethash name (timpl-consts impl)) gvar))))))
    ;; (what an impl of the library's leaves out is built in: LIBRARY-IMPL-P)
    (let ((missing '()))
      (unless (library-impl-p impl)
        (dolist (member (getf (cdr (trait-item trait)) :items))
          (let ((name (getf (cdr member) :name)))
            (case (car member)
              (:fn (unless (or (getf (cdr member) :body)
                               ;; (one that the library's trait gives: see
                               ;; DECLARE-ITERATOR-TRAIT)
                               (attr-named (getf (cdr member) :attrs) "provided")
                               (gethash name (timpl-methods impl)))
                     (push name missing)))
              (:const (unless (or (getf (cdr member) :value) (gethash name (timpl-consts impl)))
                        (push name missing)))))))
      (when missing
        (rust-error item "not all trait items implemented, missing: ~{`~A`~^, ~}" (nreverse missing))))))

(defun explicit-work (impl item)
  "What there is to compile in the impl block ITEM: a list of
\(impl :fn fn-item fsig tmethod) and (impl :const gvar const-item)."
  (loop for member in (getf (cdr item) :items)
        for name = (getf (cdr member) :name)
        ;; (a method with type parameters of its own is compiled when it is used)
        when (and (eq (car member) :fn) (fsig-p (gethash name (timpl-methods impl))))
          collect (list impl :fn member (gethash name (timpl-methods impl))
                        (gethash name (trait-methods (timpl-trait impl))))
        when (eq (car member) :const)
          collect (list impl :const (gethash name (timpl-consts impl)) member)))

(defun instantiate-defaults (impl)
  "Give IMPL its own copy of every default method and constant of its trait
that it does not define itself. Returns what there is to compile, as
EXPLICIT-WORK does."
  (let* ((trait (timpl-trait impl))
         (*self-type* (timpl-self-type impl))
         (*type-env* (impl-env impl))
         (work '()))
    (dolist (member (getf (cdr (trait-item trait)) :items))
      (let ((name (getf (cdr member) :name)))
        (case (car member)
          (:fn
           (when (and (getf (cdr member) :body) (not (gethash name (timpl-methods impl))))
             (let* ((tm (gethash name (trait-methods trait)))
                    (copy (copy-ast member))
                    (*kept-apart* (cons copy (timpl-params impl))))
               (push name (timpl-defaults impl))
               (multiple-value-bind (env own bounds)
                   (with-trait-scope (trait) (generic-scope copy))
                 (declare (ignore env))
                 (if own
                     ;; made for each set of types it is called with: and what
                     ;; a `where` of its own asks of `Self` is asked then, with
                     ;; what it asks of its parameters
                     (setf (gethash name (timpl-methods impl))
                           (with-trait-scope (trait)
                             (method-template
                              impl copy name own
                              (append bounds (self-bounds member (timpl-self-type impl))))))
                     (let* ((sym (impl-method-symbol impl tm member))
                            (sig (with-trait-scope (trait)
                                   (make-signature copy (impl-path impl name) sym
                                                   :self-type (timpl-self-type impl))))
                            ;; what a `where` of its own asks: of `Self`, and
                            ;; of what the impl gives the trait's types
                            (asks (with-trait-scope (trait)
                                    (provided-asks member (timpl-self-type impl) bounds))))
                       (setf (fsig-asks sig) asks
                             (gethash name (timpl-methods impl)) sig)
                       ;; (it is provided to the types that meet that, and
                       ;; there is none to compile for another: see
                       ;; REQUIRE-PROVIDED)
                       (unless (and (null (timpl-params impl)) (unmet-of asks))
                         (push (list impl :fn copy sig tm) work))))))))
          (:const
           (when (and (getf (cdr member) :value) (not (gethash name (timpl-consts impl))))
             (let ((gvar (impl-const impl name (getf (cdr member) :type)
                                     (copy-ast (getf (cdr member) :value)) member)))
               ;; (its value is written in the trait: names mean what they mean there)
               (setf (gvar-home gvar) (with-trait-scope (trait) (constant-home)))
               (setf (gethash name (timpl-consts impl)) gvar)
               (push name (timpl-defaults impl))
               (push (list impl :const gvar member) work)))))))
    (nreverse work)))

(defun check-supertraits (impl where &optional place)
  "What IMPL's trait asks of its implementors, the type that IMPL is for has
to implement: each supertrait that it does not is said as rustc says it, at
the type, in the impl block WHERE; or at PLACE, of an impl that a `#[derive]`
wrote. Of an impl for many types at once, a type parameter implements what
the impl asks of it and no more."
  (let* ((trait (timpl-trait impl))
         (self-type (timpl-self-type impl))
         (place (or place (node-loc (getf (cdr where) :type)) (node-loc where)))
         (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*))
         (*params-as-promised* t))
    (dolist (super (trait-supers trait))
      (unless (marker-bound-p super)
        ;; (a bound that says nothing here is taken on trust, as it is
        ;; wherever else it is written)
        (let ((bound (let ((*self-type* self-type)
                           (*type-env* (impl-env impl)))
                       ;; (in the trait's own words, where it is declared)
                       (with-trait-scope (trait)
                         (bound-from-syntax self-type super)))))
          (when bound (require-bound place bound)))))))

(defun check-trait-asks (impl where)
  "What IMPL's trait asks beside the traits above it, the impl block WHERE
has to meet, and what falls short is said as rustc says it (E0277). Of each
associated type, what the trait asks of it where it declares it, `type Part:
Weighed;`: at the type that the impl gives it. And what the trait asks in its
heading or its `where`, of its own parameters for the most part, `trait
Keyed<K: Eq>`: at the type that IMPL is for where it is that type which falls
short, and at the trait's name otherwise. Of an impl for many types at once,
a type parameter implements what the impl asks of it and no more."
  (let* ((trait (timpl-trait impl))
         (self-type (timpl-self-type impl))
         (at-type (or (node-loc (getf (cdr where) :type)) (node-loc where)))
         (at-trait (or (node-loc (getf (cdr where) :trait)) (node-loc where)))
         (clauses (getf (cdr (trait-item trait)) :where))
         (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*))
         (*params-as-promised* t)
         (*self-type* self-type)
         (*type-env* (impl-env impl)))
    (dolist (member (getf (cdr where) :items))
      (when (eq (car member) :assoc-type)
        (let* ((name (getf (cdr member) :name))
               (ty (cdr (assoc name (timpl-assoc impl) :test #'string=))))
          (when ty
            (dolist (syn (declared-bounds trait name))
              (let ((bound (with-trait-scope (trait)
                             (multiple-value-bind (env bounds) (declared-given trait name)
                               (let ((*type-env* (append env *type-env*))
                                     (*scope-bounds* (append bounds *scope-bounds*)))
                                 (bound-from-syntax ty syn))))))
                (when bound
                  (let ((*scope-bounds* (append (nth-value 1 (with-trait-scope (trait)
                                                               (declared-given trait name)))
                                                *scope-bounds*)))
                    (require-bound (or (node-loc (getf (cdr member) :type)) at-type) bound)))))))))
    (when clauses
      (dolist (bound (with-trait-scope (trait)
                       (append (nth-value 2 (generic-scope (list :fn :where clauses)))
                               (self-bounds (trait-item trait) self-type))))
        (require-bound (if (equal (resolve (bound-subject bound)) (resolve self-type))
                           at-type
                           at-trait)
                       bound)))))

(defun finish-traits (items)
  "The last declaration phase: every impl gets the defaults it did not
replace, and each item learns what there is to compile for it."
  (do-items (item items)
    (case (car item)
      (:impl
       (let ((impl (info item :impl)))
         (when impl
           (setf (info item :work) (impl-work impl item)))))
      (:trait
       ;; impls from before this definition of the trait: its defaults, again
       (let ((trait (info item :trait)) (work '()))
         (dolist (impl (trait-impls trait))
           (unless (member (timpl-item impl) items)
             (setf work (append work (if (timpl-item impl)
                                         (with-item-scope ((timpl-item impl)) (impl-work impl nil))
                                         (impl-work impl nil))))))
         (setf (info item :work) work))))))

(defun impl-work (impl item)
  "Finish declaring IMPL, written as the impl block ITEM (NIL when only the
defaults of its trait are new): what there is to compile for it. For a
template that is nothing: the impls made from it are compiled, each when it is
first needed."
  (cond ((built-in-impl-p impl) nil)
        ((timpl-params impl)
         (when item
           (check-supertraits impl item)
           (check-trait-asks impl item)
           (check-copy-impl impl item))
         (instantiate-defaults impl)    ; so that it knows of the methods it inherits
         nil)
        (t
         (when item
           (check-supertraits impl item)
           (check-trait-asks impl item)
           (check-copy-impl impl item))
         (append (and item (explicit-work impl item)) (instantiate-defaults impl)))))

;;; ------------------------------------------------------------------
;;; What a `#[derive]` writes
;;;
;;; `#[derive(Clone)] struct Pair<T> { .. }` is Rust's way of writing
;;; `impl<T: Clone> Clone for Pair<T>`: an impl like another, with a bound on
;;; each type parameter. It goes into the table as one (docs/adr/0021). It
;;; has no functions: what cloning, comparing and printing a struct or an
;;; enum do is built in.

(defparameter *derivable-traits*
  '("Debug" "Clone" "Copy" "PartialEq" "Eq" "PartialOrd" "Ord" "Hash" "Default")
  "The traits that `#[derive(...)]` can write an impl of.")

(defun trait-bound (subject trait)
  "SUBJECT: TRAIT, with nothing said of the trait's type arguments: each is
what the trait says it is by default, as the `Rhs = Self` of `PartialEq`."
  (make-bound :subject subject :trait trait
              :args (trait-arguments trait (list :t-path (list (trait-name trait)) nil) subject)
              :assoc nil))

(defun adt-own-bounds (item env &optional known)
  "What the struct or enum ITEM asks of its own type parameters, in its
angle brackets and its where clause: a list of BOUND. ENV says what the
parameters' names mean. (A bound that says how something is called says
nothing of a struct's parameter: that is a type like another there.) With
KNOWN, those that say something here, and an error of none."
  (let ((*type-env* (append env *type-env*))
        (bounds '()))
    (flet ((add (subject syns)
             (dolist (syn syns)
               (when (eq (car syn) :t-path)
                 (let ((bound (if known
                                  (handler-case (bound-from-syntax subject syn)
                                    (rust-compile-error () nil))
                                  (bound-from-syntax subject syn))))
                   (when bound (push bound bounds)))))))
      (loop for (name syns) in (getf (cdr item) :generics)
            do (add (list :param name) syns))
      (let* ((where (getf (cdr item) :where))
             ;; (which trait's `Item` an `I::Item` is, that something is asked of)
             (*scope-bounds* (append bounds
                                     (plain-bounds where (mapcar #'first (getf (cdr item) :generics)))
                                     *scope-bounds*)))
        (loop for (subject-syn syns) in where
              do (add (resolve (resolve-type subject-syn)) syns))))
    (nreverse bounds)))

(defun derived-impls-of (sym)
  "Every impl in the table that a derive wrote for the struct or enum SYM."
  (loop for name in *derivable-traits*
        for trait = (std-trait name)
        when trait
          append (remove-if-not (lambda (impl)
                                  (and (timpl-derived impl)
                                       (eq (second (timpl-self-type impl)) sym)))
                                (trait-impls trait))))

(defun parameters-types-in-fields (item env own-bounds)
  "The associated types of its own type parameters that the fields of ITEM, a
struct or an enum, are written with: the `G::Output` of a `Vec<G::Output>`.
It is by how they are written that `#[derive]` knows them: of a `<G as
Gen>::Output` it knows nothing, here as in rustc. OWN-BOUNDS is what ITEM asks
of its parameters."
  (let ((*type-env* (append env *type-env*))
        (*scope-bounds* (append own-bounds *scope-bounds*))
        (params (mapcar #'first (getf (cdr item) :generics)))
        (found '()))
    (labels ((look (syn)
               (when (consp syn)
                 (when (and (eq (car syn) :t-path) (rest (second syn))
                            (member (first (second syn)) params :test #'equal))
                   ;; (what is no type is said where the field is declared)
                   (handler-case (pushnew (resolve (resolve-type syn)) found :test #'equal)
                     (rust-compile-error () nil)))
                 (loop for rest = syn then (cdr rest)
                       while (consp rest) do (look (car rest))))))
      (dolist (fields (if (eq (car item) :struct)
                          (list (getf (cdr item) :fields))
                          (loop for variant in (getf (cdr item) :variants)
                                collect (getf variant :fields))))
        (loop for (nil type) in fields do (look type))))
    (nreverse found)))

(defun derive-impls (adt item)
  "Put into the table the impls that the `#[derive(...)]`s of ITEM write for
ADT, the struct or enum that it declares: one for each trait named, which
asks the same trait of each type parameter and of each associated type of one
that a field is written with. Those of an earlier definition of the type go."
  (let* ((sym (adt-sym adt))
         (params (adt-params adt))
         (own (mapcar (lambda (name) (list :param name)) params))
         (env (append (mapcar #'cons params own)
                      (const-entries (getf (cdr item) :generics) #'fourth)))
         (self-type (list* :adt sym own))
         (traits (intersection (derived-traits item) *derivable-traits* :test #'string=))
         (own-bounds (and traits (adt-own-bounds item env)))
         (asked-of (and traits
                        (append (type-arguments adt own)
                                (and params (parameters-types-in-fields item env own-bounds)))))
         (phantom (and (eq *crate* *std-crate*) (string= (adt-name adt) "PhantomData"))))
    (dolist (old (derived-impls-of sym))
      (let* ((trait (timpl-trait old))
             (before (trait-impls trait)))
        (push (lambda () (setf (trait-impls trait) before)) *undo-log*)
        (setf (trait-impls trait) (remove old before))))
    (dolist (name (derived-traits item))
      (when (member name *derivable-traits* :test #'string=)
        (let* ((trait (std-trait name))
               (*self-type* self-type)
               (impl (make-timpl
                      :trait trait :self-type self-type
                      :args (let ((*type-env* (append env *type-env*)))
                              (trait-arguments trait (list :t-path (list name) nil) self-type))
                      :explicit-args 0 :derived t :unsized t
                      :params params :env env :crate *crate* :source (source-context)
                      ;; (the library's PhantomData<T> is all of these whatever T is;
                      ;; and the default of an enum is a variant that has nothing
                      ;; in it, of which nothing is asked)
                      :bounds (and (not phantom)
                                   (append own-bounds
                                           (unless (and (eq (car item) :enum)
                                                        (string= name "Default"))
                                             (mapcar (lambda (type) (trait-bound type trait))
                                                     asked-of)))))))
          (install-impl impl))))))

;;; ------------------------------------------------------------------
;;; What a `#[derive]` asks of the fields
;;;
;;; What a derive writes does to a value what it does to each of its fields:
;;; so the type of each has to have the trait. rustc finds one that has not
;;; when it compiles what the derive wrote, and says so at the field, in the
;;; words of what stands there: of a bound for most, of an `==` for
;;; PartialEq. Nothing is written here, and the table is asked the same.

(defun derive-fields (item adt)
  "The fields of the struct or enum ITEM, which ADT is: each (place . type),
in a list for the struct, or in one for each variant of the enum."
  (flet ((those (written fields)
           (loop for syntax in written
                 for field in fields
                 collect (cons (or (node-loc syntax) (node-loc item)) (field-type field)))))
    (if (eq (car item) :struct)
        (list (those (getf (cdr item) :fields) (adt-fields adt)))
        (loop for syntax in (getf (cdr item) :variants)
              for variant in (adt-variants adt)
              collect (those (getf syntax :fields) (variant-fields variant))))))

(defun unmet-within-error (place part whole trait notes)
  "The error that rustc has where PART, one of the types that the tuple type
WHOLE is made of, has not TRAIT, and a tuple is by itself what was asked, as
it is Clone: at PLACE, of the part, and in which tuple."
  (let ((*as-rustc-names* t))
    (loc-error place
               (format nil "~A in `~A`" (unmet-message part trait nil) (type-said whole))
               :code "E0277"
               :label (format nil "within `~A`, the trait `~A` is not implemented for `~A`"
                              (type-said whole) (trait-said trait nil part) (type-said part))
               :notes (cons (list (format nil "required because it appears within the type `~A`"
                                          (type-said whole)))
                            notes))))

(defun say-unmet-within (place part whole trait notes)
  "Say what UNMET-WITHIN-ERROR has."
  (say-kept (unmet-within-error place part whole trait notes)))

(defun copy-refused (place note &optional field-place)
  "Say that a type cannot be Copy, as rustc does: E0204 at PLACE, where the
type is named; FIELD-PLACE is where a field is that is not Copy, if that is
known. NOTE is said after, if there is one."
  (say-kept
   (loc-error place "the trait `Copy` cannot be implemented for this type"
              :code "E0204"
              :notes (append (and field-place
                                  (list (list "this field does not implement `Copy`"
                                              (car field-place) (cdr field-place))))
                             (and note (list (list note)))))))

(defun check-copy-impl (impl item)
  "IMPL is an `impl Copy for ...` that is written out, as the impl block ITEM.
A struct or an enum with a field that is not Copy cannot be: of what IMPL
asks of the type parameters, each is Copy only if it is asked to be."
  (let ((copy (std-trait "Copy"))
        (self (prune (timpl-self-type impl))))
    (when (and copy (eq (timpl-trait impl) copy) (eq (type-head self) :adt))
      (let* ((adt (find-adt (second self)))
             (bindings (and adt (mapcar #'cons (adt-params adt) (cddr self))))
             (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*))
             (*params-as-promised* t))
        (flet ((not-copy-p (field)
                 (eq (implements (subst-params (field-type field) bindings) copy nil) :no)))
          (when (and adt
                     (or (cl:some #'not-copy-p (adt-fields adt))
                         (cl:some (lambda (variant) (cl:some #'not-copy-p (variant-fields variant)))
                                  (adt-variants adt))))
            (copy-refused (or (node-loc (getf (cdr item) :type)) (node-loc item)) nil)))))))

;;; What a `#[derive]` names is a derive macro, and there are nine: the
;;; library's, which the prelude brings in, and which may be named by the
;;; path of the trait that each is called after. A program has none of its
;;; own. So any other name is none, and so is any path that leads to no
;;; trait of the nine: rustc says which name of the path it could not find,
;;; and where.

(defun derive-macro-at-p (segs)
  "Is SEGS, a path of several names that a `#[derive]` names, that of a
derive macro? Each is where the library declares the trait of its name, or
has that from; and the preludes have them all, those of the two traits that
they have not as well, `Debug` and `Hash`."
  (let ((name (car (last segs))))
    (and (member name *derivable-traits* :test #'string=)
         (multiple-value-bind (binding rest trouble base)
             (walk-path segs (here) :type :frames (frames))
           (if (eq (first trouble) :unresolved)
               (and (= (second trouble) (1- (length segs)))
                    (module-p base)
                    (library-module-p base)
                    (cdr (module-path base))
                    (string= (first (module-path base)) "prelude"))
               (and binding
                    (null rest)
                    (eq (binding-kind binding) :trait)
                    (library-binding-p binding)
                    (string= (key-name (binding-key binding)) name))))
         t)))

(defun check-derive-path (segs)
  "Say what rustc says of SEGS, a path that a `#[derive]` names, where it is
not that of a derive macro."
  (let ((last (1- (length segs))))
    (flet ((not-there (n)
             (let ((at (segment-loc segs n))
                   (name (nth n segs)))
               (cond ((zerop n)
                      (coded-error at "E0433" "cannot find ~:[module or crate~;type~] `~A` in this scope"
                                   (upper-case-p (char name 0)) name))
                     ((and (= n 1) (string= (first segs) "crate"))
                      (coded-error at "E0433" "cannot find `~A` in the crate root" name))
                     (t (coded-error at "E0433" "cannot find `~A` in `~A`" name (nth (1- n) segs)))))))
      (cond ((zerop last)
             (unless (member (first segs) *derivable-traits* :test #'string=)
               (coded-error (segment-loc segs 0) nil "cannot find derive macro `~A` in this scope"
                            (first segs))))
            ((derive-macro-at-p segs))
            ;; the path may lead somewhere or not
            (t (let ((trouble (nth-value 2 (walk-path segs (here) :type :frames (frames)))))
                 (not-there (if (eq (first trouble) :unresolved) (second trouble) last))))))))

(defun check-default-variant (item)
  "ITEM is an enum with `#[derive(Default)]`: its default is the variant that
is marked `#[default]`, which is one, and one with nothing in it. Say what
rustc says where that is not so."
  (let* ((at (or (derive-loc item "Default") (name-loc item) (node-loc item)))
         (marked (remove-if-not (lambda (variant) (attr-named (getf variant :attrs) "default"))
                                (getf (cdr item) :variants)))
         (filled (remove :unit marked :key (lambda (variant) (getf variant :style)))))
    (cond (filled
           (dolist (variant filled)
             (coded-error (or (node-loc variant) at) nil
                          "the `#[default]` attribute may only be used on unit enum variants")))
          ((null marked)
           (coded-error at "E0665" "`#[derive(Default)]` on enum with no `#[default]`"))
          ((cdr marked) (coded-error at nil "multiple declared defaults")))))

(defun check-derive-names (item)
  "Say what rustc says of what the `#[derive]`s of the struct or enum ITEM
name, where that is no derive macro, and of an enum's default."
  (dolist (attr (getf (cdr item) :attrs))
    (when (equal (first attr) "derive")
      (mapc #'check-derive-path (derive-paths attr))))
  (when (and (eq (car item) :enum) (derives-p item "Default"))
    (check-default-variant item)))

(defun check-derives (item)
  "Say what rustc says of each `#[derive]` of the struct or enum ITEM that
cannot be: one of what is no derive macro, one whose trait asks another of
the type that it has not, and one of a trait that the type of a field has
not."
  (check-derive-names item)
  (let* ((adt (info item :adt))
         (impls (and adt (derived-impls-of (adt-sym adt))))
         (groups (and impls (derive-fields item adt)))
         (enum (eq (car item) :enum))
         (at-name (or (name-loc item) (node-loc item))))
    (flet ((derives-p (name)
             (find name impls :key (lambda (impl) (trait-name (timpl-trait impl)))
                              :test #'string=)))
      (dolist (impl impls)
        (let* ((trait (timpl-trait impl))
               (name (trait-name trait))
               (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*))
               (*params-as-promised* t)
               (*self-type* (timpl-self-type impl))
               (*type-env* (append (timpl-env impl) *type-env*))
               (origin (format nil "this error originates in the derive macro `~A`" name)))
          (labels ((lacking-p (ty)
                     (eq (implements ty trait (bound-args (trait-bound ty trait))) :no))
                   (each-lacking (say)
                     ;; SAY is called with the place and the type of each field
                     ;; that has not the trait, and with what was said so far of
                     ;; the struct or the variant that it is in
                     (dolist (group groups)
                       (let ((said '()))
                         (loop for (place . ty) in group
                               when (lacking-p ty)
                                 do (let ((now (funcall say place ty said)))
                                      (when now (push now said))))))))
            (check-supertraits impl item at-name)
            (cond
              ;; (the default of an enum is one of its variants, with nothing in it)
              ((and enum (string= name "Default")))
              ((string= name "Copy")
               (let ((field (cl:some (lambda (group)
                                       (find-if (lambda (field) (lacking-p (cdr field))) group))
                                     groups)))
                 (when field (copy-refused at-name origin (car field)))))
              ;; `self.a == other.a`: and of a variant, `a == b` of what it lends
              ((string= name "PartialEq")
               (each-lacking
                (lambda (place ty said)
                  (declare (ignore said))
                  (let ((*as-rustc-names* t))
                    (say-kept
                     (loc-error place
                                (format nil "binary operation `==` cannot be applied to type `~A`"
                                        (type-said (if enum (list :ref nil ty) ty)))
                                :code "E0369"
                                :notes (append (missing-impl-notes trait (list ty) ty)
                                               (list (list origin))))))
                  nil)))
              ;; (with `Ord` beside it, it is that which is asked of each field)
              ((string= name "PartialOrd")
               (unless (derives-p "Ord")
                 (each-lacking
                  (lambda (place ty said)
                    (declare (ignore said))
                    ;; what the field is compared with is not said where it
                    ;; is written, and rustc has it as `_`
                    (multiple-value-bind (of leaf with) (unmet-leaf ty trait (list (fresh)))
                      (say-kept (unmet-error place of leaf with :notes (list origin))))
                    nil))))
              ;; one call prints all the fields of a struct, or of a variant:
              ;; and rustc says once what is asked of them more than once
              ((string= name "Debug")
               (each-lacking
                (lambda (place ty said)
                  (multiple-value-bind (of leaf) (unmet-leaf ty trait nil)
                    (let ((reason (cons (resolve of) leaf)))
                      (unless (member reason said :test #'equal)
                        (say-unmet place ty trait nil :notes (list origin))
                        reason))))))
              (t
               (each-lacking
                (lambda (place ty said)
                  (declare (ignore said))
                  ;; (a tuple is Clone by itself, where each of its parts is:
                  ;; and rustc says of each that is not, and in which tuple)
                  (let* ((whole (prune ty))
                         (parts (and (string= name "Clone") (eq (type-head whole) :tuple)
                                     (remove-if-not
                                      (lambda (part)
                                        (and (lacking-p part)
                                             (equal (resolve (unmet-leaf part trait nil))
                                                    (resolve part))))
                                      (rest whole)))))
                    (if parts
                        (dolist (part parts)
                          (say-unmet-within place part whole trait (list (list origin))))
                        (say-unmet place ty trait (bound-args (trait-bound ty trait))
                                   :notes (list origin))))
                  nil))))))))))

;;; ------------------------------------------------------------------
;;; Who implements what

(defun head-apart-p (pattern ty)
  "Can it be seen at once that the types PATTERN and TY, both pruned, do not
unify: are they two different kinds of type, with no variable in the way?"
  (cond ((tv-p pattern) nil)
        ((tv-p ty) nil)
        ((atom pattern) (not (eq pattern ty)))
        ((eq (car pattern) :param) nil)
        ((atom ty) t)
        ((not (eq (car pattern) (car ty))) t)
        ((member (car pattern) '(:adt :std)) (not (eq (second pattern) (second ty))))
        (t nil)))

(defvar *implements-depth* 0)

(defun impl-verdict (impl ty args assoc unknown)
  "Is IMPL, of the table, an impl for the type TY, with the trait's type
arguments ARGS where those are given, and with what ASSOC says of its
associated types? => :yes, :no, or :maybe where that hangs on a type that is
not known yet. Its own bounds have to hold. UNKNOWN: the inference variables
in what is asked that may be any type at all; an impl that is for the types
asked about only if one of those is some one type says no more than that it
may be: `impl Default for Rc<str>`, of an `Rc<_>`. Nothing is settled by
asking."
  (if (head-apart-p (timpl-self-type impl) ty)
      :no
      (let* ((*tvs* *tvs*)              ; (what is made here is gone when this is)
             (bindings (impl-bindings impl)))
        (flet ((written (ty) (if bindings (subst-params ty bindings) ty)))
          (with-trial-unification
            (if (and (unify (written (timpl-self-type impl)) ty)
                     (or (null args)
                         (and (= (length args) (length (timpl-args impl)))
                              (every (lambda (theirs mine) (unify (written theirs) mine))
                                     (timpl-args impl) args)))
                     (every (lambda (wanted)
                              (let ((theirs (cdr (assoc (car wanted) (timpl-assoc impl)
                                                        :test #'string=))))
                                (or (null theirs) (unify (written theirs) (cdr wanted)))))
                            assoc))
                (let ((verdict (if (cl:some (lambda (v) (not (tv-p (prune v)))) unknown)
                                   :maybe
                                   :yes)))
                  (flet ((ask (bound)
                           (implements (written (bound-subject bound)) (bound-trait bound)
                                       (mapcar #'written (bound-args bound))
                                       (loop for (name . ty) in (bound-assoc bound)
                                             collect (cons name (written ty))))))
                    (let ((open '()))
                      (dolist (bound (timpl-bounds impl))
                        (ecase (ask bound)
                          (:yes)
                          (:maybe (push bound open))
                          (:no (return-from impl-verdict :no))))
                      ;; (what one bound says of a parameter, another may ask
                      ;; about: of `impl<T: Clone, V: Borrow<[T]>> Concat<T>
                      ;; for [V]`, for a V that is a `Vec<Chert>`)
                      (when (and open
                                 (cl:some (lambda (bound)
                                            (narrowed-by-p (written (bound-subject bound))
                                                           (bound-trait bound)
                                                           (mapcar #'written (bound-args bound))))
                                          (timpl-bounds impl))
                                 (cl:some (lambda (bound) (eq (ask bound) :no)) open))
                        (return-from impl-verdict :no))
                      (if open :maybe verdict))))
                :no))))))

(defvar *narrowed* '()
  "The traits and the types that NARROWED-BY-P is asking about: ((trait . type)
...).")

(defun narrowed-by-p (subject trait args)
  "Is there one impl and no other by which the type SUBJECT, which is known,
can implement TRAIT with ARGS, which are not? What it says of ARGS is settled
then, for as long as the trial lasts that this is part of. (Nothing is known
where that is being asked already: `impl<T> PartialEq<&T> for Ink where Ink:
PartialEq<T>` asks it of every `T` that there could be.)"
  (when (and args (cl:some #'type-vars-in args) (null (type-vars-in subject))
             (not (member (cons trait subject) *narrowed* :test #'equal)))
    (let* ((*narrowed* (acons trait subject *narrowed*))
           (impls (candidate-impls subject trait args)))
      (when (and impls (null (cdr impls)))
        (let* ((impl (first impls))
               (bindings (impl-bindings impl)))
          (flet ((written (ty) (if bindings (subst-params ty bindings) ty)))
            (and (unify (written (timpl-self-type impl)) subject)
                 (every (lambda (theirs mine) (unify (written theirs) mine))
                        (timpl-args impl) args))))))))

(defun promised-p (ty trait &optional args)
  "Is the type TY bound by TRAIT where this is asked: has what is being
declared said `T: Trait`, or a trait that has TRAIT above it? TY is a type
parameter or something of one for the most part, and may be any type that a
`where` names, as in `u64: From<T>`. With ARGS, by TRAIT with those type
arguments: the bound's own, where it is by TRAIT itself; and where TRAIT is
above the bound's trait, those that the trait gives it, as `trait Tally:
From<u8>` does, in a body that is checked as written (PROMISES-OF)."
  (and *scope-bounds*
       (let ((ty (resolve ty)))
         (flet ((fit (given)
                  (or (null args)
                      (/= (length args) (length given))
                      (every #'could-unify given args))))
           ;; (what is asked of it in scope, and what a trait asks of it
           ;; where it is one of the trait's associated types: BOUNDS-ON)
           (loop for bound in (bounds-on ty)
                   thereis (if (eq trait (bound-trait bound))
                               (fit (bound-args bound))
                               (and (member trait (trait-closure
                                                   (list (trait-sym (bound-trait bound)))))
                                    (or (null args)
                                        (not *as-written*)
                                        (let ((above (find trait (promises-of bound)
                                                           :key #'timpl-trait)))
                                          (or (null above)
                                              (fit (timpl-args above)))))
                                    t)))))))

(defparameter *iterators-own-traits*
  '("Iterator" "DoubleEndedIterator" "ExactSizeIterator" "FusedIterator")
  "The traits that say of an iterator what kind of iterator it is.")

(defun implements-by-nature-p (ty trait)
  "Does the type TY, which is pruned, implement TRAIT with no impl to say
so? A trait object is an object of its traits, and of theirs; an iterator is
taken to be what it may be (ITERATOR-IMPLEMENTS-P); what a `for` goes
through is an `IntoIterator` (GONE-THROUGH-ITEM), for the iterators are not
in the table: the type of one says what it yields and no more; and of `!`
there is no value to ask anything of, though there is none to be made, either."
  (or (and (eq ty :never)
           (not (and (trait-std trait)
                     (member (trait-name trait) '("Default" "FromStr") :test #'string=))))
      (case (type-head ty)
        (:dyn (and (member trait (trait-closure (second ty))) t))
        (:iter (iterator-implements-p trait (second ty)))
        (:adt (range-iterates-p ty trait))
        ;; (a `&mut` of an iterator, and one in a Box, go through what it does)
        ((:ref :box) (let ((inner (iterator-behind ty)))
                       (and inner (trait-std trait)
                            (member (trait-name trait) *iterators-own-traits* :test #'string=)
                            (eq (implements inner trait) :yes)))))
      (and (trait-std trait)
           (string= (trait-name trait) "IntoIterator")
           ;; (`impl<I: Iterator> IntoIterator for I`, of a type of the program's)
           (or (gone-through-item ty) (iterator-impl ty) (promised-iterator-p ty)
               (let ((inner (iterator-behind ty))) ; a `&mut` of one, or a Box
                 (and inner (or (eq (type-head inner) :iter) (iterator-impl inner)))))
           t)))

(defun implements (ty trait &optional args assoc)
  "Does the type TY implement TRAIT? => :yes, :no, or :maybe where that
hangs on a type that is not known yet. With ARGS, the trait with those type
arguments, as far as they are known: `String: PartialEq<str>`. With ASSOC,
an alist, and with those associated types: `i32: Add<Output = i32>`.

This is the one answer to that question (docs/adr/0021), and it is the
table's: TY implements TRAIT where the table has an impl for it whose own
bounds hold. The impls of a program are there, those that a `#[derive]`
writes, and those that the library has for its own types
\(src/library/std.rs). The little that no impl says is in
IMPLEMENTS-BY-NATURE-P.

Nothing is settled by asking. A number that nothing has given a type yet is
any of the types that it may still be: it implements what one of them does."
  (let ((ty (prune ty)))
    (cond ((and (tv-p ty) (eq (tv-kind ty) :any)) :maybe)
          ((if (eq (type-head ty) :dyn)
               (object-implements-p ty trait args assoc)
               (implements-by-nature-p ty trait))
           :yes)
          ((promised-p ty trait args) :yes)
          ((> *implements-depth* 16) :maybe)
          (t (let ((*implements-depth* (1+ *implements-depth*))
                   ;; (what a type parameter is, is not known where it is used)
                   (verdict (if (and (member (type-head ty) '(:param :proj))
                                     (not *params-as-promised*))
                                :maybe
                                :no))
                   (unknown (unknown-in ty args assoc)))
               (dolist (impl (trait-impls trait) verdict)
                 (ecase (impl-verdict impl ty args assoc unknown)
                   (:yes (return :yes))
                   (:maybe (setf verdict :maybe))
                   (:no))))))))

(defun unknown-in (ty args assoc)
  "The inference variables that may be any type at all in what is asked of
the table: the type TY, which is pruned, the trait's type arguments ARGS, and
the associated types that ASSOC asks for. See IMPL-VERDICT."
  (and (not (and (atom ty) (null args) (null assoc)))
       (remove-if-not (lambda (v) (eq (tv-kind v) :any))
                      (append (type-vars-in ty)
                              (loop for arg in args append (type-vars-in arg))
                              (loop for (nil . wanted) in assoc
                                    append (type-vars-in wanted))))))

(defun candidate-impls (ty trait &optional args)
  "The impls of the table that may be the impl of TRAIT<ARGS> for the type
TY: each that is written for it and whose own bounds hold, or may hold while
a type is not known yet. Those that are sure come first. A blanket impl is
one of them only where what it asks is met: `impl<T, U: Into<T>> TryFrom<U>
for T` is not the impl of `u8: TryFrom<i64>`, which has another. Nothing is
settled by asking."
  (let* ((ty (prune ty))
         (unknown (unknown-in ty args nil))
         (*implements-depth* (1+ *implements-depth*))
         (sure '())
         (may '()))
    (dolist (impl (trait-impls trait))
      (ecase (impl-verdict impl ty args nil unknown)
        (:yes (push impl sure))
        (:maybe (push impl may))
        (:no)))
    (nconc (nreverse sure) (nreverse may))))

(defun implements-p (ty trait &optional args assoc)
  "Is the type TY known to implement TRAIT? See IMPLEMENTS."
  (eq (implements ty trait args assoc) :yes))

(defun may-implement-p (ty trait &optional args assoc)
  "Can the type TY still be one that implements TRAIT? It can where it does,
and where that hangs on a type that is not known yet. See IMPLEMENTS."
  (not (eq (implements ty trait args assoc) :no)))

(defun iterator-behind (ty)
  "What TY, a `&mut I` or a `Box<I>`, is of, or NIL where it is of neither."
  (case (type-head ty)
    (:ref (and (second ty) (prune (third ty))))
    (:box (prune (second ty)))))

(defun range-iterates-p (ty trait)
  "Is TY a range that is an iterator, and of the trait TRAIT, one of those that
an iterator may have? It is one if it is of what can be gone through, from
either end; and it knows how long it is where that is sure to be a `usize`: a
`Range` of 32 bits or fewer, or of a usize or an isize, and a `RangeInclusive`,
which may have one more, of 16 or fewer."
  (multiple-value-bind (kind held) (range-kind ty)
    (and kind (trait-std trait) (stepped-type-p held)
         (let ((name (trait-name trait)))
           (or (member name '("Iterator" "DoubleEndedIterator" "FusedIterator") :test #'string=)
               (and (string= name "ExactSizeIterator")
                    (or (tv-p held)
                        (member held (if (eq kind :range)
                                         '(:u8 :i8 :u16 :i16 :u32 :i32 :usize :isize)
                                         '(:u8 :i8 :u16 :i16)))))))
         t)))

(defun iterator-implements-p (trait item)
  "Is an iterator over ITEMs taken to implement TRAIT? What made it is not in
its type here, which says only what it yields: so it is taken to be Clone and
Debug, as most of the library's are, and it is an Iterator and can be gone
through. One of chars or of bytes can be printed as well (TEXT-ITER-TYPE-P).
Nothing else."
  (and (trait-std trait)
       (or (member (trait-name trait)
                   '("Clone" "Debug" "Iterator" "IntoIterator" "DoubleEndedIterator"
                     "ExactSizeIterator" "FusedIterator")
                   :test #'string=)
           (and (string= (trait-name trait) "Display") (text-iter-type-p (list :iter item))))
       t))

(defun written-impls-for (trait ty)
  "The impls of TRAIT for the type TY that are written out, with functions
of their own: not the library's, nor what a `#[derive]` wrote (BUILT-IN-IMPL-P)."
  (remove-if #'built-in-impl-p (trait-impls-for trait ty)))

(defun trait-impls-for (trait ty)
  "The implementations of TRAIT that a value of type TY may be using. More
than one only while TY is not pinned down, or when they differ in the trait's
own type arguments."
  (remove-if-not (lambda (impl) (could-unify (timpl-self-type impl) ty)) (impls-of trait ty)))

(defun method-for-use (entry)
  "ENTRY is what an impl has under a method's name. An FSIG to call: for a
method with type parameters of its own, that is its signature for the
expression being checked (see USE-GFN)."
  (etypecase entry
    (fsig entry)
    (gfn (use-gfn entry (car *call-site*) :targs (cdr *call-site*) :chosen nil))))

(defun trait-function-candidates (ty name &optional trait)
  "(impl . fsig) for every function NAME that an implementation of a trait
\(of TRAIT, when given) provides for the type TY."
  (let ((found '()))
    (dolist (candidate (if trait (list trait) (all-traits)) (nreverse found))
      (when (gethash name (trait-methods candidate))
        (dolist (impl (impls-of candidate ty))
          (let ((entry (gethash name (timpl-methods impl))))
            (when (and entry (could-unify (timpl-self-type impl) ty))
              (push (cons impl (method-for-use entry)) found))))))))

(defun library-gives-p (ty trait name)
  "Has the library an impl of its own, for the type TY, of TRAIT, and the
method NAME that the trait gives whatever implements it? Then a TY has the
method from the library, whatever impls of the trait a program writes for the
type beside."
  (and (library-trait-fn trait name)
       (find-if (lambda (impl)
                  (and (library-impl-p impl)
                       (not (eq (impl-verdict impl ty nil nil nil) :no))))
                (trait-impls trait))
       t))

(defun derives-beside-p (ty trait)
  "Is there an impl of TRAIT that a `#[derive]` wrote for the type TY? What
that does is built in, and it is no function that a lookup would find."
  (cl:some (lambda (impl)
             (and (timpl-derived impl) (not (eq (impl-verdict impl ty nil nil nil) :no))))
           (trait-impls trait)))

(defun unless-the-librarys (candidates ty name wanted)
  "CANDIDATES, the functions NAME that impls of the program's give the type TY;
or NIL where the library has an impl for a TY as well, and WANTED, the type
that is wanted of the call, is given by none of them: `Box::default()` for a
`Box<[u8]>`, beside an `impl Default for Box<Raw>`."
  (unless (and candidates wanted
               (library-gives-p ty (timpl-trait (car (first candidates))) name)
               (notany (lambda (candidate) (could-unify (fsig-ret (cdr candidate)) wanted))
                       candidates))
    candidates))

(defun impl-with-p (impl args)
  "Is IMPL one of its trait with the type arguments ARGS, as far as ARGS
says: `impl Convert<String> for Celsius`, asked for a `Convert<String>`? It
is where ARGS says nothing."
  (let ((theirs (timpl-args impl)))
    (or (null args)
        (/= (length theirs) (length args))
        (every #'could-unify theirs args))))

(defun those-in-scope (candidates ty name node &key trait)
  "Those of CANDIDATES for the NAME that NODE asks the type TY for, each of them
of the TRAIT that is its, whose trait is in scope there: where several traits
have one. All of them where none is, since a trait that no `use` has brought
in is let through here. Two that are in scope are one too many."
  (flet ((traits (candidates) (remove-duplicates (mapcar trait candidates))))
    (setf candidates (bounds-first candidates ty trait))
    (if (null (cdr (traits candidates)))
        candidates
        (let ((those (or (remove-if-not (lambda (candidate)
                                          (in-scope-for-p (funcall trait candidate) ty))
                                        candidates)
                         candidates)))
          (when (cdr (traits those))
            (say-several-traits node name))
          those))))

(defun type-parameter-p (ty)
  "Is TY a type parameter, and not something of one? (The `I::Item` of a
parameter that stands for an iterator is a parameter here, of that name.)"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :param)
         (not (and (stringp (second ty)) (search "::" (second ty)))))))

(defun bounds-first (candidates ty trait)
  "Those of CANDIDATES, each of them of the TRAIT that is its, whose trait a
bound promises of TY, where that is a type parameter: `T::read` is what `T: Read`
says, as a struct's own `read` is what its `impl` says, whatever another trait
gives to every type. So are those of a trait object that the trait has which it
is an object of, or one above that. All of them, where no bound says anything of
them. (Of `T::Item` rustc takes a bound for no more than it takes an impl for.)"
  (or (and (type-parameter-p ty)
           (remove-if-not (lambda (candidate) (promised-impls (funcall trait candidate) ty))
                          candidates))
      (and (eq (type-head (prune ty)) :dyn)
           (let ((own (mapcar #'timpl-trait (object-impls ty))))
             (remove-if-not (lambda (candidate) (member (funcall trait candidate) own)) candidates)))
      candidates))

(defun trait-functions-by-path (node ty name trait)
  "The functions NAME that TRAIT gives the type TY, or that one of the traits in
scope does where TRAIT is NIL, for the path that NODE is or calls."
  (let ((candidates (trait-function-candidates ty name trait)))
    (if trait
        candidates
        (those-in-scope candidates ty name node :trait #'impl-trait-of))))

(defun impl-trait-of (candidate)
  "The trait of CANDIDATE, an (impl . fsig)."
  (timpl-trait (car candidate)))

(defun say-several-traits (node name)
  "Several traits that are in scope have a NAME, and NODE does not say which it means."
  (error (loc-error (name-loc node) "multiple applicable items in scope" :code "E0034"
                    :label (format nil "multiple `~A` found" name))))

(defun candidates-with (candidates args)
  "Those of CANDIDATES, (impl . fsig) pairs, whose impl is of its trait with
the type arguments ARGS: what a bound said, `X: Convert<String>`, or a path,
`Convert::<String>::convert`. A type may implement one trait several times
over, and then that is what says which impl is meant. All of them, where ARGS
says nothing or none of them is that. Where one is left, and is an impl for
whatever the trait is given, `impl<T: Default> Make<T> for Mint`, then it is
the one for ARGS from here on."
  (let ((those (and args (remove-if-not (lambda (candidate) (impl-with-p (car candidate) args))
                                        candidates))))
    (when (and those (null (cdr those)))
      (mapc #'unify (timpl-args (car (first those))) args))
    (or those candidates)))

(defun trait-const (ty name node &optional trait args)
  "The associated constant NAME that a trait implementation gives the type
TY, at NODE: of TRAIT, when given, and of TRAIT<ARGS> where ARGS says. The
second value is the impl that gives it."
  (flet ((look (args)
           (dolist (candidate (cond (trait (list trait))
                                    (t (those-in-scope
                                        (remove-if-not
                                         (lambda (trait)
                                           (and (gethash name (trait-consts trait))
                                                (cl:some (lambda (impl)
                                                           (could-unify (timpl-self-type impl) ty))
                                                         (impls-of trait ty))))
                                         (all-traits))
                                        ty name node :trait #'identity))))
             (when (gethash name (trait-consts candidate))
               (dolist (impl (impls-of candidate ty))
                 (when (and (could-unify (timpl-self-type impl) ty)
                            (impl-with-p impl args))
                   (let ((gvar (gethash name (timpl-consts impl))))
                     (when gvar
                       ;; (an impl for whatever the trait is given is the one for ARGS)
                       (when args (mapc #'unify (timpl-args impl) args))
                       (return-from trait-const (values gvar impl))))))))))
    (when args (look args))
    (look nil)
    (when (and (eq (type-head (prune ty)) :dyn) (not *as-written*))
      (refuse-without-a-value (prune ty) name (node-loc node)))))

(defun default-literal-types (ty)
  "Settle what is still `{integer}` or `{float}` in TY the way rustc falls back."
  (dolist (v (type-vars-in ty))
    (case (tv-kind v)
      (:int (unify v :i32))
      (:float (unify v :f64)))))

(defun user-display-p (ty)
  "Is TY printed by an `impl Display` of yours, or a trait object that
promises one?"
  (let ((ty (peel ty)) (display (std-trait "Display")))
    (case (type-head ty)
      (:adt (and (written-impls-for display ty) t))
      (:dyn (and (member display (trait-closure (second ty))) t)))))

(defun fits-p (actual param)
  "Could an argument of type ACTUAL be passed for a parameter of type PARAM?"
  (or (could-unify actual param)
      (could-unify (peel actual) (peel param))))

(defun gone-through-fits-p (actual param)
  "Could an argument of type ACTUAL be passed for a parameter that is
anything `for` could loop over (`I: IntoIterator<Item = T>`), PARAM being the
iterator that the function is handed: can ACTUAL be gone through, for items
of that type?"
  (let* ((actual (prune actual))
         (wanted (second (prune param)))
         (item (gone-through-item actual))
         (theirs (and (not item) (not (tv-p actual))
                      (or (iterator-impl actual) (into-iterator-impl actual)))))
    (cond (item (could-unify item wanted))
          (theirs (could-unify (iterator-item-type theirs) wanted)))))

(defun arguments-fit-p (types sig params &optional (test #'fits-p))
  "Could arguments of the types TYPES be passed to SIG, whose parameters
PARAMS gives: each as TEST says, or as an argument that is to be gone through
is taken (see ITERABLE-PARAMETER-P)?"
  (let ((wanted (funcall params sig))
        (conv (if (eq params #'fsig-all-params) (fsig-all-conv sig) (fsig-conv sig))))
    (and (= (length wanted) (length types))
         (loop for ty in types
               for param in wanted
               for how = (pop conv)
               always (if (eq how :iter)
                          (gone-through-fits-p ty param)
                          (funcall test ty param))))))

(defun fsig-all-conv (sig)
  (and (fsig-conv sig)
       (if (fsig-self-kind sig) (cons nil (fsig-conv sig)) (fsig-conv sig))))

(defun bounds-rule-out-p (candidate types params)
  "Is CANDIDATE, an (impl . fsig) pair, of a generic impl whose own bounds
cannot hold where arguments of TYPES are given to it? For PARAMS see
CHOOSE-CANDIDATE. Nothing is settled by asking."
  (let* ((impl (car candidate)) (template (timpl-template impl)))
    (and template
         (with-trial-unification
           (and (arguments-fit-p types (cdr candidate) params #'unify)
                (not (bounds-may-hold-p template (timpl-bindings impl))))))))

(defun choose-candidate (node args candidates what
                         &key (params #'fsig-all-params) optional expected)
  "CANDIDATES are (impl . fsig) pairs that a call with the arguments ARGS may
mean. Checks ARGS and returns the candidate they fit. With OPTIONAL, returns
NIL when they fit none, rather than complaining. EXPECTED is the type wanted
of the call, if that is known: it decides between candidates that the
arguments do not, as in `let s: String = celsius.convert();`."
  (cond
    ((and (null (cdr candidates)) (not optional))
     (let ((sig (cdr (first candidates))))
       (check-args node args (funcall params sig) what
                   (if (eq params #'fsig-all-params) (fsig-all-conv sig) (fsig-conv sig))
                   (wanted-arguments (funcall params sig) (fsig-ret sig) expected)))
     (first candidates))
    (t
     (let* ((types (mapcar #'check-expr args))
            (fitting (remove-if-not
                      (lambda (candidate) (arguments-fit-p types (cdr candidate) params))
                      candidates))
            ;; `impl<T: AsRef<str>> PartialEq<T>` and `impl PartialEq<Kind>`:
            ;; not the one for every T that is something, of what is not that
            (fitting (or (and (cdr fitting)
                              (remove-if (lambda (candidate) (bounds-rule-out-p candidate types params))
                                         fitting))
                         fitting))
            ;; `impl From<&Name>` and `impl From<Name>`: the one that takes
            ;; the argument as it is, before one that takes what it refers to
            (fitting (or (and (cdr fitting)
                              (remove-if-not
                               (lambda (candidate)
                                 (arguments-fit-p types (cdr candidate) params #'could-unify))
                               fitting))
                         fitting))
            ;; impl Convert<String> and impl Convert<f64>: the one whose result is wanted
            (fitting (or (and (cdr fitting) expected (not (tv-p (prune expected)))
                              (remove-if-not
                               (lambda (candidate)
                                 (could-unify (fsig-ret (cdr candidate)) expected))
                               fitting))
                         fitting))
            ;; 5 would do for i32 and for i64: rustc takes i32
            (chosen (or (and (cdr fitting)
                             (find-if (lambda (candidate)
                                        (with-trial-unification
                                          (mapc #'default-literal-types types)
                                          (arguments-fit-p types (cdr candidate) params)))
                                      fitting))
                        (first fitting))))
       (setf (info node :args-checked) t)
       (cond (chosen
              (coerce-args args (funcall params (cdr chosen))
                           (if (eq params #'fsig-all-params)
                               (fsig-all-conv (cdr chosen))
                               (fsig-conv (cdr chosen))))
              chosen)
             (optional nil)
             (t (rust-error node "no implementation of ~A takes ~:[no arguments~;~:*~{`~A`~^, ~}~]"
                            what (mapcar #'type-string types))))))))

;;; ------------------------------------------------------------------
;;; Method calls through traits

(defvar *default-self* nil
  "While checking a default method compiled for one implementation:
\(self-type trait . impl).")

(defun written-for-any-type-p ()
  "Was the code being checked written for types that it does not name: a
function or an impl made from a template for one set of types, or a default
method made for one impl? rustc saw that code once, with its bounds, and
what it had to say of it was said where the code is written
\(docs/adr/0023). Of the types that it is made for it says nothing more, and
so the library does not ask them here what it asks of a type that is named."
  (and (or *from-template* *default-self*) t))

(defun default-self-method (ty name)
  "Inside a default method, all Rust knows of `Self` is the trait. So a
method called on a value of that type is the trait's (or a supertrait's),
even where the type has a method of its own by that name."
  (when (and *default-self* (equal (resolve ty) (car *default-self*)))
    (destructuring-bind (trait . impl) (cdr *default-self*)
      ;; the impl that the method is made for answers first: the type may have
      ;; another of the same trait, `impl Convert<Vec<T>>` beside
      ;; `impl Convert<Option<T>>`
      (let ((entry (gethash name (timpl-methods impl))))
        (when (and entry (fsig-self-kind (if (gfn-p entry) (gfn-sig entry) entry)))
          (return-from default-self-method (method-for-use entry))))
      (dolist (trait (trait-closure (list (trait-sym trait))))
        (let ((candidates (remove-if-not #'fsig-self-kind
                                         (trait-function-candidates ty name trait)
                                         :key #'cdr)))
          (when candidates (return (cdr (first candidates)))))))))

(defun default-self-path-p (name)
  "Does the path segment NAME mean `Self` inside a default method?"
  (and *default-self* (string= name "Self")))

(defun call-with-trait-names (trait thunk)
  "Call THUNK where the names a trait leaves open stand for themselves:
`Self`, its type parameters, its associated types."
  (let ((*self-type* "Self")
        (*type-env* (append (trait-env trait (trait-param-names trait))
                            (mapcar (lambda (name)
                                      (let ((path (format nil "Self::~A" name))) (cons path path)))
                                    (trait-assoc-types trait)))))
    (funcall thunk)))

(defun trait-signature-string (trait tm &optional args)
  "The signature of the method TM as TRAIT declares it, for people to read:
\"fn Shape::larger(&self, other: &Self) -> bool\"; with ARGS, of TRAIT with
those type arguments: \"fn Listener<Knock>::hear(&mut self, event: &Knock)\"."
  (let ((path (format nil "~A~@[<~{~A~^, ~}>~]::~A" (trait-name trait) (mapcar #'type-string args)
                      (tmethod-name tm))))
    (handler-case
        (call-with-trait-names
         trait (lambda ()
                 (with-trait-scope (trait)
                   (let* ((*type-env* (if args (append (trait-env trait args) *type-env*) *type-env*))
                          (plain (fsig-string (make-signature (tmethod-item tm) path nil
                                                              :self-type *self-type* :generic t))))
                     ;; fn Visitor::visit<T: Debug>(&mut self, item: &T)
                     (if (generic-method-p (tmethod-item tm))
                         (let ((end (+ (search path plain) (length path))))
                           (concatenate 'string (subseq plain 0 end)
                                        (generics-string (tmethod-item tm))
                                        (subseq plain end)))
                         plain)))))
      (rust-compile-error () (format nil "fn ~A" path)))))

(defun trait-const-string (trait name)
  "\"const Shape::SIDES: u32\", as TRAIT declares it."
  (let ((item (gethash name (trait-consts trait))))
    (format nil "const ~A::~A~@[: ~A~]" (trait-name trait) name
            (handler-case
                (call-with-trait-names
                 trait (lambda ()
                         (with-trait-scope (trait)
                           (type-string (resolve-type (getf (cdr item) :type))))))
              (rust-compile-error () nil)))))

(defun trait-method (node ty name &optional expected taking trait args scope)
  "The method NAME that a trait gives values of type TY: an FSIG, or NIL.
EXPECTED is the type wanted of the call, if that is known. TAKING: only a
method that takes `self` in one of these ways, :VALUE, :REF or :MUT. TRAIT:
only a method of that trait; and ARGS, of that trait with those type
arguments, where a bound said them (CANDIDATES-WITH). SCOPE: of the traits that
are in scope alone, :IN, or of the others alone, :OUT. The second value is the
impl whose method it is, and the third is true where SCOPE passed one over."
  (multiple-value-bind (sig impl passed-over)
      (method-of-impls node ty name expected taking trait args scope)
    (when (eq (type-head (prune ty)) :dyn)
      (if sig
          (note-object-call node sig impl name)
          (refuse-generic-method node (prune ty) name taking)))
    (values sig impl passed-over)))

(defun in-scope-for-p (trait ty)
  "May a method of TRAIT be called on a TY by its name alone? What a bound
promises of a type parameter may, and what a trait object is an object of,
whether a `use` has brought the trait in or not."
  (or (eq (type-head ty) :dyn)
      (trait-in-scope-p trait)
      (and (type-parameter-p ty) (promised-impls trait ty) t)))

(defun method-of-impls (node ty name expected taking trait args scope)
  "What TRAIT-METHOD gives, but for what is said of a trait object alone."
  (let ((ty (prune ty)) (passed-over nil))
    (let* ((candidates (candidates-with
                        (bounds-first
                         (remove-if-not (lambda (candidate)
                                          (let ((kind (fsig-self-kind (cdr candidate))))
                                            (and kind (taken-by-p (cdr candidate) taking)
                                                 (or (null scope)
                                                     (eq (eq scope :in)
                                                         (and (in-scope-for-p
                                                               (timpl-trait (car candidate)) ty)
                                                              t))
                                                     (progn (setf passed-over t) nil)))))
                                        (trait-function-candidates ty name trait))
                         ty #'impl-trait-of)
                        args))
           (traits (remove-duplicates (mapcar (lambda (c) (timpl-trait (car c))) candidates))))
      (cond
        ((null candidates) (values nil nil passed-over))
        ((cdr traits)
         (say-several-traits node name))
        ;; `n.partial_cmp(&m)` of a u32 that the program wrote an `impl
        ;; PartialOrd<Feet> for u32` for: the library's own impl has the
        ;; method too, for another u32, and the arguments say which it is.
        ;; Where they are not what the program's takes, it is the
        ;; library's, which LOOKUP-METHOD comes to last. So it is where a
        ;; bound said another than the program's, or another is wanted:
        ;; `"a/b".as_ref()` for a `&Path`, beside an `impl AsRef<Text> for str`.
        ;; (So it is of a type of the program's that derives the trait, and
        ;; has an `impl PartialEq<Nib> for Ink` as well)
        ((and (eq (car node) :method-call)
              (if (adt-of ty)
                  (derives-beside-p ty (first traits))
                  (library-gives-p ty (first traits) name)))
         (let ((chosen (and (find-if (lambda (candidate) (impl-with-p (car candidate) args))
                                     candidates)
                            (choose-candidate node (fifth node) candidates
                                              (format nil "`~A`" name) :params #'fsig-params
                                              :expected expected :optional t))))
           (when (and chosen
                      (or (null expected)
                          (fifth node)
                          (could-unify (fsig-ret (cdr chosen)) expected)))
             (unify (timpl-self-type (car chosen)) ty)
             (values (cdr chosen) (car chosen)))))
        ((null (cdr candidates))
         (unify (timpl-self-type (car (first candidates))) ty)
         (values (cdr (first candidates)) (car (first candidates))))
        ((notevery (lambda (c) (equal (timpl-self-type (car c))
                                      (timpl-self-type (car (first candidates)))))
                   candidates)
         ;; 5.describe() with impls for i32 and for i64: the literal falls back
         (default-literal-types ty)
         (let ((exact (find-if (lambda (c) (could-unify (timpl-self-type (car c)) ty)) candidates)))
           (unify (timpl-self-type (car exact)) ty)
           (values (cdr exact) (car exact))))
        (t
         ;; impl Mul<f64> for V2 and impl Mul<V2> for V2: the arguments say which
         (let ((chosen (choose-candidate node (fifth node) candidates
                                         (format nil "`~A`" name) :params #'fsig-params
                                         :expected expected)))
           (unify (timpl-self-type (car chosen)) ty)
           (values (cdr chosen) (car chosen))))))))

(defun iterator-impl (ty)
  "The `impl Iterator for TY`, if TY is a type of yours that has one: or the
object of a trait of yours that has Iterator above it."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:adt (first (trait-impls-for (std-trait "Iterator") ty)))
      (:dyn (find (std-trait "Iterator") (object-impls ty) :key #'timpl-trait)))))

(defun iterator-item-type (impl)
  (cdr (assoc "Item" (timpl-assoc impl) :test #'string=)))

(defun into-iterator-impl (ty)
  "The `impl IntoIterator for TY`, if TY is a type of yours that has one, or
a reference to a type of yours that has one for the reference: which a `for`
loop asks, and whatever else is given something to go through."
  (let* ((ty (prune ty))
         (inner (if (eq (type-head ty) :ref) (prune (third ty)) ty)))
    (and (eq (type-head inner) :adt)
         (let ((impls (trait-impls-for (std-trait "IntoIterator") ty)))
           (and impls (null (cdr impls)) (first impls))))))

(defun gone-through-item (ty)
  "What going through a value of the type TY yields, where the library says
how that is done and no impl block: an iterator, a Vec, a reference to a Vec,
a map. NIL of what is not gone through, and of a type of yours."
  (let ((ty (prune ty)))
    (or (hash-iteration ty)
        (case (type-head ty)
          ((:iter :vec :array :option :result) (second ty))
          (:ref (let ((inner (prune (third ty))))
                  (and (member (type-head inner) '(:vec :array :slice :option :result))
                       (list :ref (second ty) (second inner)))))
          (:adt (multiple-value-bind (kind held) (range-kind ty)
                  (and kind (stepped-type-p held) held)))))))

;;; ------------------------------------------------------------------
;;; Conversions: From, Into, TryFrom

;;; `From` between the built-in types of numbers, with bool and char. Which of them Rust
;;; has is the table's to say, as it is of any impl (docs/adr/0021): they are declared in
;;; src/library/std.rs, one where every value of the one type is a value of the other on
;;; any machine. What is here is how each is carried out.

(defun primitive-conversion (from to)
  "How a value of the built-in type FROM is made a number of the type TO by `From`, as
CONVERSION-FORM knows it: or NIL, where Rust has no such conversion, which is where the
table has no `impl From<FROM> for TO`."
  (cond ((eq from to) (list :identity))
        ((not (and (keywordp from) (keywordp to)
                   (or (int-type-p to) (float-type-p to))
                   (eq (implements to (std-trait "From") (list from)) :yes)))
         nil)
        ((int-type-p to)
         (cond ((int-type-p from) (list :identity))
               ((eq from :bool) (list :bool-int))
               ((eq from :char) (list :char-code))))
        (t
         (cond ((or (int-type-p from) (eq from :f32)) (list :float))
               ((eq from :bool) (list :bool-float))))))

(defun from-unsatisfied (loc to from)
  "Say that the type TO is not made From the type FROM, as rustc says it: E0277, at LOC.
It is said with whatever else is wrong with the program, which is gone on with. What is
only being tried fails here instead, with nothing said: see SAY-KEPT."
  (say-unmet loc to (std-trait "From") (list from)))

(defun open-type-name-p (name)
  "Does NAME, where it is written, stand for a type that what is being checked was not
written for alone? A type parameter does; and so does `Self` in a method that a trait
gives, and in an impl for a type parameter, as in `impl<T: From<u8>> Zeroed for T`."
  (and name
       (if (string= name "Self")
           (or (default-self-path-p name)
               (and *self-type* (stands-for-parameter-p (resolve *self-type*)) t))
           (and (assoc name *type-env* :test #'string=) t))))

(defun error-object-p (ty)
  "Is TY `dyn Error`, perhaps with more to it?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (member (std-trait "Error") (trait-closure (second ty)))
         t)))

(defun timpl-first-arg (impl) (first (timpl-args impl)))

(defun unknown-type-p (ty)
  "Is nothing known yet of what the type TY is, which may be behind references?"
  (let ((ty (peel ty)))
    (and (tv-p ty) (eq (tv-kind ty) :any))))

(defun literal-type-p (ty)
  "Is TY the type of a number that nothing has given a type to yet?"
  (let ((ty (prune ty)))
    (and (tv-p ty) (member (tv-kind ty) '(:int :float)) t)))

(defun defaulted-literal-p (ty)
  "Is TY the type of a number that nothing gave a type to, which is an i32 or an f64
for that reason alone?"
  (loop while (and (tv-p ty) (tv-ref ty))
        do (when (tv-defaulted ty) (return t))
           (setf ty (tv-ref ty))))

(defun held-as-owned (held)
  "A str, a CStr, an OsStr, a Path or a row that a Box, an Rc or an Arc holds is,
when the program runs, the String, the CString, the OsString, the PathBuf or the
Vec that owns it: the type of that, or NIL if HELD is none of them."
  (let ((held (prune held)))
    (cond ((eq held :str) :string)
          ((eq held :c-str) :c-string)
          ((eq held :os-str) :os-string)
          ((eq held :path) :path-buf)
          ((eq (type-head held) :slice) (list :vec (second held))))))

(defun holder-of-one-p (ty)
  "Is TY one of the library's types that hold one thing and are made From it: an
Rc, a Cell, a Mutex?"
  (and (eq (type-head ty) :std)
       (member (second ty) '(rc arc cell ref-cell unsafe-cell mutex rw-lock once-cell once-lock))
       t))

(defun non-null-type-p (ty)
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt)
         (eq (second ty) (adt-sym (gethash "NonNull" *builtin-types*))))))

(defun wrapper-inner (ty)
  "What number the type TY is one of in other clothes, when it is a `Wrapping<T>`
or a `Saturating<T>`; and which of the two: `wrapping` or `saturating`."
  (let ((ty (prune ty)))
    (when (eq (type-head ty) :adt)
      (loop for name in '("Wrapping" "Saturating")
            for adt = (gethash name *builtin-types*)
            when (and adt (eq (second ty) (adt-sym adt)))
              return (values (prune (third ty)) (string-downcase name))))))

(defun vouched-for (ty)
  "What is in TY, an `AssertUnwindSafe<T>`. NIL of any other type."
  (let ((ty (prune ty)) (adt (gethash "AssertUnwindSafe" *builtin-types*)))
    (and adt (eq (type-head ty) :adt) (eq (second ty) (adt-sym adt))
         (prune (third ty)))))

(defun named-conversion (from to)
  "How a value of the type FROM becomes one of the type TO, where the impl of
the library's that says so names the function that does it (TIMPL-FUNCTION)."
  (let ((impls (remove-if-not (lambda (impl)
                                (and (timpl-function impl)
                                     (could-unify (timpl-self-type impl) to)
                                     (could-unify (timpl-first-arg impl) from)))
                              (trait-impls (std-trait "From")))))
    (when (and impls (null (cdr impls)))
      (unify (timpl-first-arg (first impls)) from)
      (list :call (timpl-function (first impls))))))

(defun find-conversion (from to)
  "How a value of the type FROM becomes one of the type TO by `From`: a list such as
\(:fn fsig), (:to-string) or (:identity), which CONVERSION-FORM makes the code of. NIL
if TO is not known yet, or if nothing here carries the conversion out. Whether there is
one at all is not asked here: that is the table's to say, and it is asked first (see
CONVERSION-OF). Settles what the answer depends on."
  (let* ((exact (prune from))           ; &Name, say: `impl From<&Name>` comes before `From<Name>`
         (from (peel from))
         (to (prune to))
         (sources (if (equal exact from) (list from) (list exact from))))
    (flet ((impl-for (trait target-of source-of)
             ;; the impl of TRAIT that converts one of SOURCES to TO, and which source it takes
             (dolist (source sources)
               (let ((fitting (remove-if-not
                               (lambda (impl)
                                 (and (could-unify (funcall target-of impl) to)
                                      (could-unify (funcall source-of impl) source)))
                               ;; (an impl of the program's: one of the
                               ;; library's has no function to call, and what
                               ;; it does is below)
                               (program-impls-of trait))))
                 ;; (one whose own bounds are not met is not it: `impl<T: Into<Name>>
                 ;; From<T> for Step`, of a Step, which is made From itself)
                 (when (and fitting (cl:some #'timpl-use fitting))
                   (let ((met (candidate-impls (if (eq trait (std-trait "From")) to source)
                                               trait
                                               (list (if (eq trait (std-trait "From")) source to)))))
                     (setf fitting (remove-if-not
                                    (lambda (impl)
                                      (member (impl-as-written impl) met))
                                    fitting))))
                 (when fitting
                   (return (values (or (and (cdr fitting)
                                            (find-if (lambda (impl)
                                                       (member (first (timpl-args impl)) '(:i32 :f64)))
                                                     fitting))
                                       (first fitting))
                                   source))))))
           (shared-p (ty) (and (eq (type-head ty) :std) (member (second ty) '(rc arc)) t)))
      (cond
        ((tv-p to) nil)
        ;; impl From<Source> for To
        ((multiple-value-bind (impl source)
             (impl-for (std-trait "From") #'timpl-self-type #'timpl-first-arg)
           (when impl
             (unify (timpl-self-type impl) to)
             (unify (first (timpl-args impl)) source)
             (list :fn (note-chosen (gethash "from" (timpl-methods impl)))))))
        ;; impl Into<To> for Source
        ((multiple-value-bind (impl source)
             (impl-for (std-trait "Into") #'timpl-first-arg #'timpl-self-type)
           (when impl
             (unify (timpl-self-type impl) source)
             (unify (first (timpl-args impl)) to)
             (list :fn (note-chosen (gethash "into" (timpl-methods impl)))))))
        ;; every type is made From itself
        ((could-unify exact to) (unify exact to) (list :identity))
        ((named-conversion exact to))
        ((and (pin-inner to) (eq (type-head exact) :box) (unify (pin-inner to) exact))
         (list :identity))
        ;; (an address, a port): what the address is made an IpAddr by
        ((and (equal to '(:adt socket-addr)) (eq (type-head exact) :tuple) (= (length exact) 3))
         (let ((host (find-conversion (second exact) '(:adt ip-addr))))
           (when host
             (unify (third exact) :u16)
             (list :socket-addr host))))
        ;; what is lent to a Cow, what one owns, and what is made of what is
        ;; in one
        ((cow-inner to)
         ;; (`Cow::from("a")`: what it is made From says what it lends)
         (when (tv-p (prune (cow-inner to)))
           (let ((lent (case from
                         ((:str :string) :str)
                         ((:path :path-buf) :path)
                         ((:os-str :os-string) :os-str)
                         (t (and (member (type-head from) '(:slice :array :vec))
                                 (list :slice (second from)))))))
             (when lent (unify (cow-inner to) lent))))
         (let* ((lends (prune (cow-inner to)))
                (owned (prune (cow-owns to))))
           (cond ((and (eq (type-head lends) :slice) (ref-type-p exact)
                       (member (type-head from) '(:slice :array :vec))
                       (unify (second lends) (second from)))
                  (list :cow-borrowed))
                 ((and (eq (type-head lends) :slice) (eq (type-head exact) :vec)
                       (unify owned exact))
                  (list :cow-owned))
                 ((equal exact owned) (list :cow-owned))
                 ((and (ref-type-p exact) (or (equal from owned) (equal from lends)))
                  (list :cow-borrowed))
                 (t nil))))
        ((cow-inner exact)
         (let* ((lends (prune (cow-inner exact)))
                (owned (prune (cow-owns exact)))
                (shared (shared-p to))
                (holds (prune (cond (shared (third to)) ((eq (type-head to) :box) (second to)) (t to)))))
           (cond ((and (eq (type-head to) :box) (error-object-p holds))
                  (list :behind-cow (list :string-error)))
                 ((unify holds (if (eq holds to) owned lends))
                  (list :from-cow lends shared)))))
        ;; Box<dyn Error> holds any error, or just a message
        ((and (eq (type-head to) :box) (error-object-p (second to)))
         (cond ((member from '(:str :string)) (list :string-error))
               ((and (not (tv-p from)) (implements-p from (std-trait "Error")))
                (list :dyn from))
               (t nil)))
        ;; a String, From text and From a char
        ((and (eq to :string) (member from '(:str :string))) (list :to-string))
        ((and (eq to :string) (eq exact :char)) (list :char-string))
        ;; a VecDeque is made From a Vec or an array, and a Vec From a VecDeque;
        ;; a LinkedList, From an array
        ((and (queue-type-p to)
              (member (type-head exact) (if (deque-type-p to) '(:vec :array) '(:array)))
              (unify (third to) (second exact)))
         (list (if (eq (type-head exact) :vec) :identity :row)))
        ((and (eq (type-head to) :vec) (deque-type-p exact) (unify (second to) (third exact)))
         (list :identity))
        ;; a Vec is made From an array; From a slice or an array that is
        ;; borrowed, by cloning what that holds; From a slice in a Box, which
        ;; is one; and From text, of its bytes
        ((and (eq (type-head to) :vec) (eq (type-head exact) :array)
              (unify (second to) (second exact)))
         (list :row))
        ((and (eq (type-head to) :vec) (ref-type-p exact)
              (member (type-head from) '(:slice :array))
              (unify (second to) (second from)))
         (list :to-vec))
        ((and (eq (type-head to) :vec) (eq (type-head exact) :box)
              (eq (type-head from) :slice)
              (unify (second to) (second from)))
         (list :identity))
        ((and (eq (type-head to) :vec)
              (or (eq exact :string) (and (ref-type-p exact) (eq from :str)))
              (unify (second to) :u8))
         (list :bytes))
        ((and (eq (type-head to) :vec) (eq exact :c-string) (unify (second to) :u8))
         (list :c-bytes))
        ;; a BinaryHeap is made From a Vec or an array, and a Vec From a BinaryHeap
        ((and (heap-type-p to) (member (type-head exact) '(:vec :array))
              (unify (third to) (second exact)))
         (list :heap))
        ((and (eq (type-head to) :vec) (heap-type-p exact) (unify (second to) (third exact)))
         (list :identity))
        ;; a set or a map, From an array of what it is to hold
        ((and (or (map-type-p to) (set-type-p to)) (eq (type-head exact) :array)
              (unify (if (map-type-p to) (list :tuple (third to) (fourth to)) (third to))
                     (second exact))
              ;; (and one that hashes does so as it does where nothing is said)
              (or (not (hash-table-type-p to)) (unify (car (last to)) :random-state)))
         (list :collect))
        ;; an io::Error From the kind of one; PathBuf and OsString, From
        ;; whatever holds the text of one; a Stdio From a file or a pipe
        ((and (eq to :io-error) (equal exact '(:adt error-kind))) (list :error-kind))
        ((and (eq to :exit-code) (eq exact :u8)) (list :identity))
        ((and (eq to :path-buf) (member from *path-likes*)) (list :path-buf))
        ((and (eq to :os-string) (member from *path-likes*)) (list :os-string))
        ((and (eq to :c-string) (member from '(:c-str :c-string))) (list :identity))
        ((and (eq to :stdio) (member exact *stdio-likes*)) (list :identity))
        ;; a number, From one of a type that it holds every value of, From a
        ;; bool and From a char; and a char From a byte
        ((and (or (int-type-p to) (float-type-p to)) (primitive-conversion exact to)))
        ((and (eq to :char) (eq exact :u8)) (list :code-char))
        ;; the number that one which is not 0 is, and the same as a wider one
        ((and (number-inner exact) (or (int-type-p to) (number-inner to))) (list :identity))
        ;; what holds one thing, made From the thing
        ((and (eq (type-head to) :option) (unify (second to) exact)) (list :some))
        ((and (eq (type-head to) :box) (not (held-as-owned (second to)))
              (unify (second to) exact))
         (list :identity))
        ;; a str or a row of its own in a Box, an Rc or an Arc: the String or
        ;; the Vec that owns it is made, and that is what is held
        ((and (or (eq (type-head to) :box) (shared-p to))
              (held-as-owned (if (shared-p to) (third to) (second to))))
         ;; (and where it is made From such a Box, From the String or the Vec
         ;; that this one is)
         (let* ((owned (held-as-owned (if (shared-p to) (third to) (second to))))
                (source (or (and (eq (type-head exact) :box) (held-as-owned (second exact)))
                            exact))
                (inner (find-conversion source owned)))
           (and inner (list (if (shared-p to) :shared :as) inner owned))))
        ;; an Rc or an Arc, From a Box of what it is to hold
        ((and (shared-p to) (eq (type-head exact) :box) (unify (third to) (second exact)))
         (list :shared (list :identity) nil))
        ;; an Rc, a Cell, a Mutex, From what it is to hold; an atomic number too
        ((and (holder-of-one-p to) (unify (third to) exact)) (list :holder))
        ((and (assoc to *atomic-types*) (unify (atomic-inner to) exact)) (list :holder))
        ((and (eq (type-head to) :std) (eq (second to) 'atomic-ptr)
              (unify (list :ptr t (third to)) exact))
         (list :holder))
        ;; a NonNull, From a reference
        ((and (non-null-type-p to) (ref-type-p exact) (unify (third to) (third exact)))
         (list :non-null exact))
        (t nil)))))

(defun conversion-signature (name params ret emit &key self-kind settle flow)
  "The signature of NAME, a function of `From`, `Into`, `TryFrom`, `FromStr` or
`Default`, for the one use of it that is being checked: it takes PARAMS and gives
a RET. What a call of it becomes depends on the types that the two turn out to
have, and is said by EMIT when the code is made. SETTLE is called when what is to
be made into another thing has been checked: that is the soonest that anything can
be said of it. FLOW gives what the types say of loans, when they are known."
  (when (and *crate* (dropped-type-in-p ret))
    (setf (crate-drops *crate*) t))     ; see drops.lisp
  (make-fsig :name name :params params :ret ret :self-kind self-kind
             :conv (and settle (list (list :then settle)))
             :emit emit :flow flow))

(defun impl-flow (impl made)
  "What is made by IMPL, an impl of `From` or `TryFrom` that is the library's, of
the type MADE, holds of what it is made from: a FLOW, as SIGNATURE-FLOW gives it of
`fn from(value: T) -> Self`. The two hold the same where the same type parameter is
in both, `impl<T, const N: usize> From<[T; N]> for Vec<T>`; and a reference in the
one is the reference in the other, `impl<'a, T> From<&'a Option<T>> for Option<&'a
T>`: there is one lifetime in any of these."
  (labels ((held (ty)
             (let ((ty (prune ty)))
               (cond ((atom ty) '())
                     ((eq (car ty) :param) (list (second ty)))
                     ((eq (car ty) :ref) (adjoin 1 (held (third ty))))
                     ((eq (car ty) :array) (held (second ty))) ; (its length holds nothing)
                     (t (reduce (lambda (names more) (union names more :test #'equal))
                                (mapcar #'held (type-parts ty)) :initial-value '())))))
           (place (ty)
             (if (ref-type-p (prune ty))
                 (list 1 (held (third (prune ty))))
                 (list nil (held ty)))))
    (destructuring-bind (top rest) (place made)
      (make-flow (list (append (place (first (timpl-args impl))) (list nil nil)))
                 (list (and top t) top rest nil)
                 '() '() nil '() '()))))

(defun conversion-flow (how from to)
  "What a TO that is made from a FROM holds of it, HOW being the conversion: what
the program's own `from` or `into` says, if it is one of those, and else what the
impl of the library's does. NIL where nothing is known."
  (if (eq (first how) :fn)
      (fsig-flow (second how))
      (let ((impl (first (candidate-impls to (std-trait "From") (list from)))))
        (and impl (impl-flow impl (timpl-self-type impl))))))

(defun try-conversion-flow (how from to)
  "The same, HOW being how a FROM is tried as a TO."
  (case (first how)
    (:fn (fsig-flow (second how)))
    (:sure (conversion-flow (second how) from to))
    (t (let ((impl (first (candidate-impls to (std-trait "TryFrom") (list from)))))
         (and impl
              (impl-flow impl (list :result (timpl-self-type impl)
                                    (cdr (assoc "Error" (timpl-assoc impl) :test #'string=)))))))))

(defun converts-p (from to by)
  "Is there a conversion of a FROM to a TO, as the table has it? => :YES, :NO or :MAYBE.
BY is the trait that is asked for: :FROM, of `T::from(x)`, which is `TO: From<FROM>`;
or :INTO, of `x.into()`, which is `FROM: Into<TO>`, and that a type may implement by
itself as well as by what is made From it."
  (ecase by
    (:from (implements to (std-trait "From") (list from)))
    (:into (implements from (std-trait "Into") (list to)))))

(defun settle-literal-source (from to by)
  "FROM is the type of a number that nothing has given a type to yet, and the number is
to be made a TO. Where TO is made From one type only of that kind of number, the number
is of that type, as it is for rustc: `u8::from(7)` is of a u8, `f32::from(0.5)` of an
f32, and the 9 that a `Cell<u8>` is made From is a u8. => :NONE where TO is made From no
such number at all, which is so whatever the number turns out to be; else true if FROM
was given its type. Where there are several types the number is left to be what it
would have been, an i32 or an f64, and that has to be one of them. BY: see CONVERTS-P;
or :TRY, of what TO may be tried from."
  (let* ((from (prune from))
         (those (remove-if (lambda (ty)
                             (eq (if (eq by :try)
                                     (implements to (std-trait "TryFrom") (list ty))
                                     (converts-p ty to by))
                                 :no))
                           (if (eq (tv-kind from) :int) *int-types* '(:f32 :f64)))))
    (cond ((null those) :none)
          ((null (rest those)) (unify from (first those)) t)
          (t nil))))

(defun promised-conversion-p (from to)
  "Does a bound in scope say that a FROM is made a TO, `T: Into<Seg>` or `Seg:
From<T>`? That is then the conversion, ahead of any impl that would do: an
`impl<U: Into<Id>> From<U> for Seg` asks something else of T."
  (or (promised-impls-for (std-trait "Into") from (list to))
      (promised-impls-for (std-trait "From") to (list from))))

(defun conversion-of (where from to unmet &optional (by :into))
  "How a value of the type FROM is made one of the type TO by `From`, for the expression
WHERE that asks for it: `x.into()`, `T::from(x)`, an argument for an `impl Into<T>`, the
error that a `?` passes on. => a function that gives the conversion, as CONVERSION-FORM
takes it, when the code is made. The types need not be known yet: what the conversion
says of them is settled when it can be.

Whether there is such a conversion is the table's to say (CONVERTS-P, of the trait
that BY names), and how one is carried out FIND-CONVERSION's. Where the table has
none, UNMET is called with the type that FROM is, to say so as rustc does: once, and
the rest of the function is gone on with.

A number that nothing has given a type to is of the one type of its kind that TO is
made From, where there is one (SETTLE-LITERAL-SOURCE). Where there are several it is an
i32 or an f64 in the end; and of one that TO is then not made From, rustc says nothing
in a body of which it has said something already.

In `0.into()` where a T is wanted, T being a type parameter that stands for TO this
time, it is the bounds on T that say what the number is, as in `T: From<u8>`. That is
found where the body is written, and noted there for each instance to take
\(DECIDED-ARGUMENTS). Where nothing was noted the number is taken on trust: see
TRUST-LITERAL-SOURCE."
  (let ((conversion nil)
        (number (literal-type-p from)))
    ;; what a bound said the number is, where this was written for any type
    (let ((promised (and (or number (unknown-type-p from)) (consp where)
                         (not (eq (third (decision-of where)) :into))
                         (first (decided-arguments where)))))
      (when (and promised (number-type-named-p promised))
        (unify from promised)))
    (labels ((refuse (said)
               (funcall unmet said)
               (setf conversion (list :identity)))
             (settle (&optional finally last)
               (prog1 (settle-now finally last)
                 ;; (a number that a bound has given its type to, in a body that
                 ;; is checked as written: so it is in each instance)
                 (when (and *as-written* number (consp where)
                            (number-type-named-p from)
                            ;; (and not for want of anything that said so)
                            (not (defaulted-literal-p from))
                            (type-has-params-p to))
                   (decide where :conversion 0 nil (list (prune from))))))
             (settle-now (finally last)
               (cond
                 (conversion)
                 ((or (unknown-type-p from)
                      (let ((to (prune to))) (and (tv-p to) (eq (tv-kind to) :any))))
                  ;; nothing says what one of them is: every type is made From itself
                  (when finally
                    (if (unify from to)
                        (setf conversion (list :identity))
                        (refuse from))))
                 ((and (literal-type-p from) (eq (settle-literal-source from to by) :none))
                  (refuse from))
                 ((and (literal-type-p from) (not finally))
                  ;; it may yet be given a type
                  (and last (setf conversion (trust-literal-source from to))))
                 ((eq (converts-p from to by) :no)
                  (cond ((not (defaulted-literal-p from)) (refuse from))
                        (*faulted-before-defaults* (setf conversion (list :identity)))
                        (t (refuse (resolve from)))))
                 ;; `Rc::from("yew")` may be an `Rc<&str>` or an `Rc<str>`: while
                 ;; there is more than one impl that it may be, and something
                 ;; that is still to be known, it is not for this to choose
                 ((and (not finally)
                       (or (type-vars-in to) (type-vars-in from))
                       (rest (candidate-impls to (std-trait "From") (list from))))
                  nil)
                 (t
                  (let ((found (or (and *as-written* (promised-conversion-p from to)
                                        (list :identity))
                                   (find-conversion from to)
                                   ;; (of a type parameter, in a body that is only
                                   ;; checked as written: the conversion is the one
                                   ;; of each instance)
                                   (and *as-written*
                                        (or (type-has-params-p from) (type-has-params-p to))
                                        (list :identity)))))
                    (cond (found (setf conversion found))
                          (finally
                           (rust-error where "the conversion of a `~A` to a `~A` is in Rust's library, ~
                                              and clrust does not carry it out yet"
                                       (type-string from) (type-string to)))
                          (t nil)))))))
      (unless (settle)
        (before-defaults (final) (and (settle nil final) t))
        (defer (settle t)))
      #'settle)))

(defun trust-literal-source (from to)
  "FROM is the type of a number that nothing has given a type to, and TO, which the
number is to be made, is made From several types of such numbers. Where TO is what a
type parameter stands for this time, in something generic that is checked for one set
of types, the number is taken to be what any bound on the parameter can have named: of
TO's own type, if that is its kind, and else a whole number that a float is made From.
=> the conversion; NIL where nothing here is checked for a parameter that stands for TO."
  (let ((to (resolve to))
        (kind (tv-kind (prune from))))
    (and (stands-for-parameter-p to)
         (cond ((or (and (eq kind :int) (int-type-p to))
                    (and (eq kind :float) (float-type-p to)))
                (unify from to)
                (list :identity))
               ((and (eq kind :int) (float-type-p to)) (list :float))))))

(defun receiver-as-taken (recv-type)
  "What `x.into()` and `x.try_into()` are handed, for an x of the type RECV-TYPE: x
itself; but a reference to it where it is a slice or a str, of which there is no value
to hand over, as in `row[..2].try_into()`."
  (if (unsized-type-p recv-type)
      (list :ref nil (prune recv-type))
      recv-type))

(defun promised-into (node from &optional (by "Into"))
  "What `x.into()`, at NODE, makes of an x of the type FROM, where a bound
says: FROM is a type parameter that is promised one `Into` and no other, `T:
Into<u64>`, and so that is the one that is meant, whatever is wanted of the
call, as rustc takes what a bound says before any impl. It is found where the
body is written and noted there, and each instance takes it from there, in
its own types. NIL where no bound says. BY: the trait, which is TryInto for
`x.try_into()`; and the second value is then what the bound has it fail
with, where the body is written."
  (cond (*as-written*
         (let ((from (prune from)))
           (when (parameter-type-p from)
             (let ((those (promised-impls (std-trait by) from)))
               (when (and those (null (cdr those)))
                 (let ((target (resolve (first (timpl-args (first those))))))
                   (decide node :conversion 0 :into (list target))
                   (values target
                           (cdr (assoc "Error" (timpl-assoc (first those))
                                       :test #'string=)))))))))
        ((consp node)
         (let ((decision (decision-of node)))
           ;; (of the trait itself, where a path names it: `Into::into(x)`)
           (and (or (eq (third decision) :into) (eq (first decision) (std-trait by)))
                (first (decided-arguments node)))))))

(defun into-method (node recv-type expected)
  "x.into(): the conversion follows from the type the result has to have; or
from what a bound says, of an x that is of a type parameter (PROMISED-INTO).
An x that is a parameter declared `impl Into<T>` is the T already, which it
was made where the function was called, and that is what comes of it."
  (let* ((from (receiver-as-taken recv-type))
         (promised (or (promised-into node from)
                       (let ((receiver (second node)))
                         (and (consp receiver)
                              (member (info receiver :var) *into-parameters*)
                              from))))
         (to (cond ((null promised) (or expected (fresh)))
                   ((and expected (unify expected promised)) expected)
                   (t promised)))
         (how (conversion-of node from to
                             (lambda (from)
                               ;; (said at the `into`, as rustc says it)
                               (say-unmet (name-loc node) from (std-trait "Into") (list to))))))
    (conversion-signature "Into::into" '() to
                          (lambda (x) (conversion-form (funcall how) x (prune to)))
                          :self-kind :value
                          :flow (lambda () (conversion-flow (funcall how) from to)))))

(defun from-function (where to place)
  "`T::from`, for the type TO that T is; and `From::from` with nothing said about the
types, as in `.map_err(From::from)`, where TO follows from how it is used. => its
signature, for this use. PLACE is where rustc says that TO is not made From such a
value: where the type is named."
  (let* ((from (fresh))
         (how (conversion-of where from to
                             (lambda (said)
                               (say-unmet place to (std-trait "From") (list said)))
                             :from)))
    ;; A type that is made From nothing but itself: there is one impl that this can
    ;; be, and rustc has chosen it before it looks at what is handed over. That
    ;; then has to be of the type, and is a mismatch where it is not.
    (unless (tv-p (prune to))
      (let ((those (candidate-impls to (std-trait "From") (list from))))
        (when (and those (null (rest those))
                   (eq (type-head (timpl-self-type (first those))) :param))
          (unify from to))))
    (conversion-signature "From::from" (list from) to
                          (lambda (x) (conversion-form (funcall how) x (prune to)))
                          :settle how
                          :flow (lambda () (conversion-flow (funcall how) from to)))))

(defun path-type-loc (callee)
  "Where the type is named in CALLEE, the path of a function of a type: at the start of
`u8::from`, and within the brackets of `<u8>::from`."
  (and (consp callee)
       (or (case (car callee)
             (:path (segment-loc (second callee) 0))
             (:qpath (node-loc (second callee))))
           (node-loc callee))))

;;; ------------------------------------------------------------------
;;; One thing tried as another: `TryFrom` and `TryInto`

(defvar *tried-conversions* nil
  "While a body is checked: (TO . FROM) for each pair of types of which it has been
asked what a `TryFrom` between them fails with, and there is none. See TRY-FROM-FUNCTION.")

(defun find-try-conversion (from to)
  "How a value of the type FROM is tried as one of the type TO by `TryFrom`, both of
them known. => (values HOW FAILURE): what TRY-CONVERSION-FORM makes the code of, and the
type of what is given where it fails, which is the `Error` of the impl. NIL if nothing
here carries it out. Which impl it is, is the table's to say: one of the program's, one
that the library has for the two types, or else the one that every type has that is
made From the other, which cannot fail."
  (let* ((from (prune from))
         (to (prune to))
         (trait (std-trait "TryFrom"))
         (yours (find-if (lambda (impl)
                           (and (could-unify (timpl-self-type impl) to)
                                (could-unify (first (timpl-args impl)) from)))
                         (program-impls-of trait to)))
         (theirs (and (not yours) (first (candidate-impls to trait (list from))))))
    (cond
      (yours
       (unify (timpl-self-type yours) to)
       (unify (first (timpl-args yours)) from)
       (let ((sig (note-chosen (gethash "try_from" (timpl-methods yours)))))
         (values (list :fn sig) (third (fsig-ret sig)))))
      ((null theirs) nil)
      ;; `impl<T, U: Into<T>> TryFrom<U> for T`
      ((eq (type-head (timpl-self-type theirs)) :param)
       (let ((conversion (find-conversion from to)))
         (and conversion (values (list :sure conversion) :never))))
      (t
       (let ((failure (subst-params (cdr (assoc "Error" (timpl-assoc theirs) :test #'string=))
                                    (append (matched-params (timpl-self-type theirs) to)
                                            (matched-params (timpl-args theirs) (list from)))))
             (how (cond ((and (int-type-p to) (int-type-p from)) (list :int))
                        ((and (number-inner to) (number-inner from)) (list :number))
                        ((and (number-inner to) (int-type-p from)) (list :non-zero))
                        ((and (eq to :bool) (int-type-p from)) (list :bool))
                        ((and (eq to :char) (eq from :u32)) (list :char))
                        ((and (int-type-p to) (eq from :char)) (list :char-code))
                        ;; a Vec as an array: itself, which is given back if it is
                        ;; not as long; and a slice, of which copies are made
                        ((and (eq (type-head to) :array) (eq (type-head from) :vec))
                         (unify (second to) (second from))
                         (list :vec))
                        ;; (and in a Box: a row that is in one is the Vec that it is
                        ;; held as, and an array that is in one is that array)
                        ((and (eq (type-head to) :box)
                              (or (eq (type-head from) :vec)
                                  (and (eq (type-head from) :box)
                                       (eq (type-head (prune (second from))) :slice))))
                         (let ((array (prune (second to)))
                               (row (if (eq (type-head from) :vec) from (prune (second from)))))
                           (unify (second array) (second row)))
                         (list :vec))
                        ((and (eq (type-head to) :array) (ref-type-p from)
                              (eq (type-head (prune (third from))) :slice))
                         (unify (second to) (second (prune (third from))))
                         (list :slice))
                        ;; (and as a reference to one, which is to a part of the row)
                        ((and (ref-type-p to) (ref-type-p from)
                              (eq (type-head (prune (third to))) :array)
                              (eq (type-head (prune (third from))) :slice))
                         (unify (second (prune (third to))) (second (prune (third from))))
                         (list :part))
                        ((and (eq to :string) (eq (type-head from) :vec))
                         ;; (which is `String::from_utf8`)
                         (list :text)))))
         (and how (values how failure)))))))

(defun try-conversion-of (where from to failure unmet)
  "How a value of the type FROM is tried as one of the type TO by `TryFrom`, for the
expression WHERE that asks for it: `x.try_into()`, `T::try_from(x)`. FAILURE is the type
of what it gives where it fails, which is settled here when the two types are known.
=> a function that gives what TRY-CONVERSION-FORM takes, when the code is made. Where
the table has no impl for the two, UNMET is called with the type that FROM is, to say
so as rustc does; the rest of the function is gone on with."
  (let ((how nil))
    (labels ((refuse (said)
               (funcall unmet said)
               ;; (what it fails with is anybody's guess, and so is what is
               ;; wrong with the rest because of it)
               (setf *tainted* t
                     how (list :none)))
             (settle (&optional finally)
               (cond
                 (how)
                 ((or (unknown-type-p from)
                      (let ((to (prune to))) (and (tv-p to) (eq (tv-kind to) :any))))
                  (when finally
                    (rust-error where "type annotations needed: nothing says what is to be ~
                                       tried as what here")))
                 ;; a number that nothing has given a type to: of the one type that
                 ;; there is an impl for, `Port::try_from(80)`, or it may yet be
                 ;; given one
                 ((and (literal-type-p from)
                       (case (settle-literal-source from to :try)
                         ((t) nil)
                         (:none (refuse from) t)
                         (t (not finally))))
                  how)
                 ((and (eq (implements to (std-trait "TryFrom") (list from)) :no)
                       ;; (or what is tried is promised that it can be: `T: TryInto<u8>`)
                       (not (promised-p from (std-trait "TryInto") (list to))))
                  (refuse (if (defaulted-literal-p from) (resolve from) from)))
                 (t
                  (multiple-value-bind (found error)
                      (multiple-value-bind (found error) (find-try-conversion from to)
                        (if (or found
                                (not *as-written*)
                                (not (or (type-has-params-p from) (type-has-params-p to))))
                            (values found error)
                            ;; (of a type parameter, in a body that is only
                            ;; checked as written: each instance tries its own)
                            (values (list :none)
                                    (or (promised-type to (std-trait "TryFrom") "Error" (list from))
                                        (promised-type from (std-trait "TryInto") "Error" (list to))
                                        (fresh)))))
                    (cond (found
                           (must-unify where failure error)
                           (setf how found))
                          (finally
                           (rust-error where "trying a `~A` as a `~A` is in Rust's library, ~
                                              and clrust does not carry it out yet"
                                       (type-string from) (type-string to)))
                          (t nil)))))))
      (unless (settle)
        (before-defaults (final) (and (settle) t))
        (defer (settle t)))
      #'settle)))

(defun try-into-method (node recv-type expected)
  "x.try_into(): Result<T, <T as TryFrom<X>>::Error>, for the T that is expected."
  (let* ((x (and expected (prune expected)))
         (to (if (eq (type-head x) :result) (second x) (fresh)))
         (failure (if (eq (type-head x) :result) (third x) (fresh)))
         (recv-type (receiver-as-taken recv-type)))
    ;; (what a bound says it is tried as, `T: TryInto<u8>`, where one does)
    (multiple-value-bind (target fails) (promised-into node recv-type "TryInto")
      (when target
        (unless (unify to target) (setf to target))
        (when fails
          (unless (unify failure fails) (setf failure fails)))))
    (let ((how (try-conversion-of
                node recv-type to failure
                (lambda (from)
                  ;; (said at the `try_into`, as rustc says it: and what `TryFrom`
                  ;; fails with for the two has been asked for by then)
                  (pushnew (cons (resolve to) (resolve from)) *tried-conversions* :test #'equal)
                  (say-unmet (name-loc node) to (std-trait "TryFrom") (list from))))))
      (conversion-signature "TryInto::try_into" '() (list :result to failure)
                            (lambda (x)
                              (try-conversion-form (funcall how) x (resolve recv-type)
                                                   (resolve to)))
                            :self-kind :value
                            :flow (lambda ()
                                    (try-conversion-flow (funcall how) recv-type to))))))

(defun try-from-function (where to place)
  "`T::try_from`, for the type TO that T is: its signature for this use, which gives a
Result<T, <T as TryFrom<X>>::Error>. PLACE is where rustc says that there is
no such conversion: where the type is named. It says two things there, of two types
that it is asked about for the first time in a body: that the one is not `TryFrom` the
other; and, since it then looks for what the conversion fails with in the impl that
every type has, that the other is not `Into` the one. The second it says once."
  (let* ((from (fresh))
         (failure (fresh))
         (how (try-conversion-of
               where from to failure
               (lambda (said)
                 (say-unmet place to (std-trait "TryFrom") (list said))
                 (let ((pair (cons (resolve to) (resolve said))))
                   (unless (member pair *tried-conversions* :test #'equal)
                     (push pair *tried-conversions*)
                     (say-unmet place said (std-trait "Into") (list to))))))))
    (conversion-signature "TryFrom::try_from" (list from) (list :result to failure)
                          (lambda (x)
                            (try-conversion-form (funcall how) x (resolve from) (resolve to)))
                          :settle how
                          :flow (lambda () (try-conversion-flow (funcall how) from to)))))

(defun conversion-method (node recv-type name expected)
  (string-case name
    ("into" (into-method node recv-type expected))
    ("try_into" (try-into-method node recv-type expected))
    (t nil)))

(defun check-into-argument (arg param)
  "ARG is passed for a parameter declared `impl Into<PARAM>`."
  (let* ((actual (check-expr arg))
         (how (conversion-of arg actual param
                             (lambda (from)
                               ;; (said at the argument, of what it is)
                               (say-unmet arg from (std-trait "Into") (list param))))))
    (setf (info arg :coerce) (list :into how param))))

;;; ------------------------------------------------------------------
;;; Something read from text: `FromStr`

(defun find-text-reading (to)
  "How text is read as a TO by `FromStr`, TO being known. => (values HOW FAILURE): what
TEXT-READING-FORM makes the code of, and the type of what is given where the text is
not one, which is the `Err` of the impl that the table has. NIL if nothing here carries
it out."
  (let* ((to (prune to))
         (yours (from-str-method to))
         (theirs (and (not yours) (first (candidate-impls to (std-trait "FromStr"))))))
    (cond (yours (values (list :fn yours) (third (fsig-ret yours))))
          ((null theirs) nil)
          (t (let ((how (cond ((timpl-function theirs) (list :call (timpl-function theirs)))
                              ((int-type-p to) (list :int))
                              ((number-inner to) (list :non-zero))
                              ((float-type-p to) (list :float))
                              ((eq to :bool) (list :bool))
                              ((eq to :char) (list :char))
                              ((eq to :string) (list :sure (list :to-string)))
                              ((eq to :path-buf) (list :sure (list :path-buf)))
                              ((eq to :os-string) (list :sure (list :os-string))))))
               (and how
                    (values how (cdr (assoc "Err" (timpl-assoc theirs) :test #'string=)))))))))

(defun parse-method (node targs expected)
  "text.parse::<T>(): Result<T, <T as FromStr>::Err>, for the T that is written or that
is wanted. Where T is not read from text, that is said at the `parse`, as rustc says
it, and the rest of the function is gone on with."
  (let ((to (parse-target targs expected))
        (failure (fresh))
        (how nil))
    (labels ((settle (&optional finally)
               (let ((to (prune to)))
                 (cond
                   (how)
                   ((and (tv-p to) (eq (tv-kind to) :any))
                    (when finally
                      (rust-error node "type annotations needed: nothing says what `.parse()` is to ~
                                        make here; write `.parse::<i32>()`, say")))
                   ;; a number that nothing has given a type to yet: what it fails
                   ;; with is the same for every type that it may be
                   ((tv-p to)
                    (unify failure (if (eq (tv-kind to) :float) :parse-float-error :parse-int-error))
                    nil)
                   ((eq (implements to (std-trait "FromStr")) :no)
                    (say-unmet (name-loc node) to (std-trait "FromStr") nil)
                    (setf *tainted* t
                          how (list :none)))
                   (t
                    (multiple-value-bind (found error)
                        (multiple-value-bind (found error) (find-text-reading to)
                          (if (or found (not *as-written*) (not (type-has-params-p to)))
                              (values found error)
                              ;; (of a type parameter, in a body that is only
                              ;; checked as written: each instance reads its own)
                              (values (list :none)
                                      (or (promised-type to (std-trait "FromStr") "Err")
                                          (fresh)))))
                      (cond (found
                             (must-unify node failure error)
                             (setf how found))
                            (finally
                             (rust-error node "reading a `~A` from text is in Rust's library, and ~
                                               clrust does not carry it out yet"
                                         (type-string to)))
                            (t nil))))))))
      (unless (settle)
        (before-defaults (final) (and (settle) t))
        (defer (settle t)))
      (conversion-signature "str::parse" '() (list :result to failure)
                            (lambda (s) (text-reading-form (settle t) s (resolve to)))
                            :self-kind :ref))))

(defun from-str-method (ty)
  "The `from_str` of TY's own `impl FromStr`, if it has one."
  (let ((candidates (and (not (tv-p (prune ty)))
                         (trait-function-candidates ty "from_str" (std-trait "FromStr")))))
    (and candidates (cdr (first candidates)))))

(defun default-signature (ty)
  "The signature of `T::default`, for the type TY that T is, or turns out to be."
  (conversion-signature "Default::default" '() ty (lambda () (default-form ty))))

(defun default-impl (ty)
  "The `default` of TY's own `impl Default`, if it has one."
  (let ((candidates (and (not (tv-p (prune ty)))
                         (trait-function-candidates ty "default" (std-trait "Default")))))
    (and candidates (cdr (first candidates)))))

(defun adt-default-form (ty)
  "A form for the default value of the struct or enum TY, or NIL."
  (let ((yours (default-impl ty)) (adt (adt-of ty)))
    (cond (yours (call-form yours))
          ((not (and adt (member "Default" (adt-derives adt) :test #'string=))) nil)
          ((eq (adt-kind adt) :struct)
           ;; (each field has a Default, or the `derive` asks for what there is not)
           `(,(adt-ctor adt)
             ,@(mapcar (lambda (f)
                         (unless (has-default-p (field-type f))
                           (rust-error nil "the trait bound `~A: Default` is not satisfied: ~
                                            `#[derive(Default)]` on `~A` asks it of the field `~A`"
                                       (type-string (field-type f)) (shown-name (adt-name adt))
                                       (field-name f)))
                         (default-form (field-type f)))
                       (adt-fields adt))))
          (t (let ((v (find-if #'variant-default (adt-variants adt)))) ; the one marked #[default]
               (and v (variant-keyword v)))))))

;;; ------------------------------------------------------------------
;;; Operators, comparison and indexing through impls

(defun primitive-operand-p (ty)
  "Is TY a type whose operators are built in (or one not known yet)?"
  (let ((ty (prune ty)))
    (or (tv-p ty) (int-type-p ty) (float-type-p ty) (eq ty :bool))))

(defun operator-method (op l &key (r nil binary) assign)
  "The method of your `impl Add<R> for L` -- or of whichever trait OP belongs
to -- if there is one for these operand types, which it then settles. With
ASSIGN, of `impl AddAssign<R> for L`. L and R are the operands' types as they
are: `&a + &b` is for an `impl Add<&Grid> for &Grid` to answer, and no other.
An impl of the library's has no methods here, and settles nothing: of `a + b`
with a `&str` on the right, A may be a String or a Cow."
  (destructuring-bind (trait-name method) (getf *operator-traits* op)
    (let* ((trait (std-trait (if assign (format nil "~AAssign" trait-name) trait-name)))
           (method (if assign (format nil "~A_assign" method) method))
           (impl (find-if (lambda (impl)
                            (and (gethash method (timpl-methods impl))
                                 (could-unify (timpl-self-type impl) l)
                                 (or (not binary) (could-unify (first (timpl-args impl)) r))))
                          (impls-of trait l))))
      (when impl
        (unify (timpl-self-type impl) l)
        (when binary (unify (first (timpl-args impl)) r))
        (gethash method (timpl-methods impl))))))

(defun comparison-p (op)
  "Is OP `==`, `<` or one of their kind?"
  (and (member op '(:eq :ne :lt :gt :le :ge)) t))

(defun operator-trait (op &optional assign)
  "The trait that the operator OP is a method of: Add for `+`, and with
ASSIGN AddAssign, for `+=`; PartialEq for `==` and `!=`, and PartialOrd for
`<` and the three like it."
  (case op
    ((:eq :ne) (std-trait "PartialEq"))
    ((:lt :gt :le :ge) (std-trait "PartialOrd"))
    (t (let ((name (first (getf *operator-traits* op))))
         (std-trait (if assign (format nil "~AAssign" name) name))))))

(defun operator-impls (trait left)
  "The impls of TRAIT, an operator's, that may be for a value of the type
LEFT as it is, whatever is on the operator's right: those written for the
type, whose own bounds may hold. :UNKNOWN where the type is not known yet,
and so nothing can be said of it. Of a type that a bound in scope asks the
operator of as it is, `&'a T: Add<&'a T, Output = T>` or `u32: Add<T>`, they
are what the bound promises, which rustc takes before any impl."
  (let ((left (prune left)))
    (cond ((or (and (tv-p left) (eq (tv-kind left) :any))
               (member (type-head left) '(:param :proj))
               (eq left :never))
           :unknown)
          ((and *as-written*
                ;; (a bound with no type parameter in it is as good as not there)
                (remove-if-not (lambda (impl)
                                 (or (type-has-params-p left)
                                     (cl:some #'type-has-params-p (timpl-args impl))))
                               (promised-impls trait left))))
          (t (remove-if (lambda (impl) (eq (impl-verdict impl left nil nil nil) :no))
                        (impls-in-table trait left))))))

(defun operator-types (impl left &optional (with-output t) right)
  "IMPL is the one impl of an operator's trait that there is for the type
LEFT: so that is what it is written for, which this settles. => what the
impl takes on the operator's right (NIL for an operator of one value), and
what comes of the operator (NIL for one that assigns). The third value
writes a type of the impl's out as the first two are: its Output, where that
is not asked for here (WITH-OUTPUT is NIL) because it hangs on what the
impl's parameters turn out to be.

RIGHT is the type of what is on the operator's right, where that is known
already and the impl is the one that takes it: so what the impl takes is that,
before anything that the impl asks of its own parameters says what they are.
A `Vec<u8> == Vec<i64>` is the `impl PartialEq<Vec<U>> for Vec<T>`, whose U is
the i64 that is there; and not the u8 that `T: PartialEq<U>` would have it be,
were it asked first, which nothing would then say is not what is there."
  (let ((bindings (impl-bindings impl)))
    (flet ((written (ty) (if bindings (subst-params ty bindings) ty)))
      (unify (written (timpl-self-type impl)) left)
      (when (and right (timpl-args impl))
        (unify (written (first (timpl-args impl))) right))
      ;; (what the impl asks of its own type parameters may say what they
      ;; are: `&A: PartialOrd<&B>` asks `A: PartialOrd<B>`, and for an i32
      ;; that is one impl, which has B an i32)
      (dolist (bound (timpl-bounds impl))
        (settle-by-impl (bound-trait bound) (written (bound-subject bound))
                        (mapcar #'written (bound-args bound))))
      (values (and (timpl-args impl) (written (first (timpl-args impl))))
              (let ((output (cdr (assoc "Output" (timpl-assoc impl) :test #'string=))))
                (and with-output output (written output)))
              (lambda (ty) (written ty))))))

(defun settle-by-impl (trait subject args &optional (depth 0))
  "What follows for the types from SUBJECT implementing TRAIT<ARGS>, where
that can be seen: if one impl and no other is written for them, then they are
what it is written for, and what that impl asks of its own type parameters is
gone into in turn. `u8: PartialEq<{integer}>` says that the number is a u8;
`Vec<u8>: PartialEq<[{integer}; 2]>` says so too, one impl further in. Where
several impls are written for the types, or none, nothing is settled; and
nothing of a SUBJECT that nothing is known of yet, for which rustc picks no
impl either. => the impl, where it is the one."
  (when (and (< depth 6)
             (let ((subject (prune subject)))
               (not (and (tv-p subject) (eq (tv-kind subject) :any)))))
    (let ((fitting (remove-if-not (lambda (impl) (heading-fits-p impl subject args))
                                  (trait-impls trait))))
      (when (and fitting (null (cdr fitting)))
        (let* ((impl (first fitting))
               (bindings (impl-bindings impl)))
          (flet ((written (ty) (if bindings (subst-params ty bindings) ty)))
            (unify (written (timpl-self-type impl)) subject)
            (when (= (length args) (length (timpl-args impl)))
              (mapc (lambda (theirs mine) (unify (written theirs) mine)) (timpl-args impl) args))
            (dolist (bound (timpl-bounds impl))
              (settle-by-impl (bound-trait bound) (written (bound-subject bound))
                              (mapcar #'written (bound-args bound)) (1+ depth))))
          impl)))))

(defun library-operator (op l r)
  "How the operator OP that the library has between an L and an R, both with
their references taken off, is carried out, where that is not the backend's
to write as it does for numbers: (values :op what) or (values :library-op
function), for the node of the operator to say."
  (cond ((wrapper-inner l) (values :library-op (list :wrapped op)))
        ((and (eq op :add) (eq (prune l) :string)) (values :op :concat))
        ((and (set-type-p l) (set-operator op)) (values :op (set-operator op)))
        (t (let ((function (nth-value 1 (time-operator op l r))))
             (and function (values :library-op function))))))

(defun operand-number (ty)
  "TY as an operand: without its references, and of a `NonZero<u8>`, the u8."
  (let ((ty (peel ty)))
    (or (prune (number-inner ty)) ty)))

(defun note-operator (node op left right &optional assign)
  "Note at NODE, the operator OP between a value of the type LEFT and one of
the type RIGHT as they are (RIGHT is NIL for an operator of one value), how
it is carried out: by a method of the program's, => its FSIG; by what the
library has for its own types (LIBRARY-OPERATOR), or as the backend writes
it for numbers, => true. NIL where nothing here carries it out."
  (let* ((l (operand-number left))
         (r (and right (operand-number right)))
         (numbers (and (primitive-operand-p l) (or (null right) (primitive-operand-p r))))
         (method (and (not numbers)
                      (if right
                          (operator-method op left :r right :assign assign)
                          (operator-method op left)))))
    (cond (method (setf (info node :op-method) method))
          ((and (null right) (wrapper-inner l)) (setf (info node :library-op) (list :wrapped op)))
          ((null right) numbers)
          ;; (`cow + "text"`: the one operator there is with a Cow on its left)
          ((and (eq op :add) (cow-inner (prune left))) (setf (info node :cow) t))
          (t (multiple-value-bind (key what) (library-operator op l r)
               (if key
                   (progn (setf (info node key) what) t)
                   numbers))))))

(defun operator-said (op &optional assign)
  "OP as it is written: `+`, and with ASSIGN `+=`."
  (format nil "~A~:[~;=~]"
          (case op (:neg "-") (:not "!") (t (getf *op-names* op)))
          assign))

(defun missing-impl-notes (trait args ty)
  "What rustc notes where an operator asked for an impl of TRAIT<ARGS> for
the type TY and there is none: that an impl might be missing, of the type
that is the reason (UNMET-LEAF), where that is a struct or an enum of the
program's. `&bare == &other` has it that a Bare might implement PartialEq."
  (multiple-value-bind (of leaf with) (unmet-leaf ty trait args)
    (let ((of (prune of)))
      (and (eq (type-head of) :adt)
           (not (library-package-p (symbol-package (second of))))
           (list (list (format nil "an implementation of `~A` might be missing for `~A`"
                               (trait-said leaf with of) (type-said of))))))))

(defun say-operator-unmet (node op left &optional right assign (at (node-loc node)))
  "Say what rustc says where the operator OP, at NODE, cannot be applied to a
value of the type LEFT with one of the type RIGHT after it (RIGHT is NIL for
an operator of one value; with ASSIGN the operator is `+=` and its kind).
The types are as they are, references and all: `&a + &b` asks for an impl
for `&A`. Where the type on the left has the operator, and not with what is
on the right, that is E0277 in the words of the operator's trait. Where it
has not got the operator at all it is E0369, E0368 for one that assigns and
E0600 for one of one value. AT is the place, where that is not the
operator's own: of what `assert_eq!` compares it is the macro's."
  (let* ((trait (operator-trait op assign))
         (said (operator-said op assign))
         (args (and right (list right)))
         (fitting (operator-impls trait left)))
    (cond ((and right (consp fitting))
           (say-unmet at left trait args))
          ((null right)
           (say-kept
            (loc-error (node-loc node)
                       (format nil "cannot apply unary operator `~A` to type `~A`"
                               said (type-said left))
                       :code "E0600"
                       :label (format nil "cannot apply unary operator `~A`" said)
                       :notes (if (and (eq op :neg) (int-type-p (prune left)))
                                  (list (list "unsigned values cannot be negated"))
                                  (missing-impl-notes trait nil left)))))
          (assign
           (say-kept
            (loc-error (expr-start node)
                       (format nil "binary assignment operation `~A` cannot be applied to type `~A`"
                               said (type-said left))
                       :code "E0368"
                       :label (format nil "cannot use `~A` on type `~A`" said (type-said left))
                       :notes (or (missing-impl-notes trait args left)
                                  (let ((inner (peeled (prune left))))
                                    (and (ref-type-p (prune left))
                                         (not (eq (implements inner trait args) :no))
                                         (list (list (format nil "`~A` can be used on `~A` if you ~
                                                                  dereference the left-hand side"
                                                             said (type-said inner))))))))))
          (t
           ;; (of a comparison rustc says that the operator cannot be applied,
           ;; and of the others what their trait says)
           (let ((words (and (not (comparison-p op))
                             (first (trait-words trait "message" left args))))
                 (text (and (eq op :add)
                            (equal (prune left) (str-ref))
                            (equal (prune right) (str-ref)))))
             (say-kept
              (loc-error at
                         (if words
                             (fill-words words left trait args)
                             (format nil "binary operation `~A` cannot be applied to type `~A`"
                                     said (type-said left)))
                         :code "E0369"
                         :label (and text "`+` cannot be used to concatenate two `&str` strings")
                         :notes (if text
                                    (list (list (format nil "string concatenation requires an ~
                                                             owned `String` on the left")))
                                    (missing-impl-notes trait args left)))))))))

(defun require-operator (node op left &optional right assign (at (node-loc node)))
  "Once the types are settled: say so if the table has no impl of OP's trait
for a value of the type LEFT with one of the type RIGHT after it. What is not
known is let through. True if something was said. AT: see SAY-OPERATOR-UNMET."
  (when (eq (implements left (operator-trait op assign) (and right (list right))) :no)
    (say-operator-unmet node op left right assign at)
    t))

(defun comparison-method (op l r)
  "The `eq` of your `impl PartialEq<R> for L`, or the `partial_cmp` of your
`impl PartialOrd<R> for L`, whichever OP needs, if there is one. L is a struct
or an enum of the program's; or a type of the library's that the program wrote
the impl for, with a type of its own for R: `impl PartialEq<Feet> for u32`.
\(Of a type that is not known yet, and of a type parameter, there is none to
name here: the table says which impl it is first.)

Where the impl writes again the method that OP itself is, the `ne` of `!=` or
the `lt` of `<`, which the trait provides, that is the method, and the second
value is true: it answers for OP as it is, as rustc has it."
  (let ((l (prune l)))
    (unless (or (tv-p l) (member (type-head l) '(:param :proj)))
      (let* ((equality (member op '(:eq :ne)))
             (trait (std-trait (if equality "PartialEq" "PartialOrd")))
             (impl (find-if (lambda (impl)
                              (and (could-unify (timpl-self-type impl) l)
                                   (could-unify (first (timpl-args impl)) r)
                                   ;; (one for every T that is something is
                                   ;; none for an R that is not that)
                                   (not (eq (impl-verdict (or (timpl-template impl) impl)
                                                          l (list r) nil nil)
                                            :no))))
                            ;; (of a type of the library's, only what the
                            ;; program wrote for it: the library's own impls
                            ;; have no method to name)
                            (if (member (type-head l) '(:adt :dyn))
                                (impls-of trait l)
                                (program-impls-of trait l)))))
        (when impl
          (unify (timpl-self-type impl) l)
          (unify (first (timpl-args impl)) r)
          (let* ((own (case op (:ne "ne") (:lt "lt") (:le "le") (:gt "gt") (:ge "ge")))
                 (written (and own
                               (not (member own (timpl-defaults impl) :test #'string=))
                               (gethash own (timpl-methods impl)))))
            (if written
                (values written t)
                ;; (one value: what GETHASH says beside is not the answer here)
                (values (gethash (if equality "eq" "partial_cmp") (timpl-methods impl))))))))))

;;; ------------------------------------------------------------------
;;; Becoming a trait object

(defun upcast-p (actual target)
  "Is the object type ACTUAL one of a trait that has those of the object type
TARGET above it, with what TARGET gives them? What was not known of either is
then what the other says."
  (loop for sym in (second target)
        for (args . assoc) in (object-arguments target)
        always (let ((impl (find-if (lambda (impl)
                                      (and (eq (timpl-trait impl) (get sym 'trait))
                                           (impl-with-p impl args)))
                                    (object-impls actual))))
                 (and impl
                      (every #'unify (timpl-args impl) args)
                      (loop for (name . ty) in assoc
                            always (unify (cdr (assoc name (timpl-assoc impl) :test #'string=))
                                          ty))))))

(defun require-implements (node ty trait &key args assoc given at then)
  "A value of type TY is about to pass as a `dyn TRAIT`, or as an `impl
TRAIT`: TY has to implement TRAIT, with the type arguments ARGS and the
associated types ASSOC. Where TY is not pinned down yet -- the 1
of Box::new(1) -- it is settled the way rustc would settle it. Where TY does
not implement it, that is said as rustc says it (SAY-UNMET): at AT, or else
where the expression NODE begins; but of what is GIVEN to a function for an
`impl TRAIT`, inside NODE as far as that is written out, as of any bound that
a function has. THEN is what is noted last."
  (let* ((candidates (remove-if-not (lambda (impl) (impl-with-p impl args))
                                    (trait-impls-for trait ty)))
         (one (and candidates (null (cdr candidates)))))
    (cond (one
           (let ((impl (first candidates)))
             (unify (timpl-self-type impl) ty)
             (mapc #'unify (timpl-args impl) args)
             ;; (and what the impl asks says more of the type: that an
             ;; `iter::empty()` is of a `&String`; or of what the trait is given:
             ;; that by an `impl<T, S: Gives<T>> Lends<T> for S` a Well is a
             ;; `dyn Lends<u8>`)
             (when (or (type-vars-in ty) (cl:some #'type-vars-in args))
               (settle-what-it-asks impl node (cond (at) (given node) (t (expr-start node))) nil))))
          (t (default-literal-types ty)))
    (let ((place (cond (at) (given node) (t (expr-start node)))))
      (labels ((theirs (name)
                 ;; (or a trait above it declares it, as Iterator does the
                 ;; Item of a `dyn Steps<Item = u8>`)
                 (let ((of (find-if (lambda (trait)
                                      (member name (trait-assoc-types trait) :test #'string=))
                                    (trait-closure (list (trait-sym trait))))))
                   (if (member of (list nil trait))
                       (associated-type ty name trait args)
                       (associated-type ty name of))))
               (verify ()
                 (cond ((eq (implements ty trait args) :no)
                        (say-unmet place ty trait args :then then))
                       (assoc
                        (loop for (name . wanted) in assoc
                              for theirs = (theirs name)
                              do (when (and theirs (not (unify theirs wanted)))
                                   (say-mismatch place ty trait args name wanted)))))))
        ;; (the 3 of `Box::new(ready(3))`, which is to give a u8, is one)
        (when (and one (type-vars-in ty))
          (loop for (name . wanted) in assoc
                for theirs = (theirs name)
                do (when (and theirs (could-unify theirs wanted)) (unify theirs wanted))))
        (if (or (type-vars-in ty) (cl:some #'type-vars-in args)) (defer (verify)) (verify))))))

(defun type-within-p (part whole)
  "Is the type PART, the very one, WHOLE or somewhere in it?"
  (let ((whole (prune whole)))
    (or (eq part whole)
        (and (consp whole)
             (member (car whole) '(:ref :ptr :box :vec :slice :array :option :result :tuple :adt :std))
             (find-if (lambda (inner)
                        (and (or (consp inner) (tv-p inner)) (type-within-p part inner)))
                      (cdr whole))
             t))))

(defun box-as-object-p (box target)
  "Is it the BOX itself that is to be an object of the type TARGET, and not
what is in it? It is where it has the traits by an impl for the box, or for
its own way of being one: `impl Shape for Box<Cube>`, `Deref`, `Any`. And it is
where what is in it is an object that is none of the type TARGET: a `Box<dyn
Gauge>` that is made a `Box<dyn Shown>`, for an `impl<G: Gauge> Shown for G`."
  (and (eq (car target) :dyn)
       (every (lambda (sym given)
                (let ((trait (get sym 'trait)) (args (car given)) (assoc (remove :unsaid (cdr given) :key #'cdr)))
                  (flet ((has (ty)
                           (implements ty trait (mapcar (lambda (arg) (of-itself arg ty)) args) assoc)))
                    (and (eq (has box) :yes)
                         (or (eq trait (std-trait "Any"))
                             (let ((inner (prune (second box))))
                               (if (eq (type-head inner) :dyn)
                                   (not (or (member sym (second inner)) (upcast-p inner target)))
                                   (eq (has inner) :no)))
                             (and (not (trait-std trait))
                                  (cl:some (lambda (impl)
                                             (and (eq (type-head (prune (timpl-self-type impl))) :box)
                                                  (could-unify (timpl-self-type impl) box)))
                                           (impls-of trait box))))))))
              (second target) (object-arguments target))))

(defun fit-lent-iterator (node ty item)
  "NODE, of type TY, stands where an iterator over ITEM is wanted, or something
to go through. If TY is a `&mut` to an iterator, it is one: what it refers to
is gone on with, and is there afterwards, as far as it was left. True if so."
  (let ((ty (prune ty)))
    (when (and (ref-type-p ty) (second ty))
      (let ((inner (prune (third ty))))
        ;; (`&mut &mut I`, or a `&mut Box<dyn Iterator>`: the last of them is it)
        (loop while (or (eq (type-head inner) :box) (and (ref-type-p inner) (second inner)))
              do (setf inner (prune (if (ref-type-p inner) (third inner) (second inner)))))
        (let ((impl (iterator-impl inner)) (promised (promised-item inner)))
          (multiple-value-bind (kind held) (and (not impl) (range-kind inner))
            (flet ((fits (given coerce)
                     (must-unify node item given)
                     (setf (info node :coerce) coerce)
                     t))
              (cond ((eq (type-head inner) :iter)
                     (fits (second inner) (and (locative-ref-p ty) (list :deref ty))))
                    (impl (fits (item-given impl node) (list :iter impl)))
                    (promised (fits promised nil))
                    ((and kind (stepped-type-p held))
                     (note-range-struct inner)
                     (fits held (list :range-iter inner)))))))))))

(defun unsize-coercion (node actual target &optional cast)
  "TARGET is a trait object type, or `impl Iterator<Item = T>`; ACTUAL the
type of the expression NODE. True if NODE fits as it is or after a change of
representation, which is then noted for GEN. NIL leaves it to unification.
CAST is (from . to), the two types that the expression is and is to be where
those are a reference or a box: rustc names them where ACTUAL does not
implement the trait."
  (let ((actual (prune actual)) (target (prune target)))
    ;; (a box is what is in it when it runs, and an object of the one is an
    ;; object of the other: but for a trait that the box has of its own)
    (loop while (and (eq (type-head actual) :box) (not (box-as-object-p actual target)))
          do (setf actual (prune (second actual))))
    (ecase (car target)
      (:iter
       (let ((impl (iterator-impl actual)))
         (multiple-value-bind (kind item) (and (not impl) (range-kind actual))
           (cond ((eq (type-head actual) :iter) ; one in a box, which is that one
                  (must-unify node (second target) (second actual))
                  t)
                 (impl
                  (must-unify node (second target) (item-given impl node))
                  (setf (info node :coerce) (list :iter impl))
                  t)
                 ((and kind (stepped-type-p item)) ; a `Range<T>` that is a value of its own
                  (must-unify node (second target) item)
                  (note-range-struct actual)
                  (setf (info node :coerce) (list :range-iter actual))
                  t)
                 ((fit-lent-iterator node actual (second target)))))))
      (:dyn
       (cond ((and (tv-p actual) (eq (tv-kind actual) :any))
              ;; no value is a `dyn Trait` by itself: this is the `e` of a
              ;; `Box::new(e)` where a `Box<dyn Error>` is wanted, or of a
              ;; `said(e)` where that takes an `impl Display`, and which type e
              ;; has is still to be found out
              (when (or cast (eq (prune (ty-of node)) actual))
                ;; (noted now, so that whoever passes the value on does not
                ;; coerce it a second time: see CHECK-EXPR)
                (setf (info node :coerce) (list :later))
                (before-defaults (final)
                  (let ((actual (prune actual)))
                    (cond ((not (and (tv-p actual) (eq (tv-kind actual) :any)))
                           (setf (info node :coerce) nil)
                           (or (unsize-coercion node actual target cast)
                               (must-unify node target actual))
                           t)
                          (final
                           (setf (info node :coerce) nil)
                           (must-unify node target actual)
                           t))))
                t))
             ((eq (type-head actual) :dyn)
              ;; (a Box<dyn Trait> is that trait object, where one is wanted)
              (cond ((and (equal (second actual) (second target)) (unify actual target)) t)
                    ((and (not (equal (second actual) (second target)))
                          (upcast-p actual target))
                     ;; &dyn Polite as &dyn Greeter: the same object
                     (setf (info node :coerce) (list :upcast))
                     t)
                    (t (type-mismatch node target actual))))
             (t
              (let* ((io (io-object-type-p target))
                     (impl (third target))
                     ;; `-> impl Shape`: said where the function says so
                     (returned (and impl *fn-ret-at* *fn-ret* (type-within-p target *fn-ret*)
                                    *fn-ret-at*))
                     (then (and cast (not impl)
                                (let ((*as-rustc-names* t))
                                  (list (format nil "required for the cast from `~A` to `~A`"
                                                (type-said (car cast)) (type-said (cdr cast))))))))
                (when io (settle-bytes actual)) ; Box::new(Vec::new()) as a Box<dyn Write>
                (loop for sym in (second target)
                      for (args . assoc) in (object-arguments target)
                      do (require-implements node actual (get sym 'trait)
                                             :args (mapcar (lambda (arg) (of-itself arg actual)) args)
                                             :assoc (remove :unsaid assoc :key #'cdr)
                                             :given (and impl (not returned)) :at returned :then then))
                (note-made-object node actual target)
                ;; a `dyn Read` is the reader itself: see builtins-io.lisp. And a
                ;; `dyn Hasher` the hasher: see builtins-hash.lisp
                (setf (info node :coerce)
                      (cond (io (list :io actual))
                            ((hasher-object-type-p target) (list :upcast))
                            (t (list :dyn actual)))))
              t))))))

;;; ------------------------------------------------------------------
;;; Calls that name the trait: Shape::area(&c), Default::default(),
;;; <Lorry as Vehicle>::parked("LRY 1")

(defun names-self-p (syn)
  "Does SYN, the syntax of a type or of several, name `Self`?"
  (cond ((atom syn) nil)
        ((and (eq (car syn) :t-path) (consp (cdr syn)) (consp (second syn))
              (equal (first (second syn)) "Self"))
         t)
        (t (or (names-self-p (car syn)) (names-self-p (cdr syn))))))

(defvar *checked-receiver* nil
  "(node . type) for the receiver of a method call that was checked before
the call was known to be one: it is not checked again.")

(defun turbofish-of-the-path (node name)
  "The types that `::<..>` gives the function NAME, the last thing in the path
that the call NODE is of: `Iterator::sum::<u32>(..)`."
  (let ((callee (and (eq (car node) :call) (second node))))
    (case (car callee)
      (:path (and (equal (car (last (second callee))) name) (third callee)))
      (:qpath (and (equal (fourth callee) name) (fifth callee))))))

(defun method-the-long-way (node recv name args expected &optional recv-type at)
  "NODE is `Trait::name(recv, args...)`, of a trait of the standard library,
where what is called is a method that the library's types have: it is checked,
and compiled, as `recv.name(args...)`. RECV-TYPE is the type of RECV if it has
been checked already. AT is where rustc says what the method asks of a type
that has not got it, where that is not where NODE is: of a function of a
trait, where what it is called on begins."
  (let ((rewrite (stand-for (list :method-call recv name (turbofish-of-the-path node name) args)
                            node)))
    (setf (gethash rewrite *locs*) (node-loc node)
          (info node :call) :rewrite
          (info node :rewrite) rewrite)
    (when at (setf (gethash (cddr rewrite) *locs*) at)) ; (see NAME-LOC)
    (let ((*checked-receiver* (and recv-type (cons recv recv-type))))
      (check-expr rewrite expected))))

;;; A method that is named by the path of its type: `Peg::clone(&peg)`,
;;; `HashMap::insert(&mut stock, key, n)`. Where the type has no function of
;;; that name of its own, the name is a method that the library gives it, or
;;; that a trait does, and the call is checked and compiled as the method call
;;; `peg.clone()`. Two things are not as they are after a dot. What the
;;; method is called on is given as it is, and nothing is borrowed for it: a
;;; `Peg::clone(peg)` is of the wrong type. And what is not there is said of
;;; the type, as of a function that it has not got.

(defvar *named-by-path* nil
  "(method-call owner-type callee), while a method that is called by the path
of its type is checked as the method call that it is: METHOD-CALL is that
call, OWNER-TYPE the type that the path names and CALLEE the path.")

(defun named-by-path (node)
  "What *NAMED-BY-PATH* has, if NODE is the method call that it is about."
  (and *named-by-path* (eq node (first *named-by-path*)) *named-by-path*))

(defun leads-to (given owner-type)
  "The type that GIVEN, the type of what a method of OWNER-TYPE is called on,
leads to by the derefs of a method call, and that OWNER-TYPE may be: NIL if
there is none, and what is given is of another type."
  (let ((chain (deref-chain given)))
    (or (find-if (lambda (step) (could-unify step owner-type)) chain)
        (let ((view (method-deref (car (last chain)))))
          (and view (could-unify view owner-type) view)))))

(defparameter *clone-family* '(("clone" . 1) ("to_owned" . 1) ("clone_from" . 2))
  "The methods that are Clone's by the path of any type, as rustc takes them,
each with how many arguments it takes: of a type that is not Clone, such a
path is said to want the trait, and not to name a function that is missing.")

(defun declared-self-kind (owner-type name)
  "How the method NAME takes what it is called on, as the trait says that
gives OWNER-TYPE the method (METHOD-GIVERS): :ref, :mut or :value. NIL where
no trait that is known with its methods gives the type one of that name."
  (loop for (trait . kind) in (method-givers name)
        when (eq (implements owner-type trait) :yes)
          return kind))

(defun no-function-by-path-error (node callee owner-type name)
  "The error that rustc reports of NODE, which names the function NAME by
the path CALLEE of OWNER-TYPE, where that is a type of the program's and has
no such function: its functions are all in sight. NIL where it may have one,
and where the error cannot be worded here (NO-METHOD-ERROR)."
  (and (or (own-type-p owner-type)
           ;; (a type parameter where it is written, of which the bounds say
           ;; all that there is)
           (and *as-written* (parameter-type-p owner-type)))
       (surely-no-method-p (list owner-type) name)
       (let ((*named-by-path* (list node owner-type callee)))
         (no-method-error node owner-type name (list owner-type)))))

(defun no-function-by-path (node callee owner-type name args)
  "Say what NO-FUNCTION-BY-PATH-ERROR has to say of the call NODE, if
anything. => the type of the call then, which is anybody's guess; else NIL."
  (let ((e (no-function-by-path-error node callee owner-type name)))
    (when e
      ;; (after a mistake in a name it may be no mistake of the program's:
      ;; what a trait that was not found would have given)
      (if (name-at-fault-p)
          (unless *dropped* (setf *dropped* e))
          (say-kept e))
      (dolist (arg args) (check-expr arg))
      (unknown-after-fault))))

(defun method-by-path (node callee owner-type name args expected)
  "NODE is `Type::name(recv, args...)`, a call of the path CALLEE, where
OWNER-TYPE, the type, has no function NAME of its own: `recv.name(args...)`,
but for what the comment above says."
  ;; rustc takes a `clone` to be Clone's whatever the type is, and says of a
  ;; type that is not Clone that it has not the trait: where the type is named
  (when (and (assoc name *clone-family* :test #'string=)
             (own-type-p owner-type)
             (eq (implements owner-type (std-trait "Clone")) :no))
    (say-unmet (or (and (eq (car callee) :path) (segment-loc (second callee) 0))
                   (expr-start node))
               owner-type (std-trait "Clone") nil)
    (let ((nothing (unknown-after-fault)))
      (dolist (arg args) (check-expr arg))
      (return-from method-by-path nothing)))
  (let ((nothing (no-function-by-path node callee owner-type name args)))
    (when nothing (return-from method-by-path nothing)))
  (let* ((recv (first args))
         (rewrite (stand-for (list :method-call recv name nil (rest args)) node))
         (*named-by-path* (list rewrite owner-type callee)))
    ;; (what the method asks of a type that has not got it, rustc says where
    ;; the path begins)
    (setf (gethash rewrite *locs*) (expr-start node)
          (info node :call) :rewrite
          (info node :rewrite) rewrite)
    (let* ((ty (check-expr rewrite expected))
           (given (prune (ty-of recv)))
           (unknown (or (eq given :never)
                        (let ((inner (peel given)))
                          (and (tv-p inner) (eq (tv-kind inner) :any)))))
           (step (and (not unknown) (leads-to given owner-type)))
           ;; how the method takes what it is called on: as the trait says
           ;; that gives it; or, of a type of the program's, whose methods
           ;; are all in sight, as the method that was found does
           (own (and (own-type-p owner-type) (info rewrite :callee)))
           (kind (or (declared-self-kind owner-type name)
                     (and own (info rewrite :self-kind))))
           (wanted (case kind
                     (:ref (list :ref nil owner-type))
                     (:mut (list :ref t owner-type))
                     (t owner-type))))
      (cond (unknown)
            ((null step) (say-operand-mismatch recv wanted given))
            (t (unify step owner-type)
               (when (case kind
                       (:ref (not (ref-type-p given)))
                       (:mut (not (and (ref-type-p given) (second given))))
                       (:value (and own (fsig-p own) (ref-type-p given))))
                 (say-operand-mismatch recv wanted given))))
      ty)))

(defun awaited-call-p (node)
  "Is NODE the call of `IntoFuture::into_future` that an `.await` begins with?"
  (let ((callee (second node)))
    (and (eq (car node) :call) (eq (car callee) :path)
         (equal (second callee) *into-future*))))

(defun check-trait-call (node trait name args expected &optional given targs)
  "NODE calls the function NAME of TRAIT by the trait's own name, with ARGS:
`Shape::area(&c)`. GIVEN: the type arguments that the path gives the trait,
`Convert::<String>::convert(&c)`, which say which impl is meant where the
type has several of the trait. TARGS: those that it gives the function."
  (let ((tm (or (gethash name (trait-methods trait))
                (cond
                  ((trait-std trait)
                   (rust-error node "cannot find function `~A` in trait `~A`" name (trait-name trait)))
                  ;; a name that the program's trait has not got: rustc takes
                  ;; the path to be of a type by then, and the trait is none
                  (t (error (loc-error (expr-start node) "expected a type, found a trait"
                                       :code "E0782"))))))
        (x (and expected (prune expected)))
        ;; (what a bound said, where this was written for any type)
        (given (or given (decided-arguments node)))
        (what (format nil "function `~A::~A`" (trait-name trait) name)))
    (flet ((call (sig place)
             ;; (PLACE: where rustc says what a `where` of the method's own
             ;; asks of the type, and the type has not)
             (require-provided sig place)
             (setf (info node :call) :fn (info node :fsig) sig)
             (fsig-ret sig))
           (taken (candidate self)
             ;; CANDIDATE is the one that is meant, of a value of the type SELF
             (unify (timpl-self-type (car candidate)) self)
             (when (parameter-type-p self)
               (decide node trait 0 nil (timpl-args (car candidate))))
             (when (eq (type-head (prune self)) :dyn)
               (note-object-call node (cdr candidate) (car candidate) name))
             (cdr candidate))
           (unsatisfied (where ty more)
             ;; TY does not implement the trait, which rustc says at WHERE: the
             ;; expression that is of the type, or a place. The call is of
             ;; nothing then, and what it gives is anybody's guess; MORE is
             ;; what else it was given.
             (let ((given (and (consp where) (keywordp (car where)))))
               (unless (eq (implements ty trait) :no)
                 (if (tv-p (prune ty))
                     (rust-error (if given where node) "type annotations needed")
                     (rust-error (if given where node) "the trait bound `~A: ~A` is not satisfied"
                                 (type-string ty) (trait-name trait))))
               (say-unmet where ty trait nil)
               (let ((nothing (unknown-after-fault)))
                 (dolist (arg more) (check-expr arg))
                 (return-from check-trait-call nothing)))))
      (cond
        ((tmethod-self-kind tm)
         ;; Self is the type of the first argument
         (unless args
           (rust-error node "`~A::~A` takes the value to call it on as its first argument"
                       (trait-name trait) name))
         (let* ((recv (first args))
                (recv-type (let ((ty (check-expr recv)))
                             ;; what nothing has given a type yet, the `x` of
                             ;; `|x| Holder::item(x)` that a path kept as a
                             ;; value is: it is the reference that the method
                             ;; takes, to whichever type turns out to be meant
                             (when (and (member (tmethod-self-kind tm) '(:ref :mut))
                                        (let ((now (prune ty)))
                                          (and (tv-p now) (eq (tv-kind now) :any))))
                               (unify ty (list :ref (eq (tmethod-self-kind tm) :mut) (fresh))))
                             ty))
                ;; `Tally::tally(&grid)`: the `&Grid` is Self, where the trait
                ;; is implemented for that and the method takes `self`; and
                ;; where it takes `&self`, what the reference is to is, which
                ;; may be a reference itself
                (as-it-is (let ((ty (prune recv-type)))
                            (cond ((pointed-self trait tm ty))
                                  ((and (ref-type-p ty) (not (eq (tmethod-self-kind tm) :value)))
                                   (prune (third ty)))
                                  (t ty))))
                ;; (and a Box, where the trait is implemented for a Box)
                (self (if (and (consp as-it-is)
                               (trait-function-candidates as-it-is name trait))
                          as-it-is
                          (peel recv-type)))
                (library (library-trait-fn trait name))
                (sig (let ((candidates
                              ;; (what a trait of the library's gives is found
                              ;; for whatever the type turns out to be)
                              (and (not (and library (tv-p (prune self))))
                                   (candidates-with
                                    (trait-function-candidates self name trait) given))))
                        (cond ((null candidates) nil)
                              ;; `PartialEq::eq(bytes, other)` where the program
                              ;; has an `impl PartialEq<Text> for [u8]`: the
                              ;; library has its own, and what is given says which
                              ((and library (not (adt-of self)) (library-gives-p self trait name))
                               (let ((chosen
                                       (and (find-if (lambda (candidate)
                                                       (impl-with-p (car candidate) given))
                                                     candidates)
                                            (choose-candidate node (rest args) candidates what
                                                              :params #'fsig-params :expected x
                                                              :optional t))))
                                 (and chosen (taken chosen self))))
                              ((cdr candidates)
                               ;; several types have it, and what it is called
                               ;; on has no type yet, the `x` of `|x| Tally::tally(&x)`:
                               ;; what follows says which is meant
                               (when (and (let ((now (prune self)))
                                            (and (tv-p now) (eq (tv-kind now) :any)))
                                          (cdr (if (and x (not (tv-p x)))
                                                   (remove-if-not
                                                    (lambda (candidate)
                                                      (could-unify (fsig-ret (cdr candidate)) x))
                                                    candidates)
                                                   candidates)))
                                 (let ((sig (trait-signature-for trait tm self given)))
                                   (coerce-to recv recv-type (first (fsig-all-params sig)))
                                   (return-from check-trait-call
                                     (check-call-of-some-type node trait name (rest args) sig
                                                              given what))))
                               (let ((chosen (choose-candidate node (rest args) candidates what
                                                               :params #'fsig-params :expected x)))
                                 (taken chosen self)))
                              (t (taken (first candidates) self))))))
           (unless sig
             ;; Clone::clone(&n), Read::read(&mut file, &mut bytes)
             (when library
               (return-from check-trait-call
                 (check-library-trait-call node (library-trait-use node nil name targs
                                                                   :trait trait :args given)
                                           args expected recv-type)))
             ;; Iterator::next(&mut it): the library's types do it
             (when (trait-std trait)
               (return-from check-trait-call
                 (trait-method-the-long-way
                  node trait name (tmethod-self-kind tm)
                  (names-self-p (getf (cdr (tmethod-item tm)) :params))
                  args (made-by-the-path trait given expected) recv-type)))
             (when (eq (type-head self) :dyn) (refuse-generic-method node self name nil))
             ;; (of an `.await`, rustc says it at the word)
             (unsatisfied (if (awaited-call-p node) (node-loc node) recv) self (rest args)))
           (coerce-to recv recv-type (first (fsig-all-params sig)))
           (check-args node (rest args) (fsig-params sig) what (fsig-conv sig))
           (call sig (expr-start recv))))
        ((and (eq trait (std-trait "Default")) (null args))
         ;; Default::default(): whatever is wanted here, which may not be known yet
         (let ((ty (or x (fresh))))
           (defer (case (implements ty trait)
                    (:yes)
                    ;; (said where the path begins, of the type that is the reason)
                    (:no (say-unmet (expr-start node) ty trait nil))
                    (t (rust-error node "type annotations needed: cannot tell what `Default::default()` should make here"))))
           (setf (info node :call) :fn
                 (info node :fsig) (default-signature ty))
           ty))
        ((and (eq trait (std-trait "From")) (string= name "from") (= (length args) 1))
         ;; From::from(x): x made into what is wanted here, which may only
         ;; become known later
         (let ((sig (from-function node (or x (fresh)) (node-loc node))))
           (check-args node args (fsig-params sig) what (fsig-conv sig))
           (setf (info node :call) :fn (info node :fsig) sig)
           (fsig-ret sig)))
        ((and (eq trait (std-trait "TryFrom")) (string= name "try_from") (= (length args) 1))
         ;; TryFrom::try_from(x): x tried as what is wanted
         (let ((sig (try-from-function node (if (eq (type-head x) :result) (second x) (fresh))
                                       (node-loc node))))
           (check-args node args (fsig-params sig) what (fsig-conv sig))
           (setf (info node :call) :fn (info node :fsig) sig)
           (fsig-ret sig)))
        ((library-trait-fn trait name)
         ;; FromStr::from_str(text), FromIterator::from_iter(items): what is wanted, of
         ;; the text or the items
         (check-library-trait-call node (library-trait-use node nil name targs
                                                           :trait trait :args given)
                                   args expected))
        (t
         ;; no receiver to go by: Self is what the type that is wanted says it is
         (let* ((self (fresh))
                (sig (trait-signature-for trait tm self given)))
           (when (and x (could-unify (fsig-ret sig) x))
             (unify (fsig-ret sig) x))
           (if (tv-p (prune self))
               (check-call-of-some-type node trait name args sig given what)
               (let ((candidates (candidates-with (trait-function-candidates self name trait) given)))
                 (unless candidates (unsatisfied (expr-start node) self args))
                 (let ((chosen (choose-candidate node args candidates what :expected x)))
                   (taken chosen self)
                   (call (cdr chosen) (expr-start node)))))))))))

(defun trait-signature-for (trait tm self args)
  "The signature of TM, a function of TRAIT<ARGS>, for the type SELF, which may
not be known yet: nor may what the trait associates with it, what ARGS leaves
out, or what the type parameters are that the function has of its own."
  (let ((*self-type* self)
        (*type-env* (append (loop for name in (trait-assoc-types trait)
                                  collect (cons (format nil "Self::~A" name) (fresh)))
                            (trait-env trait (or args
                                                 (mapcar (lambda (name) (declare (ignore name)) (fresh))
                                                         (trait-param-names trait)))))))
    (with-trait-scope (trait)
      (let ((sig (make-signature (tmethod-item tm)
                                 (format nil "~A::~A" (trait-name trait) (tmethod-name tm))
                                 nil :self-type self :generic t))
            (own (nth-value 1 (generic-scope (tmethod-item tm)))))
        (if own (subst-sig sig (fresh-bindings own)) sig)))))

(defun check-call-of-some-type (node trait name args sig given what)
  "NODE calls the function NAME of TRAIT<GIVEN> by the trait's own name, with
ARGS, and which type it is the function of is still to be found out, from what
is done with what it gives: `let mark = Parse::parse(text)?;`. Or it is a
method, and ARGS what it is given besides the value that it is called on, whose
type is not known yet. SIG is its signature for that type. Gives the type of
the call."
  (let ((self (fsig-self-type sig)) (site *call-site*))
    (check-args node args (fsig-params sig) what (fsig-conv sig))
    (setf (info node :call) :fn
          (info node :fsig) sig)
    (flet ((choose (final)
             (let* ((*call-site* site)
                    (candidates (candidates-with (trait-function-candidates self name trait) given))
                    (fitting (remove-if-not
                              (lambda (candidate)
                                (and (every #'could-unify (fsig-params (cdr candidate)) (fsig-params sig))
                                     (could-unify (fsig-ret (cdr candidate)) (fsig-ret sig))))
                              candidates)))
               (cond ((null candidates) (say-unmet (expr-start node) self trait nil) t)
                     ((and (cdr fitting) (not final)) nil)
                     (t (destructuring-bind (impl . chosen) (or (first fitting) (first candidates))
                          (unify (timpl-self-type impl) self)
                          (mapc (lambda (theirs ours) (must-unify node ours theirs))
                                (fsig-params chosen) (fsig-params sig))
                          (must-unify node (fsig-ret sig) (fsig-ret chosen))
                          (when (parameter-type-p self)
                            (decide node trait 0 nil (timpl-args impl)))
                          (when (eq (type-head (prune self)) :dyn)
                            (note-object-call node chosen impl name))
                          (require-provided chosen (expr-start node))
                          (setf (info node :fsig) chosen)
                          t))))))
      (before-defaults (final)
        (when final (default-literal-types self))
        (cond ((not (tv-p (prune self))) (choose final))
              ((and final (fsig-self-kind sig))
               (rust-error node "type annotations needed: `~A::~A(..)` does not say whose ~
                                 implementation it means; write `<Type as ~:*~:*~A>::~A(..)`"
                           (trait-name trait) name))
              (final
               (coded-error (expr-start node) "E0790"
                            "cannot call associated function on trait without specifying the ~
                             corresponding `impl` type")
               t))))
    (fsig-ret sig)))

(defun made-by-the-path (trait given expected)
  "What a call of TRAIT's method, by a path that gives the trait the types
GIVEN, is to give: `Into::<u32>::into(n)` and `<u8 as Into<u32>>::into(n)` say
what is made of n, and those of TryInto what is tried. Else EXPECTED, which is
what the call stands where it is wanted."
  (cond ((null given) expected)
        ((eq trait (std-trait "Into")) (first given))
        ((eq trait (std-trait "TryInto"))
         (let ((made (list :result (first given) (fresh))))
           ;; (and how that may fail is known where the two are the same)
           (when (and expected (could-unify made expected)) (unify made expected))
           made))
        (t expected)))

(defun written-trait-arguments (trait trait-syn self)
  "What TRAIT-SYN, in `<T as Trait<..>>::name`, gives TRAIT, where the type is SELF."
  (let ((*self-type* self))
    (mapcar #'resolve (arguments-for (remove :t-binding (third trait-syn) :key #'car)
                                     (and trait (trait-const-types trait))))))

(defun qualified-candidates (ty-syn trait-syn name)
  "For <Type as Trait>::name: the (impl . fsig) pairs it may mean, the type,
and the trait."
  (let* ((self (resolve (resolve-type ty-syn)))
         (trait (and trait-syn (trait-named trait-syn)))
         (given (and trait-syn (written-trait-arguments trait trait-syn self)))
         (candidates (trait-functions-by-path (first *call-site*) self name trait)))
    (values (and candidates
                 (find-if (lambda (candidate) (impl-with-p (car candidate) given)) candidates)
                 (candidates-with candidates given))
            self trait given)))

(defun primitive-name (ty)
  "The word of the language that names the type TY, where one does: `f64`, `u8`, `char`."
  (let ((ty (prune ty)))
    (and (or (int-type-p ty) (float-type-p ty) (member ty '(:bool :char)))
         (string-downcase (symbol-name ty)))))

(defun own-member-p (ty name)
  "Does an impl of its own give the type TY a function or a constant NAME,
one of the program's or one of the library's? What a type has of its own comes
before what a trait gives it."
  (let* ((ty (prune ty))
         (adt (inherent-holder ty)))
    (and (or (and adt (or (inherent-candidates adt name) (gethash name (adt-consts adt))))
             (library-method-arity ty name))
         t)))

(defun method-of-its-own (ty name node targs)
  "The function NAME that the type TY has whatever its traits are: one of an
inherent impl, or one that the library declares for the type."
  (or (inherent-method ty name node targs)
      (library-method ty name node targs)))

(defun unbracketed (ty-syn trait-syn name targs where)
  "`<Type>::name` is `Type::name`: the path that says so, as the parser would
have made it, for the node WHERE. NIL where there is no such path: where a
trait is named, and of a type that is not written as a path, as `<[u8; 4]>`
and `<&str>` are not."
  (when (and (null trait-syn) (eq (car ty-syn) :t-path))
    (let* ((written (second ty-syn))
           (segs (append written (list name)))
           (path (list :path segs targs (third ty-syn))))
      (loop for n from 0 below (length written)
            for loc = (segment-loc written n)
            do (when loc (setf (gethash (nthcdr n segs) *locs*) loc)))
      (when (eq (car where) :qpath)     ; (where the name is: see NAME-LOC)
        (let ((loc (name-loc where)))
          (when loc (setf (gethash (last segs) *locs*) loc))))
      (setf (gethash path *locs*) (node-loc where))
      path)))

(defun open-path-p (node)
  "Is the :QPATH NODE the long way to write a path that starts with a type
parameter or with `Self`: `<T>::of`, `<Self::Unit>::TEN`? It is that path
from here on."
  (destructuring-bind (ty-syn trait-syn name &optional targs) (cdr node)
    (let ((path (and (eq (car ty-syn) :t-path)
                     (open-subject-p (first (second ty-syn)))
                     (unbracketed ty-syn trait-syn name targs node))))
      (when path
        (setf (car node) (car path)
              (cdr node) (cdr path))
        t))))

(defun check-qualified-call (node callee args &optional expected)
  (destructuring-bind (ty-syn trait-syn name &optional targs) (cdr callee)
    (multiple-value-bind (candidates self trait)
        (let ((*call-site* (cons node (mapcar #'resolve-type-argument targs))))
          (qualified-candidates ty-syn trait-syn name))
      (flet ((as-a-path ()
               ;; <Grid>::new(3), <Vec<u8>>::new(): Grid::new(3), Vec::<u8>::new()
               (let ((path (unbracketed ty-syn trait-syn name targs callee)))
                 (when path
                   (let ((rewrite (list :call path args)))
                     (setf (gethash rewrite *locs*) (node-loc node)
                           (info node :call) :rewrite
                           (info node :rewrite) rewrite)
                     (return-from check-qualified-call (check-expr rewrite nil expected)))))))
        ;; a function of the type's own comes before one that a trait gives it
        (when (own-member-p self name)
          (as-a-path)
          ;; <[u8]>::len(&bytes), <dyn Shape>::unit(): of a type that no path
          ;; names, and which the library declares it for or an impl of its own
          (let ((method (and (null trait-syn)
                             (method-of-its-own self name node
                                                (mapcar #'resolve-type-argument targs)))))
            (when method
              (check-args node args (fsig-all-params method)
                          (format nil "function `~A`" (fsig-name method))
                          (fsig-all-conv method))
              (settle-use method)
              (setf (info node :call) :fn (info node :fsig) method)
              (return-from check-qualified-call (fsig-ret method)))))
        (unless candidates
          ;; <f64>::max(a, b), as a macro writes it of a type it was given: f64::max(a, b)
          (let ((primitive (and (null trait) (primitive-name self))))
            (when primitive
              (let* ((own (and (eq (car ty-syn) :t-path) (null (rest (second ty-syn)))
                               (null (third ty-syn)) (first (second ty-syn))))
                     ;; (`<T>::from(0)` is still said of T, which is more than the type
                     ;; that it stands for this time: see TRUST-LITERAL-SOURCE)
                     (path (list (if (open-type-name-p own) own primitive) name))
                     (rewrite (list :call (list :path path targs) args)))
                ;; (the type is named where it was written, for what is said of it there)
                (setf (gethash path *locs*) (node-loc ty-syn)
                      (gethash rewrite *locs*) (node-loc node)
                      (info node :call) :rewrite
                      (info node :rewrite) rewrite)
                (return-from check-qualified-call (check-expr rewrite expected)))))
          ;; <Rc<Cell<u8>>>::default(), <(u8, String) as Default>::default();
          ;; and <Pair as Default>::default(), of a struct that derives it
          (when (and (string= name "default") (null args)
                     (if trait
                         (eq trait (std-trait "Default"))
                         (not (eq (type-head (prune self)) :adt))))
            (return-from check-qualified-call
              (check-library-default node self (and trait (node-loc ty-syn)))))
          ;; <u64 as From<u32>>::from(n), <u8 as TryFrom<i64>>::try_from(n): what
          ;; the conversions make of n, which is of the type that the trait is
          ;; written with; and <[u8; 4]>::try_from(slice), <S as Held>::Row::from(n),
          ;; of a type of the library's that no path names
          (when (and args (null (rest args))
                     (or (and (eq trait (std-trait "From")) (string= name "from"))
                         (and (eq trait (std-trait "TryFrom")) (string= name "try_from"))
                         (and (null trait) (not (eq (car ty-syn) :t-path)) (not (own-type-p self))
                              (member name '("from" "try_from") :test #'string=))))
            (let ((sig (if (string= name "from")
                           (from-function node self (node-loc ty-syn))
                           (try-from-function node self (node-loc ty-syn))))
                  (given (written-trait-arguments trait trait-syn self)))
              (when given (unify (first (fsig-params sig)) (first given)))
              (check-args node args (fsig-params sig)
                          (format nil "function `~A`" (fsig-name sig))
                          (fsig-conv sig))
              (setf (info node :call) :fn (info node :fsig) sig)
              (return-from check-qualified-call (fsig-ret sig))))
          ;; and whatever else the type is asked for by name
          (as-a-path)
          (when trait
            (let ((given (written-trait-arguments trait trait-syn self)))
              (cond
                ;; a name that the program's trait has not got
                ((and (not (trait-std trait)) (not (gethash name (trait-methods trait))))
                 (error (loc-error (name-loc callee)
                                   (format nil "cannot find method or associated constant `~A` in trait `~A`"
                                           name (trait-name trait))
                                   :code "E0576")))
                ;; a type that does not implement the trait: said where the
                ;; type is written. The call is of nothing then.
                ((eq (implements self trait given) :no)
                 (say-unmet (node-loc ty-syn) self trait given)
                 (let ((nothing (unknown-after-fault)))
                   (dolist (arg args) (check-expr arg))
                   (return-from check-qualified-call nothing)))
                ;; <Peg as ToString>::to_string(&peg), <Peg as Clone>::clone(&peg):
                ;; a method that the library gives every type which has the trait
                ((library-trait-fn trait name)
                 (return-from check-qualified-call
                   (check-library-trait-call
                    node (library-trait-use node self name (mapcar #'resolve-type-argument targs)
                                            :trait trait :args given)
                    args expected)))
                ((and (trait-std trait) args
                      (find trait (method-givers name) :key #'car))
                 (return-from check-qualified-call
                   (method-by-path node callee self name args
                                   (made-by-the-path trait given expected)))))))
          ;; <[u8]>::to_owned(&bytes): of a type that no path names
          (let ((sig (and (null trait)
                          (library-trait-use node self name (mapcar #'resolve-type-argument targs)))))
            (when sig
              (return-from check-qualified-call
                (check-library-trait-call node sig args expected))))
          ;; <[u8]>::len(&bytes), <&str>::len(&word): a method, of such a type
          (when (and (null trait) args (not (own-type-p self)))
            (return-from check-qualified-call
              (method-by-path node callee self name args expected)))
          (rust-error node "cannot find function `~A` in `<~A~@[ as ~A~]>`"
                      name (type-string self) (and trait (trait-name trait))))
        (let ((chosen (choose-candidate node args candidates
                                        (format nil "function `~A`" (fsig-name (cdr (first candidates))))
                                        :expected expected)))
          (unify (timpl-self-type (car chosen)) self)
          (when (eq (type-head (prune self)) :dyn)
            (note-object-call node (cdr chosen) (car chosen) name))
          (settle-use (cdr chosen))
          (require-provided (cdr chosen) (path-type-loc callee) args)
          (setf (info node :call) :fn (info node :fsig) (cdr chosen))
          (fsig-ret (cdr chosen)))))))

(defcheck (:qpath ty-syn trait-syn name &optional targs)
  (if (open-path-p node)
      (funcall (get :path 'checker) node expected)
      (check-qualified-value node expected)))

(defun check-qualified-value (node expected)
  "The type of NODE, a :QPATH that is not being called: an associated
constant, or a function that is handed over."
  (setf (info node :rewrite) nil)       ; (what an earlier check of it made of it)
  (destructuring-bind (ty-syn trait-syn name &optional targs) (cdr node)
    (multiple-value-bind (candidates self trait given)
        (let ((*call-site* (cons node (mapcar #'resolve-type-argument targs))))
          (qualified-candidates ty-syn trait-syn name))
      (flet ((as-a-path ()
               ;; <Grid>::UNIT, <Lamp>::Off, <Option<u8>>::None: Grid::UNIT, Lamp::Off,
               ;; Option::<u8>::None. The type of it, or NIL where there is no such path.
               (let ((path (unbracketed ty-syn trait-syn name targs node)))
                 (when path
                   (let ((ty (check-expr path nil expected)))
                     (setf (info node :rewrite) path
                           (info node :kind) (info path :kind)
                           (info node :fsig) (info path :fsig)
                           (info node :gvar) (info path :gvar))
                     ty)))))
        ;; what the type has of its own comes before what a trait gives it
        (or (and (own-member-p self name)
                 (or (as-a-path)
                     ;; `.map(<[u8]>::len)`: of a type that no path names
                     (let ((method (and (null trait-syn)
                                        (method-of-its-own self name node
                                                           (mapcar #'resolve-type-argument targs)))))
                       (when method
                         (setf (info node :kind) :fn (info node :fsig) method)
                         (fn-value-type method)))
                     ;; <dyn Shape>::SIDES
                     (let ((const (and (null trait-syn) (inherent-const self name))))
                       (when const
                         (check-member-privacy const node name)
                         (setf (info node :kind) :global (info node :gvar) const)
                         (gvar-type const)))))
            ;; (`<T as Made<u8>>::NAME`: of the trait with that argument)
            (let ((const (trait-const self name node trait given)))
              (cond (const
                     (setf (info node :kind) :global (info node :gvar) const)
                     (gvar-type const))
                    ((and candidates (null (cdr candidates)))
                     (require-provided (cdr (first candidates)) (path-type-loc node))
                     (setf (info node :kind) :fn (info node :fsig) (cdr (first candidates)))
                     (fn-value-type (cdr (first candidates))))
                    ;; `.map(<u8 as ToString>::to_string)`
                    ((let ((sig (library-trait-use node self name (mapcar #'resolve-type-argument targs)
                                                   :trait trait :args given)))
                       (when sig
                         (setf (info node :kind) :fn (info node :fsig) sig)
                         (fn-value-type sig))))
                    (t
                     ;; <f64>::INFINITY, as a macro writes it of a type it was given: f64::INFINITY
                     (multiple-value-bind (const-type const-value)
                         (let ((primitive (and (null trait) (primitive-name self))))
                           (and primitive (library-constant (list primitive name))))
                       (cond (const-type
                              (setf (info node :kind) :literal (info node :value) const-value)
                              const-type)
                             ;; and whatever else the type is asked for by name
                             ((as-a-path))
                             (t (rust-error node "cannot find `~A` in `<~A~@[ as ~A~]>`"
                                            name (type-string self)
                                            (and trait (trait-name trait))))))))))))))

;;; ------------------------------------------------------------------
;;; Checking

(defun check-work (work)
  (dolist (entry work)
    (destructuring-bind (impl kind &rest data) entry
      (let ((*type-env* (work-env impl kind data))
            (*trait-implemented* (timpl-trait impl))
            (*from-template* (or *from-template* (and (timpl-template impl) t))))
        (ecase kind
          (:fn
           (destructuring-bind (member sig tm) data
             (let ((*default-self*
                     (and (member (tmethod-name tm) (timpl-defaults impl) :test #'string=)
                          (list* (resolve (timpl-self-type impl)) (timpl-trait impl) impl))))
               (if *default-self*
                   ;; (the trait wrote it: a name in it means what it means
                   ;; where the trait is declared, and not where the impl is)
                   (with-trait-scope ((timpl-trait impl)) (check-fn member sig))
                   (check-fn member sig)))))
          ;; (one whose value was refused where it is written is not gone
          ;; over again for this impl)
          (:const (unless (refused-as-written-p (second data))
                    (if (default-constant-p impl (first data))
                        ;; (the trait wrote its value, as above)
                        (with-trait-scope ((timpl-trait impl))
                          (check-global (first data) (timpl-self-type impl)))
                        (check-global (first data) (timpl-self-type impl))))))))))

(defun default-constant-p (impl gvar)
  "Is GVAR, a constant of IMPL, one that its trait gives a value and the impl
does not?"
  (loop for name being the hash-keys of (timpl-consts impl) using (hash-value its)
        when (eq its gvar)
          return (and (member name (timpl-defaults impl) :test #'string=) t)))

(defun inherited-default-p (impl sig tm)
  "Is SIG, IMPL's version of the trait method TM, simply the trait's default,
which a struct gets from the generic function's method for any receiver?"
  (and (tmethod-default tm)
       (not (tmethod-default-asks-self tm))
       (eq (fsig-sym sig) (tmethod-sym tm))
       (member (tmethod-name tm) (timpl-defaults impl) :test #'string=)
       t))

(defun made-of-p (type part)
  "Is there, in the type TYPE, a struct or an enum with the type PART for one
of its arguments, or for a part of one?"
  (labels ((within (type)
             (let ((type (prune type)))
               (or (equal type part)
                   (and (consp type) (cl:some #'within (remove-if #'atom (rest type)))))))
           (walk (type)
             (let ((type (prune type)))
               (and (consp type)
                    (or (and (eq (car type) :adt) (cl:some #'within (cddr type)))
                        (cl:some #'walk (remove-if #'atom (rest type))))))))
    (walk type)))

(defvar *any-self* nil
  "While a default method is tried for any receiver (CHECK-TRAIT): a list of
the `dyn Trait` that its `Self` is, to which T is added where the method calls
a function that is made for its type arguments, and one of those has Self in
it. `type_name::<Self>()` is not the same for two types.")

(defun note-self-asked (types)
  "TYPES are the type arguments of a function that is called: see *ANY-SELF*."
  (labels ((within (type)
             (let ((type (prune type)))
               (or (equal type (first *any-self*))
                   (and (consp type) (cl:some #'within (remove-if #'atom (rest type))))))))
    (when (and *any-self* (cl:some #'within types))
      (setf (rest *any-self*) (list t)))))

(defun check-trait (item)
  "Try each default method with `Self = dyn Trait`. One that checks is
compiled for any receiver at all: what a Lisp class that joins the trait
inherits. One that does not (it says Self::new(), say) only exists per impl;
and so does one that makes a `Pairs<Self>` of it, which is another Lisp struct
for each `Self`. One that asks what `Self` is, `type_name::<Self>()`, answers
for the trait where a Lisp class inherits it, and each impl has its own."
  (let ((trait (info item :trait)))
    (when (gf-trait-p trait)
      (dolist (tm (trait-methods-in-order trait))
        (when (and (tmethod-sym tm) (getf (cdr (tmethod-item tm)) :body))
          (let ((made (default-for-any-self tm (tmethod-sym tm) (trait-object-type trait) nil
                                            (format nil "~A::~A" (trait-name trait) (tmethod-name tm)))))
            (when made
              (setf (tmethod-default tm) (cons (first made) (second made))
                    (tmethod-default-asks-self tm) (third made)))))))
    (check-work (info item :work))))
