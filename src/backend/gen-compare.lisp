;;;; gen-compare.lisp -- `==` and the order of two values, as their type has them
;;;;
;;;; What `==` is for two values is for their type to say, and the compiler
;;;; knows the type (docs/adr/0022). A struct or an enum says it with a
;;;; function: the `eq` of an `impl PartialEq` that the program wrote, or the
;;;; one that a `#[derive(PartialEq)]` writes, which is made here. A type of
;;;; the library's that holds such a value is compared by a function of the
;;;; runtime's that is handed the function of what it holds. And a type that
;;;; holds nothing of the kind is compared as it always was, by RUST-EQUAL,
;;;; which goes by the value: that is also what Lisp calls.
;;;;
;;;; The order of two values is the same story, told twice: `Ord::cmp`, and
;;;; `PartialOrd::partial_cmp`, which `<` and the other three ask. The
;;;; functions are the `cmp` and the `partial_cmp` of the program's impls, or
;;;; what the two derives write; the runtime's function that goes by the
;;;; value is RUST-COMPARE.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; The function that a type has of its own

(defun own-impl (trait ty &optional (rhs ty))
  "The impl of TRAIT that a program wrote for the type TY, with RHS as the
trait's type argument where it takes one: its `impl PartialEq<RHS> for TY`.
An impl that is written for every `Wrapper<T>` is the one made for the types
that TY has."
  (find-if (lambda (impl)
             (and (could-unify (timpl-self-type impl) ty)
                  (or (null (timpl-args impl))
                      (could-unify (timpl-first-arg impl) rhs))))
           (program-impls-of trait ty)))

