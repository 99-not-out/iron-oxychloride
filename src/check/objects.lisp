;;;; objects.lisp -- trait objects: what a `dyn Trait` says, and what it can do
;;;;
;;;; `dyn Listener<Knock>` and `impl Feed<Item = u8>` are types that say what
;;;; their traits are given (docs/adr/0032). What can be done with a value of
;;;; one is what a bound by the same traits would promise, `T: Listener<Knock>`,
;;;; and is worked out by what works that out (PROMISE-IMPLS): an object has an
;;;; impl of each of its traits, and of each above them.
;;;;
;;;; What such an impl calls is a generic function of Lisp. A trait of the
;;;; program's that takes no type parameter has one for each method, and every
;;;; impl of it a method on that (docs/adr/0007). A trait that takes some may be
;;;; implemented for one struct several times over, and Lisp chooses by the
;;;; class of a value alone: so there are generic functions for each set of
;;;; arguments that an object is of, LISTENER<KNOCK>.HEAR, and a type gets a
;;;; method on them where a value of it is made an object. So it is with those
;;;; of the library's traits that are given something, `impl Index<usize, Output
;;;; = u8>`. The rest of the library's are carried out by the runtime, which
;;;; goes by what the value is.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; What the type says
;;;
;;; After the traits and what tells an `impl` from a `dyn` come, for each trait
;;; in turn, its type arguments, and then the associated types that are still
;;; open, its own and those of the traits above it: (:dyn (feed) nil :u8). Of
;;; an `impl Trait` two of these need not be there. :SELF stands for the type
;;; itself, in `impl PartialEq`, which is `PartialEq<Self>`; and :UNSAID for an
;;; associated type that is not said.

(defun open-types (trait)
  "The associated types that an object of TRAIT has to say: TRAIT's own, and
those of the traits above it that nothing on the way to them says, as `trait
Bytes: Feed<Item = u8>` does; and but for those that are only there `where
Self: Sized`. A list of (name . the trait that declares it)."
  (if (listp (trait-open trait))
      (trait-open trait)
      (let ((seen '()) (open '()))
        (labels ((visit (trait said)
                   (unless (member trait seen)
                     (push trait seen)
                     (dolist (name (trait-assoc-types trait))
                       (unless (or (member name said :test #'string=)
                                   (assoc name open :test #'string=)
                                   (sized-only-type-p trait name))
                         (push (cons name trait) open)))
                     (dolist (super (trait-supers trait))
                       (unless (marker-bound-p super)
                         (visit (super-trait trait super)
                                (append (mapcar #'second (bindings-of super)) said)))))))
          (visit trait '()))
        (setf open (nreverse open))
        ;; (the traits above it may not all be declared yet)
        (unless *declaring* (setf (trait-open trait) open))
        open)))

(defun bindings-of (bound)
  "The `Item = u8` of the bound that BOUND writes, `Feed<Item = u8>`."
  (remove :t-binding (third bound) :key #'car :test-not #'eq))

(defun object-arguments (ty)
  "What each trait of the object type TY is given there, in their order: a
list of (type arguments . alist of associated types)."
  (let ((rest (cdddr ty)))
    (mapcar (lambda (sym)
              (let ((trait (get sym 'trait)))
                (if (and rest trait)
                    (let ((args (loop repeat (length (trait-params trait)) collect (pop rest))))
                      (cons args (loop for (name) in (open-types trait)
                                       collect (cons name (pop rest)))))
                    (list '()))))
            (second ty))))

(defun trait-object-type (trait &optional args)
  "The type `dyn TRAIT<ARGS>`, of which nothing more is said."
  (list* :dyn (list (trait-sym trait)) nil
         (append (or args (mapcar (constantly :unsaid) (trait-params trait)))
                 (mapcar (constantly :unsaid) (open-types trait)))))

(defun of-itself (ty self)
  "TY, a part of the object type SELF, with SELF where it says :SELF."
  (let ((ty (prune ty)))
    (cond ((eq ty :self) self)
          ((atom ty) ty)
          (t (map-type (lambda (part) (of-itself part self)) ty)))))

(defun trait-name-loc (syn)
  "Where the bound SYN writes the name of its trait: the last of its path."
  (or (segment-loc (second syn) (1- (length (second syn)))) (node-loc syn)))

(defun object-trait-given (bound trait impl)
  "What `dyn TRAIT<..>`, written as BOUND, gives TRAIT, as the type has it."
  (let ((given (length (remove :t-binding (third bound) :key #'car))))
    ;; (`dyn PartialEq`: of itself, of which nothing is known)
    (loop for (name default) in (nthcdr given (trait-params trait))
          do (when (and default (not impl) (names-self-p default))
               (coded-error (trait-name-loc bound) "E0393"
                            "the type parameter `~A` must be explicitly specified" name)
               (setf *tainted* t)))
    (append
     (trait-arguments trait bound :self)
     (let* ((open (open-types trait))
            (said (loop for (nil name syn) in (bindings-of bound)
                        collect (cons name (resolve (resolve-type syn)))))
            (missing (remove-if (lambda (entry) (assoc (car entry) said :test #'string=)) open)))
       (loop for binding in (bindings-of bound)
             do (unless (cl:some (lambda (trait)
                                   (member (second binding) (trait-assoc-types trait)
                                           :test #'string=))
                                 (trait-closure (list (trait-sym trait))))
                  (coded-error (node-loc binding) "E0220" "associated type `~A` not found for `~A`"
                               (second binding) (trait-name trait))
                  (setf *tainted* t)))
       (when (and missing (not impl))
         (coded-error (trait-name-loc bound) "E0191"
                      "the value of the associated type~P ~{`~A`~^ and ~} in `~A` must be specified"
                      (length missing) (mapcar #'car missing) (trait-name (cdr (first missing))))
         (setf *tainted* t))
       (loop for (name) in open
             collect (cond ((cdr (assoc name said :test #'string=)))
                           (impl :unsaid)
                           (t (fresh))))))))

(defun refuse-unsaid (sig node)
  "SIG is a method of an `impl Trait` that NODE calls. What it takes and gives
has to be known, and is not where that is an associated type that the `impl
Trait` does not say."
  (labels ((unsaid-in-p (ty)
             (let ((ty (prune ty)))
               (or (eq ty :unsaid)
                   ;; (and not in what an `impl Trait` does not say either)
                   (and (consp ty) (not (eq (car ty) :dyn))
                        (cl:some #'unsaid-in-p (type-parts ty)))))))
    (when (cl:some #'unsaid-in-p (cons (fsig-ret sig) (fsig-params sig)))
      (let* ((impl (find-if (lambda (impl)
                              (rassoc :unsaid (timpl-assoc impl)))
                            (object-impls (fsig-self-type sig))))
             (name (car (rassoc :unsaid (and impl (timpl-assoc impl)))))
             (trait (if impl (trait-name (timpl-trait impl)) "Trait")))
        (rust-error node "`impl ~A` has to say here what its `~A` is, as in `impl ~A<~A = u8>`: a ~
                          method that takes or gives one is called on it"
                    trait name trait name)))))

;;; ------------------------------------------------------------------
;;; Which traits there can be an object of

(defun self-said-p (syn)
  "Does SYN, the syntax of a type or of several, say `Self` for the type that
it is, as `Vec<Self>` does? `Self::Item` is another type, which is known."
  (cond ((atom syn) nil)
        ((and (eq (car syn) :t-path) (consp (cdr syn)) (consp (second syn))
              (equal (first (second syn)) "Self"))
         (null (cdr (second syn))))
        ((eq (car syn) :t-qpath) (self-said-p (third syn)))
        (t (or (self-said-p (car syn)) (self-said-p (cdr syn))))))

(defun sized-only-p (where)
  "Does WHERE, the clauses of a `where`, ask that `Self` be Sized?"
  (loop for (subject syns) in where
          thereis (and (simple-path-p subject "Self")
                       (find-if #'sized-bound-p syns)
                       t)))

(defun sized-only-type-p (trait name)
  "Is TRAIT's associated type NAME declared with a `where Self: Sized`?"
  (let ((member (find-if (lambda (member)
                           (and (eq (car member) :assoc-type)
                                (string= (getf (cdr member) :name) name)))
                         (getf (cdr (trait-item trait)) :items))))
    (sized-only-p (getf (cdr member) :where))))

(defun sized-bound-p (syn)
  (and (marker-bound-p syn) (string= (car (last (second syn))) "Sized")))

(defun opaque-syntax-p (syn)
  "Is there an `impl Trait` in SYN, the syntax of a type or of several?"
  (cond ((atom syn) nil)
        ((and (eq (car syn) :t-dyn) (consp (cdr syn)) (third syn)) t)
        (t (or (opaque-syntax-p (car syn)) (opaque-syntax-p (cdr syn))))))

(defun asked-of-self-p (where)
  "Does WHERE, the clauses of a `where`, ask of `Self` that it implement a
trait, `where Self: PartialEq<u8>`? (Not `Self: Send`, which is known of an
object from what is in it.)"
  (loop for (subject syns) in where
          thereis (and (simple-path-p subject "Self") (notevery #'marker-bound-p syns))))

(defun no-object-of-p (trait)
  "Can there be no `dyn TRAIT`? There can be none of a trait that has, or that
a trait above it has, what a value alone does not say: a constant; a function
without a `self`; a method that takes or gives a `Self`, that has type
parameters of its own or that asks something of `Self`; an associated type
whose bounds speak of `Self`, or that is given something itself, `type Of<T>`.
Nor of one that is for types that are Sized. What a method or a type that is
only for those needs, `where Self: Sized`, does not count: it is no part of the
object. :ABOVE where it is the last of those types, or what the trait itself is
declared to be, `trait Shape: PartialEq`: rustc sees both sooner than the rest.
=> (values fault trait), with the one of the traits that rustc names."
  (flet ((given-p (trait)
           (cl:some #'given-something-p (getf (cdr (trait-item trait)) :items)))
         (above-p (trait)
           (or (self-said-p (mapcar #'third (mapcan (lambda (clause) (copy-list (second clause)))
                                                    (getf (cdr (trait-item trait)) :where))))
               (cl:some (lambda (super)
                          (or (self-said-p (third super))
                              (and (not (marker-bound-p super))
                                   ;; (`: PartialEq` is of `Self`)
                                   (cl:some (lambda (param)
                                              (and (second param) (names-self-p (second param))))
                                            (nthcdr (- (length (third super))
                                                       (length (bindings-of super)))
                                                    (trait-params (super-trait trait super)))))))
                        (trait-supers trait))))
         (at-fault-p (trait)
           (let ((plist (cdr (trait-item trait))))
             (or (sized-only-p (getf plist :where))
                 (cl:some #'sized-bound-p (trait-supers trait))
                 (cl:some #'member-at-fault-p (getf plist :items))))))
    (let ((traits (trait-closure (list (trait-sym trait)))))
      (cond ((cl:some #'above-p traits) (values :above trait))
            ((cl:some #'given-p traits) (values :above (find-if #'given-p traits)))
            ((cl:some #'at-fault-p traits) (values t trait))))))

(defun given-something-p (member)
  "Is MEMBER, an item of a trait, an associated type that is given types or
lifetimes, in an object too?"
  (let ((plist (cdr member)))
    (and (eq (car member) :assoc-type)
         (or (getf plist :generics) (plusp (getf plist :lifetimes)))
         (not (sized-only-p (getf plist :where))))))

(defun member-at-fault-p (member)
  "Is MEMBER, an item of a trait, one that there is no object with?"
  (let ((plist (cdr member)))
    (case (car member)
      (:const t)
      ;; (`type Owned: Borrow<Self>`)
      (:assoc-type (and (not (sized-only-p (getf plist :where)))
                        (self-said-p (mapcar #'third (getf plist :bounds)))))
      (:fn (and (not (sized-only-p (getf plist :where)))
                (or (null (getf plist :self))
                    ;; (what an object is known by has to be in the pointer that
                    ;; is given: in an `Rc<Self>`, and in no `&Rc<Self>`)
                    (and (getf plist :self-pointer) (not (eq (getf plist :self) :value)))
                    (getf plist :generics)
                    (asked-of-self-p (getf plist :where))
                    (let ((types (cons (getf plist :ret) (mapcar #'second (getf plist :params)))))
                      (or (self-said-p types) (opaque-syntax-p types)))))))))

(defun check-object-of (trait bound syn)
  "Refuse the `dyn TRAIT` that SYN is, where there can be none, as rustc does:
at the `dyn`, or at the name of the trait, in BOUND. => is there one?"
  (multiple-value-bind (fault named) (no-object-of-p trait)
    (when fault
      ;; (rustc looks at the types of a body in another way than at the rest)
      (coded-error (node-loc (if (or *fn-ret* (eq fault :above)) bound syn)) "E0038"
                   "the trait `~A` is not dyn compatible" (trait-name named))
      (setf *tainted* t))
    (not fault)))

;;; ------------------------------------------------------------------
;;; What an object can do

(defun object-impls (ty)
  "The impls that the object type TY has of its traits, and of the traits above
them: what a bound by them promises, with a Lisp function for each method."
  (let* ((ty (resolve ty))
         (table (or *objects* (setf *objects* (make-hash-table :test 'equal))))
         (cells (gethash ty table)))
    (unless cells
      ;; (it is known before it is worked out: what a method takes may be asked
      ;; of the type itself)
      (setf cells (loop for sym in (second ty)
                        for (args . assoc) in (object-arguments ty)
                        for trait = (get sym 'trait)
                        when trait
                          collect (list (make-bound :subject ty :trait trait
                                                    :args (mapcar (lambda (arg) (of-itself arg ty)) args)
                                                    :assoc assoc)))
            (gethash ty table) cells)
      (dolist (cell cells) (promise-impls (car cell) cell))
      ;; (an `impl<T> Display for dyn Listener<T>` has functions for this T)
      (unless (or *as-written* *declaring* (null (cdddr ty)) (third ty))
        (standard-impls-for ty))
      (unless *as-written*
        (let ((impls (loop for cell in cells append (cdr cell))))
          (if (concrete-type-p ty)
              (name-object-methods impls)
              (defer (name-object-methods impls))))))
    (loop for cell in cells append (cdr cell))))

(defun object-impls-of (trait ty &optional args)
  "Those of OBJECT-IMPLS that are of TRAIT, and of TRAIT<ARGS> where ARGS is
given; and that have functions to call."
  (remove-if-not (lambda (impl)
                   (and (eq (timpl-trait impl) trait)
                        (has-functions-p impl)
                        (impl-with-p impl args)))
                 (object-impls ty)))

(defun impls-in-table (trait ty)
  "The impls of TRAIT that may be for a value of the type TY: those of the
table; and before them what an object type is, which no table has."
  (let ((ty (prune ty)))
    (if (eq (type-head ty) :dyn)
        (append (object-impls-of trait ty) (trait-impls trait))
        (trait-impls trait))))

(defun has-functions-p (impl)
  "IMPL is one that an object type has. Is a method of its trait a generic
function? One of the library's is only where the trait is given something, a
type argument that is not the object's own type or an associated type, which
may be that of a trait above it, as DerefMut's is: the runtime does what the
others do, and what every iterator does."
  (let ((trait (timpl-trait impl)))
    (cond ((not (trait-std trait)) t)
          ((member (trait-known-as trait) *gone-through-traits* :test #'string=) nil)
          ((trait-params trait)
           (notevery (lambda (arg) (equal (resolve arg) (resolve (timpl-self-type impl))))
                     (timpl-args impl)))
          (t (cl:some #'trait-assoc-types (trait-closure (list (trait-sym trait))))))))

(defun object-implements-p (ty trait args assoc)
  "Does the object type TY implement TRAIT by what it is: with the type
arguments ARGS and the associated types ASSOC, where those are given?"
  (and (member trait (trait-closure (second ty)))
       (or (and (null args) (null assoc))
           (cl:some (lambda (impl)
                      (and (eq (timpl-trait impl) trait)
                           (impl-with-p impl args)
                           (every (lambda (wanted)
                                    (let ((theirs (cdr (assoc (car wanted) (timpl-assoc impl)
                                                              :test #'string=))))
                                      (or (null theirs) (could-unify theirs (cdr wanted)))))
                                  assoc)))
                    (object-impls ty)))
       t))

(defun method-of-its-own-p (tm)
  "Is the method TM one that an object can be asked by a generic function?"
  (and (tmethod-self-kind tm) (not (generic-method-p (tmethod-item tm)))))

(defun made-for-object-p (tm)
  "TM is a method that its trait provides. For an `impl Trait` is it compiled as
for a type like any other, and not asked of the type behind? It is where it has
type parameters, as the `map` of a parser, and where it speaks of `Self`: what
it makes of a `Skip<Self>` is a `Skip<impl Parser>`."
  (let ((plist (cdr (tmethod-item tm))))
    (and (getf plist :body)
         (or (not (method-of-its-own-p tm))
             (self-said-p (getf plist :ret))
             (self-said-p (mapcar #'second (getf plist :params)))))))

(defun name-object-methods (impls)
  "Give the methods of IMPLS, which an object type has, what they call: the
generic functions of the trait, or a template to make the method from."
  (dolist (impl impls)
    (let* ((trait (timpl-trait impl))
           (args (mapcar #'resolve (timpl-args impl)))
           (ty (timpl-self-type impl)))
      ;; (a constant is no part of an object: see NO-OBJECT-OF-P)
      (clrhash (timpl-consts impl))
      (when (and (has-functions-p impl) (every #'concrete-type-p args))
        (let ((names (object-method-names trait args)))
          (dolist (tm (trait-methods-in-order trait))
            (let* ((name (tmethod-name tm))
                   (entry (gethash name (timpl-methods impl))))
              (cond ((null entry))
                    ((and (third ty) (tmethod-self-kind tm) (made-for-object-p tm))
                     (setf (gethash name (timpl-methods impl)) (object-template impl tm))
                     (push name (timpl-defaults impl)))
                    ((fsig-p entry)
                     (setf (fsig-sym entry) (cdr (assoc name names :test #'string=))))
                    ;; (one with type parameters that nothing provides: see
                    ;; REFUSE-GENERIC-METHOD)
                    (t (remhash name (timpl-methods impl)))))))))))

(defun object-template (impl tm)
  "The method TM, which its trait provides, for the `impl Trait` that IMPL is of."
  (let ((*self-type* (timpl-self-type impl))
        (*type-env* (impl-env impl))
        (copy (copy-ast (tmethod-item tm))))
    (with-trait-scope ((timpl-trait impl))
      (multiple-value-bind (env own bounds) (generic-scope copy)
        (declare (ignore env))
        (method-template impl copy (tmethod-name tm) own
                         (append bounds (self-bounds copy (timpl-self-type impl))))))))

(defun note-object-call (node sig impl name)
  "NODE calls the method NAME of an object's type, with the signature SIG,
which IMPL gives it."
  (unless (timpl-item impl)             ; (an impl that is written for the type is another)
    (refuse-unsaid sig node)
    (when (member name (timpl-defaults impl) :test #'string=)
      (note-made-for-object node (timpl-trait impl) name '(:called)))))

(defun refuse-without-a-value (ty name place)
  "At PLACE the object type TY is asked for NAME, which one of its traits has and no
value is asked for: a constant, or a function without a `self`. Of a `dyn`
there is no such thing; of the type behind an `impl Trait` there is, and here
it is known only of a value. Nothing is said if none of its traits has one."
  (dolist (trait (trait-closure (second ty)))
    (when (or (gethash name (trait-consts trait))
              (let ((tm (gethash name (trait-methods trait))))
                (and tm (null (tmethod-self-kind tm)))))
      (error (loc-error place
                        (format nil "`~A` of `~A` is not known here: it is the one of the type behind ~
                                     it, and only a value says which type that is. Say the type that ~
                                     is returned, in place of `~:*~A`"
                                name (type-string ty)))))))

(defun refuse-generic-method (node ty name taking)
  "NODE calls the method NAME of the object type TY, and no impl that TY has
gives it one. Where that is since the method has type parameters of its own,
it is said."
  (dolist (trait (trait-closure (second ty)))
    (let ((tm (gethash name (trait-methods trait))))
      ;; (what a trait of the library gives every type that implements it goes
      ;; by the value, and so needs no telling: `hash`)
      (when (and tm (generic-method-p (tmethod-item tm))
                 ;; (an object that is an iterator has what each of them has)
                 (not (member (trait-known-as trait) *gone-through-traits* :test #'string=))
                 (or (null taking) (member (tmethod-self-kind tm) taking))
                 ;; (on the pointer that the object is in, `self: Rc<Self>` is
                 ;; called, and a `&self` is the pointer's own affair: an
                 ;; `Arc<dyn Shape>` may be a Shape itself)
                 (or (null *called-on*) (getf (cdr (tmethod-item tm)) :self-pointer))
                 (not (library-trait-fn trait name)))
        (rust-error node "the method `~A` cannot be called on a trait object: it has type ~
                          parameters of its own, so there is a version of it for each set of ~
                          types, and nothing in ~:[a `dyn~;an `impl~] ~A` says which type's to call"
                    name (third ty) (trait-name trait))))))

