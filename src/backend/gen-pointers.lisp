;;;; gen-pointers.lisp -- raw pointers: how each is made, and what a cast makes of one
;;;;
;;;; `&x as *const T`, and a reference wherever a raw pointer is asked for, is
;;;; a pointer to the place `x`: which place that is, the checker's note
;;;; (:pointer FROM TO HOW) and the expression say, and from a reference that is
;;;; only a value here, much less. What a pointer is when the program runs is
;;;; in src/runtime/rt-pointers.lisp, and why in docs/adr/0037.

(in-package :clrust.compiler)

(defvar *frame* nil
  "The variable that tells the variables of one call of the function being
written from those of another, once a pointer has been made to one: a symbol.")

(defun frame ()
  (or *frame* (setf *frame* (gensym "FRAME"))))

(defun in-frame (forms)
  "FORMS, the body of a function, with the variable FRAME bound around them if
they ask for it."
  (if *frame*
      `((let ((,*frame* (list nil))) ,@forms))
      forms))

(defun pointee-size (ty)
  "How many bytes on the next T is from one, for a pointer to the type TY: as
rustc has it, where that is worked out here (TYPE-LAYOUT), and else eight,
which nobody can tell from what it would be."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:slice (pointee-size (second ty)))
      (t (if (eq ty :str) 1 (or (first (type-layout ty)) 8))))))

(defun told-apart-p (ty)
  "Are two values of the type TY, which is no container, two objects where
they are in two places? So are those of an enum that has fields."
  (let ((ty (prune ty)))
    (case (type-head ty)
      ((:option :result) t)
      (:adt t)
      (t nil))))

(defun text-or-slice-p (ty)
  (let ((ty (prune ty)))
    (or (eq ty :str) (eq (type-head ty) :slice))))

(defun reference-pointer-form (form ty)
  "The pointer that FORM, of a reference of the type TY, is cast to: to what
the reference is to, as far as the reference says where that is."
  (destructuring-bind (mut to) (rest (prune ty))
    (cond ((text-or-slice-p to) `(slice-pointer ,form))
          ((eq (type-head (prune to)) :array) `(array-pointer-to ,form))
          ((container-type-p to) `(object-pointer ,form))
          (mut `(loc-pointer ,form))
          (t `(value-pointer ,form ,(told-apart-p to))))))

