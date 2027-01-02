;;;; runtime.lisp -- what compiled Rust code calls at run time

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; Panics are conditions. Conditions have restarts. Rust never had it so good.

(define-condition rust-panic (error)
  ((message :initarg :message :reader panic-message)
   ;; What whoever catches it is handed, a `Box<dyn Any + Send>`: this where
   ;; it was raised with a value; or :TEXT for the message, as a `&str`; and
   ;; else the message, as a String. See PANIC-CARRIED.
   (payload :initarg :payload :initform nil :reader panic-payload)
   ;; (`resume_unwind` raises one again: it has been told of)
   (told :initarg :told :initform nil :reader panic-told-p))
  (:report (lambda (c s)
             (format s "thread '~A' panicked:~%~A"
                     (let ((thread sb-thread:*current-thread*))
                       (if (eq thread (sb-thread:main-thread))
                           "main"
                           (or (sb-thread:thread-name thread) "<unnamed>")))
                     (panic-message c)))))

(defun read-value ()
  "Interactive part of a USE-VALUE restart: read a Lisp form and evaluate it."
  (format *query-io* "~&Enter a Lisp form to evaluate and use: ")
  (finish-output *query-io*)
  (list (cl:eval (read *query-io*))))

(defun panic (message &rest format-args)
  "Signal a Rust panic. Callable from Lisp: (rust:panic \"oh no: ~A\" x)."
  (restart-case (error 'rust-panic :message (if format-args
                                                (apply #'format nil message format-args)
                                                message))
    (continue ()
      :report "Ignore the panic and carry on."
      nil)
    (use-value (value)
      :report "Supply a value for the panicking expression to return."
      :interactive read-value
      value)))

;;; What Rust's own message is made of when the program is compiled, a panic
;;; carries as a `&'static str`; and one that was put together, as a String. Here
;;; the first is a call with the text itself in it.

