;;;; check-control.lisp -- type-checking aggregates, control flow, closures,
;;;; macros and format strings; plus the entry points for bodies

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Aggregates

;;; Several expressions often come to one type: the branches of an `if`, the
;;; arms of a `match`, the elements of an array. Where it is known which, each
;;; is coerced to it. Where they alone say it, the first says what it is, and
;;; each after it is coerced to that: or if it cannot be, and those before it
;;; can be coerced to its own type, they are. So a `&String` and a `&str` are
;;; two `&str`s, in either order.

(defstruct (meeting (:constructor %make-meeting (wanted hint)))
  wanted                                ; the type, if something else says it
  hint                                  ; what the first is told to be like, if nothing does
  type                                  ; what those so far have come to; NIL if none has a value
  (exprs '()))                          ; those that have a value, the last first

(defun make-meeting (expected)
  (if (and expected (only-behind-a-pointer-p expected))
      (%make-meeting nil expected)
      (%make-meeting (and expected (not (open-type-p expected)) expected) nil)))

(defun coerces-p (from to)
  "Would a reference of the type FROM do where one of the type TO is wanted?"
  (with-trial-unification
    (null (catch 'mismatch
            (let ((*mismatch-thrown* t))
              (coerce-to (list :lit-bool t) from to)
              nil)))))

(defun plain-reference-p (ty)
  "Is TY a reference, and to no trait object or function? Those are made of
another value where they are wanted, and nothing is made of one."
  (let ((ty (prune ty)))
    (and (ref-type-p ty) (not (member (type-head (prune (third ty))) '(:dyn :fn :iter))))))

(defun coerce-value (expr from to)
  "EXPR, of the type FROM, has been checked, and is found to be wanted as TO.
What that takes is noted where the value is: at the end of a block, and in
each branch. (A block that was told of TO has seen to it.)"
  (let ((ends (if (eq (car expr) :block)
                  (and (third expr) (list (third expr)))
                  (info expr :met))))
    (cond ((and (eq (car expr) :block) (equal (resolve from) (resolve to))))
          (ends
           (dolist (end ends)
             (unless (eq (prune (ty-of end)) :never) (coerce-value end (ty-of end) to)))
           (setf (ty-of expr) to))
          ((info expr :coerce) (type-mismatch expr to from)) ; it has been, to another
          (t (coerce-to expr from to)))))

(defun meet (meeting expr)
  "Check EXPR, one more of those that come to one type."
  (let* ((wanted (meeting-wanted meeting))
         (so-far (meeting-type meeting))
         (ty (cond (wanted (check-expr expr wanted))
                   ;; (what a block is told to expect, it holds its value to)
                   ((and so-far (not (plain-reference-p so-far))) (check-expr expr nil so-far))
                   (t (check-expr expr nil (and (null so-far) (meeting-hint meeting)))))))
    (unless (eq (prune ty) :never)
      (cond (wanted (setf (meeting-type meeting) wanted))
            ((null so-far) (setf (meeting-type meeting) ty))
            ((and (plain-reference-p so-far) (plain-reference-p ty)
                  (not (coerces-p ty so-far)) (coerces-p so-far ty))
             (dolist (before (meeting-exprs meeting))
               (coerce-value before (ty-of before) ty))
             (setf (meeting-type meeting) ty))
            (t (coerce-value expr ty so-far)))
      (push expr (meeting-exprs meeting)))
    ty))

(defun met (meeting node)
  "The type that MEETING came to: what NODE is of, whose value is one of them."
  (unless (meeting-wanted meeting)
    (setf (info node :met) (meeting-exprs meeting)))
  (or (meeting-type meeting) :never))

(defun meet-elements (exprs type)
  "The type of the elements EXPRS of an array or a Vec: TYPE, if that says it."
  (let ((meeting (make-meeting type)))
    (dolist (expr exprs) (meet meeting expr))
    (or (meeting-type meeting) type)))

(defun unsizes-to-p (ty wanted)
  "Does a value of the type TY fit where WANTED is wanted only by losing
sight of its size or of what it is: a `&[T; 3]` as a `&[T]`, a `&String` as a
`&str`, a `Box<Circle>` as a `Box<dyn Shape>`? Or a reference by being looked
through: a `&&str` as a `&str`, a `&Rc<T>` as a `&T`, a `&mut T` as a `&T`?"
  (let ((ty (prune ty)) (wanted (prune wanted)))
    (flet ((loses-p (from to)
             (let ((from (prune from)) (to (prune to)))
               (or (and (eq (type-head to) :slice) (member (type-head from) '(:array :vec)))
                   (and (eq (type-head to) :dyn) (consp from) (not (eq (car from) :dyn)))
                   (and (eq (type-head to) :dyn)
                        (or (keywordp from) (and (tv-p from) (not (open-type-p from)))))
                   (and (eq to :str) (eq from :string))
                   (and (eq to :path) (eq from :path-buf))
                   (and (eq to :os-str) (eq from :os-string))
                   (and (eq to :c-str) (eq from :c-string))))))
      (cond ((and (ref-type-p ty) (ref-type-p wanted))
             (or (loses-p (third ty) (third wanted))
                 (and (plain-reference-p wanted) (not (open-type-p (third ty)))
                      (not (open-type-p (third wanted)))
                      (not (could-unify ty wanted))
                      (coerces-p ty wanted))))
            ((and (eq (type-head ty) :box) (eq (type-head wanted) :box))
             (loses-p (second ty) (second wanted)))
            ;; (a `&mut T` as a `*mut T`, and either as a `*const T`)
            ((ptr-type-p wanted)
             (and (or (ref-type-p ty) (ptr-type-p ty))
                  (or (second ty) (not (second wanted)))
                  (not (could-unify ty wanted))
                  (could-unify (third ty) (third wanted))))
            ;; (an `Arc<Circle>` as an `Arc<dyn Shape>`)
            ((and (rc-inner ty) (rc-inner wanted))
             (and (pointer-alike-p ty wanted) (loses-p (rc-inner ty) (rc-inner wanted))))
            ;; (a part of what a function returns, `-> (u8, impl Display)`)
            (t (loses-p ty wanted))))))

(defcheck (:tuple elements)
  (let* ((x (and expected (prune expected)))
         (hints (and (eq (type-head x) :tuple) (= (length (cdr x)) (length elements)) (cdr x))))
    (tuple-type (loop for e in elements
                      for i from 0
                      collect (let* ((hint (nth i hints))
                                     (ty (check-expr e nil hint)))
                                ;; where the tuple's type is known, each element is
                                ;; coerced to its place in it, as Rust does:
                                ;; ("keel", &[1, 2, 3]) as a (&str, &[u8])
                                (cond ((and hint (unsizes-to-p ty hint))
                                       (coerce-to e ty hint)
                                       hint)
                                      (t ty)))))))

(defun element-hint (expected heads)
  (let ((x (and expected (prune expected))))
    (if (member (type-head x) heads) (second x) (fresh))))

(defcheck (:array elements)
  (list :array (meet-elements elements (element-hint expected '(:array :slice)))
        (length elements)))

(defcheck (:array-repeat element count)
  (let ((elt (element-hint expected '(:array :slice))))
    (check-expr element elt)
    ;; (the length may name a constant of a block around this: the name is
    ;; looked up here, where the blocks are known)
    (let ((length (setf (info node :length) (const-usize count))))
      ;; more than one of it are copies of it: unless it is a constant that is
      ;; named, which is worked out again for each
      (when (and (integerp length) (> length 1)
                 (not (written-for-any-type-p))
                 (not (and (eq (car element) :block) (eq (fourth element) :const)))
                 (not (and (eq (car element) :path)
                           (eq (info element :kind) :global)
                           (eq (gvar-kind (info element :gvar)) :const))))
        (require-of-call
         node (list (trait-bound elt (std-trait "Copy"))) (expr-start element)
         '("the `Copy` trait is required because this value will be copied for each element of the array")))
      (list :array elt length))))

(defcheck (:vec-repeat element count)
  (let ((elt (element-hint expected '(:vec))))
    (check-expr element elt)
    (check-expr count :usize)
    ;; (clones of it, however many: it is what a function is given)
    (unless (written-for-any-type-p)
      (require-of-call node (list (trait-bound elt (std-trait "Clone"))) element))
    (list :vec elt)))

(defcheck (:struct-lit segs fields base &optional targs)
  (multiple-value-bind (adt variant ty) (resolve-adt-path (fold-value-path segs :struct :type) node)
    (unless adt
      (if (cdr segs)
          (rust-error node "cannot find struct or variant `~{~A~^::~}` in this scope" segs)
          (unresolved-name node segs :struct)))
    ;; Pair::<i32> { .. }; or what is wanted here says what a generic struct's fields are
    (give-arguments node ty targs)
    (let ((x (and expected (prune expected))))
      (when (eq (type-head x) :adt) (unify ty x)))
    (let ((defs (if variant (variant-fields variant) (adt-fields adt)))
          (seen '()))
      (dolist (given fields)
        (destructuring-bind (fname value) given
          (let ((def (find fname defs :key #'field-name :test #'string=)))
            (unless def
              (rust-error value "`~{~A~^::~}` has no field named `~A`" segs fname))
            (when (member fname seen :test #'string=)
              (rust-error value "field `~A` specified more than once" fname))
            ;; a struct cannot be made by someone who may not name every field of it
            (when (and (not variant) (field-private-p adt fname))
              (coded-error (or (node-loc given) (node-loc value)) "E0451"
                           "field `~A` of struct `~A` is private" fname (adt-name adt)))
            (push fname seen)
            (check-expr value (field-type def)))))
      ;; ... nor by leaving the fields that may not be named to another one
      (when (and base (not variant) (not (eq (car base) :rest)))
        (dolist (def defs)
          (when (and (not (member (field-name def) seen :test #'string=))
                     (field-private-p adt (field-name def)))
            (coded-error (expr-start base) "E0451" "field `~A` of struct `~A` is private"
                         (field-name def) (adt-name adt)))))
      (if base
          (check-expr base ty)
          (let ((missing (remove-if (lambda (d) (member (field-name d) seen :test #'string=)) defs)))
            (when missing
              (rust-error node "missing field~P ~{`~A`~^, ~} in initializer of `~{~A~^::~}`"
                          (length missing) (mapcar #'field-name missing) segs))))
      (setf (info node :adt) adt (info node :variant) variant)
      ty)))

(defcheck (:rest)                       ; `Name { field, .. }` that is not assigned to
  (coded-error (node-loc node) "E0797" "base expression required after `..`")
  (or expected (fresh)))

(defun range-item-type (lo hi)
  "Check LO and HI, the ends of a range that is stepped through; HI may be
missing. Returns the type of what the range holds: an integer type, or char."
  (let* ((int (fresh :int))
         (ty (check-expr lo nil int))
         (item (if (eq (prune ty) :char) :char int)))
    (coerce-to lo ty item)
    (when hi (check-expr hi item))
    item))

(defun written-range-type (lo hi inclusive)
  "What rustc calls the type of a range that is written with these ends, LO
and HI, which are checked here; either may be missing."
  (let ((ty (fresh)))
    (when lo (check-expr lo ty))
    (when hi (check-expr hi ty))
    (format nil "~A~:[<~A>~;~]"
            (written-range-name lo hi inclusive)
            (not (or lo hi)) (type-string ty))))

(defcheck (:range lo hi inclusive)
  (cond ((range-type-p expected)
         ;; where a `Range<T>` is wanted, the range has to be one
         (unless (string= (range-type-name expected) (written-range-name lo hi inclusive))
           (rust-error node "mismatched types: expected `~A`, found `~A`"
                       (type-string expected) (written-range-type lo hi inclusive)))
         (when lo (check-expr lo (third (prune expected))))
         (when hi (check-expr hi (third (prune expected))))
         (setf (info node :adt) (adt-of expected))
         (prune expected))
        ;; Where a range is gone through as soon as it is written, it is the
        ;; iterator and nothing more: whoever goes through it says so, by
        ;; wanting an iterator (see GONE-THROUGH).
        ((and lo (eq (type-head (and expected (prune expected))) :iter))
         (list :iter (range-item-type lo hi)))
        ;; Anywhere else it is a value of its own, as it is in Rust: a struct
        ;; of the library's with its ends for fields, which can be kept,
        ;; compared, shown and asked about, and is an iterator besides if it
        ;; has a start (see builtins-ranges.lisp).
        (t
         (let ((ty (written-range-value-type node)))
           (when lo (check-expr lo (third ty)))
           (when hi (check-expr hi (third ty)))
           (setf (info node :adt) (adt-of ty))
           ty))))

(defun gone-through (node)
  "What is wanted of NODE where it is only ever gone through: of a range
that is written there, that it be the iterator; of anything else, nothing."
  (and (eq (car node) :range) (list :iter (fresh))))

(defun check-range-contains (node range item)
  "`(lo..hi).contains(&x)`, asked of a range where it is written: does x lie
between its ends, either of which may be missing?"
  (destructuring-bind (lo hi inclusive) (cdr range)
    (declare (ignore inclusive))
    (let ((ty (fresh)))
      (when lo (check-expr lo ty))
      (when hi (check-expr hi ty))
      (check-expr item (list :ref nil ty))
      (defer (unless (orderable-p ty)
               (rust-error node "binary operation `<` cannot be applied to type `~A`"
                           (type-string ty))))
      (setf (info node :range-contains) t)
      :bool)))

(defun literal-cast-hint (operand target)
  "What rustc takes OPERAND to be, where it is cast to TARGET and is a
literal, or one with a `-` or a `!` before it: of the type TARGET, where
that is a type of number, and a u8, where it is cast to a char. (A literal
that cannot be of that type takes no notice: `1 as f64` is an i32.) NIL of
whatever else is cast, which is of the type it is of."
  (labels ((literal-p (node)
             (case (car node)
               ((:lit-int :lit-float) t)
               (:unary (and (member (second node) '(:neg :not)) (literal-p (third node)))))))
    (and (literal-p operand)
         (let ((target (prune target)))
           (cond ((eq target :char) :u8)
                 ((ptr-type-p target) :usize)
                 ((or (int-type-p target) (float-type-p target)) target))))))

(defcheck (:pinned operand)
  (let ((wanted (and expected (pin-inner (prune expected)))))
    (list :std 'pin (check-expr operand nil wanted))))

(defcheck (:cast operand syn)
  (let* ((target (resolve-type syn))
         (source (check-expr operand nil (literal-cast-hint operand target))))
    ;; `300 as char`: of a literal that is too big to be the u8 it has to be,
    ;; rustc says that, and not that it is out of range
    (when (and (eq (car operand) :lit-int) (eq (prune target) :char))
      (setf (info operand :cast-to-char) t))
    ;; `&raw mut x` is a pointer to what `x` is, and that is known at once
    (when (and (eq (car operand) :ref) (fourth operand) (ref-type-p (prune source)))
      (unify (third (prune source)) (third target)))
    ;; `field as fn(_) -> _`: what is left open is what the function says, and
    ;; that is known at once too
    (when (and (fn-pointer-type-p source) (fn-pointer-type-p target) (could-unify source target))
      (unify source target))
    (defer
      (let ((s (prune source)) (dst (prune target)))
        ;; What kind of cast it is, is said here once and for all: the
        ;; generator goes by that, and never by the two types again.
        (setf (info node :cast-how)
              (cond ((equal (resolve s) (resolve dst)) :same)
                    ;; a number, or what has a number, made into another
                    ((or (and (or (int-type-p s) (float-type-p s)) (or (int-type-p dst) (float-type-p dst)))
                         (and (member s '(:char :bool)) (int-type-p dst))
                         (and (eq s :u8) (eq dst :char))
                         (and (adt-of s) (eq (adt-kind (adt-of s)) :enum) (int-type-p dst)
                              (every #'variant-keyword (adt-variants (adt-of s)))))
                     :conversion)
                    ;; a pointer to anything as one to anything else that has a size
                    ((and (ptr-type-p s) (ptr-type-p dst)
                          (or (unify (third s) (third dst))
                              (not (unsized-type-p (third dst)))
                              ;; (or to what goes with a length where a length goes
                              ;; with it, `*mut Name as *mut str` of a `Name(str)`)
                              (let ((tail (unsized-end (third s))))
                                (and tail (eq (text-or-slice-p tail) (text-or-slice-p (third dst)))))))
                     :pointer)
                    ;; `&row as *const T`, of an array of T: to the first of them
                    ((and (ref-type-p s) (ptr-type-p dst) (eq (type-head (prune (third s))) :array)
                          (or (second s) (not (second dst)))
                          (equal (resolve (second (prune (third s)))) (resolve (third dst))))
                     :first-item)
                    ((and (ptr-type-p s) (int-type-p dst) (not (unsized-type-p (third s)))) :address)
                    ;; a function, which is some place too
                    ((and (fn-pointer-type-p s) (ptr-type-p dst)
                          (not (unsized-type-p (third dst))))
                     :function)
                    ((and (fn-pointer-type-p s) (int-type-p dst))
                     :function-address)
                    ((and (ptr-type-p dst) (int-type-p s) (not (unsized-type-p (third dst))))
                     :from-address)
                    ;; `vec![] as Vec<&str>`: what nothing else gave a type to is of the
                    ;; type it is cast to. So is a closure cast to the `dyn Fn(..)` that
                    ;; it is, in a box or behind a reference: the value is the same
                    ;; value, though the two types are not written the same.
                    ((and (could-unify s dst) (unify s dst)) :same)
                    ;; `&[] as &[u8]`, `Box::new(x) as Box<dyn Trait>`: what the value would
                    ;; become of itself, were the other type asked for by name where it is.
                    ;; (Once the numbers are of the types they are left with, as here: so
                    ;; `&[1, 2] as &[u8]` is a row of i32, and is not cast.)
                    ((and (let ((dst (unpinned dst)))
                            (or (member (type-head dst) '(:ref :ptr :box)) (counted-pointer-p dst)))
                          (handler-case (progn (coerce-to operand s dst) t)
                            (rust-compile-error () nil)))
                     :coercion)
                    ((and (ptr-type-p dst) (or (ref-type-p s) (ptr-type-p s) (atom s)))
                     (error (loc-error (expr-start operand)
                                       (format nil "casting `~A` as `~A` is invalid"
                                               (type-string s) (type-string dst))
                                       :code "E0606")))
                    ;; (an enum with fields among them: it has a number, and is none)
                    ((or (adt-of s) (adt-of dst))
                     (error (loc-error (expr-start operand)
                                       (format nil "non-primitive cast: `~A` as `~A`"
                                               (type-string s) (type-string dst))
                                       :code "E0605")))
                    (t (rust-error node "cannot cast `~A` as `~A`" (type-string s) (type-string dst)))))))
    target))

(defvar *async-body* nil
  "Is what is being checked in the body of an `async` block, and in no closure
within that? Then it is :WHOLE where that is all of an `async fn`, or :BLOCK.")

(defun try-enclosure ()
  "What a `?` is written in, as rustc names it where the `?` will not do
there: a closure; a method, which is any function of an impl; a trait method,
which is one that a trait gives; or a function."
  (cond ((eq *async-body* :whole) "an async function")
        (*async-body* "an async block")
        ((plusp *closure-depth*) "a closure")
        ((or *default-self* *provided-by*) "a trait method")
        (*self-type* "a method")
        (t "a function")))

(defun say-try (where message label &rest notes)
  "Say what is wrong with a `?`, as rustc says it: E0277 at WHERE, which is a
place, or an expression that is pointed at where it begins. It is said with
whatever else is wrong, and the function is gone on with."
  (say-kept (loc-error (said-place where) message
                       :code "E0277" :label label :notes (mapcar #'list notes))))

(defun say-unconverted (where to from)
  "Say that the error of a `?`, a FROM, is not made into the TO that the
function returns: rustc's E0277 at the `?`, which WHERE is. Where one impl is
written for the two types and something that it asks is not met, that is
what is said: a `Box<dyn Error>` is made From any error, and from a Flint
that is none, because `Flint: Error` is not satisfied."
  (let ((trait (std-trait "From")))
    (multiple-value-bind (of leaf with) (unmet-leaf to trait (list from))
      (let ((*as-rustc-names* t)
            (asked (and (eq leaf trait) (equal (resolve of) (resolve to)))))
        (apply #'say-try where
               (if asked
                   (format nil "`?` couldn't convert the error to `~A`" (type-said to))
                   (format nil "`?` couldn't convert the error: `~A: ~A` is not satisfied"
                           (type-said of) (trait-said leaf with of)))
               (format nil "the trait `~A` is not implemented for `~A`"
                       (trait-said leaf with of) (type-said of))
               (format nil "the question mark operation (`?`) implicitly performs a conversion ~
                            on the error value using the `From` trait")
               (and (not asked)
                    (list (format nil "required for `~A` to implement `~A`"
                                  (type-said to) (trait-said trait (list from) to)))))))))

;;; Of a `Poll<Result<T, E>>`, `?` gives a `Poll<T>`: what has gone wrong is
;;; returned, and that it is not ready yet is not. Of a `Poll<Option<Result<T,
;;; E>>>`, which is what a stream of them gives, a `Poll<Option<T>>`. And what
;;; is returned may be one of those, where the `?` is of a Result.

(defun poll-of (ty)
  "The T of a `Poll<T>` of the library's, or NIL of any other type."
  (let ((ty (prune ty)) (definition (gethash "Poll" *builtin-types*)))
    (and definition (eq (type-head ty) :adt) (eq (second ty) (adt-sym definition))
         (prune (third ty)))))

(defun polled-result (ty)
  "Of TY, a Poll that has a Result in it: => (values that :POLL), and of one
that has it in an Option (values that :POLL-OPTION). NIL of any other type."
  (let ((inner (poll-of ty)))
    (case (type-head inner)
      (:result (values inner :poll))
      (:option (let ((result (prune (second inner))))
                 (and (eq (type-head result) :result) (values result :poll-option)))))))

(defun poll-type (ty)
  (list :adt (adt-sym (gethash "Poll" *builtin-types*)) ty))

(defcheck (:try operand)
  (multiple-value-bind (ty polled) (let ((ty (prune (check-expr operand))))
                                     (multiple-value-bind (result how) (polled-result ty)
                                       (if result (values result how) (values ty nil))))
    (multiple-value-bind (ret returned) (and *fn-ret* (polled-result *fn-ret*))
      (when returned (setf (info node :returned) (cons returned *fn-ret*)))
      (let ((given (let ((*fn-ret* (or ret *fn-ret*))) (check-try node operand ty))))
        ;; (`unknown(field)?;`, of a `fn unknown<X>(..) -> Result<X, E>`: what
        ;; nothing says of the value is that there is none)
        (when (open-type-p given) (push (cons (prune given) :never) *never-given*))
        (when polled
          (setf (info node :polled) polled)
          (setf given (poll-type (if (eq polled :poll-option) (list :option given) given))))
        given))))

(defun check-try (node operand ty)
  "Check the `?` NODE of OPERAND, whose type is TY, or has that in a Poll.
=> what it gives."
  (let* ((ret (and *fn-ret* (prune *fn-ret*)))
         (mark (node-loc node)))
    (unless ret (rust-error node "the `?` operator can only be used inside a function"))
    ;; What is returned where the `?` is: a Result, an Option, or neither. Of a
    ;; closure nothing may have said yet, and then it is what the `?` needs.
    (let ((returned (cond ((member (type-head ret) '(:result :option)) (type-head ret))
                          ((and (tv-p ret) (eq (tv-kind ret) :any)) nil)
                          (t :neither)))
          (enclosure (try-enclosure)))
      (flet ((returns-neither ()
               (say-try mark
                        (format nil "the `?` operator can only be used in ~A that returns `Result` ~
                                     or `Option` (or another type that implements `FromResidual`)"
                                enclosure)
                        (format nil "cannot use the `?` operator in ~A that returns `~A`"
                                enclosure (type-said ret)))))
        (case (type-head ty)
          (:result
           (ecase (or returned :result)
             (:result
              (let ((target (fresh)))
                (must-unify node ret (list :result (fresh) target))
                ;; The error is passed on as it is, or converted with `From`. Which
                ;; of the two may only show later: in `text.parse()?` nothing has
                ;; said yet what is being parsed, so what can go wrong is not known.
                ;; Nor is what it is to be, in a closure that goes on to return
                ;; an error of its own, `return Err(Stop::Early)`.
                (flet ((settle (finally)
                         (let ((from (prune (third ty))) (to (prune target)))
                           (cond ((and (or (tv-p from) (tv-p to)) (not finally)) nil)
                                 ((could-unify from to) (unify from to))
                                 (t
                                  (setf (info node :conversion)
                                        (list (conversion-of
                                               node from to
                                               (lambda (said) (say-unconverted mark to said))
                                               :from)
                                              (resolve to)))
                                  t)))))
                  (unless (settle nil)
                    (defer (settle t)))))
              (setf (info node :kind) :result))
             (:option
              (say-try mark
                       (format nil "the `?` operator can only be used on `Option`s, not `Result`s, ~
                                    in ~A that returns `Option`"
                               enclosure)
                       (format nil "use `.ok()?` if you want to discard the `Result<!, ~A>` error ~
                                    information"
                               (type-said (third ty)))))
             (:neither (returns-neither)))
           (second ty))
          (:option
           (ecase (or returned :option)
             (:option
              (must-unify node ret (list :option (fresh)))
              (setf (info node :kind) :option))
             (:result
              (say-try mark
                       (format nil "the `?` operator can only be used on `Result`s, not `Option`s, ~
                                    in ~A that returns `Result`"
                               enclosure)
                       (format nil "use `.ok_or(...)?` to provide an error compatible with `~A`"
                               (type-said ret))))
             (:neither (returns-neither)))
           (second ty))
          (t
           (cond ((and (tv-p ty) (eq (tv-kind ty) :any))
                  ;; nothing says what it is: after something that has been said of
                  ;; the body, that is no wonder
                  (unless *type-faults*
                    (rust-error node "type annotations needed: nothing says what this `?` is applied to"))
                  (unknown-after-fault))
                 (t
                  ;; (rustc points at the whole of it, and so at where it begins)
                  (say-try operand "the `?` operator can only be applied to values that implement `Try`"
                           (format nil "the `?` operator cannot be applied to type `~A`" (type-said ty))
                           (format nil "help: the nightly-only, unstable trait `Try` is not ~
                                        implemented for `~A`"
                                   (type-said ty)))
                  (when (eq returned :neither) (returns-neither))
                  (unknown-after-fault)))))))))

;;; ------------------------------------------------------------------
;;; Blocks and branches

(defcheck (:block stmts tail &optional unsafe)
  (if (eq unsafe :const)
      ;; (a constant knows nothing of the variables around it)
      (let ((*scope-around-constant* *scope*) (*scope* nil) (*macro-ribs* nil) (*repl-level* nil))
        (check-block-contents stmts tail expected))
      (with-scope (check-block-contents stmts tail expected))))

(defcheck (:if condition then else)
  (check-expr condition :bool)
  (cond (else (let ((meeting (make-meeting expected)))
                (meet meeting then)
                (meet meeting else)
                (met meeting node)))
        (t (check-expr then :unit) :unit)))

(defcheck (:if-let pat scrutinee then else)
  (let ((ty (check-expr scrutinee)))
    (cond (else (let ((meeting (make-meeting expected)))
                  (with-scope (check-pattern pat ty) (meet meeting then))
                  (meet meeting else)
                  (met meeting node)))
          (t (with-scope (check-pattern pat ty) (check-expr then :unit))
             :unit))))

;;; ------------------------------------------------------------------
;;; Whether patterns cover every case
;;;
;;; A `match` has to take every value of what it is given (E0004), and a
;;; pattern that binds where there is nowhere else to go -- in a `let` with
;;; no `else`, a parameter, a `for` -- has to match whatever it is given
;;; (E0005). Both ask one thing: of some rows of patterns, is there a value
;;; that no row matches? UNCOVERED answers it as rustc does, so that what is
;;; left out is named as rustc names it: which patterns, how many of them,
;;; and in what order.
;;;
;;; The rows are a matrix, with a column for each place that is still to be
;;; looked at. The values of the first column's type are told apart by their
;;; constructor: `true` and `false`; the variants of an enum; the one way
;;; there is to make a tuple, a struct or a reference; for a number or a
;;; character, the ranges that the patterns of the column cut its type into;
;;; for a slice, its lengths up to the longest that a pattern asks about, and
;;; all the lengths beyond. A string and a float have no end of values, and
;;; nothing but a pattern that takes anything covers them. Where the column
;;; has no pattern for some constructor, a value built with it is matched
;;; only by the rows that take anything there: so the question is asked of
;;; those rows and the columns that are left, and whatever they leave out is
;;; left out with each such constructor in front. Where the column has them
;;; all, each is gone into: the rows that match it, with the patterns of its
;;; fields for new columns. With no column left, a row that is left has
;;; matched: unless every such row has an `if`, which may say no.
;;;
;;; A pattern is taken apart first (LOWER-PATTERN) into a SHAPE, a list
;;; (constructor . shapes of its fields), the constructor being one of
;;;   :WILD               anything: `_`, a variable
;;;   :OR                 the fields are alternatives
;;;   :SINGLE             a tuple, a struct
;;;   :REF                a reference or a Box: the field is what it refers to
;;;   (:VARIANT i)        the variant numbered I of an enum
;;;   (:BOOL b)
;;;   (:RANGE low high)   of numbers, or of the codes of characters; both ends are in it
;;;   (:FIXED n)          a slice of N elements
;;;   (:VAR p s)          a slice of at least P + S: its first P and its last S
;;;   :OPAQUE             a string, a float: equal to nothing that is known
;;; A value that is left out is a WITNESS, (constructor type . witnesses of
;;; its fields), which WITNESS-STRING writes as rustc writes a pattern.
;;;
;;; The rule that matters most: a program that rustc compiles is not refused.
;;; Where a pattern is one that this does not understand, or a constant in it
;;; has a value that cannot be worked out here, it is taken to match anything
;;; when the question is whether to refuse (*PATTERN-UNSURE*), and nothing
;;; when the question is whether the code generator may count on the match
;;; covering every case. A type whose constructors are not known has none
;;; that can be named, and only a pattern that takes anything covers it.

(defvar *pattern-unsure* nil
  "Set true when a pattern is taken apart that is not understood: it has been
taken for one that matches anything.")

(defparameter *pattern-work* 400000
  "How many rows may be gone over to answer one question about patterns. A
question that takes more is not answered: nothing is refused, and nothing is
counted on.")

(defvar *pattern-work-left* 0)

(defvar *empty-types* nil
  "While a question about patterns is answered: type => whether it has no values.")

(defun unsure-shape ()
  (setf *pattern-unsure* t)
  (list :wild))

(defun ctor-kind (ctor) (if (consp ctor) (car ctor) ctor))

;;; What a type's values are made with

(defun empty-type-p (ty &optional (depth 0))
  "Has the type TY no values at all? `!`, an enum with no variants, and what
cannot be made without one of those. An arm for what cannot be may be left
out: but not where it is behind a reference, which rustc takes to be a
reference to anything (see UNCOVERED-ROWS)."
  (let ((ty (resolve ty)))
    (flet ((any-empty (types)
             (cl:some (lambda (part) (empty-type-p part (1+ depth))) types)))
      (cond ((eq ty :never) t)
            ((or (atom ty) (> depth 12)) nil)
            (t (multiple-value-bind (known found) (and *empty-types* (gethash ty *empty-types*))
                 (if found
                     known
                     (let ((empty (case (car ty)
                                    (:tuple (any-empty (cdr ty)))
                                    (:array (and (integerp (third ty)) (plusp (third ty))
                                                 (empty-type-p (second ty) (1+ depth))))
                                    (:result (every (lambda (part) (empty-type-p part (1+ depth)))
                                                    (cdr ty)))
                                    (:adt
                                     (let ((adt (adt-of ty)))
                                       (and adt
                                            (if (eq (adt-kind adt) :enum)
                                                (every (lambda (variant)
                                                         (any-empty (mapcar #'field-type
                                                                            (variant-fields variant))))
                                                       (adt-variants adt))
                                                (any-empty (mapcar #'field-type (adt-fields adt))))))))))
                       (when *empty-types* (setf (gethash ty *empty-types*) empty))
                       empty))))))))

(defparameter *library-shapes*
  '((:string . "String { .. }") (:path-buf . "PathBuf { .. }") (:os-string . "OsString { .. }")
    (:c-string . "CString { .. }")
    (:duration . "Duration { .. }") (:instant . "Instant(_)") (:system-time . "SystemTime(_)")
    (:io-error . "std::io::Error { .. }") (:file . "File { .. }")
    (:parse-int-error . "ParseIntError { .. }") (:parse-float-error . "ParseFloatError { .. }")
    (:fmt-error . "std::fmt::Error") (:utf8-error . "Utf8Error { .. }")
    (:from-utf8-error . "FromUtf8Error { .. }") (:command . "Command { .. }")
    (:waker . "Waker { .. }") (:context . "Context { .. }")
    (:stdin . "Stdin { .. }") (:thread . "Thread { .. }")
    (:vec . "Vec { .. }")
    (hash-map . "HashMap { .. }") (hash-set . "HashSet { .. }")
    (btree-map . "BTreeMap { .. }") (btree-set . "BTreeSet { .. }")
    (vec-deque . "VecDeque { .. }") (binary-heap . "BinaryHeap { .. }")
    (linked-list . "LinkedList { .. }")
    (rc . "Rc { .. }") (arc . "Arc { .. }") (weak . "std::rc::Weak { .. }")
    (ref-cell . "RefCell { .. }") (cell . "Cell { .. }") (cell-ref . "Ref { .. }")
    (mutex . "std::sync::Mutex { .. }") (mutex-guard . "std::sync::MutexGuard { .. }")
    (rw-lock . "std::sync::RwLock { .. }") (once-lock . "OnceLock { .. }")
    (sender . "std::sync::mpsc::Sender { .. }") (receiver . "std::sync::mpsc::Receiver { .. }")
    (join-handle . "JoinHandle(_)") (buf-reader . "BufReader { .. }"))
  "The types of the standard library that are structs there, and what rustc
writes for a value of one that no pattern takes, where it names it: each was
asked of rustc 1.100. A type of the library that is not here is named `_`.")

(defun library-shape (ty)
  "What rustc writes for any value at all of the library's type TY, if that is known."
  (cdr (assoc (cond ((keywordp ty) (if (assoc ty *atomic-types*) :atomic ty))
                    ((eq (type-head ty) :vec) :vec)
                    ((eq (type-head ty) :std) (second ty)))
              (if (and (keywordp ty) (assoc ty *atomic-types*))
                  '((:atomic . "Atomic { .. }"))
                  *library-shapes*))))

(defun open-ended-enum-p (ty)
  "Is TY an enum of the standard library that may yet be given more variants?
A match on one needs an arm that takes anything."
  (let ((adt (and (eq (type-head ty) :adt) (adt-of ty))))
    (and adt
         (or (eq adt (gethash "ErrorKind" *builtin-types*))
             (eq adt (gethash "atomic::Ordering" *builtin-types*))))))

(defun variant-count (ty)
  (case (type-head ty)
    ((:option :result) 2)
    (:adt (length (adt-variants (adt-of ty))))
    (t 0)))

(defun variant-field-types (ty index)
  "The types of the fields of the variant numbered INDEX of the enum type TY.
`None` is before `Some`, and `Ok` before `Err`, as they are declared."
  (case (type-head ty)
    (:option (if (= index 1) (list (second ty)) '()))
    (:result (list (if (= index 0) (second ty) (third ty))))
    (t (mapcar #'field-type (variant-fields (nth index (adt-variants (adt-of ty))))))))

(defun column-kind (ty heads)
  "How the values of the type TY are told apart. HEADS: the constructors of
the patterns that are matched against one."
  (let ((head (type-head ty)))
    (cond ((eq ty :bool) :bool)
          ((or (eq ty :char) (int-type-p ty)) :range)
          ((eq ty :never) :variants)
          ((or (eq ty :unit) (eq head :tuple)) :single)
          ((member head '(:ref :box)) :ref)
          ((member head '(:option :result)) :variants)
          ((eq head :adt)
           (let ((adt (adt-of ty)))
             (cond ((null adt) :opaque)
                   ((eq (adt-kind adt) :enum) :variants)
                   (t :single))))
          ((member head '(:slice :array)) :slice)
          ;; (a Vec is taken apart as a slice is, where that is let through)
          ((and (eq head :vec) (find-if (lambda (ctor) (member (ctor-kind ctor) '(:fixed :var))) heads))
           :slice)
          ((library-shape ty) :single)
          (t :opaque))))

(defun ctor-field-types (ctor ty)
  "The types of the fields of a value of the type TY that is made with CTOR."
  (case (ctor-kind ctor)
    (:single (case (type-head ty)
               (:tuple (cdr ty))
               (:adt (mapcar #'field-type (adt-fields (adt-of ty))))
               (t '())))
    (:ref (list (if (eq (type-head ty) :ref) (third ty) (second ty))))
    (:variant (variant-field-types ty (second ctor)))
    (:fixed (make-list (second ctor) :initial-element (second ty)))
    (:var (make-list (+ (second ctor) (third ctor)) :initial-element (second ty)))
    (t '())))

(defun type-ranges (ty)
  "The values of the type TY of numbers or of characters, as ranges (low .
high). No pattern may count on where `usize` and `isize` end: so rustc takes
each to go on for ever, and here each has one more value at an end that is
endless, which no pattern can name."
  (cond ((eq ty :char) '((0 . #xD7FF) (#xE000 . #x10FFFF)))
        ((eq ty :usize) (list (cons 0 (1+ (int-max ty)))))
        ((eq ty :isize) (list (cons (1- (int-min ty)) (1+ (int-max ty)))))
        (t (list (cons (int-min ty) (int-max ty))))))

(defun split-ranges (ty heads)
  "=> (values present missing): the ranges that the patterns HEADS cut the
type TY into, from the lowest up; those that some pattern takes, and those
that none does."
  (let ((present '()) (missing '()))
    (loop for (low . high) in (type-ranges ty)
          do (let ((seen '()) (cuts (list low (1+ high))))
               (dolist (ctor heads)
                 (when (eq (ctor-kind ctor) :range)
                   (let ((from (max low (second ctor))) (to (min high (third ctor))))
                     (when (<= from to)
                       (push (cons from to) seen)
                       (push from cuts)
                       (push (1+ to) cuts)))))
               (setf seen (sort seen #'< :key #'car)
                     cuts (sort cuts #'<))
               (let ((reach (1- low)))
                 (loop for (from next) on cuts
                       while next
                       do (when (< from next)
                            (loop while (and seen (<= (car (first seen)) from))
                                  do (setf reach (max reach (cdr (pop seen)))))
                            (let ((ctor (list :range from (1- next))))
                              (if (>= reach from)
                                  (push ctor present)
                                  (push ctor missing))))))))
    (values (nreverse present) (nreverse missing))))

(defun split-slices (ty heads)
  "=> (values present missing empty), for a slice or an array: its lengths up
to the longest that a pattern of HEADS asks about, each a constructor, and
one for all the lengths beyond, with as many of the first elements and of the
last as any pattern looks at. An array has the one length. EMPTY: those that
no pattern has and that nothing can be, its elements being of a type that
has no values."
  (let* ((length (and (eq (type-head ty) :array) (integerp (third ty)) (third ty)))
         (no-elements (empty-type-p (second ty)))
         ;; (BEYOND is 1 at the least: of what cannot be, only the slice of none can be)
         (prefix 0) (suffix 0) (beyond 1) (shortest nil) (exact '())
         (present '()) (missing '()) (empty '()))
    (dolist (ctor heads)
      (case (ctor-kind ctor)
        (:fixed (setf beyond (max beyond (1+ (second ctor))))
         (pushnew (second ctor) exact))
        (:var (let ((least (+ (second ctor) (third ctor))))
                (setf prefix (max prefix (second ctor))
                      suffix (max suffix (third ctor))
                      shortest (if shortest (min shortest least) least))))))
    (when (>= beyond (+ prefix suffix))
      (setf prefix (- beyond suffix)))
    (flet ((sort-out (ctor arity)
             (cond ((or (and shortest (<= shortest arity)) (member arity exact))
                    (push ctor present))
                   ;; (there is no slice of so many of what cannot be)
                   ((and no-elements (plusp arity)) (push ctor empty))
                   (t (push ctor missing)))))
      (cond ((null length)
             (dotimes (n (+ prefix suffix))
               (sort-out (list :fixed n) n))
             (sort-out (list :var prefix suffix) (+ prefix suffix)))
            ((or (zerop length) (>= (+ prefix suffix) length))
             (sort-out (list :fixed length) length))
            (t (sort-out (list :var prefix suffix) (+ prefix suffix)))))
    (values (nreverse present) (nreverse missing) (nreverse empty))))

(defun split-column (ty heads)
  "=> (values present missing empty): the constructors of the type TY that
the patterns HEADS of a column have between them; those that none has and a
value may be made with; and those that none has and no value can be made
with -- each in the order rustc has them in. :ANY among the missing or the
empty: there are constructors that cannot be named."
  (ecase (column-kind ty heads)
    (:bool (let ((present '()) (missing '()))
             (dolist (ctor '((:bool t) (:bool nil)))
               (if (member ctor heads :test #'equal) (push ctor present) (push ctor missing)))
             (values (nreverse present) (nreverse missing) '())))
    (:range (multiple-value-bind (present missing) (split-ranges ty heads)
              (values present missing '())))
    (:single (cond ((member :single heads) (values '(:single) '() '()))
                   ((empty-type-p ty) (values '() '() '(:single)))
                   (t (values '() '(:single) '()))))
    (:ref (if (member :ref heads) (values '(:ref) '() '()) (values '() '(:ref) '())))
    (:variants (let ((present '()) (missing '()) (empty '()))
                 (dotimes (i (variant-count ty))
                   (let ((ctor (list :variant i)))
                     (cond ((member ctor heads :test #'equal) (push ctor present))
                           ;; (a variant that nothing can be)
                           ((cl:some #'empty-type-p (variant-field-types ty i)) (push ctor empty))
                           (t (push ctor missing)))))
                 (cond ((open-ended-enum-p ty) (push :any missing))
                       ;; (of a type with no variants there is nothing to name)
                       ((zerop (variant-count ty)) (push :any empty)))
                 (values (nreverse present) (nreverse missing) (nreverse empty))))
    (:slice (split-slices ty heads))
    (:opaque (values '() '(:any) '()))))

;;; The rows of a matrix: (guarded . shapes), a shape for each column.

(defun expand-alternatives (rows)
  "ROWS, with a row for each alternative of a `|` at the head of one."
  (if (find :or rows :key #'caadr)
      (loop for row in rows
            append (destructuring-bind (guarded head . others) row
                     (if (eq (car head) :or)
                         (expand-alternatives (loop for alt in (cdr head)
                                                    collect (list* guarded alt others)))
                         (list row))))
      rows))

(defun head-fields (head ctor arity)
  "The patterns that HEAD, at the head of a row, has for the ARITY fields of
a value made with CTOR: :NO if HEAD does not match such a value."
  (let ((mine (car head)))
    (flet ((wilds (n) (loop repeat n collect (list :wild))))
      (case (ctor-kind mine)
        (:wild (wilds arity))
        (:range (if (and (eq (ctor-kind ctor) :range)
                         (<= (second mine) (second ctor))
                         (<= (third ctor) (third mine)))
                    '()
                    :no))
        (:fixed (if (and (member (ctor-kind ctor) '(:fixed :var)) (= (second mine) arity))
                    (cdr head)
                    :no))
        (:var (let ((first (second mine)) (last (third mine)))
                (if (and (member (ctor-kind ctor) '(:fixed :var)) (<= (+ first last) arity))
                    ;; those in between may be anything
                    (append (subseq (cdr head) 0 first)
                            (wilds (- arity first last))
                            (nthcdr first (cdr head)))
                    :no)))
        (:opaque :no)
        (t (if (and (equal mine ctor) (= (length (cdr head)) arity))
               (cdr head)
               :no))))))

(defun specialized-rows (rows ctor arity)
  "The rows of ROWS that match a value whose first column is made with CTOR,
with the patterns of its ARITY fields for columns in the place of the first."
  (loop for (guarded head . others) in rows
        for fields = (head-fields head ctor arity)
        unless (eq fields :no)
          collect (list* guarded (append fields others))))

(defun uncovered-rows (rows types sound top)
  "The values that no row of ROWS matches, where TYPES are the types of the
columns: a list, each a list of witnesses, one for each column. SOUND: for
each column, whether what is there must be a value of its type; what is
behind a reference need not be, as rustc has it, and there an arm is owed
even for what cannot be: a variant that holds a value of a type that has
none. TOP: the first column is what the question was asked about, and not a
part of it."
  (when (minusp (decf *pattern-work-left* (1+ (length rows))))
    (throw 'pattern-work :too-much))
  (if (null types)
      ;; a row that is left matches: unless its `if` says no
      (if (find nil rows :key #'car) '() (list '()))
      (let* ((rows (expand-alternatives rows))
             (ty (resolve (first types)))
             (heads (loop for (nil head) in rows
                          unless (member (car head) '(:wild :opaque))
                            collect (car head))))
        (multiple-value-bind (present missing empty) (split-column ty heads)
          (unless (first sound)
            (setf missing (append missing empty)))
          (cond (missing
                 ;; a value made with one of those is matched only by the rows
                 ;; that take anything here
                 (let ((left (uncovered-rows (loop for (guarded head . others) in rows
                                                   when (eq (car head) :wild)
                                                     collect (cons guarded others))
                                             (rest types) (rest sound) nil)))
                   (when left
                     (loop for ctor in (if (or (member :any missing)
                                               ;; (none of them has a pattern: that is `_`,
                                               ;; but of what the question was asked about)
                                               (and (null present) (not top)))
                                           '(:any)
                                           missing)
                           append (let ((witness (if (eq ctor :any)
                                                     (list :wild ty)
                                                     (list* ctor ty
                                                            (loop for part in (ctor-field-types ctor ty)
                                                                  collect (list :wild part))))))
                                    (loop for others in left
                                          collect (cons witness others)))))))
                (t
                 (loop for ctor in present
                       append (let* ((parts (ctor-field-types ctor ty))
                                     (arity (length parts))
                                     (within (and (first sound)
                                                  (not (and (eq ctor :ref) (eq (type-head ty) :ref))))))
                                (loop for found in (uncovered-rows (specialized-rows rows ctor arity)
                                                                   (append parts (rest types))
                                                                   (append (make-list arity :initial-element within)
                                                                           (rest sound))
                                                                   nil)
                                      collect (cons (list* ctor ty (subseq found 0 arity))
                                                    (nthcdr arity found)))))))))))

(defun uncovered (rows ty)
  "The values of the type TY that none of ROWS matches, each row (guarded .
shape): a list of witnesses, in the order rustc names them in. :TOO-MUCH if
that is more work than is allowed. (What is matched is taken to be a value:
rustc does not take it so where it is written `*r`, or is a field of that.)"
  (let ((*pattern-work-left* *pattern-work*)
        (*empty-types* (or *empty-types* (make-hash-table :test 'equal))))
    (catch 'pattern-work
      (mapcar #'first
              (uncovered-rows (loop for (guarded . shape) in rows collect (list guarded shape))
                              (list ty) (list t) t)))))

;;; A pattern, taken apart

(defun pattern-number (expr)
  "The number that EXPR stands for, a literal or the path of a constant
where a pattern has a number or a character: an integer, a character's code.
NIL if that cannot be told here."
  (case (car expr)
    ;; (:WRAPPED: what a literal that does not fit its type comes to, where
    ;; the program allows one)
    (:lit-int (or (info expr :wrapped) (second expr)))
    (:lit-char (and (characterp (second expr)) (char-code (second expr))))
    (:unary (and (eq (second expr) :neg)
                 (member (car (third expr)) '(:lit-int :path :qpath))
                 (or (info expr :wrapped)
                     (let ((n (pattern-number (third expr)))) (and n (- n))))))
    ((:path :qpath)
     (case (info expr :kind)
       (:literal (let ((value (info expr :value)))
                   (cond ((integerp value) value)
                         ((characterp value) (char-code value)))))
       (:global (let ((shape (constant-shape (info expr :gvar))))
                  (and shape
                       (eq (ctor-kind (car shape)) :range)
                       (= (second (car shape)) (third (car shape)))
                       (second (car shape)))))))))

(defun number-shape (n ty)
  "The pattern that matches the number N alone, of the type TY of numbers or characters."
  (if (and n
           (if (eq ty :char)
               (<= 0 n #x10FFFF)
               (and (int-type-p ty) (<= (int-min ty) n (int-max ty)))))
      (list (list :range n n))
      (unsure-shape)))

(defun literal-shape (lit ty)
  (case (car lit)
    (:lit-bool (if (eq ty :bool) (list (list :bool (and (second lit) t))) (unsure-shape)))
    ((:lit-int :lit-char :unary)
     (cond ((or (int-type-p ty) (eq ty :char)) (number-shape (pattern-number lit) ty))
           ((float-type-p ty) (list :opaque))
           (t (unsure-shape))))
    (:lit-float (if (float-type-p ty) (list :opaque) (unsure-shape)))
    (:lit-str (if (eq ty :str) (list :opaque) (unsure-shape)))
    (t (unsure-shape))))

(defun range-shape (pat ty)
  "The pattern PAT, `low..=high`, `low..high`, `low..` or `..=high`, of numbers or characters."
  (destructuring-bind (lo hi inclusive) (cdr pat)
    (cond ((float-type-p ty) (list :opaque))
          ((not (or (int-type-p ty) (eq ty :char))) (unsure-shape))
          (t
           (let* ((ranges (type-ranges ty))
                  (low (if lo (pattern-number lo) (car (first ranges))))
                  (high (if hi (pattern-number hi) (cdr (car (last ranges))))))
             (when (and high hi (not inclusive)) (decf high))
             (if (and low high (<= low high))
                 (list (list :range low high))
                 (unsure-shape)))))))

(defun fields-shape (ctor types given)
  "A pattern for a value made with CTOR, whose fields have the types TYPES:
GIVEN is (index . pattern) for the fields that a pattern is written for."
  (cons ctor
        (loop for type in types
              for i from 0
              collect (let ((pat (cdr (assoc i given))))
                        (if pat (lower-pattern pat type) (list :wild))))))

(defun lower-pattern (pat ty)
  "The pattern PAT, matched against a value of the type TY, as a shape."
  (let ((ty (resolve ty)))
    (case (car pat)
      ((:p-wild :p-rest) (list :wild))
      (:p-bind (cond ((info pat :as-path) (lower-pattern (info pat :as-path) ty))
                     ((fifth pat) (lower-pattern (fifth pat) ty))
                     (t (list :wild))))
      (:p-or (cons :or (loop for alt in (second pat) collect (lower-pattern alt ty))))
      (:p-ref (if (ref-type-p ty)
                  (list :ref (lower-pattern (third pat) (third ty)))
                  (unsure-shape)))
      (t
       (cond ((and (eq (car pat) :p-path) (eq (info pat :kind) :const))
              (lower-constant pat ty))
             ;; a pattern that takes a value apart looks through the pointers to it
             ((ref-type-p ty) (list :ref (lower-pattern pat (third ty))))
             ((eq (type-head ty) :box) (list :ref (lower-pattern pat (second ty))))
             (t (lower-constructor pat ty)))))))

(defun lower-constructor (pat ty)
  "LOWER-PATTERN, for a pattern that says how the value is made, and a type
TY that is no reference."
  (flet ((indexed (pats)
           (loop for sub in pats
                 for i in (info pat :indices)
                 when i collect (cons i sub)))
         (variant-shape (index given)
           (if (< -1 index (variant-count ty))
               (fields-shape (list :variant index) (variant-field-types ty index) given)
               (unsure-shape)))
         (own-variant ()
           ;; the variant of TY that the pattern names
           (let ((variant (info pat :variant)) (adt (and (eq (type-head ty) :adt) (adt-of ty))))
             (and variant adt (eq (adt-kind adt) :enum)
                  (< (variant-index variant) (length (adt-variants adt)))
                  (string= (variant-name (nth (variant-index variant) (adt-variants adt)))
                           (variant-name variant))
                  (variant-index variant))))
         (struct-p ()
           (let ((adt (and (eq (type-head ty) :adt) (adt-of ty))))
             (and adt (eq (adt-kind adt) :struct)))))
    (case (car pat)
      (:p-lit (literal-shape (second pat) ty))
      (:p-range (range-shape pat ty))
      (:p-tuple
       (cond ((eq ty :unit) (list :single))
             ((eq (type-head ty) :tuple) (fields-shape :single (cdr ty) (indexed (second pat))))
             (t (unsure-shape))))
      (:p-slice
       (if (member (type-head ty) '(:slice :array :vec))
           (let* ((pats (second pat))
                  (rest (info pat :rest))
                  (elements (loop for sub in pats
                                  for i from 0
                                  unless (eql i rest)
                                    collect (lower-pattern sub (second ty))))
                  (length (and (eq (type-head ty) :array) (integerp (third ty)) (third ty))))
             (cond ((null rest) (cons (list :fixed (length elements)) elements))
                   ;; (in an array of so many, a `..` that stands for none is not there)
                   ((eql length (length elements)) (cons (list :fixed length) elements))
                   (t (cons (list :var rest (- (length elements) rest)) elements))))
           (unsure-shape)))
      (:p-path
       (case (info pat :kind)
         (:none (if (eq (type-head ty) :option) (list (list :variant 0)) (unsure-shape)))
         (:variant (let ((index (own-variant)))
                     (if index (variant-shape index '()) (unsure-shape))))
         (:unit-struct (if (struct-p) (fields-shape :single (ctor-field-types :single ty) '())
                           (unsure-shape)))
         (t (unsure-shape))))
      (:p-tuple-struct
       (let ((given (indexed (third pat))))
         (case (info pat :kind)
           (:some (if (eq (type-head ty) :option) (variant-shape 1 given) (unsure-shape)))
           (:ok (if (eq (type-head ty) :result) (variant-shape 0 given) (unsure-shape)))
           (:err (if (eq (type-head ty) :result) (variant-shape 1 given) (unsure-shape)))
           (:variant (let ((index (own-variant)))
                       (if index (variant-shape index given) (unsure-shape))))
           (:struct (if (struct-p)
                        (fields-shape :single (ctor-field-types :single ty) given)
                        (unsure-shape)))
           (t (unsure-shape)))))
      (:p-struct
       (let* ((index (and (eq (info pat :kind) :variant) (own-variant)))
              (fields (cond (index (variant-fields (nth index (adt-variants (adt-of ty)))))
                            ((and (eq (info pat :kind) :struct) (struct-p)) (adt-fields (adt-of ty)))))
              (given (loop for (name sub) in (third pat)
                           for at = (position name fields :key #'field-name :test #'string=)
                           when at collect (cons at sub))))
         (cond ((/= (length given) (length (third pat))) (unsure-shape))
               (index (variant-shape index given))
               ((eq (info pat :kind) :struct)
                (if (struct-p)
                    (fields-shape :single (ctor-field-types :single ty) given)
                    (unsure-shape)))
               (t (unsure-shape)))))
      (t (unsure-shape)))))

;;; A constant in a pattern stands for its value: what that is, is worked out
;;; from the expression that the constant is declared with, where it is
;;; declared. An expression that this does not follow is no value that is
;;; known: the pattern is then one that is not understood.

;;; (The macro is here, and not with the entry points below that use it,
;;; because CONSTANT-NAMED uses it too.)
(defmacro with-inference (&body body)
  `(let ((*tvs* nil) (*deferred* nil) (*before-defaults* nil) (*int-literals* nil) (*loops* nil)
         (*scope* nil) (*macro-ribs* nil) (*or-vars* nil) (*repl-level* nil) (*fn-ret* nil)
         (*fn-ret-at* nil) (*self-type* nil)
         (*untyped-lets* '())
         (*uses* nil) (*view-infos* nil) (*closure-depth* 0) (*never-given* '())
         (*pattern-checks* '()) (*pattern-faults* nil) (*type-faults* nil)
         (*faulted-before-defaults* nil) (*tried-conversions* '()))
     ,@body))

(defvar *constants-being-read* '()
  "The constants whose values are being worked out for a pattern, innermost first.")

(defun constant-unknown ()
  "What a constant is declared with is nothing that is followed here."
  (throw 'constant-unknown nil))

(defun constant-overflows (expr words type)
  "What the constant EXPR comes to is more than its TYPE holds. WORDS say
what was done: the operation, and what it was done with."
  (let ((name (type-string (or type :i32))))
    (error (loc-error
            (or (node-loc (if (eq (car expr) :binary) (third expr) expr)) (expr-start expr))
            (destructuring-bind (op x &optional y) words
              (let ((sign (cdr (assoc op '((:add . "+") (:sub . "-") (:mul . "*"))))))
                (cond (sign (format nil "attempt to compute `~D_~A ~A ~D_~A`, which would overflow"
                                    x name sign y name))
                      ((eq op :div) (if y
                                        "attempt to divide with overflow"
                                        (format nil "attempt to divide `~D_~A` by zero" x name)))
                      ((eq op :rem)
                       (format nil "attempt to calculate the remainder of `~D_~A` with a divisor of zero"
                               x name))
                      (t "attempt to negate with overflow"))))
            :code "E0080"))))

;;; The value of a constant may be wanted before the compiler has the constant,
;;; for how long an array is, as in `struct Header { bytes: [u8; Self::SIZE] }`.
;;; So it is looked for among the items as they are written, and worked out from
;;; there. What is found is what a body would find (CHECK-PATH-VALUE): what the
;;; program or the library gives the type itself, and then what a trait does.

(defun constant-worked-out (work expr item member self env)
  "What the function WORK makes of the value and the type of the constant MEMBER,
which EXPR names. It is written in ITEM, where `Self` is SELF and the names of
types mean what ENV says; or it is ITEM."
  (flet ((this-p (other) (and (eq (car other) member) (equal (cdr other) self))))
    (when (or (cl:some #'this-p *lengths-being-worked-out*)
              ;; (`<Held<Held<T>> as Deep>::N` in the N of a `Held<T>` has no end)
              (nthcdr 100 *lengths-being-worked-out*))
      (rust-error expr "cycle detected when evaluating the constant `~A`"
                  (shown-name (getf (cdr member) :name))))
    (let ((*lengths-being-worked-out* (acons member self *lengths-being-worked-out*)))
      (with-item-scope (item)
        (let* ((*self-type* self)
               (*type-env* env)
               (*trait-read* (and (eq (car item) :trait) (info item :trait)))
               (type (resolve (resolve-type (getf (cdr member) :type)))))
          (funcall work (getf (cdr member) :value) type))))))

(defun constant-member (item name)
  "The constant NAME that ITEM, an impl or a trait, has in it, as it is written."
  (find-if (lambda (member)
             (and (eq (car member) :const) (string= (getf (cdr member) :name) name)))
           (getf (cdr item) :items)))

(defun impl-read-for (impl owner)
  "Is the item IMPL an impl for the type OWNER? => (values self env args unmet):
the type that it is for and what the names of types mean in it, its parameters
being what OWNER says; what it gives its trait; and a bound that they do not meet."
  (unless (member impl *impls-being-read*)
    (let ((*impls-being-read* (cons impl *impls-being-read*))
          (*trait-read* nil))
      (with-item-scope (impl)
        (multiple-value-bind (env params bounds)
            (let ((*type-env* nil) (*self-type* nil)) (generic-scope impl))
          (let* ((bindings (fresh-bindings params env))
                 (made (info impl :impl))
                 (*self-type* nil)
                 (*type-env* env)
                 (self (subst-params (resolve-type (getf (cdr impl) :type)) bindings))
                 (trait-syn (getf (cdr impl) :trait)))
            (when (unify self owner)
              (values (resolve self)
                      (instance-env (append (and made (assoc-env (timpl-assoc made))) env) bindings)
                      (and trait-syn
                           (mapcar (lambda (arg) (subst-params arg bindings))
                                   (trait-arguments (trait-named trait-syn) trait-syn self)))
                      (and params (unmet-of (mapcar (lambda (bound) (subst-bound bound bindings)) bounds)))))))))))

(defun own-constant-being-declared (expr owner name)
  "As CONSTANT-BEING-DECLARED: the constant NAME that an impl of no trait gives
OWNER, from the first that is for that type."
  (dolist (impl *impls-with-constants*)
    (let ((member (and (null (getf (cdr impl) :trait)) (constant-member impl name))))
      (multiple-value-bind (self env) (and member (impl-read-for impl owner))
        (when self
          (return (lambda (work) (constant-worked-out work expr impl member self env))))))))

(defun trait-of-impl-item (impl)
  "The trait that the item IMPL is an impl of, if there is such a trait."
  (when (getf (cdr impl) :trait)
    (handler-case (with-item-scope (impl) (trait-named (getf (cdr impl) :trait)))
      (rust-compile-error (e) (if (no-trait-error-p e) nil (error e))))))

(defun trait-constant-being-declared (expr owner name &key among given)
  "As CONSTANT-BEING-DECLARED: the constant NAME that an impl of a trait gives
OWNER, or the trait does where the impl has none. AMONG: the traits that it may
be of, where that is known, and else it is one that is in scope. GIVEN: what the
trait is given, `Packed<u8>`, where the path says."
  (let ((found '()))                    ; (trait likely . function)
    (dolist (impl *impls-with-constants*)
      (let ((trait (trait-of-impl-item impl)))
        (when (and trait
                   (or (null among) (member trait among))
                   (constant-member (trait-item trait) name))
          (multiple-value-bind (self env args unmet) (impl-read-for impl owner)
            (when (and self (every #'could-unify given args))
              (let* ((own (constant-member impl name))
                     (item (if own impl (trait-item trait)))
                     (env (if own env (append (trait-env trait args) env)))
                     (member (or own (constant-member item name))))
                (push (list* trait (cond (unmet 2) ((getf (cdr impl) :generics) 1) (t 0))
                             (lambda (work) (constant-worked-out work expr item member self env)))
                      found)))))))
    ;; An impl for this type alone is ahead of one for many, and that of one for
    ;; many whose bounds are not met. (They may be met by an impl that is not in the
    ;; table yet: so if there is no other, it is this one.)
    (cddr (first (stable-sort (those-in-scope (reverse found) owner name expr :trait #'first)
                              #'< :key #'second)))))

(defun constant-of-the-library-p (segs owner)
  "Does the library give OWNER, which the path SEGS begins with, the constant
that it ends with?"
  (or (library-constant (path-for-builtins segs))
      (library-constant-of owner (car (last segs)))))

(defun constant-of-type-being-declared (expr segs)
  "As CONSTANT-BEING-DECLARED, of a path with more than one name."
  (let* ((name (car (last segs)))
         (segs (fold-value-path segs))
         (owner (and (cdr segs) (prune (path-owner-type segs (owner-arguments segs (fourth expr))))))
         ;; `Self::ROOM`, in what a trait says: its own, or that of one above it
         (among (and *trait-read* (equal (first segs) "Self")
                     (trait-closure (list (trait-sym *trait-read*))))))
    (cond ((or (null owner) (parameter-type-p owner)) nil)
          (among (trait-constant-being-declared expr owner name :among among))
          ((constant-of-the-library-p segs owner) nil)
          ((own-constant-being-declared expr owner name))
          (t (trait-constant-being-declared expr owner name)))))

(defun constant-being-declared (expr)
  "If the path EXPR names a constant of the program's that may be declared
further on, whose value is wanted before anything is known of it: a function
of what is to be done with the value and the type (see CONSTANT-WORKED-OUT)."
  (if (eq (car expr) :qpath)
      (destructuring-bind (type-syn trait-syn name &rest rest) (cdr expr)
        (declare (ignore rest))
        (let* ((owner (prune (resolve-type type-syn)))
               (trait (and trait-syn (trait-named trait-syn))))
          (cond ((parameter-type-p owner) nil)
                (trait (trait-constant-being-declared
                        expr owner name :among (list trait)
                        :given (written-trait-arguments trait trait-syn owner)))
                (t (let ((path (unbracketed type-syn nil name nil expr)))
                     (if path
                         (constant-of-type-being-declared path (second path))
                         (trait-constant-being-declared expr owner name)))))))
      (let* ((segs (second expr))
             (item (and (not (folded-p (first segs)))
                        (not (assoc (first segs) *type-env* :test #'string=))
                        (const-item-at segs))))
        (cond ((null item) (and (cdr segs) *impls-with-constants*
                                (constant-of-type-being-declared expr segs)))
              ;; (the library declares its own without a value)
              ((getf (cdr item) :value)
               (lambda (work) (constant-worked-out work expr item item nil nil)))))))

(defun constant-named (expr)
  "What the path EXPR names, where a constant is declared: found as the
checker of expressions finds it, and noted on a copy of EXPR. => (values
copy type). An error, if it names nothing."
  (let ((node (copy-list expr))
        (self *self-type*))
    (with-inference
      (setf *self-type* self)
      (let ((type (check-expr node)))
        (values node (resolve type))))))

(defun wrapped-integer (n type)
  "The integer N as the integer type TYPE holds it: the bits of it that fit."
  (let* ((bits (int-bits type))
         (cut (ldb (byte bits 0) n)))
    (if (and (int-signed-p type) (logbitp (1- bits) cut))
        (- cut (ash 1 bits))
        cut)))

(defun number-as-literal (n type)
  "What CONSTANT-NUMBER said of an expression, as an expression again."
  (case type
    (:bool (list :lit-bool (eql n 1)))
    (:char (list :lit-char (code-char n)))
    (t (if (minusp n)
           (list :unary :neg (list :lit-int (- n) type))
           (list :lit-int n type)))))

(defun the-librarys-form-p (form)
  "Does FORM, what an expression became in Lisp, name nothing but what the
library and Lisp have?"
  (cond ((consp form) (and (the-librarys-form-p (car form)) (the-librarys-form-p (cdr form))))
        ((or (not (symbolp form)) (null (symbol-package form))) t)
        (t (and (member (symbol-package form)
                        ;; (the compiler's own: what a template calls its variables)
                        (load-time-value (mapcar #'find-package
                                                 '("COMMON-LISP" "KEYWORD" "CLRUST.RUNTIME"
                                                   "CLRUST.COMPILER" "SB-EXT" "SB-KERNEL" "SB-INT"))))
                t))))

(defun constant-call (expr expected)
  "=> (values n type), as CONSTANT-NUMBER: what EXPR comes to, a call of a
function of the library's on numbers that are known, `2_u64.pow(63)`,
`size_of::<u32>()`. It is compiled as any call is, and run. A call of a
function of the program's is not known: there is no such function yet."
  (flet ((known (arg)
           (multiple-value-bind (n type) (constant-number arg nil) (number-as-literal n type))))
    (let* ((node (ecase (car expr)
                   (:call (list :call (copy-ast (second expr)) (mapcar #'known (third expr))))
                   (:method-call (destructuring-bind (recv name targs args) (cdr expr)
                                   (list :method-call (known recv) name targs
                                         (mapcar #'known args))))))
           (self *self-type*)
           (made (list nil))
           (value made)
           (type nil))
      (compiles-p
        (with-inference
          (setf *self-type* self)
          (setf type (check-expr node expected))
          (finish-inference)
          (setf type (resolve type))
          (let ((form (gen node)))
            (when (the-librarys-form-p form)
              (setf value (handler-case (call-with-lisp-compiler
                                         (lambda () (funcall (compile nil `(lambda () ,form)))))
                            (error () made)))))))
      (cond ((eq value made) (constant-unknown))
            ((and (integerp value) (int-type-p type)) (values value type))
            ((and (characterp value) (eq type :char)) (values (char-code value) type))
            ((eq type :bool) (values (if value 1 0) type))
            (t (constant-unknown))))))

(defun constant-length (expr)
  "How long the row or the text is that EXPR is, in the declaration of a
constant: `SAILS.len()`. NIL, if EXPR is nothing that says so."
  (case (car expr)
    (:array (length (second expr)))
    (:array-repeat (constant-number (third expr) :usize))
    (:lit-str (str-len (second expr)))
    (:lit-bytes (length (second expr)))
    (:ref (constant-length (third expr)))
    ((:path :qpath)
     (let ((declared (and (or (eq (car expr) :qpath)
                              (and (null (third expr))
                                   (not (lookup-var (first (second expr)) (node-hygiene expr)))))
                          (constant-being-declared expr))))
       (if declared
           (funcall declared (lambda (value type)
                               (if (and (eq (type-head type) :array) (integerp (third type)))
                                   (third type)
                                   (constant-length value))))
           (unless *declaring*
             (multiple-value-bind (node type) (constant-named expr)
               (declare (ignore node))
               (loop while (ref-type-p type) do (setf type (prune (third type))))
               (and (eq (type-head type) :array) (integerp (third type)) (third type)))))))))

(defun constant-number (expr expected)
  "=> (values n type): the integer that the expression EXPR comes to, in the
declaration of a constant, or the code of the character, or 1 and 0 for true
and false; and its type, if EXPR says or EXPECTED does, which is the type
that what is around EXPR wants of it. An expression that is not followed
here is not known (see CONSTANT-UNKNOWN): and so is one that overflows,
which rustc refuses."
  (flet ((checked (n type &optional words)
           ;; (an integer that nothing gives a type to is an i32)
           (let ((type (or type :i32)))
             (cond ((not (int-type-p type)) (constant-unknown))
                   ((<= (int-min type) n (int-max type)) n)
                   (words (constant-overflows expr words type))
                   (t (constant-unknown)))))
         (truth (true) (values (if true 1 0) :bool)))
    (case (car expr)
      (:lit-int (let ((type (or (third expr) expected)))
                  (if (or (null type) (int-type-p type))
                      (values (second expr) type)
                      (constant-unknown))))
      (:lit-char (if (characterp (second expr))
                     (values (char-code (second expr)) :char)
                     (constant-unknown)))
      (:lit-bool (values (if (second expr) 1 0) :bool))
      (:unary
       (multiple-value-bind (n type) (constant-number (third expr) expected)
         (case (second expr)
           (:neg (cond ((member type '(:char :bool)) (constant-unknown))
                       ;; (-128 is an i8, though 128 is not)
                       ((eq (car (third expr)) :lit-int) (values (- n) type))
                       (t (values (checked (- n) type (list "negate" n)) type))))
           (:not (cond ((eq type :bool) (values (- 1 n) type))
                       ((eq type :char) (constant-unknown))
                       (t (values (wrapped-integer (lognot n) (or type :i32)) type))))
           (t (constant-unknown)))))
      (:binary
       (destructuring-bind (op a b) (cdr expr)
         (when (member op '(:and :or))
           ;; (the second is not looked at where the first settles it)
           (multiple-value-bind (n type) (constant-number a :bool)
             (unless (eq type :bool) (constant-unknown))
             (return-from constant-number
               (if (eql n (if (eq op :and) 0 1)) (truth (eql n 1)) (constant-number b :bool)))))
         (when (member op '(:eq :ne :lt :gt :le :ge))
           (multiple-value-bind (x type-a) (constant-number a nil)
             (multiple-value-bind (y type-b) (constant-number b type-a)
               (unless (or (null type-a) (null type-b) (eq type-a type-b)) (constant-unknown))
               (return-from constant-number
                 (truth (ecase op (:eq (= x y)) (:ne (/= x y)) (:lt (< x y))
                          (:gt (> x y)) (:le (<= x y)) (:ge (>= x y))))))))
         (if (member op '(:shl :shr))
             ;; (what is shifted by may be of any type: what is shifted says the type)
             (multiple-value-bind (n type) (constant-number a expected)
               (let ((by (constant-number b nil))
                     (of (or type :i32)))
                 (unless (and (int-type-p of) (<= 0 by (1- (int-bits of))))
                   (constant-unknown))
                 (values (if (eq op :shl)
                             (wrapped-integer (ash n by) of)
                             (ash n (- by)))
                         type)))
             (multiple-value-bind (x type-a) (constant-number a expected)
               (multiple-value-bind (y type-b) (constant-number b (or type-a expected))
                 (let ((type (or type-a type-b)))
                   (when (or (eq type :char)
                             (and (eq type :bool) (not (member op '(:bit-and :bit-or :bit-xor))))
                             (and type-a type-b (not (eq type-a type-b))))
                     (constant-unknown))
                   (when (and (member op '(:div :rem)) (eql y 0))
                     (constant-overflows expr (list op x) type))
                   (let ((n (case op
                              (:add (+ x y))
                              (:sub (- x y))
                              (:mul (* x y))
                              (:div (truncate x y))
                              (:rem (rem x y))
                              (:bit-and (logand x y))
                              (:bit-or (logior x y))
                              (:bit-xor (logxor x y))
                              (t (constant-unknown)))))
                     (values (if (eq type :bool) n (checked n type (list op x y))) type))))))))
      (:cast
       (multiple-value-bind (n from) (constant-number (second expr) nil)
         (let ((to (resolve (resolve-type (third expr)))))
           (unless from (checked n :i32))
           (cond ((eq to :char) (if (eq from :u8) (values n :char) (constant-unknown)))
                 ((int-type-p to) (values (wrapped-integer n to) to))
                 (t (constant-unknown))))))
      (:block (if (and (null (second expr)) (third expr))
                  (constant-number (third expr) expected)
                  (constant-unknown)))
      (:if (destructuring-bind (test then else) (cdr expr)
             (unless else (constant-unknown))
             (constant-number (if (eql (constant-number test :bool) 1) then else) expected)))
      (:call (constant-call expr expected))
      (:method-call
       (let ((length (and (string= (third expr) "len") (null (fifth expr))
                          (constant-length (second expr)))))
         (if length (values length :usize) (constant-call expr expected))))
      ((:path :qpath)
       (let ((declared (and *declaring* *crate*
                            (or (eq (car expr) :qpath) (null (third expr)))
                            (constant-being-declared expr))))
         (when declared (return-from constant-number (funcall declared #'constant-number))))
       (multiple-value-bind (node type) (constant-named expr)
         (case (info node :kind)
           ;; `N + 1`, where N is a parameter
           (:const-parameter
            (rust-error expr "generic parameters may not be used in const operations"))
           (:literal (let ((value (info node :value)))
                       (cond ((eq type :bool) (truth value))
                             ((and (integerp value) (int-type-p type)) (values value type))
                             ((characterp value) (values (char-code value) :char))
                             (t (constant-unknown)))))
           (:global (let* ((gvar (info node :gvar))
                           (ctor (car (and (eq (gvar-kind gvar) :const) (constant-shape gvar)))))
                      (cond ((and (eq (ctor-kind ctor) :range) (= (second ctor) (third ctor)))
                             (values (second ctor) (resolve (gvar-type gvar))))
                            ((eq (ctor-kind ctor) :bool) (values (if (second ctor) 1 0) :bool))
                            (t (constant-unknown)))))
           (t (constant-unknown)))))
      (t (constant-unknown)))))

(defun constant-expr-shape (expr ty)
  "The pattern that matches the value of the expression EXPR alone, which a
constant of the type TY is declared with: as rustc takes such a constant
apart, where a pattern names it. Not known (see CONSTANT-UNKNOWN), if EXPR is
nothing that is followed here."
  (let ((ty (resolve ty)))
    (when (and (eq (car expr) :block) (null (second expr)) (third expr))
      (return-from constant-expr-shape (constant-expr-shape (third expr) ty)))
    (labels ((named (expr)
               ;; what a path names: (copy type), with the copy's notes to ask
               (and (member (car expr) '(:path :qpath))
                    (multiple-value-list (constant-named expr))))
             (kind (found) (and found (info (first found) :kind)))
             (another (found)
               ;; a constant, by the name of another of its type
               (let ((gvar (and (eq (kind found) :global) (info (first found) :gvar))))
                 (or (and gvar
                          (eq (gvar-kind gvar) :const)
                          (equal (resolve (gvar-type gvar)) ty)
                          (constant-shape gvar))
                     (constant-unknown))))
             (fields (ctor types exprs)
               (if (= (length types) (length exprs))
                   (cons ctor (mapcar #'constant-expr-shape exprs types))
                   (constant-unknown)))
             (named-fields (ctor declared types given)
               ;; a struct or a variant written with the names of its fields
               (cons ctor
                     (loop for field in declared
                           for type in types
                           collect (let ((value (find (field-name field) given
                                                      :key #'first :test #'string=)))
                                     (if value
                                         (constant-expr-shape (second value) type)
                                         (constant-unknown))))))
             (own-variant (variant type)
               ;; the number of VARIANT, if it is one of TY's: TYPE is the type it makes
               (and variant
                    (eq (type-head type) :adt)
                    (eq (second type) (second ty))
                    (< (variant-index variant) (variant-count ty))
                    (variant-index variant))))
      (cond
        ((eq ty :bool)
         (multiple-value-bind (n type) (constant-number expr ty)
           (if (eq type :bool) (list (list :bool (= n 1))) (constant-unknown))))
        ((or (int-type-p ty) (eq ty :char))
         (multiple-value-bind (n type) (constant-number expr ty)
           (if (and (eq type ty)
                    (if (eq ty :char)
                        (or (<= 0 n #xD7FF) (<= #xE000 n #x10FFFF))
                        (<= (int-min ty) n (int-max ty))))
               (list (list :range n n))
               (constant-unknown))))
        ;; a float and a string are equal to nothing that is known here
        ((or (float-type-p ty) (eq ty :str)) (list :opaque))
        ((ref-type-p ty)
         (cond ((eq (resolve (third ty)) :str) (list :ref (list :opaque)))
               ((eq (car expr) :ref) (list :ref (constant-expr-shape (third expr) (third ty))))
               (t (another (named expr)))))
        ((eq ty :unit)
         (if (and (eq (car expr) :tuple) (null (second expr))) (list :single) (constant-unknown)))
        ((eq (type-head ty) :tuple)
         (if (eq (car expr) :tuple)
             (fields :single (cdr ty) (second expr))
             (another (named expr))))
        ((member (type-head ty) '(:option :result))
         (if (eq (car expr) :call)
             (let* ((callee (named (second expr)))
                    (ctor (and (eq (kind callee) :ctor-fn) (info (first callee) :ctor))))
               (cond ((and (eq ctor :some) (eq (type-head ty) :option))
                      (fields (list :variant 1) (list (second ty)) (third expr)))
                     ((and (eq ctor :ok) (eq (type-head ty) :result))
                      (fields (list :variant 0) (list (second ty)) (third expr)))
                     ((and (eq ctor :err) (eq (type-head ty) :result))
                      (fields (list :variant 1) (list (third ty)) (third expr)))
                     (t (constant-unknown))))
             (let ((found (named expr)))
               (if (and (eq (kind found) :none) (eq (type-head ty) :option))
                   (list (list :variant 0))
                   (another found)))))
        ((eq (type-head ty) :adt)
         (let ((adt (adt-of ty)))
           (unless adt (constant-unknown))
           (case (car expr)
             (:call
              (let* ((callee (named (second expr)))
                     (made (and callee (third (second callee)))))
                (case (kind callee)
                  (:variant-fn
                   (let ((index (own-variant (info (first callee) :variant) made)))
                     (if index
                         (fields (list :variant index) (variant-field-types ty index) (third expr))
                         (constant-unknown))))
                  (:struct-fn
                   (if (and (eq (adt-kind adt) :struct) (eq (type-head made) :adt)
                            (eq (second made) (second ty)))
                       (fields :single (ctor-field-types :single ty) (third expr))
                       (constant-unknown)))
                  (t (constant-unknown)))))
             (:struct-lit
              (destructuring-bind (written given base &optional targs) (cdr expr)
                (declare (ignore targs))
                (when base (constant-unknown))
                (multiple-value-bind (owner variant type)
                    (resolve-adt-path (fold-value-path written :struct :type) expr)
                  (cond ((not (and owner (eq (type-head type) :adt) (eq (second type) (second ty))))
                         (constant-unknown))
                        (variant
                         (let ((index (own-variant variant type)))
                           (if index
                               (named-fields (list :variant index)
                                             (variant-fields (nth index (adt-variants adt)))
                                             (variant-field-types ty index) given)
                               (constant-unknown))))
                        ((eq (adt-kind adt) :struct)
                         (named-fields :single (adt-fields adt)
                                       (ctor-field-types :single ty) given))
                        (t (constant-unknown))))))
             (t
              (let ((found (named expr)))
                (case (kind found)
                  (:variant
                   (let ((index (own-variant (info (first found) :variant) (second found))))
                     (if (and index (null (variant-field-types ty index)))
                         (list (list :variant index))
                         (constant-unknown))))
                  (:unit-struct
                   (if (and (eq (adt-kind adt) :struct) (null (adt-fields adt))
                            (eq (type-head (second found)) :adt)
                            (eq (second (second found)) (second ty)))
                       (list :single)
                       (constant-unknown)))
                  (t (another found))))))))
        ((member (type-head ty) '(:array :slice))
         (if (and (eq (car expr) :array)
                  (or (eq (type-head ty) :slice) (eql (third ty) (length (second expr)))))
             (fields (list :fixed (length (second expr)))
                     (make-list (length (second expr)) :initial-element (second ty))
                     (second expr))
             (another (named expr))))
        (t (constant-unknown))))))

(defun constant-shape (gvar)
  "The pattern that matches the value of the constant GVAR alone, at its own
type: NIL if what that is cannot be worked out here."
  (let* ((value (gvar-value gvar))
         (type (resolve (gvar-type gvar)))
         ;; (the constants that a generic impl gives each of its types are
         ;; declared with the one expression)
         (known (and (consp value) (assoc type (info value :constant-shapes) :test #'equal))))
    (cond (known (and (consp (cdr known)) (cdr known)))
          ((or (null (gvar-home gvar))
               (not (consp value))
               (member gvar *constants-being-read*)
               (> (length *constants-being-read*) 24))
           nil)
          (t
           (let ((shape (let ((*constants-being-read* (cons gvar *constants-being-read*))
                              ;; (what is wrong where the constant is declared is said there)
                              (*move-errors* (list nil))
                              (*tainted* *tainted*))
                          (handler-case
                              (with-constant-home (gvar)
                                (catch 'constant-unknown
                                  (constant-expr-shape value type)))
                            (rust-compile-error () nil)))))
             ;; (one that was given up because another is being read is not known for good)
             (when (or shape (null *constants-being-read*))
               (push (cons type (or shape :unknown)) (info value :constant-shapes)))
             shape)))))

(defun lower-constant (pat ty)
  "The pattern PAT, which names a constant, matched against a value of the
type TY: or against what that refers to, where the constant is of that type."
  (let* ((gvar (info pat :gvar))
         (expr (info pat :const))
         (type (resolve (if gvar (gvar-type gvar) (ty-of expr))))
         (shape (cond (gvar (constant-shape gvar))
                      ((float-type-p type) (list :opaque))
                      ((or (int-type-p type) (eq type :char))
                       (let ((n (pattern-number expr)))
                         (and n (list (list :range n n))))))))
    (labels ((at (ty)
               (cond ((equal ty type) shape)
                     ((ref-type-p ty) (list :ref (at (resolve (third ty)))))
                     ((eq (type-head ty) :box) (list :ref (at (resolve (second ty)))))
                     (t (throw 'constant-unknown nil)))))
      (or (and shape (catch 'constant-unknown (at ty)))
          (unsure-shape)))))

;;; What is left out, as rustc writes it

(defparameter *library-type-paths*
  '(("Ordering" . "std::cmp::Ordering") ("atomic::Ordering" . "std::sync::atomic::Ordering")
    ("ErrorKind" . "ErrorKind") ("VarError" . "VarError")
    ("TryRecvError" . "std::sync::mpmc::TryRecvError")
    ("RecvTimeoutError" . "std::sync::mpmc::RecvTimeoutError")
    ("Range" . "std::ops::Range") ("RangeInclusive" . "std::ops::RangeInclusive")
    ("Reverse" . "Reverse") ("PhantomData" . "PhantomData")
    ("Entry" . "std::collections::btree_map::Entry")
    ("hash_map::Entry" . "std::collections::hash_map::Entry"))
  "The enums and structs of the standard library that a pattern can take
apart, and the path that rustc 1.100 writes each by where it names a pattern
that is left out: the name alone, if nothing else in the library has it.")

(defparameter *library-type-names*
  '("Option" "Result" "Ordering" "Error" "String" "Vec" "Box" "Duration" "Instant" "Path" "File"
    "Entry" "Iter" "IterMut" "IntoIter" "Range" "Bound" "Rc" "Arc" "Cell" "RefCell" "Ref" "RefMut"
    "Weak" "Mutex" "Layout" "Component" "Prefix" "Command" "Output" "Child" "Stdio" "Thread"
    "Builder" "Context" "Poll" "Pin" "Wrapping" "Hash" "Hasher" "Cow" "Chars" "Lines" "Split"
    "Bytes" "Formatter" "Arguments" "Alignment" "Location" "Metadata" "Permissions" "Empty" "Once"
    "Repeat" "Sink" "Take" "Chain" "Cursor" "Read" "Write" "Seek" "Map" "Filter" "Zip" "Rev" "Skip"
    "Peekable" "Sum" "Product" "Iterator" "Add" "Sub" "Mul" "Div" "Rem" "Neg" "Not" "Index" "Deref"
    "Drop" "Fn" "Shl" "Shr" "Clone" "Copy" "Send" "Sync" "Sized" "Default" "From" "Into" "Eq" "Ord"
    "Display" "Debug" "Any" "Left" "Right" "Center" "Some" "None" "Ok" "Err" "Less" "Equal"
    "Greater" "Borrowed" "Owned" "Included" "Excluded" "Unbounded" "Occupied" "Vacant" "Normal"
    "Zero" "Start" "End" "Current" "Break" "Continue" "Ready" "Pending" "Other" "Full"
    "Disconnected" "Timeout" "State" "Sender" "Receiver" "Drain" "Values" "Keys" "Global" "System"
    "Barrier" "Condvar" "Stdin" "Stdout" "Stderr" "Step" "Sign" "Shutdown" "Infallible" "Saturating"
    "Hasher" "Unique" "Level" "Frame" "Kind" "Type" "Char" "Number" "Utf8Error" "Version")
  "Names that the standard library has for a type, a trait, a module or a
variant of its own. rustc writes a type of the program's by its name alone
only where nothing else that it knows has the name, and by its path from the
crate otherwise: see TYPE-WRITTEN.")

(defun pattern-adt-definition (adt)
  "ADT as it is declared: of a `Pair<i32>`, the `Pair<T>` that it was made from."
  (let ((made-from (adt-instance-of adt)))
    (or (and made-from (find-adt (first made-from))) adt)))

(defun type-key (adt)
  "The name that the crate has the struct or enum ADT by, if it is the crate's."
  (and *crate*
       (loop for key being the hash-keys of (crate-types *crate*) using (hash-value known)
             when (eq known adt) return key)))

(defun type-name-shared-p (name)
  "Is NAME the name of more than one thing that the crate declares as a
type, a trait or a module, in any of its modules? Or of one of the library's?"
  (or (member name *library-type-names* :test #'string=)
      (let ((count 0))
        (labels ((visit (module)
                   (maphash (lambda (key binding)
                              (when (eq (car key) :type)
                                (when (string= (shown-name (cdr key)) name) (incf count))
                                (when (and (eq (binding-kind binding) :module)
                                           (module-p (binding-key binding)))
                                  (visit (binding-key binding)))))
                            (module-items module))))
          (visit (root-module)))
        (> count 1))))

(defun type-written (adt)
  "The struct or enum ADT as rustc names it in a pattern that is left out:
by its name where that is the only thing so called, and otherwise by its
path from the crate: `chart::Mark`, and `main::Mark` for one that `main`
declares."
  (let* ((definition (pattern-adt-definition adt))
         (library (loop for name being the hash-keys of *builtin-types* using (hash-value known)
                        when (eq known definition) return name))
         (key (and (not library) (type-key definition))))
    (cond (library (or (cdr (assoc library *library-type-paths* :test #'string=))
                       (adt-name definition)))
          ((and key (stringp key) (type-name-shared-p (shown-name key)))
           (let* ((cut (search "::" key :from-end t))
                  (own (if cut (subseq key (+ cut 2)) key))
                  (mark (position #\# own))
                  (inside (and mark (subseq own (1+ mark) (position #\# own :start (1+ mark))))))
             (format nil "~@[~A::~]~@[~A::~]~A"
                     (and cut (subseq key 0 cut))
                     (and inside (substitute-string "::" "." inside))
                     (shown-name key))))
          (t (adt-name definition)))))

(defun substitute-string (new old string)
  "STRING with NEW where OLD is, a string for a string."
  (with-output-to-string (out)
    (loop with start = 0
          for at = (search old string :start2 start)
          do (write-string string out :start start :end (or at (length string)))
             (if at
                 (progn (write-string new out) (setf start (+ at (length old))))
                 (return)))))

(defun wild-witness-p (witness)
  "Would rustc write WITNESS as `_`?"
  (destructuring-bind (ctor ty &rest fields) witness
    (declare (ignore fields))
    (or (eq ctor :wild)
        (and (eq (ctor-kind ctor) :range) (eq ty :isize)
             (< (second ctor) (int-min ty)) (> (third ctor) (int-max ty))))))

(defun range-written (low high ty)
  "The range of numbers or of characters from LOW to HIGH, both in it, as
rustc writes one that is left out: `2_u8..=u8::MAX`, `i32::MIN..=-1_i32`,
`'a'..='z'`; one number alone, where that is all it is."
  (if (eq ty :char)
      (flet ((shown (code)
               (with-output-to-string (out)
                 (write-char #\' out)
                 (write-escaped (code-char code) out #\')
                 (write-char #\' out))))
        (if (= low high) (shown low) (format nil "~A..=~A" (shown low) (shown high))))
      (let ((name (string-downcase (symbol-name ty)))
            (min (int-min ty)) (max (int-max ty)))
        (flet ((shown (n)
                 (cond ((>= n max) (format nil "~A::MAX" name))
                       ((and (int-signed-p ty) (<= n min)) (format nil "~A::MIN" name))
                       (t (format nil "~D_~A" n name)))))
          (cond ((and (< low min) (> high max)) "_")
                ((and (= low high) (<= min low max)) (shown low))
                (t (format nil "~A~A"
                           (if (< low min) "" (shown low))
                           ;; an end that no pattern can name (and the highest
                           ;; of 128 bits, which rustc cannot count past)
                           (cond ((or (> high max) (and (= high max) (member ty '(:u128 :i128)))) "..")
                                 ((< high min) (format nil "..~A" (shown min)))
                                 (t (format nil "..=~A" (shown high)))))))))))

(defun struct-written (name style fields witnesses)
  "A struct or a variant called NAME, of the STYLE and the FIELDS it is
declared with, as a pattern for the WITNESSES of its fields."
  (let ((parts (mapcar #'witness-string witnesses)))
    (ecase style
      (:unit name)
      (:tuple (if fields (format nil "~A(~{~A~^, ~})" name parts) name))
      (:named
       ;; a field that may be anything is not written; `..` stands for those
       (let ((shown (loop for field in fields
                          for witness in witnesses
                          for part in parts
                          unless (wild-witness-p witness)
                            collect (format nil "~A: ~A" (field-name field) part))))
         (format nil "~A { ~{~A~^, ~}~:[~;~:[~;, ~]..~] }"
                 name shown (< (length shown) (length fields)) shown))))))

(defun witness-string (witness)
  "WITNESS, a value that no pattern takes, as rustc writes the pattern for it."
  (destructuring-bind (ctor ty &rest fields) witness
    (ecase (ctor-kind ctor)
      (:wild "_")
      (:bool (if (second ctor) "true" "false"))
      (:range (range-written (second ctor) (third ctor) ty))
      (:ref (cond ((eq (type-head ty) :ref)
                   (format nil "&~:[~;mut ~]~A" (second ty) (witness-string (first fields))))
                  ;; (a Box is a struct to rustc, of a pointer and what freed it)
                  ((wild-witness-p (first fields)) "Box(_, _)")
                  (t (witness-string (first fields)))))
      (:single
       (cond ((eq ty :unit) "()")
             ((eq (type-head ty) :tuple)
              (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'witness-string fields)
                      (null (cdr fields))))
             ((eq (type-head ty) :adt)
              (let ((adt (adt-of ty)))
                (struct-written (type-written adt) (adt-style adt) (adt-fields adt) fields)))
             (t (or (library-shape ty) "_"))))
      (:variant
       (let ((index (second ctor)))
         (case (type-head ty)
           (:option (if (= index 0) "None" (format nil "Some(~A)" (witness-string (first fields)))))
           (:result (format nil "~:[Err~;Ok~](~A)" (= index 0) (witness-string (first fields))))
           (t (let* ((adt (adt-of ty))
                     (variant (nth index (adt-variants adt))))
                (struct-written (format nil "~A::~A" (type-written adt) (variant-name variant))
                                (variant-style variant) (variant-fields variant) fields))))))
      (:fixed (format nil "[~{~A~^, ~}]" (mapcar #'witness-string fields)))
      (:var
       (let ((first (subseq fields 0 (second ctor)))
             (last (nthcdr (second ctor) fields)))
         ;; in an array, elements next to the `..` that may be anything are part of it
         (when (and (eq (type-head ty) :array) (integerp (third ty)))
           (setf first (reverse (member-if-not #'wild-witness-p (reverse first)))
                 last (member-if-not #'wild-witness-p last)))
         (format nil "[~{~A, ~}..~{, ~A~}]"
                 (mapcar #'witness-string first) (mapcar #'witness-string last)))))))

(defun witnesses-written (witnesses)
  "WITNESSES as rustc lists the patterns that are not covered: up to three, and how many more."
  (let ((shown (mapcar #'witness-string (subseq witnesses 0 (min 3 (length witnesses))))))
    (cond ((null (cdr witnesses)) (format nil "`~A`" (first shown)))
          ((> (length witnesses) 3)
           (format nil "~{`~A`~^, ~} and ~D more" shown (- (length witnesses) 3)))
          (t (format nil "~{`~A`~^, ~} and `~A`" (butlast shown) (car (last shown)))))))

;;; The questions

(defun lowered-rows (pats guards ty)
  "=> (values rows surely): the patterns PATS, matched against a value of the
type TY, as rows; GUARDS has a true for each that has an `if`. SURELY has the
same rows, but that one with a pattern that is not understood has an `if`:
it may match nothing. (It is ROWS itself where there is no such pattern.)"
  (let ((rows '()) (surely '()) (any nil))
    (loop for pat in pats
          for guard in guards
          do (let* ((*pattern-unsure* nil)
                    (shape (lower-pattern pat ty)))
               (push (cons (and guard t) shape) rows)
               (push (cons (or (and guard t) *pattern-unsure*) shape) surely)
               (when *pattern-unsure* (setf any t))))
    (setf rows (nreverse rows))
    (values rows (if any (nreverse surely) rows))))

(defun patterns-cover (pats guards ty)
  "Of the patterns PATS, matched in turn against a value of the type TY: =>
\(values witnesses surely). WITNESSES: the values that none of them takes,
if there certainly are some. SURELY: true if they certainly take every value."
  (let ((ty (resolve ty))
        (*empty-types* (make-hash-table :test 'equal)))
    (multiple-value-bind (rows surely) (lowered-rows pats guards ty)
      (let* ((left (uncovered rows ty))
             (left-surely (cond ((eq left :too-much) :too-much)
                                ((eq rows surely) left)
                                (t (uncovered surely ty)))))
        (values (and (listp left) left)
                (null left-surely))))))

(defun irrefutable-p (pat)
  "Does PAT match every value of its type, for sure?"
  (let ((known (info pat :irrefutable)))
    (cond (known (eq known :yes))
          ((null (ty-of pat)) nil)
          (t (let ((surely (nth-value 1 (patterns-cover (list pat) '(nil) (ty-of pat)))))
               (setf (info pat :irrefutable) (if surely :yes :no))
               surely)))))

(defun arms-covered-at (node)
  "The match NODE covers every case, for sure. => the number of its first
arm that, with those before it, leaves nothing unmatched: the arms after it
are never come to. NIL if the match is not known to cover every case."
  (destructuring-bind (scrutinee arms) (cdr node)
    (let ((known (info node :covered-at)))
      (cond ((eq known :none) nil)
            (known)
            (t (let* ((ty (ty-of scrutinee))
                      (pats (mapcar #'first arms))
                      (guards (mapcar #'second arms))
                      (covered (lambda (count)
                                 (nth-value 1 (patterns-cover (subseq pats 0 count)
                                                              (subseq guards 0 count) ty))))
                      (at (and (info node :exhaustive) ty
                               ;; mostly the last: and then the fewest that do, sought by halves
                               (let ((low 1) (high (length arms)))
                                 (if (or (< high 2) (not (funcall covered (1- high))))
                                     (1- high)
                                     (loop while (< low high)
                                           do (let ((middle (floor (+ low high) 2)))
                                                (if (funcall covered middle)
                                                    (setf high middle)
                                                    (setf low (1+ middle))))
                                           finally (return (1- low))))))))
                 (setf (info node :covered-at) (or at :none))
                 at))))))

(defun check-match-covers (node scrutinee ty arms)
  "Does the match NODE take every value of what it is given, of the type TY?
If it certainly does not, that is said, in rustc's words (E0004): true then.
Whether it certainly does is noted for the code generator."
  (multiple-value-bind (witnesses surely)
      (patterns-cover (mapcar #'first arms) (mapcar #'second arms) ty)
    (setf (info node :exhaustive) surely
          (info node :covered-at) nil)
    (when witnesses
      (let* ((ty (resolve ty))
             (adt (and (eq (type-head ty) :adt) (adt-of ty))))
        (coded-error (expr-start scrutinee) "E0004"
                     "non-exhaustive patterns: ~A"
                     (if (and (null arms)
                              (not (or (member (type-head ty) '(:option :result))
                                       (and adt (eq (adt-kind adt) :enum) (adt-variants adt)))))
                         (format nil "type `~A` is non-empty" (type-string ty))
                         (format nil "~A not covered" (witnesses-written witnesses)))))
      t)))

(defun binding-must-match (pat ty where)
  "PAT binds what it is matched against, of the type TY, where there is
nowhere else to go if it does not match: WHERE is rustc's name for the place.
Asked once the types are known: see PATTERNS-AT-FAULT-P."
  (push (lambda ()
          (when (patterns-cover (list pat) '(nil) ty)
            (coded-error (node-loc pat) "E0005" "refutable pattern in ~A" where)
            t))
        *pattern-checks*))

(defun patterns-at-fault-p ()
  "The types of the body that was checked are known: ask what there is to
ask of its patterns. => true if something is wrong with them, which has been
said: T, and rustc goes on to nothing of the body's moves and borrows; or
:UNBOUND, if all that is wrong is a name that the alternatives of a `|` do
not all bind, and then it does. (Nothing is asked where the compiler went on
after a mistake in a name: what the patterns are of is then anybody's guess.
And nothing where something was said of the body's types, *TYPE-FAULTS*: that
is a body that rustc asks nothing more of, and so T.)"
  (let ((checks (reverse *pattern-checks*))
        (found *pattern-faults*))
    (setf *pattern-checks* '())
    (cond (*type-faults* t)
          (t (unless *tainted*
               (dolist (check checks)
                 (when (funcall check) (setf found t))))
             found))))

(defcheck (:match scrutinee arms)
  (let ((ty (check-expr scrutinee)) (meeting (make-meeting expected)))
    (loop for (pat guard body) in arms
          do (with-scope
               (check-pattern pat ty)
               (when guard (check-expr guard :bool))
               (meet meeting body)))
    ;; (asked once the types are known: see PATTERNS-AT-FAULT-P)
    (push (lambda () (check-match-covers node scrutinee ty arms)) *pattern-checks*)
    (met meeting node)))

(defcheck (:chain-let pat scrutinee)
  ;; (in the scope of the arm, for that is where what it binds is)
  (check-pattern pat (check-expr scrutinee))
  :bool)

(defcheck (:matches scrutinee pat guard)
  (let ((ty (check-expr scrutinee)))
    (with-scope
      (check-pattern pat ty)
      (when guard (check-expr guard :bool))))
  :bool)

;;; ------------------------------------------------------------------
;;; Loops

(defmacro with-loop ((node label kind &optional result) &body body)
  `(let* ((lp (make-lp :label ,label :kind ,kind :result ,result
                       :ctx (node-hygiene ,node) :ribs *macro-ribs*))
          (*loops* (cons lp *loops*)))
     (setf (info ,node :lp) lp)
     ,@body))

(defcheck (:loop body label)
  (with-loop (node label :loop (fresh))
    (check-expr body :unit)
    (if (zerop (lp-breaks lp)) :never (lp-result lp))))

(defcheck (:while condition body label)
  (check-expr condition :bool)
  (with-loop (node label :while)
    (check-expr body :unit))
  :unit)

(defcheck (:while-let pat scrutinee body label)
  (let ((ty (check-expr scrutinee)))
    (with-scope
      (check-pattern pat ty)
      (with-loop (node label :while)
        (check-expr body :unit))))
  :unit)

(defun check-iterable (node iter)
  "Check the expression after `in`; returns the item type and notes how to loop."
  (flet ((how (kind) (setf (info node :iter) kind)))
    (cond
      ((eq (car iter) :range)
       (destructuring-bind (lo hi inclusive) (cdr iter)
         (declare (ignore inclusive))
         (unless lo (rust-error iter "a `for` range needs a starting point"))
         (let ((ty (range-item-type lo hi)))
           (setf (ty-of iter) (list :iter ty))
           ;; (integers are counted through; characters come from an iterator)
           (how (if (eq ty :char) :iter :range))
           ty)))
      (t
       (let ((ty (prune (check-expr iter))))
         (flet ((yours (ty)             ; a type of yours with `impl Iterator`
                  (let ((impl (iterator-impl ty)))
                    (when impl
                      (setf (info iter :coerce) (list :iter impl))
                      (how :iter)
                      (item-given impl iter))))
                (gone-into (ty)         ; a type of yours with `impl IntoIterator`
                  (let ((impl (into-iterator-impl ty)))
                    (when impl
                      (unify (timpl-self-type impl) ty)
                      (setf (info iter :coerce) (list :into-iter impl))
                      (how :iter)
                      (item-given impl iter))))
                (promised (ty)          ; what a bound says is gone through: `&'a C: IntoIterator`
                  (let ((item (promised-item ty)))
                    (when item
                      (how :iter)
                      item)))
                (ranged (ty)            ; a `Range<T>` that is a value of its own
                  (multiple-value-bind (kind item) (range-kind ty)
                    (when (and kind (stepped-type-p item))
                      (note-range-struct ty)
                      (setf (info iter :coerce) (list :range-iter ty))
                      (how :iter)
                      item))))
           ;; Box<dyn Iterator<Item = T>>, and a `&mut` of one
           (loop (let ((lent (and (eq (type-head ty) :ref) (second ty) (prune (third ty)))))
                   (cond ((eq (type-head ty) :box) (setf ty (prune (second ty))))
                         ((eq (type-head lent) :box)
                          (setf ty (list :ref t (prune (second lent)))))
                         (t (return)))))
           (let ((entries (hash-iteration ty))) ; for (key, value) in &map
             (when entries
               (setf (info iter :coerce) (list :hash-iter ty))
               (how :iter)
               (return-from check-iterable entries)))
           (case (type-head ty)
             (:iter (how :iter) (second ty))
             ((:vec :array :slice) (how :vec) (second ty))
             ;; an Option or a Result: the one thing in it, or nothing
             ((:option :result)
              (setf (info iter :coerce) (list :as-iter))
              (how :iter)
              (second ty))
             (:ref
              (let ((inner (prune (third ty))))
                (cond ((member (type-head inner) '(:vec :array :slice))
                       (how (if (second ty) :vec-mut :vec))
                       (list :ref (second ty) (second inner)))
                      ((member (type-head inner) '(:option :result))
                       (setf (info iter :coerce)
                             (if (second ty) (list :lent-items inner) (list :as-iter)))
                       (how :iter)
                       (list :ref (second ty) (second inner)))
                      ((eq (type-head inner) :iter) (how :iter) (second inner))
                      ((promised ty))
                      ((and (second ty) (promised inner))) ; a `&mut I`, where `I: Iterator`
                      ((yours inner))
                      ((gone-into ty))  ; impl IntoIterator for &Locker
                      ((and (second ty) (ranged inner))) ; for x in &mut range
                      (t (refuse-iterating iter ty)))))
             (t (or (promised ty)
                    (yours ty)
                    (gone-into ty)
                    (ranged ty)
                    (refuse-iterating iter ty))))))))))

(defcheck (:for pat iter body label)
  (let ((item (check-iterable node iter)))
    (with-scope
      (check-pattern pat item)
      (binding-must-match pat item "`for` loop binding")
      (with-loop (node label :for)
        (check-expr body :unit))))
  :unit)

(defcheck (:labeled-block label body)
  (if (string= label "if let")          ; a chain of conditions: see IF-CHAIN
      (let ((meeting (make-meeting expected)))
        (with-loop (node label :block meeting)
          (meet meeting body)
          (setf (lp-result lp) (met meeting node))))
      (with-loop (node label :block (fresh))
        (let ((ty (check-expr body expected)))
          (if (zerop (lp-breaks lp))
              ty
              (progn (coerce-to node ty (lp-result lp)) (lp-result lp)))))))

(defun find-labeled-loop (label ctx)
  "The loop or block that the label LABEL means here, which the macro
expansions CTX wrote: as LOOKUP-VAR finds a variable, so that a label of a
macro's own and one of its caller's are two labels."
  (let ((ribs *macro-ribs*))
    (dolist (lp *loops*)
      ;; the macros that are defined inside this loop are passed on the way out to it
      (loop until (or (null ribs) (eq ribs (lp-ribs lp)))
            do (let ((macro (car (pop ribs))))
                 (when (written-by-p ctx macro)
                   (setf ctx (butlast ctx)))))
      (when (and (equal (lp-label lp) label) (equal (lp-ctx lp) ctx))
        (return lp)))))

(defun find-loop (node label)
  (or (if label
          (find-labeled-loop label (node-hygiene node))
          (find :block *loops* :key #'lp-kind :test-not #'eq))
      (if label
          (let ((loc (or (node-loc (cdr node)) (node-loc node))))
            (error (loc-error loc
                                  (format nil "use of undeclared label `'~A`" label)
                                  :code "E0426")))
          (no-loop node (if (eq (car node) :break) "break" "continue")))))

(defun no-loop (node word)
  "NODE is a `break` or a `continue`, which WORD says, with no loop around it."
  (error (loc-error (node-loc node)
                    (cond ((eq *async-body* :whole) (format nil "`~A` inside `async` function" word))
                          (*async-body* (format nil "`~A` inside `async` block" word))
                          ((plusp *closure-depth*) (format nil "`~A` inside of a closure" word))
                          (t (format nil "`~A` outside of a loop or labeled block" word)))
                    :code (if (or *async-body* (plusp *closure-depth*)) "E0267" "E0268"))))

(defcheck (:break label value)
  (let ((lp (find-loop node label)))
    (incf (lp-breaks lp))
    (setf (info node :lp) lp)
    (cond (value
           (unless (lp-result lp)
             (rust-error node "can only `break` with a value inside `loop` or a labeled block"))
           (if (meeting-p (lp-result lp))
               (meet (lp-result lp) value)
               (check-expr value (lp-result lp))))
          ((lp-result lp) (must-unify node (lp-result lp) :unit)))
    :never))

(defcheck (:continue label)
  (let ((lp (find-loop node label)))
    (when (eq (lp-kind lp) :block)
      (rust-error node "`continue` cannot target a labeled block"))
    (setf (info node :lp) lp))
  :never)

(defcheck (:return value)
  (unless *fn-ret* (rust-error node "`return` outside of a function"))
  (if value
      (check-expr value *fn-ret*)
      (must-unify node *fn-ret* :unit))
  :never)

;;; ------------------------------------------------------------------
;;; Closures

(defcheck (:closure params ret body &optional move)
  (let* ((*closure-depth* (1+ *closure-depth*))
         (x (let ((x (and expected (peel expected))))
              (or (and (tv-p x) (or (tv-called x) (tv-hinted x))) x)))
         (hints (and (eq (type-head x) :fn) (= (length (second x)) (length params)) x))
         (param-types (loop for (nil syn) in params
                            for i from 0
                            collect (cond (syn (resolve-type syn))
                                          (hints (nth i (second hints)))
                                          (t (fresh)))))
         (ret-type (cond (ret (resolve-type ret))
                         (hints (third hints))
                         (t (fresh)))))
    (setf (info node :depth) *closure-depth*)
    ;; where an `Fn` or an `FnMut` is wanted, that is what the closure is,
    ;; whatever its body does: see "Closures" in moves.lisp
    (when (and hints (member (fourth hints) '(:shared :mut)))
      (setf (info node :kind) (fourth hints)))
    (with-scope
      (checking-parameters
        (loop for (pat nil) in params
              for ty in param-types
              do (check-pattern pat ty)
                 (binding-must-match pat ty "closure argument")))
      (let ((*fn-ret* ret-type) (*fn-ret-at* nil) (*loops* nil)
            (*async-body* (info node :async)))
        (when (eq (prune (check-expr body ret-type)) :never)
          ;; (one that never returns gives a `!`, where nothing says what it is
          ;; to give: `let Ok(n) = r.map_err(|e| panic!("{e}"));`)
          (push (cons ret-type (if *async-body* :unit :never)) *never-given*))))
    (list :fn param-types ret-type)))

;;; ------------------------------------------------------------------
;;; `async`
;;;
;;; What an `async` block takes, and how, is what a closure would that has its
;;; body: and a closure is what it has in it.

(defcheck (:async closure whole)
  (let ((given (and expected (async-output expected))))
    (setf (info closure :async) (if whole :whole :block))
    (let ((type (check-expr closure (and given (list :fn '() given)))))
      (list :std 'async-block (third (prune type))))))

(defcheck (:context)
  (list :ref t :context))

(defcheck (:awaited poll)
  (let ((given (fresh)))
    (check-expr poll (poll-type given))
    given))

;;; ------------------------------------------------------------------
;;; Format strings: println!("{:>8.2} {name:?}", x)

(defun parse-format-spec (node spec &optional (at 0))
  "The part after the colon in {arg:spec}. Returns a plist. A width or a
precision that is not written there but taken from an argument, as in
`{:width$}`, `{:.2$}` or `{:.*}`, is (:arg which): WHICH is a position, a
name, or :next for the `*`. A name is followed by where it is in the format
string, which SPEC is the part of that starts at AT."
  (let ((i 0) (n (length spec)) (result '()))
    (labels ((peek (&optional (k 0)) (and (< (+ i k) n) (char spec (+ i k))))
             (put (key value) (setf (getf result key) value))
             (name-char-p (c) (or (alphanumericp c) (char= c #\_)))
             (amount ()
               ;; a number; or `2$` or `name$`, the argument that holds one
               (let ((start i))
                 (loop while (and (peek) (digit-char-p (peek))) do (incf i))
                 (if (> i start)
                     (let ((number (parse-integer spec :start start :end i)))
                       (cond ((eql (peek) #\$) (incf i) (list :arg number))
                             (t number)))
                     (let ((end (or (position-if-not #'name-char-p spec :start start) n)))
                       ;; (a name with no `$` after it is the trait: `x`, `e`)
                       (when (and (> end start) (< end n) (char= (char spec end) #\$))
                         (setf i (1+ end))
                         (list :arg (subseq spec start end) (+ at start))))))))
      (let ((aligns '((#\< . :left) (#\^ . :center) (#\> . :right))))
        (cond ((and (peek 1) (assoc (peek 1) aligns))
               (put :fill (peek)) (put :align (cdr (assoc (peek 1) aligns))) (incf i 2))
              ((and (peek) (assoc (peek) aligns))
               (put :align (cdr (assoc (peek) aligns))) (incf i))))
      (when (eql (peek) #\+) (put :plus t) (incf i))
      (when (eql (peek) #\-) (incf i))
      (when (eql (peek) #\#) (put :alternate t) (incf i))
      ;; (`0$` is a width, the one that the first argument holds)
      (when (and (eql (peek) #\0) (not (eql (peek 1) #\$))) (put :zero t) (incf i))
      (let ((width (amount))) (when width (put :width width)))
      (when (eql (peek) #\.)
        (incf i)
        (put :precision (cond ((eql (peek) #\*) (incf i) (list :arg :next))
                              ((amount))
                              (t (rust-error node "unsupported format precision in `{:~A}`" spec)))))
      (let ((kind (subseq spec i)))
        ;; `{:x?}` and `{:X?}`: the whole numbers in it to the base of sixteen
        (when (member kind '("x?" "X?") :test #'string=)
          (put :radix 16)
          (when (string= kind "X?") (put :upper t))
          (setf kind "?"))
        (put :kind (string-case kind
                     ("" :display)
                     ("?" (if (getf result :alternate) :pretty-debug :debug))
                     ("x" :hex) ("X" :upper-hex) ("b" :binary) ("o" :octal)
                     ("e" :exp) ("E" :upper-exp) ("p" :pointer)
                     (t (rust-error node "unknown format trait `~A` in `{:~A}`" kind spec))))))
    result))

(defun parse-format-string (node string)
  "=> a list of literal strings and (:arg which spec at) entries, where WHICH
is :next, a position, or a name; AT is where in STRING a name is written."
  (let ((pieces '()) (text (make-string-output-stream)) (i 0) (n (length string)))
    (flet ((flush ()
             (let ((s (get-output-stream-string text)))
               (when (plusp (length s)) (push s pieces)))))
      (loop while (< i n)
            do (let ((c (char string i)))
                 (cond ((and (char= c #\{) (< (1+ i) n) (char= (char string (1+ i)) #\{))
                        (write-char #\{ text) (incf i 2))
                       ((and (char= c #\}) (< (1+ i) n) (char= (char string (1+ i)) #\}))
                        (write-char #\} text) (incf i 2))
                       ((char= c #\{)
                        (let* ((colon (position-if (lambda (c) (or (char= c #\:) (char= c #\})))
                                                   string :start i))
                               ;; (a `}` that the gaps are filled with, as in `{:}<4}`:
                               ;; it stands before `<`, `^` or `>` and closes nothing)
                               (close (position #\} string
                                                :start (if (and colon (char= (char string colon) #\:)
                                                                (< (+ colon 2) n)
                                                                (find (char string (+ colon 2)) "<^>"))
                                                           (+ colon 2)
                                                           i))))
                          (unless close (rust-error node "invalid format string: expected `}` but the string ended"))
                          (let* ((inside (subseq string (1+ i) close))
                                 (colon (position #\: inside))
                                 (arg (string-trim " " (subseq inside 0 (or colon (length inside)))))
                                 (spec (if colon (subseq inside (1+ colon)) "")))
                            (flush)
                            (push (list :arg
                                        (cond ((string= arg "") :next)
                                              ((every #'digit-char-p arg) (parse-integer arg))
                                              (t arg))
                                        (parse-format-spec node spec (+ i 2 (or colon 0)))
                                        (+ i 1 (or (position #\Space inside :test-not #'char=) 0)))
                                  pieces)
                            (setf i (1+ close)))))
                       ((char= c #\})
                        (rust-error node "invalid format string: unmatched `}` (write `}}` for a literal brace)"))
                       (t (write-char c text) (incf i)))))
      (flush))
    (nreverse pieces)))

;;; `{:?}` of an iterator. Every iterator is of the one type here, which does
;;; not say what made it; and rustc writes of each kind what that kind is made
;;; of: `Map { iter: Iter([1, 2]) }`. Of most there is nothing right to write,
;;; and a program that asks for it is refused. One that the argument makes
;;; there and then, by a call of which rustc writes the items that are left
;;; and no more, is printed as rustc prints it: its items are collected to be
;;; written, the iterator being nobody else's.

(defun shown-iterator (expr)
  "What rustc's `{:?}` writes around the items of the iterator that the
expression EXPR makes: (:items wrapper ...), the outermost first, each the
name of a tuple struct, or (name field) for a struct of the one field, or
\(:flat name) for a name with the items in brackets after it. NIL where EXPR
does not say which iterator it makes, or where rustc writes more of it than
its items."
  (when (and (consp expr) (eq (car expr) :method-call)
             (in-line-p (info expr :callee))
             (eq (type-head (prune (ty-of expr))) :iter))
    (let* ((name (third expr))
           (holder (prune (ty-of (second expr))))
           (from (peel holder))
           ;; (`into_iter` is asked of the row itself, or of a reference to it)
           (self (prune (or (info expr :self-type) holder))))
      (flet ((one-of (&rest names) (and (member name names :test #'string=) t)))
        (cond ((member (type-head from) '(:vec :slice :array))
               (cond ((one-of "iter") '(:items "Iter"))
                     ((one-of "iter_mut") '(:items "IterMut"))
                     ;; (of the Vec or the array itself: through a Box it is
                     ;; another iterator in one edition of Rust than in the next)
                     ((one-of "into_iter")
                      (cond ((ref-type-p self) (list :items (if (second self) "IterMut" "Iter")))
                            ((member (type-head holder) '(:vec :array)) '(:items "IntoIter"))))
                     ((one-of "drain") (and (eq (type-head from) :vec) '(:items "Drain")))))
              ((map-type-p from)
               (and (one-of "keys" "values" "values_mut" "iter" "iter_mut" "into_iter"
                            "into_keys" "into_values")
                    '(:items)))
              ((hash-set-type-p from) (and (one-of "iter" "into_iter") '(:items)))
              ((btree-set-type-p from) (and (one-of "iter") '(:items "Iter")))
              ((member from '(:str :string))
               (cond ((one-of "chars") '(:items (:flat "Chars")))
                     ((one-of "bytes") '(:items "Bytes" ("Copied" "it") "Iter")))))))))

(defun iterator-shown-in (ty)
  "Would `{:?}` of a value of the type TY come to an iterator, to write it?"
  (let ((seen '()))                     ; the struct and enum types looked into
    (labels ((in (ty)
               (let ((ty (prune ty)))
                 (and (consp ty)
                      (case (car ty)
                        (:iter t)
                        ;; (a closure is not looked into; a trait object writes itself)
                        ((:fn :dyn :param) nil)
                        (:adt (let* ((ty (resolve ty)) (adt (adt-of ty)))
                                (and adt
                                     (not (member ty seen :test #'equal))
                                     (push ty seen)
                                     ;; an `impl Debug` of the program's own writes what it chooses to
                                     (not (written-impls-for (std-trait "Debug") ty))
                                     (cl:some #'in (adt-field-types adt)))))
                        (t (cl:some #'in (cdr ty))))))))
      (in ty))))

(defun refuse-shown-iterator (expr ty how why)
  "EXPR, of the type TY, is to be printed by HOW, and an iterator with it."
  (rust-error expr "~A cannot print `~A` as rustc does: ~A. Collect it first, as in ~
                    `.collect::<Vec<_>>()`, and print that"
              how (type-string ty) why))

(defparameter *traits-of-braces*
  '((:display . "Display") (:debug . "Debug") (:hex . "LowerHex") (:upper-hex . "UpperHex")
    (:binary . "Binary") (:octal . "Octal") (:exp . "LowerExp") (:upper-exp . "UpperExp")
    (:pointer . "Pointer"))
  "What each kind of braces asks of the type that is put in them.")

(defun check-format (node args)
  "Check the arguments of a formatting macro; records the pieces for codegen."
  (unless (and args (eq (car (first args)) :lit-str))
    (rust-error node "the format string must be a string literal"))
  (let* ((pieces (parse-format-string (first args) (second (first args))))
         (positional '()) (named '()) (used '()) (next 0)
         (captured '()))                ; the variables that the string itself names
    (dolist (arg (rest args))
      (if (and (eq (car arg) :assign) (eq (car (second arg)) :path) (null (cdr (second (second arg)))))
          (push (cons (first (second (second arg))) (third arg)) named)
          (push arg positional)))
    (setf positional (nreverse positional))
    ;; the arguments as they are written, which is the order they are evaluated in
    (setf (info node :format-args) (append positional (reverse (mapcar #'cdr named))))
    (labels ((argument (which &optional at)
               (cond ((eq which :next)
                      (or (nth (prog1 next (incf next)) positional)
                          (rust-error node "the format string wants more arguments than were given")))
                     ((integerp which)
                      (or (nth which positional)
                          (rust-error node "invalid reference to positional argument ~D" which)))
                     ((cdr (assoc which named :test #'string=)))
                     (t ;; {name}: capture a variable in scope, which is written
                        ;; nowhere but in the string
                      (let ((path (list :path (list which) nil))
                            (string (node-loc (first args))))
                        ;; (and it is whoever wrote the string that names it)
                        (when (node-hygiene (first args))
                          (setf (gethash path *hygiene*) (node-hygiene (first args))))
                        (setf (gethash path *locs*)
                              (or (and at string (literal-char-loc (car string) (cdr string) at))
                                  (node-loc node)))
                        (push (cons which path) named)
                        (push path captured)
                        path))))
             (counted (count)
               ;; a width or a precision: as written, or (:arg expr) for the
               ;; argument that holds it, which has to be a usize
               (if (consp count)
                   (let ((expr (argument (second count) (third count))))
                     ;; (or a reference to one: the argument is lent, and what it
                     ;; is lent as is looked through)
                     (unless (member expr used)
                       (check-expr expr)
                       (push expr used))
                     (must-unify expr :usize (peel (ty-of expr)))
                     (list :arg expr))
                   count)))
      (let ((resolved
              (loop for piece in pieces
                    collect
                    (if (stringp piece)
                        piece
                        (destructuring-bind (which spec at) (cdr piece)
                          (let* ((spec (copy-list spec))
                                 ;; `.*` takes its precision from the argument
                                 ;; before the one that is printed
                                 (precision (counted (getf spec :precision)))
                                 (expr (argument which at)))
                            (when precision (setf (getf spec :precision) precision))
                            (when (getf spec :width)
                              (setf (getf spec :width) (counted (getf spec :width))))
                            (unless (member expr used)
                              (check-expr expr)
                              (push expr used))
                            (let ((kind (getf spec :kind)) (ty (ty-of expr)))
                              (defer
                                (let ((whole ty) (ty (shown-type ty))
                                      ;; where rustc says that it cannot be written: at
                                      ;; the argument, or at the `{` of what names it
                                      (place (let ((start (expr-start expr)))
                                               (if (and start (member expr captured))
                                                   (cons (car start) (1- (cdr start)))
                                                   start))))
                                  (case kind
                                    (:display
                                     ;; (of a type that is not known, because something
                                     ;; else is wrong, nothing is said)
                                     (when (and (eq (implements whole (std-trait "Display")) :no)
                                                (not (text-iter-type-p ty)))
                                       ;; (rustc's E0277, with what it notes of a format string)
                                       (say-unmet
                                        place whole (std-trait "Display") nil
                                        :label (format nil "`{Self}` cannot be formatted with the ~
                                                            default formatter~:[~;; call `.display()` ~
                                                            on it~]"
                                                       (member ty '(:path :path-buf)))
                                        :notes (append
                                                (and (member ty '(:path :path-buf))
                                                     (list (format nil "call `.display()` or ~
                                                                        `.to_string_lossy()` to safely ~
                                                                        print paths, as they may ~
                                                                        contain non-Unicode data")))
                                                (list (format nil "in format strings you may be able ~
                                                                   to use `{:?}` (or `{:#?}` for ~
                                                                   pretty-print) instead"))))))
                                    ((:debug :pretty-debug)
                                     (known-type expr)
                                     (when (eq (implements whole (std-trait "Debug")) :no)
                                       (say-unmet
                                        place whole (std-trait "Debug") nil
                                        :label (format nil "`{Self}` cannot be formatted using ~
                                                            `{:?}` because it doesn't implement ~
                                                            `Debug`")))
                                     (when (iterator-shown-in ty)
                                       (let ((shown (and (eq (type-head ty) :iter)
                                                         (shown-iterator expr))))
                                         ;; (its items are taken from it to be written:
                                         ;; so not where `{}` is to have it as well)
                                         (if (and shown
                                                  (loop for piece in (info node :format)
                                                        never (and (consp piece)
                                                                   (eq (second piece) expr)
                                                                   (not (member (getf (third piece) :kind)
                                                                                '(:debug :pretty-debug))))))
                                             (setf (info expr :shown-iterator) shown)
                                             (refuse-shown-iterator
                                              expr ty "`{:?}`"
                                              (format nil "an iterator is printed only where the ~
                                                           argument is the call that makes it from a ~
                                                           collection or a string, as `v.iter()` and ~
                                                           `map.keys()` are"))))))
                                    (t
                                     (when (eq kind :pointer)
                                       ;; (what `{:p}` is of is the pointer, and what every
                                       ;; other is of is behind it: not both of one argument)
                                       (when (loop for piece in (info node :format)
                                                     thereis (and (consp piece) (eq (second piece) expr)
                                                                  (not (eq (getf (third piece) :kind)
                                                                           :pointer))))
                                         (rust-error expr "an argument that `{:p}` is of cannot be ~
                                                           printed another way as well: give it twice"))
                                       (setf (info expr :shown-place) t))
                                     (let ((trait (std-trait (cdr (assoc kind *traits-of-braces*)))))
                                       (when (eq (implements whole trait) :no)
                                         (say-unmet place whole trait nil))))))))
                            (list :arg expr spec)))))))
        (dolist (arg positional)
          (unless (member arg used) (rust-error arg "argument never used in the format string")))
        (setf (info node :format) resolved)))))

;;; ------------------------------------------------------------------
;;; Macros

(defvar *rust-macros* (make-hash-table :test 'equal)
  "User macros: name -> function from argument ASTs to an AST.")

(defun lisp-macro-p (name)
  "Is NAME! a macro that was defined in Lisp, with RUST:DEFINE-RUST-MACRO?"
  (and (gethash name *rust-macros*) t))

(defun own-write-fmt-p (node ty)
  "Is the `write_fmt` that `write!` and `writeln!` call on a value of the type
TY at NODE none of the library's, but one that a type of the program's has or a
trait of the program's gives? In an instance of something generic it is so
where it was so when that was written."
  (cond ((decision-of node) t)
        ((and (written-for-any-type-p) (not *as-written*)) nil)
        (t
         (let ((own (remove-if-not (lambda (trait) (gethash "write_fmt" (trait-methods trait)))
                                   (remove-if #'trait-std (all-traits))))
               (librarys (list (std-trait "Write") (std-trait "fmt::Write"))))
           (loop for at in (deref-chain ty)
                 for holder = (inherent-holder at)
                 do (flet ((given-p (trait)
                             (and (in-scope-for-p trait at) (implements-p at trait))))
                      (cond ((tv-p at) (return nil))
                            ((and holder (inherent-candidates holder "write_fmt")) (return t))
                            ((cl:some #'given-p own) (return t))
                            ((or (library-method-arity at "write_fmt")
                                 (cl:some #'given-p librarys))
                             (return nil)))))))))

(defun written-by-call (node args newline)
  "`x.write_fmt(format_args!(..))`, which is what NODE, a `write!` or a
`writeln!` of ARGS, comes to: for the type that it is checked for. NEWLINE: with
the end of a line after it."
  (destructuring-bind (target &optional (text (list :lit-str "")) &rest values) args
    (unless (eq (car text) :lit-str)
      (rust-error node "the format string must be a string literal"))
    (let ((text (if newline
                    (mark text (list :lit-str (concatenate 'string (second text) (string #\Newline))))
                    text)))
      (stand-for (mark node (list :method-call target "write_fmt" nil
                                  (list (mark node (list :macro "format_args" (cons text values))))))
                 node))))

(defcheck (:macro name args &optional texts)
  (string-case name
    (("println" "print" "eprintln" "eprint")
     (when args (check-format node args))
     :unit)
    ("format" (check-format node args) :string)
    ("format_args" (check-format node args) :fmt-arguments)
    (("write" "writeln")
     ;; write!(f, "...", args): into a Formatter, onto the end of a String, or
     ;; to anything of std::io that is written to, a File or a Vec<u8>
     (unless args (rust-error node "`~A!` needs something to write to" name))
     (setf (info node :expansion) nil)
     (let* ((given (check-expr (first args)))
            (target (peel given))
            (text (or (member target '(:formatter :string))
                      (and (implements-p target (std-trait "fmt::Write"))
                           (not (implements-p target (std-trait "Write"))))))
            ;; (a `&mut [u8]` moves along: what is lent is the place that it is in)
            (room (and (not text) (lends-byte-room-p (settle-bytes given))))
            (io (or room
                    (and (not text)
                         (member "Write" (io-traits-of target) :test #'string=))))
            ;; what nothing writes into, as rustc says it
            (unwritten (and (not text) (not io) (cannot-write-error (first args) given))))
       (cond ((own-write-fmt-p node given)
              (let ((call (written-by-call node args (string= name "writeln")))
                    (*checked-receiver* (cons (first args) given)))
                (setf (info node :expansion) call)
                (check-expr call expected)))
             (unwritten
              (say-kept unwritten)
              (let ((nothing (unknown-after-fault)))
                (when (rest args) (check-format node (rest args)))
                nothing))
             (t
              ;; (what Rust has an impl for, and nothing here carries out)
              (unless (or text io)
                (rust-error (first args) "`~A!` writes to a `Formatter`, a `String` or something ~
                                          that implements `io::Write`, not to `~A`"
                            name (type-string target)))
              (setf (info node :io) (if room :room (not text)))
              (when (rest args) (check-format node (rest args)))
              (if text
                  (list :result :unit :fmt-error)
                  (io-result-type :unit))))))
    (("panic" "unreachable" "todo" "unimplemented")
     (when args (check-format node args))
     :never)
    (("assert" "debug_assert")
     (unless args (rust-error node "`~A!` needs a condition" name))
     (check-expr (first args) :bool)
     (when (rest args)
       (setf (info node :message) (list :macro "format" (rest args)))
       (check-expr (info node :message)))
     :unit)
    (("assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne")
     (unless (>= (length args) 2) (rust-error node "`~A!` needs two values to compare" name))
     ;; the two are compared as `a == b` compares them, and rustc says what it
     ;; has to say of that at the macro; but that B is not what the one impl
     ;; for A takes, it says at B where the macro is one that asserts equality
     (let ((at (node-loc node))
           (debug (std-trait "Debug")))
       (multiple-value-bind (left right)
           (check-comparison node :eq (first args) (second args)
                             :at at
                             :mismatch-at (if (member name '("assert_eq" "debug_assert_eq")
                                                      :test #'string=)
                                              (expr-start (second args))
                                              at)
                             :unlike-at at)
         (defer (known-type (first args))
                ;; (the two are shown where the assertion fails: and what
                ;; rustc says of the one it says of the other, if need be in
                ;; the same words)
                (let ((*said-again* nil))
                  (dolist (ty (list left right))
                    (when (eq (implements ty debug) :no)
                      (say-unmet at ty debug nil)
                      (setf *said-again* 2))))))
       (when (cddr args)
         (setf (info node :message) (list :macro "format" (cddr args)))
         (check-expr (info node :message))))
     :unit)
    ("vec"
     (list :vec (meet-elements args (element-hint expected '(:vec)))))
    ("dbg"
     (if (= (length args) 1)
         (let ((ty (check-expr (first args) nil expected)))
           (defer
             (known-type (first args))
             ;; (and `dbg!` gives back what it printed, to be used)
             (when (iterator-shown-in (shown-type ty))
               (refuse-shown-iterator (first args) (shown-type ty) "`dbg!`"
                                      "an iterator does not say here what made it, which rustc writes")))
           ty)
         ;; of several things, the tuple of what `dbg!` of each gives back; of none, `()`
         (let ((each (loop for arg in args
                           for i from 0
                           collect (mark node (list :macro "dbg" (list arg)
                                                    (and (nth i texts) (list (nth i texts))))))))
           (setf (info node :expansion) (mark node (list :tuple each)))
           (check-expr (info node :expansion) expected))))
    ("lisp"
     (unless (and args (eq (car (first args)) :lit-str))
       (rust-error node "`lisp!` takes a string of Lisp code, as in lisp!(\"(random 10)\")"))
     (let ((ty (fresh)))
       (when expected (unify ty expected))
       (defer (when (tv-p (prune ty)) (unify ty :unit)))
       ty))
    (t
     (let ((expander (gethash name *rust-macros*)))
       (unless expander (rust-error node "cannot find macro `~A!` in this scope" name))
       (let ((expansion (handler-case (apply expander args)
                          (rust-compile-error (e) (error e))
                          (error (e) (rust-error node "macro `~A!` failed: ~A" name e)))))
         (when (stringp expansion)
           (setf expansion (call-with-tokens expansion #'parse-expr)))
         ;; what the macro built is a tree of the kinds of node that there are
         ;; (see nodes.lisp), or the macro is told which node is wrong, and how
         (let ((fault (tree-fault expansion 'expression)))
           (when fault
             (rust-error node "macro `~A!` returned what is no syntax tree: ~A" name fault)))
         ;; whatever the macro built is reported at the place it was called from
         (let ((loc (node-loc node)))
           (labels ((relocate (x)
                      (when (consp x)
                        (when (keywordp (car x)) (setf (gethash x *locs*) loc))
                        (loop for tail on x while (consp tail) do (relocate (car tail))))))
             (when loc (relocate expansion))))
         (setf (info node :expansion) expansion)
         (check-expr expansion expected))))))

;;; ------------------------------------------------------------------
;;; Entry points: a function body, a global's initializer, REPL statements

(defun async-main-p (item)
  "Is ITEM the `main` of a program, and an `async fn`? What it returned would
be polled by nobody."
  (destructuring-bind (&key name async module &allow-other-keys) (cdr item)
    (and async (string= name "main")
         (module-p module) (null (module-parent module)))))

(defun check-fn (item sig)
  ;; (a generic body that was refused where it is written has had said what
  ;; is wrong with it: an instance of it is not gone over)
  (when (and (not *as-written*) (refused-as-written-p item))
    (return-from check-fn nil))
  (when (async-main-p item)
    (coded-error (node-loc item) "E0752" "`main` function is not allowed to be `async`"))
  (with-inference
    (let* ((plist (cdr item))
           ;; what the type parameters in scope mean in this body
           (*type-env* (append (fsig-env sig) *type-env*))
           ;; (one made from a template says, by its item, what they stand for)
           (*from-template* (or *from-template* (and (info item :instance-env) t)))
           (*into-parameters* '()))
      (setf *fn-ret* (fsig-ret sig)
            *fn-ret-at* (and (getf plist :ret) (node-loc (getf plist :ret)))
            *self-type* (fsig-self-type sig))
      (when (fsig-self-kind sig)
        (setf (info item :self-var) (bind-var "self" (first (fsig-all-params sig)) t
                                              (getf plist :self-hygiene))))
      (checking-parameters
        (loop for (pat nil) in (getf plist :params)
              for ty in (fsig-params sig)
              do (check-pattern pat ty)
                 (binding-must-match pat ty "function argument")))
      ;; (a parameter that was declared `impl Into<T>`: see INTO-METHOD)
      (loop for (pat nil) in (getf plist :params)
            for how in (fsig-conv sig)
            do (when (and (eq how :into) (eq (car pat) :p-bind) (info pat :var))
                 (push (info pat :var) *into-parameters*)))
      (check-expr (getf plist :body) *fn-ret*)
      (finish-inference)
      (unless *from-template*
        (check-unsafety (getf plist :body) (fsig-unsafe sig)))
      (case (if *as-written*
                ;; (the moves and the borrows of a generic body are those of
                ;; each instance of it: docs/adr/0023)
                (progn (patterns-at-fault-p) t)
                (patterns-at-fault-p))
        ;; a body whose patterns leave a case out, or bind a name twice: rustc
        ;; goes on to nothing of its moves
        ((t))
        ;; a name that not every alternative binds: what uses it is told so
        (:unbound (check-moves (getf plist :body)))
        (t
         ;; (what was wrong with the program before this body was gone over; and
         ;; that, with what is wrong with the body's moves)
         (let ((before (and (consp *move-errors*) (car *move-errors*))))
           (check-moves (getf plist :body))
           (let ((moved (and (consp *move-errors*) (car *move-errors*))))
             (when (and (check-borrows (getf plist :body)
                                       :params (parameter-variables item (getf plist :params))
                                       :ret (fsig-ret sig)
                                       :ret-syn (getf plist :ret)
                                       :opaque (let ((syn (getf plist :ret)))
                                                 (and syn (eq (car syn) :t-dyn) (third syn) t)))
                        (consp *move-errors*))
               ;; the body's types are wrong: rustc does not go on to its moves
               (setf (car *move-errors*)
                     (append (ldiff (car *move-errors*) moved) before))))))))))

(defun check-global (gvar &optional self-type)
  (with-inference
    (setf *self-type* self-type)
    (check-expr (gvar-value gvar)
                (if (gvar-local gvar) (third (gvar-type gvar)) (gvar-type gvar)))
    (finish-inference)
    (check-unsafety (gvar-value gvar))
    (case (patterns-at-fault-p)
      ((t))
      (:unbound (check-moves (gvar-value gvar)))
      (t (check-moves (gvar-value gvar))
         (check-borrows (gvar-value gvar) :global t)))))

(defun check-value-as-written (value type self-type)
  "Check VALUE, what a constant of something generic is declared with, for
the type TYPE that the constant is of: as it is written, SELF-TYPE being what
`Self` is there (docs/adr/0023). Its types only: see CHECK-FN."
  (with-inference
    (setf *self-type* self-type)
    (check-expr value type)
    (finish-inference)
    (check-unsafety value)))

(defun check-repl (stmts tail &optional wanted)
  "Check statements typed at the rust> prompt. Returns (values type new-vars
moves): MOVES is what running them does to what the prompt's variables hold,
for CHECK-MOVES-IN-STATEMENTS to know of next time. WANTED is NIL, or a function
that gives the type that TAIL is to be of."
  (with-inference
    (let ((*repl-level* :top) (*new-repl-vars* nil))
      (let ((ty (if wanted
                    (let ((wanted (funcall wanted)))
                      (must-unify tail wanted (check-block-contents stmts tail wanted))
                      wanted)
                    (check-block-contents stmts tail nil))))
        (finish-inference)
        (check-unsafety (list stmts tail))
        (patterns-at-fault-p)
        (let ((moves (check-moves-in-statements stmts tail)))
          (values (if tail (known-type tail ty) ty) *new-repl-vars* moves))))))