(defun pointer-to-form (place expr)
  "The pointer to PLACE, a SETF-able form that GEN-PLACE made of the place
expression EXPR, with whatever is worked out in it already in variables."
  (cond ((symbolp place)
         (let ((gvar (and (eq (car expr) :path) (info expr :gvar))))
           (if gvar
               `(place-pointer ,place ',place :static)
               `(place-pointer ,place ,(frame) ',place))))
        (t (case (first place)
             (the (pointer-to-form (third place) expr))
             (pointed (pointer-to-form (second place) expr))
             ((pointer-ref pointer-ref-to-change) (second place)) ; `&*p` is `p`
             (loc-value `(loc-pointer ,(second place)))
             (vref `(element-pointer ,(second place) ,(third place)))
             (guard-value `(place-pointer ,place (cell-guard-cell ,(second place)) 'ref-cell-value))
             (svref `(place-pointer ,place ,(second place) ,(third place)))
             (t `(place-pointer ,place ,(second place)
                                ,(if (cddr place)
                                     `(list ',(first place) ,@(cddr place))
                                     `',(first place))))))))

(defun place-pointer-form (expr)
  "A pointer to the place that the expression EXPR names."
  (let ((ty (prune (ty-of expr))))
    (cond ((text-or-slice-p ty) `(slice-pointer ,(gen-to-change expr)))
          ;; (what stays the object that it is needs no more said of it)
          ((and (eq (car expr) :path) (info expr :var) (not (var-mut (info expr :var)))
                (container-type-p ty))
           `(object-pointer ,(gen expr)))
          (t (multiple-value-bind (bindings place) (gen-place expr :for-good)
               (with-bindings bindings (pointer-to-form place expr)))))))

(defun pointer-coercion (node)
  "(FROM TO HOW), where NODE is a reference that is to be a raw pointer: TO,
from the reference FROM, after what HOW says has been made of that."
  (let ((coerce (info node :coerce)))
    (and (consp coerce) (eq (first coerce) :pointer) (rest coerce))))

(defun pointer-form (node)
  "The form of NODE, of which POINTER-COERCION says that it is to be a pointer."
  (destructuring-bind (from to how) (pointer-coercion node)
    (declare (ignore to))
    (cond ((and (eq (car node) :ref) (atom how))
           (let ((operand (third node)))
             (if (place-expr-p operand)
                 (let ((*to-change* (second node))) (place-pointer-form operand))
                 (let ((ty (ty-of operand)))
                   (cond ((text-or-slice-p ty) `(slice-pointer ,(gen operand)))
                         ((container-type-p ty) `(object-pointer ,(gen operand)))
                         (t `(kept-pointer ,(gen-value operand))))))))
          (t (let ((lent (ty-of node)))
               (reference-pointer-form (converted-form (gen-plain node) how lent)
                                       (if (atom how) lent from)))))))

(defun pointed-form (pointer ty &optional to-change)
  "The place that the form POINTER, of a pointer to the type TY, is to; TO-CHANGE
where what is there is about to be changed."
  `(pointed (,(if (and to-change (container-type-p ty)) 'pointer-ref-to-change 'pointer-ref) ,pointer)
            ,(cl-type (if (container-type-p ty) (list :ref to-change ty) ty)) ,(type-string ty)))

(defun pointer-reference-form (pointer ty mut)
  "`&*p`, or `&mut *p` where MUT, of the form POINTER, of a pointer to the type
TY: a reference as references are here."
  (if (and mut (not (container-type-p ty)))
      `(pointer-loc ,pointer)
      (pointed-form pointer ty mut)))

;;; ------------------------------------------------------------------
;;; Casts

