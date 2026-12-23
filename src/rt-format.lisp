;;;; rt-format.lisp -- {} and {:?}: Display and Debug formatting.
;;;;
;;;; Rust picks a formatter from the static type. So do we: the compiler hands
;;;; DEBUG-STRING the value plus its type as a quoted s-expression, e.g.
;;;;   (debug-string v '(:vec (:option :i32)))

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; What the compiler knows about a struct or enum.  Stored on the plist of
;;; the Lisp symbol naming the type: (get 'point 'adt).

;;; Every struct and enum variant compiled from Rust includes RUST-OBJECT, so
;;; that Rust values print as Rust at the Lisp REPL.
(defstruct (rust-object (:constructor nil) (:copier nil) (:predicate nil)))

(declaim (ftype (function () nil) missing-field))
(defun missing-field () (error "uninitialized field of a Rust struct"))

(defstruct adt
  name                                  ; Rust name, "Point"
  sym                                   ; Lisp type name, POINT
  kind                                  ; :struct or :enum
  style                                 ; structs: :named, :tuple or :unit
  fields                                ; structs: list of FIELD
  variants                              ; enums: list of VARIANT
  copy-p                                ; #[derive(Copy)]
  derives                               ; names of the traits in #[derive(...)]
  ctor                                  ; internal positional constructor
  shape                                 ; for spotting redefinitions
  (methods (make-hash-table :test 'equal))   ; name -> FSIG
  (consts (make-hash-table :test 'equal)))   ; name -> GVAR

(defstruct field name type accessor index)

(defstruct variant
  name style fields
  sym                                   ; struct type for variants with data
  ctor                                  ; positional constructor
  keyword                               ; unit variants are keywords
  disc                                  ; discriminant, for `as` casts
  index
  default)                              ; marked #[default]

(defun find-adt (sym) (get sym 'adt))

;;; ------------------------------------------------------------------
;;; Trait objects.  A `dyn Shape` that is a struct is the struct itself:
;;; CLOS dispatches on its class.  Any other value (an integer, a Vec, an
;;; enum...) says nothing about which Rust type it is, so it travels in a
;;; DYN-BOX that does.

(defstruct (dyn-box (:constructor make-dyn-box (type value heap)) (:copier nil))
  type                                  ; the Rust type of VALUE, e.g. :i32 or (:vec :i32)
  value                                 ; the value, or a locative to it when made from `&mut x`
  heap)                                 ; true if VALUE is a heap object, mutable in place

(defun dyn-value (object)
  "The value a trait object stands for."
  (if (dyn-box-p object)
      (let ((value (dyn-box-value object)))
        (if (loc-p value) (loc-value value) value))
      object))

(defun dyn-type (object)
  "The Rust type of the value a trait object stands for."
  (if (dyn-box-p object) (dyn-box-type object) (list :adt (type-of object))))

(defun dyn-receiver (box mut)
  "What to pass as `self` to the implementation for the value in BOX; MUT
says the method takes `&mut self`."
  (let ((value (dyn-box-value box)))
    (cond ((loc-p value) (if mut value (loc-value value)))
          ((and mut (not (dyn-box-heap box))) (locative (dyn-box-value box)))
          (t value))))

(defun register-dyn-impl (function type implementation)
  "Record that IMPLEMENTATION is the trait method FUNCTION for values of the
Rust type TYPE: where a DYN-BOX of that type is sent."
  (let ((table (or (get function 'dyn-impls)
                   (setf (get function 'dyn-impls) (make-hash-table :test 'equal)))))
    (setf (gethash type table) implementation)
    function))

(defun dyn-impl (function box)
  (let ((table (get function 'dyn-impls)))
    (or (and table (gethash (dyn-box-type box) table))
        (error "~S has no implementation for the Rust type `~A`"
               function (type-string (dyn-box-type box))))))

(defmethod print-object ((box dyn-box) stream)
  ;; PRINC and ~A print for people, as {} does: a boxed error is its message
  (let ((shown (and (not *print-escape*) (not *print-readably*)
                    (ignore-errors (display-string (dyn-value box) (dyn-box-type box))))))
    (if shown
        (write-string shown stream)
        (print-unreadable-object (box stream)
          (format stream "dyn ~A" (ignore-errors (debug-string (dyn-value box) (dyn-box-type box))))))))

;;; ------------------------------------------------------------------
;;; Standard traits implemented by hand.  The structural operations of the
;;; runtime (equality, ordering, cloning, formatting) ask here first:
;;; (get 'version 'rust-impls) => (:eq version.partial-eq.eq :cmp ...).

(defun register-impl (type-sym key function)
  "Record that the Rust type named TYPE-SYM has its own FUNCTION for KEY:
:eq, :cmp, :partial-cmp, :clone, :display, :debug or :source."
  (flet ((put (sym) (setf (getf (get sym 'rust-impls) key) function)))
    (put type-sym)
    (let ((adt (find-adt type-sym)))
      (when adt
        (dolist (v (adt-variants adt))
          (when (variant-sym v) (put (variant-sym v))))))
    type-sym))

(declaim (inline impl-of))
(defun impl-of (object key)
  "OBJECT's own implementation for KEY, when it is a Rust struct that has one."
  (getf (get (type-of object) 'rust-impls) key))

(defun error-source (object)
  "Error::source for a `dyn Error`: what its type's own impl says, else None."
  (let* ((type (dyn-type object))
         (impl (and (consp type) (eq (car type) :adt)
                    (getf (get (second type) 'rust-impls) :source))))
    (if impl (funcall impl (dyn-value object)) :none)))

;;; ------------------------------------------------------------------
;;; fmt::Formatter: where an `impl Display` writes, and how it was asked to

(defstruct (rust-formatter (:conc-name formatter-)
                           (:constructor make-formatter (stream &optional spec))
                           (:copier nil))
  stream
  spec)                                 ; plist: :width :fill :align :precision :alternate...

(defun option-of (value)
  "NIL becomes None; anything else is wrapped in Some."
  (if value (some value) :none))

(defun fmt-write (target control &rest args)
  "write!(target, ...): TARGET is a Formatter or a String. => Ok(())"
  (etypecase target
    (rust-formatter (apply #'format (formatter-stream target) control args))
    (string (with-output-to-string (out target) (apply #'format out control args))))
  (ok nil))

(defun fmt-write-str (f string)
  (etypecase f
    (rust-formatter (write-string string (formatter-stream f)))
    (string (push-str f string)))
  (ok nil))

(defun fmt-pad (f string)
  "Formatter::pad: write STRING the way the format spec asked, {:>8} and so on."
  (let ((spec (formatter-spec f)))
    (write-string (format-text string :precision (getf spec :precision) :width (getf spec :width)
                                      :align (getf spec :align) :fill (getf spec :fill))
                  (formatter-stream f))
    (ok nil)))

;;; ------------------------------------------------------------------
;;; Floats

(defun shortest-digits (x)
  "Shortest digits that round-trip. Returns (values digit-string exponent),
meaning 0.DIGITS * 10^EXPONENT."
  (multiple-value-bind (position digits) (sb-impl::flonum-to-digits x)
    (values digits position)))

(defun float-special (x)
  (cond ((sb-ext:float-nan-p x) "NaN")
        ((sb-ext:float-infinity-p x) (if (plusp x) "inf" "-inf"))))

(defun float-plain (x minimal)
  "Decimal notation, never an exponent. MINIMAL omits a trailing `.0`."
  (or (float-special x)
      (if (zerop x)
          (format nil "~:[~;-~]~:[0.0~;0~]" (minusp (float-sign x)) minimal)
          (multiple-value-bind (digits k) (shortest-digits (abs x))
            (let ((n (length digits)))
              (format nil "~:[~;-~]~A"
                      (minusp x)
                      (cond ((<= k 0)
                             (format nil "0.~A~A" (make-string (- k) :initial-element #\0) digits))
                            ((< k n)
                             (format nil "~A.~A" (subseq digits 0 k) (subseq digits k)))
                            (t (format nil "~A~A~:[.0~;~]" digits
                                       (make-string (- k n) :initial-element #\0) minimal)))))))))

(defun float-exp (x upper)
  "{:e} notation: 1.5e3"
  (or (float-special x)
      (if (zerop x)
          (format nil "0~Ae0" "")
          (multiple-value-bind (digits k) (shortest-digits (abs x))
            (format nil "~:[~;-~]~A~:[.~A~;~*~]~A~D"
                    (minusp x) (char digits 0) (= (length digits) 1) (subseq digits 1)
                    (if upper "E" "e") (1- k))))))

(defun display-float (x) (float-plain x t))

(defun debug-float (x)
  (or (float-special x)
      (if (zerop x)
          (float-plain x nil)
          (let ((e (1- (nth-value 1 (shortest-digits (abs x))))))
            (if (or (< e -5) (>= e 16))
                (float-exp x nil)
                (float-plain x nil))))))

(defun float-fixed (x precision)
  "{:.N} of a non-negative float: exactly N decimals, rounding the exact
binary value half-to-even."
  (or (float-special x)
      (let* ((scaled (round (* (abs (rational x)) (expt 10 precision))))
             (digits (format nil "~D" scaled))
             (digits (if (<= (length digits) precision)
                         (concatenate 'string
                                      (make-string (- (1+ precision) (length digits))
                                                   :initial-element #\0)
                                      digits)
                         digits))
             (split (- (length digits) precision)))
        (if (zerop precision)
            digits
            (format nil "~A.~A" (subseq digits 0 split) (subseq digits split))))))

;;; ------------------------------------------------------------------
;;; Applying a format spec: {:>8}, {:+}, {:08.3}, {:#x} ...

(defun pad (string width align fill)
  (let ((n (length string)))
    (if (or (null width) (>= n width))
        string
        (let* ((total (- width n))
               (left (ecase align (:left 0) (:right total) (:center (floor total 2))))
               (fill (or fill #\Space)))
          (concatenate 'string
                       (make-string left :initial-element fill)
                       string
                       (make-string (- total left) :initial-element fill))))))

(defun pad-number (sign digits prefix width align fill zero)
  "Numbers align right by default, and `0` pads between the sign and the digits."
  (if (and zero width)
      (concatenate 'string sign prefix
                   (make-string (max 0 (- width (length sign) (length prefix) (length digits)))
                                :initial-element #\0)
                   digits)
      (pad (concatenate 'string sign prefix digits) width (or align :right) fill)))

(defun format-int (n &key (radix 10) upper alternate plus zero width align fill bits)
  (let* ((n (if (and (minusp n) (/= radix 10) bits) (+ n (ash 1 bits)) n))
         (digits (let ((*print-base* radix) (*print-radix* nil)) (princ-to-string (abs n))))
         (digits (if upper (string-upcase digits) (string-downcase digits))))
    (pad-number (cond ((minusp n) "-") (plus "+") (t ""))
                digits
                (if alternate (ecase radix (16 "0x") (8 "0o") (2 "0b") (10 "")) "")
                width align fill zero)))

(defun format-float (x &key precision plus zero width align fill debug exp upper)
  (let* ((body (cond (exp (float-exp (abs x) upper))
                     (precision (float-fixed (abs x) precision))
                     (debug (debug-float (abs x)))
                     (t (display-float (abs x)))))
         (negative (and (minusp (float-sign x)) (not (sb-ext:float-nan-p x)))))
    (pad-number (cond (negative "-") (plus "+") (t "")) body "" width align fill zero)))

(defun format-text (string &key precision width align fill)
  (pad (if (and precision (< precision (length string))) (subseq string 0 precision) string)
       width (or align :left) fill))

;;; ------------------------------------------------------------------
;;; Debug

(defun write-escaped (c stream quote)
  (case c
    (#\Newline (write-string "\\n" stream))
    (#\Return (write-string "\\r" stream))
    (#\Tab (write-string "\\t" stream))
    (#\\ (write-string "\\\\" stream))
    (t (cond ((char= c quote) (write-char #\\ stream) (write-char c stream))
             ((zerop (char-code c)) (write-string "\\0" stream))
             ((< (char-code c) 32) (format stream "\\u{~(~X~)}" (char-code c)))
             (t (write-char c stream))))))

(defun write-items (stream indent open close items &key braces trailing-comma)
  "ITEMS is a list of (label . thunk); each thunk writes one item given
\(stream indent). INDENT is NIL for {:?}, or the current depth for {:#?}."
  (cond ((null items)
         (write-string open stream)
         (when braces (write-string " {" stream))
         (write-string close stream))
        (indent
         (write-string open stream)
         (when braces (write-string " {" stream))
         (terpri stream)
         (dolist (item items)
           (dotimes (i (+ indent 4)) (write-char #\Space stream))
           (when (car item) (format stream "~A: " (car item)))
           (funcall (cdr item) stream (+ indent 4))
           (write-char #\, stream)
           (terpri stream))
         (dotimes (i indent) (write-char #\Space stream))
         (write-string close stream))
        (t
         (write-string open stream)
         (when braces (write-string " { " stream))
         (loop for (item . more) on items
               do (when (car item) (format stream "~A: " (car item)))
                  (funcall (cdr item) stream nil)
                  (when more (write-string ", " stream)))
         (when trailing-comma (write-char #\, stream))
         (when braces (write-char #\Space stream))
         (write-string close stream))))

(defun debug-item (value type &optional label)
  (cons label (lambda (stream indent) (write-debug value type stream indent))))

(defun write-fields (stream indent name style fields value)
  (ecase style
    (:unit (write-string name stream))
    (:tuple
     (write-items stream indent (format nil "~A(" name) ")"
                  (loop for f in fields
                        collect (debug-item (funcall (field-accessor f) value) (field-type f)))))
    (:named
     (write-items stream indent name "}"
                  (loop for f in fields
                        collect (debug-item (funcall (field-accessor f) value) (field-type f)
                                            (field-name f)))
                  :braces t))))

(defun write-debug (value type stream indent)
  (when (loc-p value) (setf value (loc-value value)))
  (if (keywordp type)
      (case type
        ((:f32 :f64) (write-string (debug-float value) stream))
        (:bool (write-string (if value "true" "false") stream))
        (:char (write-char #\' stream) (write-escaped value stream #\') (write-char #\' stream))
        ((:str :string)
         (write-char #\" stream)
         (loop for c across value do (write-escaped c stream #\"))
         (write-char #\" stream))
        (:unit (write-string "()" stream))
        (:never (write-string "!" stream))
        (:fmt-error (write-string "Error" stream))
        (:formatter (write-string "Formatter" stream))
        ((:parse-int-error :parse-float-error)
         (write-items stream indent (parse-failure-type value) "}"
                      (list (cons "kind" (lambda (stream indent)
                                           (declare (ignore indent))
                                           (write-string (parse-failure-kind value) stream))))
                      :braces t))
        (t (format stream "~D" value)))
      (ecase (car type)
        (:ref (write-debug value (third type) stream indent))
        (:box (write-debug value (second type) stream indent))
        (:tuple
         (write-items stream indent "(" ")"
                      (loop for v across value for ty in (cdr type) collect (debug-item v ty))
                      :trailing-comma (= (length value) 1)))
        ((:vec :array :slice)
         (write-items stream indent "[" "]"
                      (loop for v across value collect (debug-item v (second type)))))
        (:option
         (if (some-p value)
             (write-items stream indent "Some(" ")"
                          (list (debug-item (some-value value) (second type))))
             (write-string "None" stream)))
        (:result
         (if (ok-p value)
             (write-items stream indent "Ok(" ")" (list (debug-item (ok-value value) (second type))))
             (write-items stream indent "Err(" ")" (list (debug-item (err-value value) (third type))))))
        (:dyn (write-debug (dyn-value value) (dyn-type value) stream indent))
        (:adt
         (let ((adt (find-adt (second type)))
               (custom (getf (get (second type) 'rust-impls) :debug)))
           (cond (custom
                  (funcall custom value (make-formatter stream (and indent '(:alternate t)))))
                 ((null adt) (format stream "~S" value))
                 ((eq (adt-kind adt) :struct)
                  (write-fields stream indent (adt-name adt) (adt-style adt) (adt-fields adt) value))
                 (t
                  (let ((variant (find-if (lambda (v)
                                            (if (variant-keyword v)
                                                (eq value (variant-keyword v))
                                                (typep value (variant-sym v))))
                                          (adt-variants adt))))
                    (if variant
                        (write-fields stream indent (variant-name variant) (variant-style variant)
                                      (variant-fields variant) value)
                        (format stream "~S" value)))))))
        (:fn (write-string "<closure>" stream))
        (:iter (write-string "<iterator>" stream)))))

(defun debug-string (value type &optional pretty)
  "The {:?} (or, with PRETTY, {:#?}) rendering of VALUE, a Rust value of TYPE."
  (with-output-to-string (s)
    (write-debug value type s (and pretty 0))))

(defun display-string (value type &optional spec)
  "The {} rendering of VALUE, a Rust value of TYPE. Only types with a Display
impl have one. SPEC is what the braces asked for, as in {:>8}: a plist."
  (when (loc-p value) (setf value (loc-value value)))
  (flet ((laid-out (string &optional numeric)
           (if spec
               (pad (if (and (getf spec :precision) (not numeric)
                             (< (getf spec :precision) (length string)))
                        (subseq string 0 (getf spec :precision))
                        string)
                    (getf spec :width) (or (getf spec :align) (if numeric :right :left))
                    (getf spec :fill))
               string)))
    (cond ((member type '(:f32 :f64))
           (laid-out (if (getf spec :precision)
                         (format-float value :precision (getf spec :precision))
                         (display-float value))
                     t))
          ((eq type :bool) (laid-out (if value "true" "false")))
          ((member type '(:str :string)) (laid-out value))
          ((eq type :char) (laid-out (string value)))
          ((member type '(:parse-int-error :parse-float-error))
           (laid-out (parse-failure-message value)))
          ((eq type :fmt-error)
           (laid-out "an error occurred when formatting"))
          ((keywordp type) (laid-out (format nil "~D" value) t))
          ((member (car type) '(:ref :box))
           (display-string value (if (eq (car type) :ref) (third type) (second type)) spec))
          ((eq (car type) :dyn) (display-string (dyn-value value) (dyn-type value) spec))
          ((and (eq (car type) :adt) (getf (get (second type) 'rust-impls) :display))
           ;; an `impl Display` of yours: it sees the spec, and decides what to do with it
           (with-output-to-string (s)
             (funcall (getf (get (second type) 'rust-impls) :display) value (make-formatter s spec))))
          (t (laid-out (debug-string value type))))))

(defmethod print-object ((object rust-object) stream)
  (let* ((type (type-of object))
         (adt (or (get type 'adt) (get type 'variant-of))))
    (cond ((null adt) (call-next-method))
          ;; PRINC and ~A print for people: that is the type's `impl Display`, if it has one
          ((and (not *print-escape*) (not *print-readably*) (impl-of object :display))
           (write-string (display-string object (list :adt (adt-sym adt))) stream))
          (t
           (print-unreadable-object (object stream)
             (write-debug object (list :adt (adt-sym adt)) stream nil))))))

;;; ------------------------------------------------------------------
;;; Registering a struct or enum, from a plain-data description (so the same
;;; call works at compile time and when a fasl is loaded into a fresh image).

(defun register-adt (description)
  "Install the ADT described by DESCRIPTION; returns the ADT. Re-registering
an identical description keeps the existing one (and its methods)."
  (destructuring-bind (&key name sym kind style copy derives ctor fields variants) description
    (let ((old (get sym 'adt)))
      (if (and old (equal (adt-shape old) description))
          old
          (flet ((make-fields (specs)
                   (loop for (fname ftype accessor) in specs
                         for i from 0
                         collect (make-field :name fname :type ftype :accessor accessor :index i))))
            (let ((adt (make-adt :name name :sym sym :kind kind :style style :copy-p copy
                                 :derives derives :ctor ctor :shape description
                                 :fields (make-fields fields))))
              (setf (adt-variants adt)
                    (loop for v in variants
                          for i from 0
                          collect (destructuring-bind (&key name style sym ctor keyword disc default fields) v
                                    (when sym (setf (get sym 'variant-of) adt))
                                    ;; a unit variant is a bare keyword: note whose it may be
                                    (when keyword (pushnew (adt-sym adt) (get keyword 'rust-enums)))
                                    (make-variant :name name :style style :sym sym :ctor ctor
                                                  :keyword keyword :disc disc :index i :default default
                                                  :fields (make-fields fields)))))
              (setf (get sym 'adt) adt)
              adt))))))
