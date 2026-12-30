;;;; builtins-time.lisp -- std::time: what the compiler knows
;;;;
;;;; Duration, Instant and SystemTime are the opaque types :DURATION, :INSTANT
;;;; and :SYSTEM-TIME, which are integers at run time: see rt-time.lisp. Their
;;;; operators are not impls that a program could have written, so
;;;; TIME-OPERATOR says what `+`, `-`, `*` and `/` make of them.

(in-package :clrust.compiler)

;;; Their functions are declared in src/library/std/time.rs. Here is what a call
;;; of one becomes, where that is not a call of one of the runtime's.

(defemit "std::time::Duration::ZERO" () () 0)
(defemit "std::time::Duration::MAX" () () +duration-max+)
(defemit ("std::time::UNIX_EPOCH" "std::time::SystemTime::UNIX_EPOCH") () () 0)

(defemit "std::time::Duration::from_secs" () (n) `(* ,n 1000000000))
(defemit "std::time::Duration::from_millis" () (n) `(* ,n 1000000))
(defemit "std::time::Duration::from_micros" () (n) `(* ,n 1000))
(defemit "std::time::Duration::from_nanos" () (n) n)

;; how many whole units, or how many past a second
(defemit "std::time::Duration::as_secs" () (nanos) `(values (floor ,nanos 1000000000)))
(defemit "std::time::Duration::as_millis" () (nanos) `(values (floor ,nanos 1000000)))
(defemit "std::time::Duration::as_micros" () (nanos) `(values (floor ,nanos 1000)))
(defemit "std::time::Duration::as_nanos" () (nanos) nanos)
(defemit "std::time::Duration::subsec_millis" () (nanos)
  `(values (floor (mod ,nanos 1000000000) 1000000)))
(defemit "std::time::Duration::subsec_micros" () (nanos)
  `(values (floor (mod ,nanos 1000000000) 1000)))
(defemit "std::time::Duration::subsec_nanos" () (nanos) `(mod ,nanos 1000000000))
(defemit "std::time::Duration::is_zero" () (nanos) `(zerop ,nanos))
(defemit "std::time::Duration::abs_diff" () (a b) `(abs (- ,a ,b)))
(defemit "std::time::SystemTimeError::duration" () (error) error)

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
