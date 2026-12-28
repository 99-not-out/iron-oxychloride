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
;;;; are declared below, in Rust. Their impls are plain functions as well:
;;;; V2.ADD.ADD, CITY.DISPLAY.FMT. The compiler calls them where it sees the
;;;; types; the runtime's own equality, ordering, cloning and formatting find
;;;; them in a registry (see rt-format.lisp).

(in-package :clrust.compiler)

;;; (*STD-CRATE*, where the standard library's traits are declared, is defined
;;; in types.lisp: the type checker asks about it before this file is loaded.)

;;; ------------------------------------------------------------------
;;; Finding traits

(defun std-trait (name) (gethash name (crate-traits *std-crate*)))

(defun find-trait (name)
  "The trait that NAME means here: one of the crate's own, or else the
standard library's of that name."
  (or (own-trait name) (std-trait name)))

(defmacro with-trait-scope ((trait) &body body)
  "Run BODY where a name means what it means where TRAIT is declared. In a
trait of the standard library, `Result` is the standard library's, whatever
the crate being compiled calls `Result`; and in a trait of a module, a name
is what it is in that module."
  (let ((tr (gensym "TRAIT")))
    `(let* ((,tr ,trait)
            (*crate* (if (trait-std ,tr) *std-crate* *crate*))
            (*module* (getf (cdr (trait-item ,tr)) :module))
            (*block-uses* (getf (cdr (trait-item ,tr)) :frames)))
       ,@body)))

(defun trait-named (syn)
  "The trait that the path SYN names: `Shape`, `fmt::Display`, `Mul<f64>`.
A path that begins `std::` means the standard library's, whatever the crate
has given the same name to."
  (unless (eq (car syn) :t-path)
    (rust-error syn "expected the name of a trait here"))
  (let* ((segs (second syn))
         (name (car (last segs))))
    (or (own-trait-at segs)
        (std-trait name)
        (no-such-trait syn segs))))

(defun all-traits ()
  "Every trait in sight, the crate's own first."
  (let ((traits '()))
    (maphash (lambda (name trait) (declare (ignore name)) (push trait traits))
             (crate-traits *std-crate*))
    (unless (eq *crate* *std-crate*)
      (maphash (lambda (name trait) (declare (ignore name)) (push trait traits))
               (crate-traits *crate*)))
    traits))

(defun marker-bound-p (syn)
  (and (eq (car syn) :t-path)
       (member (car (last (second syn))) *marker-traits* :test #'string=)))

(defun gf-trait-p (trait)
  "Do the methods of TRAIT become generic functions? Those of your own traits
do, unless the trait takes type parameters."
  (and (not (trait-std trait)) (null (trait-params trait))))

(defun struct-type-p (ty)
  (let ((adt (adt-of ty))) (and adt (eq (adt-kind adt) :struct))))

(defun trait-object-type (trait) (list :dyn (list (trait-sym trait)) nil))

(defun trait-closure (trait-syms)
  "The traits named by TRAIT-SYMS, and all their supertraits."
  (let ((seen '()))
    (labels ((visit (trait)
               (unless (member trait seen)
                 (push trait seen)
                 (dolist (super (trait-supers trait))
                   (unless (marker-bound-p super)
                     (visit (trait-named super)))))))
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
      (carry-node-notes node (cons (copy-ast (car node)) (copy-ast (cdr node))))
      node))

;;; ------------------------------------------------------------------
;;; Declaring a trait

(defun signature-syntax (fn-item)
  (let ((plist (cdr fn-item)))
    (list (getf plist :self) (mapcar #'second (getf plist :params)) (getf plist :ret))))

(defun generic-method-p (item)
  "Does the fn ITEM have type parameters that stand for types still to be
chosen, rather than for closures or for iterators of known items? Such a
method of a trait is never called through a trait object: there is a Lisp
function for each set of types it is used with, as for any generic function."
  (let ((generics (getf (cdr item) :generics))
        (where (getf (cdr item) :where)))
    (flet ((bounds-on (name)
             (append (second (assoc name generics :test #'string=))
                     (loop for (subject syns) in where
                           when (simple-path-p subject name) append syns))))
      (loop for (name) in generics
            thereis (let ((bounds (bounds-on name)))
                      (or (not (standing-bound-p bounds))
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
         (trait (make-trait :name name :sym sym :params (getf plist :params)
                            :supers (getf plist :supers) :item item
                            :std (eq *crate* *std-crate*))))
    ;; an earlier compilation made this the name of a struct or an enum
    (let ((adt (gethash key (crate-types *crate*))))
      (when adt
        (rust-warn item "`~A` was ~:[an enum~;a struct~], and is now a trait; what was compiled ~
                         with the ~:*~:[enum~;struct~] keeps using it until it is compiled again"
                   name (eq (adt-kind adt) :struct))
        (unset-table (crate-types *crate*) key)))
    (let ((previous (get sym 'trait)))
      (push (lambda () (setf (get sym 'trait) previous)) *undo-log*))
    (setf (get sym 'trait) trait
          (info item :trait) trait
          (info item :old) old)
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
                                (unless (equal (compile-error-code e) "E0405") (error e))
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
           (setf (gethash mname (trait-methods trait))
                 (make-tmethod
                  :name mname :item member :self-kind (getf (cdr member) :self)
                  :sym (and (gf-trait-p trait) (getf (cdr member) :self)
                            (not (generic-method-p member))
                            (lisp-symbol (format nil "~A.~A"
                                                 ;; (after the trait: as it is called,
                                                 ;; where it moved aside for another)
                                                 (if (moved-aside-p (trait-sym trait))
                                                     (symbol-name (trait-sym trait))
                                                     (lisp-name name))
                                                 (lisp-name mname))
                                         :function (format nil "~A::~A" name mname) member)))))
          (:const (setf (gethash mname (trait-consts trait)) member))
          (:assoc-type (push mname (trait-assoc-types trait))))))
    (setf (trait-assoc-types trait) (nreverse (trait-assoc-types trait)))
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

(defun trait-arguments (trait syn self-type)
  "The type arguments of TRAIT in `impl Trait<A> for Self`, defaults filled
in. Returns (values arguments how-many-were-written)."
  (let* ((given (remove :t-binding (third syn) :key #'car))
         (params (trait-params trait))
         (*self-type* self-type)
         (env '()) (args '()))
    (when (> (length given) (length params))
      (rust-error syn "trait `~A` takes ~D type argument~:P, but ~D ~:*~[were~;was~:;were~] given"
                  (trait-name trait) (length params) (length given)))
    (loop for (name default) in params
          for i from 0
          do (let ((ty (cond ((nth i given)
                              (resolve (resolve-type (nth i given))))
                             (default
                              (let ((*type-env* env)) (resolve (resolve-type default))))
                             (t (rust-error syn "missing the type argument `~A` of trait `~A`"
                                            name (trait-name trait))))))
               (push ty args)
               (push (cons name ty) env)))
    (values (nreverse args) (length given))))

(defun assoc-env (assoc)
  (mapcar (lambda (entry) (cons (format nil "Self::~A" (car entry)) (cdr entry))) assoc))

(defun impl-env (impl &optional own)
  "The type names that `impl Trait<Args> for Type` brings into scope: the
trait's parameters, its associated types, and those of its supertraits'
impls (IndexMut speaks of Self::Output, which is Index's). That is for what
the trait wrote, a default method. OWN: for what the impl block says itself,
where the names of the trait's parameters mean nothing: the `T` of
`impl<T> From<Vec<T>> for Stack<T>` is the impl's own, and the `T` of
`impl From<u32> for T` is a type of the program's, and neither is the `T`
of `From<T>`."
  (let* ((trait (timpl-trait impl))
         (self-type (timpl-self-type impl))
         (theirs (mapcar #'cons (trait-param-names trait) (timpl-args impl)))
         (rest (append (assoc-env (timpl-assoc impl))
                       (timpl-env impl))) ; impl<T> ...: what T is
         (supers '()))
    (dolist (super (trait-supers trait))
      (unless (marker-bound-p super)
        (let* ((super-trait (trait-named super))
               ;; (`trait IndexMut<Idx>: Index<Idx>`: the trait's own words)
               (given (let ((*type-env* (append theirs rest)) (*self-type* self-type))
                        (mapcar (lambda (arg) (resolve (resolve-type arg)))
                                (remove :t-binding (third super) :key #'car))))
               (super-impl (find-if (lambda (candidate)
                                      (and (could-unify (timpl-self-type candidate) self-type)
                                           (every #'could-unify given (timpl-args candidate))))
                                    (impls-of super-trait self-type))))
          (when super-impl
            (setf supers (append supers (assoc-env (timpl-assoc super-impl))))))))
    (if own
        (append rest supers)
        (append theirs rest supers))))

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

(defun associated-type (self-type name trait)
  "The type that SELF-TYPE's implementation of TRAIT (of any trait, when
TRAIT is NIL) gives the associated type NAME."
  (let ((self-type (prune self-type)))
    (or (builtin-associated-type self-type name trait)
        (dolist (candidate (if trait (list trait) (all-traits)))
          (when (member name (trait-assoc-types candidate) :test #'string=)
            (dolist (impl (impls-of candidate self-type))
              (when (could-unify (timpl-self-type impl) self-type)
                (let ((entry (assoc name (timpl-assoc impl) :test #'string=)))
                  (when entry
                    (when (timpl-use impl) (unify (timpl-self-type impl) self-type))
                    (return-from associated-type (cdr entry))))))))
        (owned-type self-type name trait))))

(defun owned-type (self-type name trait)
  "What `ToOwned` has for its `Owned` of SELF-TYPE, if that is what NAME and
TRAIT ask: a String of a str, a Vec of a slice, and of whatever else the type
itself, which is Clone if it is ToOwned at all. (No impl block says so, and
none of the program's can say otherwise: that is looked for first.)"
  (when (and (string= name "Owned")
             (or (null trait) (eq trait (std-trait "ToOwned"))))
    (let ((self-type (prune self-type)))
      (cond ((eq self-type :str) :string)
            ((eq (type-head self-type) :slice) (list :vec (second self-type)))
            ((tv-p self-type) nil)
            (t self-type)))))

(defun builtin-associated-type (self-type name trait)
  "The associated types that the built-in types have without an impl block:
the Item of an iterator, the Output of arithmetic on numbers."
  (let ((self-type (prune self-type)))
    (cond ((and (eq (type-head self-type) :iter) (string= name "Item"))
           (second self-type))
          ;; what `IntoIterator` has of a Vec, a reference to one, a map
          ((and trait (eq trait (std-trait "IntoIterator"))
                (member name '("Item" "IntoIter") :test #'string=)
                (let ((item (gone-through-item self-type)))
                  (and item (if (string= name "Item") item (list :iter item))))))
          ((and (string= name "Output")
                (or (null trait)
                    (and (trait-std trait) (getf *operator-traits* (operator-of-trait trait))))
                (or (numeric-type-p self-type) (eq self-type :bool)))
           self-type)
          ((and (string= name "Err") (int-type-p self-type)) :parse-int-error)
          ((and (string= name "Err") (float-type-p self-type)) :parse-float-error))))

(defun operator-of-trait (trait)
  "The operator that the standard TRAIT overloads: :add for Add. NIL if none."
  (loop for (op (name)) on *operator-traits* by #'cddr
        when (string= name (trait-name trait)) return op))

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
           (*type-env* env)
           (*scope-bounds* bounds)
           (self-type (let ((*self-type* nil))
                        (resolve (resolve-type (getf plist :type))))))
      (when (type-vars-in self-type)
        (rust-error item "cannot implement a trait for `~A`: say which types, or make it generic ~
                          with a type parameter, as in `impl<T> ~A for Wrapper<T>`"
                    (type-string self-type) (trait-name trait)))
      (when (and (member (type-head self-type) '(:dyn :fn :iter)) (not template))
        (rust-error item "implementing a trait for `~A` is not supported" (type-string self-type)))
      ;; `impl Add for &Grid`, `impl Named for &str`: an operator's trait or one
      ;; of the program's own, for a reference that is not `&mut`. (What the
      ;; library does with a value -- prints it, compares it -- it does by what
      ;; the value is, and would never come here.) And `impl IntoIterator for
      ;; &Grid`, which is how a `for` loop goes through a `&Grid`.
      (when (and (eq (type-head self-type) :ref) (not template)
                 (or (second self-type)
                     (and (trait-std trait) (not (operator-of-trait trait))
                          (not (and (eq trait (std-trait "IntoIterator"))
                                    (eq (type-head (prune (third self-type))) :adt))))))
        (rust-error item "implementing ~:[a trait~;`~:*~A`~] for `~A` is not supported"
                    (and (not (second self-type)) (trait-name trait)) (type-string self-type)))
      (when (eq trait (std-trait "Hash"))
        (rust-error item "`impl Hash` by hand is not supported: write `#[derive(Hash)]`, which ~
                          hashes every field"))
      (when (eq trait (std-trait "Drop"))
        (let ((adt (adt-of self-type)))
          (when (and adt (cl:some #'variant-keyword (adt-variants adt)))
            (rust-error item "`impl Drop` for an enum with a variant that has no fields is not ~
                              supported: such a variant is a Lisp keyword, which does not know ~
                              what enum it belongs to")))
        (setf (crate-drops *crate*) t)) ; see drops.lisp
      (when (and (eq trait (std-trait "Iterator")) (not (struct-type-p self-type)))
        (rust-error item "`Iterator` can only be implemented for a struct here, not for `~A`"
                    (type-string self-type)))
      ;; rt-io.lisp finds a reader's `read` and a writer's `write` by what the
      ;; object is, and only a struct says that of itself
      (when (and (member trait (list (std-trait "Read") (std-trait "Write")))
                 (not (struct-type-p self-type)))
        (rust-error item "`~A` can only be implemented for a struct here, not for `~A`"
                    (trait-name trait) (type-string self-type)))
      (when (eq trait (std-trait "BufRead"))
        (rust-error item "`BufRead` cannot be implemented here: implement `Read`, and wrap the ~
                          reader in a `BufReader`"))
      (multiple-value-bind (args explicit) (trait-arguments trait trait-syn self-type)
        (let ((impl (make-timpl :trait trait :self-type self-type :args args
                                :explicit-args explicit :item item
                                :params type-params :bounds bounds :env env :crate *crate*
                                :source (source-context) :template template))
              ;; (what the impl says of an associated type is in its own
              ;; words, as in ENV: see IMPL-ENV)
              (*self-type* self-type))
          (dolist (member (getf plist :items))
            (when (eq (car member) :assoc-type)
              (let ((name (getf (cdr member) :name)))
                (unless (member name (trait-assoc-types trait) :test #'string=)
                  (rust-error member "type `~A` is not a member of trait `~A`" name (trait-name trait)))
                (unless (getf (cdr member) :type)
                  (rust-error member "the associated type `~A` needs a definition: `type ~:*~A = ...;`" name))
                (push (cons name (resolve (resolve-type (getf (cdr member) :type))))
                      (timpl-assoc impl)))))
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
    (or (own-package-p package) (eq package (crate-package *std-crate*)))))

(defun symbol-full-name (sym)
  "SYMBOL-KEY-NAME, for a type that is written in full: what the crate itself
declares, in no module, is in CRATE, and what another crate declares so is in
that crate's package. The library's are what they are called."
  (let ((package (symbol-package sym)))
    (cond ((or (null package) (gethash package *module-packages*) (library-symbol-p sym))
           (symbol-key-name sym))
          ((eq package (crate-package *crate*)) (format nil "CRATE.~A" (symbol-name sym)))
          (t (format nil "~A.~A" (package-name package) (symbol-name sym))))))

(defun spell-type (ty full)
  "The type TY as part of a Lisp name: I32, VEC<I32>, TUPLE<I32*BOOL>, &STR,
RC<BATCH>, each part of it by the name that it has (see TYPE-KEY-NAME). With
FULL, nothing is left out that tells it from another type, in any part."
  (let ((ty (prune ty)))
    (cond ((eq ty :unit) "UNIT")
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
                 (:dyn (format nil "DYN<~{~A~^+~}>" (mapcar #'named (second ty))))
                 (:vec (of "VEC" (second ty)))
                 (:option (of "OPTION" (second ty)))
                 (:slice (of "SLICE" (second ty)))
                 (:array (format nil "ARRAY<~A*~D>" (part (second ty)) (third ty)))
                 (:result (of "RESULT" (second ty) (third ty)))
                 (:tuple (apply #'of "TUPLE" (cdr ty)))
                 (:box (of "BOX" (second ty)))
                 (:ref (format nil "&~:[~;MUT.~]~A" (and full (second ty)) (part (third ty))))
                 (t (if (and full (eq (car ty) :std))
                        ;; (as TYPE-STRING writes it, but for its parts)
                        (format nil "~A<~:[~;'_,~]~{~A~^,~}>"
                                (string-upcase (or (cdr (assoc (second ty) *written-with-module*))
                                                   (second (assoc (second ty) *std-generics*))))
                                (guard-inner ty) (mapcar #'part (cddr ty)))
                        (string-upcase (remove #\Space (type-string ty)))))))))))

(defun type-as-named (ty)
  "TY, as what a name is the name of: in full, and without what two types
may differ in and still be one type to what is named after them. (That is how
an `Fn` may be called, and whether a trait object was written `impl Trait`.)"
  (let ((ty (prune ty)))
    (cond ((atom ty) ty)
          ((eq (car ty) :fn)
           (list :fn (mapcar #'type-as-named (second ty)) (type-as-named (third ty))))
          ((eq (car ty) :dyn) (list :dyn (second ty)))
          (t (map-type #'type-as-named ty)))))

(defun type-key-name (ty)
  "A Rust type as part of a Lisp function name: I32, VEC<I32>, TUPLE<I32*BOOL>,
&STR (so that `impl From<&Name>` and `impl From<Name>` get a name each). It is
the name of this type alone, in this crate. A type that would have the name
of another is written in full instead; one of the library, for which that is
no other name, as STD.OPTION<U8>; and with a number after it, should even
that be the name of another type."
  (let ((short (spell-type ty nil)))
    (if (and *crate* (concrete-type-p ty))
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

(defun impl-method-symbol (impl tm where)
  "The Lisp function for IMPL's version of the trait method TM: the trait's
generic function when a struct implements a trait of yours, else a function
of the impl's own."
  (cond ((timpl-params impl) nil)       ; a template: each impl made from it has its own
        ((and (tmethod-sym tm) (struct-type-p (timpl-self-type impl)))
         (tmethod-sym tm))
        (t (lisp-symbol (format nil "~A.~A" (impl-name-prefix impl) (lisp-name (tmethod-name tm)))
                        :function (impl-path impl (tmethod-name tm)) where))))

(defun trait-signature (tm impl)
  "The signature that TM, a method of IMPL's trait, has in IMPL."
  (let ((*type-env* (impl-env impl)))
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
  (unless (and (eq (fsig-self-kind sig) (fsig-self-kind wanted))
               (= (length (fsig-params sig)) (length (fsig-params wanted)))
               (every #'could-unify (fsig-params sig) (fsig-params wanted))
               (could-unify (fsig-ret sig) (fsig-ret wanted)))
    (rust-error member "method `~A` has an incompatible type for the trait~%  the trait says: ~A~%   the impl says: ~A"
                (getf (cdr member) :name) (fsig-string wanted) (fsig-string sig))))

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
         (*type-env* (impl-env impl t)))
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
               (let* ((theirs (let ((*type-env* (impl-env impl))) ; (the trait's words)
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
                 (when (and (ref-type-p self-type) (eq (tmethod-self-kind tm) :mut)
                            (not (timpl-template impl)))
                   (rust-error member "a method that takes `&mut self` in an impl for a reference, ~
                                       `~A`, is not supported: it would change which ~A the ~
                                       reference is to"
                               (type-string self-type) (type-string (third self-type))))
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
                 (setf (gethash name (timpl-methods impl)) entry)))))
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
    (let ((missing '()))
      (dolist (member (getf (cdr (trait-item trait)) :items))
        (let ((name (getf (cdr member) :name)))
          (case (car member)
            (:fn (unless (or (getf (cdr member) :body) (gethash name (timpl-methods impl)))
                   (push name missing)))
            (:const (unless (or (getf (cdr member) :value) (gethash name (timpl-consts impl)))
                      (push name missing))))))
      (when missing
        (rust-error item "not all trait items implemented, missing: ~{`~A`~^, ~}" (nreverse missing))))))

(defun explicit-work (impl item)
  "What there is to compile in the impl block ITEM: a list of
\(impl :fn fn-item fsig tmethod) and (impl :const gvar)."
  (loop for member in (getf (cdr item) :items)
        for name = (getf (cdr member) :name)
        ;; (a method with type parameters of its own is compiled when it is used)
        when (and (eq (car member) :fn) (fsig-p (gethash name (timpl-methods impl))))
          collect (list impl :fn member (gethash name (timpl-methods impl))
                        (gethash name (trait-methods (timpl-trait impl))))
        when (eq (car member) :const)
          collect (list impl :const (gethash name (timpl-consts impl)))))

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
             (let ((tm (gethash name (trait-methods trait)))
                   (copy (copy-ast member)))
               (push name (timpl-defaults impl))
               (multiple-value-bind (env own bounds)
                   (with-trait-scope (trait) (generic-scope copy))
                 (declare (ignore env))
                 (if own
                     ;; made for each set of types it is called with
                     (setf (gethash name (timpl-methods impl))
                           (with-trait-scope (trait)
                             (method-template impl copy name own bounds)))
                     (let* ((sym (impl-method-symbol impl tm member))
                            (sig (with-trait-scope (trait)
                                   (make-signature copy (impl-path impl name) sym
                                                   :self-type (timpl-self-type impl)))))
                       (setf (gethash name (timpl-methods impl)) sig)
                       (push (list impl :fn copy sig tm) work)))))))
          (:const
           (when (and (getf (cdr member) :value) (not (gethash name (timpl-consts impl))))
             (let ((gvar (impl-const impl name (getf (cdr member) :type)
                                     (copy-ast (getf (cdr member) :value)) member)))
               ;; (its value is written in the trait: names mean what they mean there)
               (setf (gvar-home gvar) (with-trait-scope (trait) (constant-home)))
               (setf (gethash name (timpl-consts impl)) gvar)
               (push name (timpl-defaults impl))
               (push (list impl :const gvar) work)))))))
    (nreverse work)))

(defun supertrait-met-p (impl super)
  "Does the type that IMPL is for implement SUPER, a supertrait of IMPL's
trait as the trait wrote it? By an impl, or by being what it is: an i16 can
be added to another, and made from a u8, with no impl block to say so."
  (let ((self-type (timpl-self-type impl)))
    (or (type-implements-p self-type (trait-named super))
        (let ((bound (let ((*self-type* self-type)
                           (*type-env* (impl-env impl)))
                       (bound-from-syntax self-type super))))
          ;; (a bound that says nothing here is taken on trust, as it is
          ;; wherever else it is written)
          (values (or (null bound) (builtin-bound-p (prune self-type) bound))
                  bound)))))

(defun check-supertraits (impl where)
  (let ((trait (timpl-trait impl)) (self-type (timpl-self-type impl)))
    (dolist (super (trait-supers trait))
      (unless (marker-bound-p super)
        (multiple-value-bind (met bound) (supertrait-met-p impl super)
          (unless met
            (rust-error where "the trait bound `~A` is not satisfied: `~A` requires it"
                        (if bound
                            (bound-string bound) ; `i8: From<u8>`
                            (format nil "~A: ~A" (type-string self-type)
                                    (trait-name (trait-named super))))
                        (trait-name trait))))))))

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
  (cond ((timpl-params impl)
         (instantiate-defaults impl)    ; so that it knows of the methods it inherits
         nil)
        (t
         (when item (check-supertraits impl item))
         (append (and item (explicit-work impl item)) (instantiate-defaults impl)))))

;;; ------------------------------------------------------------------
;;; Who implements what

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

(defun trait-const (ty name &optional trait)
  "The associated constant NAME that a trait implementation gives the type TY."
  (dolist (candidate (if trait (list trait) (all-traits)))
    (when (gethash name (trait-consts candidate))
      (dolist (impl (impls-of candidate ty))
        (when (could-unify (timpl-self-type impl) ty)
          (let ((gvar (gethash name (timpl-consts impl))))
            (when gvar (return-from trait-const gvar))))))))

(defun default-literal-types (ty)
  "Settle what is still `{integer}` or `{float}` in TY the way rustc falls back."
  (dolist (v (type-vars-in ty))
    (case (tv-kind v)
      (:int (unify v :i32))
      (:float (unify v :f64)))))

(defun builtin-implements-p (ty trait)
  "Does TY implement the standard TRAIT without an impl block: because it is
a built-in type, or by way of #[derive]?"
  (let ((name (and (trait-std trait) (trait-name trait))))
    (and name
         (string-case name
           ("Display" (displayable-p ty))
           (("Debug" "Clone" "PartialEq" "Eq" "Hash") t)
           ("Copy" (copy-type-p ty))
           (("PartialOrd" "Ord") (orderable-p ty))
           ("Default" (has-default-p ty))
           ("Iterator" (eq (type-head (prune ty)) :iter))
           ("IntoIterator" (and (gone-through-item ty) t))
           ;; (whatever is Clone: and a str and a slice, which are not)
           ("ToOwned" t)
           ("Error" (and (member (prune ty) '(:parse-int-error :parse-float-error :fmt-error
                                             :strip-prefix-error :io-error :utf8-error
                                             :from-utf8-error :try-from-int-error
                                             :try-from-slice-error
                                             :borrow-error :borrow-mut-error :recv-error
                                             :system-time-error
                                             (:adt var-error) (:adt try-recv-error)
                                             (:adt recv-timeout-error))
                                 :test #'equal)
                         t))
           (("Read" "BufRead" "Write") (and (member name (io-traits-of ty) :test #'string=) t))
           (t nil)))))

(defun never-clone-p (ty)
  "Is it certain that the type TY is not Clone? It is, of a struct or an enum
of the program's that does not derive Clone and has no impl of it; of one
that derives it, where that is so of one of its type arguments; of a tuple,
an array, a Vec, an Option, a Result or a Box of such a type, each of which
is Clone when what it is made of is; and of a trait object. NIL of whatever
else: of the rest of the library's types, which BUILTIN-IMPLEMENTS-P takes to
be Clone one and all, and of a type that is not known yet."
  (let ((ty (prune ty))
        (clone (std-trait "Clone")))
    (and (consp ty)
         (case (car ty)
           (:dyn (not (member clone (trait-closure (second ty)))))
           (:adt (let ((adt (find-adt (second ty))))
                   (and adt
                        (not (library-symbol-p (second ty)))
                        (null (trait-impls-for clone ty))
                        (or (not (member "Clone" (adt-derives adt) :test #'string=))
                            (cl:some #'never-clone-p (cddr ty))))))
           ;; (a box may have an impl of the program's: `impl Clone for Box<dyn Shape>`)
           ((:tuple :array :vec :option :result :box)
            (and (null (trait-impls-for clone ty))
                 (cl:some #'never-clone-p (type-parts ty))))
           (t nil)))))

(defun type-implements-p (ty trait)
  (let ((ty (prune ty)))
    (and (or (and (eq (type-head ty) :dyn) (member trait (trait-closure (second ty))))
             (trait-impls-for trait ty)
             (builtin-implements-p ty trait))
         t)))

(defun user-display-p (ty)
  "Is TY printed by an `impl Display` of yours, or a trait object that
promises one?"
  (let ((ty (peel ty)) (display (std-trait "Display")))
    (case (type-head ty)
      (:adt (and (trait-impls-for display ty) t))
      (:dyn (and (member display (trait-closure (second ty))) t)))))

(defun fits-p (actual param)
  "Could an argument of type ACTUAL be passed for a parameter of type PARAM?"
  (or (could-unify actual param)
      (could-unify (peel actual) (peel param))))

(defun fsig-all-conv (sig)
  (and (fsig-conv sig)
       (if (fsig-self-kind sig) (cons nil (fsig-conv sig)) (fsig-conv sig))))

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
                   (if (eq params #'fsig-all-params) (fsig-all-conv sig) (fsig-conv sig))))
     (first candidates))
    (t
     (let* ((types (mapcar #'check-expr args))
            (fitting (remove-if-not
                      (lambda (candidate)
                        (let ((wanted (funcall params (cdr candidate))))
                          (and (= (length wanted) (length types))
                               (every #'fits-p types wanted))))
                      candidates))
            ;; `impl From<&Name>` and `impl From<Name>`: the one that takes
            ;; the argument as it is, before one that takes what it refers to
            (fitting (or (and (cdr fitting)
                              (remove-if-not
                               (lambda (candidate)
                                 (every #'could-unify types (funcall params (cdr candidate))))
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
                                          (every #'fits-p types (funcall params (cdr candidate)))))
                                      fitting))
                        (first fitting))))
       (setf (info node :args-checked) t)
       (cond (chosen
              (coerce-args args (funcall params (cdr chosen)))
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
method made for one impl? Of such a type rustc knows what its bounds say and
nothing else, and the bounds are not kept here: so what a type is known for
certain not to do says nothing there about what the code may ask of it."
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
        (*type-env* (append (mapcar (lambda (name) (cons name name)) (trait-param-names trait))
                            (mapcar (lambda (name)
                                      (let ((path (format nil "Self::~A" name))) (cons path path)))
                                    (trait-assoc-types trait)))))
    (funcall thunk)))

(defun trait-signature-string (trait tm)
  "The signature of the method TM as TRAIT declares it, for people to read:
\"fn Shape::larger(&self, other: &Self) -> bool\"."
  (let ((path (format nil "~A::~A" (trait-name trait) (tmethod-name tm))))
    (handler-case
        (call-with-trait-names
         trait (lambda ()
                 (with-trait-scope (trait)
                   (let ((plain (fsig-string (make-signature (tmethod-item tm) path nil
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

(defun dyn-signature (trait tm)
  "The signature of the method TM of TRAIT when called on a trait object."
  (or (tmethod-dyn-sig tm)
      (setf (tmethod-dyn-sig tm)
            (let ((*type-env* nil))
              (with-trait-scope (trait)
                (make-signature (tmethod-item tm)
                                (format nil "~A::~A" (trait-name trait) (tmethod-name tm))
                                (tmethod-sym tm)
                                :self-type (trait-object-type trait)))))))

(defun dyn-method (ty name)
  "The method NAME of the trait object type TY, from its traits or their supertraits."
  (dolist (trait (trait-closure (second ty)))
    (let ((tm (gethash name (trait-methods trait))))
      (when (and tm (tmethod-sym tm))
        (return (dyn-signature trait tm))))))

(defun trait-method (node ty name &optional expected taking)
  "The method NAME that a trait gives values of type TY: an FSIG, or NIL.
EXPECTED is the type wanted of the call, if that is known. TAKING: only a
method that takes `self` in one of these ways, :VALUE, :REF or :MUT."
  (let ((ty (prune ty)))
    (if (eq (type-head ty) :dyn)
        (or (dyn-method ty name)
            (dolist (trait (trait-closure (second ty)))
              (let ((tm (gethash name (trait-methods trait))))
                (when (and tm (generic-method-p (tmethod-item tm)))
                  (rust-error node "the method `~A` cannot be called on a trait object: it has type ~
                                    parameters of its own, so there is a version of it for each set ~
                                    of types, and nothing in a `dyn ~A` says which type's to call"
                              name (trait-name trait))))))
        (let* ((candidates (remove-if-not (lambda (candidate)
                                            (let ((kind (fsig-self-kind (cdr candidate))))
                                              (and kind (or (null taking) (member kind taking)))))
                                          (trait-function-candidates ty name)))
               (traits (remove-duplicates (mapcar (lambda (c) (timpl-trait (car c))) candidates))))
          (cond
            ((null candidates) nil)
            ((cdr traits)
             (rust-error node "multiple applicable items in scope: `~A` is a method of ~{`~A`~^ and ~}; ~
                               say which you mean with `~A::~A(..)`"
                         name (mapcar #'trait-name traits) (trait-name (first traits)) name))
            ((null (cdr candidates))
             (unify (timpl-self-type (car (first candidates))) ty)
             (cdr (first candidates)))
            ((notevery (lambda (c) (equal (timpl-self-type (car c))
                                          (timpl-self-type (car (first candidates)))))
                       candidates)
             ;; 5.describe() with impls for i32 and for i64: the literal falls back
             (default-literal-types ty)
             (let ((exact (find-if (lambda (c) (could-unify (timpl-self-type (car c)) ty)) candidates)))
               (unify (timpl-self-type (car exact)) ty)
               (cdr exact)))
            (t
             ;; impl Mul<f64> for V2 and impl Mul<V2> for V2: the arguments say which
             (let ((chosen (choose-candidate node (fifth node) candidates
                                             (format nil "`~A`" name) :params #'fsig-params
                                             :expected expected)))
               (unify (timpl-self-type (car chosen)) ty)
               (cdr chosen))))))))

(defun iterator-impl (ty)
  "The `impl Iterator for TY`, if TY is a type of yours that has one."
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt)
         (first (trait-impls-for (std-trait "Iterator") ty)))))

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

(defun iterator-bridge (ty name targs expected)
  "map, filter, sum and the rest, for a type of yours that implements Iterator."
  (let ((impl (iterator-impl ty)))
    (when impl
      (let ((bm (iter-method (list :iter (iterator-item-type impl)) name targs expected)))
        (when bm
          (make-bm (bm-self bm) (bm-params bm) (bm-ret bm)
                   (lambda (recv &rest args)
                     (apply (bm-emit bm) (user-iter-form recv impl) args))))))))

;;; ------------------------------------------------------------------
;;; Conversions: From, Into, TryFrom

;;; `From` between the built-in types of numbers, with bool and char: what Rust has, and
;;; no more. A conversion is there where every value of the one type is a value of the
;;; other on any machine, so that it cannot fail and loses nothing.

(defun int-widens-p (from to)
  "Is every integer of the type FROM one of the type TO, on every machine? An isize and
a usize may be as narrow as 16 bits: so only what fits those is sure to fit them, and
they are sure to fit nothing but themselves."
  (flet ((sure-bits (ty) (if (member ty '(:isize :usize)) 16 (int-bits ty))))
    (cond ((eq from to) t)
          ((member from '(:isize :usize)) nil)
          ((eq (int-signed-p from) (int-signed-p to)) (<= (int-bits from) (sure-bits to)))
          ((int-signed-p to) (< (int-bits from) (sure-bits to)))
          (t nil))))

(defun primitive-conversion (from to)
  "How a value of the built-in type FROM is made a number of the type TO by `From`, as
CONVERSION-FORM knows it: or NIL, where Rust has no such conversion."
  (cond ((eq from to) (list :identity))
        ((int-type-p to)
         (cond ((int-type-p from) (and (int-widens-p from to) (list :identity)))
               ((eq from :bool) (list :bool-int))
               ((eq from :char) (and (member to '(:u32 :u64 :u128)) (list :char-code)))))
        ((float-type-p to)
         ;; (an f32 has every integer of 16 bits, and an f64 every one of 32)
         (cond ((int-type-p from)
                (and (not (member from '(:isize :usize)))
                     (<= (int-bits from) (if (eq to :f32) 16 32))
                     (list :float)))
               ((eq from :f32) (list :float))
               ((eq from :bool) (list :bool-float))))))

(defun from-unsatisfied (loc to from)
  "Say that the type TO is not made From the type FROM, as rustc says it: E0277, at LOC.
It is said with whatever else is wrong with the program, which is gone on with. What is
only being tried fails here instead, with nothing said: the default method of a trait,
tried for any `Self` at all, may be right for each type that implements the trait (see
COMPILES-P, which undoes what a trial settled: *TRAIL* is what it keeps that in)."
  (let ((e (loc-error loc (format nil "the trait bound `~A: From<~A>` is not satisfied"
                                  (type-string to) (type-string from))
                      :code "E0277")))
    (if *trail*
        (error e)
        (keep-move-errors (list e)))))

(defun open-type-name-p (name)
  "Does NAME, where it is written, stand for a type that what is being checked was not
written for alone? A type parameter does; and so does `Self` in a method that a trait
gives, and in an impl for a type parameter, as in `impl<T: From<u8>> Zeroed for T`."
  (and name
       (if (string= name "Self")
           (or (default-self-path-p name)
               (and *self-type* (rassoc (resolve *self-type*) *type-env* :test #'equal) t))
           (and (assoc name *type-env* :test #'string=) t))))

(defun primitive-from (to)
  "u64::from(x), f64::from(x): a number of the built-in type TO, made From a value of
another built-in type. What it is given may be of any type while the types are being
found out. When they have been, Rust either has the conversion or the call is E0277,
which is said where the type is named, as rustc says it.

Its one parameter is (:source TYPE SETTLE): TYPE is that of what it is given, and SETTLE
is called when that has been checked. Where it is a number that nothing has given a type
to, and TO is made From one type only of that kind of number, it is of that type:
`u8::from(7)` is of a u8, and `f32::from(0.5)` of an f32. Where there are several, the
number is left to be what it would have been, an i32 or an f64, and that has to be one
of them.

In `T::from(0)`, where T is a type parameter that stands for TO this time, it is the
bounds on T that say what the number is, as in `T: From<u8>`, and those are not to be
seen from where something generic is checked for one set of types. The number is taken
on trust there, as one of TO's own kind: which is the number that any type the bounds
can have named would give, unless that type is an f32, TO an f64, and the number one
that an f32 does not hold exactly."
  (let* ((source (fresh))
         (site (car *call-site*))
         (path (if (and (consp site) (eq (car site) :call)) (second site) site))
         (written (and (consp path) (eq (car path) :path) (second path)))
         ;; where the type is named: at the start of the path, or within `<u8>::from`
         (loc (or (and (consp path)
                       (case (car path)
                         (:path (segment-loc written 0))
                         (:qpath (node-loc (second path)))))
                  (node-loc site)))
         (open (open-type-name-p (and (rest written) (nth (- (length written) 2) written))))
         (trusted nil)
         (said nil))
    (labels ((unknown-p (ty) (and (tv-p ty) (eq (tv-kind ty) :any)))
             (unsatisfied (from)
               (unless said
                 (setf said t)
                 (from-unsatisfied loc to from)))
             (settle ()
               (let ((from (prune source)))
                 (when (and (tv-p from) (member (tv-kind from) '(:int :float)))
                   (let ((those (remove-if-not (lambda (ty) (primitive-conversion ty to))
                                               (if (eq (tv-kind from) :int) *int-types* '(:f32 :f64)))))
                     (cond ((null those) (unsatisfied from)) ; an integer from 0.5: there is no such
                           ((null (rest those)) (unify from (first those)))))))))
      ;; (as a value, in `.map(u8::from)`, it is given nothing here: what it is applied
      ;; to shows later)
      (before-defaults (final)
        (settle)
        (let ((from (prune source)))
          (cond ((not (tv-p from)) t)
                ((eq (tv-kind from) :any) nil)
                ((not open) t)
                ;; nothing else has said what the number is. An integer of TO's own
                ;; type is one that no bound can have asked more of
                (final (setf trusted t)
                       (when (and (eq (tv-kind from) :int) (int-type-p to)) (unify from to))
                       t)
                (t nil))))
      (defer
        (let ((from (resolve source)))
          (unless (or trusted (unknown-p from) (primitive-conversion from to))
            (unsatisfied from))))
      (make-bm nil (list (list :source source #'settle)) to
               (lambda (x)
                 (conversion-form (or (primitive-conversion (resolve source) to)
                                      (and trusted (float-type-p to) (list :float))
                                      (list :identity))
                                  x to))))))

(defun error-object-p (ty)
  "Is TY `dyn Error`, perhaps with more to it?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (member (std-trait "Error") (trait-closure (second ty)))
         t)))

(defun timpl-first-arg (impl) (first (timpl-args impl)))

(defun find-conversion (from to)
  "How a value of type FROM becomes one of type TO by `From`: a list such as
\(:fn fsig), (:to-string) or (:identity). NIL if it does not, or if TO is
not known yet. Settles what the answer depends on."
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
                               (impls-of trait))))
                 (when fitting
                   (return (values (or (and (cdr fitting)
                                            (find-if (lambda (impl)
                                                       (member (first (timpl-args impl)) '(:i32 :f64)))
                                                     fitting))
                                       (first fitting))
                                   source)))))))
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
        ;; Box<dyn Error> holds any error, or just a message
        ((and (eq (type-head to) :box) (error-object-p (second to))
              (not (could-unify exact to)))
         (cond ((member from '(:str :string)) (list :string-error))
               ((and (not (tv-p from)) (type-implements-p from (std-trait "Error")))
                (list :dyn from))
               (t nil)))
        ((and (eq to :string) (member from '(:str :string))) (list :to-string))
        ;; a VecDeque is made From a Vec or an array, and a Vec From a VecDeque;
        ;; a LinkedList, From an array
        ((and (queue-type-p to)
              (member (type-head from) (if (deque-type-p to) '(:vec :array) '(:array)))
              (unify (third to) (second from)))
         (list (if (eq (type-head from) :vec) :identity :row)))
        ((and (eq (type-head to) :vec) (deque-type-p from) (unify (second to) (third from)))
         (list :identity))
        ;; a Vec is made From an array; From a slice or an array that is
        ;; borrowed, by cloning what that holds; and From text, of its bytes
        ((and (eq (type-head to) :vec) (eq (type-head exact) :array)
              (unify (second to) (second exact)))
         (list :row))
        ((and (eq (type-head to) :vec) (ref-type-p exact)
              (member (type-head from) '(:slice :array))
              (unify (second to) (second from)))
         (list :to-vec))
        ((and (eq (type-head to) :vec)
              (or (eq exact :string) (and (ref-type-p exact) (eq from :str)))
              (unify (second to) :u8))
         (list :bytes))
        ;; a BinaryHeap is made From a Vec or an array, and a Vec From a BinaryHeap
        ((and (heap-type-p to) (member (type-head from) '(:vec :array))
              (unify (third to) (second from)))
         (list :heap))
        ((and (eq (type-head to) :vec) (heap-type-p from) (unify (second to) (third from)))
         (list :identity))
        ;; PathBuf and OsString are made From whatever holds the text of one
        ((and (eq to :io-error) (equal from '(:adt error-kind))) (list :error-kind))
        ((and (eq to :path-buf) (member from *path-likes*)) (list :path-buf))
        ((and (eq to :os-string) (member from *path-likes*)) (list :os-string))
        ((and (eq to :string) (eq from :char)) (list :char-string))
        ((and (int-type-p to) (tv-p from) (eq (tv-kind from) :int) (unify from to))
         (list :identity))
        ;; (a whole number that nothing has given a type to yet, which is an i32 unless
        ;; something does)
        ((and (float-type-p to) (tv-p from) (eq (tv-kind from) :int)) (list :float))
        ((and (or (int-type-p to) (float-type-p to)) (primitive-conversion from to)))
        ((and (eq to :char) (eq from :u8)) (list :code-char))
        ((and (eq (type-head to) :option) (not (eq (type-head from) :option))
              (unify (second to) from))
         (list :some))
        ((if (could-unify exact to) (unify exact to) (unify from to)) (list :identity))
        (t nil)))))

(defun into-method (node recv-type expected)
  "x.into(): the conversion follows from the type the result has to have."
  (let* ((to (or expected (fresh)))
         (conversion nil))
    (flet ((settle ()
             (or conversion
                 (setf conversion
                       (let ((from (peel recv-type)))
                         (and (not (and (tv-p from) (eq (tv-kind from) :any)))
                              (find-conversion recv-type to)))))))
      (unless (settle)
        (before-defaults (final) (settle)) ; a number may be of the type that TO is made From
        (defer
          (unless (settle)
            ;; nothing says what to convert to: every T is Into<T>
            (unless (if (could-unify recv-type to) (unify recv-type to) (unify (peel recv-type) to))
              ;; (said at the `into`, as rustc says it, and the rest is gone on with)
              (from-unsatisfied (name-loc node) to recv-type))
            (setf conversion (list :identity)))))
      (make-bm :value nil to
               (lambda (x) (conversion-form (settle) x (prune to)))))))

(defun from-function (node &optional expected)
  "`From::from` with nothing said about the types, as in `.map_err(From::from)`:
they follow from how it is used. A BM that takes the value to convert."
  (let ((from (fresh)) (to (or expected (fresh))) (conversion nil))
    (flet ((settle ()
             (or conversion
                 (setf conversion
                       (let ((bare (peel from)))
                         (and (not (and (tv-p bare) (eq (tv-kind bare) :any)))
                              (find-conversion from to)))))))
      (before-defaults (final) (settle))
      (defer
        (unless (settle)
          (if (unify from to)           ; every T is From<T>
              (setf conversion (list :identity))
              (rust-error node "the trait bound `~A: From<~A>` is not satisfied"
                          (type-string to) (type-string from)))))
      (make-bm nil (list from) to
               (lambda (x) (conversion-form (settle) x (prune to)))))))

(defun try-into-method (node recv-type expected)
  "x.try_into(): Result<T, <T as TryFrom<X>>::Error>, for the T that is expected."
  (let* ((from (peel recv-type))
         (x (and expected (prune expected)))
         (to (if (eq (type-head x) :result) (second x) (fresh)))
         (failure (if (eq (type-head x) :result) (third x) (fresh)))
         (sig nil))
    (flet ((settle ()
             (or sig
                 (let* ((to (prune to))
                        (impl (and (not (tv-p to))
                                   (find-if (lambda (impl)
                                              (and (could-unify (timpl-self-type impl) to)
                                                   (could-unify (first (timpl-args impl)) from)))
                                            (impls-of (std-trait "TryFrom") to)))))
                   (cond (impl
                          (unify (first (timpl-args impl)) from)
                          (setf sig (note-chosen (gethash "try_from" (timpl-methods impl))))
                          (must-unify node failure (third (fsig-ret sig)))
                          sig)
                         ;; from one integer type to another: the number fits, or it does not
                         ((and (int-type-p to) (integral-type-p from))
                          (must-unify node failure :try-from-int-error)
                          (setf sig to))
                         ;; a slice as an array: copies of what is in it, if it is as
                         ;; long; and a Vec itself, which is given back if it is not
                         ((and (eq (type-head to) :array)
                               (member (type-head from) '(:slice :vec))
                               (could-unify (second to) (second from)))
                          (unify (second to) (second from))
                          (let ((whole (eq (type-head (prune recv-type)) :vec)))
                            (must-unify node failure (if whole from :try-from-slice-error))
                            (setf sig (list (if whole :vec :slice) to)))))))))
      (unless (settle)
        (defer (unless (settle)
                 (rust-error node "the trait bound `~A: TryFrom<~A>` is not satisfied"
                             (type-string to) (type-string from)))))
      (make-bm :value nil (list :result to failure)
               (lambda (x)
                 (let ((how (settle)))
                   (cond ((fsig-p how) (call-form how x))
                         ((not (consp how))
                          `(int-try-from ,x ,(int-bits how) ,(int-signed-p how)))
                         ((eq (first how) :vec)
                          `(vec-try-into-array ,x ,(third (second how))))
                         (t `(slice-try-into-array ,x ,(third (second how))
                                                   ,@(clone-how (second (second how))))))))))))

(defun conversion-method (node recv-type name expected)
  (string-case name
    ("into" (into-method node recv-type expected))
    ("try_into" (try-into-method node recv-type expected))
    (t nil)))

(defun check-into-argument (arg param)
  "ARG is passed for a parameter declared `impl Into<PARAM>`."
  (let* ((actual (check-expr arg))
         (conversion (find-conversion actual param)))
    (unless conversion
      (rust-error arg "the trait bound `~A: Into<~A>` is not satisfied"
                  (type-string actual) (type-string param)))
    (setf (info arg :coerce) (list :into conversion param))))

(defun from-str-method (ty)
  "The `from_str` of TY's own `impl FromStr`, if it has one."
  (let ((candidates (and (not (tv-p (prune ty)))
                         (trait-function-candidates ty "from_str" (std-trait "FromStr")))))
    (and candidates (cdr (first candidates)))))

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
are: `&a + &b` is for an `impl Add<&Grid> for &Grid` to answer, and no other."
  (destructuring-bind (trait-name method) (getf *operator-traits* op)
    (let* ((trait (std-trait (if assign (format nil "~AAssign" trait-name) trait-name)))
           (method (if assign (format nil "~A_assign" method) method))
           (impl (find-if (lambda (impl)
                            (and (could-unify (timpl-self-type impl) l)
                                 (or (not binary) (could-unify (first (timpl-args impl)) r))))
                          (impls-of trait l))))
      (when impl
        (unify (timpl-self-type impl) l)
        (when binary (unify (first (timpl-args impl)) r))
        (gethash method (timpl-methods impl))))))

(defun operator-refused (node op-name l r)
  "`&a + &b`, where it is `Grid + Grid` that there is an impl for: an error,
as it is to rustc, if either operand is a reference. L and R are the
operands' types as they are; R is NIL for an operator that takes one."
  (when (or (ref-type-p (prune l)) (and r (ref-type-p (prune r))))
    (if r
        (rust-error node "no implementation for `~A ~A ~A`" (type-string l) op-name (type-string r))
        (rust-error node "cannot apply unary operator `~A` to type `~A`" op-name (type-string l)))))

(defun comparison-method (op l r)
  "The `eq` of your `impl PartialEq<R> for L`, or the `partial_cmp` of your
`impl PartialOrd<R> for L`, whichever OP needs, if there is one."
  (let ((l (prune l)))
    (when (eq (type-head l) :adt)
      (let* ((equality (member op '(:eq :ne)))
             (impl (find-if (lambda (impl)
                              (and (could-unify (timpl-self-type impl) l)
                                   (could-unify (first (timpl-args impl)) r)))
                            (impls-of (std-trait (if equality "PartialEq" "PartialOrd")) l))))
        (when impl
          (unify (timpl-self-type impl) l)
          (unify (first (timpl-args impl)) r)
          (gethash (if equality "eq" "partial_cmp") (timpl-methods impl)))))))

(defun index-method (node base-type index)
  "For `base[index]` where the base is a type of yours that implements
Index. Checks INDEX and returns the type of the element; NIL if BASE-TYPE has
no such impl."
  (let ((impls (and (eq (type-head (prune base-type)) :adt)
                    (trait-impls-for (std-trait "Index") base-type))))
    (when impls
      (let ((impl (first impls)))
        (cond ((cdr impls)
               (let ((ty (check-expr index)))
                 (setf impl (or (find-if (lambda (impl) (fits-p ty (first (timpl-args impl)))) impls)
                                (rust-error index "the type `~A` cannot be indexed by `~A`"
                                            (type-string base-type) (type-string ty))))
                 (coerce-to index ty (first (timpl-args impl)))))
              (t (check-expr index (first (timpl-args impl)))))
        (setf (info node :index-impl) (gethash "index" (timpl-methods impl))
              (info node :index-by) impl)
        (cdr (assoc "Output" (timpl-assoc impl) :test #'string=))))))

(defun require-index-mut (node place)
  "PLACE is `base[index]` through an Index impl of yours, about to be written
to: that takes IndexMut."
  (let* ((by (info place :index-by))
         (impl (find-if (lambda (impl)
                          (and (could-unify (timpl-self-type impl) (timpl-self-type by))
                               (could-unify (first (timpl-args impl)) (first (timpl-args by)))))
                        (impls-of (std-trait "IndexMut") (timpl-self-type by)))))
    (unless impl
      (rust-error node "cannot assign through `[]`: `~A` implements `Index` but not `IndexMut`"
                  (type-string (timpl-self-type by))))
    (setf (info place :index-mut-impl) (gethash "index_mut" (timpl-methods impl)))))

;;; ------------------------------------------------------------------
;;; Becoming a trait object

(defun require-implements (node ty trait)
  "A value of type TY is about to pass as a `dyn TRAIT`: TY has to implement
TRAIT. Where TY is not pinned down yet -- the 1 of Box::new(1) -- it is
settled the way rustc would settle it."
  (let ((candidates (trait-impls-for trait ty)))
    (cond ((and candidates (null (cdr candidates)))
           (unify (timpl-self-type (first candidates)) ty))
          (t
           (default-literal-types ty)
           (flet ((verify ()
                    (unless (type-implements-p ty trait)
                      (rust-error node "the trait bound `~A: ~A` is not satisfied"
                                  (type-string ty) (trait-name trait)))))
             (if (type-vars-in ty) (defer (verify)) (verify)))))))

(defun unsize-coercion (node actual target)
  "TARGET is a trait object type, or `impl Iterator<Item = T>`; ACTUAL the
type of the expression NODE. True if NODE fits as it is or after a change of
representation, which is then noted for GEN. NIL leaves it to unification."
  (let ((actual (prune actual)) (target (prune target)))
    (loop while (eq (type-head actual) :box)
          do (setf actual (prune (second actual))))
    (ecase (car target)
      (:iter
       (let ((impl (iterator-impl actual)))
         (multiple-value-bind (kind item) (and (not impl) (range-kind actual))
           (cond (impl
                  (must-unify node (second target) (iterator-item-type impl))
                  (setf (info node :coerce) (list :iter impl))
                  t)
                 ((and kind (stepped-type-p item)) ; a `Range<T>` that is a value of its own
                  (must-unify node (second target) item)
                  (note-range-struct actual)
                  (setf (info node :coerce) (list :range-iter actual))
                  t)))))
      (:dyn
       (cond ((and (tv-p actual) (eq (tv-kind actual) :any)) nil)
             ((eq (type-head actual) :dyn)
              ;; (a Box<dyn Trait> is that trait object, where one is wanted)
              (cond ((equal (second actual) (second target)) t)
                    ((let ((closure (trait-closure (second actual))))
                       (every (lambda (sym) (member (get sym 'trait) closure)) (second target)))
                     ;; &dyn Polite as &dyn Greeter: the same object
                     (setf (info node :coerce) (list :upcast))
                     t)
                    (t (type-mismatch node target actual))))
             (t
              (let ((io (io-object-type-p target)))
                (when io (settle-bytes actual)) ; Box::new(Vec::new()) as a Box<dyn Write>
                (dolist (sym (second target))
                  (require-implements node actual (get sym 'trait)))
                ;; a `dyn Read` is the reader itself: see builtins-io.lisp
                (setf (info node :coerce) (list (if io :io :dyn) actual)))
              t))))))

;;; ------------------------------------------------------------------
;;; Calls that name the trait: Shape::area(&c), Default::default(),
;;; <Lorry as Vehicle>::parked("LRY 1")

(defparameter *method-traits*
  '("IntoIterator" "FromIterator" "Extend" "DoubleEndedIterator" "ExactSizeIterator"
    "TryInto" "ToString" "ToOwned" "AsRef" "AsMut" "Borrow" "BorrowMut")
  "Traits of the standard library that a program cannot implement here, and
whose functions are methods of the library's own types: `ToString::to_string(&n)`
is `n.to_string()`.")

(defvar *checked-receiver* nil
  "(node . type) for the receiver of a method call that was checked before
the call was known to be one: it is not checked again.")

(defun method-the-long-way (node recv name args expected &optional recv-type)
  "NODE is `Trait::name(recv, args...)`, of a trait of the standard library,
where what is called is a method that the library's types have: it is checked,
and compiled, as `recv.name(args...)`. RECV-TYPE is the type of RECV if it has
been checked already."
  (let ((rewrite (list :method-call recv name nil args)))
    (setf (gethash rewrite *locs*) (node-loc node)
          (info node :call) :rewrite
          (info node :rewrite) rewrite)
    (let ((*checked-receiver* (and recv-type (cons recv recv-type))))
      (check-expr rewrite expected))))

(defun collected-the-long-way (node items expected)
  "NODE is `FromIterator::from_iter(items)`: `items.into_iter().collect()`."
  (let ((iter (list :method-call items "into_iter" nil nil)))
    (setf (gethash iter *locs*) (node-loc node))
    (method-the-long-way node iter "collect" nil expected)))

(defun check-trait-call (node trait name args expected)
  (let ((tm (or (gethash name (trait-methods trait))
                ;; Iterator::collect(it): not what a program writes of its own
                ;; iterator, but what the library has for every one
                (if (and (trait-std trait) args)
                    (return-from check-trait-call
                      (method-the-long-way node (first args) name (rest args) expected))
                    (rust-error node "cannot find function `~A` in trait `~A`" name (trait-name trait)))))
        (x (and expected (prune expected)))
        (what (format nil "function `~A::~A`" (trait-name trait) name)))
    (flet ((call (sig)
             (setf (info node :call) :fn (info node :fsig) sig)
             (fsig-ret sig))
           (unsatisfied (where ty)
             (rust-error where "the trait bound `~A: ~A` is not satisfied"
                         (type-string ty) (trait-name trait))))
      (cond
        ((tmethod-self-kind tm)
         ;; Self is the type of the first argument
         (unless args
           (rust-error node "`~A::~A` takes the value to call it on as its first argument"
                       (trait-name trait) name))
         (let* ((recv (first args))
                (recv-type (check-expr recv))
                ;; `Tally::tally(&grid)`: the `&Grid` is Self, where the trait
                ;; is implemented for that and the method takes `self`; and
                ;; where it takes `&self`, what the reference is to is, which
                ;; may be a reference itself
                (as-it-is (let ((ty (prune recv-type)))
                            (if (and (ref-type-p ty) (not (eq (tmethod-self-kind tm) :value)))
                                (prune (third ty))
                                ty)))
                (self (if (and (ref-type-p as-it-is) (not (second as-it-is))
                               (trait-function-candidates as-it-is name trait))
                          as-it-is
                          (peel recv-type)))
                (sig (if (eq (type-head self) :dyn)
                         (and (tmethod-sym tm)
                              (member trait (trait-closure (second self)))
                              (dyn-signature trait tm))
                         (let ((candidates (trait-function-candidates self name trait)))
                           (cond ((null candidates) nil)
                                 ((cdr candidates)
                                  (let ((chosen (choose-candidate node (rest args) candidates what
                                                                  :params #'fsig-params :expected x)))
                                    (unify (timpl-self-type (car chosen)) self)
                                    (cdr chosen)))
                                 (t (unify (timpl-self-type (car (first candidates))) self)
                                    (cdr (first candidates))))))))
           (unless sig
             ;; Clone::clone(&n), Iterator::next(&mut it): the library's types do it
             (when (trait-std trait)
               (return-from check-trait-call
                 (method-the-long-way node recv name (rest args) expected recv-type)))
             (unsatisfied recv self))
           (coerce-to recv recv-type (first (fsig-all-params sig)))
           (check-args node (rest args) (fsig-params sig) what (fsig-conv sig))
           (call sig)))
        ((and (eq trait (std-trait "Default")) (null args))
         ;; Default::default(): whatever is wanted here, which may not be known yet
         (let ((ty (or x (fresh))))
           (defer (unless (has-default-p ty)
                    (if (tv-p (prune ty))
                        (rust-error node "type annotations needed: cannot tell what `Default::default()` should make here")
                        (rust-error node "the trait bound `~A: Default` is not satisfied" (type-string ty)))))
           (setf (info node :call) :builtin
                 (info node :bm) (make-bm nil nil ty (lambda () (default-form ty))))
           ty))
        ((and (eq trait (std-trait "From")) (string= name "from") (= (length args) 1)
              (or (null x) (tv-p x) (null (trait-function-candidates x name trait))))
         ;; From::from(x): a conversion that is built in, or one to a type
         ;; that only becomes known later
         (let ((bm (from-function node x)))
           (check-args node args (bm-params bm) what)
           (setf (info node :call) :builtin (info node :bm) bm)
           (bm-ret bm)))
        ((and (eq trait (std-trait "FromStr")) (string= name "from_str") (= (length args) 1)
              (or (null x) (not (eq (type-head x) :adt))
                  (null (trait-function-candidates x name trait))))
         ;; FromStr::from_str(text): `text.parse()`, which knows what is wanted
         (method-the-long-way node (first args) "parse" nil expected))
        (t
         ;; no receiver to go by: Self is the type that is wanted
         (when (or (null x) (tv-p x))
           (rust-error node "type annotations needed: `~A::~A(..)` does not say whose implementation it means; ~
                             write `<Type as ~:*~:*~A>::~A(..)`" (trait-name trait) name))
         (let ((candidates (trait-function-candidates x name trait)))
           (unless candidates (unsatisfied node x))
           (let ((chosen (choose-candidate node args candidates what)))
             (unify (timpl-self-type (car chosen)) x)
             (call (cdr chosen)))))))))

(defun qualified-candidates (ty-syn trait-syn name)
  "For <Type as Trait>::name: the (impl . fsig) pairs it may mean, the type,
and the trait."
  (let* ((self (resolve (resolve-type ty-syn)))
         (trait (and trait-syn (trait-named trait-syn)))
         (given (and trait-syn
                     (let ((*self-type* self))
                       (mapcar (lambda (arg) (resolve (resolve-type arg)))
                               (remove :t-binding (third trait-syn) :key #'car)))))
         (candidates (remove-if-not (lambda (candidate)
                                      (every #'could-unify given (timpl-args (car candidate))))
                                    (trait-function-candidates self name trait))))
    (values candidates self trait)))

(defun primitive-name (ty)
  "The word of the language that names the type TY, where one does: `f64`, `u8`, `char`."
  (let ((ty (prune ty)))
    (and (or (int-type-p ty) (float-type-p ty) (member ty '(:bool :char)))
         (string-downcase (symbol-name ty)))))

(defun own-member-p (ty name)
  "Does an impl of its own give TY, a type of the program's, a function or a
constant NAME? What a type has of its own comes before what a trait gives it."
  (let* ((ty (prune ty))
         (adt (and (eq (type-head ty) :adt) (find-adt (second ty)))))
    (and adt
         (or (inherent-candidates adt name) (gethash name (adt-consts adt)))
         t)))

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
      (setf (gethash path *locs*) (node-loc where))
      path)))

(defun check-qualified-call (node callee args &optional expected)
  (destructuring-bind (ty-syn trait-syn name &optional targs) (cdr callee)
    (multiple-value-bind (candidates self trait)
        (let ((*call-site* (cons node (mapcar #'resolve-type targs))))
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
        (when (own-member-p self name) (as-a-path))
        (unless candidates
          ;; <[u8; 4]>::try_from(slice): `slice.try_into()`, of which that is wanted
          (when (and (eq (type-head (prune self)) :array) (string= name "try_from")
                     args (null (rest args))
                     (or (null trait) (eq trait (std-trait "TryFrom"))))
            (return-from check-qualified-call
              (method-the-long-way node (first args) "try_into" nil (list :result self (fresh)))))
          ;; <f64>::max(a, b), as a macro writes it of a type it was given: f64::max(a, b)
          (let ((primitive (and (null trait) (primitive-name self))))
            (when primitive
              (let* ((own (and (eq (car ty-syn) :t-path) (null (rest (second ty-syn)))
                               (null (third ty-syn)) (first (second ty-syn))))
                     ;; (`<T>::from(0)` is still said of T, which is more than the type
                     ;; that it stands for this time: see PRIMITIVE-FROM)
                     (path (list (if (open-type-name-p own) own primitive) name))
                     (rewrite (list :call (list :path path targs) args)))
                ;; (the type is named where it was written, for what is said of it there)
                (setf (gethash path *locs*) (node-loc ty-syn)
                      (gethash rewrite *locs*) (node-loc node)
                      (info node :call) :rewrite
                      (info node :rewrite) rewrite)
                (return-from check-qualified-call (check-expr rewrite expected)))))
          ;; <Vec<u8> as FromIterator<u8>>::from_iter(items), of a type of the library
          (when (and (string= name "from_iter") args (null (rest args))
                     (eq trait (std-trait "FromIterator")))
            (return-from check-qualified-call (collected-the-long-way node (first args) self)))
          ;; <Rc<Cell<u8>>>::default(), <(u8, String) as Default>::default()
          (when (and (string= name "default") (null args)
                     (or (null trait) (eq trait (std-trait "Default")))
                     (not (eq (type-head (prune self)) :adt)))
            (return-from check-qualified-call (check-library-default node self)))
          ;; and whatever else the type is asked for by name
          (as-a-path)
          (rust-error node "cannot find function `~A` in `<~A~@[ as ~A~]>`"
                      name (type-string self) (and trait (trait-name trait))))
        (let ((chosen (choose-candidate node args candidates
                                        (format nil "function `~A`" (fsig-name (cdr (first candidates))))
                                        :expected expected)))
          (unify (timpl-self-type (car chosen)) self)
          (settle-use (cdr chosen))
          (setf (info node :call) :fn (info node :fsig) (cdr chosen))
          (fsig-ret (cdr chosen)))))))

(defcheck (:qpath ty-syn trait-syn name &optional targs)
  ;; as a value: an associated constant, or a function not being called
  (setf (info node :rewrite) nil)       ; (what an earlier check of it made of it)
  (multiple-value-bind (candidates self trait)
      (let ((*call-site* (cons node (mapcar #'resolve-type targs))))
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
      (or (and (own-member-p self name) (as-a-path))
          (let ((const (trait-const self name trait)))
            (cond (const
                   (setf (info node :kind) :global (info node :gvar) const)
                   (gvar-type const))
                  ((and candidates (null (cdr candidates)))
                   (setf (info node :kind) :fn (info node :fsig) (cdr (first candidates)))
                   (fn-value-type (cdr (first candidates))))
                  (t
                   ;; <f64>::INFINITY, as a macro writes it of a type it was given: f64::INFINITY
                   (multiple-value-bind (const-type const-value)
                       (let ((primitive (and (null trait) (primitive-name self))))
                         (and primitive (builtin-const-at (list primitive name))))
                     (cond (const-type
                            (setf (info node :kind) :literal (info node :value) const-value)
                            const-type)
                           ;; and whatever else the type is asked for by name
                           ((as-a-path))
                           (t (rust-error node "cannot find `~A` in `<~A~@[ as ~A~]>`"
                                          name (type-string self)
                                          (and trait (trait-name trait)))))))))))))

;;; ------------------------------------------------------------------
;;; Checking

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

(defun check-work (work)
  (dolist (entry work)
    (destructuring-bind (impl kind &rest data) entry
      (let ((*type-env* (work-env impl kind data))
            (*from-template* (or *from-template* (and (timpl-template impl) t))))
        (ecase kind
          (:fn
           (destructuring-bind (member sig tm) data
             (let ((*default-self*
                     (and (member (tmethod-name tm) (timpl-defaults impl) :test #'string=)
                          (list* (resolve (timpl-self-type impl)) (timpl-trait impl) impl))))
               (check-fn member sig))))
          (:const (check-global (first data) (timpl-self-type impl))))))))

(defun inherited-default-p (impl sig tm)
  "Is SIG, IMPL's version of the trait method TM, simply the trait's default,
which a struct gets from the generic function's method for any receiver?"
  (and (tmethod-default tm)
       (eq (fsig-sym sig) (tmethod-sym tm))
       (member (tmethod-name tm) (timpl-defaults impl) :test #'string=)
       t))

(defun check-trait (item)
  "Try each default method with `Self = dyn Trait`. One that checks is
compiled for any receiver at all: what a Lisp class that joins the trait
inherits. One that does not (it says Self::new(), say) only exists per impl."
  (let ((trait (info item :trait)))
    (when (gf-trait-p trait)
      (dolist (member (getf (cdr item) :items))
        (when (and (eq (car member) :fn) (getf (cdr member) :body) (getf (cdr member) :self)
                   (not (generic-method-p member)))
          (let* ((tm (gethash (getf (cdr member) :name) (trait-methods trait)))
                 (copy (copy-ast member))
                 (sig nil))
            (when (compiles-p
                    (setf sig (let ((*type-env* nil))
                                (make-signature copy (format nil "~A::~A" (trait-name trait) (tmethod-name tm))
                                                (tmethod-sym tm)
                                                :self-type (trait-object-type trait))))
                    (check-fn copy sig))
              (setf (tmethod-default tm) (cons copy sig)))))))
    (check-work (info item :work))))

;;; ------------------------------------------------------------------
;;; The standard library's traits

(defparameter *std-traits-source* "
trait Display { fn fmt(&self, f: &mut Formatter) -> fmt::Result; }
trait Debug { fn fmt(&self, f: &mut Formatter) -> fmt::Result; }
trait Clone { fn clone(&self) -> Self; }
trait Copy {}
trait Default { fn default() -> Self; }
trait PartialEq<Rhs = Self> { fn eq(&self, other: &Rhs) -> bool; }
trait Eq {}
trait PartialOrd<Rhs = Self> { fn partial_cmp(&self, other: &Rhs) -> Option<Ordering>; }
trait Ord { fn cmp(&self, other: &Self) -> Ordering; }
trait Hash {}
trait Error: std::fmt::Debug + std::fmt::Display {
    fn source(&self) -> Option<&dyn std::error::Error> { None }
}
trait Drop { fn drop(&mut self); }
trait Read { fn read(&mut self, buf: &mut [u8]) -> io::Result<usize>; }
trait BufRead: std::io::Read {}
trait Write {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize>;
    fn flush(&mut self) -> io::Result<()>;
}

trait Add<Rhs = Self> { type Output; fn add(self, rhs: Rhs) -> Self::Output; }
trait Sub<Rhs = Self> { type Output; fn sub(self, rhs: Rhs) -> Self::Output; }
trait Mul<Rhs = Self> { type Output; fn mul(self, rhs: Rhs) -> Self::Output; }
trait Div<Rhs = Self> { type Output; fn div(self, rhs: Rhs) -> Self::Output; }
trait Rem<Rhs = Self> { type Output; fn rem(self, rhs: Rhs) -> Self::Output; }
trait BitAnd<Rhs = Self> { type Output; fn bitand(self, rhs: Rhs) -> Self::Output; }
trait BitOr<Rhs = Self> { type Output; fn bitor(self, rhs: Rhs) -> Self::Output; }
trait BitXor<Rhs = Self> { type Output; fn bitxor(self, rhs: Rhs) -> Self::Output; }
trait Shl<Rhs = Self> { type Output; fn shl(self, rhs: Rhs) -> Self::Output; }
trait Shr<Rhs = Self> { type Output; fn shr(self, rhs: Rhs) -> Self::Output; }
trait Neg { type Output; fn neg(self) -> Self::Output; }
trait Not { type Output; fn not(self) -> Self::Output; }

trait AddAssign<Rhs = Self> { fn add_assign(&mut self, rhs: Rhs); }
trait SubAssign<Rhs = Self> { fn sub_assign(&mut self, rhs: Rhs); }
trait MulAssign<Rhs = Self> { fn mul_assign(&mut self, rhs: Rhs); }
trait DivAssign<Rhs = Self> { fn div_assign(&mut self, rhs: Rhs); }
trait RemAssign<Rhs = Self> { fn rem_assign(&mut self, rhs: Rhs); }
trait BitAndAssign<Rhs = Self> { fn bitand_assign(&mut self, rhs: Rhs); }
trait BitOrAssign<Rhs = Self> { fn bitor_assign(&mut self, rhs: Rhs); }
trait BitXorAssign<Rhs = Self> { fn bitxor_assign(&mut self, rhs: Rhs); }
trait ShlAssign<Rhs = Self> { fn shl_assign(&mut self, rhs: Rhs); }
trait ShrAssign<Rhs = Self> { fn shr_assign(&mut self, rhs: Rhs); }

trait Index<Idx> { type Output; fn index(&self, index: Idx) -> &Self::Output; }
trait IndexMut<Idx>: std::ops::Index<Idx> { fn index_mut(&mut self, index: Idx) -> &mut Self::Output; }

trait From<T> { fn from(value: T) -> Self; }
trait Into<T> { fn into(self) -> T; }
trait TryFrom<T> { type Error; fn try_from(value: T) -> Result<Self, Self::Error>; }
trait FromStr { type Err; fn from_str(s: &str) -> Result<Self, Self::Err>; }
trait Iterator { type Item; fn next(&mut self) -> Option<Self::Item>; }
trait FromIterator<A> { fn from_iter<I: IntoIterator<Item = A>>(iter: I) -> Self; }
trait ToOwned { type Owned; fn to_owned(&self) -> Self::Owned; }
trait Borrow<Borrowed> { fn borrow(&self) -> &Borrowed; }
trait IntoIterator { type Item; type IntoIter; fn into_iter(self) -> Self::IntoIter; }
"
  "The traits of the standard library that a program may implement, declared
the way the standard library declares them.")

(defun declare-std-traits ()
  (let ((*crate* *std-crate*)
        (*node-types* (make-hash-table :test 'eq))
        (*node-info* (make-hash-table :test 'eq))
        (*undo-log* '())
        (*warnings* '())
        (*macro-scope* '())
        (*macro-exports* '()))
    (clrhash (crate-traits *std-crate*))
    (let ((items (parse-program *std-traits-source*)))
      (dolist (item items) (declare-trait-shell item))
      (dolist (item items) (declare-trait-members item)))
    (values)))

;;; (DECLARE-STD-TRAITS) is called at the end of generics.lisp, when all that
;;; a declaration calls has been loaded.
