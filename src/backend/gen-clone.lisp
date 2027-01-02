;;;; gen-clone.lisp -- a clone of a value, as its type has it
;;;;
;;;; What a clone of a value is is for its type to say (docs/adr/0022). A
;;;; struct or an enum says it with a function: the `clone` of an
;;;; `impl Clone` that the program wrote, or the one that a
;;;; `#[derive(Clone)]` writes, which is made here. A type of the library's is
;;;; cloned by the runtime, which is told how: the same type is a Vec of
;;;; charts and a Vec of references to charts, and nothing in the value says
;;;; which. `Vec<&Chart>` is cloned into another Vec that refers to the same
;;;; charts; a Vec<Chart>, into one of new charts, each made by the `clone`
;;;; that a Chart has.

(in-package :clrust.compiler)

(defun clone-descriptor (ty)
  "How a value of the type TY is cloned: what CLONE-AS (rt-rc.lisp) is told.
T where CLONE-VALUE does it, going by the value: a type of the library's
with nothing in it that is said otherwise. (:by FUNCTION) for a struct or an
enum, whose `clone` is FUNCTION (TYPE-FUNCTION). :SHARE for a reference,
whose clone refers to the same thing. Otherwise by parts."
  (let ((ty (prune ty)))
    (flet ((of (head &rest parts)
             (if (every (lambda (part) (eq part t)) parts) t (cons head parts))))
      (if (atom ty)
          t
          (case (car ty)
            ((:ref :ptr) :share)
            (:adt (let ((function (type-function ty :clone)))
                    (cond ((cow-inner ty) (of :cow (clone-descriptor (cow-owns ty))))
                          ((derived-number ty :clone) t)
                          (function (setf *calls-functions* t)
                                    (list :by function))
                          (t t))))
            (:box (clone-descriptor (second ty)))
            ((:vec :array :slice) (of :seq (clone-descriptor (second ty))))
            (:option (of :option (clone-descriptor (second ty))))
            (:result (of :result (clone-descriptor (second ty)) (clone-descriptor (third ty))))
            (:tuple (apply #'of :tuple (mapcar #'clone-descriptor (cdr ty))))
            ;; an iterator and its clone share each item where that does no harm: one
            ;; that is `Copy` and is no heap object here, and a reference
            (:iter (let ((item (second ty)))
                     (of :iter (if (and (copy-type-p item) (not (needs-copy-p item))
                                        (not (needs-drop-p item)))
                                   :share
                                   (clone-descriptor item)))))
            (:std (case (second ty)
                    ((hash-map btree-map)
                     (of :map (clone-descriptor (third ty)) (clone-descriptor (fourth ty))))
                    ;; (a set is known when it is met: nothing is said of its values)
                    ((hash-set btree-set) (of :map (clone-descriptor (third ty))))
                    ((vec-deque linked-list binary-heap) (of :seq (clone-descriptor (third ty))))
                    ((ref-cell cell) (of :cell (clone-descriptor (third ty))))
                    ((manually-drop maybe-uninit pin) (clone-descriptor (third ty)))
                    ((once-cell once-lock) (of :once (clone-descriptor (third ty))))
                    (t t)))
            (t t))))))

(defun clone-form (form type)
  "A form for a clone of the value of FORM, which is of the type TYPE."
  (let ((how (clone-descriptor type)))
    (cond ((eq how :share) form)
          ;; (a closure may own what it took, for all that its type is one Rust copies)
          ((maybe-owning-p type) `(clone-value ,form))
          ;; what Rust copies and is no heap object here is its own clone
          ((and (copy-type-p type) (not (needs-copy-p type))) form)
          ((eq (prune type) :string) `(to-string ,form))
          ((eq how t) `(clone-value ,form))
          ((eq (first how) :by) `(,(second how) ,form))
          (t `(clone-as ,form ',how)))))

(defun clone-how (type)
  "The arguments that tell a function of the runtime how a value of the type
TYPE is cloned: none, where CLONE-VALUE does it."
  (let ((how (clone-descriptor type)))
    (if (eq how t) '() `(',how))))

(defun clone-plan-form (type-sym fields)
  "A form that says which fields of the struct or enum variant TYPE-SYM are
cloned otherwise than CLONE-VALUE would, and how: ((accessor . how) ...). NIL
if it has none. This is for CLONE-STRUCT, which clones a struct that has no
`clone` of its own, going by the value: only Lisp can ask for that."
  (let ((plan (loop for field in fields
                    for how = (clone-descriptor (field-type field))
                    unless (eq how t) collect (cons (field-accessor field) how))))
    (and plan `(setf (get ',type-sym 'clone-plan) ',plan))))

;;; ------------------------------------------------------------------
;;; What Rust copies

;;; A struct, a tuple, an array and a `Some` are each an object here, which can
;;; be changed where it is. So a copy of one is another object, with a copy in
;;; it of whatever it holds that is such an object too. That is for the type to
;;; say as well: a struct or an enum has a function for it, COPY-POINT, and what
;;; the library has is copied by its parts.

(defun copied-parts-form (form reader make types)
  "A copy of the object that FORM computes: MAKE is given a form for each of
its parts, which are of TYPES, and makes the form of the copy. READER gives the
form that reads the part of that number from a variable."
  (let ((object (make-symbol "OBJECT")))
    `(let ((,object ,form))
       ,(funcall make object
                 (loop for type in types
                       for i from 0
                       collect (copy-form (funcall reader object i) type))))))

(defun copied-row-form (form type)
  "A copy of the array that FORM computes, of things of the TYPE."
  (if (needs-copy-p type)
      (let* ((each (make-symbol "EACH"))
             (copy (copy-form each type)))
        `(copy-row-by ,(if (and (consp copy) (equal (rest copy) (list each)))
                           `(function ,(first copy))
                           `(lambda (,each) ,copy))
                      ,form))
      `(copy-row ,form)))

(defun copied-tuple-form (form types)
  (if (cl:some #'needs-copy-p types)
      (copied-parts-form form
                         (lambda (tuple i) `(svref ,tuple ,i))
                         (lambda (tuple parts) (declare (ignore tuple)) `(vector ,@parts))
                         types)
      `(copy-row ,form)))

(defun copied-option-form (form type)
  (if (needs-copy-p type)
      (copied-parts-form form
                         (lambda (option i) (declare (ignore i)) `(some-value ,option))
                         (lambda (option parts) `(if (some-p ,option) (some ,@parts) ,option))
                         (list type))
      `(copy-option ,form)))

(defun copied-result-form (form types)
  (if (cl:some #'needs-copy-p types)
      (copied-parts-form form
                         (lambda (result i) (list (if (zerop i) 'ok-value 'err-value) result))
                         (lambda (result parts)
                           `(if (ok-p ,result) (ok ,(first parts)) (err ,(second parts))))
                         types)
      `(copy-result ,form)))

(defun copy-form (form type)
  "A form for a copy of what FORM computes, a value of the type TYPE, which is
one that Rust copies."
  (let* ((type (prune type))
         (adt (adt-of type))
         (copier (and adt (getf (adt-functions adt) :copy))))
    (cond ((not (needs-copy-p type)) form)
          ;; (nothing can be changed in a struct without fields)
          ((and adt (eq (adt-kind adt) :struct) (null (adt-fields adt))) form)
          ((eq (type-head type) :array) (copied-row-form form (second type)))
          ;; (only the value knows whether there is a closure in it that owns
          ;; something, and is left alone; and only it what an `impl Copy` is)
          ((maybe-owning-p type) `(copy-value ,form))
          (copier `(,copier ,form))
          (t (case (type-head type)
               (:tuple (copied-tuple-form form (rest type)))
               (:option (copied-option-form form (second type)))
               (:result (copied-result-form form (rest type)))
               (:std (if (or (kept-inner type) (pin-inner type))
                         (copy-form form (third type))
                         `(copy-value ,form)))
               (t `(copy-value ,form)))))))

(defun copied-fields-form (ctor fields self)
  "What CTOR makes of a copy of each of FIELDS of the struct that the variable
SELF holds."
  `(,ctor ,@(loop for field in fields
                  collect (copy-form `(,(field-accessor field) ,self) (field-type field)))))

(defun small-copy-p (adt)
  "Is a copy of an ADT so little to make that it is made where it is wanted,
without a call?"
  (and (eq (adt-kind adt) :struct)
       (<= (length (adt-fields adt)) 4)
       (notany (lambda (field) (needs-copy-p (field-type field))) (adt-fields adt))))

(defun copier-form (adt name)
  "The function NAME, which copies an ADT."
  (let ((self (make-symbol "SELF")))
    `(defun ,name (,self)
       ,@(if (eq (adt-kind adt) :struct)
             `((declare (type ,(adt-sym adt) ,self))
               ,(copied-fields-form (adt-ctor adt) (adt-fields adt) self))
             `((typecase ,self
                 ,@(loop for variant in (adt-variants adt)
                         when (variant-sym variant)
                           collect (list (variant-sym variant)
                                         (copied-fields-form (variant-ctor variant)
                                                             (variant-fields variant) self)))
                 (t ,self)))))))

;;; ------------------------------------------------------------------
;;; What `#[derive(Clone)]` writes

(defun fields-clone-forms (fields self)
  "A form for each of FIELDS: a clone of the field of the struct that the
variable SELF holds, as the type of the field has it."
  (loop for field in fields
        collect (clone-form `(,(field-accessor field) ,self) (field-type field))))

(defun derived-clone-form (adt name)
  "`#[derive(Clone)]` for ADT: the function NAME, which is its `clone`. It
makes a struct like the one it is given, of a clone of each field; and of an
enum, the variant that it is given, likewise. A variant without fields is
its own clone. What is `Copy` is cloned by being copied."
  (let* ((self (make-symbol "SELF"))
         (records (and (eq (adt-kind adt) :enum)
                       (remove nil (adt-variants adt) :key #'variant-sym)))
         (body (cond ((adt-copy-p adt)
                      (if (or (eq (adt-kind adt) :struct) records)
                          (copy-form self (adt-type adt))
                          self))
                     ((eq (adt-kind adt) :struct)
                      `(,(adt-ctor adt) ,@(fields-clone-forms (adt-fields adt) self)))
                     ((null records) self)
                     (t `(typecase ,self
                           ,@(loop for v in records
                                   collect `(,(variant-sym v)
                                             (,(variant-ctor v)
                                              ,@(fields-clone-forms (variant-fields v) self))))
                           (t ,self))))))
    `(defun ,name (,self)
       (declare (ignorable ,self))
       ,body)))