(defun raw-parts (types readers make in-order)
  "RAW-TYPE of what has parts of TYPES, which READERS get at, and the function
MAKE makes: each in its place, which is where rustc has it if they are
IN-ORDER, and else where it could have it. NIL where a part is more than bytes."
  (let ((raw (mapcar #'raw-type types))
        (layouts (mapcar #'type-layout types)))
    (when (and (every #'identity raw) (every #'identity layouts))
      (let* ((end 0)
             (order (loop for i from 0 below (length types) collect i))
             (offsets (make-array (length types))))
        (dolist (i (if in-order
                       order
                       (stable-sort order #'> :key (lambda (i) (second (nth i layouts))))))
          (setf end (round-up end (second (nth i layouts)))
                (svref offsets i) end)
          (incf end (first (nth i layouts))))
        (list* :record (first (struct-layout layouts in-order)) make
               (loop for part in raw
                     for reader in readers
                     for i from 0
                     collect (list (svref offsets i) reader part)))))))

(defun raw-type (ty)
  "The type TY as the runtime has it, where a value of it is so many bytes and
nothing else (RAW-SIZE), :UNIT where it is `()`; or NIL."
  (let ((ty (prune ty)))
    (cond ((integral-type-p ty) (final-int ty))
          ((float-type-p ty) (final-float ty))
          ((member ty '(:bool :char :unit)) ty)
          ((atom ty) nil)
          (t (case (type-head ty)
               (:array (let ((held (and (integerp (third ty)) (raw-type (second ty)))))
                         (and held (not (eq held :unit)) (list :array held (third ty)))))
               (:tuple (raw-parts (cdr ty) (loop for nil in (cdr ty) for i from 0 collect i)
                                  'vector nil))
               (:std (and (or (kept-inner ty) (place-inner ty)) (raw-type (third ty))))
               (:adt (if (number-struct-p ty) (raw-type (number-kept ty)) (raw-adt ty))))))))

(defun raw-adt (ty)
  "RAW-TYPE of a struct, or of an enum that is no more than a number."
  (let* ((adt (adt-of ty)) (layout (and adt (adt-layout ty))))
    (cond ((null layout) nil)
          ((eq (adt-kind adt) :struct)
           (raw-parts (mapcar #'field-type (adt-fields adt)) (mapcar #'field-accessor (adt-fields adt))
                      (adt-ctor adt) (member "C" (adt-repr adt) :test #'string=)))
          ((and (unit-only-p adt) (plusp (first layout)))
           (let ((signed (cl:some #'minusp (mapcar #'variant-disc (adt-variants adt)))))
             (list* :variants (nth (position (first layout) '(1 2 4 8))
                                   (if signed '(:i8 :i16 :i32 :i64) '(:u8 :u16 :u32 :u64)))
                    (loop for variant in (adt-variants adt)
                          collect (cons (variant-keyword variant) (variant-disc variant)))))))))

(defun held-type (ty)
  "TY without the ManuallyDrops, MaybeUninits and Pins in it, and the structs that
are the number in them, each of which is what it holds here."
  (let ((ty (resolve ty)))
    (labels ((walk (ty)
               (cond ((atom ty) ty)
                     ((and (eq (car ty) :std) (or (kept-inner ty) (place-inner ty) (pin-inner ty)))
                      (walk (third ty)))
                     ((number-struct-p ty) (number-kept ty))
                     ((member (car ty) '(:adt :std :fn :dyn :iter)) ty)
                     (t (cons (car ty) (mapcar #'walk (cdr ty)))))))
      (walk ty))))

(defun held-parts (ty)
  "What a value of the type TY is made of, side by side => (values parts make):
each part a function from a form of the value to one of the part, and its type;
and MAKE a function from forms of them to one of the whole. NIL and NIL of
what is one thing."
  (flet ((in-row (types)
           (values (loop for type in types
                         for i from 0
                         collect (let ((i i)) (cons (lambda (form) `(svref ,form ,i)) type)))
                   (lambda (forms) `(vector ,@forms)))))
    (case (type-head ty)
      (:tuple (in-row (cdr ty)))
      (:array (if (and (integerp (third ty)) (<= 1 (third ty) 16))
                  (in-row (make-list (third ty) :initial-element (second ty)))
                  (values nil nil)))
      (:adt (let ((adt (adt-of ty)))
              (if (and adt (eq (adt-kind adt) :struct) (adt-fields adt) (not (adt-view adt)))
                  (values (loop for field in (adt-fields adt)
                                collect (let ((reader (field-accessor field)))
                                          (cons (lambda (form) `(,reader ,form)) (field-type field))))
                          (lambda (forms) `(,(adt-ctor adt) ,@forms)))
                  (values nil nil))))
      (t (values nil nil)))))

(defun no-size-form (ty)
  "A form of the one value of the type TY, which takes no room, and T; or NIL
and NIL of a type that takes some."
  (let ((ty (prune ty)))
    (cond ((not (eql (first (type-layout ty)) 0)) (values nil nil))
          ((eq ty :unit) (values nil t))
          ((has-default-p ty) (values (default-form ty) t))
          (t (values nil nil)))))

(defun recast-form (form from to)
  "A form that makes a value of the type TO of what FORM computes, one of the
type FROM, as `mem::transmute` does; or NIL. That is one that holds the same, by
other names, or is as many bytes of numbers. FORM, where the two are one here."
  (let ((from (held-type from)) (to (held-type to)))
    (flet ((some-room (parts)
             (remove-if (lambda (part) (nth-value 1 (no-size-form (cdr part)))) parts))
           (pointer-p (ty) (member (type-head ty) '(:ref :ptr))))
      (cond ((equal from to) form)
            ((and (eq (type-head from) :fn) (eq (type-head to) :fn)) form)
            ((and (pointer-p from) (pointer-p to))
             (let ((pointer (pointer-cast-form (if (eq (car from) :ref)
                                                   (reference-pointer-form form from)
                                                   form)
                                               (third from) (third to))))
               (if (eq (car to) :ref)
                   (pointer-reference-form pointer (third to) (second to))
                   pointer)))
            ((and (eq (type-head from) :ptr) (eq to :usize)) (pointer-address-form form (third from)))
            ((and (eq from :usize) (eq (type-head to) :ptr)) `(bare-pointer ,form))
            ((and (eq (type-head from) :ptr) (eq (type-head to) :fn))
             `(pointed (pointer-ref ,form) function ,(type-string to)))
            ((and (eq (type-head from) :fn) (eq (type-head to) :ptr)) `(object-pointer ,form))
            ((and (eq (type-head from) :box) (eq (type-head to) :box))
             (recast-form form (second from) (second to)))
            ((and (eq (type-head from) :slice) (eq (type-head to) :slice))
             (let* ((item (gensym "ITEM")) (made (recast-form item (second from) (second to))))
               (if (eq made item)
                   form
                   (and made `(map 'simple-vector (lambda (,item) ,made) ,form)))))
            ((let ((raw-from (raw-type from)) (raw-to (raw-type to)))
               (and raw-from raw-to
                    (eql (first (type-layout from)) (first (type-layout to)))
                    `(raw-decode (raw-encode ,form ',raw-from) ',raw-to))))
            (t (multiple-value-bind (from-parts) (held-parts from)
                 (multiple-value-bind (to-parts make) (held-parts to)
                   (let ((held (some-room from-parts)) (wanted (some-room to-parts)))
                     (flet ((made (value-forms)
                              (funcall make (loop for part in to-parts
                                                  collect (multiple-value-bind (value known)
                                                              (no-size-form (cdr part))
                                                            (if known value (pop value-forms)))))))
                       (or
                        ;; one that is all there is in the other
                        (and (= (length wanted) 1)
                             (let ((inner (recast-form form from (cdr (first wanted)))))
                               (and inner (made (list inner)))))
                        (and (= (length held) 1)
                             (recast-form (funcall (car (first held)) form) (cdr (first held)) to))
                        ;; or part for part
                        (and held (= (length held) (length wanted))
                             (let* ((whole (gensym "WHOLE"))
                                    (parts (loop for (reader . type) in held
                                                 for (nil . other) in wanted
                                                 collect (recast-form (funcall reader whole)
                                                                      type other))))
                               (and (every #'identity parts)
                                    `(let ((,whole ,form)) ,(made parts)))))))))))))))

(defun pointer-cast-form (form from to)
  "The form FORM, of a pointer to the type FROM, as one to the type TO."
  (let ((from (held-type from)) (to (held-type to)))
    (cond ((equal from to) form)
          ;; an array is a row of what is in it
          ((and (eq (type-head from) :array)
                (or (equal (second from) to)
                    (and (eq (type-head to) :array) (equal (second from) (second to)))
                    (and (raw-type to) (raw-type (second from)))))
           (pointer-cast-form `(array-start ,form) (second from) to))
          ;; and where one of those is, an array of them begins
          ((and (eq (type-head to) :array) (integerp (third to)) (equal (second to) from))
           (let ((pointer (gensym "POINTER")))
             `(let ((,pointer ,form))
                (or (array-at ,pointer ,(third to)) ,(seen-as-form pointer from to)))))
          ;; `*const [T] as *const T`: to the first
          ((and (eq (type-head from) :slice) (not (behind-length-p to)))
           (pointer-cast-form `(row-start (slice-pointer-row ,form)) (second from) to))
          ((and (eq from :str) (not (behind-length-p to)))
           (pointer-cast-form `(text-start (slice-pointer-row ,form)) :u8 to))
          ;; `*const [i8] as *const [u8]`: as many, each seen as the other
          ((and (eq (type-head from) :slice) (eq (type-head to) :slice)
                (raw-type (second from)) (raw-type (second to))
                (not (equal (raw-type (second from)) (raw-type (second to)))))
           `(slice-seen-as ,form ',(raw-type (second from)) ',(raw-type (second to))))
          (t (seen-as-form form from to)))))

(defun seen-as-form (form from to)
  "POINTER-CAST-FORM, of two types neither of which is a row of the other: what
is there is seen as something else. The types are as HELD-TYPE has them."
  (let ((raw-from (raw-type from)) (raw-to (raw-type to)))
    (cond ((and raw-from raw-to)
           (flet ((said (raw) (if (eq raw :unit) nil raw)))
             `(numbers-seen-as ,form ',(said raw-from) ',(said raw-to))))
          ((or (eq from :unit) (eq to :unit)) form)
          ;; a struct seen as another that holds the same
          (t (let* ((there (gensym "THERE")) (reader (recast-form there from to)))
               ;; (two rows look alike, whatever is in them: so it is said of one that
               ;; it is not the other, where a struct is known by its type)
               (when (and (null reader) (eq (type-head from) (type-head to))
                          (member (type-head from) '(:vec :slice :array :tuple :option :result :std :box)))
                 (setf reader `(progn ,there (no-such-view ,(type-string from) ,(type-string to)))))
               (cond ((or (null reader) (eq reader there))
                      ;; What it is to is what it is. It may be cast back, and if it is
                      ;; looked behind before that, what is there is no TO: see POINTED.
                      form)
                     (t (let ((writer (and (not (behind-length-p to)) (recast-form there to from))))
                          `(pointer-seen-as ,form ,(type-string from) ,(type-string to)
                                            (lambda (,there) ,reader)
                                            ,(and writer `(lambda (,there) ,writer))
                                            ;; (text and slices are not replaced in what they are in)
                                            ,(and (behind-length-p to) t))))))))))

(defun behind-length-p (ty)
  "Is TY text or a slice, or a struct that ends in one?"
  (and (unsized-end ty) t))

(defun pointer-address-form (form of)
  `(pointer-address ,form ,(pointee-size of)))

;;; ------------------------------------------------------------------
;;; `{:p}`

(defun counted-pointer-form (rc)
  "A pointer to what the Rc, or the Arc, of the form RC holds."
  `(let ((cell ,rc)) (place-pointer (rc-cell-value cell) cell 'rc-cell-value)))

(defun pointer-shown-form (form ty &optional expr)
  "What `{:p}` writes of FORM, a pointer of the type TY: a raw one, a
reference, a Box or an Rc, or a Pin of one. EXPR is the expression that it is,
if it is one. (Of a reference to a number, whose place cannot be told, it is
some place.)"
  (let* ((ty (loop for pointer = (prune ty) then (prune (third pointer))
                   while (std-kind-p pointer 'pin) ; (which is the pointer itself)
                   finally (return pointer)))
         (to (case (type-head ty) ((:ref :ptr) (third ty)) (:fn :unit) (t (car (last ty)))))
         (pointer
           (case (type-head ty)
             (:ptr form)
             (:fn `(object-pointer ,form))
             (:std (case (second ty)
                     (atomic-ptr `(atomic-value ,form))
                     (t (counted-pointer-form form))))
             (:adt `(,(field-accessor (first (adt-fields (adt-of ty)))) ,form)) ; a NonNull
             (:ref (if (and expr (eq (car expr) :ref) (place-expr-p (third expr)))
                       (place-pointer-form (third expr))
                       (let ((pointer (reference-pointer-form form ty)))
                         (if (and (eq (car pointer) 'value-pointer) (not (third pointer)))
                             `(kept-pointer ,form)
                             pointer))))
             (:box (cond ((text-or-slice-p to) `(slice-pointer ,form))
                         ((container-type-p to) `(object-pointer ,form))
                         (t `(kept-pointer ,form))))
             (t (counted-pointer-form form)))))
    `(pointer-string ,pointer ,(pointee-size to))))
