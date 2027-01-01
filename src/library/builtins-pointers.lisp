;;;; builtins-pointers.lisp -- std::ptr, and what a raw pointer has of its own:
;;;; what a call of each of those functions becomes
;;;;
;;;; They are declared in src/library/std/ptr.rs, those of a pointer once for
;;;; `*const T` and once for `*mut T`. What a pointer is when the program runs
;;;; is in src/runtime/rt-pointers.lisp.

(in-package :clrust.compiler)

(defmacro defpointed (name types lambda-list &body body)
  "What a call becomes of the function NAME, or of each of a list of them, of a
`*const T` and of a `*mut T`. The rest is as DEFEMIT has it."
  `(defemit ,(loop for name in (if (listp name) name (list name))
                   collect (format nil "const-ptr::~A" name)
                   collect (format nil "mut-ptr::~A" name))
       ,types ,lambda-list
     ,@body))

;;; ------------------------------------------------------------------
;;; To make one, and to tell one from another

(defemit ("std::ptr::null" "std::ptr::null_mut") () () '(null-pointer))
(defemit ("std::ptr::dangling" "std::ptr::dangling_mut") ((of "T")) ()
  `(bare-pointer ,(max 1 (or (second (type-layout of)) 8))))
(defemit ("std::ptr::without_provenance" "std::ptr::without_provenance_mut"
          "std::ptr::with_exposed_provenance" "std::ptr::with_exposed_provenance_mut")
    () (address) `(bare-pointer ,address))
(defemit "std::ptr::from_ref" ((of "T")) (value) (reference-pointer-form value (list :ref nil of)))
(defemit "std::ptr::from_mut" ((of "T")) (value) (reference-pointer-form value (list :ref t of)))
(defemit "std::ptr::hash" ((of "T")) (pointer state)
  `(let ((pointer ,pointer) (state ,state)) (hash-pointer pointer state ,(pointee-size of))))

(defemit "std::ptr::fn_addr_eq" () (f g) `(eq ,f ,g))

(defpointed "cast" ((from "T") (to "U")) (pointer) (pointer-cast-form pointer from to))
(defemit "std::ptr::measured" ((of "T")) (pointer) `(some-address ,pointer ,(pointee-size of)))
(defpointed "addr" ((of "T")) (pointer) (pointer-address-form pointer of))
(defpointed "expose_provenance" ((of "T")) (pointer) (pointer-address-form pointer of))

