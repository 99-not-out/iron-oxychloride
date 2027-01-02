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
;;;; The body of a template is checked twice (docs/adr/0023). Where it is
;;;; defined, as it is written: a type parameter stands for itself, all that
;;;; is known of it is its bounds, and what the body calls on such a value is
;;;; decided there (DECIDE) and refused there if no bound promises it. And
;;;; when something is made from it, with the types it is made for: that
;;;; check takes the decisions, and is the one whose types the back end and
;;;; the checks of ownership read. The bounds are asked wherever it is used.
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
    (rust-error nil "reached the recursion limit while instantiating `~A<~{~A~^, ~}>`" what
                (mapcar #'type-string types))))

;;; ------------------------------------------------------------------
;;; The type parameters of an item

(defparameter *iterator-bounds* '("Iterator" "IntoIterator" "DoubleEndedIterator" "ExactSizeIterator"))

(defun simple-path-p (syn name)
  (and (eq (car syn) :t-path) (equal (second syn) (list name)) (null (third syn))))

(defun iterator-bound-p (bound)
  (and (eq (car bound) :t-path)
       ;; (the library's, and no trait of yours that has the name)
       (let ((name (library-trait-name (second bound))))
         (and name (member name *iterator-bounds* :test #'string=) t))))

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

(defun standing-bound-p (item name bounds)
  "Do BOUNDS, the bounds on the type parameter NAME of ITEM, make it a
closure or an iterator? What is only an `IntoIterator` is an iterator where a
fn is handed it, since it is made one where the fn is called (HANDED-ALONE-P);
and what the fn is handed in something else, or what a closure gives, `F: Fn(u8)
-> U, U: IntoIterator`, is a type like any other. So is one of which it is said what
it becomes, `T: IntoIterator<IntoIter = I>`: that is an I, and not just any
iterator."
  (cl:some (lambda (bound)
             (or (eq (car bound) :t-fn)
                 (range-bound-p bound)
                 (and (iterator-bound-p bound)
                      (not (becomes-what-is-said-p bound))
                      (or (eq (car item) :fn) (eq *crate* *std-crate*))
                      (or (not (eq (car item) :fn))
                          (string/= (library-trait-name (second bound)) "IntoIterator")
                          (handed-alone-p item name)))))
           bounds))

(defun plain-bounds (clauses names)
  "The bounds of CLAUSES, as GENERIC-SCOPE has them, that are on the type
parameters NAMES alone and can be told from what those mean."
  (loop for (subject syns) in clauses
        for name = (find-if (lambda (name) (simple-path-p subject (name-given-back name))) names)
        when name
          append (loop for syn in syns
                       for bound = (handler-case (bound-from-syntax (list :param name) syn)
                                     (rust-compile-error () nil))
                       when bound collect bound)))

(defun range-bound-p (syn)
  "Is SYN, a bound in the library's own text, `RangeBounds<T>`? What is given
where that is asked is no value of the type parameter's: it is the two ends
of a range, as they are written (see CHECK-ARG)."
  (and (eq *crate* *std-crate*)
       (eq (car syn) :t-path)
       (string= (car (last (second syn))) "RangeBounds")))

(defun standing-type (name bounds)
  "What the type parameter NAME stands for, when its BOUNDS make it a closure
or an iterator; or, in the library's own text, the ends of a range: of
indices, or of the keys of a map. The second value names the parameter that
the items of an iterator are, where the bound does not say."
  (dolist (bound bounds)
    (cond ((eq (car bound) :t-fn)
           (return (values (resolve (closure-type-among bound bounds)) nil)))
          ((range-bound-p bound)
           (let ((of (resolve (resolve-type (first (third bound))))))
             (return (if (eq of :usize) (list :range-bounds) (list :key-range of)))))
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
            (own nil) (name nil) (trait nil))
       (multiple-value-setq (own name) (trait-path segs))
       (setf trait (or own (and name (std-trait name))))
       (cond ((and (not own) (member name *marker-traits* :test #'equal)) nil)
             (trait
              (make-bound :subject subject :trait trait
                          :args (trait-arguments trait syn subject)
                          :assoc (let ((*self-type* (or *self-type* subject)))
                                   (loop for arg in (third syn)
                                         when (eq (car arg) :t-binding)
                                           collect (cons (second arg)
                                                         (resolve (resolve-type (third arg))))))))
             ;; (which is said: and then the bound says nothing here)
             (t (no-such-trait syn segs t (and name t))))))
    (t (rust-error syn "expected the name of a trait here"))))

(defun check-bound-names (item)
  "ITEM is a struct or an enum. What its type parameters are asked to
implement says nothing here: but a bound that neither Rust nor the program
has a trait by the name of is said to be that."
  (say-unknown-bounds (append (loop for (nil bounds) in (getf (cdr item) :generics) append bounds)
                              (loop for (nil bounds) in (getf (cdr item) :where) append bounds))))

(defun say-unknown-bounds (syns)
  "Say of each bound of SYNS that neither Rust nor the program has a trait by
the name of that it is that: rustc's E0405."
  (dolist (syn syns)
    (when (eq (car syn) :t-path)
      (let ((segs (second syn)))
        (multiple-value-bind (own name) (trait-path segs)
          (when (and (not own) (null name))
            (no-such-trait syn segs t nil)))))))

;;; A method with a type parameter T of its own is called where there is
;;; another T, one of whoever calls it: `fn moor<T: Berth>() -> T` calls
;;; `T::moored(line)`, which is declared `fn moored<T: Copy>(line: T) -> Self`.
;;; Written out for the call, with the caller's T for its Self, the two are both
;;; (:param "T"). So they are kept apart in two steps. While the signature is
;;; made, the method's own is called `T'` (KEPT-APART). Then the caller's is put
;;; behind an inference variable which is known to be it, and the method's own
;;; is given its name back (TOLD-APART); and what is filled in for the method's
;;; parameters is not filled in behind such a variable (SUBST-GIVEN).
;;;
;;; An impl may have a T of its own as well: `impl<T: Clone> Shelf for Row<T>`,
;;; whose Item is that T, of a trait with a `fn fold<T, F>(self, first: T, ..)`.
;;; The trait's own is `T'` in what the impl has of it, and stays so.

(defun name-kept-apart (item name)
  (if (and (eq item (car *kept-apart*)) (member name (cdr *kept-apart*) :test #'string=))
      (concatenate 'string name "'")
      name))

(defun name-given-back (name)
  "The type parameter NAME as the program writes it."
  (string-right-trim "'" name))

(defun parameter-written-p (written param)
  "Is PARAM, one of the parameters of a GFN, the one that is WRITTEN so?"
  (string= written (name-given-back param)))

(defun told-apart (ty names)
  "The type TY, made while NAMES were kept apart, with the two of each name
told from each other as USE-GFN does it."
  (let ((ty (prune ty)))
    (cond ((atom ty) ty)
          ((eq (car ty) :param)
           (let ((name (second ty)))
             (cond ((member name names :test #'string=)
                    (let ((given (fresh))) (setf (tv-ref given) ty) given))
                   ((member (name-given-back name) names :test #'string=)
                    (list :param (name-given-back name)))
                   (t ty))))
          (t (map-type (lambda (part) (told-apart part names)) ty)))))

(defun gfn-told-apart (gfn names)
  "GFN, whose signature was made while NAMES were kept apart."
  (flet ((told (ty) (told-apart ty names)))
    (let ((sig (gfn-sig gfn)))
      (setf (fsig-params sig) (mapcar #'told (fsig-params sig))
            (fsig-ret sig) (told (fsig-ret sig))
            (fsig-self-type sig) (told (fsig-self-type sig))
            (fsig-receiver sig) (and (fsig-receiver sig) (told (fsig-receiver sig)))
            (fsig-env sig) (loop for (name . ty) in (fsig-env sig)
                                 collect (cons name (if (stringp ty) ty (told ty))))
            (gfn-self-type gfn) (told (gfn-self-type gfn))
            (gfn-params gfn) (mapcar #'name-given-back (gfn-params gfn))
            (gfn-bounds gfn)
            (loop for bound in (gfn-bounds gfn)
                  collect (make-bound :subject (told (bound-subject bound))
                                      :trait (bound-trait bound)
                                      :args (mapcar #'told (bound-args bound))
                                      :assoc (loop for (name . ty) in (bound-assoc bound)
                                                   collect (cons name (told ty)))
                                      :origin (bound-origin bound)))))
    gfn))

(defun claims-of (item env self-type)
  "What ITEM asks of its type parameters and of `Self`, for *SCOPE-CLAIMS*. ENV
says what the names of the parameters mean."
  (flet ((claimed (name syns)
           (let ((subject (if (equal name "Self")
                              self-type
                              (cdr (assoc name env :test #'string=)))))
             (and subject (parameter-type-p subject)
                  (loop for syn in syns
                        when (eq (car syn) :t-path) collect (cons subject syn))))))
    (append (loop for (name syns) in (getf (cdr item) :generics)
                  append (claimed name syns))
            (loop for (subject syns) in (getf (cdr item) :where)
                  when (and (eq (car subject) :t-path) (null (cdr (second subject)))
                            (null (third subject)))
                    append (claimed (first (second subject)) syns)))))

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
       (let ((*scope-claims* *scope-claims*)
             (clauses (let ((all (append (loop for (name bounds) in generics
                                               when bounds
                                                 collect (list (list :t-path (list name) nil) bounds))
                                         where)))
                        ;; (what is asked of a name alone goes first, `S: Shelf`:
                        ;; a clause may speak of `S::Item` before the one that
                        ;; says which trait's `Item` that is)
                        (flet ((plain-p (clause)
                                 (let ((subject (first clause)))
                                   (and (eq (car subject) :t-path)
                                        (null (cdr (second subject)))
                                        (null (third subject))))))
                          (append (remove-if-not #'plain-p all) (remove-if #'plain-p all)))))
             (env '()) (params '()) (extras '()) (standing '()) (bounds '()))
         (flet ((bounds-on (name)
                  (loop for (subject syns) in clauses
                        when (simple-path-p subject name) append syns)))
           (setf env (const-entries generics #'fourth))
           (loop for (name nil nil const) in generics
                 do (cond ((standing-bound-p item name (bounds-on name)) (push name standing))
                          (t (let ((called (name-kept-apart item name)))
                               (when (and const (string/= called name))
                                 (push (cons (const-key called) (cdr (assoc (const-key name) env
                                                                            :test #'string=)))
                                       env))
                               (push called params)
                               (push (cons name (list :param called)) env)))))
           (setf *scope-claims* (append (claims-of item env *self-type*) *scope-claims*))
           (dolist (name (reverse standing))
             (multiple-value-bind (ty extra)
                 (let* ((*type-env* (append env *type-env*))
                        ;; (what the others are asked says what an `I::Item` is,
                        ;; in `P: FnMut(&I::Item) -> bool`)
                        (*scope-bounds* (append (plain-bounds clauses params) *scope-bounds*)))
                   (standing-type name (bounds-on name)))
               ;; (the `F: Fn(..)` of an impl is a parameter of it all the same;
               ;; in the library, where the impl has functions and no other)
               (when (and (eq (car item) :impl) (eq (type-head ty) :fn)
                          (or (not (eq *crate* *std-crate*))
                              (and (null params) (find :fn (getf (cdr item) :items) :key #'car))))
                 (setf ty (list :fn (second ty) (third ty) (fourth ty) name))
                 (push name extras))
               (push (cons name ty) env)
               (when extra (push extra extras))))
           (let ((*type-env* (append env *type-env*)))
             (loop for (subject-syn syns) in clauses
                   do (unless (or (and (simple-path-p subject-syn "Self")
                                       ;; (what the library's Iterator asks of the
                                       ;; iterator itself, `Self: Iterator<Item = &T>`)
                                       (not (and (eq *crate* *std-crate*)
                                                 (eq (type-head *self-type*) :iter))))
                                  (cl:some (lambda (name) (simple-path-p subject-syn name)) standing))
                        (let* ((*scope-bounds* (append bounds *scope-bounds*))
                               (subject (resolve (resolve-type subject-syn))))
                          (dolist (syn syns)
                            (let ((bound (bound-from-syntax subject syn)))
                              (when bound
                                (setf bounds (append bounds (list bound)
                                                     (known-from bound)))))))))))
         (values env (append (nreverse params) (nreverse extras)) bounds))))))

(defun known-from (bound &optional through)
  "What is known of the types of the trait that BOUND asks for, and of those
above it, since the traits say so themselves: of `N: Names`, where that is a
`trait Names: Iterator<Item: Display>`, the BOUND `N::Item: Display`; and what
follows from that in its turn, but for what the traits THROUGH have said."
  (let* ((trait (bound-trait bound))
         (subject (bound-subject bound))
         (args (bound-args bound)))
    (unless (member trait through)
      (append
       (loop for (subject-syn syns) in (getf (cdr (trait-item trait)) :known)
             append (let* ((*self-type* subject)
                           (*scope-bounds* (cons bound *scope-bounds*))
                           (*type-env* (append (and (= (length args) (length (trait-params trait)))
                                                    (trait-env trait args))
                                               *type-env*)))
                      (with-trait-scope (trait)
                        (let ((item (resolve (resolve-type subject-syn))))
                          (loop for syn in syns
                                for known = (bound-from-syntax item syn)
                                when known
                                  append (cons known (known-from known (cons trait through))))))))
       (loop for super in (trait-supers trait)
             unless (marker-bound-p super)
               append (let* ((*self-type* subject)
                             (*scope-bounds* (cons bound *scope-bounds*))
                             (*type-env* (append (and (= (length args) (length (trait-params trait)))
                                                      (trait-env trait args))
                                                 *type-env*)))
                        (with-trait-scope (trait)
                          (let ((above (super-trait trait super)))
                            (known-from (make-bound :subject subject :trait above
                                                    :args (trait-arguments above super subject))
                                        (cons trait through))))))))))

(defun value-syntax-string (expr)
  "The same of EXPR, which stands for a value among types."
  (case (car expr)
    (:path (format nil "~{~A~^::~}" (second expr)))
    (:lit-int (format nil "~D" (second expr)))
    (:lit-char (type-string (second expr)))
    (:lit-bool (if (second expr) "true" "false"))
    (t "_")))

(defun type-syntax-string (syn)
  "The type SYN, which is syntax, as it was written, near enough: lifetimes
are gone by now, and so is which of `Fn`, `FnMut` and `FnOnce` a closure's
type said."
  (flet ((each (syns) (mapcar #'type-syntax-string syns)))
    (case (car syn)
      (:t-path (format nil "~{~A~^::~}~@[<~{~A~^, ~}>~]" (second syn) (each (third syn))))
      (:t-binding (format nil "~A = ~A" (second syn) (type-syntax-string (third syn))))
      (:t-async (format nil "impl Future<Output = ~A>" (type-syntax-string (second syn))))
      (:t-ref (format nil "&~:[~;mut ~]~A" (second syn) (type-syntax-string (third syn))))
      (:t-ptr (format nil "*~:[const~;mut~] ~A" (second syn) (type-syntax-string (third syn))))
      (:t-tuple (format nil "(~{~A~^, ~}~:[~;,~])" (each (second syn)) (= (length (second syn)) 1)))
      (:t-slice (format nil "[~A]" (type-syntax-string (second syn))))
      (:t-array (format nil "[~A; ~A]" (type-syntax-string (second syn))
                        (value-syntax-string (third syn))))
      (:t-const (value-syntax-string (second syn)))
      (:t-dyn (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" (third syn) (each (second syn))))
      (:t-qpath (format nil "<~A~@[ as ~A~]>::~A" (type-syntax-string (second syn))
                        (and (third syn) (type-syntax-string (third syn))) (fourth syn)))
      (:t-fn "Fn(..)")
      (:t-never "!")
      (t "_"))))

(defun generics-string (item)
  "\"<T: PartialOrd, U>\": the type parameters of ITEM as they were written."
  (let ((generics (remove-if (lambda (generic) ; (written where it stands)
                               (eql 0 (search "impl " (first generic))))
                             (getf (cdr item) :generics))))
    (if generics
        (format nil "<~{~A~^, ~}>"
                (loop for (name bounds nil const) in generics
                      collect (if const
                                  (format nil "const ~A: ~A" name (type-syntax-string const))
                                  (format nil "~A~@[: ~{~A~^ + ~}~]" name
                                          (mapcar #'type-syntax-string bounds)))))
        "")))

(defun params-shown (adt)
  "The parameters of the generic definition ADT, each as it is shown: `T`,
`const N: usize`."
  (loop for (name nil nil const) in (getf (cdr (get (adt-sym adt) 'rust-item)) :generics)
        collect (if const (format nil "const ~A: ~A" name (type-syntax-string const)) name)))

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
             (closure-parameter-name ty)
             (cl:some #'type-has-params-p (type-parts ty))))))

(defun settled-type-p (ty)
  "Is TY known as far as it can be where a body is checked as written: no
inference variable left in it, though a type parameter may be?"
  (null (type-vars-in ty)))

(defun await-bound (bound)
  "BOUND will say what an associated type is, once more is known."
  (if (listp *awaited*)
      (push bound *awaited*)
      (note-use (make-use :bounds (list bound) :chosen t))))

(defun said-for-every-type (subject trait name args)
  "What the associated type NAME of SUBJECT, a type parameter or something of
one, is by an impl for every type that has what the impl asks, `impl<T: Text +
?Sized> AsText for T { type Out = T; }`: where SUBJECT is promised to have it,
and where nothing in scope promises that SUBJECT has TRAIT itself. As rustc
has it, a bound comes before an impl, and then no more is known than it says."
  (when (and (cl:some (lambda (impl) (eq (type-head (timpl-self-type impl)) :param))
                      (trait-impls trait))
             (notany (lambda (bound)
                       (member trait (trait-closure (list (trait-sym (bound-trait bound))))))
                     (bounds-on subject)))
    (let* ((*params-as-promised* t)
           (impls (candidate-impls subject trait args)))
      (when (and impls (null (rest impls))
                 (eq (implements subject trait args) :yes))
        ;; (as a type and not as a variable that is bound to it: what asked
        ;; may be on trial, and what is said here be kept all the same)
        (let ((said (associated-type subject name trait args)))
          (and said (resolve said)))))))

(defun project (subject trait name &optional args own)
  "The associated type NAME that SUBJECT's impl of TRAIT has: of TRAIT with
the type arguments ARGS, where those are known (`<I as SliceIndex<[T]>>::Output`).
Over a type parameter that is a (:proj ...) type; while SUBJECT is being
inferred, an inference variable, with a bound that will say what it is. OWN is
what the type is given itself, where whoever asks has still to give it that
(GIVEN-ITS-OWN): such a bound says it of the type with them."
  (let ((subject (resolve subject))
        (args (and (= (length args) (length (trait-params trait))) args)))
    (cond ((associated-type-by-nature subject name trait))
          ((concrete-type-p subject)
           (or (associated-type subject name trait args)
               ;; (which impl it is hangs on what a type parameter is)
               (and (cl:some #'type-has-params-p args)
                    (projection-type subject trait name args))
               ;; `&T::Target` in the signature of a use, of a T that is
               ;; known there and has not the trait: that is a bound of the
               ;; use which is not met, and is said as one, in rustc's words
               ;; and where the use is. Or the trait has type arguments that
               ;; are not known yet, and which impl it is hangs on them
               (and (or (listp *awaited*) (cl:some #'type-vars-in args))
                    (let ((awaited (fresh)))
                      (await-bound (make-bound :subject subject :trait trait
                                         :args (or args
                                                   (mapcar (lambda (param)
                                                             (declare (ignore param))
                                                             (fresh))
                                                           (trait-params trait)))
                                         :assoc (list (cons name awaited)) :own own))
                      awaited))
               (rust-error nil "cannot find the associated type `~A` of `~A`" name (type-string subject))))
          ;; (where what the trait is asked with is still being inferred, that
          ;; is waited for: `rows.join(between)`, of rows of a `Vec<T>`)
          ((and (type-has-params-p subject) (notany #'type-vars-in args))
           ;; (a type with a parameter in it may have an impl that is for
           ;; whatever the parameter is, and that says: a `Box<Link<T>>` is a
           ;; `Deref` to a `Link<T>`)
           (or (if (member (type-head subject) '(:param :proj))
                   (or (said-by-bound subject trait name args)
                       (said-for-every-type subject trait name args))
                   (associated-type subject name trait args))
               ;; (what anything turns into is an iterator, whatever it is)
               (and (eq trait (std-trait "IntoIterator")) (string= name "IntoIter")
                    (list :iter (projection subject "Item" trait)))
               (projection-type subject trait name args)))
          ((and (not (tv-p subject)) (associated-type subject name trait args)))
          (t (let ((awaited (fresh)))
               (await-bound (make-bound :subject subject :trait trait
                                  :args (or args
                                            (mapcar (lambda (param) (declare (ignore param)) (fresh))
                                                    (trait-params trait)))
                                  :assoc (list (cons name awaited)) :own own))
               awaited)))))

(defun trait-claimed (subject name)
  "The trait with an associated type NAME that the item which is being read asks
of SUBJECT, a type parameter, and what it gives the trait for type arguments: in
`T: Fits<T::Output> + Sizes` that is Sizes. The traits above one that is asked
come after those that are. NIL if there is none."
  (let ((claims (loop for claim in *scope-claims*
                      for (of . syn) = claim
                      for trait = (and (equal of subject)
                                       (multiple-value-bind (own known) (trait-path (second syn))
                                         (or own (and known (std-trait known)))))
                      when trait collect (cons trait claim))))
    (flet ((has-it (trait) (member name (trait-assoc-types trait) :test #'string=)))
      (loop for (trait . claim) in claims
            when (has-it trait)
              do (return-from trait-claimed
                   (values trait
                           ;; (of itself a bound says nothing)
                           (let ((*scope-claims* (remove claim *scope-claims*)))
                             (and (trait-params trait)
                                  (handler-case (trait-arguments trait (cdr claim) subject)
                                    (rust-compile-error () nil)))))))
      (loop for (trait) in claims
            for above = (find-if #'has-it (trait-closure (list (trait-sym trait))))
            when above return above))))

(defun trait-of-associated-type (subject name where)
  "The trait whose associated type `SUBJECT::NAME` names: one that SUBJECT
is bound by, else the only trait with an associated type by that name. The
second value is what the bound gives the trait for type arguments, where it
is a bound that says."
  (let* ((bounds (bounds-on subject))
         (claimed nil)
         (claimed-args nil)
         (candidates
           (flet ((has-it (trait) (member name (trait-assoc-types trait) :test #'string=)))
             (remove-duplicates
              (or (loop for bound in bounds
                        when (has-it (bound-trait bound))
                          collect (bound-trait bound))
                  (when (setf (values claimed claimed-args) (trait-claimed subject name))
                    (list claimed))
                  ;; (one of a trait that is above what it is bound by: a
                  ;; `D: DerefMut` has a `D::Target`, which is Deref's)
                  (loop for bound in bounds
                        append (remove-if-not
                                #'has-it
                                (trait-closure (list (trait-sym (bound-trait bound))))))
                  ;; (where a trait is read, `Self` has what the traits above
                  ;; that one have, whatever it stands for)
                  (and *trait-read* (consp where) (eq (car where) :t-path)
                       (equal (first (second where)) "Self")
                       (remove-if-not #'has-it (trait-closure (list (trait-sym *trait-read*)))))
                  ;; (what an iterator yields is Iterator's `Item`, whatever
                  ;; trait of the program's has an `Item` as well)
                  (and (eq (type-head (prune subject)) :iter)
                       (has-it (std-trait "Iterator"))
                       (list (std-trait "Iterator")))
                  (remove-if-not #'has-it (all-traits)))))))
    ;; (`I::Item` of a trait's, read for an impl in which I is a Range: what is
    ;; asked of I is not at hand, and is one of those that a Range has)
    (when (and (cdr candidates) (concrete-type-p subject))
      (setf candidates (or (remove-if-not (lambda (trait) (may-implement-p subject trait)) candidates)
                           candidates)))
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
    (let ((by (find (first candidates) bounds :key #'bound-trait)))
      (values (first candidates)
              (cond (by (bound-args by))
                    (claimed claimed-args)
                    ;; (of a trait above a bound, what the traits on the way
                    ;; give it: `C: IndexMut<usize>` is an `Index<usize>`)
                    ((and bounds (first candidates))
                     (let* ((*promises* *promises*)
                            (above (first (promised-impls (first candidates) subject))))
                       (and above (timpl-args above)))))))))

(defun promised-projection (subject name trait args)
  "What `<SUBJECT as TRAIT<ARGS>>::NAME` is where SUBJECT is no type
parameter itself, and it or ARGS has one in it, `<u8 as TryFrom<T>>::Error`
or `<[T] as Join<S>>::Output`, and a bound in scope asks just that of
SUBJECT: what the bound says it is, or else itself and no more, since which
impl that is depends on the parameter. NIL where no bound in scope does."
  (when (and trait args (find-if #'type-has-params-p args)
             (not (member (type-head subject) '(:param :proj))))
    (let* ((args (mapcar #'resolve args))
           (bound (find-if (lambda (bound)
                             (and (eq (bound-trait bound) trait)
                                  (equal (bound-subject bound) subject)
                                  (equal (bound-args bound) args)))
                           *scope-bounds*)))
      (when (and bound (member name (trait-assoc-types trait) :test #'string=))
        (or (cdr (assoc name (bound-assoc bound) :test #'string=))
            (projection-type subject trait name args))))))

(defun projection (subject name trait &optional where args own)
  "What `T::NAME` (or `<T as TRAIT>::NAME`) means for the type SUBJECT. NIL
if it has no such associated type. ARGS: the type arguments that were
written for TRAIT, where it was written with some; and OWN, those that were
written for NAME, `T::NAME<u8>`."
  (let ((type (projection-of subject name trait where args own)))
    (and type (given-its-own type name own))))

(defun projection-of (subject name trait where args own)
  "The same, of a NAME that has still to be given OWN."
  (let ((subject (resolve subject)))
    (or (promised-projection subject name trait args)
        (if (concrete-type-p subject)
            (or (multiple-value-bind (trait args) (and where (not trait) (projected-by where))
                  (and trait (associated-type subject name trait args)))
                (associated-type subject name trait args))
            (multiple-value-bind (trait args)
                (if trait
                    (values trait args)
                    (multiple-value-bind (trait args) (trait-of-associated-type subject name where)
                      (when (and trait where (parameter-type-p subject))
                        (note-projected-by where trait args))
                      (values trait args)))
              (if trait
                  (project subject trait name args own)
                  (associated-type subject name nil)))))))

(defvar *subst-given* nil
  "True while the signature of a template is written out for one use of it.
What an inference variable in it is known to be is then a type of whoever uses
it, in which a type parameter is not the template's: see KEPT-APART.")

(defun subst-params (ty bindings)
  "TY with each type parameter replaced by what BINDINGS, an alist, says it is."
  (let ((given (and *subst-given* (tv-p ty)))
        (ty (prune ty)))
    (cond ((or given (atom ty)) ty)
          ((eq (car ty) :param)
           (let ((binding (assoc (second ty) bindings :test #'string=)))
             (if binding (cdr binding) ty)))
          ((assoc (closure-parameter-name ty) bindings :test #'equal)
           (cdr (assoc (closure-parameter-name ty) bindings :test #'equal)))
          ((eq (car ty) :proj)
           (flet ((filled-in (args) (mapcar (lambda (arg) (subst-params arg bindings)) args)))
             (let ((own (filled-in (sixth ty))))
               (given-its-own (project (subst-params (second ty) bindings) (get (third ty) 'trait)
                                       (fourth ty) (filled-in (fifth ty)) own)
                              (fourth ty) own))))
          (t (map-type (lambda (part) (subst-params part bindings)) ty)))))

(defun subst-bound (bound bindings)
  (flet ((written (ty) (subst-params ty bindings)))
    (make-bound :subject (written (bound-subject bound))
                :trait (bound-trait bound)
                :args (mapcar #'written (bound-args bound))
                :assoc (loop for (name . ty) in (bound-assoc bound)
                             collect (cons name (written ty)))
                :origin (or (bound-origin bound) bound))))

(defun subst-sig (sig bindings)
  "A copy of the signature SIG written out for BINDINGS. It has no Lisp function yet."
  (let ((copy (copy-fsig sig)))
    (flet ((written (ty) (subst-params ty bindings)))
      (setf (fsig-params copy) (mapcar #'written (fsig-params sig))
            (fsig-ret copy) (written (fsig-ret sig))
            (fsig-self-type copy) (and (fsig-self-type sig) (written (fsig-self-type sig)))
            (fsig-receiver copy) (and (fsig-receiver sig) (written (fsig-receiver sig)))
            (fsig-asks copy) (mapcar (lambda (bound) (subst-bound bound bindings))
                                     (fsig-asks sig))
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

(defun type-arguments (def args)
  "Those of ARGS, what is given to the parameters of the generic definition
DEF, that are for type parameters."
  (let ((consts (adt-const-types (adt-sym def))))
    (if consts
        (loop for arg in args for const in consts unless const collect arg)
        args)))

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
                 (or (phantom-data-p def)
                     (every #'copy-p (type-arguments def args))))
            ;; by an `impl` that is written out, which asks what its bounds do
            (let ((unknown (type-vars-in ty)))
              (cl:some
               (lambda (impl)
                 (let* ((bindings (impl-bindings impl))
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
                                                   (may-implement-p subject (bound-trait bound)))))))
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
                               (field-owner copy) (and (null (rest owner)) view)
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
                 (*type-env* (append (mapcar #'cons (adt-params def) args)
                                     (const-entries (getf (cdr item) :generics) #'fourth)))
                 (*self-type* (list* :adt (adt-sym def) args))
                 (description (let ((description
                                      (handler-bind
                                          ;; (a place in the library's text is none in the program's)
                                          ((rust-compile-error
                                             (lambda (e)
                                               (when (and (eq crate *std-crate*) (compile-error-line e))
                                                 (rust-error nil "~A" (compile-error-message e))))))
                                        (adt-description item (cons (adt-sym def) args)))))
                                ;; (in what is written down of it too: that is all
                                ;; that a Lisp which loads the compiled file has)
                                (setf (getf description :copy) (copy-made-p def args))
                                (with-copier description item)))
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
  (if (and (every #'concrete-type-p args)
           ;; (nothing is made while a body is only checked as written)
           (or (not *as-written*)
               (let ((made (get (adt-sym def) 'adt-instances)))
                 (and made (gethash (mapcar #'resolve args) made)))))
      (adt-instance def (mapcar #'resolve args))
      (make-view def args)))

(defun want-library-type (adt)
  "ADT is a type that the library declares in full and that takes no type
arguments, `FpCategory`, and something is compiled that has to do with it. As
one made for some type arguments is, it is defined with the program that is the
first to use it, and in every file that has to stand on its own."
  (when (and (boundp '*node-info*) (not *declaring*) (not *as-written*)
             (not (member adt *new-adts*))
             (if *scheduled*
                 (schedule-p adt)
                 (not (sb-ext:valid-type-specifier-p (adt-sym adt)))))
    (push adt *new-adts*)))

(defun ensure-standard-impls (adt)
  "ADT was made from a generic definition. Clone, PartialEq, Display and
their like are looked for at run time too, by whatever compares or prints a
value: so the impls that templates give ADT for those are made now."
  (standard-impls-for (adt-type adt)))

(defun standard-impls-for (ty)
  "Make the impls that templates give the type TY of the traits that the
runtime goes by: see ENSURE-STANDARD-IMPLS."
  (dolist (name '("Display" "Debug" "Clone" "PartialEq" "PartialOrd" "Ord" "Hash" "Error" "Drop"
                  "LowerHex" "UpperHex" "Binary" "Octal" "LowerExp" "UpperExp" "fmt::Write"
                  "Read" "BufRead" "Write" "Seek"))
    (trait-impls-for (std-trait name) ty)))

(defun view-object-p (x)
  (typecase x
    (adt (adt-view x))
    (variant (variant-view x))
    (field (field-view x))
    (cons (and (typep (car x) '(or field variant))
               (cl:some #'view-object-p x)))))

(defun instance-for-view (view node)
  (let ((ty (resolve (cons :adt (adt-instance-of view)))))
    (cond ((concrete-type-p ty) (adt-of ty))
          ;; (a `Pair<T>` in a body that is checked as written is known as
          ;; far as it can be, and stays what it is: nothing is made of it)
          ((and *as-written* (settled-type-p ty)) view)
          (t (rust-error node "type annotations needed for `~A`" (type-string ty))))))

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
  chosen                                ; of a TIMPL: something of it is in use
  failed                                ; a bound of it is not met, and that has been said
  said-at                               ; where that is said, if not where NODE has it
  notes)                                ; what is said after it, of a bound that is not met

(defun note-use (use)
  (when (listp *uses*) (push use *uses*))
  use)

(defun impl-as-written (impl)
  "The impl of the table that IMPL, one that is ready for use, was made from."
  (if (timpl-use impl) (use-template (timpl-use impl)) impl))

(defun note-chosen (value &optional (depth 2))
  "VALUE is being noted about a node. An impl it leads to is in use."
  (typecase value
    (fsig (let ((use (fsig-use value)))
            (want-held-back value)
            (when use
              (setf (fsig-called value) t)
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

(defun fresh-bindings (params &optional env)
  "An inference variable for each of the type parameters PARAMS, whose names
mean what ENV says."
  (bind-closures (mapcar (lambda (name) (cons name (fresh))) params) env))

(defun bind-closures (bindings env)
  "BINDINGS, of which each that stands for the `F: Fn(..)` of an impl is a
variable that knows what it has to be called as. ENV has what that is."
  (loop for binding in bindings
        for ty = (cdr (assoc (car binding) env :test #'string=))
        do (when (and (consp ty) (closure-parameter-name ty))
             (setf (tv-called (cdr binding))
                   (subst-params (list :fn (second ty) (third ty) (fourth ty)) bindings))))
  bindings)

(defun impl-bindings (impl)
  "The same for the type parameters of IMPL. One that is not `?Sized` is of a
type that has a size: `impl<T: Shape> Shape for Box<T>` is not for a `Box<dyn
Shape>`, whose methods are those of the object that is in it."
  (let ((unsized (timpl-unsized impl)))
    (bind-closures
     (mapcar (lambda (name)
               (cons name (fresh :any (not (or (eq unsized t) (member name unsized :test #'string=))))))
             (timpl-params impl))
     (timpl-env impl))))

(defun written-arguments (node)
  "The types and values that NODE, a use of a function, gives it, as written."
  (case (car node)
    (:path (third node))
    (:qpath (fifth node))
    (:method-call (fourth node))
    (:call (written-arguments (second node)))))

(defun hint-closures (bounds)
  "BOUNDS are asked of the types of one use of a generic function. Where one is
of a trait of the program's that has an impl for whatever can be called in some
way, `impl<A, B, F: Fn(A) -> Option<B>> Step<A, B> for F`, a closure may be what
is given, or a type that has the trait by another impl. So nothing is asked of
the type: but a closure that is written there is checked as that impl has it."
  (dolist (bound bounds)
    (let* ((subject (prune (bound-subject bound)))
           (trait (bound-trait bound))
           (impl (and (tv-p subject) (not (tv-called subject)) (not (trait-std trait))
                      (find-if (lambda (impl) (closure-parameter-name (timpl-self-type impl)))
                               (trait-impls trait)))))
      (when impl
        (let* ((theirs (impl-bindings impl))
               (args (mapcar (lambda (arg) (subst-params arg theirs)) (timpl-args impl)))
               (self (cdr (assoc (closure-parameter-name (timpl-self-type impl)) theirs
                                 :test #'string=))))
          (when (and (= (length args) (length (bound-args bound)))
                     (every #'could-unify args (bound-args bound)))
            (mapc #'unify args (bound-args bound))
            (setf (tv-hinted subject) (tv-called self))))))))

(defun use-gfn (gfn node &key targs self (chosen t))
  "The signature of the generic function GFN for one use of it, at NODE: an
FSIG over inference variables that stand for its type parameters. TARGS are
the types a turbofish gave. With SELF, GFN is a method, wanted for a value of
that type: NIL if it is not a method of such a value. CHOSEN is false while it
is only one of the functions NODE may mean: noting it about a node chooses it."
  (let* ((bindings (fresh-bindings (gfn-params gfn) (gfn-env gfn)))
         (pattern (and (gfn-self-type gfn)
                       (let ((*subst-given* t)) (subst-params (gfn-self-type gfn) bindings)))))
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
              for i from 0
              do (let ((binding (assoc name bindings :test #'parameter-written-p))
                       (syn (nth i (written-arguments node)))
                       (const (cdr (assoc (const-key name) (gfn-env gfn) :test #'string=))))
                   ;; one that stands for a closure is not there to be given,
                   ;; nor is one that stands for an iterator: but what that is
                   ;; an iterator of is
                   (if binding
                       (must-unify node (cdr binding)
                                   ;; (now that it is known what it is for)
                                   (if (and syn (or const (const-value-p given) (value-named-by syn)))
                                       (argument-for syn const)
                                       given))
                       (let ((standing (cdr (assoc name (gfn-env gfn) :test #'string=))))
                         (when (and (eq (type-head standing) :iter) (not (tv-p (prune given))))
                           (let ((item (associated-type given "Item" (std-trait "Iterator"))))
                             (when item
                               (must-unify node
                                           (let ((*subst-given* t))
                                             (subst-params (second standing) bindings))
                                           item))))))))))
    (let* ((*awaited* '())
           (sig (let ((*subst-given* t)) (subst-sig (gfn-sig gfn) bindings)))
           (bounds (let ((*subst-given* t))
                     (mapcar (lambda (bound) (subst-bound bound bindings)) (gfn-bounds gfn))))
           (use (make-use :template gfn :bindings bindings :node node :sig sig
                          :bounds (append bounds *awaited*) :chosen chosen)))
      (setf (fsig-use sig) use)
      (hint-closures bounds)
      ;; (one of the library's that has no body: the form that this call is)
      (when (gfn-emit gfn)
        (when (range-kind pattern) (note-range-struct pattern))
        (setf (fsig-emit sig) (emitter-for-use gfn bindings pattern node)))
      (note-use use)
      sig)))

(defun settle-by-receiver (sig)
  "A method is about to be given its arguments: SIG, its signature for this
call. What its bounds say of them, now that what it is called on is known, is
known to rustc before it looks at one: `[String]: Join<_>` has one impl, so
that `words.join(&between)` wants a `&str`, and a `&String` will do."
  (let ((use (fsig-use sig)))
    (when use
      (setf (use-bounds use)
            (remove-if (lambda (bound)
                         (and (cl:some #'type-vars-in (bound-args bound))
                              ;; (a number that has still to be given a type is
                              ;; known to be a number, and of what one lends
                              ;; there is no doubt: `ours.contains(x)`)
                              (notany (lambda (v) (eq (tv-kind v) :any))
                                      (type-vars-in (bound-subject bound)))
                              (may-implement-p (bound-subject bound) (bound-trait bound)
                                               (bound-args bound))
                              (solve-bound bound use nil)))
                       (use-bounds use))))))

(defun settle-bounds-of-self (sig)
  "SIG is a function of a trait's, called by a path, and what it is called on
has been checked: what the trait asks of that is said now where nothing that
is still to be known can make it so."
  (let ((use (fsig-use sig)))
    (when use
      (setf (use-bounds use)
            (remove-if (lambda (bound)
                         (and (eq (implements (bound-subject bound) (bound-trait bound)
                                              (bound-args bound))
                                  :no)
                              (solve-bound bound use nil)))
                       (use-bounds use))))))

(defun settle-for-closure (node param)
  "A closure is about to be checked, for a parameter of the type PARAM of the
call NODE. What the closure is given may be what a type that is known by now
has: the `M::Found` of a `fn each<M: Finder, F: FnMut(&M::Found)>(m: M, f: F)`."
  (let* ((open (and (eq (type-head (prune param)) :fn)
                    (mapcan #'type-vars-in (second (prune param)))))
         (use (and open (listp *uses*) (find node *uses* :key #'use-node))))
    (when use
      (setf (use-bounds use)
            (remove-if (lambda (bound)
                         (and (null (type-vars-in (bound-subject bound)))
                              (cl:some (lambda (said) (intersection open (type-vars-in (cdr said))))
                                       (bound-assoc bound))
                              (solve-bound bound use nil)))
                       (use-bounds use))))))

(defun settle-by-wanted (sig expected)
  "SIG is the signature of a call whose arguments have been checked, of a
function of the library's. Where nothing says yet what it gives, `fn
collect<B: FromIterator<..>>(self) -> B`, that is what is wanted of the call,
EXPECTED, if that is known: and what the bounds say then is known as well."
  (let ((made (prune (fsig-ret sig)))
        (wanted (and expected (prune expected))))
    (when (and wanted (tv-p made) (eq (tv-kind made) :any)
               (not (tv-p wanted))
               ;; (what is behind a reference to one of these is lent as one,
               ;; and is made as something else)
               (not (or (eq wanted :str) (member (type-head wanted) '(:slice :dyn)))))
      (unify made wanted)
      (settle-use sig))))

(defun settle-use (sig)
  "The arguments of a call to SIG have been checked: what the bounds of a
generic function say about the types, as far as that can be told yet."
  (let ((use (and (fsig-p sig) (fsig-use sig))))
    (when use
      (setf (use-chosen use) t)
      (settle-bounds-of use nil))))

;;; A method that a trait provides may ask more of `Self` than the trait
;;; does, in a `where` of its own: `fn strained(&self) -> u32 where Self:
;;; Laden { .. }`. It is there for the types that meet that. For an impl of
;;; another type nothing is made (INSTANTIATE-DEFAULTS), and to call it there,
;;; or to name it, is rustc's E0277.

(defun unmet-of (bounds)
  "The first of BOUNDS that its type surely does not meet, or NIL."
  (find-if (lambda (bound)
             (eq (implements (resolve (bound-subject bound)) (bound-trait bound)
                             (bound-args bound) (bound-assoc bound))
                 :no))
           bounds))

(defun require-provided (sig place &optional args)
  "SIG is what a call or a path names, at PLACE. If it is a method that its
trait provides only to the types that meet a `where` of its own, the type has
to: that is asked when the types of the body are known, and each thing that
is not met is said as rustc says it. What the `where` asks of the type
itself, `where Self: Laden`, is said at PLACE; what it asks of anything else,
`where Self::Item: Display`, at what the method is called on where that is
written as the first of ARGS, the arguments of a call by a path, and at PLACE
otherwise."
  (let ((asks (and (fsig-p sig) (fsig-asks sig)))
        (self (and (fsig-p sig) (fsig-self-type sig) (prune (fsig-self-type sig)))))
    ;; (one that an impl for the object's type has is a function)
    (when (and self (eq (type-head self) :dyn) (not *as-written*)
               (null (fsig-self-kind sig)) (null (fsig-sym sig)))
      (let ((name (fsig-name sig)))
        (refuse-without-a-value self (subseq name (+ 2 (search "::" name :from-end t))) place)))
    (when asks
      (let ((first (and args (fsig-self-kind sig) (expr-start (first args)))))
        (defer
          (dolist (bound asks)
            (let ((subject (resolve (bound-subject bound))))
              (when (eq (implements subject (bound-trait bound) (bound-args bound)
                                    (bound-assoc bound))
                        :no)
                (say-unmet (if (or (null first)
                                   (equal subject (resolve (fsig-self-type sig))))
                               place
                               first)
                           subject (bound-trait bound) (bound-args bound))))))))))

(defun inherent-holder (ty)
  "The ADT that has what the inherent impls of the type TY declare: of a
struct or an enum that is what it was declared as; of a trait object, one that
is kept for this (OBJECT-HOLDER). NIL of any other type."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:adt (find-adt (second ty)))
      (:dyn (object-holder ty)))))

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

(defun declare-inherent-const (adt name gvar)
  "GVAR is the constant NAME of an inherent impl of ADT. A generic type may
have one of the name for each of the types that are made of it: `impl
Span<i32> { const STEP: .. }` beside `impl Span<char> { const STEP: .. }`."
  (let ((old (find (gvar-self-type gvar) (gethash name (adt-consts adt))
                   :key #'gvar-self-type :test #'equal)))
    (set-table (adt-consts adt) name (cons gvar (remove old (gethash name (adt-consts adt)))))
    ;; (what was made from an earlier definition is made again: see REPLACE-TEMPLATE)
    (when (and old (gvar-template old) (gvar-template gvar)
               (equal (gconst-params (gvar-template old)) (gconst-params (gvar-template gvar))))
      (loop for types being the hash-keys of (gconst-instances (gvar-template old))
            do (compiles-p (const-instance gvar types :lenient t))))))

(defun const-instance (gvar types &key lenient)
  "The constant made from GVAR, one of an impl that depends on the impl's type
parameters, for TYPES: `Ring::<8>::MASK`. Made now if it is the first time,
and then still to be compiled."
  (let* ((template (gvar-template gvar))
         (made (gethash types (gconst-instances template))))
    (flet ((pending (made)
             (push (list :const made gvar types lenient) *pending*)
             made))
      (cond
        ((null made)
         (let* ((*crate* (gconst-crate template))
                (*scope-bounds* nil)
                (bindings (mapcar #'cons (gconst-params template) types))
                (*type-env* (instance-env (third (gvar-home gvar)) bindings))
                (*self-type* (resolve (subst-params (gvar-self-type gvar) bindings)))
                (adt (gconst-adt template))
                (name (gconst-name template))
                (member (gconst-item template))
                (path (format nil "~A::~A" (type-string *self-type*) name)))
           (check-instantiation-depth types (gvar-name gvar))
           (with-source-context ((gconst-source template))
             (let ((made (make-gvar :name path :kind :const
                                    :sym (lisp-symbol (format nil "+~A.~A+" (type-own-name *self-type*)
                                                              (lisp-name name))
                                                      :constant path member
                                                      :package (symbol-package (adt-sym adt)))
                                    :type (resolve (resolve-type (getf (cdr member) :type)))
                                    :value (copy-ast (getf (cdr member) :value))
                                    :home (constant-home))))
               (set-table (gconst-instances template) types made)
               (schedule-p made)
               (pending made)))))
        ((schedule-p made) (pending made))
        (t made)))))

(defun const-for-use (gvar bindings)
  "GVAR, a constant of an impl, where the impl's type parameters are what
BINDINGS say: of one that depends on them, the constant made for those. In a
body that is checked as it is written nothing is made, and it has its type."
  (if (null (gvar-template gvar))
      gvar
      (let ((types (mapcar (lambda (name) (resolve (cdr (assoc name bindings :test #'string=))))
                           (gconst-params (gvar-template gvar)))))
        (cond (*as-written*
               (let ((view (copy-gvar gvar)))
                 (setf (gvar-type view) (subst-params (gvar-type gvar) bindings))
                 view))
              ((every #'concrete-type-p types) (const-instance gvar types))
              (t (rust-error nil "type annotations needed: nothing here says what `~A` is of, which is ~
                                  a constant for each set of types: say it, as in `~A::<..>::~A`"
                             (gvar-name gvar) (adt-name (gconst-adt (gvar-template gvar)))
                             (gconst-name (gvar-template gvar))))))))

(defun inherent-const (ty name)
  "The constant NAME that an inherent impl gives the type TY: a GVAR, or NIL.
What the impl is for says something of TY where less is known: `Span::STEP`
is of a `Span<i32>` if no other Span has a STEP."
  (let* ((ty (prune ty))
         (def (inherent-holder ty)))
    (when def
      (dolist (gvar (gethash name (adt-consts def)))
        ;; (what the impl's own type parameters are, `impl<T> Pair<T, i32>`,
        ;; is for the use to say)
        (let* ((bindings (mapcar (lambda (binding) (cons (car binding) (fresh)))
                                 (third (gvar-home gvar))))
               (self (subst-params (gvar-self-type gvar) bindings)))
          (when (could-unify self ty)
            (unify self ty)
            (return (const-for-use gvar bindings))))))))

(defvar *called-on* nil
  "While a method is looked for that takes a pointer to what it is a method of,
`self: Rc<Self>`: the type of the pointer that it is called on. NIL while it is
one that takes a `self`, a `&self` or a `&mut self`.")

(defun taken-by-p (entry kinds)
  "Does ENTRY, an FSIG or a GFN, take what it is called on in one of the ways
KINDS, :VALUE, :REF and :MUT? Every function does where KINDS is NIL."
  (or (null kinds)
      (let* ((sig (if (gfn-p entry) (gfn-sig entry) entry))
             (receiver (fsig-receiver sig)))
        (and (member (fsig-self-kind sig) kinds)
             (if *called-on*
                 ;; (an `Rc<Node<T>>` leads to what is there: the same Rc)
                 (and receiver (pointer-alike-p receiver *called-on*))
                 (null receiver))))))

(defun pointer-alike-p (a b)
  "Are A and B pointers of one kind, whatever they point at?"
  (let ((a (prune a)) (b (prune b)))
    (and (consp a) (consp b) (eq (car a) (car b))
         (case (car a)
           ;; (a `Pin<&Self>` is no `Pin<&mut Self>`)
           (:std (and (eq (second a) (second b))
                      (or (null (pin-inner a)) (pointer-alike-p (pin-inner a) (pin-inner b)))))
           (:ref (eq (second a) (second b)))
           (t t)))))

(defvar *private-passed-over* nil
  "While a method is looked for along an auto-deref, a list of one: is there
one that may not be named where it is called? It is passed over, as rustc does,
for one further on that may.")

(defun passed-over-p (entry)
  "Is ENTRY, a method of an impl, to be passed over? See *PRIVATE-PASSED-OVER*."
  (and *private-passed-over* (private-p entry)
       (setf (car *private-passed-over*) t)))

(defun inherent-method (ty name node &optional targs kinds)
  "The function NAME that an inherent impl gives the type TY: an FSIG. When
it is generic, that is its signature for this one use, at NODE. NIL where the
impl asks what the type has not: see IN-AN-IMPL-THAT-FITS. KINDS: only one
that takes `self` in one of these ways."
  (let* ((ty (prune ty))
         (def (inherent-holder ty)))
    (when def
      (dolist (entry (remove-if-not (lambda (entry)
                                      (and (taken-by-p entry kinds)
                                           (not (and kinds (passed-over-p entry)))))
                                    (inherent-candidates def name)))
        (etypecase entry
          (fsig (cond ((null (adt-params def))
                       (check-member-privacy entry node name)
                       (return entry))
                      ((could-unify (fsig-self-type entry) ty)
                       (unify (fsig-self-type entry) ty)
                       (check-member-privacy entry node name)
                       (return entry))))
          (gfn (let ((sig (use-gfn entry node :targs targs :self ty :chosen nil)))
                 (when sig
                   (check-member-privacy entry node name)
                   (let ((fits (in-an-impl-that-fits sig node)))
                     (when fits (return fits)))))))))))

;;; The same, of a type of the library's: what its own text declares for the
;;; type (docs/adr/0025; src/library/functions.lisp).

(defun in-an-impl-that-fits (sig node)
  "SIG, the signature of a method of a generic type for one use of it, at
NODE, if the type has the method. A method is declared in an `impl`, and
some of those ask something of the type's parameters: `impl<K: Eq + Hash, V>
HashMap<K, V>` has `insert` and `get`. Where the table says that the type
has not what is asked, it has no such method, as rustc has it: another that
a trait gives the type may be the one that is meant, and what is not met is
noted for whoever is looking (*IMPL-BOUNDS-UNMET*). What cannot be said yet
is asked when the type is known, as every bound of a use is; and so is
everything where the method is named by a path, of which rustc says what is
not met and not that there is no such function. Nothing is asked in code
that was written for any type."
  (let* ((use (fsig-use sig))
         (unmet (and use
                     *impl-bounds-unmet*
                     (consp node) (eq (car node) :method-call)
                     (not (written-for-any-type-p))
                     (remove-if-not (lambda (bound)
                                      (and (or (impl-bound-p use bound)
                                               ;; (of what a trait gives, as Iterator
                                               ;; does, that is asked afterwards)
                                               (and (not (eq (type-head (fsig-self-type sig)) :iter))
                                                    (says-what-is-given-p use bound)))
                                           (eq (implements (bound-subject bound) (bound-trait bound)
                                                           (bound-args bound))
                                               :no)))
                                    (use-bounds use)))))
    (cond (unmet
           (setf (car *impl-bounds-unmet*) (append (car *impl-bounds-unmet*) unmet))
           nil)
          (t (when use (setf (use-chosen use) t))
             sig))))

(defun number-method (ty name node &optional kinds)
  "The function NAME that the library declares for TY, a number of which it
is not known yet what type of number it is: its signature for this one use,
at NODE, an FSIG. NIL where no type that TY may turn out to be has it.

rustc has to know the type before a method is called, and what settles it may
come to light a little later here than it does there: in
`.fold(0.0, |far, d| far.max(*d))`, where it is what the whole is given to
that says which float. So the signature is what those of the types that have
the function come to together: where each has its own type it is TY, where
they agree it is what they agree on, and what is none of these is found out
when TY is. The form is made as the type that TY turns out to be has it; and
a number that nothing ever gives a type to is an i32 or an f64."
  (let* ((candidates (if (eq (tv-kind ty) :int) *int-types* '(:f32 :f64)))
         (usual (if (eq (tv-kind ty) :int) :i32 :f64))
         (entries (loop for type in candidates
                        for entry = (first (gethash (cons (type-kind-name type) name)
                                                    *library-methods*))
                        when (and (fsig-p entry) (taken-by-p entry kinds))
                          collect (cons type entry)))
         (later (/= (length entries) (length candidates))))
    (labels ((entry-of (type)
               (cdr (assoc type entries)))
             (together (types)
               (cond ((every (lambda (type entry) (equal type (car entry))) types entries) ty)
                     ((every (lambda (type) (equal type (first types))) types) (first types))
                     ((and (every #'consp types)
                           (every (lambda (type)
                                    (and (eq (car type) (car (first types)))
                                         (= (length type) (length (first types)))))
                                  types)
                           ;; (a part that is no type, as the length of an
                           ;; array is, is the same in all or is found out
                           ;; with the whole)
                           (apply #'every (lambda (&rest parts)
                                            (or (every (lambda (part) (equal part (first parts))) parts)
                                                (every (lambda (part)
                                                         (or (keywordp part) (consp part)))
                                                       parts)))
                                  (mapcar #'cdr types)))
                      (cons (car (first types))
                            (apply #'mapcar (lambda (&rest parts) (together parts))
                                   (mapcar #'cdr types))))
                     (t (setf later t) (fresh)))))
      (when entries
        (let* ((sig (copy-fsig (cdr (first entries))))
               (sigs (mapcar #'cdr entries)))
          (setf (fsig-self-type sig) ty
                (fsig-params sig) (and (fsig-params sig)
                                       (apply #'mapcar (lambda (&rest types) (together types))
                                              (mapcar #'fsig-params sigs)))
                (fsig-ret sig) (together (mapcar #'fsig-ret sigs))
                (fsig-emit sig) (lambda (&rest forms)
                                  (let ((type (prune ty)))
                                    (apply (fsig-emit (entry-of (if (tv-p type) usual type)))
                                           forms))))
          (when later
            ;; (of a type that turns out not to have it, rustc says that it
            ;; knew no type when it came to the call)
            (let ((ambiguous (and (/= (length entries) (length candidates))
                                  (no-method-error node ty name (list ty)))))
              (before-defaults (final)
                (let ((type (prune ty)))
                  (when (and final (tv-p type)) (unify type usual) (setf type usual))
                  (unless (tv-p type)
                    (let ((entry (entry-of type)))
                      (cond (entry
                             (mapc #'unify (fsig-params sig) (fsig-params entry))
                             (unify (fsig-ret sig) (fsig-ret entry)))
                            (t (say-kept ambiguous)))
                      t))))))
          sig)))))

(defun library-method (ty name node &optional targs kinds)
  "The function NAME that the library's own text declares for the type TY:
its signature for this one use, at NODE, an FSIG. NIL where it declares
none. KINDS: only one that takes `self` in one of these ways."
  (let* ((ty (prune ty))
         (kind (type-kind-name ty)))
    (when (and (tv-p ty) (member (tv-kind ty) '(:int :float)))
      (return-from library-method (number-method ty name node kinds)))
    (when kind
      (dolist (entry (remove-if-not (lambda (entry) (taken-by-p entry kinds))
                                    (gethash (cons kind name) *library-methods*)))
        (let ((sig (etypecase entry
                     (fsig (and (could-unify (fsig-self-type entry) ty)
                                (progn (unify (fsig-self-type entry) ty) entry)))
                     (gfn (let ((sig (use-gfn entry node :targs targs :self ty :chosen nil)))
                            (and sig (in-an-impl-that-fits sig node)))))))
          (when sig
            (used-from-library entry)
            (return sig)))))))

(defun own-iterator-has-p (ty name node)
  "Has the type TY, of the program's, which implements Iterator, the function
NAME that the library declares for every iterator? Not what is a `Peekable`'s
or a `Chars`' of its own, which no trait gives. What is of
DoubleEndedIterator or of ExactSizeIterator it has if it implements that; and
what is asked of the iterator itself, as `rev` asks for the first, is said to be
missing, at NODE, as rustc says it."
  (let ((also (mapcar #'std-trait '("DoubleEndedIterator" "ExactSizeIterator")))
        (declared (find-if #'gfn-p (gethash (cons "iter" name) *library-methods*))))
    (flet ((lacking-p (trait) (eq (implements ty trait) :no)))
      (cond ((notany (lambda (trait) (gethash name (trait-methods trait)))
                     (cons (std-trait "Iterator") also))
             nil)
            ((cl:some (lambda (trait) (and (gethash name (trait-methods trait)) (lacking-p trait)))
                      also)
             nil)
            (t (dolist (bound (and declared (gfn-bounds declared)) t)
                 (when (and (eq (type-head (bound-subject bound)) :iter)
                            (member (bound-trait bound) also)
                            (lacking-p (bound-trait bound)))
                   (say-unmet (name-loc node) ty (bound-trait bound) '()))))))))

(defun iterator-place (form sig node)
  "FORM computes what the call NODE of SIG, a function that every iterator has,
is made on, which is an iterator of the program's. => (values form place): PLACE is
true if the form is of where that is, and not of what is there. That is what a
`&mut self` is given; and a `self` that a `&mut` stands for is the `&mut`, which
is an iterator as well: `lent.take(2)` leaves the rest in `*lent`."
  (case (fsig-self-kind sig)
    (:mut (values form t))
    (:value (if (and (eq (car node) :method-call)
                     (locative-ref-p (ty-of (second node)))
                     (eq (type-head form) 'loc-value))
                (values (second form) t)
                (values form nil)))
    (t (values form nil))))

(defun own-iterator-itself (ty name kinds)
  "The `into_iter` of TY, where that is a type of the program's that implements
Iterator: what it gives is what it is called on, `impl<I: Iterator> IntoIterator
for I`, and has whatever else that has. NIL of any other NAME, or where a method
that takes its receiver as one of KINDS is not to take it by value."
  (and (string= name "into_iter") (equal kinds '(:value))
       (eq (type-head (prune ty)) :adt) (not (range-kind ty)) (iterator-impl ty)
       (make-fsig :name name :ret (prune ty) :self-kind :value :self-type (prune ty)
                  :emit #'identity)))

(defun iterator-method (ty name node &optional targs kinds)
  "The function NAME that every iterator has, for TY, a type that is an
iterator as well as what else it is: a range, or a type of the program's that
implements Iterator. It is the function that the library declares for the one
type that an iterator is here, and what it is called on is made that."
  (multiple-value-bind (kind item) (range-kind ty)
    (let* ((impl (and (not kind) (iterator-impl ty) (own-iterator-has-p ty name node)
                      (iterator-impl ty)))
           (item (cond (kind (and (stepped-type-p item) item))
                       (impl (item-given impl node))))
           (sig (and item (library-method (list :iter item) name node targs kinds))))
      (when (and sig (fsig-self-kind sig))
        (when kind (note-range-struct ty))
        (let ((emit (fsig-emit sig)))
          (setf (fsig-self-type sig) (prune ty)
                (fsig-emit sig)
                (cond (kind (range-method-emitter ty name emit))
                      (t (lambda (it &rest forms)
                           (multiple-value-bind (it place) (iterator-place it sig node)
                             (apply emit (user-iter-form it impl place) forms)))))))
        sig))))

;;; Trait impls

(defun bounds-may-hold-p (template bindings)
  "Could the bounds of TEMPLATE hold for BINDINGS, as far as those are known?"
  (or (> *bound-depth* 12)
      (let ((*bound-depth* (1+ *bound-depth*))
            (*awaited* '()))
        (every (lambda (bound)
                 (may-implement-p (resolve (subst-params (bound-subject bound) bindings))
                                  (bound-trait bound)
                                  (mapcar (lambda (arg) (subst-params arg bindings))
                                          (bound-args bound))))
               (timpl-bounds template)))))

(defun tentative-impl (template bindings pattern args)
  "TEMPLATE written out over BINDINGS, inference variables: an impl to look
at and to choose, whose functions get their Lisp names when the types are known."
  (let* ((*awaited* '())
         (impl (make-timpl :trait (timpl-trait template) :self-type pattern :args args
                           :explicit-args (timpl-explicit-args template)
                           :assoc (loop for (name . ty) in (timpl-assoc template)
                                        collect (cons name (subst-params ty bindings)))
                           :defaults (timpl-defaults template) :item (timpl-item template)
                           :derived (timpl-derived template) :written (timpl-written template)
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
  (let* ((bindings (impl-bindings template))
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
    (cond ((and types (every #'concrete-type-p types)
                ;; (nothing is made while a body is only checked as written)
                (or (not *as-written*)
                    (built-in-impl-p template)
                    (let ((made (timpl-instances template)))
                      (and made (gethash types made)))))
           (impl-instance template types))
          (t
           ;; SELF says what the parameters are, as far as it is known itself
           (when (and self (not narrows))
             (let ((open (remove-if #'tv-sized (type-vars-in self))))
               (unify pattern self)
               ;; (to be looked up is not to be told anything: `Box::default()`
               ;; may turn out to be a `Box<[u8]>`, which has an impl of its own)
               (dolist (v open)
                 (let ((v (prune v))) (when (tv-p v) (setf (tv-sized v) nil))))))
           (tentative-impl template bindings pattern args)))))

(defun impls-of (trait &optional self args)
  "The impls of TRAIT that a lookup may choose from, for a value of the
type SELF when that is given. Each generic impl is there ready for use: see
IMPL-FOR-USE. With ARGS, those that can be seen to be of the trait with other
type arguments are not among them."
  (let ((impls (if args
                   (let ((args (mapcar #'prune args)))
                     (remove-if (lambda (impl) (cl:some #'head-apart-p (timpl-args impl) args))
                                (trait-impls trait)))
                   (trait-impls trait)))
        (promised (if (and self (eq (type-head (prune self)) :dyn))
                      ;; (what an object is, it is ahead of any impl as well)
                      (append (and *as-written* (promised-impls trait self))
                              (object-impls-of trait self))
                      (and *as-written* self (promised-impls trait self)))))
    ;; (what a bound says of a type parameter is all that is known of it; of
    ;; a type that is known, `u64: From<T>`, it is one impl more)
    (if (and promised (type-has-params-p self))
        promised
        (append promised
                (if (notany #'timpl-params impls)
                    impls
                    (loop for impl in impls
                          for usable = (if (timpl-params impl) (impl-for-use impl self) impl)
                          when usable collect usable))))))

;;; What a bound promises. In a body that is checked as written, `T: Area`
;;; is all that is known of T, and it is known as an impl is: one that has
;;; what the trait declares, written out for T, and no Lisp function. A
;;; lookup finds it where it would find an impl (IMPLS-OF), ahead of any
;;; other, as rustc takes what the bounds say before what an impl block does.

(defun promised-signature (impl tm)
  "What the method TM of IMPL's trait is for the type that IMPL, a promise,
is of: an FSIG, or for a method with type parameters of its own a GFN. NIL
of one that cannot be written out for it."
  (handler-case
      (let ((trait (timpl-trait impl))
            (item (tmethod-item tm)))
        (let ((*type-env* (impl-env impl))
              (*self-type* (timpl-self-type impl)))
          (with-trait-scope (trait)
            (multiple-value-bind (env own bounds) (generic-scope item)
              (declare (ignore env))
              (if own
                  (promised-template impl tm own bounds)
                  (let ((sig (trait-signature tm impl)))
                    (setf (fsig-promise sig) impl
                          ;; (what a `where` of the method's own asks is asked
                          ;; of the parameter: REQUIRE-PROVIDED)
                          (fsig-asks sig) (provided-asks item (timpl-self-type impl) bounds))
                    sig))))))
    (rust-compile-error () nil)))

(defun promised-template (impl tm own bounds)
  "The same for a method that has type parameters OWN of its own, of which
BOUNDS are asked: a GFN. One of those may have the name of a type parameter
that IMPL speaks of, or of one that is in sight where the method is called,
and what is asked of the one is not asked of the other."
  (let* ((trait (timpl-trait impl))
         (item (tmethod-item tm))
         (self (timpl-self-type impl))
         (name (format nil "~A::~A" (trait-name trait) (tmethod-name tm)))
         (theirs (append (params-named-in self)
                         (loop for bound in *scope-bounds*
                               append (params-named-in (bound-subject bound)))
                         (loop for (nil . ty) in *type-env*
                               unless (stringp ty) append (params-named-in ty))))
         (both (intersection own theirs :test #'string=))
         (*kept-apart* (and both (cons item both))))
    (when both
      (setf (values own bounds) (values-list (rest (multiple-value-list (generic-scope item))))))
    (let ((gfn (make-gfn :name name :item item :params own :own (length own)
                         :bounds (append bounds (self-bounds item self))
                         :sig (make-signature item name nil :self-type self :generic t)
                         :self-type self :impl impl :crate *crate* :source (source-context))))
      (when both (gfn-told-apart gfn both))
      (setf (gfn-env gfn) (fsig-env (gfn-sig gfn))
            (fsig-promise (gfn-sig gfn)) impl)
      gfn)))

(defun provided-asks (item self bounds)
  "What the method ITEM, which a trait provides and which has no type
parameter of its own, asks in its `where` before it is there for the type
SELF: a list of BOUND. BOUNDS is what GENERIC-SCOPE made of the `where`, in
SELF's own types, which is all of it but what it asks of `Self` itself: that
`Self::Item` be Display, that a u64 can be made From it."
  (append (self-bounds item self) bounds))

(defun promised-constant (impl name item)
  "The constant NAME that IMPL's trait declares with ITEM, for the type that
IMPL, a promise, is of: a GVAR that has a type and nothing else."
  (handler-case
      (let ((*type-env* (impl-env impl))
            (*self-type* (timpl-self-type impl)))
        (with-trait-scope ((timpl-trait impl))
          (make-gvar :name (format nil "~A::~A" (trait-name (timpl-trait impl)) name)
                     :kind :const
                     :type (resolve (resolve-type (getf (cdr item) :type))))))
    (rust-compile-error () nil)))

(defun promised-types (subject trait args assoc)
  "The associated types of the impl of TRAIT<ARGS> that a bound promises
SUBJECT: an alist. ASSOC is what the bound says of them itself, as in
`T: Add<Output = T>`. One that it does not say is `<T as Trait>::Name` and no
more, of a type parameter, and of a type that is asked for a trait of one,
`<u8 as TryFrom<T>>::Error`; and of what is gone through, the iterator is
one that yields its items, as every iterator is here."
  (let ((types (loop for name in (trait-assoc-types trait)
                     collect (cons name
                                   (or (cdr (assoc name assoc :test #'string=))
                                       (cond ((type-has-params-p subject)
                                              (project subject trait name args))
                                             ((find-if #'type-has-params-p args)
                                              (projection-type subject trait name args))
                                             (t (fresh))))))))
    (when (and (trait-std trait) (string= (trait-name trait) "IntoIterator")
               (not (assoc "IntoIter" assoc :test #'string=)))
      (let ((item (cdr (assoc "Item" types :test #'string=)))
            (iterator (assoc "IntoIter" types :test #'string=)))
        (when (and item iterator) (setf (cdr iterator) (list :iter item)))))
    types))

(defun promised-type (subject trait name &optional args)
  "The associated type NAME of the impl of TRAIT that a bound in scope
promises SUBJECT: of TRAIT<ARGS>, where ARGS is given. NIL if none does."
  (let ((impl (find-if (lambda (impl)
                         (or (null args)
                             (and (= (length args) (length (timpl-args impl)))
                                  (every #'could-unify (timpl-args impl) args))))
                       (promised-impls trait subject))))
    (and impl (cdr (assoc name (timpl-assoc impl) :test #'string=)))))

(defun promised-item (ty)
  "The type of the items that a value of the type TY is gone through for,
where a bound in scope says that it can be: `&'a C: IntoIterator<Item = &'a
u32>`, or that it is an iterator. NIL where none does, and outside a body that
is checked as written."
  (and *as-written* *scope-bounds*
       (or (promised-type ty (std-trait "IntoIterator") "Item")
           (promised-type ty (std-trait "Iterator") "Item"))))

(defun said-by-bound (subject trait name args)
  "What a bound in scope says that the associated type NAME of SUBJECT, a type
parameter or something of one, is: the char of `I: Iterator<Item = char>`. Or
what the trait says that SUBJECT is an associated type of: for a `Q: Encoder`,
where that has a `type Map: Table<Error = Self::Error>`, the `Error` of a
`Q::Map` is the `Error` of Q. NIL where none says."
  (flet ((said (bounds)
           (dolist (bound bounds)
             (when (and (bound-assoc bound)
                        (if (eq (bound-trait bound) trait)
                            (or (null args) (equal (bound-args bound) args))
                            ;; (`P: DerefMut<Target = u8>` says what a trait above it declares)
                            (and (null args)
                                 (not (member name (trait-assoc-types (bound-trait bound))
                                              :test #'string=))
                                 (member trait (trait-closure
                                                (list (trait-sym (bound-trait bound)))))))
                        (equal (bound-subject bound) subject))
               (let ((said (assoc name (bound-assoc bound) :test #'string=)))
                 (when said (return (cdr said))))))))
    (or (said *scope-bounds*)
        (and (eq (type-head subject) :proj) (said (implied-bounds subject))))))

(defun promises-of (bound)
  "The impls that BOUND, `T: Trait`, promises its subject: one of the trait,
and one of each trait that is above it."
  (let ((known (assoc bound *promises*)))
    (if known
        (cdr known)
        (let ((cell (list bound)))
          (push cell *promises*)
          (promise-impls bound cell)))))

(defun promise-impls (bound cell)
  "Work out what PROMISES-OF gives for BOUND: it is the rest of CELL, and is
there as far as it goes while it is worked out, since what an impl says may be
asked of the others."
  (let ((made '())
        (crate *crate*))                ; (and not that of a trait above)
    (labels ((promise (trait args assoc)
               ;; (ASSOC may say a type that a trait above declares, as
               ;; in `D: DerefMut<Target = Vec<u32>>`: it is handed up)
               (unless (find trait made :key #'timpl-trait)
                 (let* ((subject (bound-subject bound))
                        (args (if (= (length args) (length (trait-params trait)))
                                  args
                                  (mapcar (lambda (param) (declare (ignore param)) (fresh))
                                          (trait-params trait))))
                        (impl (make-timpl
                               :trait trait :self-type subject :args args
                               :explicit-args (length args)
                               :assoc (promised-types subject trait args assoc)
                               :crate crate)))
                   (setf made (append made (list impl))
                         (cdr cell) made)
                   ;; what is above it, in the trait's own words
                   (dolist (super (trait-supers trait))
                     (unless (marker-bound-p super)
                       (let ((above (super-trait trait super))
                             (*type-env* (append (trait-env trait args)
                                                 (assoc-env (timpl-assoc impl))))
                             (*self-type* subject))
                         (with-trait-scope (trait)
                           (promise above
                                    (trait-arguments above super subject)
                                    ;; `trait Counted: Add<Output = Self>`
                                    (append
                                     (loop for arg in (third super)
                                           when (eq (car arg) :t-binding)
                                             collect (cons (second arg)
                                                           (resolve (resolve-type (third arg)))))
                                     (remove-if (lambda (entry)
                                                  (member (car entry) (trait-assoc-types trait)
                                                          :test #'string=))
                                                assoc)))))))
                   impl))))
      (promise (bound-trait bound) (bound-args bound) (bound-assoc bound)))
    ;; what each declares, now that every one of them is known
    (dolist (impl made)
      (let ((trait (timpl-trait impl)))
        (maphash (lambda (name tm)
                   (let ((entry (promised-signature impl tm)))
                     (when entry (setf (gethash name (timpl-methods impl)) entry))))
                 (trait-methods trait))
        (maphash (lambda (name item)
                   (let ((gvar (promised-constant impl name item)))
                     (when gvar (setf (gethash name (timpl-consts impl)) gvar))))
                 (trait-consts trait))))
    made))

(defun promised-impls (trait self)
  "The impls of TRAIT that the bounds in scope promise the type SELF: by
`T: Trait`, or by a bound whose trait has TRAIT above it. SELF is a type
parameter or something of one for the most part, `T` or `T::Item`, and may be
any type that a `where` names: `&'a C: IntoIterator`, `u64: From<T>`."
  (when *scope-bounds*
    (let ((found '()))
      (dolist (bound (bounds-on (resolve self)) (nreverse found))
        (dolist (impl (promises-of bound))
          (when (eq (timpl-trait impl) trait)
            (pushnew impl found)))))))

;;; What a trait asks of an associated type where it declares it, `type Item:
;;; Display;`, every impl has to give it: so it is known of `<T as
;;; Trait>::Item` wherever that type is, with nothing in scope to say so. It
;;; is worked out when it is asked and not before, since a trait may ask of
;;; its own associated type that it implement the trait itself: `type Next:
;;; Chain;`.

(defun declared-bounds (trait name)
  "What TRAIT asks of its associated type NAME where it declares it, as it is
written there: the `Display` and the `Clone` of `type Item: Display + Clone;`."
  (let ((member (find-if (lambda (member)
                           (and (eq (car member) :assoc-type)
                                (string= (getf (cdr member) :name) name)))
                         (getf (cdr (trait-item trait)) :items))))
    (and member (getf (cdr member) :bounds))))

(defun declared-given (trait name)
  "What the type parameters of TRAIT's associated type NAME mean where that is
declared, `type To<T: Debug>: Deref<Target = T>;`, and what is asked of them:
an environment, and a list of BOUND."
  (let* ((generics (cdr (assoc name (trait-assoc-given trait) :test #'string=)))
         (env (mapcar #'cons (mapcar #'first generics) (own-placeholders trait name)))
         (*type-env* (append env *type-env*)))
    (values env
            (loop for (nil syns) in generics
                  for (nil . subject) in env
                  append (loop for syn in syns
                               for bound = (bound-from-syntax subject syn)
                               when bound collect bound)))))

(defun implied-bounds (ty)
  "What is known of the type TY, `<T as Trait>::Name`, from what Trait asks
of that associated type where it declares it (DECLARED-BOUNDS): a list of
BOUND, in the trait's own words with T for its `Self`. NIL of any other type.
In a body that is checked as written they are made once for each such type,
since a promise is kept for the bound that made it (PROMISES-OF)."
  (when (and (consp ty) (eq (car ty) :proj))
    (let ((known (and *as-written* (assoc ty *implied* :test #'equal))))
      (if known
          (cdr known)
          (let ((cell (list ty)))
            (when *as-written* (push cell *implied*))
            (destructuring-bind (subject sym name &optional args own) (cdr ty)
              (let* ((trait (get sym 'trait))
                     (syns (and (trait-p trait) (declared-bounds trait name))))
                (when syns
                  (let ((*self-type* subject)
                        (*type-env*
                          (append (mapcar #'cons (mapcar #'first (cdr (assoc name (trait-assoc-given trait)
                                                                             :test #'string=)))
                                          own)
                                  (and (= (length args) (length (trait-params trait)))
                                       (trait-env trait args))
                                  ;; (`Self::Other`, in the same words; or what it
                                  ;; is, if a bound in scope says: `T: Trait<Other = u32>`)
                                  (mapcar (lambda (other)
                                            (cons (format nil "Self::~A" other)
                                                  (or (said-by-bound subject trait other args)
                                                      (projection-type subject trait other args))))
                                          (trait-assoc-types trait)))))
                    (with-trait-scope (trait)
                      (setf (cdr cell)
                            (loop for syn in syns
                                  for bound = (handler-case (bound-from-syntax ty syn)
                                                (rust-compile-error () nil))
                                  when bound collect bound)))))))
            (cdr cell))))))

(defun bounds-on (subject)
  "What is asked of the type SUBJECT, which is resolved, where this is: the
bounds in scope that are on it, and what a trait asks of it where SUBJECT is
an associated type of the trait's (IMPLIED-BOUNDS)."
  (append (remove-if-not (lambda (bound) (equal (bound-subject bound) subject))
                         *scope-bounds*)
          (implied-bounds subject)))

(defun promised-impls-for (trait self args)
  "The impls of TRAIT<ARGS> that the bounds in scope promise the type SELF:
those of PROMISED-IMPLS whose type arguments can be ARGS."
  (remove-if-not (lambda (impl)
                   (or (/= (length args) (length (timpl-args impl)))
                       (every #'could-unify (timpl-args impl) args)))
                 (promised-impls trait self)))

(defun program-impls-of (trait &optional self)
  "The impls of TRAIT that a program wrote, and that have functions to call
for that reason: for a value of the type SELF when that is given, and each
generic one ready for use as IMPLS-OF has it. The library's impls and those
that a `#[derive]` wrote are not among them (BUILT-IN-IMPL-P): what those do
is built in."
  (loop for impl in (trait-impls trait)
        for usable = (and (not (built-in-impl-p impl))
                          (if (timpl-params impl) (impl-for-use impl self) impl))
        when usable collect usable))

(defun program-method (trait args type name)
  "The method NAME of the impl of TRAIT<ARGS> that a program wrote for the
type TYPE: an FSIG to call. NIL where no program did, and of a method with
type parameters of its own. (Where neither TYPE nor any of ARGS is a type of
the program's, the impl would be the library's.)"
  (when (cl:some (lambda (ty) (own-type-p (peel ty))) (cons type args))
    (let ((impl (find-if (lambda (impl)
                           (and (could-unify (timpl-self-type impl) type)
                                (or (/= (length args) (length (timpl-args impl)))
                                    (every #'could-unify (timpl-args impl) args))))
                         (program-impls-of trait type))))
      (when impl
        (let ((entry (gethash name (timpl-methods impl))))
          (and (fsig-p entry) entry))))))

;;; ------------------------------------------------------------------
;;; Bounds

(defun settle-by-nature (subject bound)
  "SUBJECT meets BOUND by what it is, with no impl to say so
\(IMPLEMENTS-BY-NATURE-P): the associated types that follow from that are
settled, as the Item of `IntoIterator<Item = T>` is for a Vec. => the names
of those that are not what BOUND has them be."
  (loop with mismatched = '()
        for (assoc-name . ty) in (bound-assoc bound)
        do (let ((theirs (associated-type-by-nature subject assoc-name (bound-trait bound))))
             (when (and theirs (not (unify ty theirs))) (push assoc-name mismatched)))
        finally (return mismatched)))

;;; ------------------------------------------------------------------
;;; What is said of a bound that is not met
;;;
;;; rustc's E0277, in rustc's words and at rustc's place (docs/adr/0021). The
;;; words are the trait's: `#[diagnostic::on_unimplemented(message = "..")]`
;;; on a trait says them, and the library's traits have theirs in
;;; src/library/std.rs. The place is where the type came from.

(defun trait-words (trait key &optional subject args)
  "What TRAIT says of a type that does not implement it, if it says: the
texts that its `#[diagnostic::on_unimplemented(..)]` gives for KEY, which is
\"message\", \"label\" or \"note\". `{Self}` and the names of the trait's
type parameters are in braces in them where those are to be written.

An attribute may say which types it speaks of, as the library's do where
rustc has words of its own for some: `Self = \"{integer}\", Rhs = \"{float}\"`
ahead of its texts has them said only where the type SUBJECT is written
`{integer}` and the trait's Rhs, of ARGS, `{float}`. Such an attribute is
written before the one that speaks of every type, and so its texts come
first here."
  (let ((names (cons "Self" (mapcar #'first (trait-params trait))))
        (types (cons subject args)))
    (flet ((speaks-p (attr)
             (loop for (word text) on (cddr attr) by #'cddr
                   always (let ((at (position word names :test #'equal)))
                            (or (null at)
                                (let ((ty (nth at types))
                                      (*as-rustc-names* t))
                                  (and ty (equal (type-said ty) text))))))))
      (loop for attr in (getf (cdr (trait-item trait)) :attrs)
            when (and (equal (first attr) "diagnostic") (equal (second attr) "on_unimplemented")
                      (speaks-p attr))
              append (loop for (word text) on (cddr attr) by #'cddr
                           when (and (equal word key) (stringp text))
                             collect text)))))

(defun trait-said (trait args subject)
  "TRAIT with its type arguments ARGS, as rustc writes the bound of the type
SUBJECT: `From<u8>`, and `PartialEq` alone where its argument is what the
trait takes when none is written."
  (let* ((path (list :t-path (list (trait-name trait)) nil))
         (plain (and (enough-arguments-p trait 0) (trait-arguments trait path subject))))
    (format nil "~A~@[<~{~A~^, ~}>~]" (trait-said-name trait)
            (and args
                 (not (and plain (= (length plain) (length args))
                           (every (lambda (a b) (equal (resolve a) (resolve b))) args plain)))
                 (mapcar #'type-said args)))))

(defun fill-words (text subject trait args)
  "TEXT, with the type SUBJECT where it has `{Self}`, and with each of ARGS
where it has the name of that type parameter of TRAIT in braces."
  (let ((names (cons "Self" (mapcar #'first (trait-params trait))))
        (types (cons subject args))
        (*as-rustc-names* t)
        (i 0))
    (with-output-to-string (out)
      (loop while (< i (length text))
            do (let* ((close (and (char= (char text i) #\{) (position #\} text :start i)))
                      (at (and close (position (subseq text (1+ i) close) names
                                               :test #'string=))))
                 (cond ((and at (nth at types))
                        (write-string (type-said (nth at types)) out)
                        (setf i (1+ close)))
                       (t (write-char (char text i) out)
                          (incf i))))))))

(defun closure-wanted-message (subject trait)
  "What rustc says of SUBJECT, a Box or a reference to one, that is given
where TRAIT is asked, which closures have, and has it not. A Box of what can
be called can be called, and so can a reference to that: so what rustc has
found by the time it gives up is that what is in the Box cannot be. NIL of
any other type, and any other trait."
  (let ((impl (closure-impl trait)) (in subject) (kind nil) (boxed nil))
    (when impl
      (setf kind (if (eq (fourth (timpl-self-type impl)) :shared) "Fn" "FnMut"))
      (loop
        (setf in (prune in))
        (cond ((eq (type-head in) :box) (setf boxed t in (second in)))
              ((not (ref-type-p in)) (return))
              ((not (second in)) (setf kind "Fn" in (third in)))
              ((string= kind "FnMut") (setf in (third in)))
              (t (return))))
      (when boxed
        (format nil "expected an `~A(~{~A~^, ~})` closure, found `~A`" kind
                (mapcar #'type-string (second (timpl-self-type impl))) (type-said in))))))

(defun unmet-message (subject trait args)
  "What rustc says where the type SUBJECT does not implement TRAIT<ARGS>."
  (let ((said (first (trait-words trait "message" subject args)))
        (*as-rustc-names* t))
    (cond (said (fill-words said subject trait args))
          ((closure-wanted-message subject trait))
          (t (format nil "the trait bound `~A: ~A` is not satisfied"
                     (type-said subject) (trait-said trait args subject))))))

(defun unmet-error (loc subject trait args &key label notes)
  "The error that rustc has where the type SUBJECT does not implement
TRAIT<ARGS>: E0277 at LOC, in the trait's words. LABEL is said beside the
mark, where the trait has nothing of its own to say there, and NOTES after
what the trait notes; both are filled in as FILL-WORDS does."
  (let ((*as-rustc-names* t))
    (flet ((filled (text) (fill-words text subject trait args)))
      (loc-error loc (unmet-message subject trait args)
                 :code "E0277"
                 :label (filled (or label
                                    (first (trait-words trait "label" subject args))
                                    (format nil "the trait `~A` is not implemented for `{Self}`"
                                            (trait-said trait args subject))))
                 :notes (mapcar (lambda (text) (list (filled text)))
                                (append (trait-words trait "note" subject args) notes))))))

(defun heading-fits-p (impl subject args)
  "Is IMPL written for the type SUBJECT and the trait's type arguments ARGS,
whatever its bounds ask, and of what size is one of those?"
  (and (not (head-apart-p (timpl-self-type impl) (prune subject)))
       (let* ((*tvs* *tvs*)
              (bindings (fresh-bindings (timpl-params impl) (timpl-env impl))))
         (flet ((written (ty) (if bindings (subst-params ty bindings) ty)))
           (with-trial-unification
             (and (unify (written (timpl-self-type impl)) subject)
                  (or (null args)
                      (and (= (length args) (length (timpl-args impl)))
                           (every (lambda (theirs mine) (unify (written theirs) mine))
                                  (timpl-args impl) args)))))))))

(defun matched-params (pattern ty)
  "PATTERN, a type that an impl is written for or a list of such, fits TY.
=> alist: the name of each type parameter in PATTERN -> the part of TY that
is in its place, as it is there: a number that nothing gave a type is still
the variable that says so."
  (let ((found '()))
    (labels ((walk (pattern ty)
               (cond ((atom pattern))
                     ((eq (car pattern) :param)
                      (unless (assoc (second pattern) found :test #'string=)
                        (push (cons (second pattern) ty) found)))
                     (t (let ((ty (prune ty)))
                          (when (consp ty)
                            (loop for a in pattern
                                  for b in ty
                                  do (walk a b))))))))
      (walk pattern ty))
    found))

(defun known-first (bindings)
  "BINDINGS, what the parameters of an impl are for a type and for the
trait's arguments, with what is known of a parameter before what is not: a
`BinaryHeap<_>` that is to be made `From<Vec<Slate>>` is a heap of Slate."
  (stable-sort (copy-list bindings)
               (lambda (a b) (and (not (unknown-type-p (cdr a))) (unknown-type-p (cdr b))))))

(defun unmet-leaf (subject trait args &optional (depth 0) (lent 0))
  "SUBJECT does not implement TRAIT<ARGS>. => (values subject trait args lent)
for what rustc says is not met: where one impl and no other is written for
the type, the first thing that impl asks which does not hold, and so on down.
A `&f64` is not Eq because an f64 is not, and that is what is said. LENT: how
many references were gone through first, to what they refer to: rustc then
points at what is borrowed, inside the `&`."
  (let ((fitting (and (< depth 8)
                      (not (member (type-head (prune subject)) '(:param :proj)))
                      ;; (a number that nothing has given a type to yet is still
                      ;; a number, and an impl is written for it or is not)
                      (not (unknown-type-p subject))
                      (remove-if-not (lambda (impl) (heading-fits-p impl subject args))
                                     (trait-impls trait)))))
    (when (and fitting (null (cdr fitting)))
      (let* ((impl (first fitting))
             (bindings (known-first
                        (append (matched-params (timpl-self-type impl) subject)
                                (and args (matched-params (timpl-args impl) args)))))
             ;; (a parameter of the impl that nothing asked about says: the B
             ;; of `impl PartialOrd<&B> for &A`, where what a `&A` is compared
             ;; with is not known. It is not known here either, and is said
             ;; as rustc says what it has not found out, `_`)
             (open (loop for name in (timpl-params impl)
                         unless (assoc name bindings :test #'string=)
                           collect (cons name (fresh)))))
        (dolist (bound (timpl-bounds impl))
          (let ((of (subst-params (bound-subject bound) bindings))
                (with (mapcar (lambda (arg) (subst-params arg (append bindings open)))
                              (bound-args bound))))
            ;; (a type parameter that is still there is one of what was asked
            ;; about, where every one of the impl's has its part of that)
            (when (and (every (lambda (name) (assoc name bindings :test #'string=))
                              (params-named-in (bound-subject bound)))
                       (eq (implements of (bound-trait bound) with) :no))
              (return-from unmet-leaf
                (unmet-leaf of (bound-trait bound) with (1+ depth)
                            (if (and (= lent depth) (ref-type-p (prune subject))
                                     (equal (bound-subject bound)
                                            (third (timpl-self-type impl))))
                                (1+ lent)
                                lent))))))))
    (values subject trait args lent)))

(defun peeled (ty)
  "TY without the references that it is behind: the T of `&&T`."
  (loop while (ref-type-p ty) do (setf ty (prune (third ty))))
  ty)

(defstruct (reason (:constructor make-reason (subject trait args path)))
  "What rustc says is not met where a type does not implement a trait: that
the type SUBJECT does not implement TRAIT<ARGS>. See UNMET-LEAVES."
  subject trait args
  path      ; how it is come to in an expression of the type that was asked about
  whole     ; the tuple it is within, where a tuple is by itself what was asked
  parent)   ; (subject trait args): what an impl asks it for, and nothing between

(defun unmet-leaves (subject trait args &optional (depth 0) path)
  "SUBJECT does not implement TRAIT<ARGS>. => everything that rustc says is
not met, each a REASON: where one impl and no other is written for the type,
each thing that the impl asks which does not hold, and so on down. UNMET-LEAF
has the first of them. A `(f32, Slate)` is not Ord because an f32 is not, and
because a Slate is not, and rustc says both.

The PATH of each is how it is come to in an expression of the type, as far
as that is written out: :LENT, to what a `&` borrows; (:PART i), to a part of
a tuple; :SOME, :OK and :ERR, to what is in one of those; and then :STOP. See
BLAMED-EXPR. Its WHOLE is the tuple that it is a part of, where a tuple is by
itself what was asked, Clone or Copy, with no impl written for it: rustc says
in which tuple, the outermost of them; and where there is such a tuple on
the way at all, it does not look into the expression. Its PARENT is what the
impl that asks it is for."
  (let ((fitting (and (< depth 8)
                      (not (member (type-head (prune subject)) '(:param :proj)))
                      (not (unknown-type-p subject))
                      (remove-if-not (lambda (impl) (heading-fits-p impl subject args))
                                     (trait-impls trait))))
        (leaves '()))
    (when (and fitting (null (cdr fitting)))
      (let* ((impl (first fitting))
             (self (timpl-self-type impl))
             (bindings (known-first (append (matched-params self subject)
                                            (and args (matched-params (timpl-args impl) args)))))
             (open (loop for name in (timpl-params impl)
                         unless (assoc name bindings :test #'string=)
                           collect (cons name (fresh))))
             (tuple (and (eq (type-head self) :tuple) (eq (type-head (prune subject)) :tuple)))
             (by-itself (and tuple (member (trait-name trait) '("Clone" "Copy") :test #'string=))))
        (dolist (bound (timpl-bounds impl))
          (let ((of (subst-params (bound-subject bound) bindings))
                (with (mapcar (lambda (arg) (subst-params arg (append bindings open)))
                              (bound-args bound))))
            (when (and (every (lambda (name) (assoc name bindings :test #'string=))
                              (params-named-in (bound-subject bound)))
                       (eq (implements of (bound-trait bound) with) :no))
              (let* ((asked (bound-subject bound))
                     (part (and tuple (position asked (rest self) :test #'equal)))
                     (step (cond ((member :stop path) nil)
                                 (by-itself :stop)
                                 ((and (ref-type-p (prune subject)) (equal asked (third self)))
                                  :lent)
                                 (part (list :part part))
                                 ((and (eq (type-head self) :option) (equal asked (second self)))
                                  :some)
                                 ((and (eq (type-head self) :result) (equal asked (second self)))
                                  :ok)
                                 ((and (eq (type-head self) :result) (equal asked (third self)))
                                  :err)
                                 (t :stop))))
                (dolist (leaf (unmet-leaves of (bound-trait bound) with (1+ depth)
                                            (if step (append path (list step)) path)))
                  ;; (what this impl asks itself, and not one further down)
                  (let ((direct (and (null (reason-whole leaf)) (null (reason-parent leaf)))))
                    (cond ((not by-itself)
                           (when direct (setf (reason-parent leaf) (list subject trait args))))
                          (t
                           (setf (reason-path leaf) (list :stop))
                           (when (or direct
                                     (and (reason-whole leaf)
                                          (equal (resolve (reason-whole leaf)) (resolve of))))
                             (setf (reason-whole leaf) (prune subject))))))
                  (push leaf leaves))))))))
    (if leaves
        (nreverse leaves)
        (list (make-reason subject trait args path)))))

(defun wrapped-in-p (expr name)
  "Is the expression EXPR `NAME(x)`: one thing in `Some`, `Ok` or `Err`?"
  (and (eq (car expr) :call)
       (consp (second expr))
       (eq (car (second expr)) :path)
       (equal (car (last (second (second expr)))) name)
       (third expr)
       (null (cdr (third expr)))))

(defun blamed-expr (where path)
  "The expression inside the expression WHERE that PATH leads to: see
UNMET-LEAVES. It is followed for as long as the expression is written as the
path goes, and no further than a pair of brackets."
  (dolist (step path where)
    (cond ((gethash where *parenthesized*) (return where))
          ((and (eq step :lent) (eq (car where) :ref))
           (setf where (third where)))
          ((and (consp step) (eq (car where) :tuple) (nth (second step) (second where)))
           (setf where (nth (second step) (second where))))
          ((and (member step '(:some :ok :err))
                (wrapped-in-p where (ecase step (:some "Some") (:ok "Ok") (:err "Err"))))
           (setf where (first (third where))))
          (t (return where)))))

(defun said-place (where &optional path)
  "The place that WHERE is: itself, or where the expression WHERE begins.
With PATH, where what PATH leads to begins, inside the expression: see
BLAMED-EXPR."
  (if (and (consp where) (keywordp (car where)))
      (expr-start (blamed-expr where path))
      where))

(defun say-kept (e)
  "Say the error E with whatever else is wrong with the program, which is
gone on with. What is only being tried fails here instead, with nothing said
(see FROM-UNSATISFIED)."
  (cond (*trail* (error e))
        (t (setf *type-faults* t)
           (keep-move-errors (list e)))))

(defun borrowed-would-do-p (subject trait args)
  "Would a `&SUBJECT` or a `&mut SUBJECT` implement TRAIT<ARGS>? Anything is
Clone that is borrowed."
  (or (eq (implements (list :ref nil subject) trait args) :yes)
      (eq (implements (list :ref t subject) trait args) :yes)))

(defun say-unmet (where subject trait args &key label notes then)
  "Say that the type SUBJECT does not implement TRAIT<ARGS>, as rustc says
it: E0277, in the trait's words, of each type that is the reason. WHERE is
the place, or the expression that is of the type and that something was
given: that is pointed at where it begins, or inside it, at what is of the
type that is the reason, as far as it is written out (BLAMED-EXPR). LABEL and
NOTES are UNMET-ERROR's; THEN is more notes, which come last, after what
is noted of the type that the reason is in."
  (if *trail*
      (say-kept (unmet-error (said-place where) subject trait args :label label
                             :notes (append notes then)))
      (let ((required (let ((*as-rustc-names* t))
                        (format nil "required for `~A` to implement `~A`"
                                (type-said subject) (trait-said trait args subject))))
            (given (and (consp where) (keywordp (car where))))
            (said '()))
        ;; each thing that is the reason: an impl may ask several that fail
        (dolist (reason (unmet-leaves subject trait args))
          (let* ((of (reason-subject reason))
                 (leaf (reason-trait reason))
                 (with (reason-args reason))
                 (whole (reason-whole reason))
                 (parent (reason-parent reason))
                 (at (if given (blamed-expr where (reason-path reason)) where))
                 (e (cond
                      ;; (rustc keeps to what was asked where the reason is the
                      ;; same type and another trait: a struct that is not Clone
                      ;; is not ToOwned, and that is what it says)
                      ((or (and (eq leaf trait) (equal (resolve of) (resolve subject)))
                           (and (not (eq leaf trait))
                                (or (equal (resolve of) (resolve subject))
                                    (equal (resolve of) (peeled (resolve subject))))))
                       (unmet-error (said-place where) subject trait args
                                    :label label :notes (append notes then)))
                      ;; a part of a tuple, which is Clone by itself
                      (whole
                       (unmet-within-error (said-place where) of whole leaf
                                           (unless (equal (resolve whole) (resolve subject))
                                             (list (list required)))))
                      ;; of what was given and written here, where borrowing it
                      ;; would do, rustc says what the impl is for, which a `&`
                      ;; in front would make so: an `Option<Pebble>` is not
                      ;; Clone, where it is the Pebble that is not
                      ((and given parent
                            (not (member (car at) '(:macro :vec-repeat)))
                            (apply #'borrowed-would-do-p parent))
                       (destructuring-bind (outer its-trait its-args) parent
                         (unmet-error (said-place at) outer its-trait its-args
                                      :notes (cons required then))))
                      (t
                       (unmet-error (said-place at) of leaf with
                                    :label (and (eq leaf trait) label)
                                    :notes (append (and (eq leaf trait) notes)
                                                   (list required) then)))))
                 (asked (list (resolve of) leaf (mapcar #'resolve with))))
            ;; (what two parts of the type both lack is said once, of the
            ;; first: a pair of two things that are not Eq)
            (unless (member asked said :test #'equal)
              (push asked said)
              (say-kept e))))))
  t)

(defun require-bound (where bound)
  "Say what rustc says if BOUND is not met, at WHERE: of a type that is
written out, in a declaration. An associated type that is not the one asked
for is E0271, and a trait that is not implemented E0277. True if something
was said."
  (let ((subject (prune (bound-subject bound)))
        (trait (bound-trait bound))
        (args (bound-args bound)))
    (cond ((not (eq (implements subject trait args (bound-assoc bound)) :no)) nil)
          (t
           (dolist (name (mismatched-types-of bound))
             (say-mismatch where subject trait args name
                           (cdr (assoc name (bound-assoc bound) :test #'string=))))
           ;; (the trait itself may be implemented, and only what comes of it wrong)
           (when (or (null (bound-assoc bound))
                     (eq (implements subject trait args) :no))
             (say-unmet where subject trait args))
           t))))

(defun say-mismatch (where subject trait args name wanted)
  "Say that the associated type NAME, of TRAIT<ARGS> as the type SUBJECT
implements it, is not the type WANTED that a bound asks: rustc's E0271."
  (say-kept
   (let ((*as-rustc-names* t))
     (loc-error (said-place where)
                (format nil "type mismatch resolving `<~A as ~A>::~A == ~A`"
                        (type-said subject) (trait-said trait args subject) name
                        (type-said wanted))
                :code "E0271"))))

(defun mismatched-types-of (bound)
  "BOUND is not met. The names of the associated types that it asks to be
something else than the one impl written for its type makes them: rustc says
that as well, and first."
  (let* ((subject (prune (bound-subject bound)))
         (trait (bound-trait bound))
         (args (bound-args bound))
         (fitting (and (bound-assoc bound)
                       (not (tv-p subject))
                       (not (member (type-head subject) '(:param :proj)))
                       (remove-if-not (lambda (impl) (heading-fits-p impl subject args))
                                      (trait-impls trait)))))
    (when (and fitting (null (cdr fitting)))
      (let* ((impl (first fitting))
             (bindings (append (matched-params (timpl-self-type impl) subject)
                               (and args (matched-params (timpl-args impl) args))))
             ;; (an `<F as Future>::Output` of an F that is no future is
             ;; nothing yet: it is not known to be something else)
             (*awaited* '()))
        (loop for (name . wanted) in (bound-assoc bound)
              for theirs = (let ((ty (cdr (assoc name (timpl-assoc impl) :test #'string=))))
                             (and ty (given-its-own (subst-params ty bindings) name (bound-own bound))))
              when (and theirs (null (params-named-in theirs))
                        (not (could-unify theirs wanted)))
                collect name)))))

(defun params-named-in (ty)
  "The names of the type parameters that the type TY mentions."
  (let ((ty (prune ty)))
    (cond ((atom ty) nil)
          ((eq (car ty) :param) (list (second ty)))
          (t (remove-duplicates (append (and (closure-parameter-name ty)
                                             (list (closure-parameter-name ty)))
                                        (loop for part in (type-parts ty)
                                              append (params-named-in part)))
                                :test #'string=)))))

(defun stands-for-another-p (syn gfn)
  "Is SYN, the type of a parameter as it is written, a type parameter of GFN
that stands for another type here: the `F` of an `F: Fn(T) -> K`? See
STANDING-TYPE."
  (and (consp syn) (eq (car syn) :t-path) (null (cdr (second syn)))
       (let ((name (car (second syn))))
         (and (assoc name (getf (cdr (gfn-item gfn)) :generics) :test #'equal)
              (not (member name (gfn-params gfn) :test #'parameter-written-p))))))

(defun unmet-place (use bound &optional argument-first)
  "Where rustc says that BOUND, which USE asks, is not met: at the type that
a turbofish gives the type parameter; or at the one argument that is of a
type which mentions it; or else at the name of what is called. A place, or
the expression that is the argument: see SAY-UNMET. With ARGUMENT-FIRST, the
argument before the turbofish: so it is for an associated type that is not
the one asked for.

Of a method that is called as one, `x.f(y)`, a parameter of its impl is
mentioned by the type of `x` as well, which makes two where `y` mentions it:
so it is the name there, and an argument only for a parameter of the
method's own.

Of a function of a trait of the library's, what the trait asks of `Self` is
said of a method at the argument of the type that the trait is given,
`a.eq(&b)`; and for a trait that is given none, where the method takes another
`Self` beside, at `a` itself: `a.cmp(&b)`."
  (let* ((node (use-node use))
         (gfn (use-template use))
         (origin (bound-origin bound))
         (own (and (gfn-p gfn) (last (gfn-params gfn) (gfn-own gfn))))
         (of-trait (and (gfn-p gfn) (equal (first (gfn-params gfn)) "Self")))
         (names (and origin
                     (let ((names (params-named-in (bound-subject origin))))
                       ;; (what the function has for a parameter itself comes
                       ;; before one of its impl's: the `S` of `[T]: Join<S>`)
                       (or (and (null (intersection names own :test #'string=))
                                (intersection (remove-duplicates
                                               (mapcan #'params-named-in (bound-args origin))
                                               :test #'string=)
                                              own :test #'string=))
                           (and of-trait (equal names '("Self"))
                                (eq (car node) :method-call)
                                (remove "Self" (mapcan #'params-named-in (bound-args origin))
                                        :test #'string=))
                           names))))
         (callee (and (consp node) (eq (car node) :call) (second node)))
         (args (and (consp node)
                    (case (car node)
                      (:call (third node))
                      (:method-call (fifth node)))))
         (given (and (consp node)
                     (case (car node)
                       (:call (and (consp callee) (eq (car callee) :path) (third callee)))
                       (:method-call (fourth node))
                       (:path (third node))))))
    (or (use-said-at use)
        (and (gfn-p gfn) names (null (cdr names))
             (flet ((turbofish ()       ; the type that a turbofish gave
                      (let* ((declared (mapcar #'first (getf (cdr (gfn-item gfn)) :generics)))
                             (at (position (name-given-back (first names)) declared
                                           :test #'string=))
                             (syn (and at (nth at given))))
                        (and syn (node-loc syn))))
                    (argument ()        ; the one argument of a type that mentions it
                      (when (and (eq (car node) :method-call)
                                 (not (member (first names) own :test #'string=)))
                        (cond ((not of-trait) (return-from argument nil))
                              ((equal names '("Self"))
                               (return-from argument
                                 (and (cl:some (lambda (ty) (equal (params-named-in ty) '("Self")))
                                               (fsig-params (gfn-sig gfn)))
                                      (expr-start (second node)))))))
                      (let* ((sig (gfn-sig gfn))
                             (declared (cond ((= (length args) (length (fsig-params sig)))
                                              (fsig-params sig))
                                             ((= (length args) (length (fsig-all-params sig)))
                                              (fsig-all-params sig))))
                             (written (mapcar #'second (getf (cdr (gfn-item gfn)) :params)))
                             (of (loop for ty in declared
                                       for arg in args
                                       for at from (- (length written) (length args))
                                       when (and (member (first names) (params-named-in ty)
                                                         :test #'string=)
                                                 ;; (an `F: Fn(T) -> K` is an F, and
                                                 ;; mentions no K)
                                                 (let ((syn (and (>= at 0) (nth at written))))
                                                   (or (not (stands-for-another-p syn gfn))
                                                       ;; (and an `I: IntoIterator` is what
                                                       ;; `I::Item` is said of)
                                                       (and (eq (car syn) :t-path)
                                                            (equal (first names)
                                                                   (format nil "~A::Item"
                                                                           (car (second syn))))))))
                                         collect arg)))
                        (and of (null (cdr of)) (first of)))))
               (if argument-first
                   (or (argument) (turbofish))
                   (or (turbofish) (argument)))))
        (cond ((and callee (consp callee)) (expr-start callee))
              ((and (consp node) (eq (car node) :method-call))
               ;; (what is asked of the things that a range counts through,
               ;; where the range is written there, `(1..=n).sum()`, is said of
               ;; where it starts)
               (let ((recv (second node)))
                 (if (and (consp recv) (eq (car recv) :range) (consp (second recv))
                          (gfn-p gfn) (eq (type-head (gfn-self-type gfn)) :iter))
                     (expr-start (second recv))
                     (name-loc node))))
              ((consp node) (expr-start node))))))

(defun type-kind-word (ty)
  "What rustc calls the kind of type that TY is, where it says that a method
exists for it: a struct, an enum, a reference."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:ref (if (second ty) "mutable reference" "reference"))
      (:ptr "raw pointer")
      ;; (the items of a parameter that is an iterator are a parameter here,
      ;; `T::Item`: see STANDING-TYPE)
      (:param (if (search "::" (second ty)) "associated type" "type parameter"))
      (:proj "associated type")
      (:array "array")
      (:slice "slice")
      (:tuple "tuple")
      ((:option :result) "enum")
      (:adt (let ((adt (adt-of ty)))
              (if (and adt (eq (adt-kind adt) :enum)) "enum" "struct")))
      (:dyn "trait object")
      (:fn "fn pointer")
      (:std "struct")
      (t (cond ((eq ty :unit) "unit type")
               ((or (keywordp ty) (null ty))
                (if (member ty '(:string :path-buf :os-string :c-str :c-string)) "struct" "type"))
               (t "struct"))))))

(defun impl-bound-p (use bound)
  "Is BOUND, which USE asks, one that an impl asks of its type parameters,
USE being a call of a method of that impl, `x.f()`: and not one that the
method asks, of a parameter of its own or, with a `where` of its own, of one
of the impl's? (Called by its path, `Pair::f(x)`, the function is like any
other, and an argument is what has the type.)"
  (let ((gfn (use-template use)) (origin (bound-origin bound)) (node (use-node use)))
    (and (gfn-p gfn) origin (gfn-self-type gfn)
         (consp node) (eq (car node) :method-call)
         (not (member origin (gfn-own-bounds gfn)))
         (let ((own (last (gfn-params gfn) (gfn-own gfn)))
               (names (params-named-in (bound-subject origin))))
           (and names
                (notany (lambda (name) (member name own :test #'string=)) names))))))

(defun says-what-is-given-p (use bound)
  "Is there in the type that the function of USE gives an associated type that
BOUND, which USE asks, has to say: `<[T] as Join<S>>::Output`, of `[T]:
Join<S>`? rustc has to know that type to look at the method at all: where the
bound cannot hold there is no such method for what it is called on, as there
is none where the impl's own bounds do not. (Where only an argument shows
that it does not, the bound is one like any other.)"
  (let ((gfn (use-template use)) (origin (bound-origin bound)))
    (labels ((said-in-p (ty)
               (let ((ty (prune ty)))
                 (cond ((atom ty) nil)
                       ((eq (car ty) :proj)
                        (and (eq (get (third ty) 'trait) (bound-trait origin))
                             (equal (second ty) (bound-subject origin))))
                       (t (cl:some #'said-in-p (type-parts ty)))))))
      (and (gfn-p gfn) origin (said-in-p (fsig-ret (gfn-sig gfn)))))))

(defun solve-bound (bound use finally)
  "Is BOUND, which USE requires, met? Settles what follows for the types:
the trait's type arguments, its associated types. NIL while the type it is
about is not known well enough to say; an error if it is not met."
  (let ((subject (prune (bound-subject bound)))
        (trait (bound-trait bound))
        (node (use-node use)))
    (flet ((unmet ()
             ;; (it is said, and the use is left there: nothing is made for it)
             (cond ((and (use-failed use) (trait-std trait)
                         (not (getf (cdr (trait-item trait)) :pub)))
                    ;; one of the library's that has no name for a program,
                    ;; and is asked of what another that is not met is asked
                    ;; of: `P: Pattern + FromBothEnds`. That one was said
                    nil)
                   (t
                    ;; (the type as the bound has it, and not as it is by now: a
                    ;; number that nothing gave a type is said to be that)
                    (let ((fallback (and (consp node) (node-loc node)))
                          (of (bound-subject bound)))
                      (dolist (name (mismatched-types-of bound))
                        (say-mismatch (or (unmet-place use bound t) fallback)
                                      of trait (bound-args bound) name
                                      (cdr (assoc name (bound-assoc bound) :test #'string=))))
                      (say-unmet (or (unmet-place use bound) fallback)
                                 of trait (bound-args bound)
                                 :notes (use-notes use)))))
             (unless (use-failed use) (setf (use-failed use) t))
             t))
      (cond
        ((and (tv-p subject) (eq (tv-kind subject) :any)) nil)
        ;; in a template's own declaration: taken on trust. (Not in its body,
        ;; checked as written: there a type parameter has what its bounds
        ;; promise it, and what an impl for every type gives it.)
        ((and (type-has-params-p subject) (not *as-written*)) t)
        (t
         (let ((impls (remove-if-not
                       (lambda (impl)
                         (with-trial-unification
                           (and (unify (timpl-self-type impl) subject)
                                (every #'unify (timpl-args impl) (bound-args bound)))))
                       ;; the impls that the table has for it, each ready for
                       ;; use: see IMPL-FOR-USE. What a bound in scope promises
                       ;; comes before them where it can be what is asked, as
                       ;; rustc has it: `u64: From<T>` says nothing of whether
                       ;; a u64 is made From a u8, and the table still does
                       (loop for template in (or (and (eq (type-head subject) :dyn)
                                                      (object-impls-of trait subject (bound-args bound)))
                                                 (and *as-written*
                                                      (promised-impls-for trait subject (bound-args bound)))
                                                 (candidate-impls subject trait (bound-args bound)))
                             for usable = (if (timpl-params template)
                                              (impl-for-use template subject)
                                              template)
                             when usable collect usable))))
           (cond
             ((and impls (or (null (cdr impls)) finally))
              (let ((impl (first impls)))
                (unify (timpl-self-type impl) subject)
                (mapc #'unify (timpl-args impl) (bound-args bound))
                ;; (what the impl asks in its turn, of types that are not
                ;; known yet, is said where this is when it turns out not to
                ;; hold: a `Vec<_>` that is to be Ord, of a `Vec<Chert>`)
                (note-chosen impl)
                ;; (and what it says of the types is known from here on, as it
                ;; is to rustc: of `rows.concat()`, what the rows are of)
                (settle-what-it-asks impl node (unmet-place use bound) finally)
                (loop for (name . ty) in (bound-assoc bound)
                      do (let ((theirs (cdr (assoc name (timpl-assoc impl) :test #'string=))))
                           (when (and theirs
                                      (not (unify ty (given-its-own theirs name (bound-own bound)))))
                             (say-mismatch (or (unmet-place use bound t)
                                               (and (consp node) (node-loc node)))
                                           (bound-subject bound) trait (bound-args bound) name ty)
                             (setf (use-failed use) t))))
                t))
             (impls nil)                ; several fit: more has to be known
             ((implements-by-nature-p subject trait)
              (dolist (name (settle-by-nature subject bound))
                (say-mismatch (or (unmet-place use bound t) (and (consp node) (node-loc node)))
                              (bound-subject bound) trait (bound-args bound) name
                              (cdr (assoc name (bound-assoc bound) :test #'string=)))
                (setf (use-failed use) t))
              t)
             ((and (tv-p subject) (not finally)) nil) ; a literal may yet be a type that fits
             ;; the table has no impl: the trait is not implemented (docs/adr/0021)
             (t (unmet)))))))))

(defun settle-what-says (ty use)
  "TY is an associated type of an impl that USE is of, and may hang on one of
another impl: then the bound of USE that is to say what it is does so now, if
it can, and the rest of what the impl asks is left for later."
  (let ((unknown (type-vars-in ty)))
    (when unknown
      (setf (use-bounds use)
            (remove-if (lambda (bound)
                         (and (cl:some (lambda (entry) (member (prune (cdr entry)) unknown))
                                       (bound-assoc bound))
                              (solve-bound bound use nil)))
                       (use-bounds use))))))

(defun settle-bounds-of (use finally)
  "Settle what can be settled of USE's bounds. True if any was."
  (let ((progress nil))
    (setf (use-bounds use)
          (remove-if (lambda (bound)
                       (when (solve-bound bound use finally) (setf progress t)))
                     (use-bounds use)))
    progress))

(defun settle-what-it-asks (impl node said-at finally)
  "IMPL is the one that is meant, of something in the expression NODE: what it
asks in its turn is settled as far as it can be, and where that does not hold it
is said at SAID-AT."
  (let ((its (timpl-use impl)))
    (when its
      (unless (use-node its)
        (setf (use-node its) node
              (use-said-at its) said-at))
      (settle-bounds-of its finally))))

(defun item-given (impl node)
  "The type of what is gone through by IMPL, an impl of Iterator or of
IntoIterator, for the expression NODE. What the impl asks may be what tells it:
`impl<T, A: Iterator<Item = T>> Iterator for Both<A>`."
  (let ((item (prune (iterator-item-type impl))))
    (when (tv-p item) (settle-what-it-asks impl node node nil))
    item))

(defun require-of-call (node bounds &optional (at :method) notes)
  "NODE is a call of a method of the library that asks BOUNDS of the types
it is found for: see ASKING, in src/library/builtins.lisp. Each is asked of
the table (docs/adr/0021). One that is known not to hold is E0277; one that
hangs on a type which is not known yet is asked again when the body has been
gone through. AT is where rustc says it: at the name of the method, at the
receiver (:RECEIVER), or at the first argument (:ARGUMENT); or it is the place
itself, or the expression that is of the type, for what is no call: see
SAY-UNMET. NOTES are said after it."
  (let* ((method (eq (car node) :method-call))
         ;; (called by its path, `Ord::cmp(&a, &b)`, the receiver is the first
         ;; of the arguments; and where it is only named, there is neither)
         (args (case (car node)
                 (:method-call (fifth node))
                 (:call (third node))))
         (receiver (if method (second node) (first args)))
         (argument (if method (first args) (second args)))
         ;; (what a function is given is what rustc looks into; of a method,
         ;; it is the place)
         (use (note-use
               (make-use :bounds (copy-list bounds) :chosen t :node node :notes notes
                         :said-at (case at
                                    (:receiver (and receiver
                                                    (if method (expr-start receiver) receiver)))
                                    (:argument (and argument
                                                    (if method (expr-start argument) argument)))
                                    ((:method :impl) nil)
                                    (t at))))))
    (settle-bounds-of use nil)))

(defun settle-iterators (&optional (among nil among-p))
  "Where a type parameter is only known to be an iterator of what is known,
the `I` of a `struct Runs<I: Iterator> { ahead: Peekable<I> }` that was handed
a `.peekable()`: every iterator is one type here, and that is what it is. With
AMONG, of those inference variables only: a method is about to be looked for
on what is made of them."
  (when (listp *uses*)
    (let ((iterator (std-trait "Iterator")))
      (dolist (use *uses*)
        (dolist (bound (use-bounds use))
          (let ((subject (prune (bound-subject bound)))
                (item (assoc "Item" (bound-assoc bound) :test #'string=)))
            (when (and item (eq (bound-trait bound) iterator)
                       (tv-p subject) (eq (tv-kind subject) :any)
                       (or (not among-p)
                           (and (member subject among)
                                ;; (a number will do, of whatever type)
                                (let ((item (prune (cdr item))))
                                  (not (and (tv-p item) (eq (tv-kind item) :any)))))))
              (unify subject (list :iter (cdr item))))))))))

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
type's own name is in, for a struct or an enum, and of a trait object the
one that its trait is in. One that belongs to an impl of a trait (GFN says) or
to no type at all is named where it is written, and so is a method of an enum
that the runtime has, as an IpAddr is: no function that is compiled from Rust
goes into the runtime's package."
  (let ((self (and self (prune self))))
    (cond ((or (atom self) (and gfn (gfn-impl gfn))) (here-package))
          ((eq (car self) :adt)
           (let ((home (symbol-package (second self))))
             (if (member home *own-packages*) (here-package) home)))
          ((eq (car self) :dyn) (symbol-package (first (second self))))
          (t (here-package)))))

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

(defun impl-made (impl)
  "IMPL is that of a type that is known, and all is checked. Where it has a
parameter that the type alone does not tell, and what the impl asks does,
`impl<T, A: Iterator<Item = T>> Iterator for Both<A>`, it is one that is only
to be looked at: the one that is made of it."
  (if (timpl-use impl)
      (progn
        (settle-what-it-asks impl nil nil nil)
        (let ((types (mapcar (lambda (binding) (resolve (cdr binding))) (timpl-bindings impl))))
          (if (every #'concrete-type-p types)
              (impl-instance (timpl-template impl) types)
              impl)))
      impl))

(defun impl-instance (template types &key lenient)
  "The impl made from TEMPLATE, `impl<T> Trait for Wrapper<T>`, for TYPES."
  (let* ((table (or (timpl-instances template)
                    (setf (timpl-instances template) (make-hash-table :test 'equal))))
         (made (gethash types table)))
    (cond
      ;; one of the library's, or a derive's: it has no functions, and the
      ;; impl for these types is the template written out for them
      ((built-in-impl-p template)
       (or made
           (let ((bindings (mapcar #'cons (timpl-params template) types)))
             (check-instantiation-depth types (format nil "impl ~A" (trait-name (timpl-trait template))))
             (flet ((written (ty) (resolve (subst-params ty bindings))))
               (set-table table types
                          (make-timpl :trait (timpl-trait template)
                                      :self-type (written (timpl-self-type template))
                                      :args (mapcar #'written (timpl-args template))
                                      :explicit-args (timpl-explicit-args template)
                                      :assoc (loop for (name . ty) in (timpl-assoc template)
                                                   collect (cons name (written ty)))
                                      :derived (timpl-derived template)
                                      :env (timpl-env template) :crate (timpl-crate template)
                                      :source (timpl-source template)
                                      :template template :bindings bindings))))))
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
             (setf (timpl-work impl) (hold-back-defaults impl (impl-work impl item)))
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
    (:const (destructuring-bind (made gvar types &rest more) (rest entry)
              (declare (ignore made more))
              (remhash types (gconst-instances (gvar-template gvar)))))
    (:impl (let* ((impl (second entry))
                  (table (timpl-instances (timpl-template impl))))
             (when table (remhash (mapcar #'cdr (timpl-bindings impl)) table))))
    (:impl-fn (let ((held (fsig-held-back (fourth (fourth entry)))))
                (setf (held-back-wanted held) nil)))
    (:object (let ((made (second entry)))
               (remhash (cons (trait-sym (object-functions-trait made)) (object-functions-args made))
                        (crate-objects (object-functions-crate made)))))
    (:object-type (let ((made (second entry)))
                    (remhash (object-type-key (object-methods-type made))
                             (object-functions-types (object-methods-functions made)))))))

(defun forget-adt-instance (adt)
  (let ((made (get (first (adt-instance-of adt)) 'adt-instances)))
    (when made (remhash (rest (adt-instance-of adt)) made))))

(defun pointed-at (ty)
  "What the type TY, a reference or a pointer that owns what it points at, is to.
NIL of any other type."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:ref (third ty))
      (:box (second ty))
      (:std (or (rc-inner ty) (pin-inner ty))))))

(defun hold-back-defaults (impl work)
  "WORK, what there is to compile for IMPL, which was made from a template,
without the methods that its trait provides, where IMPL is for a pointer to a
pointer: each of those is compiled when something calls it. Rust compiles no
method before something does; and here it does not matter when one is, but for
this. Where `impl<A: Scan + ?Sized> Scan for &A` has a method from the trait
that hands on `&self`, the one of `&X` asks for the impl of `&&X`, and were the
same method of that compiled too, it would ask for the next, without end."
  (if (or (trait-std (timpl-trait impl))
          (not (pointed-at (or (pointed-at (timpl-self-type impl)) :unit))))
      work
      (remove-if (lambda (entry)
                   (destructuring-bind (impl kind &rest data) entry
                     (when (and (eq kind :fn)
                                (member (tmethod-name (third data)) (timpl-defaults impl)
                                        :test #'string=))
                       (setf (fsig-held-back (second data)) (make-held-back :impl impl :work entry)))))
                 work)))

(defun want-held-back (sig)
  "SIG is called, or is there to be: where it is a method that was held back, it
is to be compiled."
  (let ((held (fsig-held-back sig)))
    (when (and held (not *as-written*))
      (let ((again (schedule-p sig)))   ; (by a file that has to stand on its own)
        (unless (and (held-back-wanted held) (not again))
          (setf (held-back-wanted held) t)
          (push (lambda () (setf (held-back-wanted held) nil)) *undo-log*)
          (push (list :impl-fn (held-back-impl held) nil (held-back-work held)) *pending*))))))

(defun want-all-held-back (trait ty)
  "A value of the type TY is made an object of TRAIT, which has each method that
TY has."
  (dolist (impl (trait-impls-for trait ty))
    (loop for entry being the hash-values of (timpl-methods impl)
          do (when (fsig-p entry) (want-held-back entry)))))

(defun link-impl (tentative instance)
  "Give the functions of TENTATIVE, an impl over inference variables, the
Lisp names they have in INSTANCE, the impl those turned out to mean."
  (maphash (lambda (name sig)
             (let ((real (gethash name (timpl-methods instance))))
               (when (and (fsig-p sig) (fsig-p real))
                 (when (fsig-called sig) (want-held-back real))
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

(defun require-settled (use)
  "USE is a use of a function of the library's, and nothing more will be found
out of the types of the body. A bound of it that is about a type that is not
known, or that several impls could meet for want of knowing, is E0283: `let
made = rows.collect();` does not say what is made. rustc says it at the
variable that is of such a type, where the `let` gives it none."
  (unless (or *tainted* *type-faults* *as-written* (use-failed use))
    (dolist (bound (use-bounds use))
      (let* ((subject (prune (bound-subject bound)))
             (unknown (find-if (lambda (v) (eq (tv-kind v) :any)) (type-vars-in subject))))
        (when (and unknown
                   (or (tv-p subject)
                       (cdr (candidate-impls subject (bound-trait bound) (bound-args bound)))))
          (let ((let (find-if (lambda (entry) (member unknown (type-vars-in (car entry))))
                              *untyped-lets* :from-end t)))
            (coded-error (if let (node-loc (cdr let)) (name-loc (use-node use)))
                         "E0283" "type annotations needed~@[ for `~A`~]"
                         (and let (not (tv-p (prune (car let)))) (type-string (car let))))
            (return)))))))

(defun require-said (gfn types node)
  "GFN, a function of the library's that has no body, is used at NODE with its
type parameters as TYPES, and nothing more will be found out of them. One that
neither its parameters nor its result have in them can only be said, as in
`size_of::<u8>()`: where it was not, that is E0282. So it is of one that is
how long an array is, as in `row.first_chunk::<4>()`: the call is made of it."
  (loop with said = (cons (fsig-ret (gfn-sig gfn)) (fsig-all-params (gfn-sig gfn)))
        for name in (gfn-params gfn)
        for type in types
        do (when (and (tv-p type)
                      (labels ((within-p (ty)
                                 (or (equal ty (list :param name))
                                     (and (consp ty) (cl:some #'within-p ty))))
                               (length-p (ty)
                                 (and (consp ty)
                                      (or (and (eq (car ty) :array) (equal (third ty) (list :param name)))
                                          (cl:some #'length-p ty)))))
                        (or (not (within-p said)) (length-p said))))
             (error (loc-error (name-loc node) "type annotations needed"
                               :code "E0282"
                               :label (format nil "cannot infer type of the type parameter `~A` ~
                                                   declared on the function `~A`"
                                              name (getf (cdr (gfn-item gfn)) :name)))))))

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
           (note-self-asked types)
           (let ((unknown (and (not (gfn-emit template)) ; (its form is made of what is known)
                               (position-if-not (if *as-written* #'settled-type-p #'concrete-type-p)
                                                types)))
                 (self (gfn-self-type template)))
             (when (gfn-emit template)
               (unless (use-failed use) (require-said template types (use-node use)))
               (require-settled use))
             (when (and unknown (>= unknown (- (length (gfn-params template)) (gfn-own template)))
                        (assoc (const-key (nth unknown (gfn-params template))) (gfn-env template)
                               :test #'string=))
               (let ((node (use-node use)))
                 (error (loc-error (name-loc (if (eq (car node) :call) (second node) node))
                                   "type annotations needed" :code "E0284"
                                   :label (format nil "cannot infer the value of the const parameter `~A` ~
                                                       declared on the function `~A`"
                                                  (nth unknown (gfn-params template))
                                                  (getf (cdr (gfn-item template)) :name))))))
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
           ;; (nothing is made for types that do not meet its bounds: that has been said)
           ;; (nor while the body is only checked as written)
           ;; (nor for a function of the library's that has no body: a call
           ;; of it is a form in line)
           (unless (or (use-failed use) *as-written* (gfn-emit template))
             (setf (fsig-sym (use-sig use))
                   (fsig-sym (fn-instance (settled-template template (use-node use)) types
                                          :where (use-node use)))))))
          (timpl
           (when (and *as-written* (use-chosen use) (every #'settled-type-p types))
             (settle-bounds-of use t))
           (when (and (not *as-written*)
                      (every #'concrete-type-p types)
                      (if (use-chosen use)
                          (progn (settle-bounds-of use t) t)
                          (compiles-p (settle-bounds-of use t)))
                      (not (use-failed use)))
             (link-impl (use-impl use) (impl-instance template types)))))))))

;;; ------------------------------------------------------------------
;;; A generic body, checked as it is written (docs/adr/0023)
;;;
;;; The body of something generic is checked where it is declared, on a copy
;;; of its tree that is then let go: with each type parameter standing for
;;; itself, and no more known of it than its bounds say. What it asks of a
;;; parameter is found in what the bounds promise (PROMISED-IMPLS), and
;;; noted of the node as it was written (DECIDE). Nothing is made from a
;;; template meanwhile. The types of an instance are those of its own check,
;;; later: the back end and the checks of ownership read them from there.

(defun call-as-written (bounds thunk)
  "Call THUNK, which checks a generic body as it is written, where BOUNDS is
what is asked of its type parameters."
  (let ((*as-written* t)
        (*params-as-promised* t)
        (*scope-bounds* (append bounds *scope-bounds*))
        (*promises* '())
        (*objects* nil)
        (*implied* '())
        (*from-template* nil)
        (*default-self* nil)
        (*trait-implemented* nil)
        (*provided-by* nil)
        (*pending* '()))
    (funcall thunk)))

(defun self-bounds (item self)
  "What the `where` of the fn ITEM asks of `Self`, which is SELF there: a
list of BOUND. (GENERIC-SCOPE leaves them out: they are asked of nothing
that is chosen at a use.) They may name a type parameter of the fn's own:
`fn made<U>(self) -> U where Self: Into<Option<U>>`."
  (let ((asked (loop for (subject-syn syns) in (getf (cdr item) :where)
                     when (simple-path-p subject-syn "Self") append syns)))
    (when asked
      (let ((*self-type* self)
            (*type-env* (append (and (getf (cdr item) :generics) (generic-scope item))
                                *type-env*)))
        (loop for syn in asked
              for bound = (bound-from-syntax self syn)
              when bound collect bound)))))

(defun check-template-fn (item gfn)
  "Check the body of the generic function that GFN is, written as ITEM."
  (when (getf (cdr item) :body)
    (let ((copy (copy-ast item)))
      (call-as-written (append (gfn-bounds gfn)
                               (and (gfn-self-type gfn)
                                    (let ((*type-env* (append (fsig-env (gfn-sig gfn)) *type-env*)))
                                      (self-bounds item (gfn-self-type gfn)))))
                       (lambda ()
                         (check-fn copy
                                   (let ((*type-env* (append (fsig-env (gfn-sig gfn)) *type-env*)))
                                     (signature-as-written copy (gfn-name gfn)
                                                           (gfn-self-type gfn)))))))))

(defun signature-as-written (item path self-type)
  "The signature of the fn ITEM, which is something generic, for when its
body is checked as it is written: PATH is what it is called and SELF-TYPE
what `Self` is. It is written again there, the one that it was declared with
having been made before the bounds were all that is known: a type of the
signature that a bound says, `Self::Owned` in `impl<T: Tidied> Neat for T`,
is the one that is promised, and no impl of the table's is asked."
  (make-signature item path nil :self-type self-type :generic t))

(defun check-template-impl-fn (impl member)
  "Check the body of MEMBER, a function of the impl block that IMPL, a
template, was declared from: `impl<T: Area> Area for Fenced<T>`."
  (let ((entry (gethash (getf (cdr member) :name) (timpl-methods impl))))
    (when (and entry (getf (cdr member) :body))
      (let* ((copy (copy-ast member))
             (*self-type* (timpl-self-type impl))
             (bounds (let ((*type-env* (impl-env impl t))
                           ;; (a method may ask `I: IntoIterator<Item = A::Item>`, of
                           ;; what the impl asks of A)
                           (*scope-bounds* (append (timpl-bounds impl) *scope-bounds*)))
                       (append (timpl-bounds impl)
                               ;; (what the method asks beside: of its own
                               ;; type parameters, of other types, of `Self`)
                               (if (gfn-p entry)
                                   (gfn-bounds entry)
                                   (nth-value 2 (generic-scope member)))
                               (self-bounds member (timpl-self-type impl))))))
        (call-as-written bounds
                         (lambda ()
                           ;; (what `Self::Owned` is, of a trait above, is asked
                           ;; here: of the bounds, and not of the table)
                           (let ((*type-env* (impl-env impl t))
                                 (*trait-implemented* (timpl-trait impl)))
                             (check-fn copy
                                       (signature-as-written
                                        copy (impl-path impl (getf (cdr member) :name))
                                        (timpl-self-type impl))))))))))

(defun check-template-const (gvar member)
  "Check the value of MEMBER, which GVAR is: a constant of an impl of a type
alone that depends on the impl's type parameters."
  (let ((*self-type* (gvar-self-type gvar)))
    (call-as-written (gconst-bounds (gvar-template gvar))
                     (lambda ()
                       (let ((*type-env* (third (gvar-home gvar))))
                         (check-value-as-written (copy-ast (getf (cdr member) :value))
                                                 (gvar-type gvar) (gvar-self-type gvar)))))))

(defun check-template-impl-const (impl member)
  "Check the value of MEMBER, a constant of the impl block that IMPL, a
template, was declared from: `const SIDES: u32 = T::SIDES + 1;`."
  (let ((gvar (gethash (getf (cdr member) :name) (timpl-consts impl)))
        (value (getf (cdr member) :value)))
    (when (and gvar value)
      (let ((copy (copy-ast value))
            (*self-type* (timpl-self-type impl)))
        (call-as-written (timpl-bounds impl)
                         (lambda ()
                           (let ((*type-env* (impl-env impl t)))
                             (check-value-as-written copy (gvar-type gvar)
                                                     (timpl-self-type impl)))))))))

(defun promised-of-a-trait (trait)
  "What is known where something of TRAIT is checked as it is written: that
`Self` has the trait, and what its heading asks of its own type parameters,
`trait Take<I: Iterator>`, by which an `I::Item` is Iterator's. Each a BOUND,
that of `Self` first."
  (let ((names (trait-param-names trait)))
    (cons (make-bound :subject (list :param "Self") :trait trait
                      :args (mapcar (lambda (name) (list :param name)) names))
          (with-trait-scope (trait)
            (let ((*type-env* (append (mapcar (lambda (name) (cons name (list :param name))) names)
                                      *type-env*)))
              (plain-bounds (getf (cdr (trait-item trait)) :where) names))))))

(defun check-provided-const (trait member)
  "Check MEMBER, a constant of TRAIT, with `Self` standing for itself: its
type, which names what it names where the trait is written, and its value
where the trait provides one, `const DOUBLE: u32 = Self::SIDES * 2;`."
  (let* ((self (list :param "Self"))
         (value (getf (cdr member) :value))
         (copy (and value (copy-ast value))))
    (call-as-written
     (promised-of-a-trait trait)
     (lambda ()
       (let* ((promise (first (promised-impls trait self)))
              (*type-env* (impl-env promise))
              (*self-type* self))
         (with-trait-scope (trait)
           (let ((type (resolve (resolve-type (getf (cdr member) :type)))))
             (when copy
               (check-value-as-written copy type self)))))))))

(defun check-provided-fn (trait member)
  "Check MEMBER, a method of TRAIT, with `Self` standing for itself, of which
all that is known is that it implements TRAIT: its signature, which names
what it names where the trait is written, and its body where the trait
provides one."
  (let* ((self (list :param "Self"))
         (copy (copy-ast member)))
    (call-as-written
     (promised-of-a-trait trait)
     (lambda ()
       (let* ((promise (first (promised-impls trait self)))
              (*type-env* (impl-env promise))
              (*self-type* self)
              (*provided-by* trait))
         (with-trait-scope (trait)
           (multiple-value-bind (env own bounds) (generic-scope copy)
             (declare (ignore env own))
             (let ((sig (make-signature copy (format nil "~A::~A" (trait-name trait)
                                                     (getf (cdr member) :name))
                                        nil :self-type self :generic t))
                   (*scope-bounds* (append bounds (self-bounds copy self)
                                           ;; (and what the trait asks of them all:
                                           ;; `trait Sounding where u64: From<Self>`)
                                           (nth-value 2 (generic-scope
                                                         (list :fn :where (getf (cdr (trait-item trait))
                                                                                :where))))
                                           (self-bounds (trait-item trait) self)
                                           *scope-bounds*)))
               (when (getf (cdr member) :body)
                 (check-fn copy sig))))))))))

;;; What the check finds wrong is said of the body where it is written, with
;;; what is wrong with the rest of the program, and of no instance of it.

(defun refusing-as-written (written thunk)
  "Call THUNK, which checks as written the generic body that WRITTEN is: a
fn or a const of the program, as the parser made it. What is wrong with it is
kept with what is wrong with the rest of the program (CONTAINING-ERRORS), and
the body is noted as refused: none of its instances is checked, there is
nothing more to say of them (REFUSED-AS-WRITTEN-P)."
  (let ((kept (and (consp *move-errors*) (car *move-errors*)))
        (dropped *dropped*))
    (containing-errors
      (handler-bind ((rust-compile-error
                       (lambda (e) (declare (ignore e)) (refuse-as-written written))))
        (funcall thunk)))
    ;; (what was kept on the way, and gone on after)
    (unless (and (eq kept (and (consp *move-errors*) (car *move-errors*)))
                 (eq dropped *dropped*))
      (refuse-as-written written))))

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
