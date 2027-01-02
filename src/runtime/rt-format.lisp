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

(defun any-type-p (type)
  "Is TYPE, as compiled code has it, `dyn Any`? Of such a value nothing is shown."
  (let ((trait (first (second type))))
    (and trait (string= trait "ANY")
         (string= (package-name (symbol-package trait)) "RUST.STD.ANY"))))

;;; `dyn Any`: which type it is of. A type is known by what the compiler wrote
;;; of it: `(:adt SYM)` for a struct, SYM being its own class, whatever it was made
;;; from; and else as a DYN-BOX has it.

(defun dyn-is (object type)
  "Does the trait object OBJECT stand for a value of TYPE?"
  (if (dyn-box-p object)
      (equal (dyn-box-type object) type)
      (and (consp type) (eq (car type) :adt) (eq (type-of object) (second type)))))

(defun dyn-downcast (object type mut)
  "OBJECT, a `&dyn Any`, or with MUT a `&mut` to one, as a reference to a value of
TYPE: an Option."
  (cond ((not (dyn-is object type)) :none)
        ((dyn-box-p object) (some (dyn-receiver object mut)))
        (t (some object))))

(defun dyn-downcast-box (object type)
  "OBJECT, a `Box<dyn Any>`, as the Box of a value of TYPE; or as it is."
  (cond ((not (dyn-is object type)) (err object))
        ((dyn-box-p object) (ok (dyn-value object)))
        (t (ok object))))

