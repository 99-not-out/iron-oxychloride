;;;; builtins-time.lisp -- std::time, and thread::sleep: what the compiler knows
;;;;
;;;; Duration, Instant and SystemTime are the opaque types :DURATION, :INSTANT
;;;; and :SYSTEM-TIME, which are integers at run time: see rt-time.lisp. Their
;;;; operators are not impls that a program could have written, so
;;;; TIME-OPERATOR says what `+`, `-`, `*` and `/` make of them.

(in-package :clrust.compiler)

(defun library-time-path-p (segs)
  "Is it the library's type that SEGS, the path of a function or a constant,
starts from? A `Duration` or an `Instant` of the program's own hides the
library's, unless the path says `time::`."
  (let* ((n (length segs))
         (head (and (> n 1) (nth (- n 2) segs)))
         (module (and (> n 2) (nth (- n 3) segs))))
    (or (equal module "time")
        (not (and head (gethash head (crate-types *crate*)))))))

(defun time-function (segs)
  "The function that the path SEGS names, if it is one of Duration's or
Instant's, or thread::sleep."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit))
           (call (params ret function)
             (make-bm nil params ret (lambda (&rest arguments) `(,function ,@arguments)))))
      (when (library-time-path-p segs)
        (string-case head
          ("Duration"
           (string-case last
             ("new" (call (list :u64 :u32) :duration 'duration-new))
             ("from_secs" (fn (list :u64) :duration (lambda (n) `(* ,n 1000000000))))
             ("from_millis" (fn (list :u64) :duration (lambda (n) `(* ,n 1000000))))
             ("from_micros" (fn (list :u64) :duration (lambda (n) `(* ,n 1000))))
             ("from_nanos" (fn (list :u64) :duration (lambda (n) n)))
             ("from_secs_f64" (call (list :f64) :duration 'duration-from-float))
             ("from_secs_f32" (call (list :f32) :duration 'duration-from-float))))
          ("Instant"
           (string-case last
             ("now" (call nil :instant 'instant-now))))
          ("SystemTime"
           (string-case last
             ("now" (call nil :system-time 'system-time-now))))
          ("thread"
           (string-case last
             ("sleep" (call (list :duration) :unit 'thread-sleep)))))))))

(defun duration-constant (name)
  "(values type value) for `Duration::ZERO` and `Duration::MAX`."
  (string-case name
    ("ZERO" (values :duration 0))
    ("MAX" (values :duration +duration-max+))))

(defun time-method (ty name)
  "The methods of a Duration, of an Instant, and of a SystemTime and the
error that it gives when asked how long it is since a later time."
  (let ((d :duration) (i :instant) (s :system-time))
    (flet ((whole (ret form)             ; how many whole units, or how many past a second
             (make-bm :ref nil ret (lambda (x) (subst x 'nanos form)))))
      (case ty
        (:system-time
         (string-case name
           ("duration_since" (rt :ref (list s) (list :result d :system-time-error) 'system-time-since))
           ("elapsed" (rt :ref nil (list :result d :system-time-error) 'system-time-elapsed))
           ("checked_add" (rt :ref (list d) (list :option s) 'instant-checked-add))
           ("checked_sub" (rt :ref (list d) (list :option s) 'instant-checked-sub))))
        (:system-time-error
         (string-case name
           ("duration" (builtin :ref nil d (e) e)))) ; how far the wrong way round they were
        (:duration
          (string-case name
            ("as_secs" (whole :u64 '(values (floor nanos 1000000000))))
            ("as_millis" (whole :u128 '(values (floor nanos 1000000))))
            ("as_micros" (whole :u128 '(values (floor nanos 1000))))
            ("as_nanos" (whole :u128 'nanos))
            ("subsec_millis" (whole :u32 '(values (floor (mod nanos 1000000000) 1000000))))
            ("subsec_micros" (whole :u32 '(values (floor (mod nanos 1000000000) 1000))))
            ("subsec_nanos" (whole :u32 '(mod nanos 1000000000)))
            ("as_secs_f64" (rt :ref nil :f64 'duration-as-secs-f64))
            ("as_secs_f32" (rt :ref nil :f32 'duration-as-secs-f32))
            ("is_zero" (whole :bool '(zerop nanos)))
            ("checked_add" (rt :value (list d) (list :option d) 'duration-checked-add))
            ("checked_sub" (rt :value (list d) (list :option d) 'duration-checked-sub))
            ("checked_mul" (rt :value (list :u32) (list :option d) 'duration-checked-mul))
            ("checked_div" (rt :value (list :u32) (list :option d) 'duration-checked-div))
            ("saturating_add" (rt :value (list d) d 'duration-saturating-add))
            ("saturating_sub" (rt :value (list d) d 'duration-saturating-sub))
            ("mul_f64" (rt :value (list :f64) d 'duration-mul-f64))
            ("div_f64" (rt :value (list :f64) d 'duration-div-f64))
            ("abs_diff" (builtin :value (list d) d (a b) `(abs (- ,a ,b))))))
        (t
          (string-case name
            ("elapsed" (rt :ref nil d 'instant-elapsed))
            (("duration_since" "saturating_duration_since") (rt :ref (list i) d 'instant-since))
            ("checked_duration_since" (rt :ref (list i) (list :option d) 'instant-checked-since))
            ("checked_add" (rt :ref (list d) (list :option i) 'instant-checked-add))
            ("checked_sub" (rt :ref (list d) (list :option i) 'instant-checked-sub))))))))

(defun time-operator (op l r)
  "What the operator OP makes of operands of the types L and R, if one is a
Duration or an Instant: (values type function), the function being the one
of rt-time.lisp that is called with the two. NIL if it makes nothing of them.
A number that a Duration is multiplied or divided by is a u32. An operand
whose type is not known yet is taken to be what the other one needs, where
that is one thing only: `|extra| lap + extra` takes a Duration."
  (let ((l (prune l)) (r (prune r)))
    (flet ((is (ty wanted) (and (or (eq ty wanted) (tv-p ty)) (unify ty wanted))))
      (cond ((eq l :duration)
             (case op
               (:add (and (is r :duration) (values :duration 'duration-add)))
               (:sub (and (is r :duration) (values :duration 'duration-sub)))
               (:mul (and (is r :u32) (values :duration 'duration-mul)))
               (:div (and (is r :u32) (values :duration 'duration-div)))))
            ((eq l :instant)
             (case op
               (:add (and (is r :duration) (values :instant 'instant-add)))
               (:sub (cond ((eq r :duration) (values :instant 'instant-sub))
                           ((eq r :instant) (values :duration 'instant-since))))))
            ;; (a SystemTime is not taken from another: `duration_since` says
            ;; which of them was the later)
            ((eq l :system-time)
             (case op
               (:add (and (is r :duration) (values :system-time 'instant-add)))
               (:sub (and (is r :duration) (values :system-time 'instant-sub)))))
            ((and (eq op :mul) (eq r :duration) (is l :u32))
             (values :duration 'duration-times))))))
