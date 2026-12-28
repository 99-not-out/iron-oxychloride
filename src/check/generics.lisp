;;;; generics.lisp -- type parameters: generic functions, structs, enums, impls
;;;;
;;;; As rustc does, by monomorphisation. Nothing generic exists at run time:
;;;;
;;;;   fn largest<T: PartialOrd>(..)   a template (GFN); each set of types it
;;;;                                   is used with gets a Lisp function of its
;;;;                                   own, LARGEST<I32>
;;;;   struct Pair<T> { .. }           a definition; each Pair<i32> is a Lisp
;;;;                                   struct of its own, PAIR<I32>
;;;;   impl<T> Show for Pair<T> { .. } a template (a TIMPL with PARAMS); the
;;;;                                   impl for Pair<i32> is made from it when
;;;;                                   it is first needed
;;;;
;;;; A type parameter bounded by Fn(..), or by Iterator, is not a parameter at
;;;; all: it is the function type, or the iterator type, and leaves the
;;;; function an ordinary one.
;;;;
;;;; The body of a template is checked when something is made from it, with
;;;; the types it is made for -- not where it is defined, as rustc checks it.
;;;; Its signature and bounds are checked where it is defined, and the bounds
;;;; again wherever it is used.
;;;;
;;;; While a body is being checked, the type arguments of what it uses are
;;;; inference variables like any others. A USE notes each generic function or
;;;; impl used; when the body's types are known (FINISH-INFERENCE), LINK-USES
;;;; finds or makes the Lisp functions for them.

(in-package :clrust.compiler)

