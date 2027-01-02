;;;; rt-time.lisp -- std::time at run time
;;;;
;;;; A Duration is a count of nanoseconds, and an Instant is a reading, in
;;;; nanoseconds, of a clock that is never set back. Both are integers here,
;;;; so they are compared, hashed, sorted and copied as integers are. Lisp's
;;;; integers do not overflow, so the limits that Rust's have are checked for:
;;;; a Duration holds no more than u64::MAX seconds and 999,999,999
;;;; nanoseconds, and an Instant counts its seconds in an i64.

(in-package :clrust.runtime)

(defconstant +nanos-per-sec+ 1000000000)

(defconstant +duration-max+ (+ (* (1- (expt 2 64)) +nanos-per-sec+) (1- +nanos-per-sec+))
  "Duration::MAX")

(deftype duration ()
  "What a Rust function that takes a Duration is declared to take."
  `(integer 0 ,+duration-max+))

;;; ------------------------------------------------------------------
;;; Durations

(defun duration-checked (nanos complaint)
  "NANOS as a Duration, or a panic that says COMPLAINT if they are too many."
  (when (> nanos +duration-max+) (panic complaint))
  nanos)

(defun duration-new (secs nanos)
  "Duration::new: nanoseconds past a second carry into the seconds."
  (duration-checked (+ (* secs +nanos-per-sec+) nanos) "overflow in Duration::new"))

(defun duration-try-from-float (secs)
  "Duration::try_from_secs_f64 and try_from_secs_f32 => Ok(SECS, to the
nearest nanosecond, and to the even one of two that are as near), or what is
wrong with SECS."
  (with-rust-floats
    (let ((unreal (or (sb-ext:float-nan-p secs) (sb-ext:float-infinity-p secs))))
      (cond ((and (not (sb-ext:float-nan-p secs)) (< secs 0)) (err :negative))
            ((or unreal (>= (rational secs) (expt 2 64))) (err :overflow-or-nan))
            (t (ok (values (round (* (rational secs) +nanos-per-sec+)))))))))

(defun float-secs-problem (kind)
  "What a TryFromFloatSecsError says."
  (format nil "cannot convert float seconds to Duration: value is ~:[either too big or NaN~;negative~]"
          (eq kind :negative)))

(setf (get :float-secs-error 'display-text) #'float-secs-problem)
(setf (get :float-secs-error 'debug-writer)
      (lambda (kind stream indent)
        (write-items stream indent "TryFromFloatSecsError" "}"
                     (list (cons "kind" (lambda (stream indent)
                                          (declare (ignore indent))
                                          (write-string (if (eq kind :negative) "Negative" "OverflowOrNan")
                                                        stream)))))))

(defun duration-from-float (secs)
  "Duration::from_secs_f64 and from_secs_f32"
  (let ((made (duration-try-from-float secs)))
    (if (ok-p made) (ok-value made) (panic (float-secs-problem (err-value made))))))

(defun duration-as-secs-f64 (d)
  (multiple-value-bind (secs nanos) (floor d +nanos-per-sec+)
    (+ (float secs 1d0) (/ (float nanos 1d0) 1d9))))

(defun duration-as-secs-f32 (d)
  (multiple-value-bind (secs nanos) (floor d +nanos-per-sec+)
    (+ (float secs 1f0) (/ (float nanos 1f0) 1f9))))

(defun duration-add (a b) (duration-checked (+ a b) "overflow when adding durations"))

(defun duration-sub (a b)
  (when (< a b) (panic "overflow when subtracting durations"))
  (- a b))

(defun duration-mul (d n)
  (duration-checked (* d n) "overflow when multiplying duration by scalar"))

(defun duration-times (n d)
  "`3 * d`: the number is on the left, and is worked out first."
  (duration-mul d n))

(defun duration-div (d n)
  (when (zerop n) (panic "divide by zero error when dividing duration by scalar"))
  (values (floor d n)))

(defun duration-option (nanos)
  "Some(NANOS), unless they are more than a Duration holds, or fewer than none."
  (if (<= 0 nanos +duration-max+) (some nanos) :none))

(defun duration-checked-add (a b) (duration-option (+ a b)))
(defun duration-checked-sub (a b) (duration-option (- a b)))
(defun duration-checked-mul (d n) (duration-option (* d n)))
(defun duration-checked-div (d n) (if (zerop n) :none (some (values (floor d n)))))
(defun duration-saturating-add (a b) (min (+ a b) +duration-max+))
(defun duration-saturating-sub (a b) (max (- a b) 0))

(defun duration-mul-f64 (d factor)
  (duration-from-float (with-rust-floats (* factor (duration-as-secs-f64 d)))))

(defun duration-div-f64 (d divisor)
  (duration-from-float (with-rust-floats (/ (duration-as-secs-f64 d) divisor))))

(defun duration-mul-f32 (d factor)
  (duration-from-float (with-rust-floats (* factor (duration-as-secs-f32 d)))))

(defun duration-div-f32 (d divisor)
  (duration-from-float (with-rust-floats (/ (duration-as-secs-f32 d) divisor))))

(defun duration-saturating-mul (d n) (min (* d n) +duration-max+))

(defun duration-sum (it)
  "Iterator::sum::<Duration>()"
  (let ((sum 0))
    (do-iter (d it) (incf sum d))
    (duration-checked sum "overflow in iter::sum over durations")))

;;; {:?} prints a Duration in seconds if it is as much as one, or else in
;;; the largest of ms, µs and ns that it is as much as one of: 1.5s, 250ms.
;;; It shows as many decimals as the Duration has, or as many as `{:.3?}`
;;; asks for, the last of them rounded to the nearest, and to the even one
;;; of two that are as near.

(defun duration-text (nanos &optional precision plus)
  (multiple-value-bind (places suffix)   ; how many decimals the unit leaves room for
      (cond ((>= nanos 1000000000) (values 9 "s"))
            ((>= nanos 1000000) (values 6 "ms"))
            ((>= nanos 1000) (values 3 "µs"))
            (t (values 0 "ns")))
    (let* ((kept (or precision places)) ; decimals shown: as many as asked for, or as there are
           ;; (for more than the unit has, the nanoseconds are multiplied: noughts)
           (scaled (round nanos (expt 10 (- places kept))))
           (digits (multiple-value-bind (whole fraction) (floor scaled (expt 10 kept))
                     (cons whole (if (zerop kept) "" (format nil "~V,'0D" kept fraction)))))
           (decimals (if precision (cdr digits) (string-right-trim "0" (cdr digits)))))
      (format nil "~:[~;+~]~D~:[.~A~;~*~]~A"
              plus (car digits) (zerop (length decimals)) decimals suffix))))

(defun duration-debug (nanos &key precision plus width align fill)
  "What {:?} prints for a Duration under a format spec. Padded to a width, it
goes to the left unless the spec says otherwise."
  (pad (duration-text nanos precision plus) width (or align :left) fill))

(setf (get :duration 'debug-writer)
      (lambda (nanos stream indent)
        (declare (ignore indent))
        (write-string (apply #'duration-debug nanos (spec-less *debug-spec* :zero)) stream)))

;;; ------------------------------------------------------------------
;;; Instants

(defconstant +instant-min+ (* (- (expt 2 63)) +nanos-per-sec+))
(defconstant +instant-max+ (+ (* (1- (expt 2 63)) +nanos-per-sec+) (1- +nanos-per-sec+)))

(deftype instant () `(integer ,+instant-min+ ,+instant-max+))

