;;;; builtins.lisp -- the standard library, such as it is: methods on built-in
;;;; types, each with a signature (for the checker) and an emitter (for codegen).

(in-package :clrust)

(defstruct (bm (:constructor make-bm (self params ret emit &optional keeps)))
  self                                  ; receiver: :value, :ref or :mut
  params                                ; argument types
  ret                                   ; result type
  emit                                  ; (lambda (receiver-form &rest arg-forms)) => form
  keeps)                                ; a closure it is given is its own from then on, to drop

;;; KEEPS, of a function that is given a closure: it keeps the closure, which
;;; is then not dropped when the call is over (see WITH-CLOSURES-DROPPED).
;;; :STATIC, where it keeps it for as long as the program may run, as
;;; `thread::spawn` does: see GIVEN-TO-A-THREAD, in borrows.lisp. :OWN, where
;;; it keeps it and no other thread is started with it, as `LazyLock::new` does.

(defmacro builtin (self params ret lambda-list &body body)
  `(make-bm ,self ,params ,ret (lambda ,lambda-list ,@body)))

(defun bm-result (bm node)
  "The method's result type. A method whose result depends on what its
arguments turn out to be gives a function for RET; it is called, with the
call's NODE for error messages, once the arguments are checked."
  (let ((ret (bm-ret bm)))
    (if (functionp ret) (funcall ret node) ret)))

(defun ordering-type () (list :adt 'ordering))

(defun iterable-item-type (ty node)
  "What iterating over a value of type TY yields."
  (let ((ty (prune ty)))
    (flet ((fail () (rust-error node "`~A` is not an iterator" (type-string ty))))
      (cond ((tv-p ty)
             (rust-error node "type annotations needed: cannot tell what this iterator yields"))
            ((atom ty) (fail))
            (t (case (car ty)
                 ((:iter :vec :array :slice :option :result) (second ty))
                 (:ref (let ((inner (prune (third ty))))
                         (if (member (type-head inner) '(:vec :array :slice :option :result))
                             (list :ref (second ty) (second inner))
                             (fail))))
                 ;; a `Range<T>` that is a value of its own: see builtins-ranges.lisp
                 (:adt (multiple-value-bind (kind held) (range-kind ty)
                         (cond ((and kind (stepped-type-p held))
                                (note-range-struct ty)
                                held)
                               (t (fail)))))
                 (t (fail))))))))

(defun rt (self params ret fn &rest extra)
  "A method that is just a call to the runtime function FN."
  (make-bm self params ret (lambda (recv &rest args) `(,fn ,recv ,@args ,@extra))))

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

