;;;; rt-pointers.lisp -- raw pointers: `*const T`, `*mut T` and `NonNull<T>`
;;;;
;;;; A pointer says which place it is to, and is no address (docs/adr/0037):
;;;; Lisp moves its objects about, and what a place holds is a Lisp value and
;;;; not bytes. So a pointer is a small object of one of these kinds:
;;;;
;;;;   * OBJECT-POINTER, to a value that is changed in place wherever it is, a
;;;;     struct or a String: what a `&mut` to one is, the object itself;
;;;;   * ROW-POINTER, to one of the values that stand in a row: the row that
;;;;     they are kept in and which of them it is. It can be stepped along;
;;;;   * ARRAY-POINTER, to an array that is so many of the values in a row: a
;;;;     ROW-POINTER to the first, and how many. It is stepped along by arrays;
;;;;   * PLACE-POINTER, to a variable, a field or whatever else holds a number,
;;;;     an enum or another value that is replaced and not changed: how the
;;;;     place is read and written, and what it is a part of;
;;;;   * SLICE-POINTER, to several that stand in a row, or to a str: how many
;;;;     they are is part of the pointer;
;;;;   * VALUE-POINTER, made from a `&` to such a value. That is the value
;;;;     itself here, and where it is can only be told where it is an object;
;;;;   * SEEN-POINTER and BYTE-POINTER, to what another pointer is to, seen as
;;;;     something of another type;
;;;;   * BARE-POINTER, a number that was made a pointer, and is to nothing. Null
;;;;     is that of nought.
;;;;
;;;; Every use is checked: what would be undefined in Rust is a panic here that
;;;; says what is wrong, or finds a value that was there before.

(in-package :clrust.runtime)

(defstruct (object-pointer (:include pointer) (:constructor object-pointer (object)) (:copier nil))
  (object nil :read-only t))

