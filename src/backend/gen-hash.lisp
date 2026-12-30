;;;; gen-hash.lisp -- what the `hash` of a type feeds a hasher
;;;;
;;;; `x.hash(&mut state)` feeds the hasher bytes, and which bytes is for the
;;;; type of `x` to say (docs/adr/0022). A struct or an enum says it with a
;;;; function of the value and the hasher: the `hash` of an `impl Hash` that
;;;; the program wrote, made for `DefaultHasher`, which is the one hasher
;;;; there is; or the one that a `#[derive(Hash)]` writes, which is made
;;;; here. A type of the library's feeds what it feeds under rustc, written
;;;; out here from what a hasher of our own was fed there: so `finish` gives
;;;; the number that the program prints under rustc. (A trait object is
;;;; hashed by the runtime, which reads the type that it holds: HASH-AS, in
;;;; rt-hash.lisp, has to feed what the forms made here feed.)
;;;;
;;;; A HashMap or a HashSet is made with the `==` and the `hash` of the type
;;;; of its keys, where those are not what the runtime does going by the
;;;; value (KEY-HASHING).

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; `hash`

(defun adt-hash-form (x ty state)
  "HASH-FORM, for a struct or an enum TY."
  (let ((function (type-function ty :hash)))
    (cond (function
           (setf *calls-functions* t)
           `(,function ,x ,state))
          ((equal (resolve ty) (ordering-type)) `(hash-ordering ,x ,state))
          ;; a type of the library's that says nothing more of itself
          (t `(hash-into ,x ,state)))))

(defun hash-form (x ty state)
  "A form that feeds the hasher in the variable STATE what the `hash` of the
type TY writes for the value of the form X: TY with its references, boxes
and Rcs taken off already (HELD-HASH-FORM takes them off). An integer is its
bytes, as many as its type has; text is its bytes and one more; a row says
how many it holds and then feeds each; an Option and a Result say which of
the two they are, as an enum does. The form gives nothing."
  (let ((ty (prune ty)))
    (flet ((held (part) (held-hash-fn part)))
      (cond
        ((int-type-p ty)
         (if (= (int-bits ty) 128)
             `(hasher-write-wide ,state ,x)
             `(hasher-write-int ,state ,x ,(/ (int-bits ty) 8))))
        ((eq ty :bool) `(hasher-write-int ,state (if ,x 1 0) 1))
        ((eq ty :char) `(hasher-write-int ,state (char-code ,x) 4))
        ((member ty '(:str :string)) `(hasher-write-str ,state ,x))
        ((eq ty :unit) `(progn ,x nil))
        ((member ty '(:os-str :os-string)) `(hasher-write-os-str ,state ,x))
        ;; (a SystemTime counts from the epoch, and feeds what the time
        ;; since then would: seconds that may be below nothing, and the rest)
        ((member ty '(:duration :system-time)) `(hasher-write-duration ,state ,x))
        ;; (a path says it itself: see FS-PATH-HASH-INTO)
        ((atom ty) `(hash-into ,x ,state))
        ((row-element ty) `(hash-seq ,x ,state ,(held (row-element ty))))
        (t
         (case (car ty)
           (:adt (adt-hash-form x ty state))
           (:tuple
            (let* ((tuple (if (symbolp x) x (gensym "TUPLE")))
                   (parts (loop for i from 0
                                for part in (cdr ty)
                                collect (held-hash-form `(svref ,tuple ,i) part state))))
              (if (eq tuple x)
                  `(progn ,@parts nil)
                  `(let ((,tuple ,x)) ,@parts nil))))
           (:option `(hash-option ,x ,state ,(held (second ty))))
           (:result `(hash-result ,x ,state ,(held (second ty)) ,(held (third ty))))
           (:std
            (case (second ty)
              (btree-map `(hash-sorted-map ,x ,state ,(held (third ty)) ,(held (fourth ty))))
              (btree-set `(hash-sorted-map ,x ,state ,(held (third ty))))
              (t `(hash-into ,x ,state))))
           (t `(hash-into ,x ,state))))))))

(defun held-hash-form (x ty state)
  "HASH-FORM, for a value as something holds it: of the type TY as it is
written, references, boxes and Rcs and all."
  (multiple-value-bind (x ty) (deref-all x ty)
    (hash-form x ty state)))

(defun held-hash-fn (ty)
  "A form for the function that feeds a hasher what the `hash` of the type
TY writes, for a value as something holds it: a function of the value and
the hasher, which is what a function of the runtime's is handed for what a
row, an Option or a map holds, and what a table is made with for its keys."
  (let ((x (make-symbol "X"))
        (state (make-symbol "STATE")))
    (function-of (list x state) (held-hash-form x ty state))))

;;; ------------------------------------------------------------------
;;; What a `#[derive(Hash)]` writes

(defun discriminant-size (adt)
  "How many bytes a value of the enum ADT feeds a hasher to say which of its
variants it is: those of the integer that its #[repr] names, or the eight of
an isize; and none where there is one variant, with nothing to tell apart."
  (let ((named (find-if (lambda (word)
                          (let ((type (type-name-keyword word)))
                            (and type (int-type-p type))))
                        (adt-repr adt))))
    (cond ((null (cdr (adt-variants adt))) 0)
          (named (min 8 (/ (int-bits (type-name-keyword named)) 8)))
          (t 8))))

(defun fields-hash-forms (fields self state)
  "A form for each of FIELDS, which feeds the hasher in the variable STATE
the field of the struct that the variable SELF holds."
  (loop for field in fields
        collect (held-hash-form `(,(field-accessor field) ,self) (field-type field) state)))

(defun derived-hash-form (adt name)
  "`#[derive(Hash)]` for ADT: the function NAME, which is its `hash`. A
struct feeds the hasher each of its fields, in the order they are declared
in. A value of an enum first feeds it the discriminant of its variant, and
then the fields."
  (let* ((self (make-symbol "SELF"))
         (state (make-symbol "STATE"))
         (body
           (ecase (adt-kind adt)
             (:struct (fields-hash-forms (adt-fields adt) self state))
             (:enum
              (let* ((variants (adt-variants adt))
                     (records (remove nil variants :key #'variant-sym))
                     (plain (remove nil variants :key #'variant-keyword))
                     (size (discriminant-size adt))
                     (of-keyword
                       (and plain (plusp size)
                            `((hasher-write-int
                               ,state
                               (ecase ,self
                                 ,@(loop for v in plain
                                         collect `(,(variant-keyword v) ,(variant-disc v))))
                               ,size)))))
                (if (null records)
                    of-keyword
                    `((typecase ,self
                        ,@(loop for v in records
                                collect `(,(variant-sym v)
                                          ,@(and (plusp size)
                                                 `((hasher-write-int ,state ,(variant-disc v)
                                                                     ,size)))
                                          ,@(fields-hash-forms (variant-fields v) self state)))
                        (t ,@of-keyword)))))))))
    `(defun ,name (,self ,state)
       (declare (ignorable ,self ,state))
       ,@body
       nil)))

;;; ------------------------------------------------------------------
;;; What a HashMap or a HashSet is made with

(defun keyed-plainly-p (ty)
  "Is a key of the type TY found by RUST-EQUAL and RUST-HASH, which go by the
value: is there no struct and no enum in it that has an `==` or a `hash` of
its own (TYPE-FUNCTION)? An enum that is keywords and nothing else is found
so as well, where its two are what derives write: a keyword is equal to
itself and to nothing else, which is all that those say."
  (let ((ty (prune ty)))
    (cond ((atom ty) t)
          ((eq (car ty) :adt)
           (let ((adt (adt-of ty)))
             (or (not (or (own-function-p ty :eq) (own-function-p ty :hash)))
                 (and adt
                      (unit-only-p adt)
                      (not (own-impl (std-trait "PartialEq") ty))
                      (not (own-impl (std-trait "Hash") ty))))))
          ((member (car ty) '(:fn :dyn :iter :param :proj)) t)
          (t (every #'keyed-plainly-p (type-parts ty))))))

(defun key-hashing (key)
  "Forms for the two functions that a HashMap or a HashSet with keys of the
type KEY is made with (docs/adr/0022): the one that says whether two keys
are equal, and the one that feeds a hasher what the `hash` of a key writes.
None where the runtime's own, which go by the value, are what the type
means. Each takes a key, or what the table is asked for a key with: see
KEY-BEHIND, in gen-compare.lisp."
  (multiple-value-bind (ignore inner shared) (key-behind nil key)
    (declare (ignore ignore))
    (cond (shared
           (let ((x (make-symbol "X"))
                 (y (make-symbol "Y"))
                 (state (make-symbol "STATE")))
             (list `(lambda (,x ,y)
                      ,(held-equal-form (key-behind x key) inner (key-behind y key) inner))
                   `(lambda (,x ,state)
                      ,(held-hash-form (key-behind x key) inner state)))))
          ((not (keyed-plainly-p key))
           (list (held-equal-fn key key) (held-hash-fn key))))))

(defun hash-table-form (maker ty &optional capacity)
  "A form that makes a HashMap or a HashSet of the type TY with the runtime's
function MAKER, with room for as many as the form CAPACITY says."
  (let ((keyed (key-hashing (third (prune ty)))))
    `(,maker ,@(cond (keyed (cons (or capacity 0) keyed))
                     (capacity (list capacity))))))
