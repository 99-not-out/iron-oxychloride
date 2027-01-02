;;;; codegen.lisp -- typed AST -> Lisp forms: infrastructure, places, patterns

(in-package :clrust.compiler)

(defvar *overflow-checks* t
  "When true (a debug build), integer overflow panics. When false (a release
build), arithmetic wraps silently.")

(defvar *fn-block* nil "Name of the block that `return` leaves.")
(defvar *fn-block-used* nil)
(defvar *told-from* nil
  "True in the body of a `#[track_caller]`, which is told where it was called
from, and not in a closure there.")
(defvar *uses-floats* nil "Set when the body being generated does float arithmetic.")
(defvar *uses-lisp* nil "Set when the body being generated contains lisp!(...).")
(defvar *referenced-globals* nil "Consts and statics the code being generated reads.")
(defvar *calls-functions* nil "Set when the code being generated calls a Rust function.")

(defun mentions-float-p (ty)
  (let ((ty (prune ty)))
    (cond ((float-type-p ty) t)
          ((consp ty) (cl:some #'mentions-float-p (cdr ty)))
          (t nil))))

(defun number-type (ty)
  "The Lisp type of the Rust type TY, if that is a type of numbers: what a
variable that holds one is declared to be, so that the Lisp compiler works on
it as the machine has it, and not as a pointer to it."
  (let ((ty (prune ty)))
    (cond ((or (int-type-p ty) (float-type-p ty)) (cl-type ty))
          ;; a number that is only looked at, through a &, is the number
          ;; itself: it is a &mut that has to say where the number is kept
          ((and (ref-type-p ty) (not (second ty))) (number-type (third ty))))))

(defun type-declaration (typed)
  "The DECLARE, in a list, for TYPED: a list of (variable . Lisp type). It has
a clause for each type, as a person writes one; and where nothing is typed
there is no declaration, and the list is empty."
  (let ((clauses '()))
    (loop for (variable . type) in typed
          do (let ((clause (find type clauses :key #'second :test #'equal)))
               (if clause
                   (nconc clause (list variable))
                   (setf clauses (nconc clauses (list (list 'type type variable)))))))
    (and clauses `((declare ,@clauses)))))

(defvar *gen-loops* nil "Loops enclosing the code being generated, innermost first.")
(defvar *lp-names* nil "LP -> plist of block names and whether they were used.")

(defmacro defgen ((head &rest fields) &body body)
  "Define how to compile the AST node (HEAD . FIELDS) to a Lisp form. FIELDS
are the fields of that kind of node, as it is declared: see NODE-TAKEN-APART."
  (node-taken-apart 'defgen head fields)
  `(setf (get ,head 'generator)
         (lambda (node)
           (declare (ignorable node))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defun gen-plain (node)
  "The Lisp form computing the Rust expression NODE, before any conversion
its context asked for."
  (let ((form (funcall (or (get (car node) 'generator)
                           (rust-error node "cannot compile ~S yet" (car node)))
                       node)))
    ;; a `&mut T` passed where `&T` is wanted: a locative decays to its value
    (if (and (eq (info node :coerce) :shared) (locative-ref-p (ty-of node)))
        (through-form form)
        form)))

(defun lent-items-form (form ty)
  "FORM is a `&mut` of the type TY, a row, an Option or a Result, that is gone
through: each thing in it as a `&mut`, which one that is changed in place is
itself."
  (let ((heap (container-type-p (second ty))))
    (cond ((member (type-head ty) '(:option :result)) `(lent-one-iter ,form ,heap))
          (heap `(vec-iter ,form))
          (t `(vec-iter-mut ,form)))))

(defun convert-form (node form)
  "FORM computes NODE's own value. Where NODE stands, the checker may have
asked for more: a trait object, an iterator, another type by way of Into."
  (converted-form form (info node :coerce) (ty-of node)))

(defun held-form (form how lent)
  "FORM, of a struct, as HOW, (from to how), says: see HELD-AS-OBJECT. LENT: it
is only lent, and so is what it holds."
  (destructuring-bind (from to how) how
    (let ((fields (adt-fields (adt-of (resolve from)))) (it (gensym "HELD")))
      `(let ((,it ,form))
         (,(adt-ctor (adt-of (resolve to)))
          ,@(loop for (field . more) on fields
                  for form = `(,(field-accessor field) ,it)
                  for type = (field-type field)
                  collect (if more
                              form
                              (converted-form form how (if lent (list :ref nil type) type)))))))))

(defun converted-form (form coerce ty)
  "FORM, of a value of the type TY, as COERCE asks for it: see CONVERT-FORM."
  (if (consp coerce)
      (ecase (first coerce)
        ;; (a trait object made from a reference has been lent what it holds)
        (:dyn (dyn-form form (second coerce) (not (ref-type-p (prune ty)))))
        ;; Rc<T> as Rc<dyn Trait>: of a struct, the same Rc
        (:shared-dyn (let ((held (resolve (second coerce))))
                       (if (struct-type-p held)
                           form
                           (let ((how (drop-descriptor held)))
                             `(rc-as-object ,form ',(object-type-key held)
                                            ,(and (container-type-p held) t)
                                            ,@(when how `(',how)))))))
        ;; (a `&mut &[u8]` keeps the bytes' place itself)
        (:io (cond ((and (ref-type-p (prune ty)) (placed-form form ty)))
                   ((locative-ref-p ty)
                    ;; (and a `&mut` to another is as good as the other)
                    (let ((form (values (behind-form form ty))))
                      (if (lent-io-p ty) `(lend ,form) form)))
                   (t (io-object-form form (second coerce)))))
        ;; (a `&mut` to a closure is a locative: the closure is what is in it)
        (:lent-fn (lent-fn-form (values (deref-all form ty)) (peel ty)))
        ;; (what is in an `AssertUnwindSafe`, as it is asked for)
        (:vouched-for
         (destructuring-bind (of how) (rest coerce)
           (converted-form `(,(field-accessor (first (adt-fields (adt-of of)))) ,form)
                           how (vouched-for of))))
        (:upcast form)
        ;; (a struct, as one that does not know what it holds: HELD-AS-OBJECT)
        (:held (held-form form (rest coerce) (ref-type-p (prune ty))))
        ;; (an array in a Box, as a row of any length: see ARRAY-AS-ROW)
        (:row `(vec-from ,form))
        (:iter (user-iter-form form (second coerce) (locative-ref-p ty)))
        (:into-iter (into-iter-form form (second coerce)))
        ;; a `Range<T>` that is a value of its own: see builtins-ranges.lisp
        (:range-iter (range-iter-form (values (deref-all form ty)) (second coerce)))
        (:range-bounds (range-bounds-form (values (deref-all form ty)) (second coerce)))
        (:key-bounds (key-bounds-form (values (deref-all form ty)) (second coerce)))
        (:as-iter `(as-iter ,form))
        (:lent-items (lent-items-form form (second coerce)))
        (:hash-iter (hash-iter-form form (second coerce)))
        ;; several, one after the other: see NOTE-STEPS
        (:steps
         (dolist (step (cddr coerce) form)
           (setf form (converted-form form step ty))))
        ;; (the place of a place: what is there is the reference)
        (:through (loop repeat (third coerce) do (setf form (through-form form)))
         form)
        ;; a `Deref` of the program's: what is lent it may have been a `&mut`
        (:own-deref
         (destructuring-bind (sig from) (rest coerce)
           (call-form sig (if (and (locative-ref-p from) (eq (fsig-self-kind sig) :ref))
                              (through-form form)
                              form))))
        (:deref (if (third coerce)
                    (deref-mut-form form (second coerce) (fourth coerce))
                    (values (deref-all form (second coerce) nil nil (fourth coerce)))))
        ;; (the conversion, or what gives it now that the types are known)
        (:into (let ((conversion (second coerce)))
                 (conversion-form (if (functionp conversion) (funcall conversion) conversion)
                                  form (third coerce)))))
      form))

(defun gen (node)
  "The Lisp form computing the Rust expression NODE, for a use that leaves
the value where it is. A value made here that will need dropping is a
temporary of the statement: see drops.lisp."
  (taken-check node nil)
  (when (pointer-coercion node) (return-from gen (pointer-form node)))
  (let ((form (convert-form node (gen-plain node))))
    (if (temporary-p node) (temp-form form (ty-of node) node) form)))

(defun gen-forward (node)
  "The form for NODE, which stands for another expression: a macro call's
expansion, say. What becomes of the value is that expression's business."
  (convert-form node (gen-plain node)))

(defun gen-taken (node)
  "The form for the value of NODE where it is taken, to be stored or passed
along, before any conversion that its context asked for. Rust copies a `Copy`
value read out of a place; where that value is a heap object here, so must
we. Any other value is moved: if it will need dropping, that is its new
owner's to do, and the place it came from is left with nothing to drop."
  (taken-check node t)
  (let ((made (made-box-root node)))
    (if made
        ;; `*head.take()?`: what a Box that is in no variable holds is taken
        ;; by taking the Box. No place is left behind to mark, or to drop.
        (gen-value made)
        (let ((form (gen-plain node)) (ty (ty-of node)))
          (cond ((not (place-expr-p node)) form)
                ;; a closure, or a pair of them: only it knows whether it owns anything
                ((and (maybe-owning-p ty) (place-root-own-p node))
                 (note-move node)
                 `(take-if-owning ,form ,(needs-copy-p ty)))
                ((needs-copy-p ty) (copy-form form ty))
                ((moved-p node) (note-move node) `(shiftf ,form '%moved))
                (t (note-move node) form))))))

(defun gen-value (node)
  "Like GEN, for a value about to be stored or passed along: see GEN-TAKEN.
Who owns the value is settled first, and what the checker asked to be made of
it comes after."
  (if (pointer-coercion node)
      (gen node)
      (convert-form node (gen-taken node))))

(defun own-self-forms (sig self forms)
  "FORMS, the body of a function with the signature SIG, in which the
variable SELF is the receiver. Taken by value, it is the function's to drop."
  (if (and (eq (fsig-self-kind sig) :value) (needs-drop-p (fsig-called-on sig)))
      `((let ((,self ,self)) ,@(owned-forms self (fsig-called-on sig) forms)))
      forms))

(defun deref-all (form ty &optional to-rc to-guard layers to-lazy to)
  "FORM computes a value of type TY. Returns a form for what lies behind all
its references, boxes, Rcs and guards, and that inner type. With TO-RC, an Rc
is as far as it goes: the pointer, not what it points at. With TO-GUARD, a
Ref or a RefMut is; with TO-LAZY, a LazyLock or a ManuallyDrop, which are
shown as what they are. With LAYERS, what that many Rcs
and guards point at is. With TO, a type that is come to on the way, that is
as far as it goes."
  (let ((ty (prune ty))
        (to (and to (resolve to)))
        (pinned nil))                   ; what TY was a Pin of
    (loop
      (when (and to (equal (resolve ty) to)) (return))
      (when (and (pin-inner ty)
                 (not (and to-rc (rc-inner (unpinned ty))))
                 (not (and to-guard (guard-inner (unpinned ty)))))
        (setf ty (unpinned ty) pinned t))
      (case (type-head ty)
        (:ref (when (locative-ref-p ty) (setf form (through-form form)))
         (setf ty (prune (third ty)))
         ;; (that step is one of those that LAYERS counts)
         (when (and (shiftf pinned nil) layers (zerop (decf layers))) (return)))
        (:box (setf ty (prune (second ty)))
         (when (and (shiftf pinned nil) layers (zerop (decf layers))) (return)))
        (t (setf pinned nil)
           (cond ((and (rc-inner ty) (not to-rc))
                  (setf form `(rc-cell-value ,form)
                        ty (prune (rc-inner ty))))
                 ((and (guard-inner ty) (not to-guard))
                  (setf form `(guard-value ,form)
                        ty (prune (guard-inner ty))))
                 ;; (a LazyLock makes what it holds, if this is the first look)
                 ((and (lazy-inner ty) (not to-lazy))
                  (setf form `(lazy-value ,form)
                        ty (prune (lazy-inner ty))))
                 ((cow-inner ty)
                  (setf form `(cow-value ,form)
                        ty (prune (cow-inner ty))))
                 ((and (kept-inner ty) (not to-lazy)) (setf ty (prune (kept-inner ty))))
                 ((number-inner ty) (setf ty (prune (number-inner ty))))
                 (t (return)))
           (when (and layers (zerop (decf layers))) (return)))))
    (values form ty)))

(defun behind-references-form (form ty)
  "FORM computes a value of the type TY: => a form for what is behind the
references that it begins with, and the type of that, which is what a pattern
takes apart (BEHIND-REFERENCES)."
  (let ((ty (prune ty)))
    (loop while (eq (type-head ty) :ref)
          do (when (locative-ref-p ty) (setf form (through-form form)))
             (setf ty (prune (third ty))))
    (values form ty)))

(defun seen-as (form type view)
  "FORM computes a value of the type TYPE, which the function of the
library's that is called was promised an `AsRef<VIEW>` of. => a form of what
is to be looked at: the value itself, of a type of the library's, since the
runtime can tell what it is; and of a type of the program's, what its own
`as_ref` gives."
  (multiple-value-bind (behind inner) (deref-all form type)
    (let ((impl (and (eq (type-head inner) :adt)
                     ;; (a Component is the library's, and its impls have no functions)
                     (find-if (lambda (impl) (and (gethash "as_ref" (timpl-methods impl))
                                                  (equal (resolve (first (timpl-args impl))) view)))
                              (trait-impls-for (std-trait "AsRef") inner)))))
      (cond ((null impl) behind)
            (t (when (timpl-params impl) (setf impl (impl-for-use impl inner)))
               `(,(fsig-sym (gethash "as_ref" (timpl-methods impl))) ,behind))))))

(defun guard-layer-p (ty)
  "Is the first thing among the references and boxes that TY is, that is
neither, a Ref or a RefMut?"
  (let ((ty (prune ty)))
    (loop
      (case (type-head ty)
        (:ref (setf ty (prune (third ty))))
        (:box (setf ty (prune (second ty))))
        (t (return (and (guard-inner ty) t)))))))

(defun guarded-locative (form ty)
  "FORM computes a value of the type TY, which GUARD-LAYER-P is true of: =>
the form of a `&mut` to what the guard has borrowed, a locative to where the
RefCell keeps it."
  (let ((guard (gensym "GUARD")))
    `(let ((,guard ,(deref-all form ty nil t)))
       (locative (guard-value ,guard)))))

(defun deref-mut-form (form ty layers)
  "FORM computes a value of the type TY, a `&mut` to a RefMut: => the form of
the `&mut` to what the RefMut has borrowed. That is the thing itself, where
it is a heap object."
  (multiple-value-bind (inner-form inner) (deref-all form ty nil nil layers)
    (if (container-type-p inner)
        inner-form
        (guarded-locative form ty))))

(defun operand (node)
  "NODE's value with any references looked through (for arithmetic and comparison)."
  (let ((coerce (info node :coerce)))
    (when (and (consp coerce) (eq (first coerce) :steps))
      (return-from operand (values (deref-all (gen node) (second coerce)))))
    (if (and (consp coerce) (eq (first coerce) :deref) (not (third coerce)))
        ;; (`text += &rc`: some of what is to be looked through has been, to
        ;; make the `&str` that is wanted of the `&Rc<str>`)
        (destructuring-bind (from mut layers) (rest coerce)
          (declare (ignore mut))
          (values (deref-all (gen node) (nth-value 1 (deref-all nil from nil nil layers)))))
        (values (deref-all (gen node) (ty-of node))))))

(defvar *row-places* '()
  "An entry for each `for` whose body is being written and whose variable is
a `&mut` that is a place, as the `x` of `for x in row.iter_mut()` is where
the row holds numbers: (VAR STAND-IN THROUGH). VAR is the variable. STAND-IN
is the symbol that is written for it meanwhile, which is the name of nothing
else, so that a variable of the body's that takes the same name is not taken
for it. THROUGH is what is written wherever the body goes through the
variable, to what it is the place of: (loc-value NAME), and that very list
each time, so that the loop can tell those from every other use of the
variable. See ROW-PLACES-LOOP, which is what it is all for.")

(defun var-ref (var)
  (let ((standing-in (assoc var *row-places* :test #'eq)))
    (cond (standing-in (second standing-in))
          ((eq (var-kind var) :repl) `(symbol-value ',(var-sym var)))
          (t (var-sym var)))))

(defun through-form (form)
  "A form for what is at the place that FORM computes: FORM is of a `&mut`
that is a place."
  (let ((entry (and (symbolp form) (find form *row-places* :key #'second :test #'eq))))
    (cond (entry (third entry))
          ;; (the place that was made one just now: `&mut r`, looked behind)
          ((eq (type-head form) 'locative) (second form))
          (t `(loc-value ,form)))))

(defun replace-in-code (new old tree)
  "TREE, which is Lisp code, with NEW wherever OLD is: OLD is a symbol or a
form, and is told by EQ. A part of TREE that OLD is not in is the same conses
as it was."
  (cond ((eq tree old) new)
        ((atom tree) tree)
        (t (let ((parts '()) (changed nil) (tail tree))
             (loop while (consp tail)
                   do (let ((part (replace-in-code new old (car tail))))
                        (unless (eq part (car tail)) (setf changed t))
                        (push part parts))
                      (setf tail (cdr tail)))
             (when (and tail (eq tail old))
               (setf changed t tail new))
             (if changed
                 (nreconc parts tail)
                 tree)))))

(defun simple-form-p (form)
  (or (symbolp form) (constantp form)))

(defun progn-form (forms)
  (cond ((null forms) nil)
        ((null (cdr forms)) (first forms))
        (t `(progn ,@forms))))

;;; Which variant of an enum a value is, where there are many. Asked one after
;;; another, `(cond ((typep x 'a) ..) ((typep x 'b) ..) ..)`, each answer leaves
;;; SBCL with one thing more that X is not, and what it does with all of them
;;; grows much faster than they do: 80 variants took it 20 seconds. A TYPECASE of
;;; nothing but structs is a jump, and so is a CASE of keywords.

(defparameter *many-variants* 16
  "How many variants may be asked for one after another: a chain reads better,
and is no slower up to here.")

(defun variant-test (test)
  "Where TEST, one of COMPILE-PATTERN's, asks which variant something is, and
no more: true, the form of that thing, and the variants that it may be, those
that are structs and those that are keywords."
  (if (atom test)
      nil
      (case (first test)
        (typep (destructuring-bind (of type) (rest test)
                 (and (consp type) (eq (first type) 'quote) (symbolp (second type))
                      (values t of (list (second type)) '()))))
        (eq (destructuring-bind (of key) (rest test)
              (and (keywordp key) (values t of '() (list key)))))
        (or (let ((form nil) (structs '()) (keywords '()))
              (loop for part in (rest test)
                    for first = t then nil
                    do (multiple-value-bind (which of types keys) (variant-test part)
                         (unless (and which (or first (equal of form)))
                           (return-from variant-test nil))
                         (setf form of
                               structs (append structs types)
                               keywords (append keywords keys))))
              (values t form structs keywords))))))

(defun of-many-variants (clauses)
  "The form for CLAUSES, each (tests . body) as a COND would have them but with
its tests in a list, where those at the head of them ask for many variants of
one thing; or NIL."
  (let ((thing nil) (seen '()) (structs '()) (keywords '()) (shared '()) (left clauses))
    (flet ((unseen (variants)
             (let ((new (set-difference (remove-duplicates variants) seen)))
               (setf seen (append new seen))
               (remove-if-not (lambda (variant) (member variant new)) variants))))
      (loop
        (destructuring-bind (&optional tests &rest body) (first left)
          (multiple-value-bind (which of types keys)
              (and (null (rest tests)) (variant-test (first tests)))
            (unless (and which (or (null seen) (equal of thing)))
              (return))
            (setf thing of
                  types (unseen types)
                  keys (unseen keys))
            ;; (what is done for either is written once: a pattern that is both has
            ;; no names in it)
            (when (and types keys (not (and (null (rest body)) (atom (first body)))))
              (let ((name (make-symbol "SAME")))
                (push `(,name () ,@body) shared)
                (setf body `((,name)))))
            (when types (push (cons types body) structs))
            (when keys (push (cons keys body) keywords))
            (pop left)))))
    (when (> (length seen) *many-variants*)
      (let ((others (cond ((null left) '())
                          ((null (car (first left))) (cdr (first left)))
                          (t (list (clauses-form left))))))
        (when (and structs keywords others
                   (not (and (null (cdr others)) (atom (first others)))))
          (let ((name (make-symbol "OTHERS")))
            (push `(,name () ,@others) shared)
            (setf others `((,name)))))
        (flet ((clauses (found wrap)
                 (append (loop for (variants . body) in (reverse found)
                               collect `(,(if (rest variants) (funcall wrap variants) (first variants))
                                         ,@body))
                         (and others `((t ,@others))))))
          (let* ((of-structs (and structs `(typecase ,thing
                                             ,@(clauses structs (lambda (types) `(or ,@types))))))
                 (of-keywords (and keywords `(case ,thing ,@(clauses keywords #'identity))))
                 (form (if (and structs keywords)
                           `(if (symbolp ,thing) ,of-keywords ,of-structs)
                           (or of-structs of-keywords))))
            (if shared `(flet ,(reverse shared) ,form) form)))))))

(defun clauses-form (clauses)
  "CLAUSES, each (tests . body) with its tests in a list, as the COND that they
are, or as what is better where they are many."
  (or (of-many-variants clauses)
      `(cond ,@(loop for (tests . body) in clauses
                     collect `(,(and-form tests) ,@body)))))

(defun and-form (tests)
  (cond ((null tests) t)
        ((rest tests) `(and ,@(mapcar (lambda (test) (and-form (list test))) tests)))
        ;; (`matches!(part, Part::Mast(_) | Part::Jib(_) | ..)`)
        ((and (consp (first tests)) (eq (car (first tests)) 'or)
              (of-many-variants (list (list tests t)))))
        (t (first tests))))

(defun wrap-form (ty form)
  "FORM reduced modulo 2^bits into the integer type TY."
  (if (int-signed-p ty)
      `(wrap-signed ,(int-bits ty) ,form)
      `(ldb (byte ,(int-bits ty) 0) ,form)))

;;; ------------------------------------------------------------------
;;; Places

(defvar *to-change* nil
  "True while a place is written that something is about to be changed in: what
a raw pointer is to has to be there, then, and not only seen as what it is.")

(defun gen-place (expr &optional freeze)
  "A SETF-able form for the place EXPR. With FREEZE, sub-expressions are
evaluated once into temporaries; returns (values bindings place). FREEZE is
:FOR-GOOD where the place is to be kept, as a `&mut` to it is: then a variable
that says which object the place is a part of, or which part, is read once
too, and what it is given afterwards does not move the place."
  (let ((bindings '()))
    (labels ((frozen (form)
               (if (or (not freeze)
                       (if (eq freeze :for-good) (constantp form) (simple-form-p form)))
                   form
                   (let ((tmp (gensym "P")))
                     (push (list tmp form) bindings)
                     tmp)))
             (object (base)
               (frozen (deref-all (gen base) (ty-of base))))
             ;; (where a struct is that is the number in it, and that BASE is or
             ;; leads to: what is read once is what leads to it)
             (number-place (base)
               (let ((ty (prune (ty-of base))))
                 (loop while (or (eq (type-head ty) :box) (kept-inner ty))
                       do (setf ty (prune (or (kept-inner ty) (second ty)))))
                 (cond ((not (number-struct-p ty)) (deref-all (frozen (gen base)) (ty-of base)))
                       ((place-expr-p base) (place base))
                       (t (object base)))))
             (place (e)
               (ecase (car e)
                 ;; (a static that holds a number is read through THE: the place is the variable)
                 (:path (let ((form (gen e)))
                          (if (and (consp form) (eq (car form) 'the)) (third form) form)))
                 (:field
                  (let ((path (place-path e)))
                    (or (and path (captured path)) ; the closure being written took it
                        (progn
                          (when (and path (not *in-place*)) (note-path path))
                          (let* ((field (info e :field))
                                 (*in-place* (and path t))
                                 (number (and field (number-field-p field)))
                                 (obj (if number (number-place (second e)) (object (second e)))))
                            (cond ((null field) `(svref ,obj ,(info e :tuple-index)))
                                  ((and number freeze) obj)
                                  (t `(,(field-accessor field) ,obj))))))))
                 (:index
                  (let* ((obj (object (second e)))
                         (index (frozen (let ((*to-change* nil)) (gen-value (third e)))))
                         (reader (info e :index-impl))
                         (writer (info e :index-mut-impl)))
                    (cond ((info e :map-index)
                           (destructuring-bind (map by) (info e :map-index)
                             `(hash-map-index ,obj ,(asked-key-form index (third map) (third by)
                                                                    (btree-map-type-p map)))))
                          ((info e :deque-index) `(deque-ref ,obj ,index))
                          ((null reader) `(vref ,obj ,index))
                          ;; x[i] on a type of yours: `index` gives the element,
                          ;; `index_mut` a `&mut` to it
                          ((null writer) (call-form reader obj index))
                          ((container-type-p (ty-of e)) (call-form writer obj index))
                          (t `(loc-value ,(call-form writer obj index))))))
                 (:unary
                  (let* ((inner (third e)) (inner-type (unpinned (ty-of inner))))
                    (cond ((locative-ref-p inner-type) (through-form (frozen (gen inner))))
                          ((ptr-type-p inner-type)
                           (pointed-form (frozen (gen inner)) (third inner-type)
                                         (and *to-change* (second inner-type))))
                          ((rc-inner inner-type) `(rc-cell-value ,(frozen (gen inner))))
                          ((guard-inner inner-type) `(guard-value ,(frozen (gen inner))))
                          ((lazy-inner inner-type) `(lazy-value ,(frozen (gen inner))))
                          ((cow-inner inner-type) `(cow-value ,(frozen (gen inner))))
                          ((and (or (eq (type-head inner-type) :box) (kept-inner inner-type))
                                (place-expr-p inner))
                           (place inner))
                          ;; (what a Box that was just made holds is nowhere yet:
                          ;; a place that is to be kept is made for it)
                          ((eq freeze :for-good)
                           (let ((tmp (gensym "P")))
                             (push (list tmp (gen inner)) bindings)
                             tmp))
                          (t (gen inner))))))))
      (let ((result (place expr)))
        (values (nreverse bindings) result)))))

(defun place-form (expr) (nth-value 1 (gen-place expr)))

(defun place-to-change-form (expr) (let ((*to-change* t)) (place-form expr)))

(defun gen-locative (expr)
  "A form making a first-class `&mut` to the place EXPR: to the place that
it is now. `&mut row[i]` is a reference to one element, and goes on being one
to that element when `i` is counted on; `&mut at.depth` is one to a field of
what `at` points at now, wherever `at` is made to point later."
  (cond ((and (eq (car expr) :unary) (eq (second expr) :deref)
              (locative-ref-p (ty-of (third expr))))
         (gen (third expr)))            ; &mut *r is r
        ((place-expr-p expr)
         (multiple-value-bind (bindings place)
             (let ((*to-change* t)) (gen-place expr :for-good))
           (let ((form (if (eq (type-head place) 'loc-value)
                           (second place) ; (the number of a struct that is one: that is lent already)
                           `(locative ,place))))
             (cond ((null bindings) form)
                   ((and (null (rest bindings)) (eq form (first (first bindings))))
                    (second (first bindings)))
                   (t `(let* ,bindings ,form))))))
        (t (let ((tmp (gensym "TMP")))
             `(let ((,tmp ,(gen-value expr))) (locative ,tmp))))))

(defun fixed-locative (place)
  "A form making a first-class `&mut` to PLACE, a SETF-able form that a
pattern came to. A place is a variable, or a part of an object: which object,
and which part of it, is worked out here, once, and not again each time the
reference is used. So the reference is to what the pattern matched, whatever
the variable that was matched is given afterwards."
  (if (atom place)
      `(locative ,place)
      (let* ((bindings '())
             (arguments (mapcar (lambda (argument)
                                  (if (constantp argument)
                                      argument
                                      (let ((tmp (gensym "P")))
                                        (push (list tmp argument) bindings)
                                        tmp)))
                                (cdr place))))
        (if bindings
            `(let* ,(nreverse bindings) (locative (,(car place) ,@arguments)))
            `(locative ,place)))))

;;; ------------------------------------------------------------------
;;; Patterns

(defun literal-test (lit form ty)
  (let ((value (gen lit)) (ty (prune ty)))
    (cond ((eq ty :bool) (if value form `(not ,form)))
          ((eq ty :char) `(char= ,form ,value))
          ((member ty '(:str :string)) `(string= ,form ,value))
          ((float-type-p ty) `(= ,form ,value))
          (t `(eql ,form ,value)))))

(defvar *pattern-path* nil
  "While a pattern is compiled: the path of the place it is matched against,
if that is a variable or a field of one. See PLACE-PATH.")
(defvar *pattern-owner* nil
  "While a pattern is compiled: the path of the nearest place that what it
is matched against is in.")

(defun gen-scrutinee (node)
  "The form for NODE, whose value a pattern is about to take apart. Where
that is a place, the pattern says what parts of it are referred to; taking it
apart is not a use of the whole of it."
  (let ((*in-place* (or *in-place* (and (place-path node) t))))
    (gen node)))

(defun constant-pattern-form (pat)
  "A form for the value of the constant that the pattern PAT names: what it
refers to, if it is a reference, as what it is compared with is what the
pattern's subject refers to."
  (let ((g (info pat :gvar)))
    (cond (g (pushnew g *referenced-globals*)
             (values (deref-all (gvar-sym g) (gvar-type g))))
          ;; i32::MAX, f64::EPSILON: the library's, which are written out
          (t (gen (info pat :const))))))

(defun compile-pattern-at (pat form node)
  "COMPILE-PATTERN, for a pattern matched against the value of the expression NODE."
  (let ((*pattern-path* (and node (place-path node))))
    (compile-pattern pat form)))

(defun compile-pattern (pat form)
  "Compile PAT against FORM, a form that can be evaluated repeatedly to get
the value being matched. Returns (values tests bindings): a list of test
forms, and an alist of (var . value-form)."
  (let ((tests '()) (bindings '()))
    (labels
        ((test (form) (push form tests))
         (walk-fields (pats indices accessors obj &optional path fields)
           (loop for p in pats
                 for i in indices
                 do (when i
                      (let ((*pattern-path* (and path fields (append path (list (nth i fields))))))
                        (walk p (funcall (nth i accessors) obj))))))
         (walk (pat form &aux (path *pattern-path*) (owner (or *pattern-path* *pattern-owner*))
                             (*pattern-path* nil) (*pattern-owner* owner))
           (when (info pat :as-path)
             (return-from walk (let ((*pattern-path* path)) (walk (info pat :as-path) form))))
           ;; (a part that the closure being written took is a variable of its own)
           (when (and path (captured path))
             (setf form (captured path)))
           ;; a pattern that asks what is there refers to the place
           (when (and owner (not (member (car pat) '(:p-wild :p-rest :p-bind :p-tuple :p-struct))))
             (note-path owner))
           (multiple-value-bind (obj inner) (behind-references-form form (ty-of pat))
             (ecase (car pat)
               ((:p-wild :p-rest) nil)
               (:p-bind
                (destructuring-bind (name mut by-ref sub) (cdr pat)
                  (declare (ignore name mut by-ref))
                  (let ((ty (ty-of pat)))
                    ;; taken by value out of a variable that a closure refers to:
                    ;; the closure has to own that much of it
                    (when owner
                      (note-path owner (and (eq (info pat :mode) :move) (not (copy-type-p ty)) :move)))
                    (push (cons (info pat :var)
                                (ecase (info pat :mode)
                                  (:move (copy-form form ty))
                                  (:ref form)
                                  (:ref-mut (if (container-type-p ty) form (fixed-locative form)))))
                          bindings)
                    (when sub (walk sub form)))))
               (:p-lit (test (literal-test (second pat) obj inner)))
               (:p-range
                (destructuring-bind (lo hi inclusive) (cdr pat)
                  (let* ((lo (and lo (gen lo))) (hi (and hi (gen hi)))
                         (char (eq inner :char))
                         (below (and lo `(,(if char 'char<= '<=) ,lo ,obj)))
                         (above (and hi `(,(if char (if inclusive 'char<= 'char<) (if inclusive '<= '<))
                                          ,obj ,hi))))
                    (test (cond ((and lo hi inclusive) `(,(if char 'char<= '<=) ,lo ,obj ,hi))
                                ((and below above) `(and ,below ,above))
                                (t (or below above t)))))))
               (:p-ref
                (let ((ty (prune (ty-of pat))))
                  (walk (third pat) (if (locative-ref-p ty) (through-form form) form))))
               (:p-or
                (let ((alts (mapcar (lambda (alt) (multiple-value-list (compile-pattern alt form)))
                                    (second pat))))
                  (test `(or ,@(mapcar (lambda (alt) (and-form (first alt))) alts)))
                  (dolist (binding (second (first alts)))
                    (push (cons (car binding)
                                (clauses-form
                                 (mapcar (lambda (alt)
                                           (list (first alt) (cdr (assoc (car binding) (second alt)))))
                                         alts)))
                          bindings))))
               (:p-tuple
                (loop for p in (second pat)
                      for i in (info pat :indices)
                      do (when i
                           (let ((*pattern-path* (and path (append path (list i)))))
                             (walk p `(svref ,obj ,i))))))
               (:p-slice
                (let* ((pats (second pat))
                       (n (length pats))
                       (rest (info pat :rest))
                       (fixed (if rest (1- n) n)))
                  (unless (info pat :array)
                    (test (if rest `(>= (length ,obj) ,fixed) `(= (length ,obj) ,fixed))))
                  (loop for p in pats
                        for i from 0
                        do (cond ((eql i rest)
                                  (when (eq (car p) :p-bind)
                                    (let* ((end (if (= i (1- n)) nil `(- (length ,obj) ,(- n i 1))))
                                           (type (prune (ty-of p)))
                                           (lent (and (eq (type-head type) :ref) (prune (third type)))))
                                      (push (cons (info p :var)
                                                  (cond ((eq (type-head type) :array)
                                                         `(subseq ,obj ,i ,end))
                                                        ((eq (type-head lent) :array)
                                                         `(array-part ,obj ,i ,(third lent)))
                                                        (t `(slice ,obj ,i ,end))))
                                            bindings))))
                                 ((and rest (> i rest))
                                  (walk p `(aref ,obj (- (length ,obj) ,(- n i)))))
                                 (t (walk p `(aref ,obj ,i)))))))
               (:p-path
                (ecase (info pat :kind)
                  (:none (test `(eq ,obj :none)))
                  (:variant (test `(eq ,obj ,(variant-keyword (info pat :variant)))))
                  (:unit-struct nil)
                  (:const (test `(rust-equal ,obj ,(constant-pattern-form pat))))))
               (:p-tuple-struct
                (let ((pats (third pat)) (indices (info pat :indices)))
                  (ecase (info pat :kind)
                    (:some (test `(some-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(some-value ,o))) obj))
                    (:ok (test `(ok-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(ok-value ,o))) obj))
                    (:err (test `(err-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(err-value ,o))) obj))
                    ((:variant :struct)
                     (when (info pat :variant)
                       (test `(typep ,obj ',(variant-sym (info pat :variant)))))
                     (walk-fields pats indices
                                  (mapcar (lambda (f) (lambda (o) (field-place-form f o)))
                                          (info pat :fields))
                                  obj
                                  (and (null (info pat :variant)) path)
                                  (info pat :fields))))))
               (:p-struct
                (let ((variant (info pat :variant)))
                  ;; (`Cold {}` is the `Cold` that has nothing in it)
                  (cond ((null variant))
                        ((variant-keyword variant) (test `(eq ,obj ,(variant-keyword variant))))
                        (t (test `(typep ,obj ',(variant-sym variant))))))
                (loop for (nil fpat) in (third pat)
                      do (let ((*pattern-path* (and path (null (info pat :variant))
                                                    (append path (list (info fpat :field))))))
                           (walk fpat (field-place-form (info fpat :field) obj)))))))))
      (walk pat form))
    (values (nreverse tests) (nreverse bindings))))

(defun binding-alternatives (form)
  "FORM, what a pattern variable is bound to, as a list of (test . place).
There is more than one where a pattern with `|` chose the place: COMPILE-PATTERN
writes that as a COND."
  (if (and (consp form) (eq (car form) 'cond))
      (loop for (test value) in (cdr form)
            append (loop for (inner . place) in (binding-alternatives value)
                         collect (cons (if (eq inner t) test `(and ,test ,inner)) place)))
      (list (cons t form))))

(defun moved-out-form (place &optional variable)
  "A form that marks PLACE, which a pattern variable took its value from, as
moved out of. With VARIABLE, of a type that Rust copies, only if what it got
owns something: see TAKE-IF-OWNING."
  (let* ((place (if (and (consp place) (eq (car place) 'copy-value))
                    (second place)      ; (a copy was bound, of a heap object)
                    place))
         (mark (if (and (consp place) (eq (car place) 'subseq))
                   ;; the rest of an array, `[first, rest @ ..]`: a new array of the same things
                   (destructuring-bind (array start end) (cdr place)
                     `(fill ,array '%moved :start ,start :end ,end))
                   `(setf ,place '%moved))))
    (if variable
        `(when (owns-p ,variable) ,mark)
        mark)))

(defun names-in-p (names form)
  "Is one of the symbols NAMES written anywhere in FORM?"
  (if (consp form)
      (or (names-in-p names (car form)) (names-in-p names (cdr form)))
      (and (member form names) t)))

(defun taken-marks (owners variables)
  "OWNERS are the pattern BINDINGS whose variables, which VARIABLES names, take
what they are bound to: => the forms that mark each place as moved out of, and
what has to be bound around them, for a `let`: which alternative of a `|` each
came from."
  (let ((marks '()) (choices '()))
    (loop for (var . form) in owners
          for name in variables
          do (let ((alternatives (binding-alternatives form))
                   (variable (and (maybe-owning-p (var-type var)) name)))
               (if (null (cdr alternatives))
                   (push (moved-out-form form variable) marks)
                   ;; which it was is asked before anything is marked: a test may look
                   ;; at a place that another variable has just been taken out of
                   (let ((choice (gensym "ALT")))
                     (push (list choice `(cond ,@(loop for (test) in alternatives
                                                       for i from 0
                                                       collect (list test i))))
                           choices)
                     (push `(case ,choice
                              ,@(loop for (nil . place) in alternatives
                                      for i from 0
                                      collect (list i (moved-out-form place variable))))
                           marks)))))
    (values (nreverse marks) (nreverse choices))))

(defun bind-forms (bindings body &key owning after)
  "BODY (a list of forms) with the pattern BINDINGS established around it.
Returns a list of forms. Variables of the rust> prompt become global values.
With OWNING, a variable bound by value to something that needs dropping has
taken it: the place it came from is marked as moved out of, and the variable
drops it after BODY. The forms AFTER come between those two."
  (let* ((globals (remove :local bindings :key (lambda (b) (var-kind (car b)))))
         (locals (remove :repl bindings :key (lambda (b) (var-kind (car b)))))
         (owners (and owning
                      (remove-if-not (lambda (b) (needs-drop-p (var-type (car b)))) locals)))
         ;; `if let Some(hold) = hold`: the place a variable is taken out of is
         ;; named by a variable that the pattern binds again. A place is marked
         ;; where its name still means it: so what is taken is given other
         ;; names first, and the pattern's own once the marks are made.
         (taken (and (names-in-p (mapcar (lambda (b) (var-sym (car b))) locals)
                                 (list (mapcar #'cdr owners) after))
                     (mapcar (lambda (b) (gensym (symbol-name (var-sym (car b))))) locals)))
         (marks '()) (choices '()))
    (multiple-value-setq (marks choices)
      (taken-marks owners (mapcar (lambda (b)
                                    (if taken (nth (position b locals) taken) (var-sym (car b))))
                                  owners)))
    (let* ((names (mapcar (lambda (b) (var-sym (car b))) locals))
           (owned (reduce (lambda (forms b)
                            (owned-forms (var-sym (car b)) (var-type (car b)) forms))
                          (reverse owners)
                          :initial-value body))
           ;; the numbers among them are declared, where they get their names
           (declared (type-declaration
                      (loop for b in locals
                            for type = (number-type (var-type (car b)))
                            when type collect (cons (var-sym (car b)) type))))
           (body (append marks
                         after
                         (if taken `((let ,(mapcar #'list names taken) ,@declared ,@owned)) owned))))
      (append (mapcar (lambda (b) `(setf (symbol-value ',(var-sym (car b))) ,(cdr b))) globals)
              (if locals
                  (list `(let (,@(mapcar #'list (or taken names) (mapcar #'cdr locals))
                               ,@choices)
                           ,@(unless taken declared)
                           ,@body))
                  body)))))

(defun lends-the-place-p (pat)
  "Has the pattern PAT a `ref mut` of the very thing that it is matched against,
and not only of a part of an object that it is? A struct that is the number in
it is no object."
  (case (car pat)
    (:p-bind (or (eq (info pat :mode) :ref-mut)
                 (and (fifth pat) (lends-the-place-p (fifth pat)))))
    (:p-or (cl:some #'lends-the-place-p (second pat)))
    (:p-tuple-struct (and (cl:some #'number-field-p (info pat :fields))
                          (cl:some #'lends-the-place-p (third pat))))
    (:p-struct (loop for (nil inside) in (third pat)
                     thereis (and (number-field-p (info inside :field))
                                  (lends-the-place-p inside))))
    (t nil)))

(defun lent-to-patterns-p (expr patterns)
  "Does one of PATTERNS lend the place that EXPR is, where what is there is no
object, but a number, say? Then a copy of it would not do for any of them."
  (let ((ty (prune (ty-of expr))))
    (and (place-expr-p expr)
         (not (container-type-p ty))
         (cl:some (lambda (pat)
                    (if (ref-type-p ty)
                        (and (eq (car pat) :p-bind) (eq (info pat :mode) :ref-mut))
                        (lends-the-place-p pat)))
                  patterns))))

(defun gen-place-to-lend (expr)
  "GEN-PLACE, of a place that is kept and changed."
  (let ((*to-change* t)) (gen-place expr :for-good)))

(defun call-with-scrutinee (expr function &key owned patterns)
  "Call FUNCTION with a form naming EXPR's value; returns the wrapped result.
With OWNED, the value is moved into a variable of its own, for a pattern
that takes the whole of it. What no pattern took is dropped afterwards, if
it was made for this; if it was in a variable, it goes back there. PATTERNS are
those that it is matched against: see LENT-TO-PATTERNS-P."
  (cond (owned
         (let ((tmp (gensym "M")))
           `(let ((,tmp ,(gen-value expr)))
              (unwind-protect ,(funcall function tmp)
                ,(if (moved-p expr)
                     `(setf ,(gen-plain expr) ,tmp)
                     (drop-form tmp (ty-of expr)))))))
        ((lent-to-patterns-p expr patterns)
         (multiple-value-bind (bindings place) (gen-place-to-lend expr)
           (let ((form (funcall function place)))
             (if bindings `(let* ,bindings ,form) form))))
        (t
         (let ((form (gen-scrutinee expr)))
           (if (and (symbolp form) form (not (keywordp form)))
               (funcall function form)
               (let ((tmp (gensym "M")))
                 `(let ((,tmp ,form)) ,(funcall function tmp))))))))

(defun simple-binding-p (pat)
  "Is PAT just a variable name, bound by value?"
  (and (eq (car pat) :p-bind) (info pat :var) (eq (info pat :mode) :move)
       (null (fourth (cdr pat))) (not (info pat :as-path))))

(defun gen-parameter (pat)
  "For a parameter or loop pattern: (values variable wrapper ignored-p), where
WRAPPER turns body forms into body forms that destructure the variable."
  ;; what is passed in, or handed over by a loop, is the variable's to drop.
  ;; (It is bound again, so that its declared type is not in the way of %MOVED.)
  (flet ((owner (variable)
           (lambda (body)
             `((let ((,variable ,variable))
                 ,@(owned-forms variable (ty-of pat) body))))))
    (cond ((simple-binding-p pat)
           (let ((variable (var-sym (info pat :var))))
             (values variable (if (needs-drop-p (ty-of pat)) (owner variable) #'identity) nil)))
          ((eq (car pat) :p-wild)
           (let ((variable (gensym "_")))
             (if (needs-drop-p (ty-of pat))
                 (values variable (owner variable) nil)
                 (values variable #'identity t))))
          (t (let ((arg (gensym "ARG")))
               (values arg
                       (lambda (body)
                         (let ((forms (bind-forms (nth-value 1 (compile-pattern pat arg)) body
                                                  :owning t)))
                           (if (needs-drop-p (ty-of pat))
                               (funcall (owner arg) forms)
                               forms)))
                       nil))))))

(defun float-safe (forms)
  "Rust's floats never trap: 1.0/0.0 is inf and 0.0/0.0 is NaN. Lisp's do."
  (if *uses-floats*
      `((with-rust-floats ,@forms))
      forms))

(defvar *frame*)                        ; see gen-pointers.lisp

(defmacro with-codegen-state (&body body)
  `(let ((*fn-block* nil) (*fn-block-used* nil) (*uses-floats* nil) (*uses-lisp* nil)
         (*gen-loops* nil) (*lp-names* nil) (*referenced-globals* nil) (*calls-functions* nil)
         (*temp-frame* nil) (*kept-frame* nil) (*kept-nodes* '())
         (*closure-frames* nil) (*captures* nil) (*in-place* nil) (*frame* nil))
     ,@body))

(defun contains-closure-p (tree)
  (and (consp tree)
       (or (eq (car tree) :closure)
           (loop for tail on tree while (consp tail)
                   thereis (contains-closure-p (car tail))))))

;;; ------------------------------------------------------------------
;;; Statements and blocks

(defun merge-let (binding body &optional type)
  "(let (BINDING) . BODY), flattening directly nested LETs into one LET*. With
TYPE, the variable is declared to be of that Lisp type."
  (let* ((name (first binding))
         (inner (first body))
         (nested (and (null (cdr body)) (consp inner) (member (car inner) '(let let*))))
         (declared (and nested (consp (third inner)) (eq (car (third inner)) 'declare)))
         (clauses (and declared (cdr (third inner)))))
    (if (and nested
             ;; (the only declarations that are carried along are of types: these)
             (every (lambda (clause) (eq (car clause) 'type)) clauses)
             ;; a name that one LET* binds twice cannot be declared in it: of
             ;; which would it be said?
             (not (and (or type clauses)
                       (member name (second inner)
                               :key (lambda (other) (if (consp other) (first other) other))))))
        (let ((clauses (if type
                           (let ((same (find type clauses :key #'second :test #'equal)))
                             (cons `(type ,type ,name ,@(cddr same)) (remove same clauses)))
                           clauses)))
          `(let* (,binding ,@(second inner))
             ,@(when clauses `((declare ,@clauses)))
             ,@(if declared (cdddr inner) (cddr inner))))
        `(let (,binding)
           ,@(when type `((declare (type ,type ,name))))
           ,@body))))

(defun gen-let (stmt rest)
  "Compile a `let`; REST is a thunk producing the forms that follow it."
  (destructuring-bind (pat syn init else-block) (cdr stmt)
    (declare (ignore syn))
    (cond
      ((and (simple-binding-p pat) (not else-block))
       (let* ((var (info pat :var))
              (frame (cons (gensym "TEMPS") nil))
              ;; `let r = &make();`: what the reference is to lasts as long as
              ;; the block. (A line at the prompt is all the block there is.)
              (kept (cons (gensym "KEPT") nil))
              (value (and init (let ((*temp-frame* frame)
                                     (*kept-frame* kept)
                                     (*kept-nodes* (kept-temporaries init)))
                                 (gen-value init))))
              (made (progn-form (frame-forms frame (list value)))))
         (when (and init (eq (car init) :closure) (info init :once))
           (setf (var-once var) t))
         (frame-forms
          kept
          (if (eq (var-kind var) :repl)
              (cons `(setf (symbol-value ',(var-sym var)) ,made) (funcall rest))
              (list (merge-let (list (var-sym var) made)
                               (owned-forms (var-sym var) (var-type var) (funcall rest))
                               ;; (`let x;` has no number in it yet)
                               (and init (number-type (var-type var)))))))))
      ((and (eq (car pat) :p-wild) (not else-block))
       (if init
           (let ((kept (cons (gensym "KEPT") nil)))
             (frame-forms
              kept
              (append (let ((*kept-frame* kept)
                            (*kept-nodes* (kept-temporaries init)))
                        (call-with-temps (lambda () (list (gen init)))))
                      (funcall rest))))
           (funcall rest)))
      ((null init)
       ;; `let (a, b);`: variables that are given their values later
       (labels ((declared (vars)
                  (if vars
                      (list (merge-let (list (var-sym (first vars)) nil)
                                       (owned-forms (var-sym (first vars)) (var-type (first vars))
                                                    (declared (rest vars)))))
                      (funcall rest))))
         (declared (remove nil (mapcar (lambda (binder) (info binder :var)) (pattern-binders pat))))))
      ((lent-to-patterns-p init (list pat))
       (let ((kept (cons (gensym "KEPT") nil)))
         (frame-forms
          kept
          (multiple-value-bind (bindings place)
              (let ((*kept-frame* kept) (*kept-nodes* (kept-temporaries init)))
                (gen-place-to-lend init))
            (multiple-value-bind (tests bound) (compile-pattern-at pat place init)
              (let ((forms (append (when (and tests else-block)
                                     `((unless ,(and-form tests) ,(gen else-block))))
                                   (bind-forms bound (funcall rest) :owning t))))
                (if bindings (list `(let* ,bindings ,@forms)) forms)))))))
      (t
       (let* ((tmp (gensym "V"))
              (frame (cons (gensym "TEMPS") nil))
              (kept (cons (gensym "KEPT") nil))
              ;; a value made for the pattern to take apart is this statement's
              ;; own, and what the pattern does not take is dropped with it
              (owned (and init (temporary-p init)))
              (value (and init (let ((*temp-frame* frame)
                                     (*kept-frame* kept)
                                     (*kept-nodes* (kept-temporaries init)))
                                 (if (or owned (binds-whole-p pat)) (gen-value init) (gen-scrutinee init))))))
         (multiple-value-bind (tests bindings) (compile-pattern-at pat tmp (and (not owned) init))
           (frame-forms
            kept
            (list `(let ((,tmp ,(progn-form (frame-forms frame (list value)))))
                     ;; (a pattern that takes whatever it is given needs no test)
                     ,@(when (and tests (or else-block (not (irrefutable-p pat))))
                         `((unless ,(and-form tests)
                             ,@(when owned (list (drop-form tmp (ty-of init))))
                             ,(if else-block (gen else-block) '(match-failed)))))
                     ,@(bind-forms bindings (funcall rest)
                                   :owning t
                                   :after (and owned (list (drop-form tmp (ty-of init))))))))))))))

(defun gen-shown (node)
  "The form for NODE, which a line typed at the prompt ends with. Its value
is shown: if it is in a variable, it is looked at, and stays there."
  (if (moved-p node)
      (gen node)
      (gen-value node)))

(defun gen-body (stmts tail &optional shown)
  "The forms for a block's statements and trailing expression. SHOWN: they
were typed at the prompt, and the value of the expression is only shown."
  (cond ((null stmts) (and tail (list (if shown (gen-shown tail) (gen-value tail)))))
        (t (let ((stmt (first stmts)))
             (flet ((rest-forms () (gen-body (rest stmts) tail shown)))
               (ecase (car stmt)
                 (:let (gen-let stmt #'rest-forms))
                 (:expr (append (call-with-temps (lambda () (list (statement-form (second stmt)))))
                                (rest-forms)))
                 (:item (rest-forms))))))))

(defun statement-form (node)
  "The form for the expression NODE where it is a statement, and nobody is
given its value."
  (if (moved-p node)
      ;; `kite;`, `pair.high;`, `*boxed;`: a place that is named is moved out
      ;; of, here as anywhere else, and what nobody is given is dropped there
      ;; and then. (So is a part of what is in no variable, `(a, b).1;`: and
      ;; the rest of it goes after, with what else the statement made.)
      (drop-form (gen-value node) (ty-of node))
      (gen node)))

(defun block-forms (block)
  "The body forms of a block expression (or of any expression)."
  (if (eq (car block) :block)
      (gen-body (second block) (third block))
      (list (gen-value block))))