;; (the SBCL that Debian 13 has gives it no name)
(defconstant +clock-monotonic+ #+linux 1 #-linux sb-unix:clock-monotonic
  "The number that the system knows that clock by.")

(defun instant-now ()
  "Instant::now: what the system's clock that only goes forwards says."
  (multiple-value-bind (secs nanos) (sb-unix:clock-gettime +clock-monotonic+)
    (+ (* secs +nanos-per-sec+) nanos)))

(defun instant-since (later earlier)
  "duration_since, and `later - earlier`: no time at all, if EARLIER is the later."
  (max (- later earlier) 0))

(defun instant-checked-since (later earlier)
  (if (>= later earlier) (some (- later earlier)) :none))

(defun instant-elapsed (instant) (instant-since (instant-now) instant))

(defun instant-option (nanos)
  (if (<= +instant-min+ nanos +instant-max+) (some nanos) :none))

(defun instant-checked-add (instant d) (instant-option (+ instant d)))
(defun instant-checked-sub (instant d) (instant-option (- instant d)))

(defun instant-add (instant d)
  (let ((nanos (+ instant d)))
    (when (> nanos +instant-max+) (panic "overflow when adding duration to instant"))
    nanos))

(defun instant-sub (instant d)
  (let ((nanos (- instant d)))
    (when (< nanos +instant-min+) (panic "overflow when subtracting duration from instant"))
    nanos))

(setf (get :instant 'debug-writer)
      (lambda (instant stream indent)
        (multiple-value-bind (secs nanos) (floor instant +nanos-per-sec+)
          (flet ((number (n)
                   (lambda (stream indent) (declare (ignore indent)) (format stream "~D" n))))
            (write-items stream indent "Instant" "}"
                         (list (cons "tv_sec" (number secs)) (cons "tv_nsec" (number nanos)))
                         :braces t)))))

;;; ------------------------------------------------------------------
;;; SystemTime: so many nanoseconds after 1970 began, by the clock that can be
;;; set; or before it. What is added to an Instant is added to one the same way.

(defun system-time-now ()
  "SystemTime::now"
  (multiple-value-bind (secs nanos) (sb-unix:clock-gettime sb-unix:clock-realtime)
    (+ (* secs +nanos-per-sec+) nanos)))

(defun system-time-since (later earlier)
  "duration_since: how long LATER is after EARLIER; or, in an Err, how long
before it, which is what a SystemTimeError is."
  (if (>= later earlier) (ok (- later earlier)) (err (- earlier later))))

(defun system-time-elapsed (time) (system-time-since (system-time-now) time))

(setf (get :system-time 'debug-writer)
      (lambda (time stream indent)
        (multiple-value-bind (secs nanos) (floor time +nanos-per-sec+)
          (flet ((number (n)
                   (lambda (stream indent) (declare (ignore indent)) (format stream "~D" n))))
            (write-items stream indent "SystemTime" "}"
                         (list (cons "tv_sec" (number secs)) (cons "tv_nsec" (number nanos)))
                         :braces t)))))

(setf (get :system-time-error 'debug-writer)
      (lambda (nanos stream indent)
        (write-items stream indent "SystemTimeError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (funcall (get :duration 'debug-writer) nanos stream indent))))))
      (get :system-time-error 'display-text)
      (lambda (nanos) (declare (ignore nanos)) "second time provided was later than self"))

(defun thread-sleep (d)
  "std::thread::sleep"
  (yield-output)
  (sleep (/ d +nanos-per-sec+))
  nil)