(defun rt-dropping (type self params ret fn dropping)
  "A method that is a call to the runtime function FN, which throws values of
the type TYPE away; or to DROPPING, where those have to be dropped: it is told
how, after its other arguments (see DROP-DESCRIPTOR)."
  (make-bm self params ret
           (lambda (recv &rest args)
             (if (needs-drop-p type)
                 `(,dropping ,recv ,@args ',(drop-descriptor type))
                 `(,fn ,recv ,@args)))))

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
  "A form for T::default(), or NIL if T has none."
  (let ((ty (prune ty)))
    (cond ((integral-type-p ty) 0)
          ((numeric-type-p ty) (float-zero ty))
          ((eq ty :bool) nil)
          ((eq ty :char) (code-char 0))
          ((member ty '(:string :os-string)) '(new-string))
          ((eq ty :path-buf) '(make-fs-path ""))
          ((eq ty :unit) nil)
          ((eq ty :duration) 0)
          ((atom ty) nil)
          (t (case (car ty)
               (:vec '(make-vec))
               (:option :none)
               (:tuple (let ((parts (mapcar #'default-form (cdr ty)))) `(vector ,@parts)))
               (:array `(array-repeat ,(default-form (second ty)) ,(third ty)))
               (:box (default-form (second ty)))
               (:ref (and (eq (prune (third ty)) :str) ""))
               (:adt (adt-default-form ty)) ; `impl Default`, or #[derive(Default)]
               (:std (case (second ty)
                       (hash-map '(make-hash-map))
                       (hash-set '(make-hash-set))
                       (btree-map '(make-btree-map))
                       (btree-set '(make-btree-set))
                       ((vec-deque linked-list binary-heap) '(make-vec))
                       ;; one that holds the default of what it holds
                       ((rc arc) (when (has-default-p (third ty))
                                   (setf (crate-drops *crate*) t) ; see drops.lisp
                                   `(make-rc ,(default-form (third ty)))))
                       ((weak sync-weak) '(make-weak-ref)) ; that points at nothing
                       ((ref-cell cell) `(make-ref-cell ,(default-form (third ty))))
                       ((mutex rw-lock) `(make-lock-cell ,(default-form (third ty))))))
               (t nil))))))

(defun has-default-p (ty)
  "Does TY implement Default?"
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (and (member (tv-kind ty) '(:int :float)) t))
          ((numeric-type-p ty) t)
          ((member ty '(:bool :char :string :unit :path-buf :os-string :duration)) t)
          ((atom ty) nil)
          (t (case (car ty)
               ((:vec :option) t)
               (:tuple (every #'has-default-p (cdr ty)))
               ((:array :box) (has-default-p (second ty)))
               (:ref (eq (prune (third ty)) :str))
               (:adt (let ((adt (adt-of ty)))
                       (and (or (default-impl ty)
                                (and adt (member "Default" (adt-derives adt) :test #'string=)))
                            t)))
               (:std (case (second ty)
                       ((hash-map hash-set btree-map btree-set vec-deque linked-list binary-heap
                         weak sync-weak)
                        t)
                       ((rc arc ref-cell cell mutex rw-lock) (has-default-p (third ty)))))
               (t nil))))))

;;; ------------------------------------------------------------------
;;; Integers

(defun int-method (ty name)
  (flet ((bits () (int-bits (final-int ty)))
         (signed () (int-signed-p (final-int ty))))
    (flet ((wrapping (op)
             (builtin :value (list ty) ty (a b)
               (if (signed)
                   `(wrap-signed ,(bits) (,op ,a ,b))
                   `(ldb (byte ,(bits) 0) (,op ,a ,b)))))
           (checked-op (op)
             (builtin :value (list ty) (list :option ty) (a b)
               `(checked (,op ,a ,b) ,(bits) ,(signed))))
           (saturating (op)
             (builtin :value (list ty) ty (a b)
               `(saturate (,op ,a ,b) ,(bits) ,(signed))))
           (overflowing (op)
             (builtin :value (list ty) (list :tuple ty :bool) (a b)
               `(let* ((exact (,op ,a ,b))
                       (wrapped (wrap-int exact ,(bits) ,(signed))))
                  (vector wrapped (/= exact wrapped))))))
      (string-case name
        ("overflowing_add" (overflowing '+))
        ("overflowing_sub" (overflowing '-))
        ("overflowing_mul" (overflowing '*))
        ("wrapping_pow" (builtin :value (list :u32) ty (a b)
                          `(wrap-int (expt ,a ,b) ,(bits) ,(signed))))
        ("checked_pow" (builtin :value (list :u32) (list :option ty) (a b)
                         `(checked (expt ,a ,b) ,(bits) ,(signed))))
        ("saturating_pow" (builtin :value (list :u32) ty (a b)
                            `(saturate (expt ,a ,b) ,(bits) ,(signed))))
        ("checked_neg" (builtin :value nil (list :option ty) (a) `(checked (- ,a) ,(bits) ,(signed))))
        ("checked_abs" (builtin :value nil (list :option ty) (a) `(checked (abs ,a) ,(bits) ,(signed))))
        ("wrapping_abs" (builtin :value nil ty (a) `(wrap-int (abs ,a) ,(bits) ,(signed))))
        ("wrapping_shl" (builtin :value (list :u32) ty (a n)
                          `(wrap-int (ash ,a (mod ,n ,(bits))) ,(bits) ,(signed))))
        ("wrapping_shr" (builtin :value (list :u32) ty (a n) `(ash ,a (- (mod ,n ,(bits))))))
        ("rotate_left" (builtin :value (list :u32) ty (a n)
                         `(int-rotate ,a ,n ,(bits) ,(signed))))
        ("rotate_right" (builtin :value (list :u32) ty (a n)
                          `(int-rotate ,a (- ,n) ,(bits) ,(signed))))
        ("swap_bytes" (builtin :value nil ty (a) `(int-swap-bytes ,a ,(bits) ,(signed))))
        ("reverse_bits" (builtin :value nil ty (a) `(int-reverse-bits ,a ,(bits) ,(signed))))
        ("leading_ones" (builtin :value nil :u32 (a)
                          `(- ,(bits) (integer-length (ldb (byte ,(bits) 0) (lognot ,a))))))
        ("trailing_ones" (builtin :value nil :u32 (a)
                           `(let ((x (ldb (byte ,(bits) 0) (lognot ,a))))
                              (if (zerop x) ,(bits) (1- (integer-length (logand x (- x))))))))
        ("isqrt" (builtin :value nil ty (a) `(isqrt ,a)))
        ("ilog2" (builtin :value nil :u32 (a) `(1- (integer-length ,a))))
        ("ilog10" (builtin :value nil :u32 (a) `(1- (length (princ-to-string ,a)))))
        ("wrapping_add" (wrapping '+))
        ("wrapping_sub" (wrapping '-))
        ("wrapping_mul" (wrapping '*))
        ("wrapping_neg" (builtin :value nil ty (a) `(wrap-int (- ,a) ,(bits) ,(signed))))
        ("checked_add" (checked-op '+))
        ("checked_sub" (checked-op '-))
        ("checked_mul" (checked-op '*))
        ("checked_div" (builtin :value (list ty) (list :option ty) (a b)
                         `(let ((d ,b)) (if (zerop d) :none (checked (truncate ,a d) ,(bits) ,(signed))))))
        ("checked_rem" (builtin :value (list ty) (list :option ty) (a b)
                         `(let ((d ,b)) (if (zerop d) :none (some (rem ,a d))))))
        ("saturating_add" (saturating '+))
        ("saturating_sub" (saturating '-))
        ("saturating_mul" (saturating '*))
        ("pow" (builtin :value (list :u32) ty (a b) `(int-pow ,a ,b ,(bits) ,(signed))))
        ("abs" (builtin :value nil ty (a)
                 `(let ((x ,a)) (if (minusp x) (,(int-op (final-int ty) "-NEG") x) x))))
        ("abs_diff" (builtin :value (list ty) ty (a b) `(abs (- ,a ,b))))
        ("signum" (builtin :value nil ty (a) `(signum ,a)))
        ("min" (builtin :value (list ty) ty (a b) `(min ,a ,b)))
        ("max" (builtin :value (list ty) ty (a b) `(max ,a ,b)))
        ("clamp" (builtin :value (list ty ty) ty (a lo hi) `(max ,lo (min ,hi ,a))))
        ("is_positive" (builtin :value nil :bool (a) `(plusp ,a)))
        ("is_negative" (builtin :value nil :bool (a) `(minusp ,a)))
        ("is_power_of_two" (builtin :value nil :bool (a) `(= (logcount ,a) 1)))
        ("count_ones" (builtin :value nil :u32 (a) `(logcount (ldb (byte ,(bits) 0) ,a))))
        ("count_zeros" (builtin :value nil :u32 (a) `(- ,(bits) (logcount (ldb (byte ,(bits) 0) ,a)))))
        ("leading_zeros" (builtin :value nil :u32 (a)
                           `(- ,(bits) (integer-length (ldb (byte ,(bits) 0) ,a)))))
        ("trailing_zeros" (builtin :value nil :u32 (a)
                            `(let ((x (ldb (byte ,(bits) 0) ,a)))
                               (if (zerop x) ,(bits) (1- (integer-length (logand x (- x))))))))
        ("rem_euclid" (builtin :value (list ty) ty (a b) `(mod ,a (abs ,b))))
        ("div_euclid" (builtin :value (list ty) ty (a b)
                        `(let ((x ,a) (d ,b)) (/ (- x (mod x (abs d))) d))))
        ;; (of the unsigned types alone, as in Rust; and only nought is a multiple of nought)
        ("is_multiple_of" (and (not (signed))
                               (builtin :value (list ty) :bool (a b)
                                 `(let ((a ,a) (b ,b)) (zerop (if (zerop b) a (rem a b)))))))
        ;; (of the whole sum, however wide, and towards nought)
        ("midpoint" (builtin :value (list ty) ty (a b) `(values (truncate (+ ,a ,b) 2))))
        ("isolate_lowest_one" (builtin :value nil ty (a)
                                `(let ((x ,a)) (wrap-int (logand x (- x)) ,(bits) ,(signed)))))
        ("isolate_highest_one" (builtin :value nil ty (a)
                                 `(let ((x (ldb (byte ,(bits) 0) ,a)))
                                    (wrap-int (if (zerop x) 0 (ash 1 (1- (integer-length x))))
                                              ,(bits) ,(signed)))))
        ("bit_width" (and (not (signed)) (builtin :value nil :u32 (a) `(integer-length ,a))))
        ("unsigned_abs" (and (signed)
                             (builtin :value nil (unsigned-type (final-int ty)) (a) `(abs ,a))))
        (("to_be_bytes" "to_le_bytes" "to_ne_bytes")
         (builtin :value nil (list :array :u8 (floor (bits) 8)) (a)
           `(int-to-bytes ,a ,(floor (bits) 8) ,(string= name "to_be_bytes"))))
        (t (and (eq (prune ty) :u8) (u8-ascii-method name)))))))

(defun unsigned-type (ty)
  "The unsigned integer type that is as wide as the signed one TY."
  (ecase ty (:i8 :u8) (:i16 :u16) (:i32 :u32) (:i64 :u64) (:i128 :u128) (:isize :usize)))

(defun bool-method (name)
  (let ((u (fresh)))
    (string-case name
      ;; (what it is given is made either way, and thrown away where it is not wanted)
      ("then_some" (builtin :value (list u) (list :option u) (b x)
                     `(let ((b ,b) (x ,x)) (if b (some x) ,(discard u 'x :none)))))
      ("then" (builtin :value (list (list :fn nil u)) (list :option u) (b f)
                `(if ,b (some (funcall ,f)) :none))))))

(defun u8-ascii-method (name)
  "A byte has char's ASCII methods: b.is_ascii_digit(), b.to_ascii_uppercase()."
  (when (search "ascii" name)
    (let ((method (char-method name)))
      (and method
           (null (bm-params method))
           (let ((char-result (eq (bm-ret method) :char)))
             (make-bm :value nil (if char-result :u8 (bm-ret method))
                      (lambda (b)
                        (let ((form (funcall (bm-emit method) `(code-char ,b))))
                          (if char-result `(char-code ,form) form)))))))))

(defun int-op (ty suffix)
  "The checked-arithmetic function for TY, e.g. I32+."
  (int-symbol (symbol-name ty) suffix))

;;; ------------------------------------------------------------------
;;; Floats

(defun float-rem (a b)
  "Rust's % on floats: the remainder has the sign of the dividend, and
dividing by zero gives NaN rather than an error."
  (cond ((or (zerop b) (sb-ext:float-infinity-p a) (sb-ext:float-nan-p a) (sb-ext:float-nan-p b))
         (let ((zero (float 0 a))) (/ zero zero)))
        ((sb-ext:float-infinity-p b) a)
        (t (rem a b))))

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
(defun float-ln (x)
  (cond ((minusp x) (/ (float 0 x) (float 0 x)))
        ((zerop x) (- (/ (float 1 x) (float 0 x))))
        (t (log x))))
(defun float-powf (x y)
  (if (and (minusp x) (/= y (ffloor y))) (/ (float 0 x) (float 0 x)) (expt x y)))
(defun float-round (x)
  "Round half away from zero, as Rust does."
  (if (minusp x) (- (ffloor (+ (- x) 1/2))) (ffloor (+ x 1/2))))

(defun float-method (ty name &optional targs)
  (flet ((unary (fn) (make-bm :value nil ty (lambda (a) `(,fn ,a))))
         (coerced (fn) (make-bm :value nil ty
                                (lambda (a) `(float (,fn ,a) ,(float-zero ty)))))
         (binary (fn) (make-bm :value (list ty) ty (lambda (a b) `(,fn ,a ,b)))))
    (string-case name
      ("sqrt" (unary 'float-sqrt))
      ("abs" (unary 'abs))
      ("floor" (unary 'ffloor))
      ("ceil" (unary 'fceiling))
      ("trunc" (unary 'ftruncate))
      ("round" (unary 'float-round))
      ("fract" (builtin :value nil ty (a) `(let ((x ,a)) (- x (ftruncate x)))))
      ("sin" (unary 'sin)) ("cos" (unary 'cos)) ("tan" (unary 'tan))
      ("asin" (unary 'asin)) ("acos" (unary 'acos)) ("atan" (unary 'atan))
      ("exp" (unary 'exp))
      ("ln" (unary 'float-ln))
      ("log10" (builtin :value nil ty (a) `(/ (float-ln ,a) (log ,(float 10 (float-zero ty))))))
      ("log2" (builtin :value nil ty (a) `(/ (float-ln ,a) (log ,(float 2 (float-zero ty))))))
      ("signum" (builtin :value nil ty (a) `(float-sign ,a)))
      ("recip" (builtin :value nil ty (a) `(/ ,a)))
      ("to_degrees" (coerced '(lambda (x) (* x (/ 180 pi)))))
      ("to_radians" (coerced '(lambda (x) (* x (/ pi 180)))))
      ("powi" (builtin :value (list :i32) ty (a n) `(expt ,a ,n)))
      ("powf" (binary 'float-powf))
      ("atan2" (binary 'atan))
      ("hypot" (builtin :value (list ty) ty (a b) `(let ((x ,a) (y ,b)) (sqrt (+ (* x x) (* y y))))))
      ("min" (binary 'min))
      ("max" (binary 'max))
      ("clamp" (builtin :value (list ty ty) ty (a lo hi) `(max ,lo (min ,hi ,a))))
      ("mul_add" (builtin :value (list ty ty) ty (a b c) `(+ (* ,a ,b) ,c)))
      ;; as the C library has them, which is where Rust gets them too
      ("sinh" (unary 'float-sinh)) ("cosh" (unary 'float-cosh)) ("tanh" (unary 'float-tanh))
      ("asinh" (unary 'float-asinh)) ("acosh" (unary 'float-acosh)) ("atanh" (unary 'float-atanh))
      ("cbrt" (unary 'float-cbrt)) ("exp2" (unary 'float-exp2))
      ("exp_m1" (unary 'float-expm1)) ("ln_1p" (unary 'float-log1p))
      ("log" (builtin :value (list ty) ty (a base) `(/ (float-ln ,a) (float-ln ,base))))
      ("copysign" (binary 'float-copysign))
      ("rem_euclid" (binary 'float-rem-euclid))
      ("div_euclid" (binary 'float-div-euclid))
      ("sin_cos" (builtin :value nil (list :tuple ty ty) (a) `(let ((x ,a)) (vector (sin x) (cos x)))))
      ("midpoint" (binary 'float-midpoint))
      ("to_bits" (if (eq (final-float ty) :f32)
                     (builtin :value nil :u32 (a) `(ldb (byte 32 0) (sb-kernel:single-float-bits ,a)))
                     (builtin :value nil :u64 (a) `(double-float-bits ,a))))
      ("total_cmp" (builtin :ref (list (list :peeled ty)) (ordering-type) (a b)
                     `(float-total-cmp ,a ,b)))
      ("is_nan" (builtin :value nil :bool (a) (bool `(sb-ext:float-nan-p ,a))))
      ("is_infinite" (builtin :value nil :bool (a) (bool `(sb-ext:float-infinity-p ,a))))
      ("is_finite" (builtin :value nil :bool (a)
                     `(let ((x ,a)) (not (or (sb-ext:float-nan-p x) (sb-ext:float-infinity-p x))))))
      ("is_sign_negative" (builtin :value nil :bool (a) `(minusp (float-sign ,a))))
      ("is_sign_positive" (builtin :value nil :bool (a) `(plusp (float-sign ,a))))
      ("to_int_unchecked"
       ;; which integer: f.to_int_unchecked::<u8>(), or what the result is used as
       (let ((int (if targs (prune (first targs)) (fresh :int))))
         (and (or (tv-p int) (int-type-p int))
              (builtin :value nil int (a)
                `(float-to-int-unchecked ,a ,(int-bits (final-int int))
                                         ,(int-signed-p (final-int int))))))))))

;;; ------------------------------------------------------------------
;;; char

(defun char-method (name)
  (flet ((pred (fn) (make-bm :value nil :bool (lambda (c) (bool `(,fn ,c)))))
         (ascii (test) (make-bm :value nil :bool
                                (lambda (c) `(let ((c ,c)) (and (< (char-code c) 128) ,test t))))))
    (string-case name
      ("is_alphabetic" (pred 'char-alphabetic-p))
      ("is_alphanumeric" (pred 'char-alphanumeric-p))
      ("is_numeric" (pred 'char-numeric-p))
      ("is_uppercase" (pred 'char-uppercase-p))
      ("is_lowercase" (pred 'char-lowercase-p))
      ("is_whitespace" (pred 'whitespace-p))
      ("is_control" (pred 'char-control-p))
      ("is_ascii_control" (ascii '(char-control-p c)))
      ("is_ascii_hexdigit" (ascii '(digit-char-p c 16)))
      ("is_ascii_graphic" (ascii '(char< #\Space c #\Rubout)))
      ("is_ascii" (ascii t))
      ("is_ascii_digit" (ascii '(digit-char-p c)))
      ("is_ascii_alphabetic" (ascii '(alpha-char-p c)))
      ("is_ascii_alphanumeric" (ascii '(alphanumericp c)))
      ("is_ascii_uppercase" (ascii '(upper-case-p c)))
      ("is_ascii_lowercase" (ascii '(lower-case-p c)))
      ("is_ascii_whitespace" (ascii '(member c '(#\Space #\Tab #\Newline #\Return #\Page))))
      ("is_ascii_punctuation" (ascii '(and (graphic-char-p c) (not (alphanumericp c))
                                       (char/= c #\Space))))
      ("is_digit" (builtin :value (list :u32) :bool (c radix) (bool `(ascii-digit ,c ,radix))))
      ("to_digit" (rt :value (list :u32) (list :option :u32) 'char-to-digit))
      ("to_ascii_uppercase" (rt :value nil :char 'char-ascii-upcase))
      ("to_ascii_lowercase" (rt :value nil :char 'char-ascii-downcase))
      ("eq_ignore_ascii_case" (builtin :value (list (list :ref nil :char)) :bool (a b)
                                `(char= (char-ascii-upcase ,a) (char-ascii-upcase ,b))))
      ;; one char can become several: 'ß'.to_uppercase() is "SS"
      ("to_uppercase" (builtin :value nil (list :iter :char) (c) `(both-ends (char-upcase-list ,c))))
      ("to_lowercase" (builtin :value nil (list :iter :char) (c) `(both-ends (char-downcase-list ,c))))
      ("len_utf8" (builtin :value nil :usize (c) `(str-len (string ,c))))
      ;; the char as it is written in a program: each gives its chars, and can be printed
      ("escape_default" (builtin :value nil (list :iter :char) (c)
                          `(both-ends (coerce (char-escape-default ,c) 'list))))
      ("escape_unicode" (builtin :value nil (list :iter :char) (c)
                          `(both-ends (coerce (char-escape-unicode ,c) 'list)))))))

;;; ------------------------------------------------------------------
;;; str and String

(defun parse-target (targs expected)
  "The T of s.parse::<T>(), from a turbofish or from the expected Result<T, _>."
  (cond (targs (first targs))
        ((eq (type-head (prune expected)) :result) (second (prune expected)))
        (t (fresh))))

(defun string-method (ty name targs expected)
  (let ((owned (eq ty :string)) (pat (fresh)))
    (string-case name
      ("len" (rt :ref nil :usize 'str-len))
      ("is_empty" (builtin :ref nil :bool (s) `(zerop (length ,s))))
      ("push_str" (and owned (rt :mut (list (str-ref)) :unit 'push-str)))
      ("write_str" (and owned (rt :mut (list (str-ref)) (list :result :unit :fmt-error)
                                  'fmt-write-str)))
      ("push" (and owned (builtin :mut (list :char) :unit (s c) `(progn (vector-push-extend ,c ,s) nil))))
      ("pop" (and owned (builtin :mut nil (list :option :char) (s)
                          `(let ((s ,s)) (if (zerop (length s)) :none (some (vector-pop s)))))))
      ("clear" (and owned (builtin :mut nil :unit (s) `(progn (setf (fill-pointer ,s) 0) nil))))
      ("truncate" (and owned (rt :mut (list :usize) :unit 'str-truncate)))
      (("reserve" "reserve_exact") (and owned (rt :mut (list :usize) :unit 'vec-reserve)))
      ("shrink_to_fit" (and owned (builtin :mut nil :unit (s) `(progn ,s nil))))
      ("shrink_to" (and owned (builtin :mut (list :usize) :unit (s n) `(progn ,s ,n nil))))
      ("capacity" (and owned (rt :ref nil :usize 'string-capacity)))
      ("deref" (and owned (builtin :ref nil (str-ref) (s) s)))
      ("deref_mut" (and owned (builtin :mut nil (list :ref t :str) (s) s)))
      ("escape_default" (builtin :ref nil (list :iter :char) (s)
                          `(both-ends (loop for c across ,s
                                            append (coerce (char-escape-default c) 'list)))))
      (("to_string" "to_owned") (rt :ref nil :string 'to-string))
      ;; a `&str` is Copy: cloning one makes no String
      ("clone" (if owned
                   (rt :ref nil :string 'to-string)
                   (builtin :ref nil (str-ref) (s) s)))
      ("as_str" (builtin :ref nil (str-ref) (s) s))
      ;; a &str, unless a &Path, an &OsStr or a &[u8] is what is wanted
      ("as_ref" (view-method ty expected))
      ("borrow" (view-method ty expected t))
      ("into" (rt :ref nil :string 'to-string))
      ("to_uppercase" (builtin :ref nil :string (s) `(to-string (sb-unicode:uppercase ,s))))
      ("to_lowercase" (builtin :ref nil :string (s) `(to-string (sb-unicode:lowercase ,s))))
      ("to_ascii_uppercase" (builtin :ref nil :string (s)
                              `(to-string (map 'string #'char-ascii-upcase ,s))))
      ("to_ascii_lowercase" (builtin :ref nil :string (s)
                              `(to-string (map 'string #'char-ascii-downcase ,s))))
      (("make_ascii_uppercase" "make_ascii_lowercase") ; the text itself is changed
       (builtin :mut nil :unit (s)
         ;; (which is come by once: it may be popped off a Vec, or borrowed
         ;; from a RefCell)
         `(let ((s ,s))
            (map-into s #',(if (string= name "make_ascii_uppercase")
                               'char-ascii-upcase
                               'char-ascii-downcase)
                      s)
            nil)))
      ("eq_ignore_ascii_case" (builtin :ref (list (str-ref)) :bool (a b)
                                `(string= (map 'string #'char-ascii-upcase ,a)
                                          (map 'string #'char-ascii-upcase ,b))))
      ("trim" (rt :ref nil (str-ref) 'str-trim))
      ("trim_start" (rt :ref nil (str-ref) 'str-trim-start))
      ("trim_end" (rt :ref nil (str-ref) 'str-trim-end))
      ("contains" (rt :ref (list pat) :bool 'str-contains))
      ("starts_with" (rt :ref (list pat) :bool 'str-starts-with))
      ("ends_with" (rt :ref (list pat) :bool 'str-ends-with))
      ("find" (rt :ref (list pat) (list :option :usize) 'str-find))
      ("rfind" (rt :ref (list pat) (list :option :usize) 'str-rfind))
      ("replace" (rt :ref (list pat (str-ref)) :string 'str-replace))
      ("repeat" (rt :ref (list :usize) :string 'str-repeat))
      ("strip_prefix" (rt :ref (list pat) (list :option (str-ref)) 'str-strip-prefix))
      ("strip_suffix" (rt :ref (list pat) (list :option (str-ref)) 'str-strip-suffix))
      ("trim_matches" (rt :ref (list pat) (str-ref) 'str-trim-matches t t))
      ("trim_start_matches" (rt :ref (list pat) (str-ref) 'str-trim-matches t nil))
      ("trim_end_matches" (rt :ref (list pat) (str-ref) 'str-trim-matches nil t))
      ("split_once" (rt :ref (list pat) (list :option (list :tuple (str-ref) (str-ref)))
                        'str-split-once))
      ("rsplit_once" (rt :ref (list pat) (list :option (list :tuple (str-ref) (str-ref)))
                         'str-rsplit-once))
      ("split_at" (rt :ref (list :usize) (list :tuple (str-ref) (str-ref)) 'str-split-at))
      ("splitn" (builtin :ref (list :usize pat) (list :iter (str-ref)) (s n p)
                  `(list-iter (str-splitn ,s ,n ,p))))
      ("rsplit" (builtin :ref (list pat) (list :iter (str-ref)) (s p)
                  `(both-ends (reverse (str-split ,s ,p)))))
      ("matches" (builtin :ref (list pat) (list :iter (str-ref)) (s p)
                   `(both-ends (str-matches ,s ,p))))
      ("is_ascii" (builtin :ref nil :bool (s) `(every (lambda (c) (< (char-code c) 128)) ,s)))
      ("insert" (and owned (rt :mut (list :usize :char) :unit 'str-insert)))
      ("insert_str" (and owned (rt :mut (list :usize (str-ref)) :unit 'str-insert)))
      ("replace_range" (and owned (rt :mut (list (list :range-bounds) (str-ref)) :unit
                                      'str-replace-range)))
      ("remove" (and owned (rt :mut (list :usize) :char 'str-remove)))
      ("retain" (and owned
                     (builtin :mut (list (list :fn (list :char) :bool)) :unit (s f)
                       `(let ((s ,s)) (assign-into s (remove-if-not ,f s))))))
      ("chars" (rt :ref nil (list :iter :char) 'vec-iter))
      ("bytes" (builtin :ref nil (list :iter :u8) (s) `(vec-iter (str-bytes ,s))))
      ("as_bytes" (builtin :ref nil (list :ref nil (list :slice :u8)) (s) `(str-bytes ,s)))
      ("into_bytes" (and (eq ty :string)
                         (builtin :value nil (list :vec :u8) (s) `(vec-from (str-bytes ,s)))))
      ("char_indices" (rt :ref nil (list :iter (list :tuple :usize :char)) 'str-char-indices))
      ("split" (builtin :ref (list pat) (list :iter (str-ref)) (s p) `(both-ends (str-split ,s ,p))))
      ("split_whitespace" (builtin :ref nil (list :iter (str-ref)) (s)
                            `(both-ends (str-split-whitespace ,s))))
      ("lines" (builtin :ref nil (list :iter (str-ref)) (s) `(both-ends (str-lines ,s))))
      ("parse"
       (let ((target (parse-target targs expected))
             (failure (fresh)))
         ;; The error type follows from the target, which may only become
         ;; known later: let n: u16 = text.parse().unwrap();
         (flet ((settle ()
                  (let* ((target (prune target))
                         (yours (from-str-method target)))
                    (cond (yours        ; Result<Self, Self::Err>
                           (unify failure (third (fsig-ret yours))))
                          ((or (float-type-p target)
                               (and (tv-p target) (eq (tv-kind target) :float)))
                           (unify failure :parse-float-error))
                          ((integral-type-p target) (unify failure :parse-int-error))
                          (t nil)))))
           (unless (settle)
             (defer (unless (settle)
                      (if (tv-p (prune target))
                          (rust-error nil "cannot tell what `.parse()` should produce here: ~
                                           write `.parse::<i32>()`, say (it can parse integers, ~
                                           floats, and types that implement `FromStr`)")
                          (rust-error nil "`.parse::<~A>()` is not supported: it can parse integers, ~
                                           floats, and types of yours that implement `FromStr`"
                                      (type-string target)))))))
         (builtin :ref nil (list :result target failure) (s)
           (let* ((target (prune target))
                  (yours (from-str-method target)))
             (cond (yours (call-form yours s))
                   ((int-type-p target) `(parse-int ,s ,(int-bits target) ,(int-signed-p target)))
                   ((float-type-p target) `(parse-float ,s ,(float-zero target)))
                   ((integral-type-p target) `(parse-int ,s 32 t))
                   (t `(parse-float ,s 0d0))))))))))

;;; ------------------------------------------------------------------
;;; Vec<T>, [T; N] and [T]

(defun vec-method (ty name)
  (let* ((elt (second ty))
         (growable (eq (car ty) :vec))
         (elt-ref (list :ref nil elt)))
    (flet ((key-fn-type () (list :fn (list elt-ref) (fresh))))
      (string-case name
        ("len" (builtin :ref nil :usize (v) `(length ,v)))
        ("is_empty" (builtin :ref nil :bool (v) `(zerop (length ,v))))
        ("push" (and growable (rt :mut (list elt) :unit 'vec-push)))
        ("pop" (and growable (rt :mut nil (list :option elt) 'vec-pop)))
        ("clear" (and growable (rt-dropping elt :mut nil :unit 'vec-clear 'vec-clear-dropping)))
        ("truncate" (and growable (rt-dropping elt :mut (list :usize) :unit
                                               'vec-truncate 'vec-truncate-dropping)))
        ("insert" (and growable (rt :mut (list :usize elt) :unit 'vec-insert)))
        ("remove" (and growable (rt :mut (list :usize) elt 'vec-remove)))
        ("extend" (and growable (rt :mut (list (list :into-iter-or-refs elt)) :unit 'vec-extend)))
        ("append" (and growable
                       (builtin :mut (list (list :ref t ty)) :unit (v other)
                         `(let ((other ,other)) (vec-extend ,v other) (vec-clear other)))))
        ("dedup" (and growable (rt-dropping elt :mut nil :unit 'vec-dedup 'vec-dedup-dropping)))
        ("retain" (and growable
                       (builtin :mut (list (list :fn (list elt-ref) :bool)) :unit (v f)
                         `(let ((v ,v))
                            (assign-into v (remove-if-not
                                            ,(if (needs-drop-p elt)
                                                 `(dropping-unless ,f ',(drop-descriptor elt))
                                                 f)
                                            v))))))
        ("swap" (rt :mut (list :usize :usize) :unit 'vec-swap))
        ;; (of an array, which gives its elements away one at a time: another array)
        ("map" (and (eq (car ty) :array)
                    (let ((to (fresh)))
                      (builtin :value (list (list :fn (list elt) to)) (list :array to (third ty)) (a f)
                        `(map 'simple-vector ,f ,a)))))
        ("reverse" (builtin :mut nil :unit (v) `(let ((v ,v)) (replace v (reverse v)) nil)))
        ("sort" (rt :mut nil :unit 'vec-sort))
        ("sort_unstable" (rt :mut nil :unit 'vec-sort))
        (("sort_by_key" "sort_unstable_by_key" "sort_by_cached_key")
         (builtin :mut (list (key-fn-type)) :unit (v key)
           `(let ((key ,key))
              (vec-sort ,v (lambda (a b) (rust-less (funcall key a) (funcall key b)))))))
        (("sort_by" "sort_unstable_by")
         (rt :mut (list (list :fn (list elt-ref elt-ref) (ordering-type))) :unit 'vec-sort-by))
        ("binary_search" (rt :ref (list elt-ref) (list :result :usize :usize) 'vec-binary-search))
        ("chunks" (rt :ref (list :usize) (list :iter (list :ref nil (list :slice elt))) 'vec-chunks))
        ("chunks_exact" (builtin :ref (list :usize) (list :iter (list :ref nil (list :slice elt))) (v n)
                          `(vec-chunks ,v ,n t)))
        ("rchunks" (builtin :ref (list :usize) (list :iter (list :ref nil (list :slice elt))) (v n)
                     `(vec-chunks ,v ,n nil t)))
        ("chunks_mut" (rt :mut (list :usize) (list :iter (list :ref t (list :slice elt))) 'vec-chunks))
        ("chunks_exact_mut" (builtin :mut (list :usize) (list :iter (list :ref t (list :slice elt))) (v n)
                              `(vec-chunks ,v ,n t)))
        ("windows" (rt :ref (list :usize) (list :iter (list :ref nil (list :slice elt))) 'vec-windows))
        ("split_at" (rt :ref (list :usize)
                        (list :tuple (list :ref nil (list :slice elt)) (list :ref nil (list :slice elt)))
                        'slice-split-at))
        ("split_at_mut" (rt :mut (list :usize)
                            (list :tuple (list :ref t (list :slice elt)) (list :ref t (list :slice elt)))
                            'slice-split-at))
        ("split_first" (rt :ref nil (list :option (list :tuple elt-ref (list :ref nil (list :slice elt))))
                           'vec-split-first))
        ("split_last" (rt :ref nil (list :option (list :tuple elt-ref (list :ref nil (list :slice elt))))
                          'vec-split-last))
        ("extend_from_slice" (and growable
                                  (builtin :mut (list (list :ref nil (list :slice elt))) :unit (v items)
                                    `(vec-extend ,v ,(clone-form items (list :vec elt))))))
        ("drain" (and growable
                      (rt :mut (list (list :range-bounds)) (list :iter elt) 'vec-drain)))
        ("split_off" (and growable (rt :mut (list :usize) ty 'vec-split-off)))
        ("resize" (and growable
                       (builtin :mut (list :usize elt) :unit (v n value)
                         (let ((drop (drop-descriptor elt)) (clone (clone-how elt)))
                           `(vec-resize ,v ,n ,value ,@(cond (clone `(',drop ,@clone))
                                                             (drop `(',drop))))))))
        ("swap_remove" (and growable (rt :mut (list :usize) elt 'vec-swap-remove)))
        ("get_mut" (builtin :mut (list :usize) (list :option (list :ref t elt)) (v i)
                     (if (container-type-p elt) `(vec-get ,v ,i) `(vec-get-mut ,v ,i))))
        ("first_mut" (builtin :mut nil (list :option (list :ref t elt)) (v)
                       (if (container-type-p elt) `(vec-first ,v) `(vec-get-mut ,v 0))))
        ("last_mut" (builtin :mut nil (list :option (list :ref t elt)) (v)
                      (if (container-type-p elt)
                          `(vec-last ,v)
                          `(let ((v ,v)) (vec-get-mut v (1- (length v)))))))
        ("fill" (builtin :mut (list elt) :unit (v x) `(progn (fill ,v ,x) nil)))
        ("copy_from_slice" (rt :mut (list (list :ref nil (list :slice elt))) :unit 'slice-copy-from))
        ("clone_from_slice" (builtin :mut (list (list :ref nil (list :slice elt))) :unit (v from)
                              `(slice-clone-from ,v ,from ',(drop-descriptor elt) ,@(clone-how elt))))
        ("rotate_left" (rt :mut (list :usize) :unit 'slice-rotate-left))
        ("rotate_right" (rt :mut (list :usize) :unit 'slice-rotate-right))
        (("reserve" "reserve_exact") (and growable (rt :mut (list :usize) :unit 'vec-reserve)))
        ("shrink_to_fit" (and growable (builtin :mut nil :unit (v) `(progn ,v nil))))
        ("shrink_to" (and growable (builtin :mut (list :usize) :unit (v n) `(progn ,v ,n nil))))
        ("deref" (and growable (builtin :ref nil (list :ref nil (list :slice elt)) (v) v)))
        ("deref_mut" (and growable (builtin :mut nil (list :ref t (list :slice elt)) (v) v)))
        ("contains" (builtin :ref (list elt-ref) :bool (v x) (bool `(find ,x ,v :test #'rust-equal))))
        ("first" (rt :ref nil (list :option elt-ref) 'vec-first))
        ("last" (rt :ref nil (list :option elt-ref) 'vec-last))
        ("get" (rt :ref (list :usize) (list :option elt-ref) 'vec-get))
        ("iter" (rt :ref nil (list :iter elt-ref) 'vec-iter))
        ("into_iter" (rt :value nil (list :iter elt) 'vec-iter))
        ("iter_mut" (builtin :mut nil (list :iter (list :ref t elt)) (v)
                      (if (container-type-p elt) `(vec-iter ,v) `(vec-iter-mut ,v))))
        ("to_vec" (builtin :ref nil (list :vec elt) (v) `(to-vec ,v ,@(clone-how elt))))
        ;; (of things that are Copy: so each is what it was, with nothing to clone)
        ("repeat" (builtin :ref (list :usize) (list :vec elt) (v n)
                    (unless (copy-type-p elt)
                      (rust-error nil "the trait bound `~A: Copy` is not satisfied" (type-string elt)))
                    `(slice-repeat ,v ,n)))
        ;; a Vec of what a slice has; of a Vec or an array, another of the same
        ("to_owned" (if (eq (car ty) :slice)
                        (builtin :ref nil (list :vec elt) (v) `(to-vec ,v ,@(clone-how elt)))
                        (builtin :ref nil ty (v) (clone-form v ty))))
        ("clone" (if (eq (car ty) :slice)
                     (builtin :ref nil (list :ref nil ty) (v) v) ; a `&[T]` is Copy
                     (builtin :ref nil ty (v) (clone-form v ty))))
        ("as_slice" (builtin :ref nil (list :ref nil (list :slice elt)) (v) v))
        ("capacity" (builtin :ref nil :usize (v) `(array-dimension ,v 0)))
        ("join" (rt :ref (list (str-ref)) :string 'vec-join))
        ("concat" (let ((e (peel elt))) ; of vectors, or of slices borrowed from them
                    (cond ((member (type-head e) '(:vec :array :slice))
                           (rt :ref nil (list :vec (second e)) 'vec-concat))
                          ((member (peel e) '(:str :string))
                           (builtin :ref nil :string (v) `(vec-join ,v ""))))))))))

;;; ------------------------------------------------------------------
;;; Option<T> and Result<T, E>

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

(defun deref-target (ty)
  "What a `&T` to the type TY derefs to: a str for a String, a slice for a
Vec, what is in it for a Box. NIL for any other type."
  (let ((ty (prune ty)))
    (if (eq ty :string)
        :str
        (case (type-head ty)
          (:vec (list :slice (second ty)))
          (:box (second ty))))))

(defun option-method (ty name)
  (let* ((inner (second ty)) (u (fresh)) (e (fresh)))
    (string-case name
      ;; Option<String> -> Option<&str>, Option<Box<T>> -> Option<&T>
      ("as_deref" (let ((target (deref-target inner)))
                    (and target (builtin :ref nil (list :option (list :ref nil target)) (o) o))))
      ("as_deref_mut" (let ((target (deref-target inner)))
                        (and target
                             (builtin :mut nil (list :option (list :ref t target)) (o)
                               `(option-as-mut ,o ,(container-type-p target))))))
      ("unwrap" (builtin :value nil inner (o)
                  (let ((type (cl-type inner)))
                    (if (eq type t) `(unwrap ,o) `(unwrap ,o ',type)))))
      ("expect" (builtin :value (list (str-ref)) inner (o msg) `(expect ,o ,msg ',(cl-type inner))))
      ("unwrap_or" (rt-dropping inner :value (list inner) inner 'unwrap-or 'unwrap-or-dropping))
      ("unwrap_or_default" (builtin :value nil inner (o) ; (the default is made only if it is wanted)
                             `(let ((o ,o)) (if (some-p o) (some-value o) ,(default-form inner)))))
      ("unwrap_or_else" (builtin :value (list (list :fn nil inner)) inner (o f)
                          `(let ((o ,o)) (if (some-p o) (some-value o) (funcall ,f)))))
      ("is_some" (builtin :ref nil :bool (o) `(some-p ,o)))
      ("is_none" (builtin :ref nil :bool (o) `(eq ,o :none)))
      ("is_some_and" (builtin :value (list (list :fn (list inner) :bool)) :bool (o f)
                       `(let ((o ,o)) (and (some-p o) (funcall ,f (some-value o))))))
      ("map" (rt :value (list (list :fn (list inner) u)) (list :option u) 'option-map))
      ("map_or" (builtin :value (list u (list :fn (list inner) u)) u (o default f)
                  `(let ((o ,o) (d ,default))
                     (if (some-p o) ,(discard-after u 'd `(funcall ,f (some-value o))) d))))
      ("and_then" (rt :value (list (list :fn (list inner) (list :option u))) (list :option u)
                      'option-and-then))
      ("filter" (builtin :value (list (list :fn (list (list :ref nil inner)) :bool)) ty (o f)
                  `(let ((o ,o))
                     (if (and (some-p o) (funcall ,f (some-value o))) o ,(discard ty 'o :none)))))
      ("or" (builtin :value (list ty) ty (o other)
              `(let ((o ,o) (b ,other))
                 (if (some-p o) ,(discard ty 'b 'o) b))))
      ("xor" (builtin :value (list ty) ty (o other)
               `(let ((o ,o) (b ,other))
                  (cond ((and (some-p o) (eq b :none)) o)
                        ((and (eq o :none) (some-p b)) b)
                        (t ,(discard ty 'o (discard ty 'b :none)))))))
      ("and" (builtin :value (list (list :option u)) (list :option u) (o other)
               `(let ((o ,o) (b ,other))
                  (if (some-p o) ,(discard ty 'o 'b) ,(discard (list :option u) 'b :none)))))
      ("zip" (builtin :value (list (list :option u)) (list :option (list :tuple inner u)) (o other)
               `(let ((o ,o) (b ,other))
                  (if (and (some-p o) (some-p b))
                      (some (vector (some-value o) (some-value b)))
                      ,(discard ty 'o (discard (list :option u) 'b :none))))))
      ("ok_or_else" (builtin :value (list (list :fn nil e)) (list :result inner e) (o f)
                      `(let ((o ,o)) (if (some-p o) (ok (some-value o)) (err (funcall ,f))))))
      ("map_or_else" (builtin :value (list (list :fn nil u) (list :fn (list inner) u)) u (o d f)
                       `(let ((o ,o)) (if (some-p o) (funcall ,f (some-value o)) (funcall ,d)))))
      ("flatten" (and (eq (type-head (prune inner)) :option)
                      (builtin :value nil (prune inner) (o)
                        `(let ((o ,o)) (if (some-p o) (some-value o) :none)))))
      ("or_else" (builtin :value (list (list :fn nil ty)) ty (o f)
                   `(let ((o ,o)) (if (some-p o) o (funcall ,f)))))
      ("ok_or" (builtin :value (list e) (list :result inner e) (o error)
                 `(let ((o ,o) (e ,error))
                    (if (some-p o) ,(discard e 'e '(ok (some-value o))) (err e)))))
      ("take" (rt :mut nil ty 'option-take))
      ("replace" (rt :mut (list inner) ty 'option-replace))
      ("insert" (builtin :mut (list inner) (list :ref t inner) (o value)
                  `(option-insert ,o ,value ,(container-type-p inner) ',(drop-descriptor ty))))
      ("get_or_insert" (builtin :mut (list inner) (list :ref t inner) (o value)
                         (if (needs-drop-p inner)
                             ;; where something is there, the value is not wanted
                             `(let* ((place ,o) (value ,value) (used nil))
                                (prog1 (option-get-or-insert place (lambda () (setf used t) value)
                                                             ,(container-type-p inner))
                                  (unless used ,(drop-form 'value inner))))
                             `(let* ((place ,o) (value ,value))
                                (option-get-or-insert place (lambda () value)
                                                      ,(container-type-p inner))))))
      ("get_or_insert_with" (builtin :mut (list (list :fn nil inner)) (list :ref t inner) (o make)
                              `(option-get-or-insert ,o ,make ,(container-type-p inner))))
      ("transpose" (let ((result (prune inner)))
                     (and (eq (type-head result) :result)
                          (rt :value nil (list :result (list :option (second result)) (third result))
                              'option-transpose))))
      ("as_ref" (builtin :ref nil (list :option (list :ref nil inner)) (o) o))
      ("as_mut" (builtin :mut nil (list :option (list :ref t inner)) (o)
                  `(option-as-mut ,o ,(container-type-p inner))))
      (("cloned" "copied")
       (and (ref-type-p (prune inner))
            (let ((cloned (list :option (third (prune inner)))))
              (builtin :value nil cloned (o) (clone-form o cloned)))))
      ("iter" (builtin :ref nil (list :iter (list :ref nil inner)) (o)
                `(let ((o ,o)) (both-ends (if (some-p o) (list (some-value o)) nil))))))))

(defun result-method (ty name)
  (let* ((okt (second ty)) (errt (third ty)) (u (fresh)))
    (flet ((dbg (type) `(lambda (x) (debug-string x ,(quoted-type type)))))
      (string-case name
        ("unwrap" (builtin :value nil okt (r) `(unwrap-result ,r ,(dbg errt) ',(cl-type okt))))
        ("expect" (builtin :value (list (str-ref)) okt (r msg)
                    `(expect-result ,r ,msg ,(dbg errt) ',(cl-type okt))))
        ("unwrap_err" (builtin :value nil errt (r) `(unwrap-err ,r ,(dbg okt))))
        ("unwrap_or" (builtin :value (list okt) okt (r d)
                       `(let ((r ,r) (d ,d))
                          (if (ok-p r) ,(discard okt 'd '(ok-value r)) ,(discard errt '(err-value r) 'd)))))
        ("unwrap_or_default" (builtin :value nil okt (r)
                               `(let ((r ,r))
                                  (if (ok-p r) (ok-value r) ,(discard errt '(err-value r) (default-form okt))))))
        ("unwrap_or_else" (builtin :value (list (list :fn (list errt) okt)) okt (r f)
                            `(let ((r ,r)) (if (ok-p r) (ok-value r) (funcall ,f (err-value r))))))
        ("is_ok" (builtin :ref nil :bool (r) `(ok-p ,r)))
        ("is_err" (builtin :ref nil :bool (r) `(err-p ,r)))
        ("is_ok_and" (builtin :value (list (list :fn (list okt) :bool)) :bool (r f)
                       `(let ((r ,r))
                          (if (ok-p r) (funcall ,f (ok-value r)) ,(discard errt '(err-value r) nil)))))
        ("is_err_and" (builtin :value (list (list :fn (list errt) :bool)) :bool (r f)
                        `(let ((r ,r))
                           (if (err-p r) (funcall ,f (err-value r)) ,(discard okt '(ok-value r) nil)))))
        ("map_or" (builtin :value (list u (list :fn (list okt) u)) u (r default f)
                    `(let ((r ,r) (d ,default))
                       (if (ok-p r)
                           ,(discard-after u 'd `(funcall ,f (ok-value r)))
                           ,(discard errt '(err-value r) 'd)))))
        ("map_or_else" (builtin :value (list (list :fn (list errt) u) (list :fn (list okt) u)) u (r d f)
                         `(let ((r ,r))
                            (if (ok-p r) (funcall ,f (ok-value r)) (funcall ,d (err-value r))))))
        ("ok" (builtin :value nil (list :option okt) (r)
                `(let ((r ,r)) (if (ok-p r) (some (ok-value r)) ,(discard errt '(err-value r) :none)))))
        ("err" (builtin :value nil (list :option errt) (r)
                 `(let ((r ,r)) (if (err-p r) (some (err-value r)) ,(discard okt '(ok-value r) :none)))))
        ("map" (builtin :value (list (list :fn (list okt) u)) (list :result u errt) (r f)
                 `(let ((r ,r)) (if (ok-p r) (ok (funcall ,f (ok-value r))) r))))
        ("map_err" (builtin :value (list (list :fn (list errt) u)) (list :result okt u) (r f)
                     `(let ((r ,r)) (if (err-p r) (err (funcall ,f (err-value r))) r))))
        ("and_then" (builtin :value (list (list :fn (list okt) (list :result u errt)))
                        (list :result u errt) (r f)
                      `(let ((r ,r)) (if (ok-p r) (funcall ,f (ok-value r)) r))))
        ("as_ref" (builtin :ref nil (list :result (list :ref nil okt) (list :ref nil errt)) (r) r))
        ;; Result<String, E> -> Result<&str, &E>
        ("as_deref" (let ((target (deref-target okt)))
                      (and target
                           (builtin :ref nil (list :result (list :ref nil target) (list :ref nil errt))
                               (r)
                             r))))
        ("transpose" (let ((option (prune okt)))
                       (and (eq (type-head option) :option)
                            (rt :value nil (list :option (list :result (second option) errt))
                                'result-transpose))))))))

;;; ------------------------------------------------------------------
;;; Iterators

(defun iter-method (ty name targs expected)
  (let* ((item (second ty)) (u (fresh)) (item-ref (list :ref nil item)))
    (flet ((adaptor (params ret fn) (rt :value params ret fn))
           (compared (ret emit)
             ;; with anything `for` could loop over, whose items compare with these:
             ;; and are of the same type, where nothing says otherwise
             (make-bm :value (list (list :into-iter u))
                      (lambda (node)
                        (declare (ignore node))
                        (when (could-unify u item) (unify u item))
                        ret)
                      emit))
           (numeric-fold (fn identity)
             (let ((ret (if targs (first targs) (peel item))))
               (builtin :value nil ret (it)
                 (let ((final (prune ret)))
                   (cond ((float-type-p final) `(,fn ,it ,(float identity (float-zero final))))
                         ((and (eq final :duration) (eq fn 'iter-sum)) `(duration-sum ,it))
                         (t (let ((int (final-int final)))
                              `(,fn ,it ,identity ,(int-bits int) ,(int-signed-p int))))))))))
      (string-case name
        ("map" (adaptor (list (list :fn (list item) u)) (list :iter u) 'iter-map))
        ("filter" (adaptor (list (list :fn (list item-ref) :bool)) ty 'iter-filter))
        ("filter_map" (adaptor (list (list :fn (list item) (list :option u))) (list :iter u)
                               'iter-filter-map))
        ("inspect" (adaptor (list (list :fn (list item-ref) :unit)) ty 'iter-inspect))
        ("enumerate" (adaptor nil (list :iter (list :tuple :usize item)) 'iter-enumerate))
        ("rev" (adaptor nil ty 'iter-rev))
        ("zip" (adaptor (list (list :into-iter u)) (list :iter (list :tuple item u)) 'iter-zip))
        ("chain" (adaptor (list (list :into-iter item)) ty 'iter-chain))
        ("take" (adaptor (list :usize) ty 'iter-take))
        ("skip" (adaptor (list :usize) ty 'iter-skip))
        ("step_by" (adaptor (list :usize) ty 'iter-step-by))
        ("take_while" (adaptor (list (list :fn (list item-ref) :bool)) ty 'iter-take-while))
        ("skip_while" (adaptor (list (list :fn (list item-ref) :bool)) ty 'iter-skip-while))
        (("cloned" "copied")
         (and (ref-type-p (prune item))
              (let ((cloned (third (prune item))))
                (builtin :value nil (list :iter cloned) (it)
                  `(iter-cloned ,it ,@(clone-how cloned))))))
        (("into_iter" "iter" "by_ref" "fuse") (builtin :value nil ty (it) it))
        ("peekable" (adaptor nil ty 'iter-peekable))
        ("peek" (rt :mut nil (list :option item-ref) 'iter-peek-opt))
        ("scan" (let ((state (fresh)) (out (fresh)))
                  (builtin :value (list state (list :fn (list (list :ref t state) item) (list :option out)))
                      (list :iter out) (it init f)
                    `(iter-scan ,it ,init ,f ,(not (container-type-p state))))))
        ("map_while" (adaptor (list (list :fn (list item) (list :option u))) (list :iter u)
                              'iter-map-while))
        ("flat_map" (let ((each (fresh)))
                      (make-bm :value (list (list :fn (list item) each))
                               (lambda (node) (list :iter (iterable-item-type each node)))
                               (lambda (it f) (flattened-form `(iter-map ,it ,f) each)))))
        ("flatten" (make-bm :value nil
                            (lambda (node) (list :iter (iterable-item-type item node)))
                            (lambda (it) (flattened-form it item))))
        ("cycle" (adaptor nil ty 'iter-cycle))
        ("partition"
         ;; (Vec<T>, Vec<T>); from an iterator of &T, Rust also allows vectors of T
         (let* ((x (and expected (prune expected)))
                (wanted (and (eq (type-head x) :tuple) (prune (second x))))
                (wanted (and (eq (type-head wanted) :vec) (prune (second wanted))))
                (elt (if (and wanted (not (tv-p wanted)) (not (ref-type-p wanted)) (ref-type-p (prune item)))
                         (peel item)
                         item)))
           (adaptor (list (list :fn (list item-ref) :bool))
                    (list :tuple (list :vec elt) (list :vec elt))
                    'iter-partition)))
        ("unzip" (let ((a (fresh)) (b (fresh)))
                   (and (unify item (list :tuple a b))
                        (rt :value nil (list :tuple (list :vec a) (list :vec b)) 'iter-unzip))))
        ("find_map" (adaptor (list (list :fn (list item) (list :option u))) (list :option u)
                             'iter-find-map))
        ("reduce" (adaptor (list (list :fn (list item item) item)) (list :option item) 'iter-reduce))
        ("min_by" (adaptor (list (list :fn (list item-ref item-ref) (ordering-type))) (list :option item)
                           'iter-min-by))
        ("max_by" (adaptor (list (list :fn (list item-ref item-ref) (ordering-type))) (list :option item)
                           'iter-max-by))
        ("eq" (compared :bool (lambda (a b) `(iter-equal ,a ,b))))
        ("ne" (compared :bool (lambda (a b) `(not (iter-equal ,a ,b)))))
        ("cmp" (compared (ordering-type) (lambda (a b) `(iter-cmp ,a ,b))))
        ("partial_cmp" (compared (list :option (ordering-type))
                                 (lambda (a b) `(iter-partial-cmp ,a ,b))))
        (("lt" "le" "gt" "ge")
         (let ((op (intern (string-upcase name) :keyword)))
           (compared :bool (lambda (a b) `(ordering-test ,op (iter-partial-cmp ,a ,b))))))
        ("next" (rt :mut nil (list :option item) 'iter-next-opt))
        ("next_back" (rt :mut nil (list :option item) 'iter-next-back-opt))
        ("nth_back" (rt :mut (list :usize) (list :option item) 'iter-nth-back))
        ("len" (rt :ref nil :usize 'iter-exact-len))
        ("count" (rt :value nil :usize 'iter-count))
        ("sum" (numeric-fold 'iter-sum 0))
        ("product" (numeric-fold 'iter-product 1))
        ("fold" (adaptor (list u (list :fn (list u item) u)) u 'iter-fold))
        ("rfold" (adaptor (list u (list :fn (list u item) u)) u 'iter-rfold))
        ("for_each" (adaptor (list (list :fn (list item) :unit)) :unit 'iter-for-each))
        ("any" (adaptor (list (list :fn (list item) :bool)) :bool 'iter-any))
        ("all" (adaptor (list (list :fn (list item) :bool)) :bool 'iter-all))
        ("find" (adaptor (list (list :fn (list item-ref) :bool)) (list :option item) 'iter-find))
        ("rfind" (adaptor (list (list :fn (list item-ref) :bool)) (list :option item) 'iter-rfind))
        ("position" (adaptor (list (list :fn (list item) :bool)) (list :option :usize) 'iter-position))
        ("rposition" (adaptor (list (list :fn (list item) :bool)) (list :option :usize) 'iter-rposition))
        ("min" (rt :value nil (list :option item) 'iter-min))
        ("max" (rt :value nil (list :option item) 'iter-max))
        ("min_by_key" (adaptor (list (list :fn (list item-ref) u)) (list :option item) 'iter-min-by-key))
        ("max_by_key" (adaptor (list (list :fn (list item-ref) u)) (list :option item) 'iter-max-by-key))
        ("last" (rt :value nil (list :option item) 'iter-last))
        ("nth" (rt :value (list :usize) (list :option item) 'iter-nth))
        ("collect"
         ;; into what: the turbofish says, or else what is wanted of the call,
         ;; where that is a String, a Result, an Option, one of the
         ;; collections, or nothing at all; failing that, a Vec. And where
         ;; nothing is known of what is wanted, that is seen to later.
         (if (and (null targs) (or (null expected) (tv-p (prune expected))))
             (collect-later item)
             (let ((wanted (cond (targs (first targs))
                                 ((or (member (prune expected) '(:string :unit))
                                      (member (type-head (prune expected)) '(:result :option :adt))
                                      (map-type-p expected)
                                      (set-type-p expected)
                                      (row-like-p expected))
                                  expected)
                                 (t (fresh)))))
               (multiple-value-bind (ret how) (collection-of wanted item)
                 (if ret
                     (make-bm :value nil ret how)
                     (make-bm :value nil (lambda (node) (cannot-collect node wanted item))
                              #'identity))))))))))

(defun cannot-collect (node wanted item)
  (rust-error node "a value of type `~A` cannot be built from an iterator over elements of type `~A`"
              (type-string wanted) (type-string item)))

(defun collect-later (item)
  "The `collect()` of an iterator of ITEM, where nothing says yet what it is
to make: `let found = words.collect(); Ok(found)`. That is whatever the value
turns out to have to be, by the time the body it is in has been checked; and
a Vec, if nothing said."
  (let ((wanted (fresh)) (how nil))
    (flet ((settle (node)
             (or how
                 (multiple-value-bind (ret emit) (collection-of wanted item)
                   (unless ret (cannot-collect node wanted item))
                   (setf how emit)))))
      (make-bm :value nil
               (lambda (node)
                 (before-defaults (final)
                   (when (or final how (not (tv-p (prune wanted))))
                     (settle node)))
                 wanted)
               (lambda (it) (funcall (settle nil) it))))))

(defun collecting-impl (wanted item &optional choose)
  "The program's own `impl FromIterator<ITEM> for WANTED`, if it has one. With
CHOOSE, that is the one to be used: the types are held to what it says, and
the answer is its `from_iter`, an FSIG."
  (let ((impl (and (not (tv-p (prune wanted)))
                   (find-if (lambda (impl)
                              (and (could-unify (timpl-self-type impl) wanted)
                                   (could-unify (timpl-first-arg impl) item)))
                            (impls-of (std-trait "FromIterator") wanted)))))
    (cond ((not (and impl choose)) impl)
          (t (unify (timpl-self-type impl) wanted)
             (unify (timpl-first-arg impl) item)
             (note-chosen (gethash "from_iter" (timpl-methods impl)))))))

(defun collection-of (wanted item)
  "What collect() makes of an iterator of ITEM when WANTED is asked of it:
\(values type how), HOW being a function from the form of the iterator to the
form that collects it. NIL if such items do not collect into that."
  (let ((wanted (prune wanted)) (item (prune item)))
    (cond ((eq wanted :string)        ; of chars, or of pieces of text, borrowed or not
           (let ((bare (prune (peel item))))
             (and (or (member bare '(:char :str :string))
                      (and (tv-p bare) (eq (tv-kind bare) :any)))
                  (values :string (lambda (it) `(iter-collect-string ,it))))))
          ;; a type of the program's own, by its `impl FromIterator`
          ((collecting-impl wanted item)
           (let ((sig (collecting-impl wanted item t)))
             (values wanted (lambda (it) (call-form sig it)))))
          ;; nothing: the iterator is run for what it does
          ((eq wanted :unit)
           (and (unify item :unit) (values :unit (lambda (it) `(progn (iter-count ,it) nil)))))
          ;; pairs into a HashMap, and anything into a HashSet
          ((map-type-p wanted)
           (and (unify item (cons :tuple (cddr wanted)))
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

;;; ------------------------------------------------------------------
;;; Dispatch

(defparameter *displayed-std-kinds* '(poison-error try-lock-error send-error try-send-error)
  "The generic types of the standard library, other than those that show as
what they hold, that `{}` prints: each has a SHOWN-AS that says what as.")

(defun displayable-p (ty)
  "Does TY implement Display: can `{}` print it?"
  (let ((ty (shown-type ty)))
    (or (numeric-type-p ty)
        (member ty '(:bool :char :str :string :parse-int-error :parse-float-error :fmt-error
                     :path-display :strip-prefix-error :io-error :utf8-error :from-utf8-error
                     :try-from-int-error :try-from-slice-error :borrow-error :borrow-mut-error
                     :recv-error :exit-status :system-time-error))
        ;; io::ErrorKind, env::VarError, and why a channel gave nothing
        (member ty '((:adt error-kind) (:adt var-error) (:adt try-recv-error)
                     (:adt recv-timeout-error))
                :test #'equal)
        ;; PoisonError<T>, and the like
        (and (eq (type-head ty) :std) (member (second ty) *displayed-std-kinds*) t)
        ;; char::to_uppercase() gives an iterator that can also be printed
        (char-iter-type-p ty)
        ;; a type with an `impl Display` of yours, or a `dyn Display`
        (user-display-p ty))))

(defun char-iter-type-p (ty)
  (let ((ty (prune ty)))
    (and (consp ty) (eq (car ty) :iter) (eq (prune (second ty)) :char))))

(defun universal-method (ty name &optional by-ref expected)
  "Methods every type has. BY-REF: the receiver is a reference to a TY, as in
`a.max(b)` where both are `&T`: then nothing changes hands. EXPECTED is the
type that is wanted of the call, if that is known."
  (string-case name
    ;; Borrow::borrow, of whatever has no `borrow` of its own
    ("borrow" (lent-method ty expected))
    ;; (a closure may own what it took, for all that its type is one Rust copies)
    (("clone" "to_owned") (builtin :ref nil ty (x)
                            (cond ((maybe-owning-p ty) `(clone-value ,x))
                                  ((and (copy-type-p ty) (not (needs-copy-p ty))) x)
                                  (t (clone-form x ty)))))
    ;; `a.clone_from(&b)`, which is `*a = b.clone()` where nothing has to be dropped. (Where
    ;; something has, the library's types each do it in an order of their own.)
    ("clone_from" (and (not (needs-drop-p ty))
                       (builtin :mut (list (list :ref nil ty)) :unit (place from)
                         (if (container-type-p ty)
                             `(assign-into ,place ,(clone-form from ty))
                             `(progn (setf (loc-value ,place) ,(clone-form from ty)) nil)))))
    ("to_string" (and (displayable-p ty)
                      (builtin :ref nil :string (x)
                        (multiple-value-bind (directive argument) (format-directive x ty nil)
                          `(fmt ,directive ,argument)))))
    ("into" (builtin :value nil ty (x) x))
    ;; (:peeled T): the other value, behind however many references --
    ;; inside `sort_by(|a, b| a.cmp(b))` both are `&T`, and `&T` is Ord too
    ;; (:comparable T): the same, or what T has an `==` for: a &str, for a String
    ("eq" (builtin :ref (list (list :comparable ty)) :bool (a b) `(rust-equal ,a ,b)))
    ("ne" (builtin :ref (list (list :comparable ty)) :bool (a b) `(not (rust-equal ,a ,b))))
    ("cmp" (and (orderable-p ty) (not (mentions-float-p ty))
                (builtin :ref (list (list :peeled ty)) (ordering-type) (a b)
                  `(ordering-of (rust-compare ,a ,b)))))
    ("partial_cmp" (and (orderable-p ty)
                        (builtin :ref (list (list :peeled ty)) (list :option (ordering-type)) (a b)
                          `(partial-ordering ,a ,b))))
    (("max" "min") (and (orderable-p ty) (not (mentions-float-p ty))
                        (let ((own (if by-ref :unit ty))) ; (nothing is dropped of a `()`)
                          (builtin :value (list (list :peeled ty))
                              (cond ((eq ty :str) (str-ref))
                                    (by-ref (list :ref nil ty))
                                    (t ty))
                              (a b)
                            ;; (of two that are equal, `max` gives the second and `min`
                            ;; the first; the other one is thrown away)
                            `(let ((a ,a) (b ,b))
                               ,(if (string= name "max")
                                    `(if (rust-less b a) ,(discard own 'b 'a) ,(discard own 'a 'b))
                                    `(if (rust-less b a) ,(discard own 'a 'b) ,(discard own 'b 'a))))))))))

(defun ordering-method (name)
  "Methods of std::cmp::Ordering."
  (let ((ty (ordering-type)))
    (flet ((test (&rest which) (make-bm :value nil :bool (lambda (o) (bool `(member ,o ',which))))))
      (string-case name
        ("reverse" (rt :value nil ty 'ordering-reverse))
        ("then" (builtin :value (list ty) ty (a b) `(let ((a ,a) (b ,b)) (if (eq a :equal) b a))))
        ("then_with" (builtin :value (list (list :fn nil ty)) ty (a f)
                       `(let ((a ,a)) (if (eq a :equal) (funcall ,f) a))))
        ("is_eq" (test :equal))
        ("is_ne" (test :less :greater))
        ("is_lt" (test :less))
        ("is_gt" (test :greater))
        ("is_le" (test :less :equal))
        ("is_ge" (test :greater :equal))))))

(defun formatter-method (name)
  "Methods of fmt::Formatter, as an `impl Display` uses them."
  (let ((result (list :result :unit :fmt-error)))
    (string-case name
      ("write_str" (rt :mut (list (str-ref)) result 'fmt-write-str))
      ("pad" (rt :mut (list (str-ref)) result 'fmt-pad))
      ("alternate" (builtin :ref nil :bool (f) (bool `(getf (formatter-spec ,f) :alternate))))
      ("sign_plus" (builtin :ref nil :bool (f) (bool `(getf (formatter-spec ,f) :plus))))
      ("width" (builtin :ref nil (list :option :usize) (f)
                 `(option-of (getf (formatter-spec ,f) :width))))
      ("precision" (builtin :ref nil (list :option :usize) (f)
                     `(option-of (getf (formatter-spec ,f) :precision))))
      ("fill" (builtin :ref nil :char (f) `(or (getf (formatter-spec ,f) :fill) #\Space))))))

(defun box-method (ty name)
  "Methods of Box<T> itself; everything else is a method of the T inside."
  (let ((inner (second ty)))
    (string-case name
      (("as_ref" "deref") (builtin :ref nil (list :ref nil inner) (b) b))
      (("as_mut" "deref_mut") (builtin :mut nil (list :ref t inner) (b) b)))))

(defun error-object-method (name)
  "Methods of `dyn Error`."
  (string-case name
    ("source" (builtin :ref nil
                  (list :option (list :ref nil (trait-object-type (std-trait "Error"))))
                  (e)
                `(error-source ,e)))
    (t nil)))

(defparameter *operator-methods*
  '(("add" . :add) ("sub" . :sub) ("mul" . :mul) ("div" . :div) ("rem" . :rem)
    ("bitand" . :bit-and) ("bitor" . :bit-or) ("bitxor" . :bit-xor)
    ("shl" . :shl) ("shr" . :shr) ("neg" . :neg) ("not" . :not))
  "What the traits of std::ops call the operators: name . operator.")

(defun named-operator-method (ty name)
  "`a.add(b)`, `x.neg()`: an operator on numbers, or on bools, called by the
name that its trait gives it. It does what the operator does."
  (let ((op (cdr (assoc name *operator-methods* :test #'string=)))
        (kind (cond ((eq ty :bool) :bool) ((integral-type-p ty) :int) (t :float))))
    (flet ((binary (of)
             (builtin :value (list of) ty (a b) (arith-form op ty a b))))
      (case op
        ((:add :sub :mul :div :rem) (and (not (eq kind :bool)) (binary ty)))
        ((:bit-and :bit-or :bit-xor) (and (not (eq kind :float)) (binary ty)))
        ((:shl :shr) (and (eq kind :int) (binary (fresh :int))))
        (:neg (and (not (eq kind :bool))
                   (or (eq kind :float) (int-signed-p (final-int ty)))
                   (builtin :value nil ty (a) (negate-form ty a))))
        (:not (and (not (eq kind :float))
                   (builtin :value nil ty (a) (not-form ty a))))))))

(defun find-builtin-method (ty name targs expected)
  "The built-in method NAME on the (already auto-dereferenced) type TY, or NIL."
  (let ((ty (prune ty)))
    (cond ((integral-type-p ty) (or (int-method ty name) (named-operator-method ty name)))
          ((numeric-type-p ty) (or (float-method ty name targs) (named-operator-method ty name)))
          ((eq ty :char) (char-method name))
          ((eq ty :bool) (or (bool-method name) (named-operator-method ty name)))
          ((member ty '(:str :string)) (string-method ty name targs expected))
          ((eq ty :formatter) (formatter-method name))
          ((member ty '(:duration :instant :system-time :system-time-error)) (time-method ty name))
          ((member ty '(:thread :thread-builder :thread-scope)) (thread-method ty name))
          ((member ty '(:condvar :wait-timeout-result :barrier :barrier-wait-result))
           (sync-method ty name))
          ((assoc ty *atomic-types*) (atomic-method ty name))
          ((opaque-type-p ty) (io-method ty name expected))
          ((atom ty) nil)
          (t (case (car ty)
               (:box (box-method ty name))
               ((:vec :slice :array) (or (vec-method ty name) (vec-writer-method ty name)))
               (:option (option-method ty name))
               (:result (result-method ty name))
               (:iter (iter-method ty name targs expected))
               (:adt (case (second ty)
                       (ordering (ordering-method name))
                       (process-child (child-method name))
                       (t (or (range-method ty name targs expected)
                              (own-io-method ty name)))))
               (:std (case (second ty)
                       ((hash-map btree-map) (hash-map-method ty name))
                       ((hash-set btree-set) (hash-set-method ty name))
                       (map-entry (map-entry-method ty name))
                       ((vec-deque linked-list) (queue-method ty name))
                       (binary-heap (heap-method ty name))
                       ((rc arc) (rc-method ty name))
                       ((weak sync-weak) (weak-method ty name))
                       (ref-cell (ref-cell-method ty name))
                       (cell (cell-method ty name))
                       ;; (a guard: what it has borrowed answers, the next step along)
                       ((cell-ref cell-mut mutex-guard rw-read-guard rw-write-guard) nil)
                       ((join-handle scoped-join-handle) (join-handle-method ty name))
                       (mutex (mutex-method ty name))
                       (rw-lock (rw-lock-method ty name))
                       ((poison-error try-lock-error) (lock-error-method ty name))
                       ((sender sync-sender) (sender-method ty name))
                       (receiver (receiver-method ty name))
                       ((once-lock once-cell) (once-method ty name))
                       (local-key (local-key-method ty name))
                       ;; (what it makes answers, the next step along)
                       ((lazy-lock lazy-cell) nil)
                       (t (std-generic-method ty name))))
               (:ref (or (slice-reader-method ty name) ; `impl Read for &[u8]`
                         (shared-handle-method ty name)))
               (:dyn (or (and (error-object-p ty) (error-object-method name))
                         (io-trait-method ty name)))
               (t nil))))))

;;; ------------------------------------------------------------------
;;; std::mem::size_of and friends. A value here is a Lisp object, laid out as
;;; Lisp pleases; what rustc would make of its type is worked out from the
;;; type alone, for a 64-bit machine.

(defun unsized-type-p (ty)
  "Is TY a type that is only ever met behind a pointer, which then carries
its length, or its vtable, beside the address?"
  (let ((ty (prune ty)))
    (or (eq ty :str)
        (eq (type-head ty) :slice)
        (and (eq (type-head ty) :dyn) (not (third ty))))))

(defun round-up (n unit) (* unit (ceiling n unit)))

(defun struct-layout (layouts in-order)
  "The layout of a struct whose fields have LAYOUTS. rustc puts the fields in
whatever order wastes least; every size being a multiple of its alignment,
that leaves no padding between them at all. IN-ORDER keeps them as they were
declared, which is what #[repr(C)] asks for."
  (let ((align (reduce #'max layouts :key #'second :initial-value 1))
        (end 0))
    (dolist (layout layouts)
      (when in-order (setf end (round-up end (second layout))))
      (incf end (first layout)))
    (list (round-up end align) align (reduce #'max layouts :key #'third :initial-value 0))))

(defun discriminant-layout (adt)
  "The layout of an enum none of whose variants has fields: its discriminant,
in the integer its #[repr] names, or else the smallest that holds them all."
  (let* ((discs (mapcar #'variant-disc (adt-variants adt)))
         (named (find-if (lambda (word) (let ((k (type-name-keyword word))) (and k (int-type-p k))))
                         (adt-repr adt)))
         (size (cond (named (/ (int-bits (type-name-keyword named)) 8))
                     ((member "C" (adt-repr adt) :test #'string=) 4)
                     ((null (cdr discs)) 0) ; nothing to tell apart
                     (t (let ((lo (reduce #'min discs)) (hi (reduce #'max discs)))
                          (find-if (lambda (bytes)
                                     (let ((bits (* 8 bytes)))
                                       (or (<= 0 lo hi (1- (ash 1 bits)))
                                           (<= (- (ash 1 (1- bits))) lo hi (1- (ash 1 (1- bits)))))))
                                   '(1 2 4 8)))))))
    (list size (max size 1) (if (zerop size) 0 (- (ash 1 (* 8 size)) (length discs))))))

(defun adt-layout (ty)
  (let* ((adt (adt-of ty))
         (repr (and adt (adt-repr adt))))
    (cond ((or (null adt) (adt-view adt)) nil)
          ((intersection repr '("packed" "align") :test #'string=) nil)
          ((eq (adt-kind adt) :struct)
           (let ((layouts (mapcar (lambda (field) (type-layout (field-type field))) (adt-fields adt))))
             (and (every #'identity layouts)
                  (struct-layout layouts (member "C" repr :test #'string=)))))
          ((every (lambda (v) (eq (variant-style v) :unit)) (adt-variants adt))
           (discriminant-layout adt))
          (t nil))))

(defun type-layout (ty)
  "What rustc makes of the type TY: (size alignment niches), the first two
in bytes. NICHES is how many bit patterns no value of TY ever has, which is
where an Option of it puts its None. NIL for a type whose layout is not
worked out here: an enum with fields, a closure, a trait object."
  (let ((ty (prune ty)))
    (flet ((pointer (to) (if (unsized-type-p to) (list 16 8 1) (list 8 8 1))))
      (cond ((integral-type-p ty) (let ((n (/ (int-bits (final-int ty)) 8))) (list n n 0)))
            ((numeric-type-p ty) (if (eq (final-float ty) :f32) (list 4 4 0) (list 8 8 0)))
            ((eq ty :bool) (list 1 1 254))
            ((eq ty :char) (list 4 4 (- (ash 1 32) #x110000)))
            ((member ty '(:unit :never)) (list 0 1 0))
            ((eq ty :string) (list 24 8 (ash 1 63)))
            ((atom ty) nil)
            (t (case (car ty)
                 (:vec (list 24 8 (ash 1 63)))
                 (:ref (pointer (third ty)))
                 (:box (pointer (second ty)))
                 (:tuple (let ((layouts (mapcar #'type-layout (cdr ty))))
                           (and (every #'identity layouts) (struct-layout layouts nil))))
                 (:array (let ((elt (type-layout (second ty))) (n (third ty)))
                           (and elt (integerp n)
                                (list (* n (first elt)) (second elt) (if (plusp n) (third elt) 0)))))
                 (:option (let ((inner (type-layout (second ty))))
                            (and inner
                                 (destructuring-bind (size align niches) inner
                                   (if (plusp niches)
                                       (list size align (1- niches))
                                       (list (+ size align) align 254))))))
                 (:adt (adt-layout ty))
                 (t nil)))))))

(defun layout-function (name targs)
  "std::mem::size_of_val(&x), size_of::<T>(), align_of_val(&x) and align_of::<T>()."
  (let* ((of-value (member name '("size_of_val" "align_of_val") :test #'string=))
         (size (member name '("size_of" "size_of_val") :test #'string=))
         (subject (if of-value (fresh) (if targs (first targs) (fresh)))))
    (flet ((answer (ty) (funcall (if size #'first #'second) (type-layout ty))))
      (make-bm nil (and of-value (list (list :ref nil subject)))
               (lambda (node)
                 (defer
                   (let ((ty (resolve subject)))
                     (cond ((tv-p ty)
                            (rust-error node "type annotations needed: `~A` of what? Write `~:*~A::<T>()`" name))
                           ((and of-value (unsized-type-p ty) (not (eq (type-head ty) :dyn))))
                           ((null (type-layout ty))
                            (rust-error node "`~A` is not known for `~A`: nothing here is laid out in memory ~
                                              the way rustc would do it, and what it would make of this type ~
                                              is not worked out"
                                        name (type-string ty))))))
                 :usize)
               (lambda (&optional value)
                 (let ((ty (resolve subject)))
                   (cond ((not of-value) (answer ty))
                         ;; a str or a slice is as long as it is
                         ((eq ty :str) (if size `(str-len ,value) `(progn ,value 1)))
                         ((eq (type-head ty) :slice)
                          (if size
                              `(* (length ,value) ,(first (type-layout (second ty))))
                              `(progn ,value ,(second (type-layout (second ty))))))
                         (t `(progn ,value ,(answer ty))))))))))

;;; ------------------------------------------------------------------
;;; Associated functions and constants of built-in types

(defun type-name-keyword (name)
  (let ((k (find name (append *int-types* '(:f32 :f64 :bool :char)) :test #'string-equal)))
    (and k (string= name (string-downcase k)) k)))

(defun find-builtin-fn (segs targs)
  "Built-in associated and free functions: String::new, Vec::with_capacity,
Box::new, std::mem::swap... Returns a BM whose SELF is NIL. SEGS is the path
as it was written, or as a `use` lets it be written: `swap`, `memory::swap`."
  (or (builtin-fn-at segs targs)
      (loop for path in (import-expansions segs)
              thereis (builtin-fn-at path targs))))

(defun builtin-fn-value (segs targs)
  "The built-in function SEGS, if it can stand as a value: .map(String::from)."
  (let ((bm (find-builtin-fn segs targs)))
    (and bm
         (not (functionp (bm-ret bm)))
         (notany (lambda (p)
                   (member (type-head p) '(:comparable :into-iter :into-iter-or-refs :range-bounds :key-range :reader :writer :bytes-like
                                           :error-payload :key :stdio-like :path-likes
                                           :path-like-pairs)))
                 (bm-params bm))
         (cond ((member '(:path-like) (bm-params bm) :test #'equal)
                (make-bm nil (open-path-likes (bm-params bm)) (bm-ret bm) (bm-emit bm)))
               ;; .map(u64::from): of integers, there
               ((member '(:int-or-bool) (bm-params bm) :test #'equal)
                (make-bm nil (substitute-if (fresh :int) (lambda (p) (equal p '(:int-or-bool)))
                                            (bm-params bm))
                         (bm-ret bm) (bm-emit bm)))
               (t bm)))))

(defun builtin-fn-at (segs targs)
  (declare (ignorable targs))
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (prim (and head (type-name-keyword head)))
         (a (fresh)))
    (flet ((fn (params ret emit) (make-bm nil params ret emit)))
      (or
       (io-function segs)
       (process-function segs)
       (hash-function segs targs)
       (collection-function segs targs)
       (rc-function segs targs)
       (time-function segs)
       (thread-function segs targs)
       (sync-function segs targs)
       (once-function segs targs)
       (atomic-function segs)
       (range-function segs)
       (cond
        ((equal head "String")
         (string-case last
           ("new" (fn nil :string (lambda () '(new-string))))
           ("from" (fn (list (str-ref)) :string (lambda (s) `(to-string ,s))))
           ("with_capacity" (fn (list :usize) :string (lambda (n) `(new-string ,n))))))
        ((equal head "Vec")
         (let ((ty (list :vec (if targs (first targs) a))))
           (string-case last
             ("new" (fn nil ty (lambda () '(make-vec))))
             ("with_capacity" (fn (list :usize) ty (lambda (n) `(make-vec ,n))))
             ;; of an array, or of a Vec; of a slice or an array that is
             ;; borrowed, a copy; of text, its bytes: see FIND-CONVERSION
             ("from" (let ((source (fresh)) (conversion nil))
                       (fn (list source)
                           (lambda (node)
                             (unless (setf conversion (find-conversion source ty))
                               (rust-error node "the trait bound `~A: From<~A>` is not satisfied"
                                           (type-string ty) (type-string source)))
                             ty)
                           (lambda (x) (conversion-form conversion x ty))))))))
        ((equal head "Box")
         (string-case last ("new" (fn (list a) (list :box a) (lambda (x) x)))))
        ((equal head "mem")
         (string-case last
           ("swap" (fn (list (list :ref t a) (list :ref t a)) :unit (lambda (x y) `(swap-values ,x ,y))))
           ("replace" (fn (list (list :ref t a) a) a
                          (lambda (place value)
                            (if (container-type-p a)
                                `(let ((p ,place)) (prog1 (moved-out p) (assign-into p ,value)))
                                `(let ((p ,place)) (prog1 (loc-value p) (setf (loc-value p) ,value)))))))
           ("take" (fn (list (list :ref t a)) a
                       (lambda (place)
                         (if (container-type-p a)
                             `(let ((p ,place)) (prog1 (moved-out p) (assign-into p ,(default-form a))))
                             `(let ((p ,place))
                                (prog1 (loc-value p) (setf (loc-value p) ,(default-form a))))))))
           ("drop" (fn (list a) :unit (lambda (x) (if (needs-drop-p a) (drop-form x a) `(progn ,x nil)))))
           (("size_of_val" "size_of" "align_of_val" "align_of") (layout-function last targs))))
        ((equal head "env")
         (string-case last
           ("args" (fn nil (list :iter :string) (lambda () '(both-ends (program-args)))))))
        ((equal head "hint")
         (string-case last
           ("black_box" (fn (list a) a (lambda (x) `(black-box ,x))))
           ("spin_loop" (fn nil :unit (lambda () '(sb-ext:spin-loop-hint))))))
        ;; std::iter: iterators made from a value or a closure
        ((equal head "iter")
         (string-case last
           ("once" (fn (list a) (list :iter a) (lambda (x) `(vec-iter (vector ,x)))))
           ("empty" (fn nil (list :iter (if targs (first targs) a)) (lambda () '(vec-iter (vector)))))
           ("repeat" (fn (list a) (list :iter a) (lambda (x) `(iter-repeat ,x ,@(clone-how a)))))
           ;; (so many of it, as `vec![x; n]` makes them: clones, and then x itself)
           ("repeat_n" (fn (list a :usize) (list :iter a)
                           (lambda (x n)
                             (let ((drop (drop-descriptor a)) (clone (clone-how a)))
                               `(vec-iter (vec-repeat ,x ,n ,@(cond (clone `(',drop ,@clone))
                                                                     (drop `(',drop)))))))))
           ("repeat_with" (fn (list (list :fn nil a)) (list :iter a) (lambda (f) `(forward-only ,f))))
           ;; (of anything that `for` could loop over, on either side)
           ("zip" (let ((b (fresh)))
                    (fn (list (list :into-iter a) (list :into-iter b)) (list :iter (list :tuple a b))
                        (lambda (x y) `(iter-zip ,x ,y)))))
           ("from_fn" (fn (list (list :fn nil (list :option a))) (list :iter a)
                          (lambda (f) `(iter-from-fn ,f))))
           ("successors" (fn (list (list :option a) (list :fn (list (list :ref nil a)) (list :option a)))
                             (list :iter a)
                             (lambda (first f) `(iter-successors ,first ,f))))))
        ((and (equal head "cmp") (member last '("max" "min") :test #'string=))
         (fn (list a a) a
             (lambda (x y)
               (if (numeric-type-p a)
                   `(,(if (string= last "max") 'max 'min) ,x ,y)
                   ;; as the methods have it: see UNIVERSAL-METHOD
                   `(let ((x ,x) (y ,y))
                      ,(if (string= last "max")
                           `(if (rust-less y x) ,(discard a 'y 'x) ,(discard a 'x 'y))
                           `(if (rust-less y x) ,(discard a 'x 'y) ,(discard a 'y 'x))))))))
        ((and (= n 1) (string= last "drop"))
         (fn (list a) :unit (lambda (x) (if (needs-drop-p a) (drop-form x a) `(progn ,x nil)))))
        ((eq prim :char)
         (string-case last
           ("from" (fn (list :u8) :char (lambda (x) `(code-char ,x))))
           ("from_u32" (fn (list :u32) (list :option :char)
                           (lambda (x) `(let ((x ,x))
                                          (if (or (<= #xD800 x #xDFFF) (> x #x10FFFF))
                                              :none
                                              (some (code-char x)))))))
           ("from_digit" (fn (list :u32 :u32) (list :option :char)
                             (lambda (d radix)
                               `(let ((c (digit-char ,d ,radix)))
                                  (if c (some (char-downcase c)) :none)))))))
        ((and prim (int-type-p prim)
              (member last '("from_be_bytes" "from_le_bytes" "from_ne_bytes") :test #'string=))
         (fn (list (list :array :u8 (floor (int-bits prim) 8))) prim
             (lambda (bytes)
               `(int-from-bytes ,bytes ,(int-bits prim) ,(int-signed-p prim)
                                ,(string= last "from_be_bytes")))))
        ((and prim (int-type-p prim) (string= last "from"))
         ;; from a narrower integer, or from a bool: 1 for true
         (fn (list '(:int-or-bool)) prim
             (lambda (x) `(let ((x ,x)) (if (integerp x) x (if x 1 0))))))
        ((and prim (int-type-p prim) (string= last "try_from")) ; from another integer type
         (fn (list (fresh :int)) (list :result prim :try-from-int-error)
             (lambda (x) `(int-try-from ,x ,(int-bits prim) ,(int-signed-p prim)))))
        ((and prim (int-type-p prim) (string= last "from_str")) ; FromStr, as `parse` uses it
         (fn (list (str-ref)) (list :result prim :parse-int-error)
             (lambda (s) `(parse-int ,s ,(int-bits prim) ,(int-signed-p prim)))))
        ((and prim (float-type-p prim) (string= last "from_str"))
         (fn (list (str-ref)) (list :result prim :parse-float-error)
             (lambda (s) `(parse-float ,s ,(float-zero prim)))))
        ((and prim (int-type-p prim) (string= last "from_str_radix"))
         (fn (list (str-ref) :u32) (list :result prim :parse-int-error)
             (lambda (s radix) `(parse-int ,s ,(int-bits prim) ,(int-signed-p prim) ,radix))))
        ((and prim (float-type-p prim) (string= last "from"))
         (fn (list a) prim (lambda (x) `(float ,x ,(float-zero prim)))))
        ((and (eq prim :f32) (string= last "from_bits"))
         (fn (list :u32) :f32 (lambda (bits) `(sb-kernel:make-single-float (wrap-int ,bits 32 t)))))
        ((and (eq prim :f64) (string= last "from_bits"))
         (fn (list :u64) :f64 (lambda (bits) `(double-float-of-bits ,bits))))
        ((and prim (string= last "default"))
         (fn nil prim (lambda () (default-form prim)))))
       ;; a method of a primitive used as a function: f64::max(a, b), .all(char::is_alphabetic)
       (and prim (or (numeric-type-p prim) (eq prim :char))
            (let ((method (find-builtin-method prim last nil nil)))
              (and method (eq (bm-self method) :value) (not (functionp (bm-ret method)))
                   (fn (cons prim (bm-params method)) (bm-ret method) (bm-emit method)))))
       ;; and of the other built-in types: .partition(Result::is_ok), .map(str::trim).
       ;; The function's first parameter is what the method calls `self`.
       (let* ((owner (cond ((equal head "Option") (list :option (fresh)))
                           ((equal head "Result") (list :result (fresh) (fresh)))
                           ((equal head "Vec") (list :vec (fresh)))
                           ((equal head "String") :string)
                           ((equal head "str") :str)))
              (method (and owner (find-builtin-method owner last nil nil))))
         (and method
              (not (functionp (bm-ret method)))
              (notany (lambda (p) (member (type-head p) '(:peeled :comparable :into-iter :into-iter-or-refs :range-bounds
                                                          :key-range)))
                      (bm-params method))
              (fn (cons (ecase (bm-self method)
                          (:value owner)
                          (:ref (list :ref nil owner))
                          (:mut (list :ref t owner)))
                        (bm-params method))
                  (bm-ret method) (bm-emit method))))))))

(defun builtin-const (segs)
  "i32::MAX, f64::EPSILON, std::f64::consts::PI ... => (values type value) or
NIL. SEGS is the path as written, or as a `use` lets it be written."
  (dolist (path (cons segs (import-expansions segs)))
    (multiple-value-bind (type value) (builtin-const-at path)
      (when type (return (values type value))))))

(defun builtin-const-at (segs)
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (prim (and head (type-name-keyword head))))
    (cond ((and prim (int-type-p prim))
           (string-case last
             ("MAX" (values prim (int-max prim)))
             ("MIN" (values prim (int-min prim)))
             ("BITS" (values :u32 (int-bits prim)))))
          ((and prim (float-type-p prim))
           (let ((double (eq prim :f64)))
             (string-case last
               ("MAX" (values prim (if double most-positive-double-float most-positive-single-float)))
               ("MIN" (values prim (if double most-negative-double-float most-negative-single-float)))
               ("MIN_POSITIVE" (values prim (if double
                                                least-positive-normalized-double-float
                                                least-positive-normalized-single-float)))
               ("EPSILON" (values prim (if double (scale-float 1d0 -52) (scale-float 1f0 -23))))
               ("INFINITY" (values prim (if double sb-ext:double-float-positive-infinity
                                            sb-ext:single-float-positive-infinity)))
               ("NEG_INFINITY" (values prim (if double sb-ext:double-float-negative-infinity
                                                sb-ext:single-float-negative-infinity)))
               ;; (the quiet one with nothing else set, and no sign: as Rust's is on any machine)
               ("NAN" (values prim (if double
                                       (sb-kernel:make-double-float #x7ff80000 0)
                                       (sb-kernel:make-single-float #x7fc00000)))))))
          ((eq prim :char)
           (string-case last
             ("MAX" (values :char (code-char #x10FFFF)))))
          ((and (equal head "Duration") (library-time-path-p segs)) (duration-constant last))
          ;; time::UNIX_EPOCH, SystemTime::UNIX_EPOCH: the start of the clock's count
          ((and (string= last "UNIX_EPOCH") (member head '("time" "SystemTime") :test #'equal)
                (library-time-path-p segs))
           (values :system-time 0))
          ((equal head "consts")
           (let* ((single (member "f32" segs :test #'string=))
                  (prototype (if single 1f0 1d0))
                  (ty (if single :f32 :f64)))
             (string-case last
               ("PI" (values ty (float pi prototype)))
               ("TAU" (values ty (float (* 2 pi) prototype)))
               ("E" (values ty (float (exp 1d0) prototype)))
               ("SQRT_2" (values ty (float (sqrt 2d0) prototype)))
               ("LN_2" (values ty (float (log 2d0) prototype)))
               ("LN_10" (values ty (float (log 10d0) prototype)))))))))