(defun panic-with-text (message)
  "PANIC with a MESSAGE that stands in the program."
  (restart-case (error 'rust-panic :message message :payload :text)
    (continue ()
      :report "Ignore the panic and carry on."
      nil)
    (use-value (value)
      :report "Supply a value for the panicking expression to return."
      :interactive read-value
      value)))

(define-compiler-macro panic (&whole call message &rest format-args)
  (if (and (stringp message) (null format-args)) `(panic-with-text ,message) call))

(define-compiler-macro recoverable-panic (&whole call message type what &optional payload)
  (if (and (stringp message) (null payload)) `(recoverable-panic ,message ,type ,what :text) call))

(defun supplied (value type report)
  "VALUE, which a restart was given in answer to a panic, if it is of the Lisp
type TYPE. One that is not is a TYPE-ERROR, and not the panic over again: a
handler that answered the panic is not asked the same thing twice, and what
it gave is an error of its own. That error offers USE-VALUE in its turn, as
the function REPORT describes it, so a person at the debugger can try again."
  (loop
    (when (typep value type) (return value))
    (setf value (restart-case (error 'type-error :datum value :expected-type type)
                  (use-value (value)
                    :report (lambda (s) (funcall report s))
                    :interactive read-value
                    value)))))

(defun recoverable-panic (message type what &optional payload)
  "Panic, offering to continue with a user-supplied value of Lisp type TYPE.
PAYLOAD is as RUST-PANIC has it."
  (flet ((report (s) (format s "Supply a value to use instead~@[ (~A)~]." what)))
    (supplied (restart-case (error 'rust-panic :message message :payload payload)
                (use-value (value)
                  :report report
                  :interactive read-value
                  value))
              type #'report)))

;;; ------------------------------------------------------------------
;;; Option and Result.  None is the keyword :NONE.

(defstruct (some (:constructor some (value)) (:copier nil)) value)
(defstruct (ok (:constructor ok (value)) (:copier nil)) value)
(defstruct (err (:constructor err (value)) (:copier nil)) value)

(declaim (inline unwrap))
(defun unwrap (opt &optional (type t))
  (if (some-p opt)
      (some-value opt)
      (recoverable-panic "called `Option::unwrap()` on a `None` value" type "in place of the None")))

(defun expect (opt message &optional (type t))
  (if (some-p opt) (some-value opt) (recoverable-panic message type "in place of the None")))

(defun unwrap-result (res debug-fn &optional (type t))
  (if (ok-p res)
      (ok-value res)
      (recoverable-panic (format nil "called `Result::unwrap()` on an `Err` value: ~A"
                                 (funcall debug-fn (err-value res)))
                         type "in place of the Err")))

(defun expect-result (res message debug-fn &optional (type t))
  (if (ok-p res)
      (ok-value res)
      (recoverable-panic (format nil "~A: ~A" message (funcall debug-fn (err-value res)))
                         type "in place of the Err")))

(defun unwrap-err (res debug-fn)
  (if (err-p res)
      (err-value res)
      (recoverable-panic (format nil "called `Result::unwrap_err()` on an `Ok` value: ~A"
                                 (funcall debug-fn (ok-value res)))
                         t "in place of the Ok")))

;;; ------------------------------------------------------------------
;;; Locatives: what `&mut x` becomes when x is not a heap object with identity
;;; (an integer, a bool, an enum...).  A pair of closures over the place.

(defstruct (loc (:constructor make-loc (getter setter)) (:copier nil))
  (getter nil :type function)
  (setter nil :type function))

;;; What every raw pointer is, `*const T` or `*mut T`: see rt-pointers.lisp.
(defstruct (pointer (:constructor nil) (:copier nil)))

(defmethod print-object ((l loc) stream)
  (print-unreadable-object (l stream)
    (format stream "&mut ~S" (ignore-errors (funcall (loc-getter l))))))

(defmacro define-same-place (accessor)
  "Have `(ACCESSOR place)` be the very place that is asked about, for SETF:
ACCESSOR gets at the number in a struct that is that number."
  `(progn
     (define-setf-expander ,accessor (place &environment environment)
       (get-setf-expansion place environment))
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (setf (get ',accessor 'same-place) t))))

(defmacro undefine-same-place (accessor)
  "ACCESSOR is that of a slot from here on: see DEFINE-SAME-PLACE."
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (remprop ',accessor 'same-place)
     (sb-int:clear-info :setf :expander ',accessor)))

(defmacro locative (place)
  "A first-class mutable reference to PLACE (any SETF-able form)."
  (let ((v (gensym "V")))
    `(make-loc (lambda () ,place) (lambda (,v) (setf ,place ,v)))))

(declaim (inline loc-value (setf loc-value)))
(defun loc-value (l) (funcall (loc-getter l)))
(defun (setf loc-value) (value l) (funcall (loc-setter l) value) value)

;;; ------------------------------------------------------------------
;;; What the methods of Option and Result are, where one is more than the
;;; compiler writes out where it is called. A PLACE is a locative to the
;;; Option that a `&mut self` method changes.

(defun option-map (o f) (if (some-p o) (some (funcall f (some-value o))) :none))
(defun option-and-then (o f) (if (some-p o) (funcall f (some-value o)) :none))
(defun unwrap-or (o default) (if (some-p o) (some-value o) default))
(defun option-take (place) (prog1 (loc-value place) (setf (loc-value place) :none)))
(defun option-replace (place value) (prog1 (loc-value place) (setf (loc-value place) (some value))))
(defun option-as-mut (place container)
  (let ((o (loc-value place)))
    (if (some-p o)
        (some (if container (some-value o) (locative (some-value o))))
        :none)))

(defun option-insert (place value container &optional how)
  "Option::insert: put VALUE into the option at PLACE, whatever was there, and
give back the `&mut` to it: the value itself when it is a CONTAINER. What was
there is dropped, as HOW says of the option: see DROP-AS."
  (let ((o (some value)))
    (drop-as (loc-value place) how)
    (setf (loc-value place) o)
    (if container value (locative (some-value o)))))

(defun option-get-or-insert (place make container)
  "Option::get_or_insert_with: when the option at PLACE is empty, fill it with
what MAKE returns. Either way, give back the `&mut` to what is in it."
  (let ((o (loc-value place)))
    (when (eq o :none)
      (setf o (some (funcall make))
            (loc-value place) o))
    (if container (some-value o) (locative (some-value o)))))

(defun option-transpose (o)
  "Option<Result<T, E>> to Result<Option<T>, E>."
  (cond ((eq o :none) (ok :none))
        ((ok-p (some-value o)) (ok (some (ok-value (some-value o)))))
        (t (some-value o))))

(defun result-transpose (r)
  "Result<Option<T>, E> to Option<Result<T, E>>."
  (cond ((err-p r) (some r))
        ((eq (ok-value r) :none) :none)
        (t (some (ok (some-value (ok-value r)))))))

;;; ------------------------------------------------------------------
;;; Integers.  Debug-build semantics: overflow panics -- with a WRAP restart
;;; that carries on with what a release build would have computed.
;;;
;;; These are inline, and written so that what the Lisp compiler makes of
;;; them, for numbers whose types it was told, is arithmetic on machine words:
;;; a sum that is cut to 64 bits is one instruction, where the whole sum, of
;;; 65 bits, is a bignum to make and to look at.

(declaim (inline wrap-int int-rotate))

(defun wrap-int (value bits signed)
  (let ((m (ldb (byte bits 0) value)))
    (if (and signed (logbitp (1- bits) m)) (- m (ash 1 bits)) m)))

(defun int-rotate (value n bits signed)
  "VALUE rotated left by N bits (right, when N is negative) in a BITS-bit word."
  (let ((x (ldb (byte bits 0) value)) (n (mod n bits)))
    (wrap-int (logior (ash x n) (ash x (- n bits))) bits signed)))

(defun int-swap-bytes (value bits signed)
  (let ((x (ldb (byte bits 0) value)) (result 0))
    (dotimes (i (floor bits 8))
      (setf result (logior (ash result 8) (ldb (byte 8 (* 8 i)) x))))
    (wrap-int result bits signed)))

(defun int-to-bytes (value count big-end)
  "to_be_bytes and to_le_bytes: the COUNT bytes of VALUE as an array, the highest of
them first where BIG-END, and otherwise the lowest, which is how this machine keeps them."
  (let ((bytes (make-array count)))
    (dotimes (i count bytes)
      (setf (aref bytes (if big-end (- count i 1) i)) (ldb (byte 8 (* 8 i)) value)))))

(defun int-from-bytes (bytes bits signed big-end)
  "from_be_bytes and from_le_bytes: the integer of BITS bits that the array BYTES spells."
  (let ((count (length bytes)) (value 0))
    (dotimes (i count (wrap-int value bits signed))
      (setf value (logior value (ash (aref bytes (if big-end (- count i 1) i)) (* 8 i)))))))

(defun int-reverse-bits (value bits signed)
  (let ((x (ldb (byte bits 0) value)) (result 0))
    (dotimes (i bits)
      (setf result (logior (ash result 1) (ldb (byte 1 i) x))))
    (wrap-int result bits signed)))

(defmacro wrap-signed (bits form)
  `(sb-c::mask-signed-field ,bits ,form))

(defun arith-overflow (what value bits signed)
  (restart-case (error 'rust-panic :message (format nil "attempt to ~A with overflow" what)
                                   :payload :text)
    (wrap ()
      :report (lambda (s) (format s "Wrap around, as a release build would (giving ~D)."
                                  (wrap-int value bits signed)))
      (wrap-int value bits signed))
    (use-value (v)
      :report "Supply a value to use instead."
      :interactive read-value
      v)))

(defun divide-by-zero (what)
  (recoverable-panic (if (string= what "divide")
                         "attempt to divide by zero"
                         "attempt to calculate the remainder with a divisor of zero")
                     'integer "as the result" :text))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun int-symbol (type-name suffix)
    (intern (format nil "~A~A" type-name suffix) :clrust.runtime)))

(defmacro define-int-ops (name bits signed)
  (let* ((type (if signed `(signed-byte ,bits) `(unsigned-byte ,bits)))
         (min (if signed (- (ash 1 (1- bits))) 0))
         (word (= bits 64))             ; what does not fit is not a machine word
         (half (if signed '(signed-byte 32) '(unsigned-byte 32))))
    (flet ((op (suffix) (int-symbol name suffix))
           (overflow (what value)
             ;; (what a restart gives is of the type, or that is said there)
             `(the ,type (arith-overflow ,what ,value ,bits ,signed)))
           (cut (form)
             (if signed `(wrap-signed ,bits ,form) `(ldb (byte ,bits 0) ,form))))
      `(progn
         (declaim (inline ,(op "+") ,(op "-") ,(op "*") ,(op "/") ,(op "-REM") ,(op "-NEG")
                          ,(op "<<") ,(op ">>")))
         (defun ,(op "+") (a b)
           (declare (type ,type a b))
           ,(cond ((not word)
                   `(let ((r (+ a b)))
                      (if (typep r ',type) r ,(overflow "add" 'r))))
                  (signed
                   ;; it overflowed if the sum is of another sign than both
                   `(let ((r ,(cut '(+ a b))))
                      (if (minusp (logand (logxor a r) (logxor b r))) ,(overflow "add" '(+ a b)) r)))
                  (t
                   ;; ... or, unsigned, if it came out below what was added to
                   `(let ((r ,(cut '(+ a b))))
                      (if (< r a) ,(overflow "add" '(+ a b)) r)))))
         (defun ,(op "-") (a b)
           (declare (type ,type a b))
           ,(cond ((not word)
                   `(let ((r (- a b)))
                      (if (typep r ',type) r ,(overflow "subtract" 'r))))
                  (signed
                   `(let ((r ,(cut '(- a b))))
                      (if (minusp (logand (logxor a b) (logxor a r))) ,(overflow "subtract" '(- a b)) r)))
                  (t
                   `(if (< a b) ,(overflow "subtract" '(- a b)) ,(cut '(- a b))))))
         (defun ,(op "*") (a b)
           (declare (type ,type a b))
           ,(if word
                ;; the product of two numbers of 32 bits is one of 64
                `(if (and (typep a ',half) (typep b ',half))
                     (* a b)
                     (let ((r (* a b)))
                       (if (typep r ',type) r ,(overflow "multiply" 'r))))
                `(let ((r (* a b)))
                   (if (typep r ',type) r ,(overflow "multiply" 'r)))))
         (defun ,(op "/") (a b)
           (declare (type ,type a b))
           (cond ((zerop b) (divide-by-zero "divide"))
                 ,@(when signed
                     `(((and (= b -1) (= a ,min)) (arith-overflow "divide" ,(- min) ,bits t))))
                 (t (values (truncate a b)))))
         (defun ,(op "-REM") (a b)
           (declare (type ,type a b))
           (cond ((zerop b) (divide-by-zero "rem"))
                 ,@(when signed
                     `(((and (= b -1) (= a ,min)) (arith-overflow "calculate the remainder" 0 ,bits t))))
                 (t (rem a b))))
         (defun ,(op "-NEG") (a)
           (declare (type ,type a))
           ,(if signed
                `(if (> a ,min) (- a) ,(overflow "negate" '(- a)))
                `(let ((r (- a)))
                   (if (typep r ',type) r ,(overflow "negate" 'r)))))
         (defun ,(op "<<") (a n)
           (declare (type ,type a) (type integer n))
           (if (< -1 n ,bits)
               ,(cut '(ash a n))
               ,(overflow "shift left" 0)))
         (defun ,(op ">>") (a n)
           (declare (type ,type a) (type integer n))
           (if (< -1 n ,bits)
               (ash a (- n))
               ,(overflow "shift right" 0)))))))

(define-int-ops "I8" 8 t)     (define-int-ops "U8" 8 nil)
(define-int-ops "I16" 16 t)   (define-int-ops "U16" 16 nil)
(define-int-ops "I32" 32 t)   (define-int-ops "U32" 32 nil)
(define-int-ops "I64" 64 t)   (define-int-ops "U64" 64 nil)
(define-int-ops "I128" 128 t) (define-int-ops "U128" 128 nil)
(define-int-ops "ISIZE" 64 t) (define-int-ops "USIZE" 64 nil)

(defun saturate (value bits signed)
  (let ((lo (if signed (- (ash 1 (1- bits))) 0))
        (hi (if signed (1- (ash 1 (1- bits))) (1- (ash 1 bits)))))
    (max lo (min hi value))))

(defun checked (value bits signed)
  "Some(value) if it fits, else None."
  (if (= value (wrap-int value bits signed)) (some value) :none))

;;; Powers. One function knows whether a power fits, and each of the methods asks it:
;;; `pow`, which panics where it does not, and the three that say what they do instead.

(defun int-power (base exp bits signed)
  "BASE to the power EXP, where an integer of BITS bits holds that; and NIL where none
does, which is found without working out a number that may have no end of digits."
  (cond ((zerop exp) 1)
        ((<= -1 base 1) (if (and (minusp base) (evenp exp)) 1 base))
        ((>= exp bits) nil)             ; two to the BITS is too much, and this is no less
        (t (let ((power (expt base exp)))
             (and (= power (wrap-int power bits signed)) power)))))

(defun int-wrapping-pow (base exp bits signed)
  "wrapping_pow, and `pow` in a release build: the low BITS bits of BASE to the power EXP."
  (let ((result 1) (square (ldb (byte bits 0) base)))
    (loop until (zerop exp)
          do (when (oddp exp) (setf result (ldb (byte bits 0) (* result square))))
             (setf exp (ash exp -1)
                   square (ldb (byte bits 0) (* square square))))
    (wrap-int result bits signed)))

(defun int-pow (base exp bits signed)
  (or (int-power base exp bits signed)
      (arith-overflow "exponentiate" (int-wrapping-pow base exp bits signed) bits signed)))

(defun int-checked-pow (base exp bits signed)
  (let ((power (int-power base exp bits signed)))
    (if power (some power) :none)))

(defun int-saturating-pow (base exp bits signed)
  "The power, or the end of the type that it went beyond."
  (or (int-power base exp bits signed)
      (cond ((not signed) (1- (ash 1 bits)))
            ((and (minusp base) (oddp exp)) (- (ash 1 (1- bits))))
            (t (1- (ash 1 (1- bits)))))))

;;; What Rust will not work out at all, whatever the build: these panic in its words.

(defun int-ilog2 (n)
  (if (plusp n)
      (1- (integer-length n))
      (recoverable-panic "argument of integer logarithm must be positive"
                         '(unsigned-byte 32) "as the logarithm")))

(defun int-ilog10 (n)
  (if (plusp n)
      (loop for power = 10 then (* power 10)
            for log from 0
            until (> power n)
            finally (return log))
      (recoverable-panic "argument of integer logarithm must be positive"
                         '(unsigned-byte 32) "as the logarithm")))

(defun int-isqrt (n)
  (if (minusp n)
      (recoverable-panic "argument of integer square root cannot be negative"
                         'integer "as the root")
      (isqrt n)))

(defun int-clamp-ends (low high)
  (panic (format nil "min > max. min = ~D, max = ~D" low high)))

(declaim (inline int-clamp))
(defun int-clamp (x low high)
  "n.clamp(low, high): N, or the end of the two that it is beyond. Ends that are the
wrong way round are a panic."
  (when (> low high) (int-clamp-ends low high))
  (max low (min high x)))

;;; What the C library works out, which is where Rust gets these too: so the last digit is
;;; the same. A float of each kind has a function of its own there, with an `f` after its
;;; name, and each kind is given to its own: an f32 that was worked on as an f64 and rounded
;;; again is not always the f32 that Rust has. The library also has an answer where Lisp's
;;; own functions have none of the kind, or none at all: NaN for the logarithm of a number
;;; below nought, where Lisp has a complex number. These are inline, so that where the Lisp
;;; compiler knows the kind of float, there is nothing but the call.
(macrolet ((define (name c-name &optional (arguments '(x)))
             (flet ((call (c-name type)
                      `(sb-alien:alien-funcall
                        (sb-alien:extern-alien
                         ,c-name (function ,type ,@(mapcar (constantly type) arguments)))
                        ,@arguments)))
               `(progn
                  (declaim (inline ,name))
                  (defun ,name ,arguments
                    (etypecase ,(first arguments)
                      (double-float ,(call c-name 'double-float))
                      (single-float ,(call (concatenate 'string c-name "f") 'single-float))))))))
  (define float-sin "sin") (define float-cos "cos") (define float-tan "tan")
  (define float-asin "asin") (define float-acos "acos") (define float-atan "atan")
  (define float-sinh "sinh") (define float-cosh "cosh") (define float-tanh "tanh")
  (define float-asinh "asinh") (define float-acosh "acosh")
  (define float-exponential "exp") (define float-exp2 "exp2") (define float-expm1 "expm1")
  (define float-ln "log") (define float-log2 "log2") (define float-log10 "log10")
  (define float-log1p "log1p") (define float-near-cbrt "cbrt")
  ;; to the nearest whole number, and a half goes away from nought
  (define float-round "round")
  (define float-atan2 "atan2" (y x))
  (define float-powf "pow" (x y))
  (define float-hypot "hypot" (x y))
  ;; Rust's % on floats: what is left of X when Y has been taken from it a whole number of
  ;; times, with nothing rounded. It has the sign of X, and it is NaN where there is none.
  (define float-rem "fmod" (x y))
  ;; x * y + z, rounded once
  (define float-mul-add "fma" (x y z)))

;;; A program that rustc makes has the system's cube root on macOS, and on Linux one of
;;; Rust's own. That one is rounded as a sum is: of all floats it is the nearest to what it
;;; should be. The C library's is off by the last digit there for every other f64, and near
;;; enough to start from. For an f32 the two are the same.

#+linux
(declaim (ftype (function (double-float) (values double-float &optional)) rounded-cbrt))
#+linux
(defun rounded-cbrt (x)
  "The cube root of X, an f64 that is neither nought nor beyond all numbers."
  ;; (far from 1 the squares and cubes below would leave the range of a float)
  (let ((scale (cond ((< (abs x) 1d-200) (scale-float 1d0 200))
                     ((> (abs x) 1d200) (scale-float 1d0 -200))
                     (t 1d0))))
    (declare (type double-float scale))
    (let* ((x (* x scale scale scale))
           (y (float-near-cbrt x))
           ;; y * y is SQUARE and what was rounded off it, and so for CUBE: what Y
           ;; cubed is short of X is then known to twice the digits of a float
           (square (* y y))
           (off-square (float-mul-add y y (- square)))
           (cube (* square y))
           (off-cube (float-mul-add square y (- cube)))
           (short (- (- x cube) off-cube (* off-square y))))
      (declare (type double-float x y square off-square cube off-cube short))
      (/ (+ y (/ short (* 3d0 square))) scale))))

(declaim (inline float-cbrt))
(defun float-cbrt (x)
  "f.cbrt()"
  #-linux (float-near-cbrt x)
  #+linux
  (etypecase x
    (double-float (if (or (zerop x) (sb-ext:float-nan-p x) (sb-ext:float-infinity-p x))
                      x
                      (rounded-cbrt x)))
    (single-float (float-near-cbrt x))))

(declaim (inline float-atanh))
(defun float-atanh (x)
  "f.atanh(), which Rust does not ask the C library for: this is the sum that it does."
  (etypecase x
    (double-float (* 0.5d0 (float-log1p (/ (* 2d0 x) (- 1d0 x)))))
    (single-float (* 0.5f0 (float-log1p (/ (* 2f0 x) (- 1f0 x)))))))

(defun float-powi (x n)
  "f.powi(n): X multiplied by itself, in the order that Rust does it and in a float of
X's own kind, so that the last digit is Rust's too. A power below nought is one over the
power above it."
  (declare (type (signed-byte 32) n))
  (macrolet ((power (type)
               `(let ((x x) (result (coerce 1 ',type)) (k (abs n)))
                  (declare (type ,type x result) (type (unsigned-byte 32) k))
                  (loop (when (oddp k) (setf result (* result x)))
                        (setf k (ash k -1))
                        (when (zerop k) (return))
                        (setf x (* x x)))
                  (if (minusp n) (/ result) result))))
    (etypecase x
      (double-float (power double-float))
      (single-float (power single-float)))))

(defun double-float-bits (x)
  "f64::to_bits: the 64 bits of X, as a whole number."
  (logior (ash (ldb (byte 32 0) (sb-kernel:double-float-high-bits x)) 32)
          (sb-kernel:double-float-low-bits x)))

(defun double-float-of-bits (bits)
  "f64::from_bits: the float that the 64 BITS spell."
  (sb-kernel:make-double-float (wrap-int (ash bits -32) 32 t) (ldb (byte 32 0) bits)))

(defun float-copysign (x y)
  "X with the sign of Y: of their bits, so that a NaN has one to give and to take."
  (let ((negative (minusp (float-sign y))))
    (flet ((signed (high) (if negative (logior high (- (ash 1 31))) (logand high #x7fffffff))))
      (etypecase x
        (double-float (sb-kernel:make-double-float (signed (sb-kernel:double-float-high-bits x))
                                                   (sb-kernel:double-float-low-bits x)))
        (single-float (sb-kernel:make-single-float (signed (sb-kernel:single-float-bits x))))))))

(defun float-midpoint (a b)
  "The middle of A and B, as Rust works it out: of two f32s, in an f64, where their sum
always fits; of two f64s, by halving each first where their sum might not fit."
  (etypecase a
    (single-float (coerce (/ (+ (coerce a 'double-float) (coerce b 'double-float)) 2) 'single-float))
    (double-float (let ((most (/ most-positive-double-float 2)))
                    (if (and (<= (abs a) most) (<= (abs b) most))
                        (/ (+ a b) 2)
                        (+ (/ a 2) (/ b 2)))))))

;;; What the methods of a float are, where Lisp has no function that does the same.

(defun float-rem-euclid (a b)
  "f.rem_euclid(g): the remainder that is not below nought."
  (let ((r (float-rem a b)))
    (if (minusp r) (+ r (abs b)) r)))

(defun float-div-euclid (a b)
  "f.div_euclid(g): how many times G goes, to leave such a remainder."
  (let ((q (ftruncate (/ a b))))
    (cond ((not (minusp (float-rem a b))) q)
          ((plusp b) (- q 1))
          (t (+ q 1)))))

(defun invalid-nan (x)
  "What the square root of a number below nought is: the NaN of X's kind that this machine
gives where it can give no number, which is what dividing nought by nought gives as well.
\(It is called, so that the Lisp compiler does not try the division itself.)"
  (/ (float 0 x) (float 0 x)))
;; (inline, so that where the Lisp compiler knows the kind of float, the root is one instruction)
(declaim (inline float-sqrt))
(defun float-sqrt (x) (if (minusp x) (invalid-nan x) (sqrt x)))

(declaim (inline float-signum float-min float-max))
(defun float-signum (x)
  "f.signum(): one with the sign of X, which a nought has as well; and of NaN, NaN."
  (cond ((not (sb-ext:float-nan-p x)) (float-sign x))
        ((typep x 'double-float) (sb-kernel:make-double-float #x7ff80000 0))
        (t (sb-kernel:make-single-float #x7fc00000))))

;;; The smaller and the larger of two floats, as Rust has them: NaN is not a number to be
;;; either, so the other one is given, and NaN only where both are. Of a nought and a
;;; negative nought Rust lets either be given; here the negative one is the smaller.
(defun float-min (a b)
  (cond ((sb-ext:float-nan-p a) b)
        ((sb-ext:float-nan-p b) a)
        ((< a b) a)
        ((< b a) b)
        ((minusp (float-sign a)) a)
        (t b)))
(defun float-max (a b)
  (cond ((sb-ext:float-nan-p a) b)
        ((sb-ext:float-nan-p b) a)
        ((> a b) a)
        ((> b a) b)
        ((plusp (float-sign a)) a)
        (t b)))

(defun float-clamp (x low high)
  "f.clamp(low, high): X, or the end of the two that it is beyond. NaN is beyond neither,
and ends that are the wrong way round, or are not numbers, are a panic."
  (unless (<= low high)
    (panic (format nil "min > max, or either was NaN. min = ~A, max = ~A"
                   (debug-float low) (debug-float high))))
  (cond ((< x low) low)
        ((> x high) high)
        (t x)))

(defun float-to-int (x bits signed)
  "Rust `as` semantics: truncate toward zero, saturate, NaN becomes 0."
  (cond ((sb-ext:float-nan-p x) 0)
        ((sb-ext:float-infinity-p x) (saturate (if (plusp x) (ash 1 200) (- (ash 1 200))) bits signed))
        (t (saturate (truncate x) bits signed))))

(defun float-to-int-unchecked (x bits signed)
  "f.to_int_unchecked(): the whole part of X, when an integer of BITS bits
holds it. When none does, or X is NaN, Rust promises nothing at all. What
comes back then is what the code rustc makes gives on this kind of machine:
the answer of its float-to-integer instruction, cut down to BITS."
  (let ((whole (and (not (sb-ext:float-nan-p x)) (not (sb-ext:float-infinity-p x))
                    (truncate x))))
    (cond ((and whole (= whole (wrap-int whole bits signed))) whole)
          ;; (for 128 bits there is no instruction, and what is called there stops at the ends)
          ((and (< bits 128) (member :x86-64 *features*))
           ;; cvttss2si: to a signed 32 or 64 bits, and the lowest of those
           ;; for anything that does not fit
           (let ((wide (if (or (<= bits 16) (and signed (= bits 32))) 32 (max 64 bits))))
             (wrap-int (if (and whole (= whole (wrap-int whole wide t)))
                           whole
                           (- (ash 1 (1- wide))))
                       bits signed)))
          (t
           ;; fcvtzu, fcvtzs: to 32 or 64 bits, stopping at the ends, 0 for NaN
           (let ((wide (if (<= bits 32) 32 (max 64 bits))))
             (wrap-int (float-to-int x wide signed) bits signed))))))

;;; ------------------------------------------------------------------
;;; Strings.  A Rust `String` is an adjustable Lisp string with a fill
;;; pointer; a `&str` is any Lisp string.

(defun new-string (&optional (capacity 16))
  (make-array (max capacity 1) :element-type 'character :adjustable t :fill-pointer 0))

(defun to-string (s)
  "An owned, growable copy of the string S."
  (let ((r (make-array (max 8 (length s)) :element-type 'character :adjustable t
                                          :fill-pointer (length s))))
    (replace r s)
    r))

(defvar *args* nil
  "What std::env::args() yields: a list of strings, the program's name and
then its arguments. NIL means the command line of this Lisp process, which is
right for an executable that `clrust build` made; `clrust run FILE ARGS...`
binds it to FILE and ARGS. Bind it yourself to call a Rust function that
reads its arguments.")

;; std::hint::black_box: what it is given, which the Lisp compiler can know
;; nothing of, as it is called and not built in. That is all it is for: so
;; that what is timed is worked out when the program runs, and not before.
(declaim (notinline black-box))
(defun black-box (x) x)

(defun program-args ()
  "The arguments, as the Strings that std::env::args() hands out."
  (mapcar #'to-string (or *args* sb-ext:*posix-argv*)))

(defmacro with-rust-floats (&body body)
  "Run BODY with IEEE semantics, as Rust has them: float operations never
trap, so 1.0/0.0 is inf and 0.0/0.0 is NaN.

This is SB-INT:WITH-FLOAT-TRAPS-MASKED, which it does no more than, except
where the traps are off already: as they are in whatever a Rust function
calls. There it only looks, which costs a sixth of what setting them does, and
a small function that works on floats is called often."
  (let* ((traps (sb-vm::float-trap-mask '(:overflow :invalid :divide-by-zero :inexact)))
         (enabled (dpb traps sb-vm:float-traps-byte 0))
         ;; (with the traps go the notes of what has happened, which stay as they were)
         (ours (logior enabled (dpb traps sb-vm:float-sticky-bits 0)))
         (modes (gensym "MODES"))
         (trapping (gensym "TRAPPING")))
    `(let* ((,modes (sb-vm:floating-point-modes))
            (,trapping (logtest ,modes ,enabled)))
       (unwind-protect
            (progn (when ,trapping
                     (setf (sb-vm:floating-point-modes) (logandc2 ,modes ,ours)))
                   ,@body)
         (when ,trapping
           (setf (sb-vm:floating-point-modes)
                 (logior (logand ,modes ,ours)
                         (logandc2 (sb-vm:floating-point-modes) ,ours))))))))

;;; What the Lisp compiler knows of floats is true of Lisp's, where an
;;; operation that has no number for an answer signals an error. So it reasons
;;; that a float divided by itself is 1, that one taken from itself is 0, and
;;; that a float which is not below another is at or above it; and it settles
;;; a test when the program is compiled wherever such reasoning can. Under
;;; WITH-RUST-FLOATS none of that holds: 0.0 / 0.0 and inf - inf are NaN, and a
;;; NaN is neither below anything nor at or above it. So a Rust program's
;;; floats keep three things from the compiler: an infinity or a NaN is never
;;; a constant that it can see, a division is the machine's and not one that it
;;; may reason about, and it is told of `<`, `<=`, `>` and `>=` only when it
;;; has done reasoning.

(macrolet ((define (name type value doc)
             `(progn (sb-ext:defglobal ,name ,value ,doc)
                     (declaim (type ,type ,name)))))
  (define +f64-infinity+ double-float sb-ext:double-float-positive-infinity
    "f64::INFINITY, which the Lisp compiler knows only as a double-float.")
  (define +f64-neg-infinity+ double-float sb-ext:double-float-negative-infinity
    "f64::NEG_INFINITY, likewise.")
  (define +f64-nan+ double-float (sb-kernel:make-double-float #x7ff80000 0)
    "f64::NAN, likewise.")
  (define +f32-infinity+ single-float sb-ext:single-float-positive-infinity
    "f32::INFINITY, which the Lisp compiler knows only as a single-float.")
  (define +f32-neg-infinity+ single-float sb-ext:single-float-negative-infinity
    "f32::NEG_INFINITY, likewise.")
  (define +f32-nan+ single-float (sb-kernel:make-single-float #x7fc00000)
    "f32::NAN, likewise."))

(defun float-constant-form (x)
  "A form for the constant X in compiled code: X, unless it is a float that is
an infinity or a NaN, which the Lisp compiler is not to see as a constant."
  (let ((double (typep x 'double-float)))
    (cond ((not (floatp x)) x)
          ((sb-ext:float-nan-p x) (if double '+f64-nan+ '+f32-nan+))
          ((not (sb-ext:float-infinity-p x)) x)
          ((plusp x) (if double '+f64-infinity+ '+f32-infinity+))
          (t (if double '+f64-neg-infinity+ '+f32-neg-infinity+)))))

;;; `/` of two f64s, and of two f32s: the machine's instruction and no more,
;;; as Lisp's `/` is. But of Lisp's the compiler reasons that x / x is 1, and
;;; so that the quotient of a nought by itself is not NaN; of this one it knows
;;; only what kind of float comes back.
;;; (Each is written out, and not by a MACROLET: within one, what is kept of a
;;; function to compile it inline is walked through, and %PRIMITIVE is no form
;;; that the walker knows.)
(declaim (inline f64/ f32/))
(defun f64/ (a b)
  (declare (type double-float a b))
  (sb-ext:truly-the double-float (sb-sys:%primitive sb-vm:://double-float a b)))
(defun f32/ (a b)
  (declare (type single-float a b))
  (sb-ext:truly-the single-float (sb-sys:%primitive sb-vm:://single-float a b)))

;;; `<`, `<=`, `>` and `>=` of floats. Each is the Lisp function of that name,
;;; and compiles to the same instruction; but the compiler is told so only
;;; after its last look at what the tests of a function leave known, which is
;;; where it would decide that `x < 0.5` holds because `x >= 0.5` did not.
(sb-c:defknown (float< float<= float> float>=) (t t) boolean
    (sb-c:movable sb-c:flushable) :overwrite-fndb-silently t)

(macrolet ((define (name lisp)
             `(progn
                (defun ,name (a b) (,lisp a b))
                (sb-c:deftransform ,name ((a b) (t t) * :node node)
                  (sb-c::delay-ir1-transform node :ir1-phases)
                  '(,lisp a b)))))
  (define float< <) (define float<= <=) (define float> >) (define float>= >=))

(defmacro fmt (control &rest args)
  "format!(): FORMAT into a fresh Rust String."
  (let ((s (gensym "S")) (out (gensym "OUT")))
    `(let ((,s (new-string)))
       (with-output-to-string (,out ,s) (format ,out ,control ,@args))
       ,s)))

(defun push-str (s x)
  (declare (type string s x))
  (loop for c across x do (vector-push-extend c s))
  nil)

(defun str-concat (a b)
  "String + &str: consumes (reuses) A."
  (push-str a b)
  a)

(declaim (inline char-width))
(defun char-width (c)
  "How many bytes C takes in UTF-8."
  (let ((code (char-code c)))
    (cond ((< code #x80) 1) ((< code #x800) 2) ((< code #x10000) 3) (t 4))))

;;; A String is a vector that can grow, and Lisp asks where its characters are
;;; each time that one is read. What goes through a text from end to end asks
;;; once: BODY is compiled for each way that SBCL keeps characters.
(defmacro with-characters ((data start end) (s &optional (from 0) to) &body body)
  "Run BODY with DATA the simple string that S keeps its characters in, and
those of S from FROM to TO, or to its end, in it from START to END."
  `(sb-kernel:with-array-data ((,data ,s) (,start ,from) (,end ,to) :check-fill-pointer t)
     (declare (type (mod ,(1- array-dimension-limit)) ,start ,end) (ignorable ,start ,end))
     (etypecase ,data
       ((simple-array character (*)) ,@body)
       (simple-base-string ,@body)
       (string ,@body))))

(defun width-in-utf8 (s from to)
  "How many bytes the characters of S from FROM to TO take in UTF-8."
  (declare (type string s))
  (let ((n 0))
    (declare (type fixnum n))
    (with-characters (data at end) (s from to)
      (loop for i of-type fixnum from at below end
            do (incf n (char-width (char data i)))))
    n))

(defun str-len (s)
  "Length in UTF-8 bytes, as Rust counts."
  (width-in-utf8 s 0 nil))

;;; Rust indexes strings by byte; Lisp by character. Positions cross the
;;; boundary through these two.

(defun byte-offset (s char-index)
  "The byte offset of the character at CHAR-INDEX."
  (width-in-utf8 s 0 char-index))

(defun char-boundary (s offset)
  "The index of the character that starts at byte OFFSET of S, and the length
of S for the offset just past its end. NIL for an offset that is inside a
character, or further on than that."
  (declare (type string s))
  (let ((n 0))
    (declare (type fixnum n))
    (dotimes (i (length s) (and (= n offset) (length s)))
      (when (= n offset) (return i))
      (incf n (char-width (char s i)))
      (when (> n offset) (return nil)))))

(defun str-slice-fail (s begin end)
  "What the library's `slice_error_fail` says of the bytes BEGIN..END of S,
which S has not got, or which would cut a character in two."
  (let ((len (str-len s)))
    (flet ((inside (offset which)
             (let ((at 0))
               (loop for ch across s
                     for past = (+ at (char-width ch))
                     do (when (< at offset past)
                          (panic (format nil "~A byte index ~D is not a char boundary; it is inside ~
                                              ~A (bytes ~D..~D of string)"
                                         which offset (debug-string ch :char) at past)))
                        (setf at past)))))
      (cond ((> begin len)
             (panic (format nil "start byte index ~D is out of bounds for string of length ~D"
                            begin len)))
            ((> end len)
             (panic (format nil "end byte index ~D is out of bounds for string of length ~D"
                            end len)))
            ((> begin end)
             (panic (format nil "byte range starts at ~D but ends at ~D" begin end))))
      (inside begin "start")
      (inside end "end")
      ;; (`text[..=n]` for the n that is the length of the text)
      (panic (format nil "end byte index ~D is out of bounds for string of length ~D" end len)))))

(defun char-index (s offset)
  "The index of the character that starts at byte OFFSET of S; the length of
S for the offset just past its end. Where no character starts there, what
`text[offset..]` says."
  (or (char-boundary s offset)
      (str-slice-fail s offset (str-len s))))

(defun str-slice-bounds (s start end last)
  "Where `text[start..end]` is in S => (values from to), in characters. START
and END are in bytes, and either may be NIL for an end that was left out.
With LAST, END is the last byte wanted: `text[start..=end]`."
  (let* ((len (str-len s))
         (start (or start 0))
         (end (or end len)))
    (when last
      (if (< end len)
          (incf end)
          (str-slice-fail s start end)))
    (unless (<= start end len)
      (str-slice-fail s start end))
    (if (= len (length s))              ; all ASCII: bytes are characters
        (values start end)
        (let ((from (char-boundary s start)) (to (char-boundary s end)))
          (unless (and from to) (str-slice-fail s start end))
          (values from to)))))

(defun str-slice (s start end &optional last)
  "`text[start..end]`, to be read: a copy of that part of S, which is a
simple string and the faster for it. Nothing can change S while a `&str` is
out, so a copy is all that the part of it can be seen to be."
  (multiple-value-bind (from to) (str-slice-bounds s start end last)
    (subseq s from to)))

(defun str-slice-mut (s start end &optional last)
  "`text[start..end]`, to be changed: `&mut text[a..b]`, or what
`text[a..b].make_ascii_uppercase()` is called on. That part of S itself, then,
so that what is done to it is done to S: an array displaced onto what S keeps
its characters in, as SLICE makes of a Vec, and for the reason given there."
  (multiple-value-bind (from to) (str-slice-bounds s start end last)
    (sb-kernel:with-array-data ((data s) (offset from) (past to))
      (declare (ignore past))
      (make-array (- to from) :element-type (array-element-type data)
                              :displaced-to data :displaced-index-offset offset))))

;;; Rust's char predicates follow Unicode properties, and so do these.

(declaim (inline whitespace-p))
(defun whitespace-p (c) (and (sb-unicode:whitespace-p c) t))
(defun char-alphabetic-p (c) (and (sb-unicode:alphabetic-p c) t))
(defun char-numeric-p (c) (and (member (sb-unicode:general-category c) '(:nd :nl :no)) t))
(defun char-alphanumeric-p (c) (or (char-alphabetic-p c) (char-numeric-p c)))
(defun char-uppercase-p (c) (and (sb-unicode:uppercase-p c) t))
(defun char-lowercase-p (c) (and (sb-unicode:lowercase-p c) t))
(defun char-control-p (c) (eq (sb-unicode:general-category c) :cc))
(defun char-ascii-upcase (c) (if (char<= #\a c #\z) (char-upcase c) c))
(defun char-ascii-downcase (c) (if (char<= #\A c #\Z) (char-downcase c) c))
(defun char-upcase-list (c) (coerce (sb-unicode:uppercase (string c)) 'list))
(defun char-downcase-list (c) (coerce (sb-unicode:lowercase (string c)) 'list))

(defun blank-ascii-p (c)
  "The whitespace of ASCII, as Rust has it: no vertical tab."
  (and (find c '(#\Space #\Tab #\Newline #\Page #\Return)) t))
(defun str-split-ascii-whitespace (s) (str-split-whitespace s #'blank-ascii-p))
(defun str-trim-ascii (s left right) (string-trim-if #'blank-ascii-p s left right))
(defun str-trim (s) (string-trim-if #'whitespace-p s t t))
(defun str-trim-start (s) (string-trim-if #'whitespace-p s t nil))
(defun str-trim-end (s) (string-trim-if #'whitespace-p s nil t))

(defun string-trim-if (predicate s left right)
  (let* ((start (if left (or (position-if-not predicate s) (length s)) 0))
         (end (if right
                  (let ((last (position-if-not predicate s :from-end t)))
                    (if last (1+ last) start))
                  (length s))))
    (subseq s start (max start end))))

;;; A Rust string pattern is a char, a &str, a closure on chars, or a
;;; slice of chars.

(defun match-at (s pattern i)
  "Where a match of PATTERN that starts at index I of S ends, or NIL."
  (declare (type string s) (type fixnum i))
  (flet ((one (test) (and (< i (length s)) (funcall test (char s i)) (1+ i))))
    (declare (inline one))
    (etypecase pattern
      (character (one (lambda (c) (char= c pattern))))
      (string (let ((end (+ i (length pattern))))
                (and (<= end (length s)) (string= s pattern :start1 i :end1 end) end)))
      (function (one pattern))
      (vector (one (lambda (c) (find c pattern)))))))

(defun match-before (s pattern end)
  "Where a match of PATTERN that ends at index END of S starts, or NIL."
  (declare (type string s) (type fixnum end))
  (flet ((one (test) (and (plusp end) (funcall test (char s (1- end))) (1- end))))
    (declare (inline one))
    (etypecase pattern
      (character (one (lambda (c) (char= c pattern))))
      (string (let ((start (- end (length pattern))))
                (and (>= start 0) (string= s pattern :start1 start :end1 end) start)))
      (function (one pattern))
      (vector (one (lambda (c) (find c pattern)))))))

;;; Lisp's SEARCH does this too, but it is a function of any two sequences, and
;;; takes twenty times as long over two strings (docs/adr/0039).

(defun find-text (s wanted from to from-end)
  "Where WANTED, a text, starts in the characters of S from FROM to TO: the
first place, or with FROM-END the last. NIL if it is not there."
  (declare (type string s wanted) (type fixnum from to))
  (let ((wanted (coerce wanted '(simple-array character (*))))
        (last (- to (length wanted))))
    (declare (type fixnum last))
    (cond ((< last from) nil)
          ((zerop (length wanted)) (if from-end last from))
          (t (with-characters (data at end) (s from to)
               (let ((first (schar wanted 0))
                     (shift (- at from)))
                 (declare (type fixnum shift))
                 (flet ((here-p (i)
                          (declare (type fixnum i))
                          (and (char= (char data (+ shift i)) first)
                               (loop for k of-type fixnum from 1 below (length wanted)
                                     always (char= (char data (+ shift i k)) (schar wanted k))))))
                   (declare (inline here-p))
                   (if from-end
                       (loop for i of-type fixnum from last downto from when (here-p i) return i)
                       (loop for i of-type fixnum from from to last when (here-p i) return i)))))))))

(defun find-char (s pattern from to from-end)
  "Where the character is in S, from FROM to TO, that PATTERN is, or says yes
to, or has among its own: the first, or with FROM-END the last. Or NIL."
  (declare (type string s) (type fixnum from to))
  (with-characters (data at end) (s from to)
    (let ((place (etypecase pattern
                   (character (position pattern data :start at :end end :from-end from-end))
                   (function (position-if pattern data :start at :end end :from-end from-end))
                   (vector (position-if (lambda (c) (find c pattern)) data
                                        :start at :end end :from-end from-end)))))
      (and place (- (+ place from) at)))))

(defun find-match (s pattern &optional (start 0))
  "The first match of PATTERN in S at or after START => (values start end), or NIL."
  (if (stringp pattern)
      (let ((i (find-text s pattern start (length s) nil)))
        (and i (values i (+ i (length pattern)))))
      (let ((i (and (< start (length s)) (find-char s pattern start (length s) nil))))
        (and i (values i (1+ i))))))

(defun find-last-match (s pattern &optional (past (length s)))
  "The last match of PATTERN in S that ends at PAST or before => (values start end), or NIL."
  (if (stringp pattern)
      (let ((i (find-text s pattern 0 past t)))
        (and i (values i (+ i (length pattern)))))
      (let ((i (find-char s pattern 0 past t)))
        (and i (values i (1+ i))))))

(defun str-contains (s pattern) (and (find-match s pattern) t))
(defun str-starts-with (s pattern) (and (match-at s pattern 0) t))
(defun str-ends-with (s pattern) (and (match-before s pattern (length s)) t))

(defun str-find (s pattern)
  (let ((i (find-match s pattern)))
    (if i (some (byte-offset s i)) :none)))

(defun str-rfind (s pattern)
  (let ((i (find-last-match s pattern)))
    (if i (some (byte-offset s i)) :none)))

(defun str-strip-prefix (s pattern)
  (let ((end (match-at s pattern 0)))
    (if end (some (subseq s end)) :none)))

(defun str-strip-suffix (s pattern)
  (let ((start (match-before s pattern (length s))))
    (if start (some (subseq s 0 start)) :none)))

(defun str-trim-matches (s pattern left right)
  "trim_matches() and its one-sided variants."
  (let ((start 0) (end (length s)))
    (when left
      (loop (let ((e (match-at s pattern start)))
              (if (and e (> e start) (<= e end)) (setf start e) (return)))))
    (when right
      (loop (let ((b (match-before s pattern end)))
              (if (and b (< b end) (>= b start)) (setf end b) (return)))))
    (subseq s start end)))

(defun str-split-once (s pattern)
  (multiple-value-bind (start end) (find-match s pattern)
    (if start (some (vector (subseq s 0 start) (subseq s end))) :none)))

(defun str-rsplit-once (s pattern)
  (multiple-value-bind (start end) (find-last-match s pattern)
    (if start (some (vector (subseq s 0 start) (subseq s end))) :none)))

(defun map-matches (function s pattern)
  "Call FUNCTION with the start and the end of every match of PATTERN in S,
from the left, none of them over another. The empty string is found before
every character and after the last: a match that is empty is looked for
again one character on."
  (let ((from 0))
    (loop while (<= from (length s))
          do (multiple-value-bind (start end) (find-match s pattern from)
               (unless start (return))
               (funcall function start end)
               (setf from (if (= end start) (1+ end) end))))))

(defun map-matches-back (function s pattern)
  "MAP-MATCHES from the right: the last match first, which of two that lie over
each other makes it the other one that is left out."
  (let ((past (length s)))
    (loop while (>= past 0)
          do (multiple-value-bind (start end) (find-last-match s pattern past)
               (unless start (return))
               (funcall function start end)
               (setf past (if (= end start) (1- start) start))))))

(defun str-matches (s pattern &optional from-end)
  "Every non-overlapping match of PATTERN in S."
  (let ((found '()))
    (funcall (if from-end #'map-matches-back #'map-matches)
             (lambda (start end) (push (subseq s start end) found)) s pattern)
    (nreverse found)))

(defun str-match-indices (s pattern &optional from-end)
  "Every non-overlapping match of PATTERN in S, each with the byte that it
starts at: a list of pairs."
  (let ((found '()) (at 0) (byte 0))
    (funcall (if from-end #'map-matches-back #'map-matches)
             (lambda (start end) (push (vector start (subseq s start end)) found)) s pattern)
    ;; (the bytes are counted once, going through S from the left)
    (setf found (if from-end found (nreverse found)))
    (dolist (pair found)
      (loop while (< at (svref pair 0))
            do (incf byte (char-width (char s at)))
               (incf at))
      (setf (svref pair 0) byte))
    (if from-end (nreverse found) found)))

(defun str-split-at (s mid)
  (vector (str-slice s 0 mid) (str-slice s mid nil)))

(defun str-split-at-mut (s mid)
  "STR-SPLIT-AT of text that is to be changed: the two parts are S's own."
  (vector (str-slice-mut s 0 mid) (str-slice-mut s mid nil)))

(defun str-utf16 (s)
  "What S is in UTF-16: a vector of its units."
  (let ((units '()))
    (loop for c across s
          for code = (char-code c)
          do (cond ((< code #x10000) (push code units))
                   (t (let ((over (- code #x10000)))
                        (push (logior #xD800 (ash over -10)) units)
                        (push (logior #xDC00 (logand over #x3FF)) units)))))
    (coerce (nreverse units) 'simple-vector)))

(defun string-from-utf16 (units &optional lossy)
  "String::from_utf16: a Result, where a half of a pair that stands alone is
an Err. LOSSY is `from_utf16_lossy`, a String that has U+FFFD for each of those."
  (let ((out (new-string (length units))) (i 0) (n (length units)))
    (loop while (< i n)
          do (let* ((unit (aref units i))
                    (next (and (< (1+ i) n) (aref units (1+ i))))
                    (paired (and next (<= #xD800 unit #xDBFF) (<= #xDC00 next #xDFFF))))
               (cond (paired
                      (vector-push-extend (code-char (+ #x10000 (ash (- unit #xD800) 10)
                                                        (- next #xDC00)))
                                          out)
                      (incf i))
                     ((not (<= #xD800 unit #xDFFF)) (vector-push-extend (code-char unit) out))
                     (lossy (vector-push-extend (code-char #xFFFD) out))
                     (t (return-from string-from-utf16 (err :from-utf16-error))))
               (incf i)))
    (if lossy out (ok out))))

(setf (get :decode-utf16-error 'display-text)
      (lambda (half) (format nil "unpaired surrogate found: ~(~x~)" half)))

(setf (get :access-error 'display-text)
      (lambda (e) (declare (ignore e)) "already destroyed"))

(setf (get :from-utf16-error 'display-text)
      (lambda (kind) (declare (ignore kind)) "invalid utf-16: lone surrogate found"))

(defun char-encode (c room wide)
  "char::encode_utf8, and with WIDE encode_utf16: what C is, in ROOM, a row
that is filled from its start. => the part that was filled, of UTF-8 as text."
  (let* ((units (if wide (str-utf16 (string c)) (str-bytes (string c))))
         (count (length units)))
    (when (< (length room) count)
      (panic (format nil "encode_utf~D: need ~D bytes to encode U+~4,'0X but buffer has just ~D"
                     (if wide 16 8) count (char-code c) (length room))))
    (replace room units)
    (if wide (slice room 0 count) (to-string (string c)))))

(defun str-insert (s offset x)
  "String::insert and insert_str: X is a char or a string, OFFSET in bytes."
  (let* ((i (or (char-boundary s offset)
                (panic "assertion failed: self.is_char_boundary(idx)")))
         (tail (subseq s i)))
    (setf (fill-pointer s) i)
    (if (characterp x) (vector-push-extend x s) (push-str s x))
    (push-str s tail)
    nil))

(defun str-truncate (s new-len)
  "String::truncate: S is cut to NEW-LEN bytes, if it is longer than that."
  (when (<= new-len (str-len s))
    (setf (fill-pointer s)
          (or (char-boundary s new-len)
              (panic "assertion failed: self.is_char_boundary(new_len)"))))
  nil)

(defun str-remove (s offset)
  (let ((i (char-index s offset)))
    (when (>= i (length s)) (panic "cannot remove a char from the end of a string"))
    (prog1 (char s i)
      (replace s s :start1 i :start2 (1+ i))
      (decf (fill-pointer s)))))

(defun str-bytes (s)
  "The UTF-8 encoding of S."
  (octets-as-row (sb-ext:string-to-octets s :external-format :utf-8)))

(defun octets-as-row (octets)
  "OCTETS as a slice of Rust's has them. (COERCE asks of each one what it is.)"
  (declare (type (simple-array (unsigned-byte 8) (*)) octets))
  (let ((row (make-array (length octets))))
    (dotimes (i (length octets) row)
      (setf (svref row i) (aref octets i)))))

(defun str-replace (s from to &optional most)
  "str::replace: S with TO for every match of the pattern FROM, or for the
first MOST of them."
  (let ((out (new-string (length s))) (kept 0))
    (block replacing
      (map-matches (lambda (start end)
                     (when most
                       (when (zerop most) (return-from replacing))
                       (decf most))
                     (push-str out (subseq s kept start))
                     (push-str out to)
                     (setf kept end))
                   s from))
    (push-str out (subseq s kept))
    out))

(defun str-repeat (s n)
  (let ((out (new-string (* n (length s)))))
    (dotimes (i n out) (push-str out s))))

(defun str-split (s pattern &optional limit)
  "Split S at each match of PATTERN, into at most LIMIT pieces; a list."
  (let ((parts '()) (piece 0) (from 0))
    (loop
      (multiple-value-bind (start end)
          (and (or (null limit) (< (1+ (length parts)) limit))
               (<= from (length s))
               (find-match s pattern from))
        (cond (start
               (push (subseq s piece start) parts)
               (setf piece end
                     from (if (= end start) (1+ end) end))) ; an empty match must still advance
              (t (push (subseq s piece) parts)
                 (return (nreverse parts))))))))

(defun str-splitn (s limit pattern)
  (if (zerop limit) '() (str-split s pattern limit)))

(defun str-rsplit (s pattern &optional limit)
  "STR-SPLIT from the right: the last piece first."
  (let ((parts '()) (count 1) (past (length s)))
    (unless (eql limit 0)
      (block splitting
        (map-matches-back (lambda (start end)
                            (when (and limit (>= count limit)) (return-from splitting))
                            (incf count)
                            (push (subseq s end past) parts)
                            (setf past start))
                          s pattern))
      (push (subseq s 0 past) parts))
    (nreverse parts)))

(defun str-split-terminator (s pattern &optional from-end)
  "The pieces of S that a match of PATTERN ends each of: what follows the last
match is a piece too, if it is anything."
  (let* ((parts (if from-end (reverse (str-rsplit s pattern)) (str-split s pattern)))
         (parts (if (zerop (length (first (last parts)))) (butlast parts) parts)))
    (if from-end (reverse parts) parts)))

(defun str-split-inclusive (s pattern)
  "The pieces of S, each with the match of PATTERN that ends it."
  (let ((parts '()) (from 0))
    (map-matches (lambda (start end)
                   (declare (ignore start))
                   (push (subseq s from end) parts)
                   (setf from end))
                 s pattern)
    (when (< from (length s)) (push (subseq s from) parts))
    (nreverse parts)))

(defun str-split-whitespace (s &optional (blank #'whitespace-p))
  "The pieces of S that have no char in them that BLANK says yes to."
  (declare (type function blank))
  (let ((parts '()) (start nil))
    (loop for i from 0 to (length s)
          for c = (and (< i (length s)) (char s i))
          do (cond ((and c (not (funcall blank c)))
                    (unless start (setf start i)))
                   (start (push (subseq s start i) parts) (setf start nil))))
    (nreverse parts)))

(defun str-lines (s)
  "str::lines: what stands before each newline of S, without one carriage
return that ends it; and what follows the last newline, if anything does,
as it is."
  (let ((lines '()) (start 0))
    (loop
      (let ((newline (position #\Newline s :start start)))
        (cond (newline
               (push (subseq s start (if (and (< start newline)
                                              (char= (char s (1- newline)) #\Return))
                                         (1- newline)
                                         newline))
                     lines)
               (setf start (1+ newline)))
              (t (when (< start (length s)) (push (subseq s start) lines))
                 (return (nreverse lines))))))))

(defstruct (parse-failure (:constructor make-parse-failure (type kind)))
  "std::num::ParseIntError and ParseFloatError."
  type                                  ; "ParseIntError" or "ParseFloatError"
  kind)                                 ; "InvalidDigit", "Empty"...

(defun parse-failure-message (e)
  "What Display prints for a parse error."
  (let ((kind (parse-failure-kind e)))
    (if (string= (parse-failure-type e) "ParseIntError")
        (cond ((string= kind "Empty") "cannot parse integer from empty string")
              ((string= kind "InvalidDigit") "invalid digit found in string")
              ((string= kind "PosOverflow") "number too large to fit in target type")
              ((string= kind "Zero") "number would be zero for non-zero type")
              (t "number too small to fit in target type"))
        (if (string= kind "Empty")
            "cannot parse float from empty string"
            "invalid float literal"))))

(defun parse-failure-reason (e)
  "ParseIntError::kind: the IntErrorKind that E, of one of those, is of."
  (let ((kind (parse-failure-kind e)))
    (cond ((string= kind "Empty") :empty)
          ((string= kind "InvalidDigit") :invalid-digit)
          ((string= kind "PosOverflow") :pos-overflow)
          ((string= kind "Zero") :zero)
          (t :neg-overflow))))

;;; TryFromIntError: what `u8::try_from(300)` fails with. Here it is the
;;; keyword that says which way the number does not fit.

(defun int-try-from (n bits signed)
  "T::try_from(n), T being an integer type of BITS bits: Ok(n) if N fits."
  (cond ((< n (if signed (- (ash 1 (1- bits))) 0)) (err :neg-overflow))
        ((>= n (ash 1 (if signed (1- bits) bits))) (err :pos-overflow))
        (t (ok n))))

(defun int-try-non-zero (n)
  "NonZero::try_from(n): Ok(n), but of 0."
  (if (eql n 0) (err :zero) (ok n)))

(defun int-try-bool (n)
  "bool::try_from(n): Ok(false) of 0 and Ok(true) of 1, and no other number is one."
  (cond ((eql n 0) (ok nil))
        ((eql n 1) (ok t))
        ((minusp n) (err :neg-overflow))
        (t (err :pos-overflow))))

;;; CharTryFromError, what `char::try_from(n)` fails with where no char has the
;;; number N; and TryFromCharError, what `u8::try_from(c)` fails with where the
;;; number of C is too large for a u8. There is nothing in either to tell one
;;; from another.

(defun char-try-from (n)
  "char::try_from(n), N being a u32: Ok of the char that has that number, if one has."
  (if (or (<= #xD800 n #xDFFF) (> n #x10FFFF))
      (err :not-a-char)
      (ok (code-char n))))

(defun char-try-into (c bits)
  "T::try_from(c), T being an unsigned integer type of BITS bits: Ok of the
number that the char C has, if it fits."
  (let ((n (char-code c)))
    (if (< n (ash 1 bits))
        (ok n)
        (err :too-large))))

(setf (get :char-try-from-error 'display-text)
      (lambda (kind) (declare (ignore kind)) "converted integer out of range for `char`"))

(setf (get :try-from-char-error 'display-text)
      (lambda (kind) (declare (ignore kind)) "unicode code point out of range"))

;;; TryFromSliceError: what `<[u8; 4]>::try_from(slice)` fails with, where the
;;; slice is not four long. There is nothing in it to tell one from another.

(defun slice-try-into-array (s n &optional (how t))
  "<[T; N]>::try_from(slice): Ok of an array of copies of what S has, each made
as HOW says, if S has N things."
  (if (= (length s) n)
      (let ((array (make-array n)))
        (dotimes (i n) (setf (svref array i) (clone-as (aref s i) how)))
        (ok array))
      (err :not-as-long)))

(defun slice-try-as-array (s n)
  "<&[T; N]>::try_from(slice), and of a `&mut`: Ok of S itself, if it has N things."
  (if (= (length s) n) (ok (array-part s 0 n)) (err :not-as-long)))

(defun vec-try-into-array (v n)
  "<[T; N]>::try_from(vec): Ok of an array of what V had, if that is N things;
if not, V comes back as the error."
  (if (= (length v) n)
      (ok (replace (make-array n) v))
      (err v)))

(setf (get :try-from-slice-error 'display-text)
      (lambda (kind) (declare (ignore kind)) "could not convert slice to array"))

(setf (get :try-from-int-error 'display-text)
      (lambda (kind)
        (case kind
          (:pos-overflow "number too large to fit in target type")
          (:zero "number would be zero for non-zero type")
          (t "number too small to fit in target type"))))

(defmethod print-object ((e parse-failure) stream)
  (print-unreadable-object (e stream)
    (format stream "~A { kind: ~A }" (parse-failure-type e) (parse-failure-kind e))))

(defun ascii-digits-p (s start end &optional (radix 10))
  (and (< start end)
       (loop for i from start below end always (ascii-digit (char s i) radix))))

(defun parse-int (s bits signed &optional (radix 10))
  "str::parse::<iN>() and iN::from_str_radix() => Result<iN, ParseIntError>.
As in Rust: an optional sign, then ASCII digits, and nothing else -- no
spaces, no underscores."
  (unless (<= 2 radix 36)
    (panic (format nil "from_ascii_bytes_radix: radix must lie in the range `[2, 36]` - found ~D" radix)))
  (let* ((n (length s))
         (sign (and (plusp n) (find (char s 0) "+-")))
         (start (if sign 1 0)))
    (flet ((fail (kind) (err (make-parse-failure "ParseIntError" kind))))
      (cond ((zerop n) (fail "Empty"))
            ((or (and (eql sign #\-) (not signed))
                 (not (ascii-digits-p s start n radix)))
             (fail "InvalidDigit"))
            (t (let ((value (parse-integer s :start start :radix radix)))
                 (when (eql sign #\-) (setf value (- value)))
                 (cond ((= value (wrap-int value bits signed)) (ok value))
                       ((minusp value) (fail "NegOverflow"))
                       (t (fail "PosOverflow")))))))))

(defun parse-non-zero (s bits signed)
  "str::parse::<NonZero<iN>>() => Result<NonZero<iN>, ParseIntError>."
  (let ((result (parse-int s bits signed)))
    (if (and (ok-p result) (eql (ok-value result) 0))
        (err (make-parse-failure "ParseIntError" "Zero"))
        result)))

;;; ParseBoolError, what `"yes".parse::<bool>()` fails with; and ParseCharError,
;;; what a char is not read from: text that is empty, :EMPTY-STRING, and text
;;; of more than one char, :TOO-MANY-CHARS.

(defun parse-bool (s)
  "str::parse::<bool>() => Result<bool, ParseBoolError>: `true` or `false`, and nothing else."
  (cond ((string= s "true") (ok t))
        ((string= s "false") (ok nil))
        (t (err :not-a-bool))))

(defun parse-char (s)
  "str::parse::<char>() => Result<char, ParseCharError>: text that is one char."
  (case (length s)
    (0 (err :empty-string))
    (1 (ok (char s 0)))
    (t (err :too-many-chars))))

(setf (get :parse-bool-error 'display-text)
      (lambda (kind) (declare (ignore kind)) "provided string was not `true` or `false`"))

(setf (get :parse-char-error 'display-text)
      (lambda (kind)
        (if (eq kind :empty-string)
            "cannot parse char from empty string"
            "too many characters in string")))

(defun parse-float (s prototype)
  "str::parse::<fN>() => Result<fN, ParseFloatError>. Rust's grammar: a sign,
then inf, infinity or nan in any case, or digits with an optional point
and an optional exponent."
  (let* ((n (length s))
         (sign (and (plusp n) (find (char s 0) "+-")))
         (negative (eql sign #\-))
         (i (if sign 1 0)))
    (labels ((fail (kind) (err (make-parse-failure "ParseFloatError" kind)))
             (finish (magnitude) (ok (if negative (- magnitude) magnitude)))
             (infinity ()
               (if (typep prototype 'single-float)
                   sb-ext:single-float-positive-infinity
                   sb-ext:double-float-positive-infinity))
             (digits ()                 ; => (values integer count)
               (let ((start i))
                 (loop while (and (< i n) (char<= #\0 (char s i) #\9)) do (incf i))
                 (values (if (> i start) (parse-integer s :start start :end i) 0)
                         (- i start)))))
      (cond ((zerop n) (fail "Empty"))
            ((member (subseq s i) '("inf" "infinity") :test #'string-equal) (finish (infinity)))
            ((string-equal (subseq s i) "nan")
             (ok (with-rust-floats (- (infinity) (infinity)))))
            (t
             (multiple-value-bind (whole whole-digits) (digits)
               (let ((fraction 0) (fraction-digits 0) (exponent 0))
                 (when (and (< i n) (char= (char s i) #\.))
                   (incf i)
                   (setf (values fraction fraction-digits) (digits)))
                 (when (zerop (+ whole-digits fraction-digits))
                   (return-from parse-float (fail "Invalid")))
                 (when (and (< i n) (char-equal (char s i) #\e))
                   (incf i)
                   (let ((exponent-sign (and (< i n) (find (char s i) "+-"))))
                     (when exponent-sign (incf i))
                     (multiple-value-bind (value count) (digits)
                       (when (zerop count) (return-from parse-float (fail "Invalid")))
                       (setf exponent (if (eql exponent-sign #\-) (- value) value)))))
                 (when (< i n) (return-from parse-float (fail "Invalid")))
                 (let* ((mantissa (+ (* whole (expt 10 fraction-digits)) fraction))
                        ;; the decimal exponent of the leading digit, near enough
                        (scale (+ exponent (- fraction-digits)
                                  (if (zerop mantissa) 0 (length (princ-to-string mantissa))))))
                   (finish
                    (cond ((zerop mantissa) (float 0 prototype))
                          ((> scale 400) (infinity))
                          ((< scale -400) (float 0 prototype))
                          (t (let ((exact (* mantissa (expt 10 (- exponent fraction-digits)))))
                               (handler-case
                                   (if (> exact (if (typep prototype 'single-float)
                                                    most-positive-single-float
                                                    most-positive-double-float))
                                       (infinity)
                                       (float exact prototype))
                                 (arithmetic-error () (float 0 prototype)))))))))))))))

(defun ascii-digit (c radix)
  "The weight of C as a digit in RADIX, ASCII only, as in Rust; or NIL."
  (and (< (char-code c) 128) (digit-char-p c radix)))

(defun char-digit (c radix)
  "c.to_digit(radix) and c.is_digit(radix): the weight of C as a digit in RADIX, or NIL.
A radix that Rust has no digits for is a panic."
  (if (<= 2 radix 36)
      (ascii-digit c radix)
      (panic "to_digit: invalid radix -- radix must be in the range 2 to 36 inclusive")))

(defun char-to-digit (c radix)
  (let ((d (char-digit c radix))) (if d (some d) :none)))

(defun char-from-digit (digit radix)
  "char::from_digit(digit, radix): the char that is written for DIGIT in RADIX, if it is
one of its digits."
  (cond ((> radix 36) (panic "from_digit: radix is too high (maximum 36)") :none)
        ((< digit radix) (some (char-downcase (digit-char digit 36))))
        (t :none)))

(defun str-compare (a b)
  (cond ((string< a b) -1) ((string= a b) 0) (t 1)))

;;; ------------------------------------------------------------------
;;; Vec<T>: an adjustable vector with a fill pointer.

(defun vec (&rest items)
  (let ((n (length items)))
    (make-array (max n 4) :adjustable t :fill-pointer n
                          :initial-contents (if (>= n 4) items (append items (make-list (- 4 n)))))))

(defun make-vec (&optional (capacity 4))
  (make-array (max capacity 4) :adjustable t :fill-pointer 0))

(defun vec-from (sequence)
  (let* ((n (length sequence)) (v (make-vec n)))
    (setf (fill-pointer v) n)
    (replace v sequence)
    v))

(defun to-vec (items &optional (how t))
  "[T]::to_vec: a Vec of clones of ITEMS, which may be an array or a slice.
HOW: how one of them is cloned. See CLONE-AS."
  (let ((v (make-vec (length items))))
    (loop for item across items do (vector-push-extend (clone-as item how) v))
    v))

(defun slice-repeat (items n)
  "[T]::repeat: a Vec of what ITEMS holds, N times over."
  (let ((v (make-vec (* n (length items)))))
    (dotimes (i n v)
      (loop for item across items do (vector-push-extend item v)))))

(declaim (inline vref (setf vref)))

(defun index-out-of-bounds (v i)
  (declare (notinline vref))
  (restart-case (error 'rust-panic
                       :message (format nil "index out of bounds: the len is ~D but the index is ~D"
                                        (length v) i))
    (use-value (value)
      :report "Supply a value to use as the element."
      :interactive read-value
      value)
    (use-index (index)
      :report "Supply a different index."
      :interactive read-value
      (vref v (supplied index `(integer 0 (,(length v)))
                        (lambda (s) (write-string "Supply a different index." s)))))))

;;; What is in an array or a tuple is in a simple vector; what is in a Vec is
;;; in the simple vector that the Vec has for now. Lisp gets at either with
;;; one instruction, where AREF of a vector that it knows no more of is a
;;; call that finds all this out again. Anything else that is indexed (a
;;; slice of a Vec, bytes) goes the long way.
(defmacro with-simple-storage ((data offset v i) quick slow)
  "QUICK, with DATA the simple vector that the element I of the vector V is
in and OFFSET where it is; or SLOW, where it is in no simple vector."
  `(cond ((simple-vector-p ,v)
          (let ((,data ,v) (,offset ,i)) ,quick))
         ((and (sb-kernel:array-header-p ,v) (simple-vector-p (sb-kernel:%array-data ,v)))
          (let ((,data (sb-kernel:%array-data ,v))
                (,offset (+ ,i (the fixnum (sb-kernel:%array-displacement ,v)))))
            ,quick))
         (t ,slow)))

(declaim (inline simple-storage))
(defun simple-storage (v)
  "The simple vector that the elements of the vector V are in, and where in it
the first of them is: for what goes through V from end to end. NIL, where
they are in no simple vector."
  (cond ((simple-vector-p v) (values v 0))
        ((and (sb-kernel:array-header-p v) (simple-vector-p (sb-kernel:%array-data v)))
         (values (sb-kernel:%array-data v) (the fixnum (sb-kernel:%array-displacement v))))
        (t (values nil 0))))

(defun vref (v i)
  (declare (type vector v))
  (if (and (typep i 'fixnum) (< -1 i (length v)))
      (with-simple-storage (data at v i)
        (svref data at)
        (aref v i))
      (index-out-of-bounds v i)))
(defun (setf vref) (value v i)
  (declare (type vector v))
  (if (and (typep i 'fixnum) (< -1 i (length v)))
      (with-simple-storage (data at v i)
        (setf (svref data at) value)
        (setf (aref v i) value))
      (progn (index-out-of-bounds v i) value)))

(defun vec-push (v x) (vector-push-extend x v) nil)
(defun vec-pop (v) (if (zerop (length v)) :none (some (vector-pop v))))
(defun vec-get (v i) (if (< -1 i (length v)) (some (aref v i)) :none))
(defun vec-first (v) (if (zerop (length v)) :none (some (aref v 0))))
(defun vec-last (v) (if (zerop (length v)) :none (some (aref v (1- (length v))))))
(defun vec-clear (v) (setf (fill-pointer v) 0) nil)
(defun vec-truncate (v n) (when (< n (length v)) (setf (fill-pointer v) n)) nil)

(defun vec-set-len (v n)
  "`set_len`: V has N items from now on, and what is in them is whatever is
there: what was put there through a pointer, as a rule."
  (unless (<= 0 n (array-dimension v 0))
    (panic (format nil "`set_len` was asked for ~D of a Vec that has room for ~D" n (array-dimension v 0))))
  (setf (fill-pointer v) n)
  nil)

(defun vec-insert (v i x)
  (let ((n (length v)))
    (when (> i n)
      (panic (format nil "insertion index (is ~D) should be <= len (is ~D)" i n)))
    (vector-push-extend x v)
    (replace v v :start1 (1+ i) :start2 i :end2 n)
    (setf (aref v i) x)
    nil))

(defun vec-remove (v i)
  (let ((n (length v)))
    (when (>= i n)
      (panic (format nil "removal index (is ~D) should be < len (is ~D)" i n)))
    (prog1 (aref v i)
      (replace v v :start1 i :start2 (1+ i))
      (decf (fill-pointer v)))))

(defun vec-reserve (v more)
  "`reserve`, of a Vec or a String: room in V for MORE than it has."
  (let ((wanted (+ (length v) more)))
    (when (>= wanted array-dimension-limit) (panic "capacity overflow"))
    (when (< (array-dimension v 0) wanted) (adjust-array v wanted))
    nil))

(defun vec-try-reserve (v more)
  "`try_reserve`: the same, where what there can be no room for is an Err."
  (if (>= (+ (length v) more) array-dimension-limit)
      (err :capacity-overflow)
      (ok (vec-reserve v more))))

(setf (get :try-reserve-error 'display-text)
      (lambda (kind)
        (declare (ignore kind))
        "memory allocation failed because the computed capacity exceeded the collection's maximum"))

(defun string-capacity (s)
  "String::capacity, in bytes as Rust counts it: those S has, and room for as many more
as it has places for chars."
  (+ (str-len s) (- (array-dimension s 0) (length s))))

(defun slice-split-at (v mid)
  "split_at and split_at_mut: V up to MID, and V from there on."
  (when (> mid (length v)) (panic "mid > len"))
  (vector (slice v 0 mid) (slice v mid nil)))

(defun slice-copy-from (v from)
  "copy_from_slice: what FROM has, into V, which has to be as long."
  (unless (= (length v) (length from))
    (panic "copy_from_slice: source slice length (~D) does not match destination slice length (~D)"
           (length from) (length v)))
  (replace v from)
  nil)

(defun slice-clone-from (v from &optional drop-how (clone-how t))
  "clone_from_slice: a clone of each thing in FROM, into its place in V, which has to be as
long. Each is made, as CLONE-HOW says, before what it takes the place of is dropped, as
DROP-HOW says."
  (unless (= (length v) (length from))
    (panic "destination and source slices have different lengths"))
  (dotimes (i (length v) nil)
    (let ((new (clone-as (aref from i) clone-how)))
      (drop-as (aref v i) drop-how)
      (setf (aref v i) new))))

(defun vec-clone-from (v from drop-how &optional (clone-how t))
  "`v.clone_from(&from)` of a Vec of what has something to drop: what V has too
much of is dropped, each place that is left is given a clone, as
SLICE-CLONE-FROM does it, and clones of the rest of FROM go after them."
  (let ((n (min (length v) (length from))))
    (vec-truncate-dropping v n drop-how)
    (slice-clone-from v (subseq from 0 n) drop-how clone-how)
    (loop for i from n below (length from)
          do (vec-push v (clone-as (aref from i) clone-how)))))

(defun slice-fill (v x &optional drop-how (clone-how t))
  "`fill`: X in every place of V. Each place but the last gets a clone of X,
made as CLONE-HOW says, and the last one X itself; what was in a place is
dropped, as DROP-HOW says, once what takes its place is made. In a V that
has no places, X is dropped."
  (let ((n (length v)))
    (cond ((zerop n) (drop-as x drop-how))
          ;; a number, a char, a bool, a variant with nothing in it: each is what it
          ;; is, and one will do for all
          ((and (null drop-how) (eq clone-how t) (typep x '(or number character symbol)))
           (fill v x))
          (t (dotimes (i n)
               (let ((new (if (= i (1- n)) x (clone-as x clone-how))))
                 (drop-as (aref v i) drop-how)
                 (setf (aref v i) new))))))
  nil)

(defun slice-rotate-left (v mid)
  "V turned round, so that what was at MID comes first."
  (let ((n (length v)))
    (unless (<= mid n) (panic "assertion failed: mid <= self.len()"))
    (when (< 0 mid n)
      (replace v (concatenate 'simple-vector (subseq v mid) (subseq v 0 mid))))
    nil))

(defun slice-rotate-right (v k)
  "V turned round the other way, so that what was first is at K."
  (unless (<= k (length v)) (panic "assertion failed: k <= self.len()"))
  (slice-rotate-left v (- (length v) k)))

(defun char-escape-unicode (c)
  "char::escape_unicode: C as `\\u{..}`, with its number in hexadecimal."
  (format nil "\\u{~(~X~)}" (char-code c)))

(defun char-escape-default (c)
  "char::escape_default: C as it may be written in a program in ASCII alone."
  (case c
    (#\Tab "\\t") (#\Return "\\r") (#\Newline "\\n")
    (#\' "\\'") (#\" "\\\"") (#\\ "\\\\")
    (t (if (<= #x20 (char-code c) #x7e) (string c) (char-escape-unicode c)))))

(defun char-escape-debug (c)
  "char::escape_debug: C as `{:?}` shows it, with either kind of quote escaped."
  (with-output-to-string (out)
    (write-escaped c out (if (char= c #\") #\" #\'))))

(defun vec-swap (v i j)
  (let ((a (vref v i)) (b (vref v j)))
    (setf (aref v i) b (aref v j) a)
    nil))

(defun slice-index-fail (start end len)
  "What the library's `slice_index_fail` says of a part START..END that a row
of LEN elements has not got."
  (panic (cond ((> start len)
                (format nil "range start index ~D out of range for slice of length ~D" start len))
               ((or (> end len) (<= start end)) ; (the second: `row[..=n]`, n the length)
                (format nil "range end index ~D out of range for slice of length ~D" end len))
               (t (format nil "slice index starts at ~D but ends at ~D" start end)))))

(defun slice-range (bounds len)
  "The part of a row of LEN elements that BOUNDS are of, which a method such
as `drain` was given: (values start end). BOUNDS is (start . end), either of
them NIL for an end that was left out, or (start last) for `a..=b`. What does
not fit is said as the library's `slice::range` says it."
  (let* ((start (or (car bounds) 0))
         (end (let ((end (cdr bounds)))
                (cond ((null end) len)
                      ((consp end)
                       (if (< (car end) len)
                           (1+ (car end))
                           (slice-index-fail 0 (car end) len)))
                      ((> end len) (slice-index-fail 0 end len))
                      (t end)))))
    (when (> start end) (slice-index-fail start end len))
    (values start end)))

(defun slice (v start end &optional last)
  "A &[T] onto part of V: a displaced array, which is exactly what a slice is.
With LAST, END is the index of the last element wanted, and not the one after.
It is displaced onto what V keeps its elements in, and not onto V: Lisp
keeps a list, for a vector that can grow, of every array that is displaced
onto it, and goes through that list each time there is one more. So the
slice is of V as V is now, which is all that a slice may be: while there is
one, Rust lets nothing make its Vec longer or shorter."
  (let* ((len (length v)) (start (or start 0)) (end (or end len)))
    (when last                          ; `row[a..=b]`
      (if (< end len)
          (incf end)
          (slice-index-fail start end len)))
    (unless (<= start end len)
      (slice-index-fail start end len))
    (sb-kernel:with-array-data ((data v) (from start) (to end))
      (declare (ignore to))
      (make-array (- end start) :displaced-to data :displaced-index-offset from))))

(defun vec-join (v sep)
  (let ((out (new-string)))
    (loop for s across v for first = t then nil
          do (unless first (push-str out sep))
             (push-str out s))
    out))

(defun vec-concat (v)
  (let ((out (make-vec)))
    (loop for inner across v
          do (loop for x across inner do (vector-push-extend (clone-value x) out)))
    out))

(defun rows-join (v between)
  "[V]::join: a Vec of clones of what the rows in V hold, with clones of what
the row BETWEEN holds after each but the last."
  (let ((out (make-vec)))
    (flet ((add (row)
             (loop for x across row do (vector-push-extend (clone-value x) out))))
      (loop for row across v for first = t then nil
            do (unless first (add between))
               (add row)))
    out))

(defun vec-sort (v &optional less)
  "Sort V where it is, leaving what is alike in the order it came in: by
LESS, or as Rust orders what is in it."
  (let ((items (coerce v 'simple-vector)))
    (replace v (cond (less (stable-sort items less))
                     ;; integers that fit a word are compared as the machine
                     ;; compares them, with no asking what each one is
                     ((every (lambda (item) (typep item 'fixnum)) items)
                      (stable-sort items (lambda (a b) (< (the fixnum a) (the fixnum b)))))
                     (t (stable-sort items #'rust-less))))
    nil))

(defun vec-sort-by (v compare)
  "sort_by(): COMPARE returns an Ordering."
  (vec-sort v (lambda (a b) (eq (funcall compare a b) :less))))

(defun vec-binary-search-by (v order)
  "The same where ORDER says how an element stands to what is looked for."
  (vec-binary-search v nil (lambda (item x) (declare (ignore x)) (funcall (the function order) item))))

(defun vec-binary-search (v x &optional compare)
  "Ok(index of X) or Err(where X would be inserted), in a sorted V. Where
several are X, the one found is the one that Rust's search comes to: it does
not stop at the first X it meets, but halves what is left until one element
is, keeping to the upper half unless that starts above X. COMPARE is the
order that V is sorted by, where its elements have one of their own (see
ORDERING-BY)."
  (multiple-value-bind (data start) (simple-storage v)
    (let ((base 0) (left (length v)))
      (declare (type fixnum base left start))
      (flet ((order (at)                ; -1, 0 or 1: how the element AT stands to X
               (let ((item (if data (svref data (+ start at)) (aref v at))))
                 (cond (compare (ordering-sign (funcall (the function compare) item x)))
                       ((and (typep item 'fixnum) (typep x 'fixnum))
                        (cond ((< item x) -1) ((> item x) 1) (t 0)))
                       (t (rust-compare item x))))))
        (declare (inline order))
        (cond ((zerop left) (err 0))
              (t (loop while (> left 1)
                       do (let ((half (ash left -1)))
                            (unless (plusp (order (+ base half))) (incf base half))
                            (decf left half)))
                 (let ((c (order base)))
                   (cond ((zerop c) (ok base))
                         ((minusp c) (err (1+ base)))
                         (t (err base))))))))))

(defun array-part (row start n)
  "The N elements of ROW from START on, as a reference to an array has them: no
copy, but ROW itself, or a part of it as SLICE makes one. An array that is a
value is a simple vector; one behind a reference need not be. It never has a
fill pointer, which is how those who copy a thing without being told its type,
or write over it, know it from a Vec."
  (declare (type vector row) (type fixnum start n))
  (if (and (= n (length row)) (not (array-has-fill-pointer-p row)))
      row
      (slice row start (+ start n))))

(defun row-array (v start n)
  "The N elements of V from START on, as an array: a copy."
  (declare (type vector v) (type fixnum start n))
  (let ((row (make-array n)))
    (dotimes (i n row) (setf (svref row i) (aref v (+ start i))))))

(defun slice-whole (v n)
  "as_array::<N>()"
  (if (= n (length v)) (some (array-part v 0 n)) :none))

(defun slice-first-chunk (v n &optional and-rest)
  "first_chunk::<N>(), and with AND-REST split_first_chunk."
  (cond ((> n (length v)) :none)
        (and-rest (some (vector (array-part v 0 n) (slice v n nil))))
        (t (some (array-part v 0 n)))))

(defun slice-last-chunk (v n &optional and-rest)
  "last_chunk::<N>(), and with AND-REST split_last_chunk."
  (let ((at (- (length v) n)))
    (cond ((minusp at) :none)
          (and-rest (some (vector (slice v 0 at) (array-part v at n))))
          (t (some (array-part v at n))))))

(defun slice-as-chunks (v n &optional from-end)
  "as_chunks::<N>(): (the arrays of N elements that V is made of, what is
left over). An array that is in a row is a value there, so they are copies, and
there is no as_chunks_mut. FROM-END, as_rchunks: what is left over is at the front, and first."
  (multiple-value-bind (count left) (floor (length v) n)
    (let ((chunks (make-array count)) (start (if from-end left 0)))
      (dotimes (i count) (setf (svref chunks i) (row-array v (+ start (* i n)) n)))
      (if from-end
          (vector (slice v 0 left) chunks)
          (vector chunks (slice v (* count n) nil))))))

(defun slice-array-windows (v n)
  "array_windows::<N>(). (Each is a copy, which is sooner made than a part is,
of the few things that are in one.)"
  (pieces-iter (- (length v) n -1) (lambda (start) (row-array v start n))))

(defun rows-flattened (rows)
  "as_flattened: the elements of each of ROWS, one after the other."
  (let ((all (make-array (loop for row across rows sum (length (the simple-vector row))))) (at 0))
    (declare (type fixnum at))
    (loop for row across rows
          do (replace all (the simple-vector row) :start1 at)
             (incf at (length (the simple-vector row))))
    all))

(defun slice-split (v ends-here &key keep limit from-end)
  "split(): the parts of V that lie between the elements that ENDS-HERE is true
of, each a view of it. With KEEP, split_inclusive(): each part ends with the
element that ends it, and there is no empty one after the last. FROM-END,
rsplit(): they come from the end. LIMIT, splitn(), is how many parts there may
be: the last of them is all that is left."
  (declare (type function ends-here))
  (let* ((parts '()) (made 0) (start 0) (end (length v)))
    (declare (type fixnum made start end))
    (flet ((part (from to) (incf made) (push (slice v from to) parts))
           (more-p () (or (null limit) (< (1+ made) limit))))
      (unless (eql limit 0)
        (cond (from-end
               (loop for at of-type fixnum from (1- end) downto 0
                     while (more-p)
                     do (when (funcall ends-here (aref v at))
                          (part (1+ at) end)
                          (setf end at)))
               (part 0 end))
              (t
               (loop for at of-type fixnum from 0 below end
                     while (more-p)
                     do (when (funcall ends-here (aref v at))
                          (part start (if keep (1+ at) at))
                          (setf start (1+ at))))
               (unless (and keep (= start end)) (part start end))))))
    (both-ends (nreverse parts))))

(defun slice-chunk-by (v together)
  "chunk_by(): the longest runs of V in which TOGETHER is true of each element
and the next, each a view of it."
  (declare (type function together))
  (let ((runs '()) (start 0) (n (length v)))
    (loop for at from 1 below n
          do (unless (funcall together (aref v (1- at)) (aref v at))
               (push (slice v start at) runs)
               (setf start at)))
    (when (plusp n) (push (slice v start n) runs))
    (both-ends (nreverse runs))))

(defun slice-strip (v part from-end &optional (test #'rust-equal))
  "strip_prefix() and, FROM-END, strip_suffix(): V without PART, in a Some, if
that is what it begins or ends with; its elements are equal by TEST."
  (let* ((n (length v)) (m (length part)) (at (if from-end (- n m) 0)))
    (if (and (<= m n)
             (loop for i from 0 below m always (funcall (the function test) (aref v (+ at i)) (aref part i))))
        (some (if from-end (slice v 0 at) (slice v m nil)))
        :none)))

(defun slice-of (v bounds)
  "The part of V that BOUNDS says, as SLICE-RANGE takes them: a copy of it, for
when V itself is to change."
  (multiple-value-bind (start end) (slice-range bounds (length v)) (subseq v start end)))

(defun slice-copy-within (v bounds to)
  "copy_within(): the part of V that BOUNDS says, over what is at TO."
  (multiple-value-bind (start end) (slice-range bounds (length v))
    (when (> to (- (length v) (- end start))) (panic "dest is out of bounds"))
    (replace v v :start1 to :start2 start :end2 end)
    nil))

(defun element-place (v i by-place)
  "What a `&mut` to the element I of V is: a locative where BY-PLACE, and the
element itself where it is an object that can be changed."
  (if by-place (locative (aref v i)) (aref v i)))

(defun vec-dedup-by (v same how by-place)
  "Vec::dedup_by: an element goes if SAME is true of it and of the last one that
stays, each handed over as a `&mut`. It is dropped as HOW says: see DROP-AS."
  (declare (type function same))
  (let ((kept 0))
    (declare (type fixnum kept))
    (loop for i of-type fixnum from 0 below (length v)
          do (cond ((or (zerop i)
                        (not (funcall same (element-place v i by-place)
                                      (element-place v (1- kept) by-place))))
                    (setf (aref v kept) (aref v i))
                    (incf kept))
                   (how (drop-as (aref v i) how))))
    (setf (fill-pointer v) kept)
    nil))

(defun vec-retain-mut (v keep how by-place)
  "Vec::retain_mut: an element stays if KEEP is true of it, which is handed it as
a `&mut`. What goes is dropped as HOW says."
  (declare (type function keep))
  (let ((kept 0))
    (declare (type fixnum kept))
    (loop for i of-type fixnum from 0 below (length v)
          do (cond ((funcall keep (element-place v i by-place))
                    (setf (aref v kept) (aref v i))
                    (incf kept))
                   (how (drop-as (aref v i) how))))
    (setf (fill-pointer v) kept)
    nil))

(defun vec-drain (v bounds)
  "Remove the range BOUNDS from V, which are as SLICE-RANGE takes them; an
iterator over what was removed."
  (multiple-value-bind (start end) (slice-range bounds (length v))
    (let ((n (length v))
          (removed (subseq v start end)))
      (replace v v :start1 start :start2 end)
      (setf (fill-pointer v) (- n (- end start)))
      (vec-iter removed))))

(defun vec-split-off (v at)
  (let ((n (length v)))
    (when (> at n) (panic (format nil "`at` split index (is ~D) should be <= len (is ~D)" at n)))
    (prog1 (vec-from (subseq v at))
      (setf (fill-pointer v) at))))

(defun vec-resize (v n value &optional drop-how (clone-how t))
  "Vec::resize, as Rust does it: VALUE itself is the last of what is added,
and when nothing is added, it is dropped; so is what is cut off the end.
DROP-HOW and CLONE-HOW say how that is done to an element: see DROP-AS."
  (cond ((> n (length v))
         (loop while (< (length v) (1- n)) do (vector-push-extend (clone-as value clone-how) v))
         (vector-push-extend value v))
        (t (loop for i from n below (length v) do (drop-as (aref v i) drop-how))
           (setf (fill-pointer v) n)
           (drop-as value drop-how)))
  nil)

(defun vec-swap-remove (v i)
  (let ((n (length v)))
    (when (>= i n)
      (panic (format nil "swap_remove index (is ~D) should be < len (is ~D)" i n)))
    (prog1 (aref v i)
      (setf (aref v i) (aref v (1- n)))
      (decf (fill-pointer v)))))

(defun vec-split-first (v)
  (if (zerop (length v)) :none (some (vector (aref v 0) (slice v 1 nil)))))

(defun vec-split-first-mut (v by-place)
  "split_first_mut(): a `&mut` to the first, and the rest."
  (if (zerop (length v))
      :none
      (some (vector (element-place v 0 by-place) (slice v 1 nil)))))

(defun vec-split-last-mut (v by-place)
  (let ((last (1- (length v))))
    (if (minusp last)
        :none
        (some (vector (element-place v last by-place) (slice v 0 last))))))

(defun vec-split-last (v)
  (let ((n (length v)))
    (if (zerop n) :none (some (vector (aref v (1- n)) (slice v 0 (1- n)))))))

(defun vec-get-mut (v i)
  "A locative for element I, for elements that are not heap objects."
  (if (< -1 i (length v)) (some (locative (aref v i))) :none))

(defun vec-dedup (v &optional how (test #'rust-equal))
  "Vec::dedup: of each run of elements that are equal by TEST, the first
stays. What is taken out is dropped, as HOW says: see DROP-AS."
  (declare (type function test))
  (let ((j 0))
    (loop for i from 0 below (length v)
          do (cond ((or (zerop i) (not (funcall test (aref v i) (aref v (1- j)))))
                    (setf (aref v j) (aref v i))
                    (incf j))
                   (how (drop-as (aref v i) how))))
    (when (array-has-fill-pointer-p v) (setf (fill-pointer v) j))
    nil))

(defun array-of (&rest items) (coerce items 'simple-vector))
(defun array-repeat (x n &optional drop-how (clone-how t))
  "[x; n]: clones of X, made as CLONE-HOW says, and then X itself, which is
the last of them, as it is in Rust. Of nought, X is not wanted: it is dropped,
as DROP-HOW says."
  (let ((a (make-array n)))
    (when (zerop n) (drop-as x drop-how))
    (dotimes (i n a) (setf (aref a i) (if (= i (1- n)) x (clone-as x clone-how))))))
(defun vec-repeat (x n &optional drop-how (clone-how t))
  (if (and (null drop-how) (eq clone-how t) (typep x '(or number character symbol)))
      ;; a number, a char, a bool, a variant with nothing in it: each is what it
      ;; is, and one will do for all
      (make-array (max n 4) :adjustable t :fill-pointer n :initial-element x)
      (let ((v (make-vec n)))
        (when (zerop n) (drop-as x drop-how))
        (dotimes (i n v) (vector-push-extend (if (= i (1- n)) x (clone-as x clone-how)) v)))))