(defun type-function (ty key &optional (rhs ty))
  "The function that the struct or enum TY has for KEY, or the trait object:
:eq, which is the `==` of a TY and an RHS; and the others of
*DERIVED-FUNCTIONS*. => (values
SYMBOL HOW), HOW being :OWN for the method of an impl that the program wrote
and :DERIVED for what a `#[derive]` wrote (DERIVED-FORMS). NIL where TY has
neither: then it is a type of the library's, and what the runtime does with
a value of it, going by the value, is what the type means."
  (let ((adt (adt-of ty)))
    (when (or adt (eq (type-head ty) :dyn))
      (destructuring-bind (trait key method) (find key *derived-functions* :key #'second)
        (let ((impl (own-impl (std-trait trait) ty rhs)))
          (cond (impl
                 (let ((made (gethash method (timpl-methods impl))))
                   (cond ((fsig-p made) (values (fsig-sym made) :own))
                         ;; `hash<H: Hasher>`: the one made for any hasher there is,
                         ;; when the impl was declared (DECLARE-TRAIT-IMPL)
                         ((gfn-p made)
                          (let ((instance (gethash (any-hasher) (gfn-instances made))))
                            (unless instance
                              (error "no `~A` was made of ~A for the hasher" method
                                     (type-string ty)))
                            (values (fsig-sym (car instance)) :own))))))
                ((and adt (equal (resolve ty) (resolve rhs)))
                 (let ((derived (getf (adt-functions adt) key)))
                   (and derived (values derived :derived))))))))))

(defun foreign-function (ty key rhs)
  "The function that the program wrote for KEY between a TY and an RHS, where
TY is a type of the library's and RHS one of the program's: the `eq` of its
`impl PartialEq<Feet> for u32`. NIL where there is none, and for a struct or
an enum, whose functions TYPE-FUNCTION has."
  (unless (or (adt-of ty) (tv-p (prune ty)))
    (destructuring-bind (trait key method) (find key *derived-functions* :key #'second)
      (declare (ignore key))
      (let* ((impl (own-impl (std-trait trait) ty rhs))
             (made (and impl (gethash method (timpl-methods impl)))))
        (and (fsig-p made) (fsig-sym made))))))

(defun impls-for-references (trait)
  "The impls of TRAIT that the program wrote for a reference, or that compare
with one: of `impl PartialEq<Value> for &str` and of `impl PartialEq<&str> for
Value`. There hardly ever are any."
  (remove-if-not (lambda (impl)
                   (and (not (built-in-impl-p impl))
                        (or (ref-type-p (timpl-self-type impl))
                            (and (timpl-args impl) (ref-type-p (timpl-first-arg impl))))))
                 (trait-impls trait)))

(defun reference-has-impl-p (ty key)
  "Did the program say for KEY what a reference such as TY is compared as?"
  (let ((name (first (find key *derived-functions* :key #'second))))
    (and name
         (cl:some (lambda (impl)
                    (or (could-unify (timpl-self-type impl) ty)
                        (and (timpl-args impl) (could-unify (timpl-first-arg impl) ty))))
                  (impls-for-references (std-trait name))))))

(defun reference-function (ta key tb)
  "The function that the program wrote for KEY between a TA and a TB, where
one of the two is a reference: the `eq` of its `impl PartialEq<Value> for
&str`. What two references refer to is looked at next, as it is for an `==`
\\(NOTE-COMPARISON). NIL where there is none, as there hardly ever is."
  (destructuring-bind (name key method) (find key *derived-functions* :key #'second)
    (declare (ignore key))
    (let ((trait (std-trait name)))
      (labels ((look (l r)
                 (let* ((l (prune l)) (r (prune r))
                        (impl (and (or (ref-type-p l) (ref-type-p r))
                                   (own-impl trait l r)))
                        (made (and impl (member impl (impls-for-references trait))
                                   (gethash method (timpl-methods impl)))))
                   (cond ((or (locative-ref-p l) (locative-ref-p r)) nil)
                         ((fsig-p made) (fsig-sym made))
                         ((and (ref-type-p l) (ref-type-p r)) (look (third l) (third r)))))))
        (and (impls-for-references trait) (look ta tb))))))

(defun own-function-p (ty key)
  "Has the struct, enum or trait object TY a function of its own for KEY,
whatever is on the other side? It has, too, where the program wrote one for a type of the
library's with TY on the other side (FOREIGN-FUNCTION)."
  (let ((adt (adt-of ty)))
    (and (or adt (eq (type-head ty) :dyn))
         (or (and adt (getf (adt-functions adt) key))
             (impl-written-p ty key))
         t)))

(defun impl-written-p (ty key)
  "Did the program write out an impl of KEY's trait that TY is on either side of?"
  (let ((trait (std-trait (first (find key *derived-functions* :key #'second)))))
    (and (find-if (lambda (impl)
                    (or (could-unify (timpl-self-type impl) ty)
                        (and (timpl-args impl)
                             (could-unify (timpl-first-arg impl) ty))))
                  (program-impls-of trait))
         t)))

(defun derived-number (ty key)
  "Where TY is a struct that is the number in it (NUMBER-FIELD), and a derive wrote
what it does for KEY: the type of that number, for which the same is done. Else NIL."
  (let* ((ty (prune ty)) (adt (and (number-struct-p ty) (adt-of ty))))
    (when (and adt (getf (adt-functions adt) key) (not (impl-written-p ty key)))
      (let ((number (prune (field-type (number-field adt)))))
        (or (derived-number number key) number)))))

(defun as-numbers (key ta tb)
  "TA and TB, two types that are compared for KEY; or those of the numbers that values
of them are, where that comes to the same."
  (let ((number-a (derived-number ta key)) (number-b (derived-number tb key)))
    (if (and number-a number-b)
        (values number-a number-b)
        (values (prune ta) (prune tb)))))

(defun plain-type-p (ty key)
  "Is a value of the type TY all the library's, as far as KEY goes: is there
no struct and no enum in it that has a function of its own for KEY
\(TYPE-FUNCTION), and no reference that has one (REFERENCE-FUNCTION)? Then what the runtime does going by the value is what the
type means, and that is what is called for it.

An order, which is the KEY :cmp or :partial-cmp, asks more. No enum is plain
then: a variant without fields is a keyword, which other enums may have as
well, and a value cannot say whose it is. And for :partial-cmp no float is,
since one that is no number has no order, wherever it is held."
  (let ((ty (prune ty))
        (order (member key '(:cmp :partial-cmp))))
    (if (atom ty)
        (not (and (eq key :partial-cmp) (float-type-p ty)))
        (case (car ty)
          ;; (a Cow is what it holds, and what it is held against need be no Cow)
          (:adt (let ((adt (adt-of ty)) (number (derived-number ty key)))
                  (when number (return-from plain-type-p (plain-type-p number key)))
                  (not (or (cow-inner ty)
                           (own-function-p ty key)
                           (and order adt (eq (adt-kind adt) :enum))))))
          (:dyn (not (own-function-p ty key)))
          ((:fn :iter :param :proj) t)
          (t (and (not (and (ref-type-p ty) (reference-has-impl-p ty key)))
                  (every (lambda (part) (plain-type-p part key)) (type-parts ty))))))))

(defun unit-only-p (adt)
  "Is ADT an enum whose every variant is without fields, and so a keyword?"
  (and (eq (adt-kind adt) :enum)
       (adt-variants adt)
       (every #'variant-keyword (adt-variants adt))))

(defun row-element (ty)
  "What the type TY holds in a row, if it is one of those that are a vector
at run time and are equal when what they hold is, place by place: a Vec, an
array, a slice, a VecDeque or a LinkedList."
  (case (type-head ty)
    ((:vec :slice :array) (second ty))
    (:std (and (member (second ty) '(vec-deque linked-list)) (third ty)))))

(defun all-of (forms)
  "A form that is true when each of FORMS is, which are worked out in turn."
  (cond ((null forms) t)
        ((null (cdr forms)) (first forms))
        (t `(and ,@forms))))

(defun own-tests (&rest tests)
  "TESTS, the forms of functions that a function of the runtime's is handed
last, without those at the end that it has anyway: RUST-EQUAL."
  (let ((last (position '(function rust-equal) tests :test-not #'equal :from-end t)))
    (subseq tests 0 (if last (1+ last) 0))))

(defun beside-an-ip (a ta b tb)
  "A of the type TA and B of TB, forms of two values that are compared: where
one is an IpAddr and the other an address of one kind only, which the library
compares with it, that one is made the IpAddr that it is."
  (flet ((either-p (ty) (equal ty '(:adt ip-addr))))
    (if (either-p ta)
        (values a ta (ip-form b tb) ta)
        (if (either-p tb) (values (ip-form a ta) tb b tb) (values a ta b tb)))))

;;; ------------------------------------------------------------------
;;; `==`

(defun plain-equal-form (a b ty)
  "A form that is true when the values of the forms A and B are equal, where
their type TY is all the library's (PLAIN-TYPE-P)."
  (cond ((float-type-p ty)
         (setf *uses-floats* t)
         `(= ,a ,b))
        ((numeric-type-p ty) `(= ,a ,b))
        ((eq ty :char) `(char= ,a ,b))
        ((member ty '(:str :string)) `(string= ,a ,b))
        ((eq ty :bool) `(eq ,a ,b))
        ((eq (type-head ty) :ptr) `(pointer-equal ,a ,b))
        ;; (an enum of the library's that is keywords and nothing else: an Ordering)
        ((and (adt-of ty) (unit-only-p (adt-of ty))) `(eq ,a ,b))
        (t `(rust-equal ,a ,b))))

(defun equal-form (a ta b tb)
  "A form that is true when the values of the forms A and B are equal, as
the `==` of their types has it: A is of the type TA and B of TB, each with
its references, boxes and Rcs taken off already (HELD-EQUAL-FORM takes them
off). The two are one type, or two that the library compares with each
other: text of two kinds, or rows of two kinds."
  (multiple-value-setq (ta tb) (as-numbers :eq ta tb))
  (multiple-value-bind (a ta b tb) (beside-an-ip a ta b tb)
    (if (and (plain-type-p ta :eq) (plain-type-p tb :eq))
        (plain-equal-form a b ta)
        (flet ((held (part) (held-equal-fn (funcall part ta) (funcall part tb)))
               (same-kind-p ()
                 (and (eq (type-head ta) (type-head tb))
                      (or (not (eq (type-head ta) :std)) (eq (second ta) (second tb))))))
          (cond
            ;; (the program's `impl PartialEq<Feet> for u32`)
            ((foreign-function ta :eq tb)
             (setf *calls-functions* t)
             `(,(foreign-function ta :eq tb) ,a ,b))
            ((eq (type-head ta) :adt)
             (multiple-value-bind (function how) (type-function ta :eq tb)
               (cond ((null function) `(rust-equal ,a ,b))
                     ;; (what a derive writes for keywords is this)
                     ((and (eq how :derived) (unit-only-p (adt-of ta))) `(eq ,a ,b))
                     (t (setf *calls-functions* t)
                        `(,function ,a ,b)))))
            ((and (row-element ta) (row-element tb))
             `(seq-equal ,a ,b ,@(own-tests (held-equal-fn (row-element ta) (row-element tb)))))
            ((not (same-kind-p)) `(rust-equal ,a ,b))
            (t
             (case (type-head ta)
               (:tuple
                (if (= (length ta) (length tb))
                    (let* ((x (if (symbolp a) a (gensym "LEFT")))
                           (y (if (symbolp b) b (gensym "RIGHT")))
                           (parts (loop for i from 0
                                        for part in (cdr ta)
                                        for other in (cdr tb)
                                        collect (held-equal-form `(svref ,x ,i) part
                                                                 `(svref ,y ,i) other)))
                           (bindings (append (unless (eq x a) `((,x ,a)))
                                             (unless (eq y b) `((,y ,b))))))
                      (if bindings
                          `(let ,bindings ,(all-of parts))
                          (all-of parts)))
                    `(rust-equal ,a ,b)))
               (:option `(option-equal ,a ,b ,@(own-tests (held #'second))))
               (:result `(result-equal ,a ,b ,@(own-tests (held #'second) (held #'third))))
               (:std
                (case (second ta)
                  ;; (which keys a map has is for the map to say: see rt-hash.lisp)
                  (hash-map `(hash-tables-equal ,a ,b ,@(own-tests (held #'fourth))))
                  (btree-map `(sorted-maps-equal ,a ,b ,@(own-tests (held #'third) (held #'fourth))))
                  (btree-set `(sorted-maps-equal ,a ,b ,@(own-tests (held #'third))))
                  ((ref-cell cell) `(ref-cell-equal ,a ,b ,@(own-tests (held #'third))))
                  ((once-cell once-lock) `(once-equal ,a ,b ,@(own-tests (held #'third))))
                  (t `(rust-equal ,a ,b))))
               (t `(rust-equal ,a ,b)))))))))

(defun held-equal-form (a ta b tb)
  "EQUAL-FORM, for two values as something holds them: of the types TA and
TB as they are written, references, boxes and Rcs and all."
  (let ((own (reference-function ta :eq tb)))
    (if own
        (progn (setf *calls-functions* t)
               `(,own ,a ,b))
        (multiple-value-bind (a ta) (deref-all a ta)
          (multiple-value-bind (b tb) (deref-all b tb)
            (equal-form a ta b tb))))))

(defun function-of (variables body)
  "A form for the function of VARIABLES that the form BODY is the whole of:
the function that BODY calls, where it does nothing but call one with them."
  (if (and (consp body) (symbolp (first body)) (equal (rest body) variables))
      `(function ,(first body))
      `(lambda ,variables ,body)))

(defun held-equal-fn (ta tb)
  "A form for the function that says whether two values are equal, the one
a TA and the other a TB as something holds them: what a function of the
runtime's is handed to compare what a row, an Option or a map holds."
  (if (and (plain-type-p ta :eq) (plain-type-p tb :eq))
      '(function rust-equal)
      (let ((x (make-symbol "X"))
            (y (make-symbol "Y")))
        (function-of (list x y) (held-equal-form x ta y tb)))))

;;; ------------------------------------------------------------------
;;; The order of two values
;;;
;;; A form for an order gives :LESS, :EQUAL or :GREATER. MODE says which
;;; order is asked: :cmp is `Ord::cmp`; :partial-cmp is
;;; `PartialOrd::partial_cmp`, and its forms give NIL where the two values
;;; have no order. A function for an order, which the runtime is handed, is
;;; one of two values that gives the same (ORDERING-BY in rt-values.lisp).

(defun own-orders (&rest orders)
  "ORDERS, the forms of functions that a function of the runtime's is handed
last, each NIL where the runtime's own going by the value is the order:
without those at the end that are NIL."
  (let ((last (position nil orders :test-not #'eq :from-end t)))
    (subseq orders 0 (if last (1+ last) 0))))

(defun reversed-p (adt)
  "Is ADT a struct made from the library's `Reverse<T>`, whose order is that
of what is in it, turned round?"
  (let ((definition (gethash "Reverse" *builtin-types*)))
    (and definition
         (adt-instance-of adt)
         (eq (first (adt-instance-of adt)) (adt-sym definition)))))

(defun adt-order-form (mode a ta b tb)
  "ORDER-FORM, for a struct or an enum TA."
  (let ((adt (adt-of ta)))
    (multiple-value-bind (function how) (type-function ta mode tb)
      (cond ((null function)
             ;; a type of the library's that has no function for it: an enum
             ;; of the library's is ranked as that enum
             (if (and adt (eq (adt-kind adt) :enum))
                 `(ordering-of (enum-compare ',(adt-sym adt) ,a ,b))
                 `(ordering-of (rust-compare ,a ,b))))
            ((eq mode :cmp)
             (setf *calls-functions* t)
             `(,function ,a ,b))
            ;; (the `partial_cmp` that a derive writes for a type without type
            ;; arguments that derives `Ord` as well is its `cmp`, in a Some)
            ((and (eq how :derived) (not (adt-instance-of adt)) (getf (adt-functions adt) :cmp))
             (setf *calls-functions* t)
             `(,(getf (adt-functions adt) :cmp) ,a ,b))
            (t
             (setf *calls-functions* t)
             `(known-ordering (,function ,a ,b)))))))

(defun order-form (mode a ta b tb)
  "A form for the order of the values of the forms A and B, as their types
have it under MODE: A is of the type TA and B of TB, each with its
references, boxes and Rcs taken off already (HELD-ORDER-FORM takes them
off)."
  (multiple-value-setq (ta tb) (as-numbers mode ta tb))
  (multiple-value-bind (a ta b tb) (beside-an-ip a ta b tb)
    (flet ((held (part) (held-order-fn mode (funcall part ta) (funcall part tb)))
           (by-value () `(ordering-of (rust-compare ,a ,b)))
           (same-kind-p ()
             (and (eq (type-head ta) (type-head tb))
                  (or (not (eq (type-head ta) :std)) (eq (second ta) (second tb))))))
      (cond
        ((and (plain-type-p ta mode) (plain-type-p tb mode)) (by-value))
        ((and (float-type-p ta) (float-type-p tb)) `(float-ordering ,a ,b))
        ((member (type-head ta) '(:adt :dyn)) (adt-order-form mode a ta b tb))
        ((and (row-element ta) (row-element tb))
         `(seq-compare ,a ,b ,@(own-orders (held-order-fn mode (row-element ta) (row-element tb)))))
        ((not (same-kind-p)) (by-value))
        (t
         (case (type-head ta)
           (:tuple
            (if (= (length ta) (length tb))
                (let* ((x (if (symbolp a) a (gensym "LEFT")))
                       (y (if (symbolp b) b (gensym "RIGHT")))
                       (parts (loop for i from 0
                                    for part in (cdr ta)
                                    for other in (cdr tb)
                                    collect (held-order-form mode `(svref ,x ,i) part
                                                             `(svref ,y ,i) other)))
                       (bindings (append (unless (eq x a) `((,x ,a)))
                                         (unless (eq y b) `((,y ,b))))))
                  (if bindings
                      `(let ,bindings (ordering-chain ,@parts))
                      `(ordering-chain ,@parts)))
                (by-value)))
           (:option `(option-compare ,a ,b ,@(own-orders (held #'second))))
           (:result `(result-compare ,a ,b ,@(own-orders (held #'second) (held #'third))))
           (:std
            (case (second ta)
              (btree-map `(sorted-maps-compare ,a ,b ,@(own-orders (held #'third) (held #'fourth))))
              (btree-set `(sorted-maps-compare ,a ,b ,@(own-orders (held #'third))))
              ((ref-cell cell) `(ref-cell-ordering ,a ,b ,@(own-orders (held #'third))))
              (t (by-value))))
           (t (by-value))))))))

(defun held-order-form (mode a ta b tb)
  "ORDER-FORM, for two values as something holds them: of the types TA and TB
as they are written, references, boxes and Rcs and all."
  (let ((own (and (eq mode :partial-cmp) (reference-function ta mode tb))))
    (if own
        (progn (setf *calls-functions* t)
               `(known-ordering (,own ,a ,b)))
        (multiple-value-bind (a ta) (deref-all a ta)
          (multiple-value-bind (b tb) (deref-all b tb)
            (order-form mode a ta b tb))))))

(defun held-order-fn (mode ta tb)
  "A form for the function that puts two values in order under MODE, the one
a TA and the other a TB as something holds them: what a function of the
runtime's is handed for what a row, an Option or a map holds, and what a map
keeps for its keys. NIL where going by the value is their order, which is
what the runtime does when it is handed nothing."
  (unless (and (plain-type-p ta mode) (plain-type-p tb mode))
    (let ((x (make-symbol "X"))
          (y (make-symbol "Y")))
      (function-of (list x y) (held-order-form mode x ta y tb)))))

;;; ------------------------------------------------------------------
;;; The keys of a map or a set

;;; A map is asked for a key by what the key lends: `K: Borrow<Q>`. A String
;;; lends a `str`, a Vec a slice, a PathBuf a Path and a Box what is in it,
;;; and each of those is at run time what lends it. An `Rc<T>` lends a T,
;;; which is not: so the functions that a map is made with for keys that are
;;; `Rc<T>` take either.

(defun key-behind (form ty)
  "FORM is of a key of a map or a set whose keys are of the type TY, or of
what such a map is asked for a key with. => a form for what is behind the
references, the boxes, the Rcs and the Cows of TY, in either; the type of
that; and whether an Rc or a Cow was among them."
  (let ((inner (prune ty))
        (shared nil))
    (loop
      (case (type-head inner)
        (:ref (if (locative-ref-p inner)
                  (return)
                  (setf inner (prune (third inner)))))
        (:box (setf inner (prune (second inner))))
        (t (let ((held (or (rc-inner inner) (cow-inner inner))))
             (if held
                 (setf shared t
                       inner (prune held))
                 (return))))))
    (if shared
        (values `(key-pointee ,form) inner t)
        (multiple-value-bind (form inner) (deref-all form ty)
          (values form inner nil)))))

(defun lends-by-impl-p (key)
  "Has a program an `impl Borrow` of its own for the type KEY?"
  (let ((key (prune key)))
    (and (eq (type-head key) :adt)
         (not (cow-inner key))
         (find-if (lambda (impl) (could-unify (timpl-self-type impl) key))
                  (program-impls-of (std-trait "Borrow") key))
         t)))

(defun asked-key-form (form key lent ordered)
  "FORM is of a `&LENT` that a map or a set with keys of the type KEY is asked
for one with. => what the runtime is to be handed: the same, but where it is an
`impl Borrow<LENT> for KEY` of the program's that says what a key lends. ORDERED:
the map or the set keeps an order."
  (let ((key (resolve key)) (lent (resolve lent)))
    (if (or (equal key lent) (not (lends-by-impl-p key)))
        form
        (let* ((impl (own-impl (std-trait "Borrow") key lent))
               (method (and impl (gethash "borrow" (timpl-methods impl)))))
          (setf *calls-functions* t)
          (if (fsig-p method)
              `(lent-key ,form (function ,(fsig-sym method))
                         ,@(if ordered
                               (list :order (held-order-fn :cmp lent lent))
                               (list :equal (held-equal-fn lent lent) :hash (held-hash-fn lent))))
              form)))))

(defun key-order-fn (key)
  "A form for the order that a BTreeMap or a BTreeSet keeps keys of the type
KEY in, the `cmp` of their type: HELD-ORDER-FN, but that what the map is
asked for a key with is put in that order as well (KEY-BEHIND). NIL where
going by the value is the order."
  (multiple-value-bind (ignore inner shared) (key-behind nil key)
    (declare (ignore ignore))
    (if shared
        (let ((x (make-symbol "X"))
              (y (make-symbol "Y")))
          `(lambda (,x ,y)
             ,(held-order-form :cmp (key-behind x key) inner (key-behind y key) inner)))
        (let ((order (held-order-fn :cmp key key)))
          (if (lends-by-impl-p key) `(lending-order ,order) order)))))

(defun ordering-test-form (op form)
  "A form that is true when the order that FORM gives is what OP asks: :lt,
:gt, :le or :ge. An order that is NIL, which is none, is none of the four."
  (flet ((headed-by (name) (and (consp form) (eq (first form) name))))
    (cond ((headed-by 'ordering-of)     ; going by the value: its sign will do
           (let ((sign (second form)))
             (ecase op
               (:lt `(minusp ,sign))
               (:gt `(plusp ,sign))
               (:le `(not (plusp ,sign)))
               (:ge `(not (minusp ,sign))))))
          ((headed-by 'known-ordering)  ; a `partial_cmp`: its Option will do
           `(ordering-test ,op ,(second form)))
          (t (ecase op
               (:lt `(eq ,form :less))
               (:gt `(eq ,form :greater))
               (:le (bool `(member ,form '(:less :equal))))
               (:ge (bool `(member ,form '(:greater :equal)))))))))

(defun partial-cmp-form (a ta b tb)
  "A form for `a.partial_cmp(&b)`, which is an Option: of two values of the
types TA and TB, references and all."
  (let ((form (held-order-form :partial-cmp a ta b tb)))
    (flet ((headed-by (name) (and (consp form) (eq (first form) name))))
      (cond ((headed-by 'known-ordering) (second form))
            ((headed-by 'ordering-of) `(some ,form))
            (t `(option-of ,form))))))

(defun held-less-form (a ta b tb)
  "A form that is true when the value of the form A comes before that of B,
by the `Ord::cmp` of their types TA and TB, references and all: what the
library asks where it sorts, or picks the greater of two."
  (let ((form (held-order-form :cmp a ta b tb)))
    (if (and (consp form) (eq (first form) 'ordering-of)
             (consp (second form)) (eq (first (second form)) 'rust-compare))
        `(rust-less ,@(rest (second form)))
        (ordering-test-form :lt form))))

;;; ------------------------------------------------------------------
;;; Any of the six comparisons

(defun path-kind-p (ty)
  "Is TY a Path or a PathBuf?"
  (and (member (prune ty) '(:path :path-buf)) t))

(defun compare-values (op a b ty &optional (with ty))
  "A form comparing the values of the forms A and B, of the types TY and
WITH: one type, or two that the library compares with each other, which are
then kept the same way at run time. But text that is compared with a path is
compared as the path that it is, by its components, and a path is not kept
as text is."
  (multiple-value-bind (ty with) (as-numbers (if (member op '(:eq :ne)) :eq :partial-cmp) ty with)
    (when (and (path-kind-p with) (not (path-kind-p ty)) (not (tv-p ty)))
      (setf a `(as-fs-path ,a)
            ty with))
    (flet ((pick (&rest names) (nth (position op '(:lt :gt :le :ge)) names)))
      (case op
        (:eq (equal-form a ty b with))
        (:ne `(not ,(equal-form a ty b with)))
        (t
         (cond ((float-type-p ty)
                ;; (of the order of floats the Lisp compiler is told late: see FLOAT<)
                (setf *uses-floats* t)
                `(,(pick 'float< 'float> 'float<= 'float>=) ,a ,b))
               ((numeric-type-p ty)
                `(,(pick '< '> '<= '>=) ,a ,b))
               ((eq ty :char)
                `(,(pick 'char< 'char> 'char<= 'char>=) ,a ,b))
               ;; `<` and the other three are what `partial_cmp` says
               (t (ordering-test-form op (order-form :partial-cmp a ty b with)))))))))

;;; ------------------------------------------------------------------
;;; What a `#[derive]` writes

(defun fields-equal-forms (fields a b)
  "A form for each of FIELDS, true when the field is equal in the two
structs that the variables A and B hold."
  (loop for field in fields
        for accessor = (field-accessor field)
        collect (held-equal-form `(,accessor ,a) (field-type field)
                                 `(,accessor ,b) (field-type field))))

(defun derived-eq-form (adt name)
  "`#[derive(PartialEq)]` for ADT: the function NAME, which is its `eq`. Two
structs are equal when each field is; two values of an enum when they are
the same variant, and each field of it is equal."
  (let* ((a (make-symbol "A"))
         (b (make-symbol "B"))
         (*uses-floats* nil)
         (body (ecase (adt-kind adt)
                 (:struct (all-of (fields-equal-forms (adt-fields adt) a b)))
                 (:enum
                  (let ((records (remove nil (adt-variants adt) :key #'variant-sym)))
                    (if (null records)
                        `(eq ,a ,b)
                        `(typecase ,a
                           ,@(loop for v in records
                                   collect `(,(variant-sym v)
                                             ,(all-of
                                               (cons `(typep ,b ',(variant-sym v))
                                                     (fields-equal-forms (variant-fields v) a b)))))
                           (t (eq ,a ,b)))))))))
    `(defun ,name (,a ,b)
       (declare (ignorable ,a ,b))
       ,@(float-safe (list body)))))

(defun fields-order-forms (mode fields a b)
  "A form for each of FIELDS: the order under MODE of the field in the two
structs that the variables A and B hold."
  (loop for field in fields
        for accessor = (field-accessor field)
        collect (held-order-form mode `(,accessor ,a) (field-type field)
                                 `(,accessor ,b) (field-type field))))

(defun variant-number-form (adt x)
  "A form for the discriminant of the variant that the value of the enum ADT
is, which the variable X holds."
  (let* ((variants (adt-variants adt))
         (records (remove nil variants :key #'variant-sym))
         (plain (remove nil variants :key #'variant-keyword))
         (by-keyword `(ecase ,x
                        ,@(loop for v in plain
                                collect `(,(variant-keyword v) ,(variant-disc v))))))
    (if records
        `(typecase ,x
           ,@(loop for v in records
                   collect `(,(variant-sym v) ,(variant-disc v)))
           (t ,(if plain by-keyword 0)))
        by-keyword)))

(defun derived-order-body (adt mode a b)
  "A form for the order under MODE of the two values of ADT that the
variables A and B hold, as a derive has it. Two structs are in the order of
their first fields that differ. Two values of an enum are in the order of
the discriminants of their variants, which is the order the variants were
declared in unless the enum gives them numbers; and two of one variant in
the order of its fields."
  (ecase (adt-kind adt)
    (:struct `(ordering-chain ,@(fields-order-forms mode (adt-fields adt) a b)))
    (:enum
     (let* ((variants (adt-variants adt))
            (records (remove nil variants :key #'variant-sym))
            (rank (make-symbol "RANK"))
            (x (make-symbol "X"))
            (mine (make-symbol "MINE"))
            (theirs (make-symbol "THEIRS")))
       (if (null variants)
           :equal
           `(flet ((,rank (,x) ,(variant-number-form adt x)))
              (declare (inline ,rank))
              (let ((,mine (,rank ,a)) (,theirs (,rank ,b)))
                (cond ((< ,mine ,theirs) :less)
                      ((> ,mine ,theirs) :greater)
                      (t ,(if records
                              `(typecase ,a
                                 ,@(loop for v in records
                                         collect `(,(variant-sym v)
                                                   (ordering-chain
                                                    ,@(fields-order-forms mode (variant-fields v)
                                                                          a b))))
                                 (t :equal))
                              :equal))))))))))

(defun derived-order-form (adt name mode)
  "`#[derive(Ord)]` for ADT, where MODE is :cmp: the function NAME, which is
its `cmp` and gives an Ordering. And `#[derive(PartialOrd)]`, where MODE is
:partial-cmp: its `partial_cmp`, which gives an Option of one. That one asks
each field for its `partial_cmp`; but in a type without type arguments that
derives `Ord` as well it is the `cmp`, as rustc has it."
  (let* ((a (make-symbol "A"))
         (b (make-symbol "B"))
         (*uses-floats* nil)
         (cmp (getf (adt-functions adt) :cmp))
         (body (if (and (eq mode :partial-cmp) cmp (not (adt-instance-of adt)))
                   `(some (,cmp ,a ,b))
                   (let ((order (if (reversed-p adt)
                                    (let* ((inside (first (adt-fields adt)))
                                           (accessor (field-accessor inside))
                                           (type (field-type inside)))
                                      (held-order-form mode `(,accessor ,b) type
                                                       `(,accessor ,a) type))
                                    (derived-order-body adt mode a b))))
                     (if (eq mode :cmp) order `(option-of ,order))))))
    `(defun ,name (,a ,b)
       (declare (ignorable ,a ,b))
       ,@(float-safe (list body)))))

(defun derived-forms (adt)
  "The forms of the functions that the `#[derive]`s of ADT write for it
\(DERIVED-FUNCTIONS has their names), each with what tells the runtime of it:
so that what goes by the value, as Lisp does, comes to the same function."
  (loop for (key name) on (adt-functions adt) by #'cddr
        for form = (case key
                     (:eq (derived-eq-form adt name))
                     ((:cmp :partial-cmp) (derived-order-form adt name key))
                     (:clone (derived-clone-form adt name))
                     (:copy (and (not (number-field adt)) (copier-form adt name)))
                     (:hash (derived-hash-form adt name)))
        when (and form (eq key :copy) (small-copy-p adt))
          collect `(declaim (inline ,name))
        when form
          append (list form `(register-impl ',(adt-sym adt) ,key ',name))))