(defstruct (row-pointer (:include pointer) (:constructor make-row-pointer (row at)) (:copier nil))
  (row #() :type (simple-array * (*)) :read-only t) ; (what a Vec keeps its items in now)
  (at 0 :type fixnum :read-only t))

(defstruct (array-pointer (:include pointer) (:constructor make-array-pointer (start count))
                          (:copier nil))
  (start nil :type row-pointer :read-only t) ; to the first of the things that are in the array
  (count 0 :type fixnum :read-only t))  ; and how many those are

(defstruct (place-pointer (:include pointer)
                          (:constructor make-place-pointer (getter setter base key)) (:copier nil))
  (getter nil :type function :read-only t)
  (setter nil :type function :read-only t)
  (base nil :read-only t)               ; what the place is a part of, and which part: two
  (key nil :read-only t))               ; places are one where both are

(defstruct (slice-pointer (:include pointer) (:constructor slice-pointer (row)) (:copier nil))
  (row #() :type vector :read-only t))  ; the slice or the str that a `&` to it is

(defstruct (value-pointer (:include pointer) (:constructor value-pointer (value told)) (:copier nil))
  (value nil :read-only t)
  (told nil :read-only t))              ; true of an enum with fields: no two have one object

(defstruct (seen-pointer (:include pointer)
                         (:constructor make-seen-pointer (through was reader writer shared))
                         (:copier nil))
  (through nil :type pointer :read-only t) ; the pointer that this is a cast of
  (was nil :read-only t)                ; and the type that it is to, as POINTER-SEEN-AS is told it
  (reader nil :type function :read-only t) ; what it is to => what that is seen as
  (writer nil :type (or null function) :read-only t) ; and back, where it can be written so
  (shared nil :read-only t))            ; is a change in what READER gives one in what was there?

(defstruct (byte-pointer (:include pointer)
                         (:constructor make-byte-pointer (origin held at seen)) (:copier nil))
  (origin nil :type pointer :read-only t) ; to numbers of the type HELD
  (held nil :read-only t)               ; (each type as RAW-SIZE has it)
  (at 0 :type fixnum :read-only t)      ; how many bytes on from ORIGIN
  (seen nil :read-only t))              ; as what it is seen: NIL as `()`, which says nothing

(defstruct (bare-pointer (:include pointer) (:constructor bare-pointer (address)) (:copier nil))
  (address 0 :type unsigned-byte :read-only t))

(declaim (sb-ext:freeze-type object-pointer row-pointer array-pointer place-pointer slice-pointer
                             value-pointer seen-pointer byte-pointer bare-pointer))

(sb-ext:define-load-time-global **null** (bare-pointer 0))
(defmethod make-load-form ((pointer bare-pointer) &optional environment)
  (declare (ignore environment))
  `(bare-pointer ,(bare-pointer-address pointer)))

(declaim (inline null-pointer pointer-null-p))
(defun null-pointer () **null**)
(defun pointer-null-p (pointer)
  (and (bare-pointer-p pointer) (zerop (bare-pointer-address pointer))))

;;; ------------------------------------------------------------------
;;; To make one

(defmacro place-pointer (place base key)
  "A pointer to PLACE, a form that SETF takes: the part KEY of BASE."
  (let ((value (gensym "V")))
    `(make-place-pointer (lambda () ,place) (lambda (,value) (setf ,place ,value)) ,base ,key)))

(defun loc-pointer (loc)
  "A pointer to what the `&mut` LOC refers to: it is where LOC says, and one
such pointer is another where they are of the same `&mut`."
  (make-place-pointer (loc-getter loc) (loc-setter loc) loc nil))

(defun kept-pointer (value)
  "A pointer to VALUE, which is in no place yet: one is made for it."
  (make-place-pointer (lambda () value) (lambda (new) (setf value new)) (list nil) nil))

(defun row-start (row)
  "A pointer to the first item of ROW, or to where that would be: `as_ptr`."
  (sb-kernel:with-array-data ((data row) (from 0) (to nil))
    (declare (ignore to))
    (make-row-pointer data from)))

(defun element-pointer (row index)
  "A pointer to the item INDEX of ROW, which has to have one: `&row[index]`."
  (vref row index)
  (sb-kernel:with-array-data ((data row) (from index) (to nil))
    (declare (ignore to))
    (make-row-pointer data from)))

(defun array-pointer-to (array)
  "The pointer that a reference to ARRAY is cast to. One that is a part of a
row (see ARRAY-PART) is where it is in that, and no object that is its own place."
  (sb-kernel:with-array-data ((data array) (from 0) (to nil))
    (declare (ignore to))
    (if (and (zerop from) (= (length data) (length array)))
        (object-pointer data)
        (make-array-pointer (make-row-pointer data from) (length array)))))

(defun array-at (pointer count)
  "POINTER, to an element of a row, as one to an array of COUNT of them that
begins there; or NIL, where it is to no element of a row."
  (and (row-pointer-p pointer)
       (simple-vector-p (row-pointer-row pointer))
       (make-array-pointer pointer count)))

(defun array-start (pointer)
  "POINTER, to an array, as one to the first thing that is in it."
  (if (array-pointer-p pointer)
      (array-pointer-start pointer)
      (row-start (pointer-ref-slowly pointer))))

(defun array-there (pointer)
  "The array that the ARRAY-POINTER POINTER is to, or NIL where its row ends before it does."
  (let* ((start (array-pointer-start pointer)) (at (row-pointer-at start))
         (row (row-pointer-row start)) (count (array-pointer-count pointer)))
    (and (<= 0 at (+ at count) (length row))
         (array-part row at count))))

(defvar *text-rows* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "What `as_ptr` gave of a text => its bytes. A text is no bytes here, and
these are made of it: the same ones each time that it is asked, while the text
is the same.")

(defvar *rows-of-texts* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A row that `as_ptr` made of a text => :WHOLE if that is a String, and :PART
if it may have been cut from another text, which nothing here knows of: a part
of a str is a copy of it.")

(defun text-start (text)
  "A pointer to the first byte of TEXT: `str::as_ptr`. The bytes are there to
be read; TEXT does not change with them."
  (let* ((bytes (str-bytes text)) (known (gethash text *text-rows*)))
    (unless (and known (equalp known bytes))
      (setf known bytes
            (gethash text *text-rows*) bytes
            (gethash bytes *rows-of-texts*) (if (simple-string-p text) :part :whole)))
    (row-start known)))

(defun text-place-unknown ()
  (panic (format nil "clrust cannot tell where a text's bytes are among those of another: a part of ~
                      a str is a copy of it here, and so is what `as_bytes` gives")))

(defun apart-p (row other)
  "Are ROW and OTHER, two rows, in two places for certain? Not if one of them
was made of a text, unless both were of whole Strings."
  (let ((text (gethash row *rows-of-texts*)) (other-text (gethash other *rows-of-texts*)))
    (or (and (null text) (null other-text))
        (and (eq text :whole) (eq other-text :whole)))))

;;; ------------------------------------------------------------------
;;; To look behind one

(defun seen-fault ()
  (panic "what a pointer is to is seen as another type here, and cannot be changed through it"))

(defun pointer-fault (pointer &optional (doing "read"))
  "The panic of a POINTER that is to nothing which can be read, or written."
  (typecase pointer
    (bare-pointer
     (panic (if (pointer-null-p pointer)
                (format nil "null pointer dereference: a null pointer cannot be ~A" doing)
                (format nil "a pointer that was made of the number ~D is to nothing: it cannot be ~A"
                        (bare-pointer-address pointer) doing))))
    (row-pointer
     (panic (format nil "pointer out of bounds: it is to place ~D of a row that has ~D, and cannot be ~A"
                    (row-pointer-at pointer) (length (row-pointer-row pointer)) doing)))
    ;; (the first place of it that the row has not)
    (array-pointer
     (let* ((start (array-pointer-start pointer)) (at (row-pointer-at start)))
       (pointer-fault (make-row-pointer (row-pointer-row start)
                                        (if (minusp at) at (max at (length (row-pointer-row start)))))
                      doing)))
    ((or seen-pointer byte-pointer) (seen-fault))
    (value-pointer
     (panic "a pointer that was made from a `&` cannot be written through"))
    (t (panic (format nil "a pointer cannot be ~A" doing)))))

(defun pointer-ref-slowly (pointer)
  (etypecase pointer
    (object-pointer (object-pointer-object pointer))
    (row-pointer
     (let ((row (row-pointer-row pointer)) (at (row-pointer-at pointer)))
       (if (< -1 at (length row)) (aref row at) (pointer-fault pointer))))
    (array-pointer (or (array-there pointer) (pointer-fault pointer)))
    (place-pointer (funcall (place-pointer-getter pointer)))
    (slice-pointer (slice-pointer-row pointer))
    (value-pointer (value-pointer-value pointer))
    (seen-pointer (funcall (seen-pointer-reader pointer) (pointer-ref-slowly (seen-pointer-through pointer))))
    (byte-pointer
     (let ((seen (byte-pointer-seen pointer)))
       (if seen
           (raw-decode (bytes-read pointer (raw-size seen)) seen)
           (panic "a pointer to `()` says nothing of what is there"))))
    (bare-pointer (pointer-fault pointer))))

(declaim (inline pointer-ref))
(defun pointer-ref (pointer)
  "What the place holds that POINTER is to."
  (cond ((object-pointer-p pointer) (object-pointer-object pointer))
        ((and (row-pointer-p pointer) (simple-vector-p (row-pointer-row pointer))
              (< -1 (row-pointer-at pointer) (length (the simple-vector (row-pointer-row pointer)))))
         (svref (row-pointer-row pointer) (row-pointer-at pointer)))
        (t (pointer-ref-slowly pointer))))

(defmethod print-object ((pointer pointer) stream)
  (print-unreadable-object (pointer stream)
    (if (pointer-null-p pointer)
        (write-string "null pointer" stream)
        (format stream "pointer to ~:[~;nothing: ~]~S" (bare-pointer-p pointer)
                (handler-case (if (bare-pointer-p pointer)
                                  (bare-pointer-address pointer)
                                  (pointer-ref pointer))
                  (error () '?))))))

(defun (setf pointer-ref) (value pointer)
  "Put VALUE in the place that POINTER is to: a value that is replaced, and
not changed in place (POINTER-PUT is for any)."
  (etypecase pointer
    (row-pointer
     (let ((row (row-pointer-row pointer)) (at (row-pointer-at pointer)))
       (if (< -1 at (length row)) (setf (aref row at) value) (pointer-fault pointer "written"))))
    (array-pointer (assign-into (or (array-there pointer) (pointer-fault pointer "written")) value))
    (place-pointer (funcall (place-pointer-setter pointer) value))
    (seen-pointer
     (let ((writer (seen-pointer-writer pointer)))
       (unless writer (pointer-fault pointer "written"))
       (pointer-put (seen-pointer-through pointer)
                    (funcall writer value))))
    (byte-pointer
     (let ((seen (byte-pointer-seen pointer)))
       (unless seen (panic "a pointer to `()` says nothing of what is there"))
       (bytes-write pointer (raw-size seen) (raw-encode value seen))))
    (object-pointer (assign-into (object-pointer-object pointer) value))
    (slice-pointer (assign-into (slice-pointer-row pointer) value))
    ((or value-pointer bare-pointer) (pointer-fault pointer "written")))
  value)

(defun changed-in-place-p (there value)
  "Is THERE, what a place holds, an object that VALUE can be written over, so
that whoever has a reference to it sees that?"
  (typecase there
    (string (stringp value))
    ((or loc iter stream function pointer) nil)
    (vector (vectorp value))
    (hash-table (hash-table-p value))
    ((or some ok err) nil)
    (rust-object (eq (type-of there) (type-of value)))
    (t nil)))

(defun pointer-put (pointer value)
  "`ptr::write`, and `*p = value` for a value that is an object changed in
place: the object that is there is written over, if there is one like it, and
goes on being what the other pointers to it are to."
  (typecase pointer
    (object-pointer (assign-into (object-pointer-object pointer) value))
    ((or row-pointer place-pointer)
     (let ((there (pointer-ref-slowly pointer)))
       (if (and (not (eq there value)) (changed-in-place-p there value))
           (assign-into there value)
           (setf (pointer-ref pointer) value))))
    (t (setf (pointer-ref pointer) value)))
  nil)

(declaim (inline pointer-ref-to-change))
(defun pointer-ref-to-change (pointer)
  "What POINTER is to, an object that is about to be changed in place: which has
to be what is there, and not something made of it to be read."
  (when (or (byte-pointer-p pointer)
            (and (seen-pointer-p pointer) (not (seen-pointer-shared pointer))))
    (seen-fault))
  (pointer-ref pointer))

(defun pointer-loc (pointer)
  "`&mut *p`, of a value that is replaced and not changed: a `&mut` is a LOC."
  (typecase pointer
    (place-pointer
     (let ((base (place-pointer-base pointer)))
       (if (loc-p base) base (make-loc (place-pointer-getter pointer) (place-pointer-setter pointer)))))
    (t (pointer-ref pointer)            ; (which has to be there)
     (make-loc (lambda () (pointer-ref pointer))
               (lambda (value) (setf (pointer-ref pointer) value))))))

(defun wrong-pointee (value type-name)
  (panic (if (eq value :uninit)
             (format nil "a `~A` was read that is not there: the place was never given one" type-name)
             (format nil "the pointer says that a `~A` is there, and something else is" type-name))))

(defmacro pointed (form type type-name)
  "FORM, what a pointer is to, which has to be of the Lisp type TYPE: that is
`TYPE-NAME` in Rust. A pointer can be cast to one of any other type."
  (if (eq type t)
      form
      (let ((value (gensym "THERE")))
        `(let ((,value ,form))
           (if (typep ,value ',type) ,value (wrong-pointee ,value ,type-name))))))

(define-setf-expander pointed (form type type-name &environment environment)
  (declare (ignore type type-name))
  (get-setf-expansion form environment))

(defun pointer-take (pointer)
  "`ptr::read`: what POINTER is to, as a value of its own, with the place left
as it is."
  (moved-out (pointer-ref pointer)))

;;; ------------------------------------------------------------------
;;; To step along a row

(defun step-fault ()
  (panic "a pointer was stepped that is to no row: it is to one value, and nothing is beside it"))

(declaim (inline pointer-add))
(defun pointer-add (pointer count size)
  "POINTER, COUNT items on, each of SIZE bytes: `add`, `sub` and `offset`."
  (declare (type fixnum count))
  (if (row-pointer-p pointer)
      (make-row-pointer (row-pointer-row pointer)
                        (the fixnum (+ (row-pointer-at pointer) count)))
      (pointer-add-slowly pointer count size)))

(declaim (notinline pointer-add-slowly))
(defun pointer-add-slowly (pointer count size)
  (typecase pointer
    (byte-pointer (make-byte-pointer (byte-pointer-origin pointer) (byte-pointer-held pointer)
                                     (+ (byte-pointer-at pointer) (* count size))
                                     (byte-pointer-seen pointer)))
    (array-pointer                      ; (a step is as many things as are in one)
     (let ((each (array-pointer-count pointer)))
       (make-array-pointer (pointer-add (array-pointer-start pointer) (* count each) 1) each)))
    (t (cond ((or (zerop count) (zerop size)) pointer)
             ((bare-pointer-p pointer)
              (bare-pointer (ldb (byte 64 0) (+ (bare-pointer-address pointer) (* count size)))))
             ((seen-pointer-p pointer)
              (make-seen-pointer (pointer-add-slowly (seen-pointer-through pointer) count size)
                                 (seen-pointer-was pointer) (seen-pointer-reader pointer)
                                 (seen-pointer-writer pointer) (seen-pointer-shared pointer)))
             ((row-pointer-p pointer) (pointer-add pointer count size))
             ;; (one value is a row of one: just past it is where such a row ends)
             (t (step-fault))))))

(defun spot (pointer)
  "Where POINTER is to => (values base key past): the part KEY of BASE, and how
far past that in parts of it. KEY is :SELF of an object that is its own place,
and :VALUE of a value whose place cannot be told."
  (etypecase pointer
    (object-pointer (values (object-pointer-object pointer) :self 0))
    (row-pointer (values (row-pointer-row pointer) :row (row-pointer-at pointer)))
    (array-pointer (spot (array-pointer-start pointer)))
    (place-pointer (values (place-pointer-base pointer) (place-pointer-key pointer) 0))
    (slice-pointer (sb-kernel:with-array-data ((data (slice-pointer-row pointer)) (from 0) (to nil))
                     (declare (ignore to))
                     (values data :row from)))
    (value-pointer (values (value-pointer-value pointer)
                           (if (value-pointer-told pointer) :self :value)
                           0))
    (seen-pointer (spot (seen-pointer-through pointer)))
    (byte-pointer (multiple-value-bind (base key past) (spot (byte-pointer-origin pointer))
                    (values base key (+ past (/ (byte-pointer-at pointer)
                                                (raw-size (byte-pointer-held pointer)))))))
    (bare-pointer (values nil :address (bare-pointer-address pointer)))))

(defun thing-p (x)
  "Is X an object that is told from another that is like it?"
  (or (and (arrayp x) t) (typep x '(or structure-object function hash-table stream))))

(defun there-now (pointer)
  "What POINTER is to, if anything is there, and else a value like no other."
  (typecase pointer
    ((or bare-pointer byte-pointer) '#:nothing)
    (seen-pointer (there-now (seen-pointer-through pointer)))
    (row-pointer (if (< -1 (row-pointer-at pointer) (length (row-pointer-row pointer)))
                     (pointer-ref-slowly pointer)
                     '#:nothing))
    (array-pointer (or (array-there pointer) '#:nothing))
    (t (pointer-ref-slowly pointer))))

(defun place-unknown ()
  (panic (format nil "clrust cannot tell where a value is that a pointer was made to from a `&` to ~
                      it: such a reference to a number, a bool, a char, a pointer or a variant ~
                      without fields is the value itself here")))

(defun same-slice-p (a b)
  "Are the slices, or the texts, that A and B are to one and the same?"
  (let ((x (slice-pointer-row a)) (y (slice-pointer-row b)))
    (and (= (length x) (length y))
         (or (eq x y)
             (sb-kernel:with-array-data ((data x) (from 0) (to nil))
               (declare (ignore to))
               (sb-kernel:with-array-data ((data* y) (from* 0) (to* nil))
                 (declare (ignore to*))
                 (cond ((and (eq data data*) (= from from*)))
                       ;; A part of a text is a copy of it here, `&text[2..5]`,
                       ;; and so may one of these be. (A String is not.)
                       ((and (stringp x) (plusp (length x)) (string= x y)
                             (or (simple-string-p x) (simple-string-p y)))
                        (panic (format nil "clrust cannot tell whether two pointers are to one ~
                                            text or to two that are alike: a part of a str is a ~
                                            copy of it here"))))))))))

(defun pointer-same-p (a b)
  "`p == q`: are A and B to the same place?"
  (or (eq a b)
      (multiple-value-bind (base key past) (spot a)
        (multiple-value-bind (base* key* past*) (spot b)
          (cond ((or (eq key :address) (eq key* :address))
                 (and (eq key key*) (= past past*)))
                ;; (two slices are one where they are as long as each other)
                ((and (slice-pointer-p a) (slice-pointer-p b)) (same-slice-p a b))
                ((and (eq base base*) (equal key key*) (not (eq key :value)))
                 (= past past*))
                ;; two rows, or two parts of one thing: two places. (And so
                ;; are two bytes of texts that are not alike.)
                ((and (eq key :row) (eq key* :row))
                 (unless (or (apart-p base base*)
                             (let ((x (there-now a)) (y (there-now b)))
                               (and (integerp x) (integerp y) (/= x y))))
                   (text-place-unknown)))
                ;; What is in the two is one object, or it is not: a pointer to
                ;; an item of a row is one to the struct that the item is.
                (t (let ((x (there-now a)) (y (there-now b)))
                     (cond ((or (thing-p x) (thing-p y)) (eq x y))
                           ((not (eql x y)) nil)
                           ((or (eq key :value) (eq key* :value)
                                (loc-p base) (loc-p base*))
                            (place-unknown))
                           (t nil)))))))))

(defun pointer-distance (a b size)
  "`a.offset_from(b)`, for items of SIZE bytes."
  (multiple-value-bind (base key past) (spot a)
    (multiple-value-bind (base* key* past*) (spot b)
      (cond ((and (eq key :address) (eq key* :address)) (values (truncate (- past past*) size)))
            ((and (eq base base*) (equal key key*))
             (values (truncate (- (byte-place a size) (byte-place b size)) (max size 1))))
            ;; (one of them is to the object that an item of the other's row is)
            ((and (eq key :row) (eq key* :self) (position base* base :test #'eq))
             (- past (position base* base :test #'eq)))
            ((and (eq key* :row) (eq key :self) (position base base* :test #'eq))
             (- (position base base* :test #'eq) past*))
            ((pointer-same-p a b) 0)
            (t (panic "the distance was asked between two pointers that are not to one row"))))))

(defun size-in-array (pointer size)
  "How many bytes each thing is of an array of SIZE bytes that POINTER is to."
  (floor size (max 1 (array-pointer-count pointer))))

(defun byte-place (pointer size)
  "How many bytes POINTER, which is to a row of items of SIZE bytes, or of what
is seen as those, is from the start of it."
  (typecase pointer
    (byte-pointer (+ (byte-pointer-at pointer)
                     (* (nth-value 2 (spot (byte-pointer-origin pointer)))
                        (raw-size (byte-pointer-held pointer)))))
    (array-pointer (byte-place (array-pointer-start pointer) (size-in-array pointer size)))
    (t (* (max size 1) (nth-value 2 (spot pointer))))))

(declaim (inline pointer-equal))
(defun pointer-equal (a b)
  "`p == q` of two that are known to be pointers: two in one row, which a loop
along it asks of at each step, are told from where they are in it."
  (if (and (row-pointer-p a) (row-pointer-p b) (eq (row-pointer-row a) (row-pointer-row b)))
      (= (row-pointer-at a) (row-pointer-at b))
      (pointer-same-p a b)))

;;; ------------------------------------------------------------------
;;; Addresses
;;;
;;; There are none until one is asked for: `p as usize`, `{:p}`, a hash or an
;;; order. A thing is given one then, and keeps it.

(defvar *addresses* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A row, or an object => the address of where it starts. A thing with parts
that are places => a list of (part . address).")

(sb-ext:defglobal **next-address** (list #x100004000))
(declaim (type cons **next-address**))

(defun new-address (size)
  "An address for SIZE bytes that nothing else has, nor what is just past them."
  (let ((step (* 16 (+ 1 (ceiling (max size 1) 16)))))
    (loop for old = (car **next-address**)
          when (eq (sb-ext:compare-and-swap (car **next-address**) old (+ old step)) old)
            return old)))

(defun object-address (object size)
  (or (gethash object *addresses*)
      (setf (gethash object *addresses*) (new-address size))))

(defun row-address (row size)
  "Where ROW starts, whose items are of SIZE bytes. An item that is an object
has the address that its place in the row has, unless it had one before."
  (or (gethash row *addresses*)
      (let ((start (new-address (* (max size 16) (length row)))))
        (loop for item across row
              for at from start by size
              do (when (and (thing-p item) (null (gethash item *addresses*)))
                   (setf (gethash item *addresses*) at)))
        (setf (gethash row *addresses*) start))))

(defun pointer-address (pointer &optional (size 8))
  "The address that POINTER, to something of SIZE bytes, is said to be: a
number to reckon with, and so none is given of what may be a part of a text."
  (when (eq (gethash (values (spot pointer)) *rows-of-texts*) :part)
    (text-place-unknown))
  (some-address pointer size))

(defun some-address (pointer size)
  "The same, of any pointer: to be shown, or to be asked what it divides by."
  (etypecase pointer
    (bare-pointer (bare-pointer-address pointer))
    (seen-pointer (some-address (seen-pointer-through pointer) size))
    (byte-pointer (+ (byte-pointer-at pointer)
                     (some-address (byte-pointer-origin pointer)
                                      (raw-size (byte-pointer-held pointer)))))
    (row-pointer
     (let* ((row (row-pointer-row pointer)) (there (there-now pointer)))
       (or (and (null (gethash row *addresses*)) (thing-p there) (gethash there *addresses*))
           (+ (row-address row size) (* size (row-pointer-at pointer))))))
    (array-pointer (some-address (array-pointer-start pointer) (size-in-array pointer size)))
    (object-pointer (object-address (object-pointer-object pointer) size))
    (slice-pointer (multiple-value-bind (row key past) (spot pointer)
                     (declare (ignore key))
                     (+ (row-address row size) (* size past))))
    (value-pointer
     (if (value-pointer-told pointer)
         (object-address (value-pointer-value pointer) size)
         (place-unknown)))
    (place-pointer
     (let* ((base (place-pointer-base pointer)) (key (place-pointer-key pointer))
            (there (there-now pointer)))
       (flet ((parts () (gethash (list-key base) *addresses*)))
         (or (cdr (assoc key (parts) :test #'equal))
             (let ((address (if (thing-p there) (object-address there size) (new-address size))))
               (setf (gethash (list-key base) *addresses*) (acons key address (parts)))
               address)))))))

(defvar *part-keys* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A thing => what stands in *ADDRESSES* for its parts, which are not where it is.")

(defun list-key (base)
  (or (gethash base *part-keys*) (setf (gethash base *part-keys*) (list base))))

(defun pointer-compare (a b &optional (size 8))
  "-1, 0 or 1: which of A and B is to the earlier place."
  (multiple-value-bind (base key past) (spot a)
    (multiple-value-bind (base* key* past*) (spot b)
      (flet ((order (x y) (cond ((< x y) -1) ((> x y) 1) (t 0))))
        (cond ((and (eq base base*) (equal key key*) (not (eq key :value))) (order past past*))
              ((pointer-same-p a b) 0)
              ((and (eq key :row) (eq key* :row) (not (apart-p base base*))) (text-place-unknown))
              (t (order (pointer-address a size) (pointer-address b size))))))))

(defun pointer-string (pointer &optional (size 8))
  "What `{:p}` and `{:?}` write of POINTER."
  (format nil "0x~(~X~)" (some-address pointer size)))

(defun write-non-null-debug (value type stream indent)
  (let ((field (first (adt-fields (type-adt type)))))
    (write-debug (funcall (field-accessor field) value) (field-type field) stream indent)))

(defun hash-pointer (pointer state &optional (size 8))
  "What the `hash` of a raw pointer feeds the hasher STATE: its address, and
of one to a slice how long that is."
  (hasher-feed state (pointer-address pointer size) :usize)
  (when (slice-pointer-p pointer)
    (hasher-feed state (length (slice-pointer-row pointer)) :usize))
  nil)

;;; ------------------------------------------------------------------
;;; Bytes
;;;
;;; What is a number, a bool or a char, or an array of those, is so many bytes
;;; to whoever has a pointer to it: `p as *const u8`. TYPE is the Rust type,
;;; `:u16` or (:array :u8 4), and the bytes are in the order that this machine
;;; has them in, the lowest first.

(defun raw-size (type)
  "How many bytes a value of TYPE is: NIL where that is not known here."
  (cond ((number-size type))
        ((member type '(:f32 :char)) 4)
        ((eq type :f64) 8)
        ((eq type :bool) 1)
        ((eq type :unit) 0)
        ((consp type)
         (case (first type)
           (:array (and (integerp (third type)) (raw-size (second type))
                        (* (third type) (raw-size (second type)))))
           ;; (:record SIZE MAKE . PARTS): a struct or a tuple, each part of which is
           ;; (OFFSET READER TYPE), with READER an accessor or a place in the row
           (:record (second type))
           ;; (:variants TYPE . EACH): an enum that is a number of TYPE, each
           ;; variant of which is (KEYWORD . NUMBER)
           (:variants (raw-size (second type)))))))

(defun raw-part (value reader)
  (if (integerp reader) (svref value reader) (funcall (the symbol reader) value)))

(defun raw-encode (value type)
  "VALUE, of TYPE, as one number that has its bytes in it, the first lowest."
  (cond ((eq value :uninit) 0)
        ((number-size type) (ldb (byte (* 8 (number-size type)) 0) value))
        ((eq type :char) (char-code value))
        ((eq type :bool) (if value 1 0))
        ((eq type :f32) (ldb (byte 32 0) (sb-kernel:single-float-bits value)))
        ((eq type :f64) (ldb (byte 64 0) (sb-kernel:double-float-bits value)))
        ((eq type :unit) 0)
        ((eq (first type) :record)
         (loop with all = 0
               for (offset reader part) in (cdddr type)
               do (setf (ldb (byte (* 8 (raw-size part)) (* 8 offset)) all)
                        (raw-encode (raw-part value reader) part))
               finally (return all)))
        ((eq (first type) :variants) (raw-encode (cdr (assoc value (cddr type))) (second type)))
        (t (let ((bits (* 8 (raw-size (second type)))) (all 0))
             (loop for item across value
                   for at from 0 by bits
                   do (setf (ldb (byte bits at) all) (raw-encode item (second type))))
             all))))

(defun raw-decode (bytes type)
  "The value of TYPE whose bytes are BYTES, as RAW-ENCODE has them."
  (flet ((signed (bits) (if (logbitp (1- bits) bytes) (- bytes (ash 1 bits)) bytes)))
    (case type
      ((:i8 :i16 :i32 :i64 :i128 :isize) (signed (* 8 (number-size type))))
      ((:u8 :u16 :u32 :u64 :u128 :usize) bytes)
      (:f32 (sb-kernel:make-single-float (signed 32)))
      (:f64 (sb-kernel:make-double-float (let ((high (ash bytes -32)))
                                           (if (logbitp 31 high) (- high (ash 1 32)) high))
                                         (ldb (byte 32 0) bytes)))
      (:bool (case bytes
               (0 nil)
               (1 t)
               (t (panic (format nil "a `bool` was made of a byte that is ~D" bytes)))))
      (:char (if (and (< bytes #x110000) (not (<= #xD800 bytes #xDFFF)))
                 (code-char bytes)
                 (panic (format nil "a `char` was made of the number ~D, which is none" bytes))))
      (:unit nil)
      (t (raw-decode-parts bytes type)))))

(defun raw-decode-parts (bytes type)
  "RAW-DECODE, of a TYPE that has parts."
  (flet ((part (type at) (raw-decode (ldb (byte (* 8 (raw-size type)) (* 8 at)) bytes) type)))
    (ecase (first type)
      (:record (apply (third type) (loop for (offset nil part) in (cdddr type)
                                         collect (part part offset))))
      (:variants
       (let* ((number (raw-decode bytes (second type))) (variant (rassoc number (cddr type))))
         (if variant
             (car variant)
             (panic (format nil "an enum was made of the number ~D, which none of its variants is"
                            number)))))
      (:array
       (let* ((bits (* 8 (raw-size (second type)))) (row (make-array (third type))))
           (dotimes (i (third type) row)
             (setf (svref row i) (raw-decode (ldb (byte bits (* i bits)) bytes) (second type)))))))))

(defun byte-parts (pointer size do)
  "DO, with each of the numbers that the SIZE bytes from the BYTE-POINTER
POINTER on are in: a pointer to it, which of its bytes the first is, which of
the SIZE that is, and how many there are."
  (let ((held (raw-size (byte-pointer-held pointer))) (done 0))
    (loop while (< done size)
          do (multiple-value-bind (which past) (floor (+ (byte-pointer-at pointer) done) held)
               (let ((n (min (- held past) (- size done))))
                 (funcall do (pointer-add (byte-pointer-origin pointer) which held) past done n)
                 (incf done n))))))

(defun bytes-read (pointer size)
  (let ((all 0) (held (byte-pointer-held pointer)))
    (byte-parts pointer size
                (lambda (at past done n)
                  (setf (ldb (byte (* 8 n) (* 8 done)) all)
                        (ldb (byte (* 8 n) (* 8 past)) (raw-encode (pointer-ref at) held)))))
    all))

(defun bytes-write (pointer size bytes)
  (let ((held (byte-pointer-held pointer)))
    (byte-parts pointer size
                (lambda (at past done n)
                  (let ((there (raw-encode (pointer-ref at) held)))
                    (setf (ldb (byte (* 8 n) (* 8 past)) there) (ldb (byte (* 8 n) (* 8 done)) bytes)
                          (pointer-ref at) (raw-decode there held)))))))

(defun numbers-seen-as (pointer from to)
  "POINTER, to numbers of the type FROM, as one to numbers of the type TO:
`p as *const u8`. TO is NIL for `()`, which says nothing, and FROM where it
was that."
  (typecase pointer
    (byte-pointer
     (multiple-value-bind (which past) (floor (byte-pointer-at pointer)
                                              (raw-size (byte-pointer-held pointer)))
       (if (and (equal to (byte-pointer-held pointer)) (zerop past))
           (pointer-add (byte-pointer-origin pointer) which (raw-size to))
           (make-byte-pointer (byte-pointer-origin pointer) (byte-pointer-held pointer)
                              (byte-pointer-at pointer) to))))
    (bare-pointer pointer)
    (t (if (or (null from) (equal from to))
           pointer
           (make-byte-pointer pointer from 0 to)))))

(defun slice-seen-as (pointer from to)
  "POINTER, to a slice of numbers of the type FROM, as one to a slice of as many
of the type TO: `p as *const [u8]`. They can be read as those, and not written."
  (flet ((seen (row)
           (if (= (raw-size from) (raw-size to))
               (map 'simple-vector (lambda (item) (raw-decode (raw-encode item from) to)) row)
               (panic "a slice was seen as one of as many numbers of another size"))))
    (make-seen-pointer pointer nil #'seen nil nil)))

(defun pointer-seen-as (pointer from to reader writer shared)
  "POINTER, to a FROM, as one to a TO, each the type's name: what is there is
seen as what the function READER makes of it, and WRITER, if there is one, makes
a FROM again of what is to be put there. Cast back, it is the pointer that it was."
  (cond ((bare-pointer-p pointer) pointer)
        ((and (seen-pointer-p pointer) (equal to (seen-pointer-was pointer)))
         (seen-pointer-through pointer))
        (t (make-seen-pointer pointer from reader writer shared))))

;;; ------------------------------------------------------------------
;;; Many at once

(defun pointer-row (pointer count &optional mut)
  "The slice of COUNT items from POINTER on: `slice::from_raw_parts`. It is a
part of the row that they are in, as any slice is. With MUT it is to be
written to, and there has to be such a row."
  (typecase pointer
    (row-pointer
     (let* ((row (row-pointer-row pointer)) (at (row-pointer-at pointer)) (end (+ at count)))
       (if (<= 0 at end (length row))
           (make-array count :displaced-to row :displaced-index-offset at
                             :element-type (array-element-type row))
           (panic (format nil "a slice of ~D items was made from place ~D of a row that has ~D"
                          count at (length row))))))
    (t (cond ((zerop count) (vector))
             ((bare-pointer-p pointer) (pointer-fault pointer))
             ((and mut (or (byte-pointer-p pointer) (seen-pointer-p pointer) (array-pointer-p pointer)))
              (seen-fault))
             ;; (an array that is in a row is a value, and so a copy)
             ((array-pointer-p pointer)
              (coerce (loop for i below count collect (pointer-take (pointer-add pointer i 1)))
                      'simple-vector))
             ((and mut (not (object-pointer-p pointer))) (step-fault))
             ;; (one value is a row of one: it is there to be read, and where it
             ;; is an object, to be changed)
             ((and (= count 1) (not (byte-pointer-p pointer))) (vector (pointer-ref pointer)))
             ((or (byte-pointer-p pointer) (seen-pointer-p pointer))
              ;; (how large an item is counts for nothing where it is a row that is seen)
              (let ((size (if (byte-pointer-p pointer) (raw-size (byte-pointer-seen pointer)) 8)))
                (coerce (loop for i below count
                              collect (pointer-ref-slowly (pointer-add-slowly pointer i size)))
                        'simple-vector)))
             (t (step-fault))))))

(defun vec-of-pointer (pointer count capacity)
  "`Vec::from_raw_parts`: a Vec whose items are the COUNT from POINTER on, with
room for CAPACITY of them: the same row that a Vec had before."
  (cond ((row-pointer-p pointer)
         (let ((row (row-pointer-row pointer)) (at (row-pointer-at pointer)))
           (unless (<= 0 count capacity (- (length row) at))
             (panic (format nil "a Vec of ~D items, with room for ~D, was made from place ~D of a ~
                                 row that has ~D" count capacity at (length row))))
           (make-array capacity :adjustable t :fill-pointer count
                                :displaced-to row :displaced-index-offset at)))
        ;; (seen as another type: each is made one of that)
        (t (vec-from (pointer-row pointer count)))))

(defun vec-spare (vec)
  "`spare_capacity_mut`: the room of VEC that nothing is in yet, as a slice."
  (let ((len (length vec)) (start (row-start vec)))
    (make-array (- (array-dimension vec 0) len)
                :displaced-to (row-pointer-row start)
                :displaced-index-offset (+ (row-pointer-at start) len))))

(defun pointer-copy (from to count size)
  "`ptr::copy`: COUNT items from FROM on go to TO and the places after it, as
they were before any was written. Each is a value of its own there."
  (if (and (row-pointer-p from) (row-pointer-p to)
           (simple-vector-p (row-pointer-row from)) (simple-vector-p (row-pointer-row to)))
      (let* ((row (row-pointer-row from)) (at (row-pointer-at from))
             (row* (row-pointer-row to)) (at* (row-pointer-at to)))
        (declare (type simple-vector row row*))
        (unless (<= 0 at (+ at count) (length row)) (pointer-fault (pointer-add from (max count 1) size)))
        (unless (<= 0 at* (+ at* count) (length row*))
          (pointer-fault (pointer-add to (max count 1) size) "written"))
        (replace row* row :start1 at* :start2 at :end2 (+ at count))
        ;; (an object that is in both places now is one in each)
        (loop for i from at* below (+ at* count)
              do (let ((item (svref row* i)))
                   (when (thing-p item) (setf (svref row* i) (moved-out item))))))
      (let ((items (loop for i below count collect (pointer-take (pointer-add from i size)))))
        (loop for item in items
              for i from 0
              do (setf (pointer-ref (pointer-add to i size)) item))))
  nil)

(defun pointer-swap (a b count size)
  "`ptr::swap`, and `ptr::swap_nonoverlapping` of COUNT items."
  (dotimes (i count nil)
    (let* ((a (pointer-add a i size)) (b (pointer-add b i size))
           (x (pointer-take a)) (y (pointer-take b)))
      (pointer-put a y)
      (pointer-put b x))))

(defun pointer-replace (pointer value)
  "`ptr::replace`: put VALUE where POINTER is to, and give what was there."
  (prog1 (pointer-take pointer) (pointer-put pointer value)))

(defun pointer-fill (pointer byte count size type type-name)
  "`ptr::write_bytes`: each byte of the COUNT values of TYPE, or of whatever
`TYPE-NAME` is in Rust, from POINTER on is BYTE."
  (cond ((zerop count) nil)
        (type (let* ((n (raw-size type)) (all 0))
                (dotimes (i n) (setf (ldb (byte 8 (* 8 i)) all) byte))
                (let ((value (raw-decode all type)))
                  (dotimes (i count nil)
                    (setf (pointer-ref (pointer-add pointer i size)) (copy-value value))))))
        (t (panic (format nil "`write_bytes` was asked for the bytes of a `~A`, which has none here"
                          type-name)))))

;;; ------------------------------------------------------------------
;;; What is not there yet, and what a pointer is made an owner of

(defun not-initialized (type-name)
  (panic (format nil "a `~A` was taken for there that is not: its `MaybeUninit` was never given one"
                 type-name)))

(defmacro initialized (form type-name)
  "FORM, what a `MaybeUninit<TYPE-NAME>` has, which has to be a value by now."
  (let ((value (gensym "V")))
    `(let ((,value ,form)) (if (eq ,value :uninit) (not-initialized ,type-name) ,value))))

(defun no-zeroed-value (type-name)
  (panic (format nil "`mem::zeroed` was asked for a `~A`: no value of that type is all nought, or ~
                      none that clrust knows of" type-name)))

(defun no-such-view (from to)
  (panic (format nil "clrust cannot see a `~A` as a `~A`: the one does not hold what the other does"
                 from to)))

(defun rc-of-pointer (pointer)
  "`Rc::from_raw`: the Rc that `Rc::into_raw`, or `Rc::as_ptr`, gave POINTER of."
  (if (and (place-pointer-p pointer) (eq (place-pointer-key pointer) 'rc-cell-value))
      (place-pointer-base pointer)
      (panic "`from_raw` was given a pointer that no `into_raw` made")))

;; (a Pin shows as what its pointer is to does)
(setf (get 'pin 'debug-writer)
      (lambda (pointer type stream indent) (write-debug pointer (third type) stream indent)))

(setf (get 'manually-drop 'debug-writer)
      (lambda (value type stream indent)
        (write-items stream indent "ManuallyDrop" "}"
                     (list (debug-item value (third type) "value")) :braces t))
      (get 'maybe-uninit 'debug-writer)
      (lambda (value type stream indent)
        (declare (ignore value indent))
        ;; (whose names Rust writes in full, which is not known when a program runs)
        (format stream "MaybeUninit<~(~A~)>"
                (if (raw-size (third type)) (third type) "_")))
      (get 'unsafe-cell 'debug-writer)
      (lambda (value type stream indent)
        (declare (ignore value type indent))
        (write-string "UnsafeCell { .. }" stream)))
