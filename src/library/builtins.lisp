;;;; builtins.lisp -- the standard library: what a call of a function that it
;;;; declares becomes (functions.lisp), for the types of the language and what
;;;; is about any type. The builtins-*.lisp beside it are the same for the rest.

(in-package :clrust.compiler)

(defun ordering-type () (list :adt 'ordering))

(defun discard (type form then)
  "The form THEN, before which the value of FORM, of the type TYPE, is thrown
away: dropped, if a value of that type has to be."
  (if (needs-drop-p type)
      `(progn ,(drop-form form type) ,then)
      then))

(defun discard-after (type form first)
  "The form FIRST, after which the value of FORM, of the type TYPE, is thrown
away: its value is what FIRST gave."
  (if (needs-drop-p type)
      `(prog1 ,first ,(drop-form form type))
      first))

(defmacro string-case (key &body clauses)
  (let ((k (gensym "KEY")))
    `(let ((,k ,key))
       (cond ,@(loop for (keys . body) in clauses
                     collect (if (eq keys t)
                                 `(t ,@body)
                                 `((or ,@(mapcar (lambda (s) `(string= ,k ,s))
                                                 (if (listp keys) keys (list keys))))
                                   ,@body)))))))

(defun bool (form) `(and ,form t))
(defun quoted-type (ty) `',(resolve ty))
(defun str-ref () (list :ref nil :str))
(defun final-int (ty) (let ((ty (prune ty))) (if (int-type-p ty) ty :i32)))
(defun final-float (ty) (let ((ty (prune ty))) (if (float-type-p ty) ty :f64)))
(defun float-zero (ty) (if (eq (final-float ty) :f32) 0f0 0d0))

(defun default-form (ty)
  "A form for T::default(), of a T that has one."
  (let ((ty (prune ty)))
    (cond ((integral-type-p ty) 0)
          ((numeric-type-p ty) (float-zero ty))
          ((eq ty :bool) nil)
          ((eq ty :char) (code-char 0))
          ((member ty '(:string :os-string)) '(new-string))
          ((eq ty :path-buf) '(make-fs-path ""))
          ((eq ty :c-string) ''#(0))
          ((eq ty :unit) nil)
          ((member ty '(:duration :exit-code :exit-status)) 0)
          ((eq ty :fmt-error) :fmt-error)
          ((eq ty :sink) :sink)
          ((eq ty :empty) '(make-nothing-to-read))
          ((eq ty :default-hasher) '(make-default-hasher))
          ((eq ty :random-state) :random-state)
          ((atomic-inner ty) `(make-atomic ,(default-form (atomic-inner ty))))
          ((eq ty :condvar) '(make-condvar))
          ((eq ty :once) '(make-once))
          ((atom ty) (no-default-form ty))
          (t (case (car ty)
               (:vec '(make-vec))
               (:option :none)
               (:tuple (let ((parts (mapcar #'default-form (cdr ty)))) `(vector ,@parts)))
               (:array `(array-repeat ,(default-form (second ty)) ,(third ty)))
               ;; (a str or a row of its own is the String or the Vec that owns it)
               (:box (let ((yours (default-impl ty))) ; `impl Default for Box<dyn Shape>`
                       (if yours
                           (call-form yours)
                           (default-form (or (held-as-owned (second ty)) (second ty))))))
               ;; `&str` and `&OsStr`, and `&[T]` or `&mut [T]`: of nothing
               (:ref (let ((of (prune (third ty))) (yours (default-impl ty)))
                       (cond (yours (call-form yours)) ; `impl Default for &Name`
                             ((member of '(:str :os-str)) "")
                             ((eq of :c-str) ''#(0))
                             ((eq (type-head of) :slice) '(vector)))))
               (:ptr '(null-pointer))
               ((:adt)
                (if (cow-inner ty)
                    `(make-cow-owned ,(default-form (cow-owns ty)))
                    (adt-default-form ty))) ; `impl Default`, or #[derive(Default)]
               (:std (case (second ty)
                       (hash-map (hash-table-form 'make-hash-map ty))
                       (hash-set (hash-table-form 'make-hash-set ty))
                       (btree-map `(make-btree-map ,@(own-orders (key-order ty))))
                       (btree-set `(make-btree-set ,@(own-orders (key-order ty))))
                       (build-hasher-default :build-hasher-default)
                       ((vec-deque linked-list binary-heap) '(make-vec))
                       ;; one that holds the default of what it holds
                       ((rc arc) (let ((held (or (held-as-owned (third ty)) (third ty))))
                                   (when (has-default-p held)
                                     (setf (crate-drops *crate*) t) ; see drops.lisp
                                     `(make-rc ,(default-form held)))))
                       ((weak sync-weak) '(make-weak-ref)) ; that points at nothing
                       ((manually-drop pin) (default-form (third ty)))
                       ((ref-cell cell unsafe-cell) `(make-ref-cell ,(default-form (third ty))))
                       ((mutex rw-lock) `(make-lock-cell ,(default-form (third ty))))
                       (atomic-ptr '(make-atomic (null-pointer)))
                       (cursor `(make-cursor ,(default-form (third ty))))
                       ((once-cell once-lock) '(make-once-cell)) ; that holds nothing yet
                       ;; one that is made by the default of what it holds
                       (lazy-lock `(make-lazy (lambda () ,(default-form (third ty))) "LazyLock"))
                       (lazy-cell `(make-lazy (lambda () ,(default-form (third ty))) "LazyCell"))
                       (t (no-default-form ty))))
               (t (no-default-form ty)))))))

(defun no-default-form (ty)
  "TY is said to implement Default (see src/library/std/), and what that gives
is not written in DEFAULT-FORM: a mistake of the compiler's."
  (rust-error nil "the default of `~A` is not known" (type-string ty)))

(defun has-default-p (ty)
  "Does TY implement Default?"
  (implements-p ty (std-trait "Default")))

;;; ------------------------------------------------------------------
;;; Integers

;;; What a call of a function of an integer's becomes, and what its constants
;;; are: they are declared in src/library/std/num.rs, for each of the types.

(defemit ("std::num::NonZero::get" "std::num::NonZero::new_unchecked") () (number) number)
(defemit "std::num::NonZero::new" () (number)
  (let ((given (gensym "NUMBER")))
    `(let ((,given ,number)) (if (eql ,given 0) :none (some ,given)))))

;; (the least that one without a sign is, is 1)
(defemit "std::num::NonZero::MIN" ((of "Self")) ()
  (let ((int (prune (number-inner of)))) (if (int-signed-p int) (int-min int) 1)))
(defemit "std::num::NonZero::MAX" ((of "Self")) () (int-max (prune (number-inner of))))
(defemit "std::num::NonZero::BITS" ((of "Self")) () (int-bits (prune (number-inner of))))

(defemit "{integer}::MIN" ((int "Self")) () (int-min int))
(defemit "{integer}::MAX" ((int "Self")) () (int-max int))
(defemit "{integer}::BITS" ((int "Self")) () (int-bits int))
;; (the same, by the name of the module that each type once had)
(dolist (int *int-types*)
  (let ((int int) (name (string-downcase int)))
    (set-emitter (format nil "std::~A::MIN" name) (lambda (call) (declare (ignore call)) (int-min int)) '())
    (set-emitter (format nil "std::~A::MAX" name) (lambda (call) (declare (ignore call)) (int-max int)) '())))

(defemit "{integer}::from_str_radix" ((int "Self")) (text radix)
  `(parse-int ,text ,(int-bits int) ,(int-signed-p int) ,radix))

;; `+`, `-` and `*`, each with what is to be done where the number does not fit
;; (and the first two with a number of the other sign's type)
(loop for (family name op) in '(("integer" "add" +) ("integer" "sub" -) ("integer" "mul" *)
                                ("unsigned" "add_signed" +) ("unsigned" "sub_signed" -)
                                ("signed" "add_unsigned" +) ("signed" "sub_unsigned" -))
      do (let ((op op))
           (flet ((define (how function)
                    (set-emitter (format nil "{~A}::~A_~A" family how name)
                                 (lambda (call a b)
                                   (let ((int (settled-type call "Self")))
                                     (funcall function `(,op ,a ,b) (int-bits int) (int-signed-p int))))
                                 '("Self"))))
             (define "wrapping" (lambda (exact bits signed)
                                  (if signed `(wrap-signed ,bits ,exact) `(ldb (byte ,bits 0) ,exact))))
             (define "checked" (lambda (exact bits signed) `(checked ,exact ,bits ,signed)))
             (define "saturating" (lambda (exact bits signed) `(saturate ,exact ,bits ,signed)))
             (define "overflowing" (lambda (exact bits signed)
                                     `(let* ((exact ,exact)
                                             (wrapped (wrap-int exact ,bits ,signed)))
                                        (vector wrapped (/= exact wrapped))))))))

(defemit "{unsigned}::checked_signed_diff" ((int "Self")) (a b)
  `(checked (- ,a ,b) ,(int-bits int) t))
(defemit "{unsigned}::carrying_mul_add" ((int "Self")) (a b carry more)
  `(let ((exact (+ (* ,a ,b) ,carry ,more)))
     (vector (ldb (byte ,(int-bits int) 0) exact) (ash exact ,(- (int-bits int))))))

(defemit "{integer}::wrapping_neg" ((int "Self")) (a)
  `(wrap-int (- ,a) ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::checked_neg" ((int "Self")) (a)
  `(checked (- ,a) ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::checked_div" ((int "Self")) (a b)
  `(let ((d ,b)) (if (zerop d) :none (checked (truncate ,a d) ,(int-bits int) ,(int-signed-p int)))))
;; (the least of a signed type has no remainder by -1 that Rust will give, as
;; it has no quotient)
(defemit "{integer}::checked_rem" ((int "Self")) (a b)
  `(let ((n ,a) (d ,b))
     (if (or (zerop d) ,@(when (int-signed-p int) `((and (= d -1) (= n ,(int-min int))))))
         :none
         (some (rem n d)))))

;; `pow` and `abs` can overflow as `*` and `-` can, and do then what those do:
;; a panic, or in a release build the number that is left
(defemit "{integer}::pow" ((int "Self")) (a b)
  `(,(if *overflow-checks* 'int-pow 'int-wrapping-pow) ,a ,b ,(int-bits int) ,(int-signed-p int)))
(loop for (name function) in '(("wrapping_pow" int-wrapping-pow) ("checked_pow" int-checked-pow)
                               ("saturating_pow" int-saturating-pow))
      do (let ((function function))
           (set-emitter (format nil "{integer}::~A" name)
                        (lambda (call a b)
                          (let ((int (settled-type call "Self")))
                            `(,function ,a ,b ,(int-bits int) ,(int-signed-p int))))
                        '("Self"))))
(defemit "{signed}::abs" ((int "Self")) (a)
  `(let ((x ,a)) (if (minusp x) ,(negate-form int 'x) x)))
(defemit "{signed}::checked_abs" ((int "Self")) (a)
  `(checked (abs ,a) ,(int-bits int) t))
(defemit "{signed}::wrapping_abs" ((int "Self")) (a)
  `(wrap-int (abs ,a) ,(int-bits int) t))
(defemit "{signed}::unsigned_abs" () (a) `(abs ,a))
;; (how far apart, which is of the unsigned type: two i8s can be 255 apart)
(defemit "{integer}::abs_diff" () (a b) `(abs (- ,a ,b)))

;; the bits of the number
(defemit "{integer}::wrapping_shl" ((int "Self")) (a n)
  `(wrap-int (ash ,a (mod ,n ,(int-bits int))) ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::wrapping_shr" ((int "Self")) (a n)
  `(ash ,a (- (mod ,n ,(int-bits int)))))
(defemit "{integer}::rotate_left" ((int "Self")) (a n)
  `(int-rotate ,a ,n ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::rotate_right" ((int "Self")) (a n)
  `(int-rotate ,a (- ,n) ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::swap_bytes" ((int "Self")) (a)
  `(int-swap-bytes ,a ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::reverse_bits" ((int "Self")) (a)
  `(int-reverse-bits ,a ,(int-bits int) ,(int-signed-p int)))
(defemit "{integer}::count_ones" ((int "Self")) (a)
  `(logcount (ldb (byte ,(int-bits int) 0) ,a)))
(defemit "{integer}::count_zeros" ((int "Self")) (a)
  `(- ,(int-bits int) (logcount (ldb (byte ,(int-bits int) 0) ,a))))
(defemit "{integer}::leading_zeros" ((int "Self")) (a)
  `(- ,(int-bits int) (integer-length (ldb (byte ,(int-bits int) 0) ,a))))
(defemit "{integer}::leading_ones" ((int "Self")) (a)
  `(- ,(int-bits int) (integer-length (ldb (byte ,(int-bits int) 0) (lognot ,a)))))
(defemit "{integer}::trailing_zeros" ((int "Self")) (a)
  `(let ((x (ldb (byte ,(int-bits int) 0) ,a)))
     (if (zerop x) ,(int-bits int) (1- (integer-length (logand x (- x)))))))
(defemit "{integer}::trailing_ones" ((int "Self")) (a)
  `(let ((x (ldb (byte ,(int-bits int) 0) (lognot ,a))))
     (if (zerop x) ,(int-bits int) (1- (integer-length (logand x (- x)))))))
(defemit "{integer}::isolate_lowest_one" ((int "Self")) (a)
  `(let ((x ,a)) (wrap-int (logand x (- x)) ,(int-bits int) ,(int-signed-p int))))
(defemit "{integer}::isolate_highest_one" ((int "Self")) (a)
  `(let ((x (ldb (byte ,(int-bits int) 0) ,a)))
     (wrap-int (if (zerop x) 0 (ash 1 (1- (integer-length x)))) ,(int-bits int) ,(int-signed-p int))))
(defemit "{unsigned}::is_power_of_two" () (a) `(= (logcount ,a) 1))
(defemit "{unsigned}::bit_width" () (a) `(integer-length ,a))

;; the bytes of the number, the highest first or the lowest (which is how the
;; machine has them)
(loop for (name highest-first) in '(("be" t) ("le" nil) ("ne" nil))
      do (let ((highest-first highest-first))
           (set-emitter (format nil "{integer}::to_~A_bytes" name)
                        (lambda (call a)
                          `(int-to-bytes ,a ,(floor (int-bits (settled-type call "Self")) 8) ,highest-first))
                        '("Self"))
           (set-emitter (format nil "{integer}::from_~A_bytes" name)
                        (lambda (call bytes)
                          (let ((int (settled-type call "Self")))
                            `(int-from-bytes ,bytes ,(int-bits int) ,(int-signed-p int) ,highest-first)))
                        '("Self"))))

;; roots, logarithms and what is left over
(defemit "{integer}::isqrt" ((int "Self")) (a)
  (if (int-signed-p int) `(int-isqrt ,a) `(isqrt ,a)))
(defemit "{signed}::signum" () (a) `(signum ,a))
(defemit "{signed}::is_positive" () (a) `(plusp ,a))
(defemit "{signed}::is_negative" () (a) `(minusp ,a))
;; (the remainder that is not below nought, and how many times the divisor
;; goes to leave it: by way of `%` and `/`, as Rust has them, so with their
;; panics)
(defemit "{integer}::rem_euclid" ((int "Self")) (a b)
  `(let* ((n ,a) (d ,b) (r (,(int-op int "-REM") n d)))
     (if (minusp r) (+ r (abs d)) r)))
(defemit "{integer}::div_euclid" ((int "Self")) (a b)
  `(let* ((n ,a) (d ,b) (q (,(int-op int "/") n d)))
     (cond ((not (minusp (rem n d))) q)
           ((plusp d) (- q 1))
           (t (+ q 1)))))
;; (only nought is a multiple of nought)
(defemit "{unsigned}::is_multiple_of" () (a b)
  `(let ((a ,a) (b ,b)) (zerop (if (zerop b) a (rem a b)))))
;; (of the whole sum, however wide, and towards nought)
(defemit "{integer}::midpoint" () (a b) `(values (truncate (+ ,a ,b) 2)))

;;; What a call of a method of a bool becomes: the methods are declared in
;;; src/library/std/primitive.rs.

;; (what it is given is made either way, and thrown away where it is not wanted)
(defemit "bool::then_some" ((u "T")) (b x)
  `(let ((b ,b) (x ,x)) (if b (some x) ,(discard u 'x :none))))

(defemit "bool::then" () (b f)
  `(if ,b (some (funcall ,f)) :none))

(defun int-op (ty suffix)
  "The checked-arithmetic function for TY, e.g. I32+."
  (int-symbol (symbol-name ty) suffix))

;;; ------------------------------------------------------------------
;;; Floats

(defun powi-form (x n)
  "X to the power N, a whole number that is written in the program: the multiplications
of FLOAT-POWI set out one after another, which is what the Lisp compiler makes best of."
  (let ((steps (list (list 'x x))) (square 'x) (result nil))
    (loop for k = (abs n) then (ash k -1)
          do (when (oddp k)
               (setf result (if result `(* ,result ,square) square)))
          until (<= k 1)
          do (let ((next (gensym "X")))
               (push `(,next (* ,square ,square)) steps)
               (setf square next)))
    `(let* ,(reverse steps)
       ,(cond ((null result) `(float 1 x))
              ((minusp n) `(/ ,result))
              (t result)))))

;;; What a call of a function of a float's becomes, and what its constants
;;; are: they are declared in src/library/std/num.rs, for both types, and in
;;; f32.rs and f64.rs beside it.

(defemit "f64::MAX" () () most-positive-double-float)
(defemit "f32::MAX" () () most-positive-single-float)
(defemit "f64::MIN" () () most-negative-double-float)
(defemit "f32::MIN" () () most-negative-single-float)
(defemit "f64::MIN_POSITIVE" () () least-positive-normalized-double-float)
(defemit "f32::MIN_POSITIVE" () () least-positive-normalized-single-float)
(defemit "f64::EPSILON" () () (scale-float 1d0 -52))
(defemit "f32::EPSILON" () () (scale-float 1f0 -23))
(defemit "f64::INFINITY" () () sb-ext:double-float-positive-infinity)
(defemit "f32::INFINITY" () () sb-ext:single-float-positive-infinity)
(defemit "f64::NEG_INFINITY" () () sb-ext:double-float-negative-infinity)
(defemit "f32::NEG_INFINITY" () () sb-ext:single-float-negative-infinity)
;; (the quiet one with nothing else set, and no sign: as Rust's is on any machine)
(defemit "f64::NAN" () () (sb-kernel:make-double-float #x7ff80000 0))
(defemit "f32::NAN" () () (sb-kernel:make-single-float #x7fc00000))
;; (as C's <float.h> counts the exponents of two: of a fraction that is under 1)
(loop for (name for-f32 for-f64) in '(("RADIX" 2 2) ("MANTISSA_DIGITS" 24 53) ("DIGITS" 6 15)
                                      ("MIN_EXP" -125 -1021) ("MAX_EXP" 128 1024)
                                      ("MIN_10_EXP" -37 -307) ("MAX_10_EXP" 38 308))
      do (loop for float in '("f32" "f64")
               for value in (list for-f32 for-f64)
               do (let ((value value))
                    (set-emitter (format nil "~A::~A" float name)
                                 (lambda (call) (declare (ignore call)) value)
                                 '()))))
;; (the same, by the name of the module)
(dolist (name '("MAX" "MIN" "MIN_POSITIVE" "EPSILON" "INFINITY" "NEG_INFINITY" "NAN" "RADIX"
                "MANTISSA_DIGITS" "DIGITS" "MIN_EXP" "MAX_EXP" "MIN_10_EXP" "MAX_10_EXP"))
  (dolist (float '("f32" "f64"))
    (setf (gethash (format nil "std::~A::~A" float name) *emitters*)
          (make-emitter (emitter-function (gethash (format nil "~A::~A" float name) *emitters*)) '()))))
(loop for (name value) in `(("PI" ,pi) ("TAU" ,(* 2 pi)) ("E" ,(exp 1d0)) ("SQRT_2" ,(sqrt 2d0))
                            ("LN_2" ,(log 2d0)) ("LN_10" ,(log 10d0))
                            ("FRAC_PI_2" ,(/ pi 2)) ("FRAC_PI_4" ,(/ pi 4)) ("FRAC_PI_8" ,(/ pi 8))
                            ("FRAC_1_PI" ,(/ pi)) ("FRAC_2_PI" ,(/ 2 pi))
                            ("FRAC_2_SQRT_PI" ,(/ 2 (sqrt pi))) ("FRAC_1_SQRT_2" ,(sqrt 0.5d0))
                            ("LOG2_E" ,(/ (log 2d0)))
                            ;; (worked out from floats these would be out in their last bit)
                            ("FRAC_PI_3" 10471975511965977462/10000000000000000000)
                            ("FRAC_PI_6" 5235987755982988731/10000000000000000000)
                            ("LOG10_E" 4342944819032518277/10000000000000000000)
                            ("LOG2_10" 33219280948873623479/10000000000000000000)
                            ("LOG10_2" 3010299956639811952/10000000000000000000)
                            ("EULER_GAMMA" 5772156649015328606/10000000000000000000)
                            ("GOLDEN_RATIO" 16180339887498948482/10000000000000000000))
      do (let ((value value))
           (loop for (float prototype) in '(("f32" 1f0) ("f64" 1d0))
                 do (let ((prototype prototype))
                      (set-emitter (format nil "std::~A::consts::~A" float name)
                                   (lambda (call) (declare (ignore call)) (float value prototype))
                                   '())))))

;; one function of the machine's, or of the C library: which is where Rust
;; gets them too
(loop for (name function) in '(("sqrt" float-sqrt) ("abs" abs) ("floor" ffloor) ("ceil" fceiling)
                               ("trunc" ftruncate) ("round" float-round) ("signum" float-signum)
                               ("sin" float-sin) ("cos" float-cos) ("tan" float-tan)
                               ("asin" float-asin) ("acos" float-acos) ("atan" float-atan)
                               ("sinh" float-sinh) ("cosh" float-cosh) ("tanh" float-tanh)
                               ("asinh" float-asinh) ("acosh" float-acosh) ("atanh" float-atanh)
                               ("exp" float-exponential) ("exp2" float-exp2) ("exp_m1" float-expm1)
                               ("ln" float-ln) ("ln_1p" float-log1p) ("log10" float-log10)
                               ("log2" float-log2) ("cbrt" float-cbrt))
      do (let ((function function))
           (set-emitter (format nil "{float}::~A" name)
                        (lambda (call a) (declare (ignore call)) `(,function ,a))
                        '())))
(loop for (name function) in '(("powf" float-powf) ("atan2" float-atan2) ("hypot" float-hypot)
                               ("min" float-min) ("max" float-max) ("copysign" float-copysign)
                               ("rem_euclid" float-rem-euclid) ("div_euclid" float-div-euclid)
                               ("midpoint" float-midpoint) ("total_cmp" float-total-cmp))
      do (let ((function function))
           (set-emitter (format nil "{float}::~A" name)
                        (lambda (call a b) (declare (ignore call)) `(,function ,a ,b))
                        '())))
(defemit "{float}::clamp" () (a low high) `(float-clamp ,a ,low ,high))
(defemit "{float}::mul_add" () (a b c) `(float-mul-add ,a ,b ,c))
(defemit "{float}::fract" () (a) `(let ((x ,a)) (- x (ftruncate x))))
(defemit "{float}::recip" () (a) `(/ ,a))
(defemit "{float}::log" () (a base) `(/ (float-ln ,a) (float-ln ,base)))
(defemit "{float}::sin_cos" () (a)
  `(let ((x ,a)) (vector (float-sin x) (float-cos x))))
(defemit "{float}::powi" () (a n)
  (if (typep n '(integer -64 64)) (powi-form a n) `(float-powi ,a ,n)))
;; (by a number of the float's own kind: an f32 is not made an f64 on the way.
;; It is the f32 that is nearest to the number of degrees in a radian, and the
;; f32 that pi over 180 comes to when both of them are f32s: as Rust has it)
(defemit "f64::to_degrees" () (a) `(* ,a ,(/ 180 pi)))
(defemit "f32::to_degrees" () (a)
  `(* ,a ,(float (/ 572957795130823208767981548141051703 (expt 10 34)) 1f0)))
(defemit "f64::to_radians" () (a) `(* ,a ,(/ pi 180)))
(defemit "f32::to_radians" () (a) `(* ,a ,(/ (float pi 1f0) 180f0)))
(defemit "f64::to_bits" () (a) `(double-float-bits ,a))
(defemit "f32::to_bits" () (a) `(ldb (byte 32 0) (sb-kernel:single-float-bits ,a)))
(defemit "f64::from_bits" () (bits) `(double-float-of-bits ,bits))
(defemit "f32::from_bits" () (bits) `(sb-kernel:make-single-float (wrap-int ,bits 32 t)))
(defemit "{float}::is_nan" () (a) (bool `(sb-ext:float-nan-p ,a)))
(defemit "{float}::is_infinite" () (a) (bool `(sb-ext:float-infinity-p ,a)))
(defemit "{float}::is_finite" () (a)
  `(let ((x ,a)) (not (or (sb-ext:float-nan-p x) (sb-ext:float-infinity-p x)))))
(defemit "{float}::is_sign_negative" () (a) `(minusp (float-sign ,a)))
(defemit "{float}::is_sign_positive" () (a) `(plusp (float-sign ,a)))
(defemit "{float}::to_int_unchecked" ((int "Int")) (a)
  `(float-to-int-unchecked ,a ,(int-bits int) ,(int-signed-p int)))

;;; ------------------------------------------------------------------
;;; char

;;; What a call of a method of a char becomes: the methods are declared in
;;; src/library/std/char.rs. A byte has those of them that are about ASCII,
;;; declared in src/library/std/num.rs: each is the char's, of the char that
;;; the byte is the code of.

(loop for (name function) in '(("is_alphabetic" char-alphabetic-p)
                               ("is_alphanumeric" char-alphanumeric-p)
                               ("is_numeric" char-numeric-p)
                               ("is_uppercase" char-uppercase-p)
                               ("is_lowercase" char-lowercase-p)
                               ("is_whitespace" whitespace-p)
                               ("is_control" char-control-p))
      do (let ((function function))
           (set-emitter (format nil "char::~A" name)
                        (lambda (call c) (declare (ignore call)) (bool `(,function ,c)))
                        '())))

(loop for (name test) in '(("is_ascii" t)
                           ("is_ascii_control" (char-control-p c))
                           ("is_ascii_hexdigit" (digit-char-p c 16))
                           ("is_ascii_graphic" (char< #\Space c #\Rubout))
                           ("is_ascii_digit" (digit-char-p c))
                           ("is_ascii_alphabetic" (alpha-char-p c))
                           ("is_ascii_alphanumeric" (alphanumericp c))
                           ("is_ascii_uppercase" (upper-case-p c))
                           ("is_ascii_lowercase" (lower-case-p c))
                           ("is_ascii_whitespace"
                            (member c '(#\Space #\Tab #\Newline #\Return #\Page)))
                           ("is_ascii_punctuation"
                            (and (graphic-char-p c) (not (alphanumericp c)) (char/= c #\Space))))
      do (let ((test test))
           (flet ((asked (c) `(let ((c ,c)) (and (< (char-code c) 128) ,test t))))
             (set-emitter (format nil "char::~A" name)
                          (lambda (call c) (declare (ignore call)) (asked c))
                          '())
             (set-emitter (format nil "u8::~A" name)
                          (lambda (call b) (declare (ignore call)) (asked `(code-char ,b)))
                          '()))))

(defemit "u8::to_ascii_uppercase" () (b)
  `(char-code (char-ascii-upcase (code-char ,b))))

(defemit "u8::to_ascii_lowercase" () (b)
  `(char-code (char-ascii-downcase (code-char ,b))))

(defemit "char::is_digit" () (c radix)
  (bool `(char-digit ,c ,radix)))

(defemit "char::eq_ignore_ascii_case" () (a b)
  `(char= (char-ascii-upcase ,a) (char-ascii-upcase ,b)))

(defemit ("char::from_u32" "std::char::from_u32") () (x)
  `(let ((x ,x))
     (if (or (<= #xD800 x #xDFFF) (> x #x10FFFF))
         :none
         (some (code-char x)))))

(defemit ("char::MAX" "std::char::MAX") () () (code-char #x10FFFF))
(defemit "char::MIN" () () (code-char 0))
(defemit "char::MAX_LEN_UTF8" () () 4)
(defemit "char::MAX_LEN_UTF16" () () 2)
(defemit "std::char::DecodeUtf16Error::unpaired_surrogate" () (half) half)
(defemit ("char::REPLACEMENT_CHARACTER" "std::char::REPLACEMENT_CHARACTER") () () (code-char #xFFFD))

;; one char can become several: 'ß'.to_uppercase() is "SS"
(defemit "char::to_uppercase" () (c)
  `(both-ends (char-upcase-list ,c)))

(defemit "char::to_lowercase" () (c)
  `(both-ends (char-downcase-list ,c)))

(defemit "char::len_utf8" () (c)
  `(str-len (string ,c)))

;; the char as it is written in a program: each gives its chars, and can be printed
(defemit "char::escape_default" () (c)
  `(both-ends (coerce (char-escape-default ,c) 'list)))

(defemit "char::escape_debug" () (c)
  `(both-ends (coerce (char-escape-debug ,c) 'list)))

(defemit "char::len_utf16" () (c) `(if (< (char-code ,c) #x10000) 1 2))
(defemit "char::encode_utf8" () (c room) `(char-encode ,c ,room nil))
(defemit "char::encode_utf16" () (c room) `(char-encode ,c ,room t))

(defemit "char::escape_unicode" () (c)
  `(both-ends (coerce (char-escape-unicode ,c) 'list)))

;;; ------------------------------------------------------------------
;;; str and String

(defun parse-target (targs expected)
  "The T of s.parse::<T>(), from a turbofish or from the expected Result<T, _>."
  (cond (targs (first targs))
        ((eq (type-head (prune expected)) :result) (second (prune expected)))
        (t (fresh))))

;;; What a call of a method of a `str` or of a String becomes: the methods are
;;; declared in src/library/std/str.rs and string.rs. Both are a string that
;;; can grow, or a part of one.

(defemit ("str::is_empty" "std::string::String::is_empty") () (s) `(zerop (length ,s)))
(defemit "str::is_ascii" () (s) `(every (lambda (c) (< (char-code c) 128)) ,s))
(defemit "str::bytes" () (s) `(vec-iter (str-bytes ,s)))
(defemit "str::lines" () (s) `(both-ends (str-lines ,s)))
(defemit "str::split_whitespace" () (s) `(both-ends (str-split-whitespace ,s)))
(defemit "str::split" () (s p) `(both-ends (str-split ,s ,p)))
(defemit "str::rsplit" () (s p) `(both-ends (str-rsplit ,s ,p)))
(defemit "str::rsplitn" () (s n p) `(let ((s ,s) (n ,n)) (list-iter (str-rsplit s ,p n))))
(defemit "str::split_terminator" () (s p) `(both-ends (str-split-terminator ,s ,p)))
(defemit "str::rsplit_terminator" () (s p) `(both-ends (str-split-terminator ,s ,p t)))
(defemit "str::split_inclusive" () (s p) `(both-ends (str-split-inclusive ,s ,p)))
(defemit "str::split_ascii_whitespace" () (s) `(both-ends (str-split-ascii-whitespace ,s)))
(defemit "str::rmatches" () (s p) `(both-ends (str-matches ,s ,p t)))
(defemit "str::match_indices" () (s p) `(both-ends (str-match-indices ,s ,p)))
(defemit "str::rmatch_indices" () (s p) `(both-ends (str-match-indices ,s ,p t)))
(defemit "str::get" ((by "I")) (s part) (part-by-range-form s part by t))
(defemit "str::get_mut" ((by "I")) (s part) (part-by-range-form s part by :in-place))
(defemit "str::is_char_boundary" () (s at) `(and (char-boundary ,s ,at) t))
(defemit "str::encode_utf16" () (s) `(vec-iter (str-utf16 ,s)))
(defemit "str::trim_ascii" () (s) `(str-trim-ascii ,s t t))
(defemit "str::trim_ascii_start" () (s) `(str-trim-ascii ,s t nil))
(defemit "str::trim_ascii_end" () (s) `(str-trim-ascii ,s nil t))
(defemit "str::splitn" () (s n p) `(list-iter (str-splitn ,s ,n ,p)))
(defemit "str::matches" () (s p) `(both-ends (str-matches ,s ,p)))
(defemit "str::trim_matches" () (s p) `(str-trim-matches ,s ,p t t))
(defemit "str::trim_start_matches" () (s p) `(str-trim-matches ,s ,p t nil))
(defemit "str::trim_end_matches" () (s p) `(str-trim-matches ,s ,p nil t))
(defemit "str::to_uppercase" () (s) `(to-string (sb-unicode:uppercase ,s)))
(defemit "str::to_lowercase" () (s) `(to-string (sb-unicode:lowercase ,s)))
(defemit "str::to_ascii_uppercase" () (s) `(to-string (map 'string #'char-ascii-upcase ,s)))
(defemit "str::to_ascii_lowercase" () (s) `(to-string (map 'string #'char-ascii-downcase ,s)))
(defemit "str::escape_default" () (s)
  `(both-ends (loop for c across ,s
                    append (coerce (char-escape-default c) 'list))))
(defemit "str::escape_debug" () (s)
  `(both-ends (loop for c across ,s
                    append (coerce (char-escape-debug c) 'list))))
(defemit "str::escape_unicode" () (s)
  `(both-ends (loop for c across ,s
                    append (coerce (char-escape-unicode c) 'list))))
(defemit "str::eq_ignore_ascii_case" () (a b)
  `(string= (map 'string #'char-ascii-upcase ,a)
            (map 'string #'char-ascii-upcase ,b)))
;; (the text itself is changed; and it is come by once: it may be popped off a
;; Vec, or borrowed from a RefCell)
(defemit "str::make_ascii_uppercase" () (s)
  `(let ((s ,s)) (map-into s #'char-ascii-upcase s) nil))
(defemit "str::make_ascii_lowercase" () (s)
  `(let ((s ,s)) (map-into s #'char-ascii-downcase s) nil))

(defemit ("std::string::String::as_str" "std::string::String::as_mut_str"
          "std::string::String::into_boxed_str" "std::string::String::leak")
         () (s)
  s)
(defemit "std::string::String::from_utf16_lossy" () (units) `(string-from-utf16 ,units t))
(defemit "std::string::String::into_bytes" () (s) `(vec-from (str-bytes ,s)))
(defemit "std::string::String::push" () (s c) `(progn (vector-push-extend ,c ,s) nil))
(defemit "std::string::String::pop" () (s)
  `(let ((s ,s)) (if (zerop (length s)) :none (some (vector-pop s)))))
(defemit "std::string::String::clear" () (s) `(progn (setf (fill-pointer ,s) 0) nil))
(defemit "std::string::String::shrink_to_fit" () (s) `(progn ,s nil))
(defemit "std::string::String::shrink_to" () (s n) `(progn ,s ,n nil))
(defemit "std::string::String::retain" () (s f)
  `(let ((s ,s)) (assign-into s (remove-if-not ,f s))))

(defemit "std::str::Utf8Error::error_len" () (e) `(option-of (utf8-error-error-len ,e)))
(defemit "std::string::FromUtf8Error::utf8_error" () (e) e)

;;; ------------------------------------------------------------------
;;; Vec<T>, [T; N] and [T]

;;; What a call of a method of a Vec, of an array or of a slice becomes: the
;;; methods are declared in src/library/std/vec.rs, array.rs and slice.rs.

(defemit ("std::vec::Vec::len" "slice::len") () (v) `(length ,v))
(defemit ("std::vec::Vec::is_empty" "slice::is_empty") () (v) `(zerop (length ,v)))
(defemit ("std::vec::Vec::as_slice" "array::as_slice" "std::vec::Vec::as_mut_slice"
          "array::as_mut_slice" "std::vec::Vec::leak")
    () (v)
  v)
;; (what an element is lent as is the element itself)
(defemit "array::each_ref" () (a) `(copy-seq ,a))
(defemit "array::each_mut" ((elt "T")) (a)
  (if (container-type-p elt)
      `(copy-seq ,a)
      `(let ((a ,a))
         (map-into (make-array (length a)) (let ((at -1)) (lambda () (let ((at (incf at))) (locative (vref a at)))))))))

;;; Pieces of a row that are arrays
(defemit ("slice::as_array" "slice::as_mut_array") ((n "N")) (row) `(slice-whole ,row ,n))
(defemit ("slice::first_chunk" "slice::first_chunk_mut") ((n "N")) (row) `(slice-first-chunk ,row ,n))
(defemit ("slice::last_chunk" "slice::last_chunk_mut") ((n "N")) (row) `(slice-last-chunk ,row ,n))
(defemit ("slice::split_first_chunk" "slice::split_first_chunk_mut") ((n "N")) (row)
  `(slice-first-chunk ,row ,n t))
(defemit ("slice::split_last_chunk" "slice::split_last_chunk_mut") ((n "N")) (row)
  `(slice-last-chunk ,row ,n t))
(defemit "slice::as_chunks" ((n "N")) (row) `(slice-as-chunks ,row ,n))
(defemit "slice::as_rchunks" ((n "N")) (row) `(slice-as-chunks ,row ,n t))
(defemit "slice::array_windows" ((n "N")) (row) `(slice-array-windows ,row ,n))

(defemit "std::vec::Vec::extract_if" ((elt "T")) (v bounds passes)
  `(vec-extract-if ,v ,bounds ,passes ,(not (container-type-p elt))))

(defemit "std::vec::Vec::clear" ((elt "T")) (v)
  (dropping-call elt 'vec-clear 'vec-clear-dropping v))

(defemit "std::vec::Vec::truncate" ((elt "T")) (v n)
  (dropping-call elt 'vec-truncate 'vec-truncate-dropping v n))

(defemit "std::vec::Vec::append" () (v other)
  `(let ((other ,other)) (vec-extend ,v other) (vec-clear other)))

(defemit "std::vec::Vec::dedup" ((elt "T")) (v)
  ;; (what is taken out is dropped; and the `==` is the elements' own)
  (let ((how (and (needs-drop-p elt) `',(drop-descriptor elt)))
        (test (own-tests (held-equal-fn elt elt))))
    (cond (test `(vec-dedup ,v ,how ,@test))
          (how `(vec-dedup-dropping ,v ,how))
          (t `(vec-dedup ,v)))))

(defemit "std::vec::Vec::dedup_by" ((elt "T")) (v same)
  `(vec-dedup-by ,v ,same ,(and (needs-drop-p elt) `',(drop-descriptor elt))
                 ,(not (container-type-p elt))))
(defemit "std::vec::Vec::retain_mut" ((elt "T")) (v keep)
  `(vec-retain-mut ,v ,keep ,(and (needs-drop-p elt) `',(drop-descriptor elt))
                   ,(not (container-type-p elt))))

(defemit "std::vec::Vec::retain" ((elt "T")) (v f)
  `(let ((v ,v))
     (assign-into v (remove-if-not
                     ,(if (needs-drop-p elt)
                          `(dropping-unless ,f ',(drop-descriptor elt))
                          f)
                     v))))

(defemit "std::vec::Vec::extend_from_slice" ((elt "T")) (v items)
  `(vec-extend ,v ,(clone-form items (list :vec elt))))

(defemit "std::vec::Vec::extend_from_within" ((elt "T")) (v part)
  `(let* ((v ,v) (part (slice-of v ,part)))
     (vec-extend v ,(clone-form 'part (list :vec elt)))))

(defemit "std::vec::Vec::resize" ((elt "T")) (v n value)
  (let ((drop (drop-descriptor elt)) (clone (clone-how elt)))
    `(vec-resize ,v ,n ,value ,@(cond (clone `(',drop ,@clone))
                                      (drop `(',drop))))))

(defemit "std::vec::Vec::capacity" () (v) `(array-dimension ,v 0))
(defemit "std::vec::Vec::shrink_to_fit" () (v) `(progn ,v nil))
(defemit "std::vec::Vec::shrink_to" () (v n) `(progn ,v ,n nil))

;; (an array gives its elements away one at a time: what is made is another array)
(defemit "std::array::from_fn" ((n "N")) (make)
  `(let ((make ,make) (row (make-array ,n)))
     (dotimes (i ,n row) (setf (svref row i) (funcall (the function make) i)))))
(defemit "std::array::from_ref" () (one) `(vector ,one))
(defemit "array::map" () (a f) `(map 'simple-vector ,f ,a))

(defemit "slice::first_mut" ((elt "T")) (v)
  (if (container-type-p elt) `(vec-first ,v) `(vec-get-mut ,v 0)))

(defemit "slice::last_mut" ((elt "T")) (v)
  (if (container-type-p elt)
      `(vec-last ,v)
      `(let ((v ,v)) (vec-get-mut v (1- (length v))))))

(defemit "slice::get" ((by "I")) (v i)
  (if (int-type-p by) `(vec-get ,v ,i) (part-by-range-form v i by)))
(defemit "slice::get_mut" ((elt "T") (by "I")) (v i)
  (cond ((not (int-type-p by)) (part-by-range-form v i by))
        ((container-type-p elt) `(vec-get ,v ,i))
        (t `(vec-get-mut ,v ,i))))

(defemit "slice::iter_mut" ((elt "T")) (v)
  (if (container-type-p elt) `(vec-iter ,v) `(vec-iter-mut ,v)))

(defemit ("slice::chunks_exact" "slice::chunks_exact_mut") () (v n) `(vec-chunks ,v ,n t))
(defemit ("slice::rchunks" "slice::rchunks_mut") () (v n) `(vec-chunks ,v ,n nil t))
(defemit ("slice::rchunks_exact" "slice::rchunks_exact_mut") () (v n) `(vec-chunks ,v ,n t t))

;; (a slice that may be changed is cut up as any other is: a part of it is a
;; view of the same elements)
(defemit ("slice::split" "slice::split_mut") () (v f) `(slice-split ,v ,f))
(defemit ("slice::split_inclusive" "slice::split_inclusive_mut") () (v f)
  `(slice-split ,v ,f :keep t))
(defemit ("slice::rsplit" "slice::rsplit_mut") () (v f) `(slice-split ,v ,f :from-end t))
(defemit ("slice::splitn" "slice::splitn_mut") () (v n f)
  `(let ((v ,v) (n ,n)) (slice-split v ,f :limit n)))
(defemit ("slice::rsplitn" "slice::rsplitn_mut") () (v n f)
  `(let ((v ,v) (n ,n)) (slice-split v ,f :limit n :from-end t)))
(defemit "slice::split_first_mut" ((elt "T")) (v)
  `(vec-split-first-mut ,v ,(not (container-type-p elt))))
(defemit "slice::split_last_mut" ((elt "T")) (v)
  `(vec-split-last-mut ,v ,(not (container-type-p elt))))
(defemit "slice::strip_prefix" ((elt "T")) (v part)
  `(slice-strip ,v ,part nil ,@(own-tests (held-equal-fn elt elt))))
(defemit "slice::strip_suffix" ((elt "T")) (v part)
  `(slice-strip ,v ,part t ,@(own-tests (held-equal-fn elt elt))))

(defemit "slice::contains" ((elt "T")) (v x)
  (bool `(find ,x ,v :test ,(held-equal-fn elt elt))))

(defemit "slice::binary_search" ((elt "T")) (v x)
  `(vec-binary-search ,v ,x ,@(own-orders (held-order-fn :cmp elt elt))))

(defemit "slice::reverse" () (v) `(let ((v ,v)) (replace v (reverse v)) nil))

;; (by the `cmp` of what is sorted, where its type has one: see gen-compare.lisp)
(defemit ("slice::sort" "slice::sort_unstable") ((elt "T")) (v)
  (let ((order (held-order-fn :cmp elt elt)))
    (if order `(vec-sort-by ,v ,order) `(vec-sort ,v))))

(defemit ("slice::sort_by_key" "slice::sort_unstable_by_key" "slice::sort_by_cached_key")
    ((by "K")) (v key)
  `(let ((key ,key))
     (vec-sort ,v (lambda (a b)
                    ,(held-less-form '(funcall key a) by '(funcall key b) by)))))

(defemit "slice::fill" ((elt "T")) (v x)
  (let ((drop (drop-descriptor elt)) (clone (clone-how elt)))
    `(slice-fill ,v ,x ,@(cond (clone `(',drop ,@clone))
                               (drop `(',drop))))))

(defemit "slice::clone_from_slice" ((elt "T")) (v from)
  `(slice-clone-from ,v ,from ',(drop-descriptor elt) ,@(clone-how elt)))

(defemit "slice::to_vec" ((elt "T")) (v) `(to-vec ,v ,@(clone-how elt)))

(defun text-is-between-p (elt)
  "Is ELT, the type of what a slice holds that is put together, text, or
something that is lent as text? Else it is a row."
  (let ((elt (prune elt)))
    (or (member elt '(:str :string))
        (let ((held (or (and (member (type-head elt) '(:ref :box)) (car (last elt)))
                        (rc-inner elt)
                        (cow-inner elt))))
          (and held (eq (prune held) :str))))))

(defun texts-form (form elt)
  "The form of a row of text or of rows, where FORM is of a row of what lends it, of the
type ELT: itself, but where each is in an Rc or a Cow."
  (if (or (rc-inner (prune elt)) (cow-inner (prune elt)))
      `(map 'simple-vector (lambda (held) ,(target-form 'held elt)) ,form)
      form))

(defun refuse-own-items (elt)
  "Refuse to put together a row of ELT, where that is a type of the program's
own, which is text or a row itself by what its `impl Borrow` lends."
  (when (eq (type-head (prune elt)) :adt)
    (refuse-own-borrow elt (if (implements-p elt (std-trait "Borrow") '(:str))
                               :str
                               (list :slice (list :param "_"))))))

(defemit "slice::concat" ((elt "T")) (v)
  (refuse-own-items elt)
  (if (text-is-between-p elt) `(vec-join ,(texts-form v elt) "") `(vec-concat ,(texts-form v elt))))

(defemit "slice::join" ((elt "T") (between "Between")) (v with)
  (refuse-own-items elt)
  (cond ((text-is-between-p elt) `(vec-join ,(texts-form v elt) ,with))
        ((eq (type-head (prune (third between))) :slice) `(rows-join ,(texts-form v elt) ,with))
        (t `(rows-join ,(texts-form v elt) (vector ,with)))))

;;; ------------------------------------------------------------------
;;; Option<T> and Result<T, E>

(defun deref-target (ty)
  "What a `&T` to the type TY derefs to, where that is the value itself when
the program runs: a str for a String, a slice for a Vec, a Path for a
PathBuf, an OsStr for an OsString, what is in it for a Box. NIL for any other
type. (The `Target` of the library's `Deref` for each: src/library/std.rs.)"
  (let ((ty (prune ty)))
    (case ty
      (:string :str)
      (:path-buf :path)
      (:os-string :os-str)
      (:c-string :c-str)
      (t (case (type-head ty)
           (:vec (list :slice (second ty)))
           (:box (second ty)))))))

;;; What a call of a method of an Option becomes: the methods are declared in
;;; src/library/std/option.rs.

(defun target-form (form ty)
  "The form of what a value of the type TY dereferences to, where FORM is of
a reference to one: FORM itself where that is the same value when the program
runs, as a String is the str, and a Box what is in it."
  (if (deref-target ty)
      form
      (values (deref-all form ty nil nil 1))))

(defemit "std::vec::IntoIter::peek_mut" ((item "I::Item")) (it)
  `(iter-peek-mut ,it ,(container-type-p item)))

(defemit "std::option::Option::unwrap" ((inner "T")) (o)
  (let ((type (cl-type inner)))
    (if (eq type t) `(unwrap ,o) `(unwrap ,o ',type))))

(defemit "std::option::Option::expect" ((inner "T")) (o msg)
  `(expect ,o ,msg ',(cl-type inner)))

(defemit "std::option::Option::unwrap_or" ((inner "T")) (o otherwise)
  (dropping-call inner 'unwrap-or 'unwrap-or-dropping o otherwise))

(defemit "std::option::Option::unwrap_or_default" ((inner "T")) (o)
  ;; (made only if it is wanted)
  `(let ((o ,o))
     (if (some-p o) (some-value o) ,(default-form inner))))

(defemit "std::option::Option::unwrap_or_else" () (o f)
  `(let ((o ,o)) (if (some-p o) (some-value o) (funcall ,f))))

(defemit "std::option::Option::is_some" () (o) `(some-p ,o))

(defemit "std::option::Option::is_none" () (o) `(eq ,o :none))

(defemit "std::option::Option::is_some_and" () (o f)
  `(let ((o ,o)) (and (some-p o) (funcall ,f (some-value o)))))

(defemit "std::option::Option::map_or" ((u "U")) (o default f)
  `(let ((o ,o) (d ,default))
     (if (some-p o) ,(discard-after u 'd `(funcall ,f (some-value o))) d)))

(defemit "std::option::Option::filter" ((ty "Self")) (o f)
  `(let ((o ,o))
     (if (and (some-p o) (funcall ,f (some-value o))) o ,(discard ty 'o :none))))

(defemit "std::option::Option::or" ((ty "Self")) (o other)
  `(let ((o ,o) (b ,other))
     (if (some-p o) ,(discard ty 'b 'o) b)))

(defemit "std::option::Option::xor" ((ty "Self")) (o other)
  `(let ((o ,o) (b ,other))
     (cond ((and (some-p o) (eq b :none)) o)
           ((and (eq o :none) (some-p b)) b)
           (t ,(discard ty 'o (discard ty 'b :none))))))

(defemit "std::option::Option::and" ((ty "Self") (u "U")) (o other)
  `(let ((o ,o) (b ,other))
     (if (some-p o) ,(discard ty 'o 'b) ,(discard (list :option u) 'b :none))))

(defemit "std::option::Option::zip" ((ty "Self") (u "U")) (o other)
  `(let ((o ,o) (b ,other))
     (if (and (some-p o) (some-p b))
         (some (vector (some-value o) (some-value b)))
         ,(discard ty 'o (discard (list :option u) 'b :none)))))

(defemit "std::option::Option::ok_or_else" () (o f)
  `(let ((o ,o)) (if (some-p o) (ok (some-value o)) (err (funcall ,f)))))

(defemit "std::option::Option::map_or_else" () (o d f)
  `(let ((o ,o)) (if (some-p o) (funcall ,f (some-value o)) (funcall ,d))))

(defemit "std::option::Option::flatten" () (o)
  `(let ((o ,o)) (if (some-p o) (some-value o) :none)))

(defemit "std::option::Option::or_else" () (o f)
  `(let ((o ,o)) (if (some-p o) o (funcall ,f))))

(defemit "std::option::Option::ok_or" ((e "E")) (o error)
  `(let ((o ,o) (e ,error))
     (if (some-p o) ,(discard e 'e '(ok (some-value o))) (err e))))

(defemit "std::option::Option::insert" ((ty "Self") (inner "T")) (o value)
  `(option-insert ,o ,value ,(container-type-p inner) ',(drop-descriptor ty)))

(defemit "std::option::Option::get_or_insert" ((inner "T")) (o value)
  (if (needs-drop-p inner)
      ;; where something is there, the value is not wanted
      `(let* ((option ,o) (given ,value) (taken nil))
         (prog1 (option-get-or-insert option (lambda () (setf taken t) given)
                                      ,(container-type-p inner))
           (unless taken ,(drop-form 'given inner))))
      `(let* ((option ,o) (given ,value))
         (option-get-or-insert option (lambda () given) ,(container-type-p inner)))))

(defemit "std::option::Option::get_or_insert_with" ((inner "T")) (o make)
  `(option-get-or-insert ,o ,make ,(container-type-p inner)))

(defemit "std::option::Option::as_ref" () (o) o)

(defemit "std::option::Option::as_mut" ((inner "T")) (o)
  `(option-as-mut ,o ,(container-type-p inner)))

(defemit ("std::option::Option::cloned" "std::option::Option::copied") ((inner "T")) (o)
  (clone-form o (list :option inner)))

(defemit "std::option::Option::iter" () (o) `(as-iter ,o))

;;; What a call of a method of a Result becomes: the methods are declared in
;;; src/library/std/result.rs.

(defun shown-by-debug (type)
  "The form of a function that gives what `{:?}` shows of a value of TYPE."
  `(lambda (x) (debug-string x ,(quoted-type type))))

;; (what was there instead is shown by the panic)
(defemit "std::result::Result::unwrap" ((okt "T") (errt "E")) (r)
  `(unwrap-result ,r ,(shown-by-debug errt) ',(cl-type okt)))

(defemit "std::result::Result::expect" ((okt "T") (errt "E")) (r msg)
  `(expect-result ,r ,msg ,(shown-by-debug errt) ',(cl-type okt)))

(defemit "std::result::Result::unwrap_err" ((okt "T")) (r)
  `(unwrap-err ,r ,(shown-by-debug okt)))

(defemit "std::result::Result::unwrap_or" ((okt "T") (errt "E")) (r d)
  `(let ((r ,r) (d ,d))
     (if (ok-p r) ,(discard okt 'd '(ok-value r)) ,(discard errt '(err-value r) 'd))))

(defemit "std::result::Result::unwrap_or_default" ((okt "T") (errt "E")) (r)
  ;; (made only if it is wanted)
  `(let ((r ,r))
     (if (ok-p r) (ok-value r) ,(discard errt '(err-value r) (default-form okt)))))

(defemit "std::result::Result::unwrap_or_else" () (r f)
  `(let ((r ,r)) (if (ok-p r) (ok-value r) (funcall ,f (err-value r)))))

(defemit "std::result::Result::is_ok" () (r) `(ok-p ,r))

(defemit "std::result::Result::is_err" () (r) `(err-p ,r))

(defemit "std::result::Result::is_ok_and" ((errt "E")) (r f)
  `(let ((r ,r))
     (if (ok-p r) (funcall ,f (ok-value r)) ,(discard errt '(err-value r) nil))))

(defemit "std::result::Result::is_err_and" ((okt "T")) (r f)
  `(let ((r ,r))
     (if (err-p r) (funcall ,f (err-value r)) ,(discard okt '(ok-value r) nil))))

(defemit "std::result::Result::map_or" ((errt "E") (u "U")) (r default f)
  `(let ((r ,r) (d ,default))
     (if (ok-p r)
         ,(discard-after u 'd `(funcall ,f (ok-value r)))
         ,(discard errt '(err-value r) 'd))))

(defemit "std::result::Result::map_or_else" () (r d f)
  `(let ((r ,r))
     (if (ok-p r) (funcall ,f (ok-value r)) (funcall ,d (err-value r)))))

(defemit "std::result::Result::ok" ((errt "E")) (r)
  `(let ((r ,r)) (if (ok-p r) (some (ok-value r)) ,(discard errt '(err-value r) :none))))

(defemit "std::result::Result::err" ((okt "T")) (r)
  `(let ((r ,r)) (if (err-p r) (some (err-value r)) ,(discard okt '(ok-value r) :none))))

(defemit "std::result::Result::map" () (r f)
  `(let ((r ,r)) (if (ok-p r) (ok (funcall ,f (ok-value r))) r)))

(defemit "std::result::Result::map_err" () (r f)
  `(let ((r ,r)) (if (err-p r) (err (funcall ,f (err-value r))) r)))

(defemit "std::result::Result::and_then" () (r f)
  `(let ((r ,r)) (if (ok-p r) (funcall ,f (ok-value r)) r)))

(defemit "std::result::Result::as_ref" () (r) r)

;;; ------------------------------------------------------------------
;;; `extend`. What a value of one of the library's types takes more of is
;;; what the table has an `impl Extend` of its type for (src/library/std.rs):
;;; a Vec takes its items, and references to them where a copy of each will
;;; do; a String takes chars and pieces of text; a PathBuf takes parts. What
;;; each does with them is its own, and is built in.

;;; ------------------------------------------------------------------
;;; Iterators

;;; They are declared in src/library/std/iter.rs, as functions of the one type
;;; that an iterator is here. Here is what a call of one becomes, where that is
;;; no call of a function of the runtime's by itself.

(defun gone-through-form (form ty)
  "FORM computes a value of the type TY, anything that a `for` could go
through: the iterator that goes through it. (What the runtime tells apart by
itself, a row, an Option or a Result, is that iterator as it is.)"
  (let* ((ty (prune ty))
         (ref (ref-type-p ty))
         (inner (if ref (prune (third ty)) ty)))
    (cond ((hash-iteration ty) (hash-iter-form form ty))
          ((range-kind ty) (range-iter-form form ty))
          ;; each thing of a row that is lent to be changed is a place
          ((and ref (second ty) (member (type-head inner) '(:vec :array :slice))
                (not (container-type-p (second inner))))
           `(vec-iter-mut ,form))
          ((and (not ref) (iterator-impl ty)) (user-iter-form form (iterator-impl ty)))
          ((into-iterator-impl ty) (into-iter-form form (into-iterator-impl ty)))
          ;; (a Box is what it holds, and so is a `&mut` of an object)
          ((and (iterator-behind ty) (not (into-iterator-impl inner))
                (or (eq (type-head ty) :box) (iterator-impl (iterator-behind ty))))
           (gone-through-form form (iterator-behind ty)))
          (t form))))

(defun flattened-form (it each)
  "IT is an iterator, and EACH the type of what it gives: the iterator of
what those hold, one after another."
  (let* ((held (gensym "HELD"))
         (through (gone-through-form held each)))
    `(iter-flatten ,(if (eq through held) it `(iter-map ,it (lambda (,held) ,through))))))

(defemit "std::iter::Iterator::flat_map" ((each "U")) (it f)
  (flattened-form `(iter-map ,it ,f) each))
(defemit "std::iter::Iterator::flatten" ((each "Self::Item")) (it) (flattened-form it each))
(defemit ("std::iter::Iterator::fuse" "std::iter::Iterator::by_ref") () (it) it)
(defemit ("std::iter::Iterator::cloned" "std::iter::Iterator::copied") ((each "T")) (it)
  `(iter-cloned ,it ,@(clone-how each)))
(defemit "std::iter::Iterator::scan" ((state "S")) (it start f)
  `(iter-scan ,it ,start ,f ,(not (container-type-p state))))

;;; What is put in order is, where its type has an order of its own, by that:
;;; HELD-ORDER-FN, docs/adr/0022.

(macrolet ((by-order (name plain by)
             `(defemit ,name ((each "Self::Item")) (it)
                (let ((order (held-order-fn :cmp each each)))
                  (if order (list ',by it order) (list ',plain it)))))
           (by-key (name fn)
             `(defemit ,name ((key "B")) (it f)
                (list* ',fn it f (own-orders (held-order-fn :cmp key key))))))
  (by-order "std::iter::Iterator::min" iter-min iter-min-by)
  (by-order "std::iter::Iterator::max" iter-max iter-max-by)
  (by-key "std::iter::Iterator::min_by_key" iter-min-by-key)
  (by-key "std::iter::Iterator::max_by_key" iter-max-by-key))

(defemit "std::iter::Iterator::eq" ((mine "Self::Item") (theirs "I::Item")) (a b)
  `(iter-equal ,a ,b ,@(own-tests (held-equal-fn mine theirs))))
(defemit "std::iter::Iterator::ne" ((mine "Self::Item") (theirs "I::Item")) (a b)
  `(not (iter-equal ,a ,b ,@(own-tests (held-equal-fn mine theirs)))))
(defemit "std::iter::Iterator::cmp" ((each "Self::Item")) (a b)
  `(iter-cmp ,a ,b ,@(own-orders (held-order-fn :cmp each each))))

(defun iter-partial-cmp-form (a b mine theirs)
  "`a.partial_cmp(b)` of two iterators, over things of the types MINE and THEIRS."
  `(iter-partial-cmp ,a ,b ,@(own-orders (held-order-fn :partial-cmp mine theirs))))
(defemit "std::iter::Iterator::partial_cmp" ((mine "Self::Item") (theirs "I::Item")) (a b)
  (iter-partial-cmp-form a b mine theirs))
(macrolet ((test (name op)
             `(defemit ,name ((mine "Self::Item") (theirs "I::Item")) (a b)
                (list 'ordering-test ,op (iter-partial-cmp-form a b mine theirs)))))
  (test "std::iter::Iterator::lt" :lt)
  (test "std::iter::Iterator::le" :le)
  (test "std::iter::Iterator::gt" :gt)
  (test "std::iter::Iterator::ge" :ge))

;;; `sum` and `product`. The Lisp for each is chosen by the type that is made.
;;; That there is an `impl Sum` for it is what the declaration asks: of a number
;;; there is one from numbers of its own type and from references to them; of
;;; an Option or a Result, from Options or Results of what its value is made of,
;;; for as long as they are Some or Ok; and what a program has an impl of its own
;;; for has a `sum` that is what is called.

(defun summing-impl (ret item product &optional choose)
  "The program's own `impl Sum<ITEM> for RET` (`Product`, where PRODUCT), if
it has one. With CHOOSE, that is the one to be used: the types are held to
what it says, and the answer is its `sum`, an FSIG."
  (let ((impl (and (not (tv-p (prune ret)))
                   (find-if (lambda (impl)
                              (and (could-unify (timpl-self-type impl) ret)
                                   (could-unify (timpl-first-arg impl) item)))
                            (program-impls-of (std-trait (if product "Product" "Sum")) ret)))))
    (cond ((not (and impl choose)) impl)
          (t (unify (timpl-self-type impl) ret)
             (unify (timpl-first-arg impl) item)
             (note-chosen (gethash (if product "product" "sum") (timpl-methods impl)))))))

(defun summed-form (it made item product)
  "The form that makes a value of the type MADE of what the iterator IT gives,
things of the type ITEM, by adding them up; or by multiplying them, where
PRODUCT."
  (let ((made (prune made))
        (item (prune item))
        (fn (if product 'iter-product 'iter-sum))
        (identity (if product 1 0)))
    (cond ((summing-impl made item product)
           (call-form (summing-impl made item product t) it))
          ;; (a sum of floats starts from the nought that leaves a negative
          ;; nought as it is: so that is what the sum of none is, as in Rust)
          ((float-type-p made)
           `(,fn ,it ,(if product (float identity (float-zero made)) (- (float-zero made)))))
          ((eq made :duration) `(duration-sum ,it))
          ((wrapper-inner made)
           `(iter-fold ,it (,(adt-ctor (adt-of made)) ,identity)
                       (lambda (so-far more)
                         ,(multiple-value-bind (more type) (deref-all 'more item)
                            (wrapped-form (if product :mul :add) made 'so-far type more)))))
          ;; the same of what the Somes or the Oks hold, for as long as they come
          ((member (type-head made) '(:option :result))
           (let ((held (gensym "HELD")))
             `(iter-fold-while ,it
                               (lambda (,held)
                                 ,(summed-form held (second made) (second item) product))
                               ,(eq (car made) :option))))
          ;; (of integers each step can overflow, as `+` and `*` can: a panic,
          ;; or in a release build the number that is left)
          (t (let ((int (final-int made)))
               `(,fn ,it ,identity ,(int-bits int) ,(int-signed-p int)
                     ,@(unless *overflow-checks* '(t))))))))

(defemit "std::iter::Iterator::sum" ((made "S") (item "Self::Item")) (it)
  (summed-form it made item nil))
(defemit "std::iter::Iterator::product" ((made "P") (item "Self::Item")) (it)
  (summed-form it made item t))

(defun stopping-how (type)
  "How a value of the type TYPE says whether to go on: three functions, one
that is true of what is gone on with, one that gives what that holds, and one
that makes it. TYPE is an Option, which stops at a None, a Result, at an Err, or
a ControlFlow, at a Break: what the library's trait `Try` is implemented for."
  (ecase (type-head (prune type))
    (:option '(#'some-p #'some-value #'some))
    (:result '(#'ok-p #'ok-value #'ok))
    (:adt (let ((going (find "Continue" (adt-variants (adt-of type))
                             :key #'variant-name :test #'string=)))
            `((lambda (said) (typep said ',(variant-sym going)))
              #',(field-accessor (first (variant-fields going)))
              #',(variant-ctor going))))))

(defemit "std::iter::Iterator::try_fold" ((made "R")) (it start each)
  `(iter-try-fold ,it ,start ,each ,@(stopping-how made)))
(defemit "std::iter::DoubleEndedIterator::try_rfold" ((made "R")) (it start each)
  `(iter-try-fold (iter-rev ,it) ,start ,each ,@(stopping-how made)))
(defemit "std::iter::Iterator::try_for_each" ((made "R")) (it each)
  `(iter-try-for-each ,it ,each ,@(stopping-how made)))

(defun collecting-impl (wanted item &optional choose)
  "The program's own `impl FromIterator<ITEM> for WANTED`, if it has one. With
CHOOSE, that is the one to be used: the types are held to what it says, and
the answer is its `from_iter`, an FSIG."
  (let ((impl (and (not (tv-p (prune wanted)))
                   (find-if (lambda (impl)
                              (and (could-unify (timpl-self-type impl) wanted)
                                   (could-unify (timpl-first-arg impl) item)))
                            (program-impls-of (std-trait "FromIterator") wanted)))))
    (cond ((not (and impl choose)) impl)
          (t (unify (timpl-self-type impl) wanted)
             (unify (timpl-first-arg impl) item)
             (note-chosen (gethash "from_iter" (timpl-methods impl)))))))

(defun collection-of (wanted item)
  "What collect() makes of an iterator of ITEM when WANTED is asked of it:
\(values type how), HOW being a function from the form of the iterator to the
form that collects it. NIL if such items do not collect into that."
  (let ((wanted (prune wanted)) (item (prune item)))
    (cond ;; (text, a path: of pieces that are each in a Cow)
          ((and (cow-inner item)
                (or (member wanted '(:string :path-buf :os-string)) (equal wanted '(:box :str))))
           (multiple-value-bind (made how) (collection-of wanted (cow-inner item))
             (and made (values made (lambda (it) (funcall how `(iter-behind-cows ,it)))))))
          ;; into a Cow: one that owns what is made
          ((cow-inner wanted)
           (multiple-value-bind (made how) (collection-of (cow-owns wanted) item)
             (and made (values wanted (lambda (it) `(make-cow-owned ,(funcall how it)))))))
          ((or (eq wanted :string)    ; of chars, or of pieces of text, borrowed or not
               (equal wanted '(:box :str))) ; (a `Box<str>` is the String that it is held as)
           (let ((bare (prune (peel item))))
             (and (or (member bare '(:char :str :string))
                      (and (tv-p bare) (eq (tv-kind bare) :any)))
                  (values wanted (lambda (it) `(iter-collect-string ,it))))))
          ;; a path of its parts, and an OsString of its pieces
          ((eq wanted :path-buf) (values wanted (lambda (it) `(iter-collect-path ,it))))
          ((eq wanted :os-string) (values wanted (lambda (it) `(iter-collect-os-string ,it))))
          ;; a row that is in a Box is the Vec that it is held as, and one
          ;; that is in an Rc or an Arc is that Vec in it
          ((and (eq (type-head wanted) :box) (eq (type-head (prune (second wanted))) :slice))
           (and (unify item (second (prune (second wanted))))
                (values wanted (lambda (it) `(iter-collect ,it)))))
          ((and (rc-inner wanted) (eq (type-head (prune (rc-inner wanted))) :slice))
           (and (unify item (second (prune (rc-inner wanted))))
                (values wanted (lambda (it) `(make-rc (iter-collect ,it))))))
          ;; a type of the program's own, by its `impl FromIterator`
          ((collecting-impl wanted item)
           (let ((sig (collecting-impl wanted item t)))
             (values wanted (lambda (it) (call-form sig it)))))
          ;; nothing: the iterator is run for what it does
          ((eq wanted :unit)
           (and (unify item :unit) (values :unit (lambda (it) `(progn (iter-count ,it) nil)))))
          ;; pairs into a HashMap, and anything into a HashSet
          ((map-type-p wanted)
           (and (unify item (list :tuple (third wanted) (fourth wanted)))
                (values wanted (lambda (it) (collect-form wanted it)))))
          ((set-type-p wanted)
           (and (unify item (third wanted))
                (values wanted (lambda (it) (collect-form wanted it)))))
          ;; a VecDeque or a LinkedList is the Vec that would have been made,
          ;; and a BinaryHeap is a heap made of it
          ((row-like-p wanted)
           (and (unify item (third wanted))
                (values wanted (lambda (it) (row-collect-form wanted it)))))
          ;; a Result of all that the Oks hold, or the first Err; and the same of Options
          ((and (member (type-head wanted) '(:result :option))
                (or (eq (type-head item) (car wanted))
                    (and (tv-p item)
                         (unify item (if (eq (car wanted) :result)
                                         (list :result (fresh) (fresh))
                                         (list :option (fresh))))
                         (setf item (prune item)))))
           (multiple-value-bind (inner how) (collection-of (second wanted) (second item))
             (and inner
                  (unify (second wanted) inner)
                  (or (eq (car wanted) :option) (unify (third wanted) (third item)))
                  (values wanted
                          (lambda (it)
                            (let ((items (gensym "ITEMS")))
                              `(,(if (eq (car wanted) :result) 'iter-collect-ok 'iter-collect-some)
                                ,it (lambda (,items) ,(funcall how items)))))))))
          (t (let ((ret (list :vec item)))
               (and (unify wanted ret) (values ret (lambda (it) `(iter-collect ,it)))))))))

(defun collected-form (it wanted item)
  "The form that makes a WANTED of what the iterator IT gives, things of the
type ITEM."
  (multiple-value-bind (made how) (collection-of wanted item)
    (if made
        (funcall how it)
        (not-carried-out (format nil "a `~A` made of items of the type `~A`"
                                 (type-string wanted) (type-string item))))))

(defemit "std::default::Default::default" ((made "Self")) () (default-form made))
(defemit "std::str::FromStr::from_str" ((made "Self")) (text)
  (text-reading-form (find-text-reading made) text made))
(defemit "std::iter::FromIterator::from_iter" ((made "Self") (item "A")) (items)
  (collected-form items made item))
(defemit "std::iter::Iterator::collect" ((wanted "B") (item "Self::Item")) (it)
  (collected-form it wanted item))

;;; `partition` and `unzip` make two of whatever is `Default + Extend`. The
;;; runtime makes two Vecs, and what is no Vec is made of the one that it would
;;; have been. A type of the program's own is extended with each item as it
;;; comes, by its own `extend`, as it is in Rust.

(defun extending-impl (ty item)
  "The `extend` of the program's own `impl Extend<ITEM> for TY`, an FSIG, if
it has one, the types being known."
  (let ((impl (find-if (lambda (impl)
                         (and (could-unify (timpl-self-type impl) ty)
                              (could-unify (timpl-first-arg impl) item)))
                       (program-impls-of (std-trait "Extend") ty))))
    (and impl (gethash "extend" (timpl-methods impl)))))

(defun extending-arguments (ty item)
  "What the runtime is told of a TY that it is to extend with things of the
type ITEM one at a time: how an empty one is made, and how one is put in. Two
NILs for a Vec, and for what is made of a Vec afterwards."
  (let ((extend (extending-impl ty item)))
    (cond ((null extend) (list nil nil))
          ((not (container-type-p ty))
           (not-carried-out (format nil "`partition` or `unzip` into the type `~A`" (type-string ty))))
          (t `((lambda () ,(default-form ty))
               (lambda (to item) ,(call-form extend 'to '(list-iter (list item)))))))))

(defun extended-form (row ty item)
  "ROW computes the Vec of the things of the type ITEM that a TY is to be
extended with, which was empty: the TY that is then there."
  (let* ((item (prune item))
         (copies (and (ref-type-p item) (not (equal (resolve item) (resolve (second-of-row ty))))))
         (kept (if copies (third item) item)))
    (cond ((extending-impl ty item) row) ; the runtime has made it
          ;; references are given, and what is kept is copies
          ((and copies (not (collection-of ty item)))
           (if (and (eq (type-head (prune ty)) :vec) (equal (clone-form 'x kept) 'x))
               row
               (collected-form `(iter-cloned (vec-iter ,row) ,@(clone-how kept)) ty kept)))
          ((eq (type-head (prune ty)) :vec) row)
          (t (collected-form `(vec-iter ,row) ty item)))))

(defun second-of-row (ty)
  "What a Vec is of, where TY is one."
  (let ((ty (prune ty))) (and (eq (type-head ty) :vec) (second ty))))

(defun two-extended-form (form a item-a b item-b)
  "FORM computes the two rows that are to be extended into an A and a B, as a
pair: the form of the pair of those."
  (let* ((pair (gensym "PAIR"))
         (first (extended-form `(svref ,pair 0) a item-a))
         (second (extended-form `(svref ,pair 1) b item-b)))
    (if (and (equal first `(svref ,pair 0)) (equal second `(svref ,pair 1)))
        form
        `(let ((,pair ,form)) (vector ,first ,second)))))

(defun trailing-nils-off (list)
  "LIST without the NILs at its end."
  (let ((last (position nil list :test-not #'eq :from-end t)))
    (subseq list 0 (if last (1+ last) 0))))

(defemit "std::iter::Iterator::partition" ((made "B") (item "Self::Item")) (it goes-first)
  (two-extended-form `(iter-partition ,it ,goes-first
                                      ,@(trailing-nils-off (extending-arguments made item)))
                     made item made item))

(defemit "std::iter::Iterator::unzip" ((as "A") (bs "B") (from-a "FromA") (from-b "FromB")) (it)
  (two-extended-form `(iter-unzip ,it ,@(trailing-nils-off
                                         (append (extending-arguments from-a as)
                                                 (extending-arguments from-b bs))))
                     from-a as from-b bs))

;;; ------------------------------------------------------------------
;;; Dispatch

(defun text-iter-type-p (ty)
  "Is TY an iterator that `{}` prints? One of chars is taken to be, as what
`char::to_uppercase` gives is, and one of bytes, as what `escape_ascii` gives."
  (let ((ty (prune ty)))
    (and (consp ty) (eq (car ty) :iter) (member (prune (second ty)) '(:char :u8)) t)))

;;; What a trait gives whatever implements it. Each is declared in the trait,
;;; in src/library/std/, and here is what a call of it becomes, by the type
;;; that `Self` is: whether a type has it is the table's to say
;;; (docs/adr/0021). Where an impl of the program's says what is done, a form
;;; made here calls that, wherever in the type it is met.

(defun cloned-form (form type)
  "A form for a clone of the value of FORM, of the type TYPE: a Box as much as
any. What a Box holds of a str or of a row is a String or a Vec."
  (let* ((type (unpinned type))
         (held (and (eq (type-head type) :box) (prune (second type))))
         (type (if held (or (held-as-owned held) held) type)))
    (cond ;; a pointer, or a sender, and not what it leads to
      ((member (type-head type) '(:std))
       (case (second type)
         ((rc arc) `(rc-clone ,form))
         ((weak sync-weak) `(weak-clone ,form))
         ((sender sync-sender) `(sender-clone ,form))
         (t (clone-form form type))))
      ;; (a closure may own what it took, for all that its type is one Rust copies)
      ((maybe-owning-p type) `(clone-value ,form))
      ((and (copy-type-p type) (not (needs-copy-p type))) form)
      (t (clone-form form type)))))

(defemit "std::clone::Clone::clone" ((type "Self")) (x) (cloned-form x type))

;; `*a = b.clone()`: the clone is made, and then what was there is dropped. (A
;; Vec does that with each thing in it in turn, in the places that it has.)
(defemit "std::clone::Clone::clone_from" ((type "Self")) (place from)
  (cond ((and (eq (type-head type) :vec) (needs-drop-p type))
         (let ((elt (second type)))
           `(vec-clone-from ,place ,from ',(drop-descriptor elt) ,@(clone-how elt))))
        ((container-type-p type) (assign-into-form place (cloned-form from type) type))
        ((needs-drop-p type)
         `(let* ((target ,place) (new ,(cloned-form from type)))
            ,(drop-form `(shiftf (loc-value target) new) type)
            nil))
        (t `(progn (setf (loc-value ,place) ,(cloned-form from type)) nil))))

(defun owned-form (x type)
  "The form of what owns a thing like the one that X, a form of a `&` to a
TYPE, refers to: `x.to_owned()`."
  (let ((owned (held-as-owned type)))
    (cond ((eq owned :string) `(to-string ,x))
          ((eq owned :c-string) x)      ; (nothing changes one)
          ((eq owned :path-buf) `(fs-path-from ,x))
          ((eq owned :os-string) `(to-string ,x))
          (owned `(to-vec ,x ,@(clone-how (second (prune type)))))
          (t (cloned-form x type)))))

(defemit "std::borrow::ToOwned::to_owned" ((type "Self")) (x) (owned-form x type))

(defemit "std::string::ToString::to_string" ((type "Self")) (x)
  (multiple-value-bind (x type) (deref-all x type)
    (if (member type '(:str :string))
        `(to-string ,x)
        (multiple-value-bind (directive argument) (format-directive x type nil)
          (if (shown-by-a-call-p argument)
              `(text-for-to-string (catch 'fmt-failed (fmt ,directive ,argument)))
              `(fmt ,directive ,argument))))))

(defun comparison-form (op a ta b tb)
  "The comparison OP of the values of the forms A and B, of the types TA and
TB, references and all."
  (multiple-value-bind (a ta) (deref-all a ta)
    (multiple-value-bind (b tb) (deref-all b tb)
      (compare-values op a b ta tb))))

(defemit "std::cmp::PartialEq::eq" ((left "Self") (right "Rhs")) (a b)
  (comparison-form :eq a left b right))
(defemit "std::cmp::PartialEq::ne" ((left "Self") (right "Rhs")) (a b)
  (comparison-form :ne a left b right))
(defemit "std::cmp::PartialOrd::partial_cmp" ((left "Self") (right "Rhs")) (a b)
  (partial-cmp-form a left b right))
;; the four that PartialOrd provides: what `<` and the others are
(defemit "std::cmp::PartialOrd::lt" ((left "Self") (right "Rhs")) (a b)
  (bool (comparison-form :lt a left b right)))
(defemit "std::cmp::PartialOrd::le" ((left "Self") (right "Rhs")) (a b)
  (bool (comparison-form :le a left b right)))
(defemit "std::cmp::PartialOrd::gt" ((left "Self") (right "Rhs")) (a b)
  (bool (comparison-form :gt a left b right)))
(defemit "std::cmp::PartialOrd::ge" ((left "Self") (right "Rhs")) (a b)
  (bool (comparison-form :ge a left b right)))

(defemit "std::cmp::Ord::cmp" ((type "Self")) (a b) (held-order-form :cmp a type b type))

(defun one-of-two-form (type a b wanted-if-less)
  "Of A and B, forms of two values of the type TYPE, the greater, where
WANTED-IF-LESS is :SECOND, or the less, where it is :FIRST. Of two that are
equal, max gives the second and min the first; and what is not given is
dropped."
  (let ((greater (eq wanted-if-less :second)))
    (if (numeric-type-p type)
        `(,(if greater 'max 'min) ,a ,b)
        (let ((first (discard type 'y 'x)) (second (discard type 'x 'y)))
          `(let ((x ,a) (y ,b))
             (if ,(held-less-form 'y type 'x type)
                 ,(if greater first second)
                 ,(if greater second first)))))))

(defemit "std::cmp::Ord::max" ((type "Self")) (a b) (one-of-two-form type a b :second))
(defemit "std::cmp::Ord::min" ((type "Self")) (a b) (one-of-two-form type a b :first))
(defemit "std::cmp::max" ((type "T")) (a b) (one-of-two-form type a b :second))
(defemit "std::cmp::min" ((type "T")) (a b) (one-of-two-form type a b :first))

;; the nearest to x that is between the two
(defemit "std::cmp::Ord::clamp" ((type "Self")) (x low high)
  (if (integral-type-p type)
      `(int-clamp ,x ,low ,high)
      `(let ((x ,x) (low ,low) (high ,high))
         (when ,(held-less-form 'high type 'low type)
           (panic "assertion failed: min <= max"))
         (cond (,(held-less-form 'x type 'low type) ,(discard type 'x (discard type 'high 'low)))
               (,(held-less-form 'high type 'x type) ,(discard type 'x (discard type 'low 'high)))
               (t ,(discard type 'low (discard type 'high 'x)))))))

;; `x.hash(&mut state)`: what the type feeds the hasher (gen-hash.lisp)
(defemit "std::hash::Hash::hash" ((type "Self") (hasher-type "H")) (x state)
  (let* ((state (hasher-form state hasher-type))
         (value (if (symbolp x) x (gensym "VALUE")))
         (hasher (if (symbolp state) state (gensym "STATE"))))
    `(let (,@(unless (eq value x) `((,value ,x)))
           ,@(unless (eq hasher state) `((,hasher ,state))))
       ,(held-hash-form value type hasher)
       nil)))

(defemit "std::hash::Hash::hash_slice" ((type "Self") (hasher-type "H")) (row state)
  `(hash-items ,row ,(hasher-form state hasher-type) ,(held-hash-fn type) ,@(numbers-size type)))

(defvar *impl-bounds-unmet* nil
  "While a method is looked for (LOOKUP-METHOD), a cell: its car is what the
impl blocks of the library that have a method of that name ask of the
receiver's type and do not get, each a BOUND. See IN-AN-IMPL-THAT-FITS.")

;;; std::cmp::Ordering, and what `{:>8.2}` says to an `impl Display`

(defemit "std::cmp::Ordering::then" () (a b) `(let ((a ,a) (b ,b)) (if (eq a :equal) b a)))
(defemit "std::cmp::Ordering::then_with" () (a f)
  `(let ((a ,a)) (if (eq a :equal) (funcall ,f) a)))

(defmacro defordering (name &rest which)
  "What a call becomes of the method NAME of an Ordering: is it one of WHICH?"
  `(defemit ,(format nil "std::cmp::Ordering::~A" name) () (order)
     (bool `(member ,order ',',which))))

(defordering "is_eq" :equal)
(defordering "is_ne" :less :greater)
(defordering "is_lt" :less)
(defordering "is_gt" :greater)
(defordering "is_le" :less :equal)
(defordering "is_ge" :greater :equal)

(defmacro defspec (name (spec) form)
  "What a call becomes of the method NAME of a Formatter: FORM, of SPEC, a
form of the plist that says what stands after the colon."
  `(defemit ,(format nil "std::fmt::Formatter::~A" name) () (formatter)
     (let ((,spec `(formatter-spec ,formatter))) ,form)))

(defspec "alternate" (spec) (bool `(getf ,spec :alternate)))
(defspec "sign_plus" (spec) (bool `(getf ,spec :plus)))
(defspec "width" (spec) `(option-of (getf ,spec :width)))
(defspec "precision" (spec) `(option-of (getf ,spec :precision)))
(defspec "fill" (spec) `(or (getf ,spec :fill) #\Space))
(defspec "sign_minus" (spec) `(progn ,spec nil)) ; (`{:-}` is read, and asks for nothing)
(defspec "sign_aware_zero_pad" (spec) (bool `(getf ,spec :zero)))
(defemit "std::fmt::side_asked_for" () (formatter)
  `(ecase (getf (formatter-spec ,formatter) :align)
     (:left #\<) (:right #\>) (:center #\^) ((nil) #\-)))

(defemit "std::fmt::Error" () () :fmt-error)

;;; What the traits that braces ask for give: of a type of the program's with
;;; an impl of its own that is what is called, and of any other the runtime
;;; does it, as it does for the braces.

(macrolet ((shown-by (&rest traits)
             `(progn
                ,@(loop for (name how) in traits
                        collect `(defemit ,(format nil "std::fmt::~A::fmt" name) ((type "Self"))
                                     (x formatter)
                                   (list 'fmt-as x (quoted-type type) ,how formatter))))))
  (shown-by ("Display" :display) ("Debug" :debug) ("LowerHex" :hex) ("UpperHex" :upper-hex)
            ("Binary" :binary) ("Octal" :octal) ("LowerExp" :exp) ("UpperExp" :upper-exp)))

(macrolet ((builders (&rest kinds)
             `(progn
                ,@(loop for (kind type) in kinds
                        for path = (format nil "std::fmt::Formatter::debug_~(~A~)" kind)
                        collect (if (member kind '(:struct :tuple))
                                    `(defemit ,path () (formatter name)
                                       (list 'debug-begin formatter ,kind name))
                                    `(defemit ,path () (formatter)
                                       (list 'debug-begin formatter ,kind)))
                        collect `(defemit ,(format nil "std::fmt::~A::finish_non_exhaustive" type) ()
                                     (builder)
                                   (list 'debug-finish builder t))))))
  (builders (:struct "DebugStruct") (:tuple "DebugTuple") (:list "DebugList") (:set "DebugSet")
            (:map "DebugMap")))

;; (each part is handed over as a `&dyn Debug`, which knows its own type)

(defemit "std::fmt::DebugStruct::field" () (builder name value)
  `(debug-field ,builder ,name ,value '(:dyn nil nil)))
(defemit "std::fmt::DebugTuple::field" () (builder value)
  `(debug-entry ,builder ,value '(:dyn nil nil)))
(defemit ("std::fmt::DebugList::entry" "std::fmt::DebugSet::entry") () (builder value)
  `(debug-entry ,builder ,value '(:dyn nil nil)))
(defemit ("std::fmt::DebugList::entries" "std::fmt::DebugSet::entries") ((type "D")) (builder items)
  `(debug-entries ,builder ,items ,(quoted-type type)))
(defemit "std::fmt::DebugMap::key" () (builder key) `(debug-key ,builder ,key '(:dyn nil nil)))
(defemit "std::fmt::DebugMap::value" () (builder value) `(debug-value ,builder ,value '(:dyn nil nil)))
(defemit "std::fmt::DebugMap::entry" () (builder key value)
  `(debug-map-entry ,builder ,key '(:dyn nil nil) ,value '(:dyn nil nil)))
(defemit "std::fmt::DebugMap::entries" ((key "K") (value "V")) (builder items)
  `(debug-map-entries ,builder ,items ,(quoted-type key) ,(quoted-type value)))

(defun behind-form (form type &optional places)
  "FORM computes a value of the type TYPE. => (values form type lent) of what
is behind whatever references it is lent by, and in whatever Boxes: `impl<R:
Read> Read for &mut R` reads what the `&mut` is to, and the runtime looks
behind nothing. (A `&[u8]` that is lent to be read stays a place, where the
bytes that are left are put, and so does a `&mut [u8]` that is written to.)
With PLACES, so does an enum that a `&mut` is to. LENT: is it behind one?"
  (loop with lent = nil
        for ty = (prune type) then (prune (if (ref-type-p ty) (third ty) (second ty)))
        while (or (eq (type-head ty) :box)
                  (and (ref-type-p ty)
                       (not (byte-slice-ref-p (third ty)))
                       (not (and (second ty) (byte-room-ref-p (third ty))))))
        do (when (ref-type-p ty) (setf lent t))
           (when (and (locative-ref-p ty)
                      (not (and places (enum-in-boxes-p (third ty)))))
             (setf form (through-form form)))
        finally (return (values form ty lent))))

(defun enum-in-boxes-p (ty)
  "Is TY an enum, or a Box of one, which is the enum?"
  (let ((ty (prune ty)))
    (loop while (eq (type-head ty) :box) do (setf ty (prune (second ty))))
    (and (eq (type-head ty) :adt) (not (struct-type-p ty)))))

;;; What a thing can be seen as: AsRef, Borrow, and what it dereferences to.

(defun view-form (form type view)
  "FORM computes a value of the type TYPE, or a `&` to one, that is seen as a
VIEW: `x.as_ref()`, `x.borrow()`. The table has said that it can be. A Path
and a str are kept in two ways, and text is bytes only when it is asked for
as that; whatever else is a view of a thing is the thing."
  (multiple-value-bind (behind type) (deref-all form type nil nil nil nil view)
    (cond ((equal (resolve type) (resolve view)) behind)
          ;; (a Component is the one enum of the library's that is seen as anything)
          ((eq (adt-of type) (gethash "Component" *builtin-types*))
           (if (eq view :path) `(as-fs-path ,behind) `(component-text ,behind)))
          ((eq (type-head type) :adt) (seen-as behind type view))
          (t
           (case view
             (:path (if (member type '(:path :path-buf)) behind `(as-fs-path ,behind)))
             (:os-str (if (member type '(:path :path-buf)) `(os-text ,behind) behind))
             (t (if (and (member type '(:str :string)) (eq (type-head view) :slice))
                    `(str-bytes ,behind)
                    behind)))))))

(defun view-to-change-form (form type view)
  "The same of FORM, a `&mut` to a value of the type TYPE: `x.as_mut()`."
  (loop
    (let ((type* (prune type)))
      (when (equal (resolve type*) (resolve view)) (return form))
      (case (type-head type*)
        ;; (the `&mut` to a reference, or to a `Box<dyn Trait>`, says where it
        ;; is kept, and the one to what is behind it is that itself)
        ((:ref :box)
         (let ((to (if (eq (type-head type*) :ref) (third type*) (second type*))))
           (when (and (locative-ref-p (list :ref t type*))
                      (or (eq (type-head type*) :ref) (container-type-p to)))
             (setf form (through-form form)))
           (setf type to)))
        (:adt (let ((sig (program-method (std-trait "AsMut") (list view) type* "as_mut")))
                (return (if sig (call-form sig form) form))))
        (t (return form))))))

(defemit "std::convert::AsRef::as_ref" ((type "Self") (view "T")) (x) (view-form x type view))
(defemit "std::borrow::Borrow::borrow" ((type "Self") (view "Borrowed")) (x) (view-form x type view))
(defemit "std::convert::AsMut::as_mut" ((type "Self") (view "T")) (x)
  (view-to-change-form x type view))
(defemit "std::borrow::BorrowMut::borrow_mut" ((type "Self") (view "Borrowed")) (x)
  (view-to-change-form x type view))

(defemit "std::ops::Deref::deref" ((pointer "Self")) (x)
  (deref-form x (unpinned pointer)))
(defun deref-form (x type)
  "The form of what the value of X, a pointer of the type TYPE, points at."
  (cond ((locative-ref-p type) (through-form x))
        ((rc-inner type) `(rc-cell-value ,x))
        ((guard-inner type) `(guard-value ,x))
        ((lazy-inner type) `(lazy-value ,x))
        ((cow-inner type) `(cow-value ,x))
        (t x)))                         ; (a ManuallyDrop is what it keeps)
(defemit "std::ops::DerefMut::deref_mut" ((pointer "Self")) (x)
  (let ((type (unpinned pointer)))
    (cond ((guard-inner type)
           (if (container-type-p (guard-inner type)) `(guard-value ,x) (guarded-locative x type)))
          ((member (type-head type) '(:ref :box))
           (view-to-change-form x type (if (eq (type-head type) :ref) (third type) (second type))))
          (t x))))

;;; The operators, called by the names that their traits give them: a call
;;; does what the operator does.

(defun operator-form (op left right a b)
  "`a OP b`, for A and B, forms of values of the types LEFT and RIGHT, where
the library has the operator between the two."
  (when (cow-inner (prune left))
    (return-from operator-form `(cow-add ,a ,b)))
  (multiple-value-bind (a l) (deref-all a left)
    (multiple-value-bind (b r) (deref-all b right)
      (multiple-value-bind (key what) (library-operator op l r)
        ;; (what is made is of the type of the left one, wherever that says
        ;; how it is made: of two numbers, and of two sets)
        (library-operator-form op key what a b l r)))))

(defun library-operator-form (op key what a b result right)
  "The operator OP between the values of A and B, which makes a RESULT: KEY
and WHAT are what LIBRARY-OPERATOR says of the two. B is of the type RIGHT."
  (cond ((eq key :library-op)           ; a Duration, an Instant: see TIME-OPERATOR
         (library-call-form what result a right b))
        ((eq what :concat) `(str-concat ,a ,b))
        ((null what) (arith-form op result a b))
        ;; two HashSets, or two BTreeSets: a new one, of clones, which is
        ;; told of its elements what those two were (KEY-FUNCTIONS)
        (t `(,(collector-of result)
             (iter-cloned (,what ,a ,b) ,@(clone-how (third (prune result))))
             ,@(let ((keyed (key-functions result)))
                 (when keyed (cons nil keyed)))))))

(macrolet ((operators (&rest operators)
             `(progn
                ,@(loop for (path op) in operators
                        collect `(defemit ,(format nil "std::ops::~A" path)
                                     ((left "Self") (right "Rhs"))
                                     (a b)
                                   (operator-form ,op left right a b))))))
  (operators ("Add::add" :add) ("Sub::sub" :sub) ("Mul::mul" :mul) ("Div::div" :div)
             ("Rem::rem" :rem) ("BitAnd::bitand" :bit-and) ("BitOr::bitor" :bit-or)
             ("BitXor::bitxor" :bit-xor) ("Shl::shl" :shl) ("Shr::shr" :shr)))
;;; `n.add_assign(2)` does what `n += 2` does, to what the `&mut` leads to.

(defun operator-in-place-form (op type right place b)
  "`*PLACE OP= B`, for PLACE, a form of a `&mut` to a value of the type TYPE, and
B, a form of a value of the type RIGHT."
  (let ((to (gensym "TO")))
    (multiple-value-bind (b right) (deref-all b right)
      (cond ((eq (prune type) :string) `(push-str ,place ,b))
            ((wrapper-inner type) (wrapped-in-place-form op type place right b))
            (t `(let ((,to ,place))
                  (setf (loc-value ,to) ,(operator-form op type right `(loc-value ,to) b))
                  nil))))))

(macrolet ((operators (&rest operators)
             `(progn
                ,@(loop for (path op) in operators
                        collect `(defemit ,(format nil "std::ops::~A" path)
                                     ((left "Self") (right "Rhs"))
                                     (place b)
                                   (operator-in-place-form ,op left right place b))))))
  (operators ("AddAssign::add_assign" :add) ("SubAssign::sub_assign" :sub)
             ("MulAssign::mul_assign" :mul) ("DivAssign::div_assign" :div)
             ("RemAssign::rem_assign" :rem) ("BitAndAssign::bitand_assign" :bit-and)
             ("BitOrAssign::bitor_assign" :bit-or) ("BitXorAssign::bitxor_assign" :bit-xor)
             ("ShlAssign::shl_assign" :shl) ("ShrAssign::shr_assign" :shr)))
(defemit "std::ops::Neg::neg" ((type "Self")) (x)
  (multiple-value-bind (x type) (deref-all x type)
    (if (wrapper-inner type) (wrapped-form :neg type x) (negate-form type x))))
(defemit "std::ops::Not::not" ((type "Self")) (x)
  (multiple-value-bind (x type) (deref-all x type)
    (if (wrapper-inner type) (wrapped-form :not type x) (not-form type x))))

;;; What a `for` goes through, and what is put on the end of a collection

(defemit "std::iter::IntoIterator::into_iter" ((type "Self")) (x)
  (let* ((lent (ref-type-p type))
         (of (if lent (prune (third type)) type)))
    (cond ((eq (type-head (peel type)) :iter) (behind-form x type))
          ((hash-iteration type) (hash-iter-form x type))
          ((range-kind of) (range-iter-form x of))
          ;; (one of the program's own, and a `&mut` to one)
          ((iterator-impl type) (user-iter-form x (iterator-impl type)))
          ((and lent (second type) (iterator-impl of))
           (user-iter-form x (iterator-impl of) (locative-ref-p type)))
          ((into-iterator-impl type) (into-iter-form x (into-iterator-impl type)))
          ((member (type-head of) '(:vec :array :slice))
           (if (and lent (second type) (not (container-type-p (second of))))
               `(vec-iter-mut ,x)
               `(vec-iter ,x)))
          ((and lent (second type) (locative-ref-p type))
           (not-carried-out (format nil "`into_iter` of a `~A`" (type-string type))))
          (t `(as-iter ,x)))))

(defun item-kept (type)
  "What a collection of the library's, of the type TYPE, keeps of each thing
that it is extended with: references to that are given where it is copies that
are taken, `impl Extend<&T> for Vec<T>`. NIL of any other type."
  (let ((type (prune type)))
    (cond ((map-type-p type) (list :tuple (third type) (fourth type)))
          ((eq (type-head type) :vec) (second type))
          ((eq (type-head type) :std) (third type)))))

(defemit "std::iter::Extend::extend" ((type "Self") (item "A")) (x items)
  (let* ((item (prune item))
         (items (if (and (cow-inner item) (member type '(:string :path-buf :os-string)))
                    `(iter-behind-cows ,items)
                    items))
         (kept (item-kept type))
         ;; (the runtime goes through a Vec by itself, and faster)
         (items (if (and (consp items) (eq (first items) 'as-iter)) (second items) items))
         (items (if (and kept (not (equal (resolve kept) (resolve item))))
                    `(iter-cloned ,items ,@(clone-how kept))
                    items)))
    (cond ((eq type :string) `(string-extend ,x ,items))
          ((eq type :path-buf) `(fs-path-extend ,x ,items))
          ((eq type :os-string) `(os-string-extend ,x ,items))
          ((eq (type-head type) :vec) `(vec-extend ,x ,items))
          ((map-type-p type) `(hash-map-extend ,x ,items ,@(told-how-to-drop type)))
          ((set-type-p type) `(hash-set-extend ,x ,items ,@(told-how-to-drop kept)))
          ((heap-type-p type) `(heap-extend ,x ,items ,@(heap-order type)))
          ((row-like-p type) `(vec-extend ,x ,items))
          (t (not-carried-out (format nil "`extend` of a `~A`" (type-string type)))))))

;;; `Error::source`, and the two that were there before it: of a `dyn Error`,
;;; what the error in it says. The library's own errors have no source, which is
;;; what the trait provides.
(defun error-method-form (e type name of-object provided)
  "A call of the method NAME of Error's on E, of the type TYPE: of a `dyn Error`
what the runtime's OF-OBJECT gives, and of an error of the library's PROVIDED."
  (multiple-value-bind (e type) (deref-all e type)
    (let ((sig (program-method (std-trait "Error") '() type name)))
      (cond (sig (call-form sig e))
            ((eq (type-head type) :dyn) `(,of-object ,e))
            ((simple-form-p e) provided)
            (t `(progn ,e ,provided))))))

(defemit "std::error::Error::source" ((type "Self")) (e)
  (error-method-form e type "source" 'error-source :none))
(defemit "std::error::Error::cause" ((type "Self")) (e)
  (error-method-form e type "cause" 'error-cause :none))
(defemit "std::error::Error::description" ((type "Self")) (e)
  (error-method-form e type "description" 'error-description '*described*))

;;; std::mem::size_of and friends: see layouts.lisp

(defun layout-form (type name part &optional value)
  "How large a TYPE is, or how it is to be aligned: PART, #'FIRST or #'SECOND,
of its layout, which the function NAME of std::mem answers. VALUE is a form of
the one of them that is asked about, if one is."
  (flet ((part-of (type)
           (let ((layout (type-layout type)))
             (unless layout
               (refuse-call "`~A` is not known for `~A`: nothing here is laid out in memory the way ~
                             rustc would do it, and what it would make of this type is not worked out"
                            name (type-string type)))
             (funcall part layout))))
    (cond ((null value) (part-of type))
          ;; (a str is as long as it is, and so is a slice)
          ((eq type :c-str) (if (eq part #'first) `(length ,value) `(progn ,value 1)))
          ((eq type :str) (if (eq part #'first) `(str-len ,value) `(progn ,value 1)))
          ((eq (type-head type) :slice)
           (let ((each (part-of (second type))))
             (if (eq part #'first) `(* (length ,value) ,each) `(progn ,value ,each))))
          (t `(progn ,value ,(part-of type))))))

(defemit "std::slice::from_ref" () (value) `(vector ,value))

(defemit "std::mem::size_of" ((of "T")) () (layout-form of "size_of" #'first))
(defemit "std::mem::align_of" ((of "T")) () (layout-form of "align_of" #'second))
(defemit "std::mem::size_of_val" ((of "T")) (value) (layout-form of "size_of_val" #'first value))
(defemit "std::mem::align_of_val" ((of "T")) (value)
  (layout-form of "align_of_val" #'second value))

(defun put-in-form (place type value)
  "PLACE is a form of a `&mut` to a TYPE. => a form that puts VALUE, one that
does not need dropping first, in it, and gives what was there."
  (if (container-type-p type)
      `(let ((p ,place)) (prog1 (moved-out p) (assign-into p ,value)))
      `(let ((p ,place)) (prog1 (loc-value p) (setf (loc-value p) ,value)))))

(defemit "std::mem::replace" ((held "T")) (place value) (put-in-form place held value))
(defemit "std::mem::take" ((held "T")) (place) (put-in-form place held (default-form held)))
(defemit "std::mem::drop" ((given "T")) (x)
  (if (needs-drop-p given) (drop-form x given) `(progn ,x nil)))

(defemit "std::mem::forget" () (x) `(progn ,x nil))

(defun owns-something-p (ty)
  "`mem::needs_drop::<TY>()`: is there anything to be done in Rust when a
value of the type TY is dropped? (Here there may be nothing to do for it:
NEEDS-DROP-P.)"
  (let ((ty (prune ty)))
    (cond ((copy-type-p ty) nil)
          ((keywordp ty) (not (or (assoc ty *atomic-types*) (member ty '(:str :never)))))
          (t (case (type-head ty)
               (:ref nil)
               ((:tuple :array :slice :option :result) (cl:some #'owns-something-p (remove-if #'integerp (cdr ty))))
               (:ptr nil)
               (:std (or (not (member (second ty) '(cell ref-cell unsafe-cell once-cell manually-drop
                                                    maybe-uninit pin atomic-ptr)))
                         (and (not (member (second ty) '(manually-drop maybe-uninit atomic-ptr)))
                              (owns-something-p (third ty)))))
               (:adt (or (drop-impl-p ty)
                         (let ((adt (adt-of ty)))
                           (if (eq (adt-kind adt) :struct)
                               (cl:some (lambda (f) (owns-something-p (field-type f))) (adt-fields adt))
                               (cl:some (lambda (v) (cl:some (lambda (f) (owns-something-p (field-type f)))
                                                             (variant-fields v)))
                                        (adt-variants adt))))))
               (t t))))))

(defemit "std::mem::needs_drop" ((of "T")) () (and (owns-something-p of) t))

(defemit "std::mem::discriminant" ((of "T")) (value)
  (let ((ty (prune of)))
    (case (type-head ty)
      (:option `(if (eq ,value :none) 0 1))
      (:result `(if (ok-p ,value) 0 1))
      (:adt (let ((adt (adt-of ty)))
              (if (eq (adt-kind adt) :enum)
                  `(let ((x ,value)) ,(variant-number-form adt 'x))
                  `(progn ,value 0))))
      (t `(progn ,value 0)))))

(defemit "std::hint::spin_loop" () () '(sb-ext:spin-loop-hint))

;;; std::iter: what goes through a value, or what a closure makes

(defemit "std::iter::empty" () () '(vec-iter (vector)))
(defemit "std::iter::once" () (x) `(vec-iter (vector ,x)))
(defemit "std::iter::repeat" ((given "T")) (x) `(iter-repeat ,x ,@(clone-how given)))
;; (so many of it, as `vec![x; n]` makes them: clones, and then x itself)
(defemit "std::iter::repeat_n" ((given "T")) (x n)
  (let ((drop (drop-descriptor given)) (clone (clone-how given)))
    `(vec-iter (vec-repeat ,x ,n ,@(cond (clone `(',drop ,@clone)) (drop `(',drop)))))))

;;; ------------------------------------------------------------------
;;; Associated functions and constants of built-in types

(defun type-name-keyword (name)
  (let ((k (find name (append *int-types* '(:f32 :f64 :bool :char)) :test #'string-equal)))
    (and k (string= name (string-downcase k)) k)))

;;; ------------------------------------------------------------------
;;; std::any and std::panic: declared in src/library/std/any.rs and panic.rs

(defun type-behind (ty)
  "The form of TY as the runtime knows the type of what a `dyn Any` stands for
\(DYN-IS): a struct by the class that its values are of."
  (let ((ty (resolve ty)))
    `',(if (struct-type-p ty) (list :adt (adt-sym (adt-of ty))) ty)))

(defun any-object-p (ty) (eq (type-head (prune ty)) :dyn))

(defemit "std::any::TypeId::of" ((ty "T")) () `(type-id-of ,(type-behind ty)))
(defemit "std::any::Any::type_id" ((ty "Self")) (x)
  (if (any-object-p ty) `(dyn-type-id ,x) `(progn ,x (type-id-of ,(type-behind ty)))))
(defemit "dyn::is" ((ty "T")) (x) (bool `(dyn-is ,x ,(type-behind ty))))
(defemit "dyn::downcast_ref" ((ty "T")) (x) `(dyn-downcast ,x ,(type-behind ty) nil))
(defemit "dyn::downcast_mut" ((ty "T")) (x) `(dyn-downcast ,x ,(type-behind ty) t))
(defemit "std::boxed::Box::downcast" ((ty "T")) (x) `(dyn-downcast-box ,x ,(type-behind ty)))
(defemit "std::panic::panic_any" ((ty "M")) (x) `(panic-any ,(dyn-form x ty)))