(defvar *pending* nil
  "Made from templates during this compilation, and still to be checked and
compiled: (:fn item fsig gfn types lenient where) and (:impl timpl lenient).
LENIENT says it may fail to compile, with a warning: it is an old instance
of a template that has just been redefined.")
(defvar *new-adts* nil
  "The structs and enums made from generic definitions that this compilation
has to define.")
(defvar *scheduled* nil
  "When the Lisp this compilation writes has to stand on its own (it may be
loaded into a Lisp that never compiled it): a table of what was made from
templates and is defined by this compilation, new or not. See SCHEDULE-P.")
(defvar *awaited* :off
  "While a signature is written out for one use: the BOUNDs that say what its
associated types will turn out to be.")
(defvar *bound-depth* 0)

(defparameter *instantiation-depth-limit* 24)

(defun type-depth (ty)
  (let ((ty (prune ty)))
    (if (atom ty)
        0
        (1+ (reduce #'max (type-parts ty) :key #'type-depth :initial-value 0)))))

(defun check-instantiation-depth (types what)
  (when (cl:some (lambda (ty) (> (type-depth ty) *instantiation-depth-limit*)) types)
    (rust-error nil "reached the recursion limit while instantiating `~A`" what)))

;;; ------------------------------------------------------------------
;;; The type parameters of an item

(defparameter *iterator-bounds* '("Iterator" "IntoIterator" "DoubleEndedIterator" "ExactSizeIterator"))

(defparameter *unmodelled-bounds*
  '("AsRef" "AsMut" "BorrowMut" "ToOwned" "Any" "DoubleEndedIterator"
    "ExactSizeIterator" "FromIterator" "Extend" "Sum" "Product" "Deref" "DerefMut")
  "Standard traits a bound may name without anything here knowing what they ask for.")

(defparameter *decidable-traits* '("Display" "Copy" "PartialOrd" "Ord" "Default")
  "The standard traits for which `no impl was found` means `not implemented`.")

(defun simple-path-p (syn name)
  (and (eq (car syn) :t-path) (equal (second syn) (list name)) (null (third syn))))

(defun iterator-bound-p (bound)
  (and (eq (car bound) :t-path)
       (let ((name (car (last (second bound)))))
         (and (member name *iterator-bounds* :test #'string=)
              (not (own-trait-at (second bound))))))) ; unless it is a trait of yours

(defun template-fn-p (item)
  "Has the fn ITEM a type parameter that stands for a type still to be
chosen, so that a Lisp function is made for each choice and there is none
for the fn itself? What GENERIC-SCOPE finds, asked of what is written alone:
it is asked when the items are named, before the types and the traits that
the bounds mention can all be looked up. (So a trait of the program's own
that is called `Iterator` is taken for the library's here. Then a name is
kept for a function that there is not, and nothing else follows.)"
  (with-fields (generics where) (:fn item)
    (let ((clauses (append (loop for (name bounds) in generics
                                 when bounds collect (list (list :t-path (list name) nil) bounds))
                           where)))
      (flet ((iterator-p (bound)
               (and (eq (car bound) :t-path)
                    (with-fields (segs) (:t-path bound)
                      (member (car (last segs)) *iterator-bounds* :test #'string=)))))
        (loop for (name) in generics
              for bounds = (loop for (subject syns) in clauses
                                 when (simple-path-p subject name) append syns)
              ;; (what makes it a closure or an iterator: see STANDING-TYPE)
              for standing = (find-if (lambda (bound) (or (eq (car bound) :t-fn) (iterator-p bound)))
                                      bounds)
              thereis (or (null standing)
                          ;; an iterator, and of what is not said
                          (and (iterator-p standing)
                               (with-fields (args) (:t-path standing)
                                 (not (find-if (lambda (a)
                                                 (and (eq (car a) :t-binding)
                                                      (with-fields (name) (:t-binding a)
                                                        (string= name "Item"))))
                                               args))))))))))

(defun standing-bound-p (bounds)
  "Do BOUNDS, the bounds on a type parameter, make it a closure or an iterator?"
  (cl:some (lambda (bound) (or (eq (car bound) :t-fn) (iterator-bound-p bound))) bounds))

(defun standing-type (name bounds)
  "What the type parameter NAME stands for, when its BOUNDS make it a closure
or an iterator. The second value names the parameter that the items of an
iterator are, where the bound does not say."
  (dolist (bound bounds)
    (cond ((eq (car bound) :t-fn)
           (return (values (resolve (closure-type-among bound bounds)) nil)))
          ((iterator-bound-p bound)
           (let ((item (find-if (lambda (a) (and (eq (car a) :t-binding) (string= (second a) "Item")))
                                (third bound))))
             (return (if item
                         (values (list :iter (resolve (resolve-type (third item)))) nil)
                         (let ((extra (format nil "~A::Item" name)))
                           (values (list :iter (list :param extra)) extra)))))))))

(defun bound-from-syntax (subject syn)
  "SUBJECT: Summary, SUBJECT: Contains<A, B>, SUBJECT: Add<Output = T>. NIL
for a bound that says nothing here."
  (case (car syn)
    (:t-fn nil)
    (:t-path
     (let* ((segs (second syn))
            (own (own-trait-at segs))
            (name (let ((name (car (last segs)))) (if (string= name "ToString") "Display" name)))
            (trait (or own (std-trait name))))
       (cond ((and (not own) (member name *marker-traits* :test #'string=)) nil)
             ;; (FromIterator is a trait that a program may implement, and the
             ;; library's types implement it with nothing here to say so)
             ((and (not own) (member name *unmodelled-bounds* :test #'string=)) nil)
             (trait
              (make-bound :subject subject :trait trait
                          :args (trait-arguments trait syn subject)
                          :assoc (let ((*self-type* subject))
                                   (loop for arg in (third syn)
                                         when (eq (car arg) :t-binding)
                                           collect (cons (second arg)
                                                         (resolve (resolve-type (third arg))))))))
             ;; (which is said: and then the bound says nothing here)
             (t (no-such-trait syn segs t)))))
    (t (rust-error syn "expected the name of a trait here"))))

(defun check-bound-names (item)
  "ITEM is a struct or an enum. What its type parameters are asked to
implement says nothing here: but a bound that neither Rust nor the program
has a trait by the name of is said to be that."
  (dolist (syn (append (loop for (nil bounds) in (getf (cdr item) :generics) append bounds)
                       (loop for (nil bounds) in (getf (cdr item) :where) append bounds)))
    (when (eq (car syn) :t-path)
      (let ((segs (second syn)))
        (when (and (rust-has-no-trait-p segs) (not (own-trait-at segs)))
          (no-such-trait syn segs t))))))

(defun generic-scope (item)
  "ITEM may have type parameters, as in <T: Display, F: Fn(T) -> T>, and a
where clause. Returns three values. ENV says what their names mean, to go on
*TYPE-ENV*: (:param \"T\") for T, and for F the function type, since a
parameter bounded by Fn or by Iterator stands for nothing else. PARAMS names
the parameters that stand for types still to be chosen. BOUNDS is what those
have to implement, a list of BOUND."
  (let ((made (and (boundp '*node-info*) (info item :instance-env)))
        (generics (getf (cdr item) :generics))
        (where (getf (cdr item) :where)))
    (cond
      (made (values made nil nil))      ; made from a template: the types are chosen
      ((and (null generics) (null where)) (values nil nil nil))
      (t
       (let ((clauses (append (loop for (name bounds) in generics
                                    when bounds collect (list (list :t-path (list name) nil) bounds))
                              where))
             (env '()) (params '()) (extras '()) (standing '()) (bounds '()))
         (flet ((bounds-on (name)
                  (loop for (subject syns) in clauses
                        when (simple-path-p subject name) append syns)))
           (loop for (name) in generics
                 do (cond ((standing-bound-p (bounds-on name)) (push name standing))
                          (t (push name params)
                             (push (cons name (list :param name)) env))))
           (dolist (name (reverse standing))
             (multiple-value-bind (ty extra)
                 (let ((*type-env* (append env *type-env*)))
                   (standing-type name (bounds-on name)))
               (push (cons name ty) env)
               (when extra (push extra extras))))
           (let ((*type-env* (append env *type-env*)))
             (loop for (subject-syn syns) in clauses
                   do (unless (or (simple-path-p subject-syn "Self")
                                  (cl:some (lambda (name) (simple-path-p subject-syn name)) standing))
                        (let* ((*scope-bounds* (append bounds *scope-bounds*))
                               (subject (resolve (resolve-type subject-syn))))
                          (dolist (syn syns)
                            (let ((bound (bound-from-syntax subject syn)))
                              (when bound (setf bounds (append bounds (list bound)))))))))))
         (values env (append (nreverse params) (nreverse extras)) bounds))))))

(defun type-syntax-string (syn)
  "The type SYN, which is syntax, as it was written, near enough: lifetimes
are gone by now, and so is which of `Fn`, `FnMut` and `FnOnce` a closure's
type said."
  (flet ((each (syns) (mapcar #'type-syntax-string syns)))
    (case (car syn)
      (:t-path (format nil "~{~A~^::~}~@[<~{~A~^, ~}>~]" (second syn) (each (third syn))))
      (:t-binding (format nil "~A = ~A" (second syn) (type-syntax-string (third syn))))
      (:t-ref (format nil "&~:[~;mut ~]~A" (second syn) (type-syntax-string (third syn))))
      (:t-tuple (format nil "(~{~A~^, ~}~:[~;,~])" (each (second syn)) (= (length (second syn)) 1)))
      (:t-slice (format nil "[~A]" (type-syntax-string (second syn))))
      (:t-array (format nil "[~A; _]" (type-syntax-string (second syn))))
      (:t-dyn (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" (third syn) (each (second syn))))
      (:t-qpath (format nil "<~A~@[ as ~A~]>::~A" (type-syntax-string (second syn))
                        (and (third syn) (type-syntax-string (third syn))) (fourth syn)))
      (:t-fn "Fn(..)")
      (:t-never "!")
      (t "_"))))

(defun generics-string (item)
  "\"<T: PartialOrd, U>\": the type parameters of ITEM as they were written."
  (let ((generics (getf (cdr item) :generics)))
    (if generics
        (format nil "<~{~A~^, ~}>"
                (loop for (name bounds) in generics
                      collect (format nil "~A~@[: ~{~A~^ + ~}~]" name
                                      (mapcar #'type-syntax-string bounds))))
        "")))

(defun gfn-string (gfn)
  "The signature of a generic function, for people to read."
  (let* ((sig (gfn-sig gfn))
         (plain (fsig-string sig))
         (name (fsig-name sig))
         (at (search name plain)))
    (concatenate 'string (subseq plain 0 (+ at (length name)))
                 (generics-string (gfn-item gfn))
                 (subseq plain (+ at (length name))))))

;;; ------------------------------------------------------------------
;;; Writing a template's types out for particular type arguments

(defun type-has-params-p (ty)
  (let ((ty (prune ty)))
    (and (consp ty)
         (or (member (car ty) '(:param :proj))
             (cl:some #'type-has-params-p (type-parts ty))))))

(defun await (bound)
  "BOUND will say what an associated type is, once more is known."
  (if (listp *awaited*)
      (push bound *awaited*)
      (note-use (make-use :bounds (list bound) :chosen t))))

(defun project (subject trait name)
  "The associated type NAME that SUBJECT's impl of TRAIT has. Over a type
parameter that is a (:proj ...) type; while SUBJECT is being inferred, an
inference variable, with a bound that will say what it is."
  (let ((subject (resolve subject)))
    (cond ((builtin-associated-type subject name trait))
          ((concrete-type-p subject)
           (or (associated-type subject name trait)
               (rust-error nil "cannot find the associated type `~A` of `~A`" name (type-string subject))))
          ((type-has-params-p subject) (list :proj subject (trait-sym trait) name))
          ((and (not (tv-p subject)) (associated-type subject name trait)))
          (t (let ((awaited (fresh)))
               (await (make-bound :subject subject :trait trait
                                  :args (mapcar (lambda (param) (declare (ignore param)) (fresh))
                                                (trait-params trait))
                                  :assoc (list (cons name awaited))))
               awaited)))))

(defun trait-of-associated-type (subject name where)
  "The trait whose associated type `SUBJECT::NAME` names: one that SUBJECT
is bound by, else the only trait with an associated type by that name."
  (let ((candidates
          (remove-duplicates
           (or (loop for bound in *scope-bounds*
                     when (and (equal (bound-subject bound) subject)
                               (member name (trait-assoc-types (bound-trait bound)) :test #'string=))
                       collect (bound-trait bound))
               (remove-if-not (lambda (trait) (member name (trait-assoc-types trait) :test #'string=))
                              (all-traits))))))
    ;; `Item` is `Iterator`'s for an iterator, and for anything else that is gone
    ;; through `IntoIterator`'s: the two are one type wherever both are there
    (let ((both (list (std-trait "Iterator") (std-trait "IntoIterator"))))
      (when (and (cdr candidates) (null (set-difference candidates both)))
        (setf candidates (list (if (eq (type-head (prune subject)) :iter)
                                   (first both)
                                   (second both))))))
    (when (cdr candidates)
      (rust-error where "ambiguous associated type `~A`: write `<~A as Trait>::~A`, with one of ~{`~A`~^, ~}"
                  name (type-string subject) name (mapcar #'trait-name candidates)))
    (first candidates)))

(defun projection (subject name trait &optional where)
  "What `T::NAME` (or `<T as TRAIT>::NAME`) means for the type SUBJECT. NIL
if it has no such associated type."
  (let ((subject (resolve subject)))
    (if (concrete-type-p subject)
        (associated-type subject name trait)
        (let ((trait (or trait (trait-of-associated-type subject name where))))
          (if trait
              (project subject trait name)
              (associated-type subject name nil))))))

(defun subst-params (ty bindings)
  "TY with each type parameter replaced by what BINDINGS, an alist, says it is."
  (let ((ty (prune ty)))
    (cond ((atom ty) ty)
          ((eq (car ty) :param)
           (let ((binding (assoc (second ty) bindings :test #'string=)))
             (if binding (cdr binding) ty)))
          ((eq (car ty) :proj)
           (project (subst-params (second ty) bindings) (get (third ty) 'trait) (fourth ty)))
          (t (map-type (lambda (part) (subst-params part bindings)) ty)))))

(defun subst-bound (bound bindings)
  (flet ((written (ty) (subst-params ty bindings)))
    (make-bound :subject (written (bound-subject bound))
                :trait (bound-trait bound)
                :args (mapcar #'written (bound-args bound))
                :assoc (loop for (name . ty) in (bound-assoc bound)
                             collect (cons name (written ty))))))

(defun subst-sig (sig bindings)
  "A copy of the signature SIG written out for BINDINGS. It has no Lisp function yet."
  (let ((copy (copy-fsig sig)))
    (flet ((written (ty) (subst-params ty bindings)))
      (setf (fsig-params copy) (mapcar #'written (fsig-params sig))
            (fsig-ret copy) (written (fsig-ret sig))
            (fsig-self-type copy) (and (fsig-self-type sig) (written (fsig-self-type sig)))
            (fsig-sym copy) nil
            (fsig-env copy) nil))
    copy))

(defun instance-env (env bindings)
  "The type names of a template's scope, ENV, for the types in BINDINGS."
  (loop for (name . ty) in env
        collect (cons name (if (stringp ty) ty (resolve (subst-params ty bindings))))))

;;; ------------------------------------------------------------------
;;; Generic structs and enums

(defun note-generic-definition (adt item changed)
  "ADT has just been declared by ITEM. If it is generic: what it takes to
make a struct from it later. CHANGED says an earlier definition was different."
  (let* ((sym (adt-sym adt))
         (old (get sym 'generic-definition)))
    (when (or old (adt-params adt))
      (push (lambda () (setf (get sym 'generic-definition) old)) *undo-log*)
      (setf (get sym 'generic-definition)
            (and (adt-params adt) (list item *crate*))))
    (when changed
      ;; the structs made from the old definition are not made from this one
      (let ((made (get sym 'adt-instances)))
        (when (and made (plusp (hash-table-count made)))
          (let ((saved (loop for args being the hash-keys of made using (hash-value instance)
                             collect (cons args instance))))
            (clrhash made)
            (push (lambda () (loop for (args . instance) in saved
                                   do (setf (gethash args made) instance)))
                  *undo-log*)))))))

(defun adt-type (adt)
  "The type of the values of ADT. For a generic definition, with type
arguments still to be inferred."
  (cond ((adt-instance-of adt) (cons :adt (adt-instance-of adt)))
        ((adt-params adt)
         (list* :adt (adt-sym adt)
                (mapcar (lambda (param) (declare (ignore param)) (fresh)) (adt-params adt))))
        (t (list :adt (adt-sym adt)))))

(defun located (adt variant)
  "ADT, and its VARIANT if there is one, as a path in an expression or a
pattern finds them: (values adt variant type). For a generic definition the
type has fresh type arguments, and ADT and VARIANT are a view for them."
  (let ((ty (adt-type adt)))
    (if (adt-params adt)
        (let ((view (adt-of ty)))
          (values view (and variant (nth (variant-index variant) (adt-variants view))) ty))
        (values adt variant ty))))

;;; Which of the types made from a generic definition are Copy.
;;;
;;; `#[derive(Clone, Copy)] struct Pair<T>` is Rust's way of writing `impl<T:
;;; Copy> Copy for Pair<T>`: a Pair is Copy where what it is a pair of is. An
;;; `impl` that is written out says what it says, and that may be less:
;;; `impl<T> Copy for Slot<T> {}` makes every Slot Copy, whatever it is a slot
;;; for, and `impl<V: Copy, L> Copy for Labelled<V, L> {}` asks nothing of L.
;;; So the definition says only that something made from it may be Copy
;;; (ADT-COPY-P), and of each thing made from it the question is asked here.

(defun copy-impls-of (def)
  "The `impl Copy`s written out for what is made from the definition DEF."
  (let ((copy (std-trait "Copy")))
    (and copy
         (remove-if-not (lambda (impl)
                          (let ((self (prune (timpl-self-type impl))))
                            (and (eq (type-head self) :adt) (eq (second self) (adt-sym def)))))
                        (trait-impls copy)))))

(defun phantom-data-p (def)
  "Is DEF the standard library's `PhantomData<T>`? That is Copy whatever T is."
  (and (string= (adt-name def) "PhantomData")
       (eq (second (get (adt-sym def) 'generic-definition)) *std-crate*)))

(defun copy-made-p (def args &optional (surely t))
  "Is what is made from the generic definition DEF for the type arguments
ARGS Copy? With SURELY, is it for certain, as far as ARGS are known. Without,
may it be, for all that is known of them: then the answer is no only where
something that has to be Copy never is (see NEVER-COPY-P)."
  (and (adt-copy-p def)
       (let ((copy (std-trait "Copy"))
             (impls (copy-impls-of def))
             (ty (list* :adt (adt-sym def) args)))
         (flet ((copy-p (ty) (if surely (copy-type-p ty) (not (never-copy-p ty)))))
           (or
            ;; by `derive`, which asks it of every type argument
            (and (or (null impls) (member "Copy" (adt-derives def) :test #'string=))
                 (or (phantom-data-p def) (every #'copy-p args)))
            ;; by an `impl` that is written out, which asks what its bounds do
            (let ((unknown (type-vars-in ty)))
              (cl:some
               (lambda (impl)
                 (let* ((bindings (fresh-bindings (timpl-params impl)))
                        (pattern (subst-params (timpl-self-type impl) bindings)))
                   (with-trial-unification
                     (and (unify pattern ty)
                          ;; (`impl Copy for Pair<u8> {}` says nothing of a Pair
                          ;; of what is not known yet)
                          (or (not surely) (every (lambda (v) (tv-p (prune v))) unknown))
                          (every (lambda (bound)
                                   (let ((subject (resolve (subst-params (bound-subject bound)
                                                                         bindings))))
                                     (cond ((eq (bound-trait bound) copy) (copy-p subject))
                                           ((not surely) t)
                                           (t (and (concrete-type-p subject)
                                                   (bound-holds-p subject (bound-trait bound)))))))
                                 (timpl-bounds impl))))))
               impls)))))
       t))

(defun make-view (def args)
  "The generic definition DEF with ARGS, which are not all known, for its
type parameters: what the checker looks at until they are."
  (let ((bindings (mapcar #'cons (adt-params def) args))
        (view (copy-adt def)))
    (flet ((fields (fields owner)
             (mapcar (lambda (field)
                       (let ((copy (copy-field field)))
                         (setf (field-type copy) (subst-params (field-type field) bindings)
                               (field-view copy) owner)
                         copy))
                     fields)))
      (setf (adt-view view) t
            (adt-instance-of view) (cons (adt-sym def) args)
            (adt-params view) nil
            (adt-copy-p view) (copy-made-p def args)
            (adt-fields view) (fields (adt-fields def) (list view))
            (adt-variants view)
            (mapcar (lambda (variant)
                      (let ((copy (copy-variant variant)))
                        (setf (variant-view copy) view
                              (variant-fields copy) (fields (variant-fields variant) (list view copy)))
                        copy))
                    (adt-variants def))))
    view))

(defvar *file-scheduled* nil
  "(file-compilation . table): what the RUST forms of the file that
COMPILE-FILE is compiling have defined so far.")

(defun file-compilation ()
  "Something that stays EQ for as long as COMPILE-FILE is compiling one file,
and differs the next time the same file is compiled. NIL if nothing is being
compiled to a file, or if that cannot be told."
  (and *compile-file-truename*
       (let ((info (find-symbol "*SOURCE-INFO*" "SB-C")))
         (and info (boundp info) (symbol-value info)))))

(defun scheduled-table ()
  "The table for *SCHEDULED*, when the Lisp being written has to stand on its
own. The RUST forms of one file share it: the file defines a `Pair<i32>` once."
  (let ((compilation (file-compilation)))
    (cond ((null compilation) (make-hash-table :test 'eq))
          ((eq (car *file-scheduled*) compilation) (cdr *file-scheduled*))
          (t (cdr (setf *file-scheduled* (cons compilation (make-hash-table :test 'eq))))))))

(defun schedule-p (made)
  "MADE was made from a template, perhaps by an earlier compilation. Does this
compilation still have to define it? It does once, if what it writes has to
stand on its own: the way every C++ object file carries the templates it uses."
  (and *scheduled*
       (not (gethash made *scheduled*))
       (setf (gethash made *scheduled*) t)))

(defun adt-instance (def args)
  "The struct or enum made from the generic definition DEF for the type
arguments ARGS, which are known in full."
  (let ((made (get (adt-sym def) 'adt-instances)))
    (or (let ((adt (and made (gethash args made))))
          (when (and adt (schedule-p adt))
            (push adt *new-adts*)
            (unless *declaring* (ensure-standard-impls adt)))
          adt)
        (destructuring-bind (item crate)
            (or (get (adt-sym def) 'generic-definition)
                (rust-error nil "`~A` is generic, but its definition is not known here: compile the ~
                                 source that defines it again" (adt-name def)))
          (check-instantiation-depth args (adt-name def))
          ;; A struct is made while compiling something, which then defines it,
          ;; or forgets it again. Made at any other time it would be neither.
          (unless (boundp '*node-info*)
            (error "clrust bug: `~A` would have to be made outside any compilation"
                   (type-string (list* :adt (adt-sym def) args))))
          (let* ((*crate* crate)
                 (*module* (getf (cdr item) :module))
                 (*block-uses* (getf (cdr item) :frames))
                 (*type-env* (mapcar #'cons (adt-params def) args))
                 (*self-type* nil)
                 (description (let ((description (adt-description item (cons (adt-sym def) args))))
                                ;; (in what is written down of it too: that is all
                                ;; that a Lisp which loads the compiled file has)
                                (setf (getf description :copy) (copy-made-p def args))
                                description))
                 (sym (getf description :sym))
                 (old (get sym 'adt))
                 (adt (register-adt description)))
            (push (lambda ()
                    (remhash args (get (adt-sym def) 'adt-instances))
                    (setf (get sym 'adt) old))
                  *undo-log*)
            (setf (adt-methods adt) (adt-methods def)
                  (adt-consts adt) (adt-consts def))
            (schedule-p adt)
            (push adt *new-adts*)
            (unless *declaring* (ensure-standard-impls adt))
            adt)))))

(defun adt-at (def args)
  "DEF, a generic definition, for the type arguments ARGS."
  (if (every #'concrete-type-p args)
      (adt-instance def (mapcar #'resolve args))
      (make-view def args)))

(defun ensure-standard-impls (adt)
  "ADT was made from a generic definition. Clone, PartialEq, Display and
their like are looked for at run time too, by whatever compares or prints a
value: so the impls that templates give ADT for those are made now."
  (let ((ty (adt-type adt)))
    (dolist (name '("Display" "Debug" "Clone" "PartialEq" "PartialOrd" "Ord" "Error" "Drop"))
      (trait-impls-for (std-trait name) ty))))

(defun view-object-p (x)
  (typecase x
    (adt (adt-view x))
    (variant (variant-view x))
    (field (field-view x))
    (cons (and (typep (car x) '(or field variant))
               (cl:some #'view-object-p x)))))

(defun instance-for-view (view node)
  (let ((ty (resolve (cons :adt (adt-instance-of view)))))
    (unless (concrete-type-p ty)
      (rust-error node "type annotations needed for `~A`" (type-string ty)))
    (adt-of ty)))

(defun concrete-object (x node)
  "X, which the checker noted about a generic struct or enum, for the struct
that its type arguments turned out to make."
  (typecase x
    (adt (if (adt-view x) (instance-for-view x node) x))
    (variant (let ((view (variant-view x)))
               (if view
                   (nth (variant-index x) (adt-variants (instance-for-view view node)))
                   x)))
    (field (destructuring-bind (&optional view variant) (field-view x)
             (cond ((null view) x)
                   (variant
                    (nth (field-index x)
                         (variant-fields (nth (variant-index variant)
                                              (adt-variants (instance-for-view view node))))))
                   (t (nth (field-index x) (adt-fields (instance-for-view view node)))))))
    (cons (mapcar (lambda (element) (concrete-object element node)) x))
    (t x)))

(defun settle-views ()
  "The body's types are known: what was noted about a `Pair<_>` becomes
what is true of the struct it turned out to be."
  (when (listp *view-infos*)
    (loop for (node . key) in *view-infos*
          do (setf (getf (gethash node *node-info*) key)
                   (concrete-object (info node key) node)))))

;;; ------------------------------------------------------------------
;;; Uses

(defstruct use
  template                              ; GFN, or TIMPL; NIL when there are only bounds to settle
  bindings                              ; alist: type parameter -> type
  node                                  ; where, for messages
  sig                                   ; of a GFN: the FSIG handed out
  impl                                  ; of a TIMPL: the impl handed out
  bounds                                ; BOUNDs not settled yet
  chosen)                               ; of a TIMPL: something of it is in use

(defun note-use (use)
  (when (listp *uses*) (push use *uses*))
  use)

(defun note-chosen (value &optional (depth 2))
  "VALUE is being noted about a node. An impl it leads to is in use."
  (typecase value
    (fsig (let ((use (fsig-use value)))
            (when use
              (setf (use-chosen use) t)
              ;; a method with type parameters of its own: its impl is in use too
              (let* ((template (use-template use))
                     (impl (and (gfn-p template) (gfn-impl template)))
                     (outer (and impl (timpl-use impl))))
                (when outer (setf (use-chosen outer) t))))))
    (timpl (let ((use (timpl-use value))) (when use (setf (use-chosen use) t))))
    (cons (when (plusp depth)
            (loop for tail on value
                  while (consp tail)
                  do (note-chosen (car tail) (1- depth))))))
  value)

(defun fresh-bindings (params)
  (mapcar (lambda (name) (cons name (fresh))) params))

(defun use-gfn (gfn node &key targs self (chosen t))
  "The signature of the generic function GFN for one use of it, at NODE: an
FSIG over inference variables that stand for its type parameters. TARGS are
the types a turbofish gave. With SELF, GFN is a method, wanted for a value of
that type: NIL if it is not a method of such a value. CHOSEN is false while it
is only one of the functions NODE may mean: noting it about a node chooses it."
  (let* ((bindings (fresh-bindings (gfn-params gfn)))
         (pattern (and (gfn-self-type gfn) (subst-params (gfn-self-type gfn) bindings))))
    (when (and self pattern)
      (unless (could-unify pattern self) (return-from use-gfn nil))
      (unify pattern self))
    (when targs
      (let ((declared (mapcar #'first (getf (cdr (gfn-item gfn)) :generics))))
        (when (> (length targs) (length declared))
          (rust-error node "`~A` takes ~D type argument~:P, but ~D ~:*~[were~;was~:;were~] given"
                      (gfn-name gfn) (length declared) (length targs)))
        (loop for given in targs
              for name in declared
              do (let ((binding (assoc name bindings :test #'string=)))
                   ;; one that stands for a closure is not there to be given
                   (when binding (must-unify node (cdr binding) given))))))
    (let* ((*awaited* '())
           (sig (subst-sig (gfn-sig gfn) bindings))
           (bounds (mapcar (lambda (bound) (subst-bound bound bindings)) (gfn-bounds gfn)))
           (use (make-use :template gfn :bindings bindings :node node :sig sig
                          :bounds (append bounds *awaited*) :chosen chosen)))
      (setf (fsig-use sig) use)
      (note-use use)
      sig)))

(defun settle-use (sig)
  "The arguments of a call to SIG have been checked: what the bounds of a
generic function say about the types, as far as that can be told yet."
  (let ((use (and (fsig-p sig) (fsig-use sig))))
    (when use
      (setf (use-chosen use) t)
      (settle-bounds-of use nil))))

;;; Inherent impls. The methods of a plain struct are FSIGs, one to a name.
;;; A generic struct may have several impls -- impl<T> Val<T>, impl Val<f32>
;;; -- so there a name has a list of FSIGs and GFNs, each for its own Self.

(defun inherent-candidates (adt name)
  (let ((found (gethash name (adt-methods adt))))
    (if (listp found) found (list found))))

(defun entry-self-type (entry)
  (etypecase entry
    (fsig (fsig-self-type entry))
    (gfn (gfn-self-type entry))))

(defun declare-inherent (adt name entry where)
  "ENTRY, an FSIG or a GFN, is the function NAME of an inherent impl of ADT."
  (let ((old (gethash name (adt-methods adt))))
    (cond ((and (null (adt-params adt)) (fsig-p entry))
           (note-signature-change old entry where)
           (set-table (adt-methods adt) name entry))
          (t
           (let* ((self (entry-self-type entry))
                  (others (remove-if (lambda (other)
                                       (when (equal (entry-self-type other) self)
                                         (when (gfn-p entry) (replace-template other entry where))
                                         t))
                                     (if (listp old) old (list old)))))
             (set-table (adt-methods adt) name (cons entry others)))))))

(defun inherent-method (ty name node &optional targs)
  "The function NAME that an inherent impl gives the type TY: an FSIG. When
it is generic, that is its signature for this one use, at NODE."
  (let* ((ty (prune ty))
         (def (and (eq (type-head ty) :adt) (find-adt (second ty)))))
    (when def
      (dolist (entry (inherent-candidates def name))
        (etypecase entry
          (fsig (cond ((null (adt-params def))
                       (check-member-privacy entry node name)
                       (return entry))
                      ((could-unify (fsig-self-type entry) ty)
                       (unify (fsig-self-type entry) ty)
                       (check-member-privacy entry node name)
                       (return entry))))
          (gfn (let ((sig (use-gfn entry node :targs targs :self ty)))
                 (when sig
                   (check-member-privacy entry node name)
                   (return sig)))))))))

;;; Trait impls

(defun bound-holds-p (subject trait)
  "Does SUBJECT, a type known in full, implement TRAIT?"
  (cond ((and (eq (type-head subject) :dyn) (member trait (trait-closure (second subject)))) t)
        ((trait-impls-for trait subject) t)
        ((builtin-implements-p subject trait) t)
        ((trait-std trait) (not (member (trait-name trait) *decidable-traits* :test #'string=)))
        (t nil)))

(defun builtin-only-p (ty)
  "Is TY, a type known in full, made of nothing but built-in types? Then no
impl block anywhere can be about it."
  (let ((ty (prune ty)))
    (cond ((atom ty) t)
          ((member (car ty) '(:adt :dyn :param :proj)) nil)
          (t (every #'builtin-only-p (type-parts ty))))))

(defun conversion-may-exist-p (subject bound bindings)
  "BOUND is on SUBJECT, a type known in full. Where it is `Into<X>` or
`From<X>` between built-in types, whether Rust has that conversion: no impl
can add one, so this much can be said for certain. True of any other bound."
  (let* ((trait (bound-trait bound))
         (name (trait-name trait))
         (arg (and (bound-args bound)
                   (resolve (subst-params (first (bound-args bound)) bindings)))))
    (or (not (trait-std trait))
        (not (member name '("Into" "From") :test #'string=))
        (null arg)
        (not (concrete-type-p arg))
        (not (builtin-only-p subject))
        (not (builtin-only-p arg))
        (and (if (string= name "Into")
                 (find-conversion subject arg)
                 (find-conversion arg subject))
             t))))

(defun bounds-may-hold-p (template bindings)
  "Could the bounds of TEMPLATE hold for BINDINGS, as far as those are known?"
  (or (> *bound-depth* 12)
      (let ((*bound-depth* (1+ *bound-depth*))
            (*awaited* '()))
        (every (lambda (bound)
                 (let ((subject (resolve (subst-params (bound-subject bound) bindings))))
                   (or (not (concrete-type-p subject))
                       (and (bound-holds-p subject (bound-trait bound))
                            (conversion-may-exist-p subject bound bindings)))))
               (timpl-bounds template)))))

(defun unmet-impl-bound (ty name)
  "No method called NAME was found for the type TY. If an `impl<T>` has one,
and is for types like TY, but asks of them something that TY does not have:
that impl's heading and the bound that fails, two strings."
  (dolist (trait (all-traits))
    (when (gethash name (trait-methods trait))
      (dolist (template (trait-impls trait))
        (when (timpl-params template)
          (let ((bindings (fresh-bindings (timpl-params template)))
                (failed nil))
            (with-trial-unification
              (when (unify (subst-params (timpl-self-type template) bindings) ty)
                (dolist (bound (timpl-bounds template))
                  (let ((subject (resolve (subst-params (bound-subject bound) bindings))))
                    (when (and (concrete-type-p subject)
                               (not (and (bound-holds-p subject (bound-trait bound))
                                         (conversion-may-exist-p subject bound bindings))))
                      (setf failed (bound-string (subst-bound bound bindings)))
                      (return))))))
            (when failed
              (return-from unmet-impl-bound (values (impl-heading template) failed)))))))))

(defun tentative-impl (template bindings pattern args)
  "TEMPLATE written out over BINDINGS, inference variables: an impl to look
at and to choose, whose functions get their Lisp names when the types are known."
  (let* ((*awaited* '())
         (impl (make-timpl :trait (timpl-trait template) :self-type pattern :args args
                           :explicit-args (timpl-explicit-args template)
                           :assoc (loop for (name . ty) in (timpl-assoc template)
                                        collect (cons name (subst-params ty bindings)))
                           :defaults (timpl-defaults template) :item (timpl-item template)
                           :env (timpl-env template) :crate (timpl-crate template)
                           :template template :bindings bindings))
         (use (make-use :template template :bindings bindings :impl impl)))
    (maphash (lambda (name entry)
               (setf (gethash name (timpl-methods impl))
                     (etypecase entry
                       (fsig (let ((copy (subst-sig entry bindings)))
                               (setf (fsig-use copy) use)
                               copy))
                       ;; a method with type parameters of its own: still a
                       ;; template, over those (see SETTLED-TEMPLATE)
                       (gfn (let ((copy (copy-gfn entry)))
                              (setf (gfn-sig copy) (subst-sig (gfn-sig entry) bindings)
                                    (gfn-bounds copy) (mapcar (lambda (bound) (subst-bound bound bindings))
                                                              (gfn-bounds entry))
                                    (gfn-self-type copy) pattern
                                    (gfn-impl copy) impl)
                              copy)))))
             (timpl-methods template))
    (maphash (lambda (name gvar)
               (let ((copy (copy-gvar gvar)))
                 (setf (gvar-type copy) (subst-params (gvar-type gvar) bindings)
                       (gvar-sym copy) nil
                       (gethash name (timpl-consts impl)) copy)))
             (timpl-consts template))
    (setf (use-bounds use) (append (mapcar (lambda (bound) (subst-bound bound bindings))
                                           (timpl-bounds template))
                                   *awaited*)
          (timpl-use impl) use)
    (note-use use)
    impl))

(defun impl-for-use (template self)
  "TEMPLATE is `impl<T> Trait for Wrapper<T>`. The impl to look at for the
type SELF: NIL if it cannot be SELF's; the impl made for SELF's types when
they are known; else one over inference variables (see TENTATIVE-IMPL)."
  (let* ((bindings (fresh-bindings (timpl-params template)))
         (pattern (subst-params (timpl-self-type template) bindings))
         (args (mapcar (lambda (arg) (subst-params arg bindings)) (timpl-args template)))
         (types nil)
         (narrows nil))
    (when self
      (let ((self-vars (type-vars-in self)))
        (unless (with-trial-unification
                  (and (unify pattern self)
                       (bounds-may-hold-p template bindings)
                       (progn
                         (setf types (mapcar (lambda (binding) (resolve (cdr binding))) bindings)
                               narrows (notevery (lambda (v) (tv-p (prune v))) self-vars))
                         t)))
          (return-from impl-for-use nil))))
    (cond ((and types (every #'concrete-type-p types))
           (impl-instance template types))
          (t
           ;; SELF says what the parameters are, as far as it is known itself
           (when (and self (not narrows)) (unify pattern self))
           (tentative-impl template bindings pattern args)))))

(defun impls-of (trait &optional self)
  "The impls of TRAIT that a lookup may choose from, for a value of the
type SELF when that is given. Each generic impl is there ready for use: see
IMPL-FOR-USE."
  (let ((impls (trait-impls trait)))
    (if (notany #'timpl-params impls)
        impls
        (loop for impl in impls
              for usable = (if (timpl-params impl) (impl-for-use impl self) impl)
              when usable collect usable))))

;;; ------------------------------------------------------------------
;;; Bounds

(defun arithmetic-trait-p (trait)
  "Is TRAIT one of the standard operator traits, Add or AddAssign and so on?"
  (and (trait-std trait)
       (let* ((name (trait-name trait))
              (end (- (length name) 6))
              (base (if (and (plusp end) (string= name "Assign" :start1 end)) (subseq name 0 end) name)))
         (loop for (nil (operator)) on *operator-traits* by #'cddr
                 thereis (string= operator base)))))

(defun builtin-bound-p (subject bound)
  "Is BOUND met by SUBJECT because of what it is, without an impl block?
Settles the associated types that follow from it."
  (let* ((trait (bound-trait bound))
         (name (trait-name trait))
         (arg (first (bound-args bound))))
    (when (and (trait-std trait)
               (cond ((builtin-implements-p subject trait) t)
                     ((arithmetic-trait-p trait)
                      (and (or (numeric-type-p subject) (eq subject :bool))
                           (or (null arg) (unify arg subject))))
                     ((string= name "Into") (and (find-conversion subject arg) t))
                     ((string= name "From") (and (find-conversion arg subject) t))
                     ((string= name "FromStr") (numeric-type-p subject))
                     ((string= name "Borrow") (lends-p subject arg))
                     (t nil)))
      (loop for (assoc-name . ty) in (bound-assoc bound)
            do (let ((theirs (or (builtin-associated-type subject assoc-name trait)
                                 (owned-type subject assoc-name trait))))
                 (when theirs (unify ty theirs))))
      t)))

(defun lends-p (subject target)
  "Does SUBJECT lend a TARGET, as `Borrow<TARGET>` has it of the library's
types, and of any type for itself? Settles what follows for the two types:
the numbers of a `Vec<{integer}>` that is to lend a `[u32]` are u32. NIL
where nothing here says that it does, which is not to say that it does not."
  (let ((subject (prune subject)) (target (prune target)))
    (flet ((lend (from) (and (could-unify from target) (unify from target))))
      (cond ((and (tv-p target) (eq (tv-kind target) :any)) nil) ; nothing says what is to be lent
            ;; what owns a slice, or a text, lends it
            ((and (eq (type-head target) :slice) (member (type-head subject) '(:vec :array)))
             (lend (list :slice (second subject))))
            ((member (cons subject target)
                     '((:string . :str) (:path-buf . :path) (:os-string . :os-str))
                     :test #'equal)
             t)
            ;; anything lends itself: and a reference, a Box and an Rc what they lead to
            ((lend subject))
            (t (let ((to (case (type-head subject)
                           (:ref (third subject))
                           (:box (second subject))
                           (t (pointee subject)))))
                 (and to (lend to))))))))

(defun bound-string (bound)
  (format nil "~A: ~A~@[<~{~A~^, ~}>~]" (type-string (bound-subject bound))
          (trait-name (bound-trait bound))
          (let ((args (bound-args bound)))
            ;; PartialEq<Self> is just PartialEq
            (and args
                 (not (equal (mapcar #'resolve args) (list (resolve (bound-subject bound)))))
                 (mapcar #'type-string args)))))

(defun use-description (use)
  (let ((template (use-template use)))
    (typecase template
      (gfn (format nil "`~A`" (gfn-name template)))
      (timpl (format nil "this impl of `~A`" (trait-name (timpl-trait template))))
      (t "this"))))

(defun solve-bound (bound use finally)
  "Is BOUND, which USE requires, met? Settles what follows for the types:
the trait's type arguments, its associated types. NIL while the type it is
about is not known well enough to say; an error if it is not met."
  (let ((subject (prune (bound-subject bound)))
        (trait (bound-trait bound))
        (node (use-node use)))
    (flet ((unmet ()
             (rust-error node "the trait bound `~A` is not satisfied; ~A requires it"
                         (bound-string bound) (use-description use))))
      (cond
        ((and (tv-p subject) (eq (tv-kind subject) :any)) nil)
        ((type-has-params-p subject) t) ; in a template's own declaration: taken on trust
        (t
         (let ((impls (remove-if-not
                       (lambda (impl)
                         (with-trial-unification
                           (and (unify (timpl-self-type impl) subject)
                                (every #'unify (timpl-args impl) (bound-args bound)))))
                       (impls-of trait subject))))
           (cond
             ((and impls (or (null (cdr impls)) finally))
              (let ((impl (first impls)))
                (unify (timpl-self-type impl) subject)
                (mapc #'unify (timpl-args impl) (bound-args bound))
                (note-chosen impl)
                (loop for (name . ty) in (bound-assoc bound)
                      do (let ((theirs (cdr (assoc name (timpl-assoc impl) :test #'string=))))
                           (when (and theirs (not (unify ty theirs)))
                             (rust-error node "type mismatch: `<~A as ~A>::~A` is `~A`, but ~A requires `~A`"
                                         (type-string subject) (trait-name trait) name
                                         (type-string theirs) (use-description use) (type-string ty)))))
                t))
             (impls nil)                ; several fit: more has to be known
             ((and (eq (type-head subject) :dyn) (member trait (trait-closure (second subject)))) t)
             ((builtin-bound-p subject bound) t)
             ((and (tv-p subject) (not finally)) nil) ; a literal may yet be a type that fits
             ;; `K: Borrow<Q>`: what Q is may yet be known, and then says more
             ((and (not finally) (eq trait (std-trait "Borrow"))
                   (let ((lent (prune (first (bound-args bound)))))
                     (and (tv-p lent) (eq (tv-kind lent) :any))))
              nil)
             ((trait-std trait)
              (if (member (trait-name trait) *decidable-traits* :test #'string=) (unmet) t))
             (t (unmet)))))))))

(defun settle-bounds-of (use finally)
  "Settle what can be settled of USE's bounds. True if any was."
  (let ((progress nil))
    (setf (use-bounds use)
          (remove-if (lambda (bound)
                       (when (solve-bound bound use finally) (setf progress t)))
                     (use-bounds use)))
    progress))

(defun settle-bounds ()
  "What the bounds of everything generic in use in this body say about its
types, as far as they say it yet."
  (when (listp *uses*)
    (loop while (let ((progress nil))
                  (dolist (use *uses* progress)
                    (when (and (use-chosen use) (use-bounds use) (settle-bounds-of use nil))
                      (setf progress t)))))))

;;; ------------------------------------------------------------------
;;; Making Lisp functions from templates

(defun instance-names (gfn types self)
  "For the function made from GFN for TYPES: its Rust path and its Lisp name."
  (let* ((item (gfn-item gfn))
         (fn-name (shown-name (getf (cdr item) :name)))
         ;; (what Lisp calls it after: see KEY-NAME)
         (lisp (lisp-name (key-name (getf (cdr item) :name))))
         (own (last types (gfn-own gfn))))
    (cond
      ((gfn-impl gfn)                   ; <Log as Visitor>::visit::<i32>, LOG.VISITOR.VISIT<I32>
       (values (format nil "~A::<~{~A~^, ~}>" (gfn-name gfn) (mapcar #'type-string own))
               (format nil "~A.~A<~{~A~^*~}>" (impl-name-prefix (gfn-impl gfn)) lisp
                       (mapcar #'type-key-name own))))
      (self
        (values (format nil "~A::~A~@[::<~{~A~^, ~}>~]" (type-string self) fn-name
                        (mapcar #'type-string own))
                (format nil "~A.~A~@[<~{~A~^*~}>~]" (type-own-name self) lisp
                        (mapcar #'type-key-name own))))
      (t                                ; orchard::graft::<i32>, GRAFT<I32> in the module's package
        (values (format nil "~A::<~{~A~^, ~}>" (getf (cdr item) :name) (mapcar #'type-string own))
                (format nil "~A<~{~A~^*~}>" lisp (mapcar #'type-key-name own)))))))

(defun member-package (self &optional gfn)
  "The package for the name of a function of the type SELF: the one that the
type's own name is in, for a struct or an enum. One that belongs to an impl
of a trait (GFN says) or to no type at all is named where it is written."
  (let ((self (and self (prune self))))
    (if (and (consp self) (eq (car self) :adt) (not (and gfn (gfn-impl gfn))))
        (symbol-package (second self))
        (here-package))))

(defun fn-instance (gfn types &key lenient where)
  "The function made from GFN for TYPES, the types of its parameters: an
FSIG. Made now if it is the first time, and then still to be compiled. WHERE
is what asks for it."
  (let ((made (gethash types (gfn-instances gfn))))
    (flet ((pending (item sig)
             (push (list :fn item sig gfn types lenient (and where (location-string where)))
                   *pending*)
             sig))
      (cond
        ((null made)
         (let* ((*crate* (gfn-crate gfn))
                (*scope-bounds* nil)
                (bindings (mapcar #'cons (gfn-params gfn) types))
                (env (instance-env (gfn-env gfn) bindings))
                (self (and (gfn-self-type gfn) (resolve (subst-params (gfn-self-type gfn) bindings))))
                (item (copy-ast (gfn-item gfn))))
           (check-instantiation-depth types (gfn-name gfn))
           (multiple-value-bind (path lisp) (instance-names gfn types self)
             (setf (info item :instance-env) env)
             ;; (what the template is written with means what it means
             ;; where the template is)
             (let ((sig (with-source-context ((gfn-source gfn))
                          (let ((*type-env* nil))
                            (make-signature item path
                                            (lisp-symbol lisp :function path item
                                                         :package (member-package self gfn))
                                            :self-type self)))))
               (set-table (gfn-instances gfn) types (cons sig item))
               (schedule-p sig)
               (pending item sig)))))
        ((schedule-p (car made)) (pending (cdr made) (car made)))
        (t (car made))))))

(defun impl-instance (template types &key lenient)
  "The impl made from TEMPLATE, `impl<T> Trait for Wrapper<T>`, for TYPES."
  (let* ((table (or (timpl-instances template)
                    (setf (timpl-instances template) (make-hash-table :test 'equal))))
         (made (gethash types table)))
    (cond
      ((null made)
       (let* ((*crate* (timpl-crate template))
              (*scope-bounds* nil)
              (*type-env* nil)
              (*self-type* nil)
              (bindings (mapcar #'cons (timpl-params template) types))
              (item (copy-ast (timpl-item template))))
         (check-instantiation-depth types (format nil "impl ~A" (trait-name (timpl-trait template))))
         (setf (info item :instance-env) (instance-env (timpl-env template) bindings)
               (info item :template) template)
         (with-source-context ((timpl-source template))
           (declare-trait-impl-shell item)
           (let ((impl (info item :impl)))
             (setf (timpl-bindings impl) bindings)
             ;; known before its functions are declared: they may mention it
             (set-table table types impl)
             (declare-trait-impl item)
             (setf (timpl-work impl) (impl-work impl item))
             (schedule-p impl)
             (push (list :impl impl lenient) *pending*)
             impl))))
      ((schedule-p made)
       (push (list :impl made lenient) *pending*)
       made)
      (t made))))

(defun forget-instance (entry)
  "ENTRY, of *PENDING*, will not be compiled after all: it was never made."
  (ecase (first entry)
    (:fn (destructuring-bind (item sig gfn types &rest more) (rest entry)
           (declare (ignore item sig more))
           (remhash types (gfn-instances gfn))))
    (:impl (let* ((impl (second entry))
                  (table (timpl-instances (timpl-template impl))))
             (when table (remhash (mapcar #'cdr (timpl-bindings impl)) table))))))

(defun forget-adt-instance (adt)
  (let ((made (get (first (adt-instance-of adt)) 'adt-instances)))
    (when made (remhash (rest (adt-instance-of adt)) made))))

(defun link-impl (tentative instance)
  "Give the functions of TENTATIVE, an impl over inference variables, the
Lisp names they have in INSTANCE, the impl those turned out to mean."
  (maphash (lambda (name sig)
             (let ((real (gethash name (timpl-methods instance))))
               (when (and (fsig-p sig) (fsig-p real))
                 (setf (fsig-sym sig) (fsig-sym real)))))
           (timpl-methods tentative))
  (maphash (lambda (name gvar)
             (let ((real (gethash name (timpl-consts instance))))
               (when real (setf (gvar-sym gvar) (gvar-sym real)))))
           (timpl-consts tentative)))

(defun settled-template (gfn node)
  "GFN may be a method of an impl that was looked at before its types were
known (see TENTATIVE-IMPL). Now they are: the same method of the impl they
turned out to mean, the one a Lisp function is made from."
  (let* ((impl (gfn-impl gfn))
         (template (and impl (timpl-template impl))))
    (if (and template (timpl-bindings impl))
        (let ((types (mapcar (lambda (binding) (resolve (cdr binding))) (timpl-bindings impl)))
              (name (getf (cdr (gfn-item gfn)) :name)))
          (unless (every #'concrete-type-p types)
            (rust-error node "type annotations needed: the type that `~A` is called on is not known in full"
                        name))
          (let ((real (gethash name (timpl-methods (impl-instance template types)))))
            (if (gfn-p real) real gfn)))
        gfn)))

(defun link-uses ()
  "The body's types are known. Every generic function used in it gets the
Lisp function for the types it was used with, which is made if need be."
  (when (listp *uses*)
    (dolist (use (reverse *uses*))
      (let ((template (use-template use))
            (types (mapcar (lambda (binding) (resolve (cdr binding))) (use-bindings use))))
        (etypecase template
          (null (settle-bounds-of use t))
          (gfn
           ;; (one that was only a candidate for what a call means is not in use)
           (when (use-chosen use)
           (let ((unknown (position-if-not #'concrete-type-p types))
                 (self (gfn-self-type template)))
             (when unknown
               (if (and self (eq (type-head self) :adt)
                        (< unknown (- (length (gfn-params template)) (gfn-own template))))
                   ;; a parameter of the impl: of the struct, then
                   (let ((type-name (adt-name (find-adt (second self)))))
                     (rust-error (use-node use)
                                 "type annotations needed: nothing here says what `~A` is in `~A`; ~
                                  give the value a type, as in `let x: ~A<..> = ..`, or say it in ~
                                  the path, as in `~A::<..>::~A(..)`"
                                 (nth unknown (gfn-params template)) (type-string self)
                                 type-name type-name (getf (cdr (gfn-item template)) :name)))
                   (rust-error (use-node use)
                               "type annotations needed: nothing here says what the type parameter `~A` of `~A` is; ~
                                say it with a turbofish, as in `~A::<..>(..)`, or give the result a type"
                               (nth unknown (gfn-params template)) (gfn-name template)
                               (getf (cdr (gfn-item template)) :name)))))
           (settle-bounds-of use t)
           (setf (fsig-sym (use-sig use))
                 (fsig-sym (fn-instance (settled-template template (use-node use)) types
                                        :where (use-node use))))))
          (timpl
           (when (and (every #'concrete-type-p types)
                      (if (use-chosen use)
                          (progn (settle-bounds-of use t) t)
                          (compiles-p (settle-bounds-of use t))))
             (link-impl (use-impl use) (impl-instance template types)))))))))

(defun replace-template (old new where)
  "NEW is taking the place of OLD, an earlier definition of the same generic
function. The functions made from OLD are made again from NEW, under the same
names: whatever calls them gets the new definition."
  (declare (ignore where))
  (when (and (gfn-p old) (gfn-p new)
             (equal (gfn-params old) (gfn-params new))
             (equal (gfn-self-type old) (gfn-self-type new)))
    (loop for types being the hash-keys of (gfn-instances old)
          do (compiles-p (fn-instance new types :lenient t)))))

(defun replace-impl-template (old new)
  "The same, when NEW is an impl that takes the place of OLD."
  (when (and (timpl-params new) (timpl-instances old)
             (equal (timpl-params old) (timpl-params new)))
    (loop for types being the hash-keys of (timpl-instances old)
          do (push (list new types old) *reinstantiate*))))

(defun replace-method-templates (old new)
  "NEW is an impl that takes the place of OLD. Its methods with type
parameters of their own take the place of OLD's: see REPLACE-TEMPLATE."
  (maphash (lambda (name entry)
             (let ((now (gethash name (timpl-methods new))))
               (when (and (gfn-p entry) (gfn-p now))
                 (replace-template entry now nil))))
           (timpl-methods old)))

(defun finish-generics ()
  "The last declaration phase. Impls made from templates that were redefined
are made again; and the structs made from generic definitions before this
compilation get the standard impls that its templates give them."
  (let ((*declaring* nil))
    (loop for (template types old) in (reverse *reinstantiate*)
          do (compiles-p
               (let ((before (gethash types (timpl-instances old)))
                     (now (impl-instance template types :lenient t)))
                 (when before (replace-method-templates before now)))))
    (let ((instances '()))
      (maphash (lambda (name adt)
                 (declare (ignore name))
                 (let ((made (and (adt-params adt) (get (adt-sym adt) 'adt-instances))))
                   (when made
                     (maphash (lambda (args instance) (declare (ignore args)) (push instance instances))
                              made))))
               (crate-types *crate*))
      (mapc #'ensure-standard-impls instances))))

;;; ------------------------------------------------------------------
;;; The standard library's traits, declared now that everything a
;;; declaration calls is loaded.

(declare-std-traits)

;;; And its generic types that are ordinary structs.

(defparameter *std-types-source* "
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct PhantomData<T>;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct Reverse<T>(pub T);

#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
struct Range<T> {
    pub start: T,
    pub end: T,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct RangeInclusive<T> {
    start: T,
    end: T,
    exhausted: bool,
}
"
  "The library's generic types that are ordinary structs. (What is not
ordinary about `Reverse<T>` is its order: see REVERSED-ORDER-FORM. And about
a range, see builtins-ranges.lisp.)")

(defun declare-std-types ()
  (let ((*crate* *std-crate*)
        (*node-types* (make-hash-table :test 'eq))
        (*node-info* (make-hash-table :test 'eq))
        (*undo-log* '())
        (*warnings* '())
        (*source-text* *std-types-source*)
        (*source-name* nil)
        (*line-offset* 0)
        (*macro-scope* '())
        (*macro-exports* '()))
    (let ((items (parse-program *std-types-source*)))
      (dolist (item items) (declare-adt-shell item))
      (dolist (item items)
        (let ((adt (install-adt item)))
          (setf (gethash (adt-name adt) *builtin-types*) adt))))
    (values)))

(declare-std-types)

;;; (a range shows itself as it is written)
(dolist (name '("Range" "RangeInclusive"))
  (setf (get (adt-sym (gethash name *builtin-types*)) 'debug-writer) 'write-range-debug))