;;; ------------------------------------------------------------------
;;; What a program gives an object's type (docs/adr/0033)

(defun object-holder (ty)
  "The ADT that has what `impl dyn Shape { .. }` declares, for the object type
TY: it is no struct, but keeps its functions as one does. NIL for an `impl
Shape`, which is another type than any `dyn`."
  (let ((trait (and (null (third ty)) (get (first (second ty)) 'trait))))
    (and trait
         (or (trait-own trait)
             (setf (trait-own trait)
                   (make-adt :name (format nil "dyn ~A" (trait-name trait)) :sym (trait-sym trait)
                             ;; (where the type says something, there may be an
                             ;; impl for each thing that it says)
                             :params (append (trait-param-names trait)
                                             (mapcar #'car (open-types trait)))))))))

(defun already-given (trait ty item)
  "ITEM is an `impl TRAIT for TY`, an object type. Refuse it where being such
an object says as much: `impl Display for dyn Shape` with a `trait Shape:
Display`."
  (when (member trait (trait-closure (second ty)))
    (coded-error (node-loc item) "E0371"
                 "the object type `(~A + 'static)` automatically implements the trait `~A`"
                 (type-string ty) (let ((*as-rustc-names* t)) (trait-said-name trait)))))

(defun note-impl-for-object (trait ty item)
  "ITEM is an impl for the object type TY, of TRAIT or of functions of its own.
A `dyn Shape` and a `dyn Shape + Send` are one type here, and a program may
have an impl for each. That is as good as one where they say the same, as they
do when `Send` is all that is in the way; and is refused where they do not."
  (let* ((syn (getf (cdr item) :type))
         (markers (and (eq (car syn) :t-dyn)
                       (sort (loop for bound in (second syn)
                                   when (marker-bound-p bound) collect (car (last (second bound))))
                             #'string<)))
         (items (getf (cdr item) :items)))
    (flet ((named (member items)
             (find-if (lambda (other)
                        (and (eq (car other) (car member))
                             (equal (getf (cdr other) :name) (getf (cdr member) :name))))
                      items))
           (as-written (member)         ; (wherever that is)
             (let ((member (copy-list member))) (remf (cdr member) :at) member)))
      (loop for (other-trait other-ty other-markers other) in *impls-for-objects*
            for others = (getf (cdr other) :items)
            when (and (eq trait other-trait) (equal ty other-ty) (not (equal markers other-markers))
                      (or (and trait (/= (length items) (length others)))
                          (cl:some (lambda (member)
                                     (let ((theirs (named member others)))
                                       (if theirs
                                           (not (equal (as-written member) (as-written theirs)))
                                           trait)))
                                   items)))
              do (rust-error item "`~A~{ + ~A~}` and `~A~{ + ~A~}` are one type here, and there is ~
                                   ~:[a function of one name~;an impl of `~:*~A`~] for each: they have ~
                                   to be the same"
                             (type-string ty) other-markers (type-string ty) markers
                             (and trait (trait-name trait)))))
    (push (list trait ty markers item) *impls-for-objects*)))

;;; ------------------------------------------------------------------
;;; The generic functions of a trait that is given types

(defun object-functions-string (functions)
  "Listener<Knock>, whose objects FUNCTIONS are for."
  (format nil "dyn ~A~@[<~{~A~^, ~}>~]" (trait-name (object-functions-trait functions))
          (mapcar #'type-string (object-functions-args functions))))

(defun entry-functions (entry)
  "The OBJECT-FUNCTIONS that ENTRY is of, one of *PENDING*."
  (let ((made (second entry)))
    (if (object-methods-p made) (object-methods-functions made) made)))

(defun object-method-names (trait args)
  "Method -> generic function, for an object of TRAIT<ARGS>."
  (if (gf-trait-p trait)
      (loop for tm in (trait-methods-in-order trait)
            when (tmethod-sym tm) collect (cons (tmethod-name tm) (tmethod-sym tm)))
      (object-functions-names (object-functions-of trait args))))

(defun object-functions-of (trait args)
  "The generic functions for the objects of TRAIT<ARGS>. They are made if this
is the first time that they are asked for, and then still to be compiled."
  ;; (a trait of the library's has them in each crate that asks)
  (let* ((crate (if (trait-std trait) (crate-for *crate-package*) (item-crate (trait-item trait))))
         (args (mapcar #'object-type-key args))
         (key (cons (trait-sym trait) args))
         (made (gethash key (crate-objects crate))))
    (cond ((and made (eq (object-functions-trait made) trait))
           (when (schedule-p made) (push (list :object made) *pending*)))
          (t (setf made (make-object-functions :trait trait :args args :crate crate
                                               :names (object-function-names trait args crate)))
             (set-table (crate-objects crate) key made)
             (schedule-p made)
             (push (list :object made) *pending*)))
    made))

(defun object-function-names (trait args crate)
  "What the generic functions for the objects of TRAIT<ARGS> are called:
LISTENER<KNOCK>.HEAR, where the trait is; and one of the library's where the
crate is that asks."
  (let* ((*crate* crate)
         (package (if (trait-std trait) (crate-package crate) (symbol-package (trait-sym trait))))
         (of (format nil "~A~@[<~{~A~^*~}>~]" (symbol-name (trait-sym trait))
                     (mapcar #'type-key-name args))))
    (loop for tm in (trait-methods-in-order trait)
          when (method-of-its-own-p tm)
            collect (cons (tmethod-name tm)
                          (lisp-symbol (format nil "~A.~A" of (lisp-name (tmethod-name tm)))
                                       :function (format nil "~A::~A" of (tmethod-name tm)) nil
                                       :package package)))))

;;; A type's methods on them. Each is a call of the function that the type has
;;; of the trait, `<Counter as Listener<Knock>>::hear(self, event)`, and is
;;; written as that, in Rust, and compiled as what a program writes is. So it
;;; does for a type of the library's too, which has no function to call: the
;;; `index` of a Vec is a form in line.

(defun type-made-object (functions type &optional lenient)
  "The methods that the type TYPE has on FUNCTIONS, made if they are not yet,
and then still to be compiled. NIL where TYPE has no impl of the trait."
  (let* ((key (object-type-key type))
         (table (object-functions-types functions))
         (made (gethash key table)))
    (cond ((null made)
           (let ((work (methods-of-type functions type)))
             (when work
               (setf made (make-object-methods :functions functions :type type :work work))
               (set-table table key made)
               (schedule-p made)
               (push (list :object-type made lenient) *pending*))))
          ((schedule-p made) (push (list :object-type made lenient) *pending*)))
    made))

(defun methods-of-type (functions type)
  "What there is to compile for TYPE to be an object of FUNCTIONS."
  (let* ((trait (object-functions-trait functions))
         (impl (find-if (lambda (impl)
                          (and (could-unify (timpl-self-type impl) type)
                               (impl-with-p impl (object-functions-args functions))))
                        (impls-of trait type))))
    (when impl
      ;; (one for every `E` is for these: impl<E> Listener<E> for Porch)
      (unify (timpl-self-type impl) type)
      (mapc #'unify (timpl-args impl) (object-functions-args functions))
      (loop with env = (loop for (name . ty) in (impl-env impl) collect (cons name (resolve ty)))
            for (name . sym) in (object-functions-names functions)
            for item = (forwarding-item trait (gethash name (trait-methods trait))
                                        (built-in-impl-p impl))
            for *type-env* = env
            for path = (format nil "<~A as ~A>::~A" (type-string type) (impl-trait-string impl) name)
            ;; (a struct has a method, and any other type a function: which
            ;; is its impl's own, or one that is made here)
            for called = (if (or (struct-type-p type) (not (trait-std trait)))
                             sym
                             (let ((*crate* (object-functions-crate functions)))
                               (lisp-symbol (format nil "~A.~A" (type-key-name type) (symbol-name sym))
                                            :function (cons "the method of an object" path) nil
                                            :package (crate-package *crate*))))
            collect (list name item
                          (with-trait-scope (trait)
                            (make-signature item path called :self-type type)))))))

(defun forwarding-item (trait tm built-in)
  "The method TM of TRAIT, with a call of itself for a body, by the path that
says whose it is: `<Self as Listener<E>>::hear(self, a0)`. BUILT-IN: the impl
that it is for is one that has no functions, and what is an operator is
written as one."
  (let* ((item (copy-ast (tmethod-item tm)))
         (plist (cdr item))
         (names (loop for nil in (getf plist :params)
                      for i from 0 collect (format nil "a~D" i))))
    (flet ((path (name) (list :path (list name) nil)))
      (setf (getf (cdr item) :self-hygiene) nil
            (getf (cdr item) :params) (loop for name in names
                                            for (nil . more) in (getf plist :params)
                                            collect (cons (list :p-bind name nil nil nil) more))
            (getf (cdr item) :body)
            (list :block '()
                  (or (and built-in
                           (operator-forwarded trait (tmethod-name tm) (path "self")
                                               (and names (path (first names)))))
                      (list :call
                            (list :qpath (list :t-path (list "Self") nil)
                                  (list :t-path (list (trait-name trait))
                                        (loop for name in (trait-param-names trait)
                                              collect (list :t-path (list name) nil)))
                                  (tmethod-name tm))
                            (cons (path "self") (mapcar #'path names)))))))
    item))

(defun operator-forwarded (trait name self other)
  "What the method NAME of the library's TRAIT is for, on SELF and OTHER, where
that is an operator: `&self[a0]` of Index. NIL for any other method."
  (when (trait-std trait)
    (flet ((at (x) (list :unary :deref x)))
      (let ((op (or (cdr (assoc name '(("eq" . :eq) ("ne" . :ne) ("lt" . :lt) ("le" . :le)
                                       ("gt" . :gt) ("ge" . :ge))
                                :test #'string=))
                    (loop for (op (nil method)) on *operator-traits* by #'cddr
                          when (string= name method) return op))))
        (cond ((member op '(:eq :ne :lt :le :gt :ge)) (list :binary op (at self) (at other)))
              (op (if other (list :binary op self other) (list :unary op self)))
              (t (string-case name
                   ("index" (list :ref nil (list :index self other)))
                   ("index_mut" (list :ref t (list :index self other)))
                   ("deref" (list :ref nil (at (at self))))
                   ("deref_mut" (list :ref t (at (at self))))
                   (t (loop for (op (nil method)) on *operator-traits* by #'cddr
                            when (string= name (format nil "~A_assign" method))
                              return (list :op-assign op (at self) other))))))))))

(defun check-object-type (made)
  "Check the methods that MADE has to have compiled."
  (let* ((functions (object-methods-functions made))
         (trait (object-functions-trait functions))
         (*from-template* t))
    (with-trait-scope (trait)
      (loop for (nil item sig) in (object-methods-work made)
            do (check-fn item sig)))))

(defun check-object-defaults (functions)
  "Try each method that the trait of FUNCTIONS provides with an object of the
trait for `Self`. One that checks is compiled for any receiver at all, and is
what a Lisp class inherits that joins the objects: see CHECK-TRAIT, which does
the same for a trait that is given nothing."
  (let* ((trait (object-functions-trait functions))
         (self (trait-object-type trait (object-functions-args functions))))
    (unless (trait-std trait)
      (with-trait-scope (trait)
        (setf (object-functions-defaults functions)
              (loop for (name . sym) in (object-functions-names functions)
                    for tm = (gethash name (trait-methods trait))
                    for made = (and (getf (cdr (tmethod-item tm)) :body)
                                    (default-for-any-self tm sym self
                                      (trait-env trait (object-functions-args functions))
                                      (format nil "~A::~A" (trait-name trait) name)))
                    when made collect (cons sym made)))))))

(defun default-for-any-self (tm sym self env path)
  "The method TM as its trait provides it, checked with SELF for its `Self`, an
object of the trait: (fn-item fsig asks-self), for the generic function SYM. NIL
where it does not check so, or makes another Lisp struct for each `Self`. ENV:
what the trait's type parameters are. ASKS-SELF: see *ANY-SELF* and
GONE-THROUGH-OBJECT-P; each impl then has the method for itself."
  (let ((item (copy-ast (tmethod-item tm)))
        (sig nil)
        (*any-self* (list (resolve self))))
    (and (not (refused-as-written-p (tmethod-item tm)))
         (compiles-p
           (setf sig (let ((*type-env* env))
                       (make-signature item path sym :self-type self)))
           (check-fn item sig))
         (not (made-of-p (fsig-ret sig) (resolve self)))
         (list item sig (or (and (rest *any-self*) t) (gone-through-object-p self))))))

(defun gone-through-object-p (object)
  "Has the trait of OBJECT, a `dyn` type, Iterator above it, or another of
those that the library goes through a value by? A method that the trait
provides then goes through an object by what its type was registered with: that
does for an object, and for a Lisp class, where a type of Rust's has a function
to be called, and may have been registered with none, as a range is."
  (and (cl:some (lambda (impl)
                  (member (trait-known-as (timpl-trait impl)) *gone-through-traits* :test #'string=))
                (object-impls object))
       t))

;;; ------------------------------------------------------------------
;;; Where a value is made an object

(defun note-made-object (node actual target)
  "NODE makes an object of the type TARGET of a value of the type ACTUAL: the
type gets its methods, once it is known in full."
  (unless *as-written*
    (defer
      (let ((actual (resolve actual)) (target (resolve target)))
        (when (and (concrete-type-p actual) (concrete-type-p target))
          (dolist (impl (object-impls target))
            (let ((trait (timpl-trait impl)))
              (want-all-held-back trait actual)
              (when (and (has-functions-p impl) (not (gf-trait-p trait)))
                (type-made-object (object-functions-of trait (mapcar #'resolve (timpl-args impl)))
                                actual))
              (when (third target) (note-written-again node impl actual)))))))))

(defvar *made-for-objects* nil
  "What the methods that are compiled for an `impl Trait` itself have come to
in this compilation: ((trait . method) :called) where one was called, and
\((trait . method) :written type) where a type that is behind an `impl Trait`
wrote the method again.")

(defun note-made-for-object (node trait name what)
  "Refuse, at NODE, that a method which is compiled for an `impl TRAIT` itself
is called where the type behind one wrote it again: that would not be the one
that is called. WHAT is what is known of the method NAME from now on, as
*MADE-FOR-OBJECTS* has it."
  (let ((known (find-if (lambda (known)
                          (and (eq (car (first known)) trait) (string= (cdr (first known)) name)))
                        *made-for-objects*)))
    (when (and known (not (eq (second known) (first what))))
      (rust-error node "`~A` is called on an `impl ~A`, and `~A`, which is behind one, has a `~A` of its ~
                        own: which of them is meant cannot be told here. Say the type that is ~
                        returned, in place of `impl ~A`"
                  name (trait-name trait) (type-string (or (third known) (second what))) name
                  (trait-name trait)))
    (unless known
      (push (cons (cons trait name) what) *made-for-objects*))))

(defun note-written-again (node impl actual)
  "ACTUAL is behind an `impl Trait` that IMPL is of: see NOTE-MADE-FOR-OBJECT."
  (let ((trait (timpl-trait impl)))
    (dolist (tm (trait-methods-in-order trait))
      (when (and (tmethod-self-kind tm) (made-for-object-p tm))
        (dolist (theirs (impls-of trait actual))
          (when (and (could-unify (timpl-self-type theirs) actual)
                     (impl-with-p theirs (timpl-args impl))
                     (gethash (tmethod-name tm) (timpl-methods theirs))
                     (not (member (tmethod-name tm) (timpl-defaults theirs) :test #'string=)))
            (note-made-for-object node trait (tmethod-name tm) (list :written actual))))))))
