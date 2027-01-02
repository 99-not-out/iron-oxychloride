;;;; gen-traits.lisp -- compiling traits and their implementations
;;;;
;;;; See traits.lisp for what a trait becomes. This file is the part that
;;;; writes the Lisp: generic functions, methods, and the forms that turn a
;;;; value into a trait object, an iterator, or another type.

(in-package :clrust.compiler)

(defun call-form (sig &rest arguments)
  "A form calling the Rust function SIG with the ARGUMENTS forms."
  (setf *calls-functions* t)
  `(,(fsig-sym sig) ,@arguments))

(defun user-iter-form (form impl &optional place)
  "FORM is a value whose type has the Iterator impl IMPL: the same thing as
one of the runtime's own iterators. An enum is no object that stays the same
while it is gone through, and what its functions are given is where it is: that
is what FORM computes if PLACE is true, of a `&mut`. The iterator can be gone
through from its end where the type is a DoubleEndedIterator as well, and knows
how long it is where it is an ExactSizeIterator. What is in an object is asked
for its functions when it runs (REGISTRY-KEY)."
  (setf *calls-functions* t)
  (when (eq (type-head (timpl-self-type impl)) :dyn)
    (flet ((above (name)
             (and (find (std-trait name) (object-impls (timpl-self-type impl)) :key #'timpl-trait) t)))
      (return-from user-iter-form
        `(object-iter ,form ,(above "DoubleEndedIterator") ,(above "ExactSizeIterator")))))
  (flet ((method (impl name)
           (let ((sig (and impl (gethash name (timpl-methods impl)))))
             (and (fsig-p sig) (fsig-sym sig) `#',(fsig-sym sig))))
         (as-well (name)
           (let ((also (first (trait-impls-for (std-trait name) (timpl-self-type impl)))))
             (and also (impl-made also)))))
    (let* ((back (method (as-well "DoubleEndedIterator") "next_back"))
           (hint (method impl "size_hint"))
           (kept (and (not place) (not (container-type-p (timpl-self-type impl)))
                      (gensym "ITER")))
           (made `(user-iter ,(method impl "next") ,(if kept `(locative ,kept) form)
                             ,@(and back `(:back ,back))
                             ;; (what it is now, which is what `&self` is given)
                             ,@(cond ((null hint) '())
                                     ((container-type-p (timpl-self-type impl)) `(:hint ,hint))
                                     (t `(:hint (lambda (found-at) (,(second hint) (loc-value found-at))))))
                             ,@(and hint (as-well "ExactSizeIterator") '(:exact t)))))
      (if kept `(let ((,kept ,form)) ,made) made))))

(defun into-iter-call (form impl)
  "FORM is a value whose type has the IntoIterator impl IMPL: a form that
calls its `into_iter` with it."
  (setf *calls-functions* t)
  `(,(fsig-sym (gethash "into_iter" (timpl-methods impl))) ,form))

(defun into-iter-form (form impl)
  "FORM is a value whose type has the IntoIterator impl IMPL: what its
`into_iter` makes of it, as one of the runtime's own iterators. That is what
it makes, unless it makes an iterator of the program's."
  (let ((made (into-iter-call form impl))
        (theirs (iterator-impl (cdr (assoc "IntoIter" (timpl-assoc impl) :test #'string=)))))
    (if theirs (user-iter-form made theirs) made)))

(defun conversion-form (conversion form to)
  "The form that makes a value of the type TO of what FORM computes, by `From`:
CONVERSION is how, as FIND-CONVERSION found it."
  (ecase (first conversion)
    (:fn (setf *calls-functions* t) `(,(fsig-sym (second conversion)) ,form))
    (:identity form)
    ;; what the impl says does it
    (:call (if (eq (second conversion) 'identity) form `(,(second conversion) ,form)))
    (:socket-addr (let ((pair (gensym "PAIR")))
                    `(let ((,pair ,form))
                       (socket-addr-new ,(conversion-form (second conversion) `(svref ,pair 0)
                                                          '(:adt ip-addr))
                                        (svref ,pair 1)))))
    ;; a str or a row of its own, in a Box: the String or the Vec that is made
    ;; of it is what is held; and in an Rc or an Arc, which then holds that
    (:as (conversion-form (second conversion) form (third conversion)))
    (:shared `(make-rc ,(conversion-form (second conversion) form (third conversion))))
    (:holder (holder-form form to))
    (:collect (collect-form to form))  ; a set or a map, of an array
    (:row `(vec-from ,form))            ; of an array: something that can grow
    (:heap (heap-from-form to `(vec-from ,form)))
    (:to-vec `(to-vec ,form ,@(clone-how (second (prune to)))))
    (:bytes `(vec-from (str-bytes ,form)))
    (:c-bytes `(vec-from (c-text-bytes ,form)))
    (:to-string `(to-string ,form))
    (:path-buf `(fs-path-from ,form))
    (:error-kind `(io-error-of-kind ,form))
    (:os-string `(to-string (os-text ,form)))
    (:char-string `(to-string (string ,form)))
    (:float `(float ,form ,(float-zero to)))
    (:bool-int `(if ,form 1 0))
    (:bool-float `(if ,form ,(float 1 (float-zero to)) ,(float-zero to)))
    (:char-code `(char-code ,form))
    (:code-char `(code-char ,form))
    (:some `(some ,form))
    (:non-null `(,(adt-ctor (adt-of to)) ,(reference-pointer-form form (second conversion))))
    (:cow-borrowed `(make-cow-borrowed ,form))
    (:cow-owned `(make-cow-owned ,form))
    (:behind-cow (conversion-form (second conversion) `(cow-value ,form) to))
    ;; what is in the Cow, where it owns it; and else that is made
    (:from-cow (let* ((cow (gensym "COW"))
                      (owned `(let ((,cow ,form))
                                (if (cow-owned-p ,cow)
                                    (cow-value ,cow)
                                    ,(owned-form `(cow-value ,cow) (second conversion))))))
                 (if (third conversion) `(make-rc ,owned) owned)))
    (:dyn (dyn-form form (second conversion)))
    ;; Box<dyn Error> from a message: an error that says it
    (:string-error `(make-dyn-box ':string (to-string ,form) t))))

(defun holder-form (form to)
  "The form that makes a TO, one of the types that hold one thing, of what FORM
computes: see HOLDER-OF-ONE-P."
  (let ((to (prune to)))
    (if (atom to)
        `(make-atomic ,form)
        (ecase (second to)
          ((rc arc) `(make-rc ,form))
          (atomic-ptr `(make-atomic ,form))
          ((cell ref-cell unsafe-cell) `(make-ref-cell ,form))
          ((mutex rw-lock) `(make-lock-cell ,form))
          ((once-cell once-lock) `(make-once-cell ,form))))))

(defun try-conversion-form (how form from to)
  "The form that tries what FORM computes, a value of the type FROM, as one of
the type TO, by `TryFrom`: a Result. HOW is as FIND-TRY-CONVERSION found it."
  (declare (ignorable from))
  (ecase (first how)
    (:fn (call-form (second how) form))
    ;; one that is made From the other, which cannot fail
    (:sure `(ok ,(conversion-form (second how) form to)))
    ;; from one integer type to another: the number fits, or it does not
    (:int `(int-try-from ,form ,(int-bits to) ,(int-signed-p to)))
    (:non-zero `(int-try-non-zero ,form))
    ;; (between two that are not 0, as between the numbers that they are)
    (:number (try-conversion-form (list :int) form (number-inner from) (number-inner to)))
    (:bool `(int-try-bool ,form))
    (:char `(char-try-from ,form))
    (:char-code `(char-try-into ,form ,(int-bits to)))
    ;; a Vec as an array: itself, which is given back if it is not as long; a
    ;; slice, of which copies are made; and a slice as a reference to an array,
    ;; which it is
    (:vec `(vec-try-into-array ,form ,(third (if (eq (type-head to) :box) (prune (second to)) to))))
    (:slice `(slice-try-into-array ,form ,(third to) ,@(clone-how (second to))))
    (:part `(slice-try-as-array ,form ,(third (prune (third to)))))
    (:text `(string-from-utf8 ,form))))

(defun text-reading-form (how form to)
  "The form that reads the text that FORM computes as a value of the type TO, by
`FromStr`: a Result. HOW is as FIND-TEXT-READING found it."
  (ecase (first how)
    (:fn (call-form (second how) form))
    (:call `(,(second how) ,form))
    (:int `(parse-int ,form ,(int-bits to) ,(int-signed-p to)))
    (:non-zero (let ((int (prune (number-inner to))))
                 `(parse-non-zero ,form ,(int-bits int) ,(int-signed-p int))))
    (:float `(parse-float ,form ,(float-zero to)))
    (:bool `(parse-bool ,form))
    (:char `(parse-char ,form))
    ;; text is read as a String, as a PathBuf, as an OsString: it is one
    (:sure `(ok ,(conversion-form (second how) form to)))))

(defun object-type-key (type)
  "TYPE as a DYN-BOX has it, for what is in it: two types that are the same
are written the same. (What says of a closure that it is an `Fn` or an
`FnMut` tells no types apart: see FN-TRAIT-MARK.)"
  (let ((type (resolve type)))
    (labels ((key (part)
               (cond ((atom part) part)
                     ((eq (car part) :fn) (list :fn (mapcar #'key (second part)) (key (third part))))
                     (t (mapcar #'key part)))))
      (key type))))

(defun held-type-key (type)
  "OBJECT-TYPE-KEY; but of a struct, which is its own object, its class."
  (if (struct-type-p type) (adt-sym (adt-of type)) (object-type-key type)))

(defun dyn-form (form actual &optional (owned t))
  "FORM computes a value of the type ACTUAL (or a reference to one): the
same as a trait object. OWNED says that the trait object is given the value
to keep, as a Box<dyn Trait> is, and so is what drops it."
  (let ((actual (resolve actual)))
    (if (or (struct-type-p actual) (eq (type-head actual) :dyn))
        form                            ; a struct is its own trait object
        (let ((how (and owned (drop-descriptor actual)))
              ;; (a `&mut` that is a place, and is the value itself: what is
              ;; in the box would be taken for the place of an i32 that was
              ;; lent, so it is given a place of its own)
              (form (if (locative-ref-p actual)
                       (let ((held (gensym "HELD"))) `(let ((,held ,form)) (locative ,held)))
                       form)))
          `(make-dyn-box ',(object-type-key actual) ,form ,(and (container-type-p actual) t)
                         ,@(when how `(',how)))))))

(defgen (:qpath ty-syn trait-syn name &optional targs)
  ;; <Scooter as Vehicle>::WHEELS, or a function of an impl, not being called
  (if (info node :rewrite)
      ;; <Grid>::UNIT, which is Grid::UNIT: a value of its own, as below
      (gen-value (info node :rewrite))
      (ecase (info node :kind)
        ;; Each use of a constant is a value of its own, and this is no place
        ;; that GEN-VALUE would copy it out of: so it is copied here.
        (:global (let* ((g (info node :gvar))
                        (form (global-form g)))
                   (copy-form form (gvar-type g))))
        (:literal (float-constant-form (info node :value))) ; <f64>::INFINITY
        (:fn (fn-value-form (info node :fsig))))))

;;; ------------------------------------------------------------------
;;; Generic functions and methods

(defun stale-function-p (sym arity)
  "Is SYM defined as something a DEFGENERIC with ARITY required arguments
could not replace: another kind of function, or one with another arity?"
  (and (fboundp sym)
       (let ((function (fdefinition sym)))
         (or (not (typep function 'generic-function))
             (/= (length (sb-mop:generic-function-lambda-list function)) arity)))))

(defun lent-as (tm)
  "How the trait method TM is lent what it is called on: its SELF-KIND, and of
a `self: Pin<&mut Self>` that of the `&mut`."
  (let ((pointer (getf (cdr (tmethod-item tm)) :self-pointer)))
    (loop while (and (eq (car pointer) :t-path) (equal (car (last (second pointer))) "Pin"))
          do (setf pointer (first (third pointer))))
    (if (eq (car pointer) :t-ref)
        (if (second pointer) :mut :ref)
        (tmethod-self-kind tm))))

(defun gen-trait-function (trait tm &optional (sym (tmethod-sym tm)) args)
  "The generic function SYM for the trait method TM, of TRAIT<ARGS> where the
trait has type parameters. Its one method of its own
takes a DYN-BOX: a trait object that is not a struct. What else it is given
that is a `Self` is in such a box as well, and what it gives that is one is put
in one: that is so of an `impl Trait`, and there is no `dyn Trait` with such a
method."
  (let* ((self (local-symbol "self"))
         (params (getf (cdr (tmethod-item tm)) :params))
         (vars (loop for (pat nil) in params
                     for i from 0
                     collect (if (eq (car pat) :p-bind)
                                 (local-symbol (second pat))
                                 (make-symbol (format nil "ARG~D" i)))))
         (call `(funcall (dyn-impl ',sym ,self)
                         (dyn-receiver ,self ,(eq (lent-as tm) :mut))
                         ,@(loop for var in vars
                                 for (nil syn) in params
                                 for lent = (eq (car syn) :t-ref)
                                 collect (if (simple-path-p (if lent (third syn) syn) "Self")
                                             `(dyn-beside ,var ,(and lent (second syn) t))
                                             var))))
         (doc (trait-signature-string trait tm args)))
    (append
     (when (stale-function-p sym (1+ (length vars)))
       `((fmakunbound ',sym)))
     `((defgeneric ,sym (,self ,@vars)
         (:documentation ,doc)
         ,@(when (called-on-a-cell-p trait tm)
             ;; (what the trait provides is called on any)
             `((:method ((,self rc-cell) ,@vars)
                 (let ((own (shared-impl ',sym ,self)))
                   (if own
                       (funcall own (rc-of-object ,self) ,@vars)
                       (call-next-method))))))
         (:method ((,self dyn-box) ,@vars)
           ,(if (let ((ret (getf (cdr (tmethod-item tm)) :ret)))
                  (and ret (simple-path-p ret "Self")))
                `(dyn-again ,self ,call)
                call)))))))

(defun trait-methods-in-order (trait)
  (loop for member in (getf (cdr (trait-item trait)) :items)
        when (eq (car member) :fn)
          collect (gethash (getf (cdr member) :name) (trait-methods trait))))

(defun gen-trait (trait)
  "=> the DEFGENERICs of TRAIT"
  (loop for tm in (trait-methods-in-order trait)
        when (tmethod-sym tm)
          append (gen-trait-function trait tm)))

(defun gen-method (item sig specializer)
  "=> a DEFMETHOD on a trait's generic function for the checked fn ITEM, for
receivers of the class SPECIALIZER."
  (with-codegen-state
    (let ((plist (cdr item))
          (name (fsig-sym sig))
          (*told-from* (fsig-tracks sig))
          (self (var-sym (info item :self-var)))
          (vars '()) (wrappers '()) (ignored '()))
      (setf *fn-block* name)            ; DEFMETHOD's own block serves `return`
      (loop for (pat nil) in (getf plist :params)
            do (multiple-value-bind (var wrap ignore) (gen-parameter pat)
                 (push var vars)
                 (push wrap wrappers)
                 (when ignore (push var ignored))))
      (setf vars (nreverse vars))
      (let ((forms (or (call-with-temps (lambda () (block-forms (getf plist :body)))) (list nil))))
        (dolist (wrap wrappers) (setf forms (funcall wrap forms)))
        (setf forms (in-frame (own-self-forms sig self forms)))
        ;; (a parameter with a class to its name counts as used; a bare one does not)
        (when (and (eq specializer t) (not (mentions-symbol-p self forms)))
          (push self ignored))
        (list `(defmethod ,name (,(if (eq specializer t) self (list self specializer)) ,@vars)
                 ,(fsig-string sig)
                 ,@(type-declarations vars (fsig-params sig))
                 ,@(when ignored `((declare (ignore ,@ignored))))
                 ,@(float-safe forms)))))))

(defun gen-default-method (tm)
  "=> the method for any receiver that the default of TM is."
  (destructuring-bind (item . sig) (tmethod-default tm)
    (gen-method-for-any item sig (tmethod-default-asks-self tm))))

(defun gen-method-for-any (item sig asks-self)
  "=> the method for any receiver that the fn ITEM is, which a trait provides.
None where that asks of `Self` what nothing says of a trait,
`size_of::<Self>()`: then it is there for each impl and for no Lisp class."
  (handler-case (gen-method item sig t)
    (rust-compile-error (e)
      (unless asks-self (error e))
      nil)))

;;; The generic functions of a trait that is given types: LISTENER<KNOCK>.HEAR.
;;; See src/check/objects.lisp. Each of these gives a list of (name . forms).

(defun gen-object-functions (functions)
  (let ((trait (object-functions-trait functions)))
    (loop for (name . sym) in (object-functions-names functions)
          collect (cons sym (gen-trait-function trait (gethash name (trait-methods trait)) sym
                                              (object-functions-args functions))))))

(defun gen-object-defaults (functions)
  "What the trait of FUNCTIONS provides, for a Lisp class that joins them."
  (loop for (sym item sig asks-self) in (object-functions-defaults functions)
        for forms = (let ((*type-env* (fsig-env sig)) (*self-type* (fsig-self-type sig)))
                      (gen-method-for-any item sig asks-self))
        when forms collect (cons sym forms)))

(defun gen-object-type (made)
  "The methods that MADE is of. Those of a struct are methods of the generic
functions; of any other type, functions that a DYN-BOX leads to. Where such a
type has a function of its own to call, it is led to that."
  (let* ((type (object-methods-type made))
         (functions (object-methods-functions made))
         (adt (and (struct-type-p type) (adt-of type)))
         (key (held-type-key type)))
    (loop for (name item sig) in (object-methods-work made)
          for sym = (cdr (assoc name (object-functions-names functions) :test #'string=))
          for *type-env* = (fsig-env sig)
          for *self-type* = type
          collect (if (and adt (not (called-on-a-cell-p
                                     (object-functions-trait functions)
                                     (gethash name (trait-methods (object-functions-trait functions))))))
                      (cons sym (gen-method item sig (adt-sym adt)))
                      (let ((own (forwarded-to item)))
                        (cons (or own (fsig-sym sig))
                              (append (unless own (gen-fn item sig))
                                      `((register-dyn-impl ',sym ',key
                                                           ',(or own (fsig-sym sig)))))))))))

(defun forwarded-to (item)
  "The function that ITEM calls, which FORWARDING-ITEM made: NIL where what it
calls is a form in line."
  (let ((sig (info (third (getf (cdr item) :body)) :fsig)))
    (and sig (null (fsig-emit sig)) (fsig-sym sig))))

(defun registry-key (impl method)
  "If the runtime's own equality, ordering, cloning or formatting should call
METHOD of IMPL: the key to register it under."
  (let ((trait (timpl-trait impl)) (self (timpl-self-type impl)))
    (and (trait-std trait)
         (or (adt-of self) (eq (type-head self) :dyn))
         (flet ((is (name) (eq trait (std-trait name)))
                (same-rhs () (equal (first (timpl-args impl)) self)))
           (cond ((and (is "PartialEq") (string= method "eq") (same-rhs)) :eq)
                 ((and (is "PartialOrd") (string= method "partial_cmp") (same-rhs)) :partial-cmp)
                 ((and (is "Ord") (string= method "cmp")) :cmp)
                 ((and (is "Clone") (string= method "clone")) :clone)
                 ((and (string= method "fmt") (car (rassoc-if #'is *traits-of-braces*))))
                 ((and (is "fmt::Write") (string= method "write_str")) :write-str)
                 ((and (is "fmt::Write") (string= method "write_char")) :write-char)
                 ((is "Error") (cdr (assoc method '(("source" . :source) ("description" . :description)
                                                    ("cause" . :cause))
                                          :test #'string=)))
                 ((and (is "Drop") (string= method "drop")) :drop) ; DROP-VALUE calls it
                 ;; what a hasher is fed by: rt-hash.lisp
                 ((is "Hasher")
                  (string-case method
                    ("finish" :hasher-finish)
                    ("write" :hasher-write)
                    (t (intern (substitute #\- #\_ (string-upcase method)) :keyword))))
                 ;; OBJECT-ITER goes through an object by these
                 ((and (is "Iterator") (string= method "next")) :iter-next)
                 ((and (is "Iterator") (string= method "size_hint")) :iter-hint)
                 ((and (is "DoubleEndedIterator") (string= method "next_back")) :iter-back)
                 ((and (is "fmt::Write") (string= method "write_fmt")) :write-fmt)
                 ;; rt-io.lisp reads and writes through these: `read_exact`
                 ;; is :IO-READ-EXACT
                 ((cl:some #'is *io-traits*)
                  (intern (format nil "IO-~A" (substitute #\- #\_ (string-upcase method)))
                          :keyword)))))))

(defun hash-registration (sig gfn types)
  "SIG is the function made from GFN for TYPES. If it is the `hash` that a
program wrote for a struct or an enum, made for any hasher there is: the form
that tells the runtime of it, as REGISTRY-KEY has the functions of the other
traits told. (A `hash` has a type parameter, and is made from a template.)"
  (let* ((impl (gfn-impl gfn))
         (self (and impl (timpl-self-type impl))))
    (when (and impl
               (or (adt-of self) (eq (type-head self) :dyn))
               (eq (timpl-trait impl) (std-trait "Hash"))
               (equal types (any-hasher)))
      (registration self :hash (fsig-sym sig)))))

(defun registration (self key function)
  "The form that tells the runtime that FUNCTION is what the type SELF has for
KEY: a struct, an enum, or a trait object."
  (if (eq (type-head self) :dyn)
      `(register-object-impl ',(object-type-key self) ,key ',function)
      `(register-impl ',(adt-sym (adt-of self)) ,key ',function)))

(defun gen-impl-fn (impl item sig tm)
  "=> the forms for one function of a trait implementation"
  (let ((self-type (timpl-self-type impl)))
    (if (and (tmethod-sym tm) (eq (fsig-sym sig) (tmethod-sym tm)))
        (gen-method item sig (adt-sym (adt-of self-type)))
        (append (gen-fn item sig)
                ;; a trait of yours, for a type that is not a struct, or called
                ;; on an Rc. (A `dyn Shape` is no more made an object of another
                ;; trait than any type without a size is.)
                (when (and (tmethod-sym tm) (not (eq (type-head self-type) :dyn)))
                  `((register-dyn-impl ',(tmethod-sym tm) ',(held-type-key self-type)
                                       ',(fsig-sym sig))))
                (let ((key (registry-key impl (tmethod-name tm))))
                  (and key (list (registration self-type key (fsig-sym sig)))))))))

(defun gen-inherited-default (impl sig)
  "IMPL takes the trait's default for the method SIG, and its type is a
struct: it inherits the generic function's method for any receiver, and there
is nothing to compile. But an earlier version of the impl may have had a
method of its own, which then has to go: OWN-METHOD and FORGET-METHOD are
the runtime's, since compiled code calls the second."
  (let ((class (adt-sym (adt-of (timpl-self-type impl)))))
    (when (own-method (fsig-sym sig) class)
      `((forget-method ',(fsig-sym sig) ',class)))))
