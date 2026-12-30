;;;; rt-format.lisp -- {} and {:?}: Display and Debug formatting.
;;;;
;;;; Rust picks a formatter from the static type. So do we: the compiler hands
;;;; DEBUG-STRING the value plus its type as a quoted s-expression, e.g.
;;;;   (debug-string v '(:vec (:option :i32)))

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; Trait objects.  A `dyn Shape` that is a struct is the struct itself:
;;; CLOS dispatches on its class.  Any other value (an integer, a Vec, an
;;; enum...) says nothing about which Rust type it is, so it travels in a
;;; DYN-BOX that does.

(defstruct (dyn-box (:constructor make-dyn-box (type value heap &optional drop)) (:copier nil))
  type                                  ; the Rust type of VALUE, e.g. :i32 or (:vec :i32)
  value                                 ; the value, or a locative to it when made from `&mut x`
  heap                                  ; true if VALUE is a heap object, mutable in place
  drop)                                 ; how VALUE is dropped when the trait object is, as DROP-AS
                                        ; (rt-rc.lisp) is told: NIL for a value that was only lent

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

;;; A struct's own method of a trait is a method of the generic function for
;;; instances of its class. An impl that is compiled again without it has to
;;; take that method away, so that the struct goes back to the trait's own.

(defun own-method (function class)
  "FUNCTION's method for instances of CLASS itself, if it has one."
  (let ((gf (and (fboundp function) (fdefinition function)))
        (class (find-class class nil)))
    (and class
         (typep gf 'standard-generic-function)
         (find-if (lambda (method)
                    (and (null (method-qualifiers method))
                         (eq (first (sb-mop:method-specializers method)) class)))
                  (sb-mop:generic-function-methods gf)))))

(defun forget-method (function class)
  "Remove FUNCTION's method for instances of CLASS itself, so that they go
back to inheriting the one for any receiver."
  (let ((method (own-method function class)))
    (when method (remove-method (fdefinition function) method))
    function))

(defvar *type-writer* nil
  "What writes a Rust type as Rust does, `Vec<Option<i32>>`: a function of
the type as compiled code holds it, which is a keyword or a list. The compiler
puts its own here when it is loaded. Where there is no compiler nothing can,
and WRITTEN-TYPE gives the list.")

(defun written-type (type)
  "The Rust type TYPE for a message: see *TYPE-WRITER*."
  (if *type-writer*
      (funcall *type-writer* type)
      (format nil "~(~S~)" type)))

(defun dyn-impl (function box)
  (let ((table (get function 'dyn-impls)))
    (or (and table (gethash (dyn-box-type box) table))
        (error "~S has no implementation for the Rust type `~A`"
               function (written-type (dyn-box-type box))))))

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
;;; runtime (equality, ordering, cloning, formatting) ask for them first,
;;; with IMPL-OF from rt-values.lisp:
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

(defun error-source (object)
  "Error::source for a `dyn Error`: what its type's own impl says, else None."
  (let* ((type (dyn-type object))
         (impl (and (consp type) (eq (car type) :adt) (type-impl type :source))))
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

(defun exp-digits (x precision)
  "The digits of X, a positive rational, in {:e} notation with PRECISION
decimals, the last of them rounded half to even: (values digits exponent)."
  ;; X is more than 2^k: so its exponent is no less than k times the logarithm
  ;; of 2, taken a little short, and is seldom more than one above that
  (let* ((k (- (integer-length (numerator x)) (integer-length (denominator x)) 1))
         (exponent (floor (* k (if (minusp k) 30103 30102)) 100000)))
    (loop while (>= x (expt 10 (1+ exponent))) do (incf exponent))
    (let ((scaled (round x (expt 10 (- exponent precision)))))
      (when (= scaled (expt 10 (1+ precision))) ; 9.99 that became 10.0
        (setf scaled (expt 10 precision))
        (incf exponent))
      (values (format nil "~D" scaled) exponent))))

(defun float-exp (x upper &optional precision)
  "{:e} notation, 1.5e3, for X: a float, or an integer, which shows all of
its digits but the zeros at the end. With PRECISION, to that many decimals."
  (or (and (floatp x) (float-special x))
      (multiple-value-bind (digits exponent)
          (cond ((zerop x)
                 (values (make-string (1+ (or precision 0)) :initial-element #\0) 0))
                (precision (exp-digits (rational (abs x)) precision))
                ((floatp x)
                 (multiple-value-bind (digits k) (shortest-digits (abs x))
                   (values digits (1- k))))
                (t (let ((digits (format nil "~D" (abs x))))
                     (values (string-right-trim "0" digits) (1- (length digits))))))
        (format nil "~:[~;-~]~A~:[.~A~;~*~]~A~D"
                (minusp x) (char digits 0) (= (length digits) 1) (subseq digits 1)
                (if upper "E" "e") exponent))))

(defun display-float (x) (float-plain x t))

(defun debug-float (x)
  (or (float-special x)
      (if (zerop x)
          (float-plain x nil)
          ;; (in full from 1e-4, which has the exponent -4, up to 1e16)
          (let ((e (1- (nth-value 1 (shortest-digits (abs x))))))
            (if (or (< e -4) (>= e 16))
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
  "X as the braces ask for a float to be shown. With EXP that is {:e}, which
an integer can be shown in as well."
  (let* ((body (cond (exp (float-exp (abs x) upper precision))
                     (precision (float-fixed (abs x) precision))
                     (debug (debug-float (abs x)))
                     (t (display-float (abs x)))))
         (negative (if (floatp x)
                       (and (minusp (float-sign x)) (not (sb-ext:float-nan-p x)))
                       (minusp x))))
    (pad-number (cond (negative "-") (plus "+") (t "")) body "" width align fill zero)))

(defun format-text (string &key precision width align fill)
  (pad (if (and precision (< precision (length string))) (subseq string 0 precision) string)
       width (or align :left) fill))

;;; ------------------------------------------------------------------
;;; Debug

(defun char-shown-p (c)
  "Does {:?} print the character C as it is? Not if it is a control, a space
other than the plain one, a mark that joins the letter before it, a filler
that shows nothing, or a code point that means nothing or only what its users
agree it means: those are shown by number. What a character is, SBCL's
Unicode tables say. rustc 1.100 has its own, and they give the same answer
for every character but the two halfwidth katakana sound marks, which rustc
shows."
  (let ((code (char-code c)))
    (cond ((< code 127) (>= code 32))
          ((<= #xFF9E code #xFF9F) t)
          (t (not (or (member (sb-unicode:general-category c)
                              '(:cc :cf :cs :co :cn :zl :zp :zs :mn :me))
                      (sb-unicode:proplist-p c :other-grapheme-extend)
                      (sb-unicode:proplist-p c :other-default-ignorable-code-point)))))))

(defun write-escaped (c stream quote)
  (case c
    (#\Newline (write-string "\\n" stream))
    (#\Return (write-string "\\r" stream))
    (#\Tab (write-string "\\t" stream))
    (#\\ (write-string "\\\\" stream))
    (t (cond ((char= c quote) (write-char #\\ stream) (write-char c stream))
             ((zerop (char-code c)) (write-string "\\0" stream))
             ((char-shown-p c) (write-char c stream))
             (t (format stream "\\u{~(~X~)}" (char-code c)))))))

(defun write-items (stream indent open close items &key braces trailing-comma more)
  "ITEMS is a list of (label . thunk); each thunk writes one item given
\(stream indent). INDENT is NIL for {:?}, or the current depth for {:#?}.
With MORE, a `..` follows the items: there is more that is not shown."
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
         (when more
           (dotimes (i (+ indent 4)) (write-char #\Space stream))
           (write-string ".." stream)
           (terpri stream))
         (dotimes (i indent) (write-char #\Space stream))
         (write-string close stream))
        (t
         (write-string open stream)
         (when braces (write-string " { " stream))
         (loop for (item . rest) on items
               do (when (car item) (format stream "~A: " (car item)))
                  (funcall (cdr item) stream nil)
                  (when rest (write-string ", " stream)))
         (when more (write-string ", .." stream))
         (when trailing-comma (write-char #\, stream))
         (when braces (write-char #\Space stream))
         (write-string close stream))))

(defun debug-item (value type &optional label)
  (cons label (lambda (stream indent) (write-debug value type stream indent))))

(defun write-fields (stream indent name style fields value)
  (ecase (if fields style :unit)        ; (`struct Lean {}` is `Lean`, as #[derive(Debug)] has it)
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

(defvar *debug-spec* nil
  "What the braces asked of the value that {:?} is printing, as in {:8.2?}: a
plist of :WIDTH, :PRECISION, :FILL, :ALIGN, :PLUS and :ZERO. It is for the
numbers in the value, however deep they are, and for each `true`, `false`
and `()`: the names, brackets and quoted text around them are printed as
they are.")

(defun spec-less (spec &rest keys)
  "The plist SPEC without KEYS."
  (loop for (key value) on spec by #'cddr
        unless (member key keys) append (list key value)))

(defun debug-padded (text)
  "TEXT as Formatter::pad leaves it under *DEBUG-SPEC*: cut to the precision,
then padded to the width."
  (if *debug-spec*
      (apply #'format-text text (spec-less *debug-spec* :plus :zero))
      text))

(defun write-debug (value type stream indent)
  (when (loc-p value) (setf value (loc-value value)))
  (if (keywordp type)
      (case type
        ((:f32 :f64) (write-string (if *debug-spec*
                                       (apply #'format-float value :debug t *debug-spec*)
                                       (debug-float value))
                                   stream))
        (:bool (write-string (debug-padded (if value "true" "false")) stream))
        (:char (write-char #\' stream) (write-escaped value stream #\') (write-char #\' stream))
        ((:str :string)
         (write-char #\" stream)
         (loop for c across value do (write-escaped c stream #\"))
         (write-char #\" stream))
        (:unit (write-string (debug-padded "()") stream))
        (:never (write-string "!" stream))
        (:fmt-error (write-string "Error" stream))
        (:formatter (write-string "Formatter" stream))
        ((:parse-int-error :parse-float-error)
         (write-items stream indent (parse-failure-type value) "}"
                      (list (cons "kind" (lambda (stream indent)
                                           (declare (ignore indent))
                                           (write-string (parse-failure-kind value) stream))))
                      :braces t))
        (t (let ((writer (get type 'debug-writer))) ; a type of rt-path.lisp, say
             (cond (writer (funcall writer value stream indent))
                   (*debug-spec*        ; (an integer has no use for a precision)
                    (write-string (apply #'format-int value (spec-less *debug-spec* :precision))
                                  stream))
                   (t (format stream "~D" value))))))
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
        ;; a BufReader<File>, say: see rt-io.lisp
        (:std (funcall (get (second type) 'debug-writer) value type stream indent))
        (:adt
         (let* ((adt (type-adt type))
                (custom (type-impl type :debug))
                ;; (said of the definition; Lisp's printer knows a struct made
                ;; from it by its own name, `RANGE<USIZE>`)
                (writer (or (get (second type) 'debug-writer)
                            (and adt (get (first (adt-instance-of adt)) 'debug-writer)))))
           (cond (writer              ; a struct of the library's that shows itself its own way
                  (funcall writer value type stream indent))
                 (custom              ; an `impl Debug` of yours sees what was asked for
                  (let ((spec (append (and indent '(:alternate t)) *debug-spec*)))
                    (if (and indent (plusp indent))
                        ;; inside something that {:#?} is laying out, each line
                        ;; that the impl goes on to is set in as far as its first
                        (let ((text (with-output-to-string (s)
                                      (funcall custom value (make-formatter s spec)))))
                          (loop for c across text
                                do (write-char c stream)
                                   (when (char= c #\Newline)
                                     (dotimes (i indent) (write-char #\Space stream)))))
                        (funcall custom value (make-formatter stream spec)))))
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
        ;; the items of an iterator that the compiler knew by the call that made
        ;; it, and what rustc writes around those: `Iter([1, 2])`, and
        ;; `Bytes(Copied { it: Iter([104]) })`
        (:shown
         (destructuring-bind (around items) (cdr type)
           (let ((outer (first around)))
             (flet ((inside (stream indent)
                      (write-debug value (list :shown (rest around) items) stream indent)))
               (cond ((null around) (write-debug value items stream indent))
                     ((stringp outer)   ; a tuple struct of the one field
                      (write-items stream indent (format nil "~A(" outer) ")"
                                   (list (cons nil #'inside))))
                     ((eq (first outer) :flat) ; its name, and the items in brackets as they are
                      (format stream "~A(" (second outer))
                      (inside stream indent)
                      (write-char #\) stream))
                     (t                 ; a struct of the one field
                      (write-items stream indent (first outer) "}"
                                   (list (cons (second outer) #'inside)) :braces t)))))))
        (:fn (write-string "<closure>" stream))
        ;; (only at the prompt, which shows the value of anything: a program
        ;; that would print one is refused when it is compiled)
        (:iter (write-string "<iterator>" stream)))))

(flet ((unit-in (name)
         ;; `Name(())`: a struct that has nothing in it but a place for more
         (lambda (kind stream indent)
           (declare (ignore kind))
           (write-items stream indent name ")"
                        (list (cons nil (lambda (stream indent)
                                          (declare (ignore indent))
                                          (write-string "()" stream))))))))
  (setf (get :char-try-from-error 'debug-writer) (unit-in "CharTryFromError(")
        (get :try-from-char-error 'debug-writer) (unit-in "TryFromCharError(")))

(setf (get :parse-bool-error 'debug-writer)
      (lambda (kind stream indent)
        (declare (ignore kind indent))
        (write-string "ParseBoolError" stream)))

(setf (get :parse-char-error 'debug-writer)
      (lambda (kind stream indent)
        (write-items stream indent "ParseCharError" "}"
                     (list (cons "kind" (lambda (stream indent)
                                          (declare (ignore indent))
                                          (write-string (if (eq kind :empty-string)
                                                            "EmptyString"
                                                            "TooManyChars")
                                                        stream))))
                     :braces t)))

(setf (get :try-from-slice-error 'debug-writer)
      (lambda (kind stream indent)
        (declare (ignore kind))
        (write-items stream indent "TryFromSliceError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (declare (ignore indent))
                                       (write-string "()" stream)))))))

(setf (get :try-from-int-error 'debug-writer)
      (lambda (kind stream indent)
        (write-items stream indent "TryFromIntError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (declare (ignore indent))
                                       (write-string (if (eq kind :pos-overflow) "PosOverflow" "NegOverflow")
                                                     stream)))))))

(defun debug-string (value type &optional pretty spec)
  "The {:?} (or, with PRETTY, {:#?}) rendering of VALUE, a Rust value of TYPE.
SPEC is what else the braces asked for, as in {:8.2?}: see *DEBUG-SPEC*."
  (let ((*debug-spec* spec))
    (with-output-to-string (s)
      (write-debug value type s (and pretty 0)))))

(defun display-string (value type &optional spec)
  "The {} rendering of VALUE, a Rust value of TYPE. Only types with a Display
impl have one. SPEC is what the braces asked for, as in {:>8}: a plist."
  (when (loc-p value) (setf value (loc-value value)))
  (flet ((laid-out (string)
           (if spec
               (format-text string :precision (getf spec :precision) :width (getf spec :width)
                                   :align (getf spec :align) :fill (getf spec :fill))
               string)))
    (cond ((member type '(:f32 :f64))
           ;; a number behind a `dyn Display` is asked for a sign and for noughts
           ;; as one whose type the compiler knew
           (if spec
               (apply #'format-float value (spec-less spec :alternate))
               (display-float value)))
          ((eq type :bool) (laid-out (if value "true" "false")))
          ((member type '(:str :string)) (laid-out value))
          ((eq type :char) (laid-out (string value)))
          ((member type '(:parse-int-error :parse-float-error))
           (laid-out (parse-failure-message value)))
          ((eq type :fmt-error)
           (laid-out "an error occurred when formatting"))
          ((and (keywordp type) (get type 'display-text))
           (laid-out (funcall (get type 'display-text) value)))
          ((keywordp type)
           (if spec
               (apply #'format-int value (spec-less spec :precision :alternate))
               (format nil "~D" value)))
          ((member (car type) '(:ref :box))
           (display-string value (if (eq (car type) :ref) (third type) (second type)) spec))
          ((eq (car type) :dyn) (display-string (dyn-value value) (dyn-type value) spec))
          ((and (eq (car type) :std) (get (second type) 'shown-as))
           ;; an Rc shows as what it points to: rt-rc.lisp says which value that is
           (multiple-value-bind (inner inner-type) (funcall (get (second type) 'shown-as) value type)
             (display-string inner inner-type spec)))
          ((and (eq (car type) :adt) (type-impl type :display))
           ;; an `impl Display` of yours: it sees the spec, and decides what to do with it
           (with-output-to-string (s)
             (funcall (type-impl type :display) value (make-formatter s spec))))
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
  (destructuring-bind (&key name sym kind style copy derives functions repr ctor fields variants
                         params instance-of)
      description
    (let* ((old (get sym 'adt))
           (adt
             (if (and old (equal (adt-shape old) description))
                 old
                 (flet ((make-fields (specs)
                          (loop for (fname ftype accessor) in specs
                                for i from 0
                                collect (make-field :name fname :type ftype :accessor accessor :index i))))
                   (let ((adt (make-adt :name name :sym sym :kind kind :style style :copy-p copy
                                        :derives derives :functions functions
                                        :repr repr :ctor ctor :shape description
                                        :params params :instance-of instance-of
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
                     adt)))))
      (when instance-of
        ;; `Pair<i32>`: found from the generic `Pair` and its type arguments as well
        (let ((definition (first instance-of)))
          (setf (gethash (rest instance-of)
                         (or (get definition 'adt-instances)
                             (setf (get definition 'adt-instances) (make-hash-table :test 'equal))))
                adt)))
      adt)))