(defemit "const-ptr::cast_mut" () (pointer) pointer)
(defemit "mut-ptr::cast_const" () (pointer) pointer)
(defemit "std::fmt::Pointer::fmt" ((of "Self")) (pointer formatter)
  `(let ((shown ,(pointer-shown-form pointer of)))
     (fmt-pad ,formatter shown)))

(defun lent-if-there-form (pointer of mut)
  "`p.as_ref()`, or `p.as_mut()` where MUT."
  `(let ((pointer ,pointer))
     (if (pointer-null-p pointer) :none (some ,(pointer-reference-form 'pointer of mut)))))

(defpointed "as_ref" ((of "T")) (pointer) (lent-if-there-form pointer of nil))
(defemit "mut-ptr::as_mut" ((of "T")) (pointer) (lent-if-there-form pointer of t))

;;; ------------------------------------------------------------------
;;; Steps

(defpointed ("add" "wrapping_add" "offset" "wrapping_offset") ((of "T")) (pointer count)
  `(pointer-add ,pointer ,count ,(pointee-size of)))
(defpointed ("sub" "wrapping_sub") ((of "T")) (pointer count)
  `(pointer-add ,pointer (- ,count) ,(pointee-size of)))
(defpointed "offset_from" ((of "T")) (pointer origin)
  `(pointer-distance ,pointer ,origin ,(pointee-size of)))

;;; ------------------------------------------------------------------
;;; To read and to write

(defun pointer-take-form (pointer of)
  `(pointed (pointer-take ,pointer) ,(cl-type of) ,(type-string of)))

(defun pointer-put-form (pointer value of)
  (if (cl:some (lambda (test) (funcall test of)) '(int-type-p float-type-p))
      `(progn (setf (pointer-ref ,pointer) ,value) nil)
      `(pointer-put ,pointer ,value)))

(defemit ("std::ptr::read" "std::ptr::read_unaligned" "std::ptr::read_volatile") ((of "T")) (pointer)
  (pointer-take-form pointer of))
(defpointed ("read" "read_unaligned" "read_volatile") ((of "T")) (pointer)
  (pointer-take-form pointer of))
(defemit ("std::ptr::write" "std::ptr::write_unaligned" "std::ptr::write_volatile"
          "mut-ptr::write" "mut-ptr::write_unaligned" "mut-ptr::write_volatile")
    ((of "T")) (pointer value)
  `(let ((pointer ,pointer)) ,(pointer-put-form 'pointer value of)))
(defemit ("std::ptr::write_bytes" "mut-ptr::write_bytes") ((of "T")) (pointer byte count)
  `(let ((pointer ,pointer) (byte ,byte))
     (pointer-fill pointer byte ,count ,(pointee-size of) ',(raw-type of) ,(type-string of))))
(defemit ("std::ptr::replace" "mut-ptr::replace") ((of "T")) (pointer value)
  `(pointed (pointer-replace ,pointer ,value) ,(cl-type of) ,(type-string of)))
(defemit ("std::ptr::swap" "mut-ptr::swap") ((of "T")) (a b)
  `(pointer-swap ,a ,b 1 ,(pointee-size of)))
(defemit "std::ptr::swap_nonoverlapping" ((of "T")) (a b count)
  `(pointer-swap ,a ,b ,count ,(pointee-size of)))
(defemit ("std::ptr::copy" "std::ptr::copy_nonoverlapping"
          "const-ptr::copy_to" "const-ptr::copy_to_nonoverlapping"
          "mut-ptr::copy_to" "mut-ptr::copy_to_nonoverlapping")
    ((of "T")) (from to count)
  `(pointer-copy ,from ,to ,count ,(pointee-size of)))
(defemit ("mut-ptr::copy_from" "mut-ptr::copy_from_nonoverlapping") ((of "T")) (to from count)
  `(let ((to ,to)) (pointer-copy ,from to ,count ,(pointee-size of))))
(defemit ("std::ptr::drop_in_place" "mut-ptr::drop_in_place") ((of "T")) (pointer)
  (if (needs-drop-p of)
      (drop-form (pointed-form pointer of) of)
      `(progn ,pointer nil)))
;;; ------------------------------------------------------------------
;;; To several that stand in a row

(defemit ("std::ptr::slice_from_raw_parts" "std::ptr::slice_from_raw_parts_mut") () (start count)
  `(slice-pointer (pointer-row ,start ,count)))
(defpointed "len" () (pointer) `(length (the vector (pointer-ref ,pointer))))
(defpointed "is_empty" () (pointer) `(zerop (length (the vector (pointer-ref ,pointer)))))

;;; ------------------------------------------------------------------
;;; What a row, and an Rc, have to do with them

(defemit "std::slice::from_raw_parts" () (start count) `(pointer-row ,start ,count))
(defemit "std::slice::from_raw_parts_mut" () (start count) `(pointer-row ,start ,count t))

(defemit "slice::get_unchecked" ((by "I")) (row at)
  (if (int-type-p by) `(vref ,row ,at) `(unwrap ,(part-by-range-form row at by))))
(defemit "slice::get_unchecked_mut" ((of "T") (by "I")) (row at)
  (cond ((not (int-type-p by)) `(unwrap ,(part-by-range-form row at by)))
        ((container-type-p of) `(vref ,row ,at))
        (t `(let ((row ,row) (at ,at)) (locative (vref row at))))))

(defcounted ("as_ptr" "into_raw") () (rc) (counted-pointer-form rc))

(defemit ("std::cell::Cell::as_ptr" "std::cell::RefCell::as_ptr" "std::cell::UnsafeCell::get") () (cell)
  `(let ((cell ,cell)) (place-pointer (ref-cell-value cell) cell 'ref-cell-value)))

;;; What a Box holds is the Box: so the pointer that it is given up for is to
;;; that, and is made a Box again by looking behind it.
(defemit "std::boxed::Box::into_raw" ((held "T")) (value)
  (cond ((text-or-slice-p held) `(slice-pointer ,value))
        ((container-type-p held) `(object-pointer ,value))
        (t `(kept-pointer ,value))))
(defemit "std::boxed::Box::from_raw" ((held "T")) (pointer) (pointed-form pointer held))

;;; ------------------------------------------------------------------
;;; std::mem: what is not dropped, and what is not there yet

(defemit ("std::mem::ManuallyDrop::new" "std::mem::ManuallyDrop::into_inner") () (value) value)
;;; (and a Pin, likewise, is the pointer that it is made of)
(defemit ("std::pin::Pin::new" "std::pin::Pin::new_unchecked" "std::pin::Pin::into_inner"
          "std::pin::Pin::into_inner_unchecked" "std::boxed::Box::into_pin")
    () (pointer)
  pointer)
;;; (as a Context is the Waker that is in it: rt-futures.lisp)
(defemit ("std::task::Context::from_waker" "std::task::Context::waker") () (waker) waker)
(defemit "std::mem::ManuallyDrop::take" ((of "T")) (kept)
  (if (container-type-p of) `(moved-out ,kept) `(loc-value ,kept)))
(defemit "std::mem::ManuallyDrop::drop" ((of "T")) (kept)
  (cond ((not (needs-drop-p of)) `(progn ,kept nil))
        ((container-type-p of) (drop-form kept of))
        (t (drop-form `(loc-value ,kept) of))))

(defun zeroed-form (ty)
  "A form of the value of the type TY whose every byte is nought, and T; or NIL
and NIL, where that is no value of it, or none that is known here."
  (let ((ty (prune ty)))
    (flet ((all (types make)
             (let ((forms (loop for ty in types
                                collect (multiple-value-bind (form known) (zeroed-form ty)
                                          (unless known (return-from zeroed-form (values nil nil)))
                                          form))))
               (values (funcall make forms) t))))
      (cond ((or (integral-type-p ty) (float-type-p ty) (member ty '(:bool :char :unit)))
             (values (default-form ty) t))
            (t (case (type-head ty)
                 (:ptr (values '(null-pointer) t))
                 (:array (all (list (second ty))
                              (lambda (forms) `(array-repeat ,(first forms) ,(third ty)))))
                 (:tuple (all (cdr ty) (lambda (forms) `(vector ,@forms))))
                 ;; (None is nought where what there may be is a pointer)
                 (:option (if (or (member (type-head (prune (second ty))) '(:ref :box :fn))
                                  (rc-inner (prune (second ty)))
                                  (non-null-type-p (second ty)))
                              (values :none t)
                              (values nil nil)))
                 (:std (if (or (kept-inner ty) (place-inner ty))
                           (zeroed-form (third ty))
                           (values nil nil)))
                 (:adt (let ((adt (adt-of ty)))
                         (if (and adt (eq (adt-kind adt) :struct))
                             (all (mapcar #'field-type (adt-fields adt))
                                  (lambda (forms) `(,(adt-ctor adt) ,@forms)))
                             (values nil nil))))
                 (t (values nil nil))))))))

(defun uninit-form (ty)
  "A form of what a `MaybeUninit<TY>` has before it has a value: one of the
right shape where the parts of it may be given theirs one at a time, and
:UNINIT for each that has none. (A number has some value: nought will do.)"
  (let ((ty (prune ty)))
    (multiple-value-bind (form known) (zeroed-form ty)
      (cond (known form)
            (t (case (type-head ty)
                 (:array `(array-repeat ,(uninit-form (second ty)) ,(third ty)))
                 (:tuple `(vector ,@(mapcar #'uninit-form (cdr ty))))
                 (:std (if (or (kept-inner ty) (place-inner ty)) (uninit-form (third ty)) :uninit))
                 (t :uninit)))))))

(defun initialized-form (form ty)
  "FORM, of what a `MaybeUninit<TY>` has, where that has to be a value by now."
  (if (eq (uninit-form ty) :uninit) `(initialized ,form ,(type-string ty)) form))

(defemit "std::mem::MaybeUninit::new" () (value) value)
(defemit "std::mem::MaybeUninit::uninit" ((of "T")) () (uninit-form of))
(defemit "std::mem::MaybeUninit::zeroed" ((of "T")) () (uninit-form of))
(defemit "std::mem::zeroed" ((of "T")) ()
  (multiple-value-bind (form known) (zeroed-form of)
    (if known form `(no-zeroed-value ,(type-string of)))))
(defemit "std::mem::MaybeUninit::write" ((of "T")) (place value)
  (if (container-type-p of)
      `(setf (loc-value ,place) ,value)
      (let ((at (gensym "AT"))) `(let ((,at ,place)) (setf (loc-value ,at) ,value) ,at))))
(defemit "std::mem::MaybeUninit::as_ptr" ((of "T")) (value)
  (reference-pointer-form value (list :ref nil of)))
(defemit "std::mem::MaybeUninit::as_mut_ptr" () (place) `(loc-pointer ,place))
(defemit ("std::mem::MaybeUninit::assume_init" "std::mem::MaybeUninit::assume_init_ref") ((of "T"))
    (value)
  (initialized-form value of))
(defemit "std::mem::MaybeUninit::assume_init_read" ((of "T")) (value)
  `(moved-out ,(initialized-form value of)))
(defemit "std::mem::MaybeUninit::assume_init_mut" ((of "T")) (place)
  (if (container-type-p of) (initialized-form `(loc-value ,place) of) place))
(defemit "std::mem::MaybeUninit::assume_init_drop" ((of "T")) (place)
  (if (needs-drop-p of) (drop-form (initialized-form `(loc-value ,place) of) of) `(progn ,place nil)))

;;; `transmute`. (That the two types are one size, the checker sees to.)

(defun transmuted-form (value from to)
  (or (recast-form value from to)
      ;; (said when it is come to: it may be what a generic function does
      ;; for other types than these)
      `(progn ,value (no-such-view ,(type-string from) ,(type-string to)))))

(defemit "std::mem::transmute" ((from "Src") (to "Dst")) (value) (transmuted-form value from to))
(defemit "std::mem::transmute_copy" ((from "Src") (to "Dst")) (value)
  (let ((copy (pointer-take-form (reference-pointer-form value (list :ref nil from)) from))
        (raw-from (raw-type from)) (raw-to (raw-type to)))
    ;; (the first bytes of it, where there are more)
    (if (and raw-from raw-to (< (first (type-layout to)) (first (type-layout from))))
        `(raw-decode (ldb (byte ,(* 8 (first (type-layout to))) 0) (raw-encode ,copy ',raw-from))
                     ',raw-to)
        (transmuted-form copy from to))))