(sb-ext:define-load-time-global **type-ids** (make-hash-table :test 'equal :synchronized t)
  "The number that each type goes by which was asked for one: its TypeId.")

(defun type-id-of (type)
  "TypeId::of::<T>(), of the TYPE that T is."
  (sb-ext:with-locked-hash-table (**type-ids**)
    (or (gethash type **type-ids**)
        (setf (gethash type **type-ids**) (1+ (hash-table-count **type-ids**))))))

(defun dyn-type-id (object) (type-id-of (dyn-type object)))

(defun dyn-receiver (box mut)
  "What to pass as `self` to the implementation for the value in BOX; MUT
says the method takes `&mut self`."
  (let ((value (dyn-box-value box)))
    (cond ((loc-p value) (if mut value (loc-value value)))
          ((and mut (not (dyn-box-heap box))) (locative (dyn-box-value box)))
          (t value))))

;;; A reader or a writer of the program's own is called by what it implements,
;;; which a struct says of itself. An enum does not: a variant with no fields is
;;; a keyword, and `&mut self` is the place that the enum is in. So one that is
;;; handed over to be read from or written to goes as a DYN-BOX, whether it is
;;; to be a trait object or not.

(defun own-function (object key)
  "What the program has of its own for KEY that OBJECT, a struct of its own or
a DYN-BOX, is to be called with first. NIL if it has none."
  (cond ((dyn-box-p object)
         (let* ((type (dyn-box-type object)) (own (and (consp type) (type-impl type key))))
           (and own (lambda (box &rest arguments) (apply own (dyn-receiver box t) arguments)))))
        (t (impl-of object key))))

(defun dyn-beside (object mut)
  "What to pass where a method takes another `Self`, or with MUT a `&mut Self`,
and OBJECT is given: a trait object, of the same type as the receiver."
  (if (dyn-box-p object) (dyn-receiver object mut) object))

(defun dyn-again (box value)
  "VALUE, which a method of what is in BOX gave for a `Self`, as the trait
object that it is."
  (make-dyn-box (dyn-box-type box) value (dyn-box-heap box) (dyn-box-drop box)))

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

(defun register-object-impl (type key function)
  "REGISTER-IMPL, for a trait object of the type descriptor TYPE. What a
program says of every object of a trait comes before what is in one."
  (setf (getf (gethash type *object-impls*) key) function)
  type)

(defun object-iter (object back exact)
  "What is in OBJECT, an object of a trait of yours that has Iterator above it,
as one of our iterators: USER-ITER of what its type was registered with. BACK
and EXACT say that the trait has DoubleEndedIterator and ExactSizeIterator above
it as well."
  (let ((box (and (dyn-box-p object) object))
        (value (dyn-value object)))
    (if (iter-p value)
        value
        (flet ((impl (key)
                 ;; (the type says it: a plain variant of an enum is a keyword)
                 (type-impl (dyn-type object) key)))
          (user-iter (fdefinition (or (impl :iter-next)
                                      (error "~S is no iterator of Rust's." value)))
                     ;; (what is in a box of its own is an enum, and another
                     ;; variant of it may be put there. One that was lent is in
                     ;; its own place, and the box has that)
                     (cond ((null box) object)
                           ((loc-p (dyn-box-value box)) (dyn-box-value box))
                           (t (locative (dyn-box-value box))))
                     :back (and back (fdefinition (impl :iter-back)))
                     :hint (let ((hint (impl :iter-hint)))
                             (and hint
                                  (if box
                                      (lambda (place) (funcall hint (loc-value place)))
                                      (fdefinition hint))))
                     :exact exact)))))

(defun register-impl (type-sym key function)
  "Record that the Rust type named TYPE-SYM has its own FUNCTION for KEY:
:eq, :cmp, :partial-cmp, :clone, :display, :debug, :source, and what else
REGISTRY-KEY names."
  (flet ((put (sym) (setf (getf (get sym 'rust-impls) key) function)))
    (put type-sym)
    (let ((adt (find-adt type-sym)))
      (when adt
        (dolist (v (adt-variants adt))
          (when (variant-sym v) (put (variant-sym v))))))
    type-sym))

(defparameter *described* "description() is deprecated; use Display"
  "What Rust's library says for an error that does not describe itself.")

(defun error-says (object what otherwise)
  "WHAT, a method of Error's, of a `dyn Error`: what its type's own impl says,
or else what the function OTHERWISE gives."
  (let* ((type (dyn-type object))
         (impl (and (consp type) (eq (car type) :adt) (type-impl type what))))
    (if impl (funcall impl (dyn-value object)) (funcall otherwise))))

(defun error-source (object)
  "Error::source for a `dyn Error`"
  (error-says object :source (lambda () :none)))

(defun error-cause (object)
  "Error::cause, which was there before `source` was, and is that if not said"
  (error-says object :cause (lambda () (error-source object))))

(defun error-description (object)
  "Error::description, which was there before an error was to be printed"
  (error-says object :description (lambda () *described*)))

;;; ------------------------------------------------------------------
;;; fmt::Formatter: where an `impl Display` writes, and how it was asked to

(defstruct (rust-formatter (:conc-name formatter-)
                           (:constructor make-formatter (stream &optional spec))
                           (:copier nil))
  stream
  spec)                                 ; plist: :width :fill :align :precision :alternate :plus
                                        ; :zero, and :radix and :upper for {:x?}

(defun option-of (value)
  "NIL becomes None; anything else is wrapped in Some."
  (if value (some value) :none))

;;; A `fmt` may say that it failed, with Err(fmt::Error). Whatever asked for the
;;; text then goes no further: the Err is what a `write!` around it gives, and
;;; where there is none, as in a `format!`, that is a panic.

(defun fmt-give-up ()
  "A `fmt` gave an Err: go back to the `write!` that asked for it, or panic."
  (handler-case (throw 'fmt-failed t)
    (control-error ()                   ; (nobody is waiting for it)
      ;; (the message was put together: it is a String to whoever catches it)
      (panic (to-string (format nil "a formatting trait implementation returned an error ~
                                     when the underlying stream did not: Error"))))))

(defun fmt-checked (result)
  "RESULT is what a `fmt` of the program's gave."
  (when (err-p result) (fmt-give-up)))

(defmacro fmt-tried (form)
  "The Result that FORM gives, or Err(fmt::Error) where a `fmt` that it came to
gave an Err."
  (let ((result (gensym "RESULT")))
    `(let ((,result (catch 'fmt-failed ,form)))
       (if (eq ,result t) (err :fmt-error) ,result))))

(defun text-for-to-string (text)
  "TEXT is what a `catch` of FMT-FAILED gave around the text of a value."
  (if (stringp text)
      text
      (panic (to-string "a Display implementation returned an error unexpectedly: Error"))))

;;; What a program writes to that implements fmt::Write is one more stream of
;;; Lisp's: each piece of the text is handed to its `write_str` as it comes, and
;;; the first Err is the last of it.

(defclass writer-stream (sb-gray:fundamental-character-output-stream)
  ((writer :initarg :writer :reader stream-writer)))

(defun writer-write-str (writer string)
  "WRITER, a struct that implements fmt::Write, is given STRING. => its Result"
  (funcall (or (own-function writer :write-str) (error "~S is nothing that Rust can write to." writer))
           writer string))

(defun writer-write-char (writer char)
  (let ((own (own-function writer :write-char)))
    (if own (funcall own writer char) (writer-write-str writer (string char)))))

(defun lends-writer-p (box)
  "Is what is in BOX, a DYN-BOX, something of the library's that is written to,
and not an enum of the program's with a `write_str`?"
  (not (own-function box :write-str)))

(defmethod sb-gray:stream-write-string ((stream writer-stream) string &optional (start 0) end)
  (fmt-checked (writer-write-str (stream-writer stream)
                                 (if (and (eql start 0) (or (null end) (= end (length string))))
                                     string
                                     (subseq string start end))))
  string)

(defmethod sb-gray:stream-write-char ((stream writer-stream) char)
  (fmt-checked (writer-write-char (stream-writer stream) char))
  char)

(defmethod sb-gray:stream-line-column ((stream writer-stream))
  (declare (ignorable stream))
  nil)

(defun arguments-as-text (arguments)
  "Arguments::as_str: what `format_args!` was given, if that was text and no
more, which is there as the literal that it is in the program."
  (if (simple-string-p arguments) (some arguments) :none))

(defun fmt-write (target control &rest args)
  "write!(target, ...): TARGET is a Formatter, a String, or what else
implements fmt::Write. => Ok(()), or the Err that it gave"
  (typecase target
    (rust-formatter (fmt-tried (progn (apply #'format (formatter-stream target) control args)
                                      (ok nil))))
    (string (with-output-to-string (out target) (apply #'format out control args)) (ok nil))
    ((and dyn-box (satisfies lends-writer-p)) (apply #'fmt-write (dyn-value target) control args))
    (t (let ((own (own-function target :write-fmt)))
         (if own
             (funcall own target (to-string (apply #'format nil control args)))
             (fmt-tried (progn (apply #'format (make-instance 'writer-stream :writer target)
                                      control args)
                               (ok nil))))))))

(defun fmt-write-arguments (target text)
  "Write::write_fmt of TEXT, which is what `format_args!` made."
  (fmt-write target "~A" text))

(defun fmt-write-str (target string)
  (typecase target
    (rust-formatter (fmt-tried (progn (write-string string (formatter-stream target)) (ok nil))))
    (string (push-str target string) (ok nil))
    ((and dyn-box (satisfies lends-writer-p)) (fmt-write-str (dyn-value target) string))
    (t (writer-write-str target string))))

(defun fmt-write-char (target char)
  (typecase target
    (rust-formatter (fmt-tried (progn (write-char char (formatter-stream target)) (ok nil))))
    (string (vector-push-extend char target) (ok nil))
    ((and dyn-box (satisfies lends-writer-p)) (fmt-write-char (dyn-value target) char))
    (t (writer-write-char target char))))

(defun fmt-pad (f string)
  "Formatter::pad: write STRING the way the format spec asked, {:>8} and so on."
  (let ((spec (formatter-spec f)))
    (write-string (format-text string :precision (getf spec :precision) :width (getf spec :width)
                                      :align (getf spec :align) :fill (getf spec :fill))
                  (formatter-stream f))
    (ok nil)))

(defun fmt-pad-integral (f positive prefix digits)
  "Formatter::pad_integral: the DIGITS of a number, set as the braces asked."
  (let ((spec (formatter-spec f)))
    (write-string (pad-number (cond ((not positive) "-") ((getf spec :plus) "+") (t ""))
                              digits
                              (if (getf spec :alternate) prefix "")
                              (getf spec :width) (getf spec :align) (getf spec :fill)
                              (getf spec :zero))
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

(defun format-float (x &key precision plus zero width align fill debug exp upper &allow-other-keys)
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

(defun format-text (string &key precision width align fill &allow-other-keys)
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
      (apply #'format-text text *debug-spec*)
      text))

(defun type-bits (type)
  "How many bits a whole number of TYPE has, :U8 or the like."
  (case type
    ((:isize :usize) 64)
    (t (parse-integer (symbol-name type) :start 1))))

(defun write-own-debug (custom value stream indent)
  "Write VALUE by CUSTOM, the `fmt` of an `impl Debug` of the program's, which
sees what was asked for. Inside something that {:#?} is laying out, each line
that the impl goes on to is set in as far as its first."
  (let ((spec (append (and indent '(:alternate t)) *debug-spec*)))
    (if (and indent (plusp indent))
        (let ((text (with-output-to-string (s)
                      (fmt-checked (funcall custom value (make-formatter s spec))))))
          (loop for c across text
                do (write-char c stream)
                   (when (char= c #\Newline)
                     (dotimes (i indent) (write-char #\Space stream)))))
        (fmt-checked (funcall custom value (make-formatter stream spec))))))

;; a NonZero is the number that it is, and shows as that
(setf (get 'non-zero 'debug-writer)
      (lambda (value type stream indent) (write-debug value (third type) stream indent))
      (get 'non-zero 'shown-as)
      (lambda (value type) (values value (third type))))

(defun shown-as-first (value type)
  "What a struct of the library's shows as that is nothing but what is in it, a
`Wrapping<T>`; and the type of that."
  (let ((field (first (adt-fields (type-adt type)))))
    (values (funcall (field-accessor field) value) (field-type field))))

(defun write-first-debug (value type stream indent)
  (multiple-value-bind (value type) (shown-as-first value type)
    (write-debug value type stream indent)))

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
                    (write-string (apply #'format-int value :alternate (and indent t)
                                         :bits (and (getf *debug-spec* :radix) (type-bits type))
                                         (spec-less *debug-spec* :precision))
                                  stream))
                   (t (format stream "~D" value))))))
      (ecase (car type)
        (:ref (write-debug value (third type) stream indent))
        (:ptr (write-string (debug-padded (pointer-string value (or (raw-size (third type)) 8)))
                            stream))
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
        (:dyn (let ((custom (type-impl type :debug)))
                (cond (custom (write-own-debug custom value stream indent))
                      ((any-type-p type) (write-string "Any { .. }" stream))
                      (t (write-debug (dyn-value value) (dyn-type value) stream indent)))))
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
                 (custom (write-own-debug custom value stream indent))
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

(setf (get :access-error 'debug-writer)
      (lambda (e stream indent)
        (declare (ignore e indent))
        (write-string "AccessError" stream)))

(setf (get :decode-utf16-error 'debug-writer)
      (lambda (half stream indent)
        (write-items stream indent "DecodeUtf16Error" "}"
                     (list (cons "code" (lambda (stream indent)
                                          (declare (ignore indent))
                                          (format stream "~D" half))))
                     :braces t)))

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

(setf (get :panic-hook-info 'display-text)
      (lambda (condition)
        (format nil "panicked:~%~A" (if (typep condition 'rust-panic) (panic-message condition) condition)))
      (get :panic-hook-info 'debug-writer)
      (lambda (condition stream indent)
        (declare (ignore condition))
        (write-items stream indent "PanicHookInfo" "}"
                     (list (cons "payload" (lambda (stream indent)
                                             (declare (ignore indent))
                                             (write-string "Any { .. }" stream))))
                     :braces t :more t)))

(setf (get :type-id 'debug-writer)
      (lambda (id stream indent)
        (declare (ignore indent))
        (format stream "TypeId(0x~(~32,'0x~))" id)))

(setf (get :try-reserve-error 'debug-writer)
      (lambda (kind stream indent)
        (declare (ignore kind))
        (write-items stream indent "TryReserveError" "}"
                     (list (cons "kind" (lambda (stream indent)
                                          (declare (ignore indent))
                                          (write-string "CapacityOverflow" stream))))
                     :braces t)))

(setf (get :from-utf16-error 'debug-writer)
      (lambda (kind stream indent)
        (declare (ignore kind))
        (write-items stream indent "FromUtf16Error" "}"
                     (list (cons "kind" (lambda (stream indent)
                                          (declare (ignore indent))
                                          (write-string "LoneSurrogate" stream))))
                     :braces t)))

(setf (get :try-from-int-error 'debug-writer)
      (lambda (kind stream indent)
        (write-items stream indent "TryFromIntError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (declare (ignore indent))
                                       (write-string (case kind
                                                       (:pos-overflow "PosOverflow")
                                                       (:zero "Zero")
                                                       (t "NegOverflow"))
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
           (laid-out "an error occurred when formatting an argument"))
          ((and (keywordp type) (get type 'display-text))
           (laid-out (funcall (get type 'display-text) value)))
          ((keywordp type)
           (if spec
               (apply #'format-int value (spec-less spec :precision :alternate :radix :upper))
               (format nil "~D" value)))
          ((eq (car type) :iter) (laid-out (iter-shown value)))
          ((member (car type) '(:ref :box))
           (display-string value (if (eq (car type) :ref) (third type) (second type)) spec))
          ((and (eq (car type) :dyn) (not (type-impl type :display)))
           (display-string (dyn-value value) (dyn-type value) spec))
          ((and (member (car type) '(:std :adt)) (get (second type) 'shown-as))
           ;; an Rc shows as what it points to: rt-rc.lisp says which value that is
           (multiple-value-bind (inner inner-type) (funcall (get (second type) 'shown-as) value type)
             (display-string inner inner-type spec)))
          ((and (member (car type) '(:adt :dyn)) (type-impl type :display))
           ;; an `impl Display` of yours: it sees the spec, and decides what to do with it
           (with-output-to-string (s)
             (fmt-checked (funcall (type-impl type :display) value (make-formatter s spec)))))
          (t (laid-out (debug-string value type))))))

(defun number-string (value type how &optional spec)
  "The text of VALUE, of TYPE, by the trait that HOW stands for: :HEX and
:UPPER-HEX, :BINARY, :OCTAL, :EXP and :UPPER-EXP. SPEC is what else the braces
asked for."
  (when (loc-p value) (setf value (loc-value value)))
  (cond ((and (consp type) (member (car type) '(:ref :box)))
         (number-string value (if (eq (car type) :ref) (third type) (second type)) how spec))
        ((and (consp type) (eq (car type) :dyn) (not (type-impl type how)))
         (number-string (dyn-value value) (dyn-type value) how spec))
        ((and (consp type) (eq (car type) :adt) (get (second type) 'shown-as))
         (multiple-value-bind (inner inner-type) (funcall (get (second type) 'shown-as) value type)
           (number-string inner inner-type how spec)))
        ((and (consp type) (type-impl type how)) ; an impl of the program's own
         (with-output-to-string (s)
           (fmt-checked (funcall (type-impl type how) value (make-formatter s spec)))))
        ((member how '(:exp :upper-exp))
         (apply #'format-float value :exp t :upper (eq how :upper-exp) (spec-less spec :alternate)))
        (t (apply #'format-int value
                  :radix (ecase how ((:hex :upper-hex) 16) (:binary 2) (:octal 8))
                  :upper (eq how :upper-hex)
                  :bits (type-bits type)
                  (spec-less spec :precision)))))

(defun fmt-as (value type how f)
  "The `fmt` that VALUE, of TYPE, has of the trait that HOW stands for, given
the Formatter F: it is written there as the braces that F is for asked."
  (let ((spec (formatter-spec f)) (stream (formatter-stream f)))
    (fmt-tried
     (progn
       (case how
         (:display (write-string (display-string value type spec) stream))
         (:debug (let ((*debug-spec* (spec-less spec :alternate)))
                   (write-debug value type stream (and (getf spec :alternate) 0))))
         (t (write-string (number-string value type how spec) stream)))
       (ok nil)))))

;;; ------------------------------------------------------------------
;;; Formatter::debug_struct and the others: a `{:?}` that is put together by
;;; hand. Each writes as it is told, and what a `fmt` in it gave as an Err is
;;; kept for `finish` to give.

(defstruct (debug-builder (:constructor make-debug-builder (formatter kind &optional nameless)) (:copier nil))
  formatter
  kind                                  ; :struct, :tuple, :list, :set or :map
  nameless                              ; true of a tuple that was given no name
  (count 0 :type fixnum)                ; how many are written
  keyed                                 ; true where a key waits for its value
  failed)

(defun debug-builder-opening (kind)
  (ecase kind (:struct " {") (:tuple "(") (:list "[") ((:set :map) "{")))

(defun debug-builder-closing (kind)
  (ecase kind ((:struct :set :map) "}") (:tuple ")") (:list "]")))

(defmacro building ((builder) &body body)
  "Do BODY, which writes a part of what BUILDER puts together: unless a part
before it failed. => BUILDER"
  `(progn
     (unless (debug-builder-failed ,builder)
       (when (catch 'fmt-failed ,@body nil)
         (setf (debug-builder-failed ,builder) t)))
     ,builder))

(defun debug-begin (formatter kind &optional (name ""))
  "What `f.debug_struct(name)` and the like give, for KIND."
  (let ((builder (make-debug-builder formatter kind (string= name ""))))
    (building (builder)
      (write-string name (formatter-stream formatter))
      ;; (a row is in its brackets even with nothing in it; a struct is its name)
      (when (member kind '(:list :set :map))
        (write-string (debug-builder-opening kind) (formatter-stream formatter))))
    builder))

(defun debug-next (builder stream pretty)
  "Get STREAM to where the next part of BUILDER's goes."
  (let ((kind (debug-builder-kind builder)) (first (zerop (debug-builder-count builder))))
    (when (and first (member kind '(:struct :tuple)))
      (write-string (debug-builder-opening kind) stream))
    (cond (pretty (when first (terpri stream))
                  (write-string "    " stream))
          ((not first) (write-string ", " stream))
          ((eq kind :struct) (write-char #\Space stream)))
    (incf (debug-builder-count builder))))

(defun debug-part (builder value type)
  "VALUE, of TYPE, as `{:?}` has it, is what comes next of BUILDER."
  (let* ((formatter (debug-builder-formatter builder))
         (stream (formatter-stream formatter))
         (spec (formatter-spec formatter))
         (*debug-spec* (spec-less spec :alternate)))
    (write-debug value type stream (and (getf spec :alternate) 4))
    (when (getf spec :alternate) (format stream ",~%"))))

(defun debug-builder-pretty (builder)
  (getf (formatter-spec (debug-builder-formatter builder)) :alternate))

(defun debug-builder-stream (builder)
  (formatter-stream (debug-builder-formatter builder)))

(defun debug-field (builder name value type)
  "A field of a struct, by its NAME; or of a tuple, and NAME is NIL."
  (building (builder)
    (debug-next builder (debug-builder-stream builder) (debug-builder-pretty builder))
    (when name (format (debug-builder-stream builder) "~A: " name))
    (debug-part builder value type)))

(defun debug-entry (builder value type) (debug-field builder nil value type))

(defun debug-entries (builder items type)
  "Each of ITEMS, an iterator over values of TYPE, as an entry."
  (do-iter (item items) (debug-field builder nil item type))
  builder)

(defun debug-key (builder key type)
  (building (builder)
    (when (debug-builder-keyed builder)
      (panic "attempted to begin a new map entry without completing the previous one"))
    (let ((stream (debug-builder-stream builder)) (pretty (debug-builder-pretty builder)))
      (debug-next builder stream pretty)
      (let ((*debug-spec* (spec-less (formatter-spec (debug-builder-formatter builder)) :alternate)))
        (write-debug key type stream (and pretty 4)))
      (write-string ": " stream)
      (setf (debug-builder-keyed builder) t))))

(defun debug-value (builder value type)
  (building (builder)
    (unless (debug-builder-keyed builder)
      (panic "attempted to format a map value before its key"))
    (debug-part builder value type)
    (setf (debug-builder-keyed builder) nil)))

(defun debug-map-entry (builder key key-type value value-type)
  (debug-value (debug-key builder key key-type) value value-type))

(defun debug-map-entries (builder items key-type value-type)
  "Each of ITEMS, an iterator over pairs, as a key and its value."
  (do-iter (pair items)
    (debug-map-entry builder (svref pair 0) key-type (svref pair 1) value-type))
  builder)

(defun debug-finish (builder &optional more)
  "The end of what BUILDER puts together; with MORE, `..` says that there is
more of it than is shown. => Ok(()), or the Err that a part of it gave"
  (building (builder)
    (when (debug-builder-keyed builder)
      (panic "attempted to finish a map with a partial entry"))
    (let ((stream (debug-builder-stream builder)) (pretty (debug-builder-pretty builder))
          (kind (debug-builder-kind builder)) (count (debug-builder-count builder)))
      (cond ((and more (plusp count))
             (format stream (cond (pretty "    ..~%") ((eq kind :struct) ", .. ") (t ", .."))))
            (more
             (when (member kind '(:struct :tuple))
               (write-string (debug-builder-opening kind) stream))
             (write-string (if (eq kind :struct) " .. " "..") stream))
            ((and (eq kind :struct) (plusp count) (not pretty)) (write-char #\Space stream))
            ;; (`(1,)` is the tuple of one, where `Name(1)` has a name)
            ((and (eq kind :tuple) (= count 1) (debug-builder-nameless builder) (not pretty))
             (write-char #\, stream)))
      (when (or more (plusp count) (not (member kind '(:struct :tuple))))
        (write-string (debug-builder-closing kind) stream))))
  (if (debug-builder-failed builder) (err :fmt-error) (ok nil)))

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
                     (dolist (field (adt-fields adt)) (setf (field-owner field) adt))
                     (setf (adt-variants adt)
                           (loop for v in variants
                                 for i from 0
                                 collect (destructuring-bind (&key name style sym ctor keyword disc default fields) v
                                           ;; (a record of the runtime's own is whatever enum it is met as,
                                           ;; where that is one of many that were made from a generic one)
                                           (when (and sym (not (and (or params instance-of)
                                                                    (get sym 'runtime-record))))
                                             (setf (get sym 'variant-of) adt))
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

;; (the text is made where `format_args!` is, and is shown as it stands)
(setf (get :fmt-arguments 'debug-writer)
      (lambda (text stream indent)
        (declare (ignore indent))
        (write-string text stream)))
