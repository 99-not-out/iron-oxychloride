;;;; check-control.lisp -- type-checking aggregates, control flow, closures,
;;;; macros and format strings; plus the entry points for bodies

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Aggregates

(defun unsizes-to-p (ty wanted)
  "Does a value of the type TY fit where WANTED is wanted only by losing
sight of its size or of what it is: a `&[T; 3]` as a `&[T]`, a `&String` as a
`&str`, a `Box<Circle>` as a `Box<dyn Shape>`?"
  (let ((ty (prune ty)) (wanted (prune wanted)))
    (flet ((loses-p (from to)
             (let ((from (prune from)) (to (prune to)))
               (or (and (eq (type-head to) :slice) (member (type-head from) '(:array :vec)))
                   (and (eq (type-head to) :dyn) (consp from) (not (eq (car from) :dyn)))
                   (and (eq (type-head to) :dyn) (keywordp from))
                   (and (eq to :str) (eq from :string))
                   (and (eq to :path) (eq from :path-buf))
                   (and (eq to :os-str) (eq from :os-string))))))
      (cond ((and (ref-type-p ty) (ref-type-p wanted)) (loses-p (third ty) (third wanted)))
            ((and (eq (type-head ty) :box) (eq (type-head wanted) :box))
             (loses-p (second ty) (second wanted)))))))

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
  (let ((elt (element-hint expected '(:array :slice))))
    (dolist (e elements) (check-expr e elt))
    (list :array elt (length elements))))

(defcheck (:array-repeat element count)
  (let ((elt (element-hint expected '(:array :slice))))
    (check-expr element elt)
    ;; (the length may name a constant of a block around this: the name is
    ;; looked up here, where the blocks are known)
    (list :array elt (setf (info node :length) (const-usize count)))))

(defcheck (:vec-repeat element count)
  (let ((elt (element-hint expected '(:vec))))
    (check-expr element elt)
    (check-expr count :usize)
    (list :vec elt)))

(defcheck (:struct-lit segs fields base &optional targs)
  (multiple-value-bind (adt variant ty) (resolve-adt-path (fold-value-path segs :struct :type) node)
    (unless adt
      (unresolved-path segs)
      (if (cdr segs)
          (rust-error node "cannot find struct or variant `~{~A~^::~}` in this scope" segs)
          (unresolved-name node segs :struct)))
    ;; Pair::<i32> { .. }; or what is wanted here says what a generic struct's fields are
    (loop for syn in targs
          for arg in (cddr ty)
          do (must-unify node arg (resolve-type syn)))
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
  (rust-error node "expected expression, found `}`"))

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
            (cond ((and lo hi) (if inclusive "RangeInclusive" "Range"))
                  (lo "RangeFrom")
                  (hi (if inclusive "RangeToInclusive" "RangeTo"))
                  (t "RangeFull"))
            (not (or lo hi)) (type-string ty))))

(defcheck (:range lo hi inclusive)
  (multiple-value-bind (kind item) (range-kind expected)
    (cond (kind
           ;; where a `Range<T>` is wanted, the range has to be one
           (unless (and lo hi (eq kind (if inclusive :inclusive :range)))
             (rust-error node "mismatched types: expected `~A`, found `~A`"
                         (type-string expected) (written-range-type lo hi inclusive)))
           (check-expr lo item)
           (check-expr hi item)
           (setf (info node :adt) (adt-of expected))
           (prune expected))
          ;; Where a range is gone through as soon as it is written, it is the
          ;; iterator and nothing more: whoever goes through it says so, by
          ;; wanting an iterator (see GONE-THROUGH). So is a range without an
          ;; end, which is never anything else here.
          ((or (null lo) (null hi) (eq (type-head (and expected (prune expected))) :iter))
           (unless lo (rust-error node "a range used as a value needs a starting point"))
           (list :iter (range-item-type lo hi)))
          ;; Anywhere else it is a value of its own, as it is in Rust: a struct
          ;; of the library's with its ends for fields, which can be kept,
          ;; compared, shown and asked about, and is an iterator besides (see
          ;; builtins-ranges.lisp).
          (t
           (let ((ty (written-range-value-type node)))
             (check-expr lo (third ty))
             (check-expr hi (third ty))
             (setf (info node :adt) (adt-of ty))
             ty)))))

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

(defcheck (:cast operand syn)
  (let ((target (resolve-type syn))
        (source (check-expr operand)))
    (defer
      (let ((s (prune source)) (dst (prune target)))
        (cond ((or (and (or (int-type-p s) (float-type-p s)) (or (int-type-p dst) (float-type-p dst)))
                   (and (member s '(:char :bool)) (int-type-p dst))
                   (and (eq s :u8) (eq dst :char))
                   (and (adt-of s) (eq (adt-kind (adt-of s)) :enum) (int-type-p dst)
                        (every #'variant-keyword (adt-variants (adt-of s))))
                   (equal (resolve s) (resolve dst))))
              ;; `vec![] as Vec<&str>`: what nothing else gave a type to is of the
              ;; type it is cast to
              ((and (could-unify s dst) (unify s dst)))
              ;; `&[] as &[u8]`, `Box::new(x) as Box<dyn Trait>`: what the value would
              ;; become of itself, were the other type asked for by name where it is.
              ;; (Once the numbers are of the types they are left with, as here: so
              ;; `&[1, 2] as &[u8]` is a row of i32, and is not cast.)
              ((and (or (ref-type-p dst) (eq (type-head dst) :box))
                    (handler-case (progn (coerce-to operand s dst) t)
                      (rust-compile-error () nil)))
               (setf (info node :cast-how) :coercion))
              (t (rust-error node "cannot cast `~A` as `~A`" (type-string s) (type-string dst))))))
    target))

(defcheck (:try operand)
  (let ((ty (prune (check-expr operand)))
        (ret (and *fn-ret* (prune *fn-ret*))))
    (unless ret (rust-error node "the `?` operator can only be used inside a function"))
    (case (type-head ty)
      (:result
       (let ((target (fresh)))
         (unless (unify ret (list :result (fresh) target))
           (rust-error node "`?` on a `~A` needs the function to return `Result<_, ~A>`, but it returns `~A`"
                       (type-string ty) (type-string (third ty)) (type-string ret)))
         ;; The error is passed on as it is, or converted with `From`. Which
         ;; of the two may only show later: in `text.parse()?` nothing has
         ;; said yet what is being parsed, so what can go wrong is not known.
         (flet ((settle (finally)
                  (let ((from (prune (third ty))) (to (prune target)))
                    (cond ((and (tv-p from) (not finally)) nil)
                          ((could-unify from to) (unify from to))
                          (t
                           (let ((conversion (find-conversion from to)))
                             (unless conversion
                               (rust-error node "`?` couldn't convert the error to `~A`: the trait ~
                                                 `From<~A>` is not implemented for `~:*~:*~A`"
                                           (type-string to) (type-string from)))
                             (setf (info node :conversion) (list conversion (resolve to)))))))))
           (unless (settle nil)
             (defer (settle t)))))
       (setf (info node :kind) :result)
       (second ty))
      (:option
       (unless (unify ret (list :option (fresh)))
         (rust-error node "`?` on an `Option` needs the function to return `Option<_>`, but it returns `~A`"
                     (type-string ret)))
       (setf (info node :kind) :option)
       (second ty))
      (t (rust-error node "the `?` operator can only be applied to `Result` or `Option`, not `~A`"
                     (type-string ty))))))

;;; ------------------------------------------------------------------
;;; Blocks and branches

(defcheck (:block stmts tail)
  (with-scope (check-block-contents stmts tail expected)))

(defun join-types (node types expected)
  "The common type of several branches."
  (cond ((every (lambda (ty) (eq (prune ty) :never)) types) :never)
        (expected expected)
        (t (let ((result nil))
             (dolist (ty types result)
               (let ((ty (prune ty)))
                 (cond ((eq ty :never))
                       ((null result) (setf result ty))
                       ((unify result ty))
                       (t (rust-error node "branches have incompatible types: `~A` and `~A`"
                                      (type-string result) (type-string ty))))))))))

(defun check-branches (node then else expected)
  (cond (else (join-types node (list (check-expr then expected) (check-expr else expected)) expected))
        (t (check-expr then :unit) :unit)))

(defcheck (:if condition then else)
  (check-expr condition :bool)
  (check-branches node then else expected))

(defcheck (:if-let pat scrutinee then else)
  (let ((ty (check-expr scrutinee)))
    (cond (else
           (join-types node
                       (list (with-scope (check-pattern pat ty) (check-expr then expected))
                             (check-expr else expected))
                       expected))
          (t (with-scope (check-pattern pat ty) (check-expr then :unit))
             :unit))))

;;; exhaustiveness: definite omissions only

(defun pattern-heads (pat)
  "The constructors PAT can match at top level: a list of names, or :ANY."
  (case (car pat)
    (:p-wild :any)
    (:p-bind (cond ((info pat :as-path) (pattern-heads (info pat :as-path)))
                   ((fourth (cdr pat)) (pattern-heads (fourth (cdr pat))))
                   (t :any)))
    (:p-ref (pattern-heads (third pat)))
    (:p-or (let ((heads '()))
             (dolist (alt (second pat) heads)
               (let ((h (pattern-heads alt)))
                 (if (eq h :any) (return :any) (setf heads (append h heads)))))))
    (:p-lit (let ((lit (second pat)))
              (and (eq (car lit) :lit-bool) (list (if (second lit) "true" "false")))))
    ((:p-path :p-tuple-struct :p-struct)
     (case (info pat :kind)
       (:variant (list (variant-name (info pat :variant))))
       (:none (list "None")) (:some (list "Some")) (:ok (list "Ok")) (:err (list "Err"))
       ((:struct :unit-struct) :any)
       (t nil)))
    (:p-tuple (if (every (lambda (p) (eq (pattern-heads p) :any)) (second pat)) :any nil))
    (t nil)))

(defun irrefutable-p (pat)
  "Does PAT match every value of its type?"
  (case (car pat)
    ((:p-wild :p-rest) t)
    (:p-bind (cond ((info pat :as-path) (irrefutable-p (info pat :as-path)))
                   ((fourth (cdr pat)) (irrefutable-p (fourth (cdr pat))))
                   (t t)))
    (:p-ref (irrefutable-p (third pat)))
    (:p-tuple (every #'irrefutable-p (second pat)))
    (:p-slice (and (every #'irrefutable-p (second pat))
                   ;; an array has one length; a slice needs `[..]` to match them all
                   (or (info pat :array)
                       (and (info pat :rest) (= (length (second pat)) 1)))))
    (:p-tuple-struct (and (eq (info pat :kind) :struct) (every #'irrefutable-p (third pat))))
    (:p-struct (and (eq (info pat :kind) :struct)
                    (every (lambda (f) (irrefutable-p (second f))) (third pat))))
    (:p-path (eq (info pat :kind) :unit-struct))
    (t nil)))

(defun covered-heads (pat)
  "The constructors PAT covers completely -- every value built with one of
them matches. :ANY if PAT matches everything."
  (if (irrefutable-p pat)
      :any
      (case (car pat)
        (:p-bind (cond ((info pat :as-path) (covered-heads (info pat :as-path)))
                       ((fourth (cdr pat)) (covered-heads (fourth (cdr pat))))))
        (:p-ref (covered-heads (third pat)))
        (:p-or (let ((heads '()))
                 (dolist (alt (second pat) heads)
                   (let ((h (covered-heads alt)))
                     (if (eq h :any) (return :any) (setf heads (append h heads)))))))
        (:p-lit (let ((lit (second pat)))
                  (and (eq (car lit) :lit-bool) (list (if (second lit) "true" "false")))))
        (:p-path (case (info pat :kind)
                   (:variant (list (variant-name (info pat :variant))))
                   (:none (list "None"))))
        (:p-tuple-struct
         (and (every #'irrefutable-p (third pat))
              (case (info pat :kind)
                (:variant (list (variant-name (info pat :variant))))
                (:some (list "Some")) (:ok (list "Ok")) (:err (list "Err")))))
        (:p-struct
         (and (eq (info pat :kind) :variant)
              (every (lambda (f) (irrefutable-p (second f))) (third pat))
              (list (variant-name (info pat :variant)))))
        (t nil))))

(defun slice-lengths (pat)
  "The lengths the slice pattern PAT matches whatever the elements are:
(:exactly n), (:at-least n), or NIL when it also looks at the elements."
  (case (car pat)
    (:p-ref (slice-lengths (third pat)))
    (:p-slice
     (and (every #'irrefutable-p (second pat))
          (if (info pat :rest)
              (list :at-least (1- (length (second pat))))
              (list :exactly (length (second pat))))))))

(defun check-slice-exhaustive (node arms)
  "For a match on a slice: do the arms cover every length?"
  (let ((exact '()) (open nil) (pure t))
    (loop for (pat guard) in arms
          do (let ((lengths (and (not guard) (slice-lengths pat))))
               (case (first lengths)
                 (:exactly (push (second lengths) exact))
                 (:at-least (setf open (if open (min open (second lengths)) (second lengths))))
                 (t (setf pure nil)))))
    (let ((missing (if open
                       (loop for n below open unless (member n exact) collect n)
                       (list (if exact (1+ (reduce #'max exact)) 0)))))
      (cond ((and open (null missing)) (setf (info node :exhaustive) t))
            (pure
             (rust-error node "non-exhaustive patterns: `&[~{~A~^, ~}]` not covered"
                         (append (loop repeat (first missing) collect "_")
                                 (unless open (list "..")))))))))

(defun type-heads (scrutinee-type)
  "The names of the constructors of what a match on a value of
SCRUTINEE-TYPE looks at, where there is a known handful of them: else NIL."
  (let ((ty (peel scrutinee-type)))
    (cond ((eq ty :bool) '("true" "false"))
          ((eq (type-head ty) :option) '("None" "Some"))
          ((eq (type-head ty) :result) '("Ok" "Err"))
          ((and (adt-of ty) (eq (adt-kind (adt-of ty)) :enum))
           (mapcar #'variant-name (adt-variants (adt-of ty)))))))

(defun check-exhaustive (node scrutinee-type arms)
  "Reject a match that certainly misses a case. Also notes, for the code
generator, when the arms provably cover everything."
  (let* ((ty (peel scrutinee-type))
         (all (type-heads scrutinee-type))
         (mentioned '()) (covered '()))
    (loop for (pat guard) in arms
          do (let ((heads (pattern-heads pat)))
               (when (listp heads) (setf mentioned (append heads mentioned)))
               (unless guard
                 (when (eq heads :any) (setf mentioned (append all mentioned)))
                 (let ((full (covered-heads pat)))
                   (cond ((eq full :any)
                          (setf (info node :exhaustive) t)
                          (return-from check-exhaustive))
                         (t (setf covered (append full covered))))))))
    (when (member (type-head ty) '(:slice :vec))
      (check-slice-exhaustive node arms))
    (when all
      (let ((missing (remove-if (lambda (name) (member name mentioned :test #'string=)) all)))
        (when missing
          (rust-error node "non-exhaustive patterns: ~{`~A`~^, ~} not covered" missing)))
      (when (every (lambda (name) (member name covered :test #'string=)) all)
        (setf (info node :exhaustive) t)))))

(defcheck (:match scrutinee arms)
  (let ((ty (check-expr scrutinee)) (types '()))
    (loop for (pat guard body) in arms
          do (with-scope
               (check-pattern pat ty)
               (when guard (check-expr guard :bool))
               (push (check-expr body expected) types)))
    (check-exhaustive node ty arms)
    (join-types node (nreverse types) expected)))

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
                      (iterator-item-type impl))))
                (gone-into (ty)         ; a type of yours with `impl IntoIterator`
                  (let ((impl (into-iterator-impl ty)))
                    (when impl
                      (unify (timpl-self-type impl) ty)
                      (setf (info iter :coerce) (list :into-iter impl))
                      (how :iter)
                      (iterator-item-type impl))))
                (ranged (ty)            ; a `Range<T>` that is a value of its own
                  (multiple-value-bind (kind item) (range-kind ty)
                    (when (and kind (stepped-type-p item))
                      (note-range-struct ty)
                      (setf (info iter :coerce) (list :range-iter ty))
                      (how :iter)
                      item))))
           (loop while (eq (type-head ty) :box) ; Box<dyn Iterator<Item = T>>
                 do (setf ty (prune (second ty))))
           (let ((entries (hash-iteration ty))) ; for (key, value) in &map
             (when entries
               (setf (info iter :coerce) (list :hash-iter ty))
               (how :iter)
               (return-from check-iterable entries)))
           (case (type-head ty)
             (:iter (how :iter) (second ty))
             ((:vec :array :slice) (how :vec) (second ty))
             (:ref
              (let ((inner (prune (third ty))))
                (cond ((member (type-head inner) '(:vec :array :slice))
                       (how (if (second ty) :vec-mut :vec))
                       (list :ref (second ty) (second inner)))
                      ((eq (type-head inner) :iter) (how :iter) (second inner))
                      ((yours inner))
                      ((gone-into ty))  ; impl IntoIterator for &Locker
                      ((and (second ty) (ranged inner))) ; for x in &mut range
                      (t (rust-error iter "`~A` is not an iterator" (type-string ty))))))
             (t (or (yours ty)
                    (gone-into ty)
                    (ranged ty)
                    (rust-error iter "`~A` is not an iterator~:[~;; try `.chars()`~]"
                                (type-string ty) (member (peel ty) '(:str :string))))))))))))

(defcheck (:for pat iter body label)
  (let ((item (check-iterable node iter)))
    (with-scope
      (check-pattern pat item)
      (with-loop (node label :for)
        (check-expr body :unit))))
  :unit)

(defcheck (:labeled-block label body)
  (with-loop (node label :block (fresh))
    (let ((ty (check-expr body expected)))
      (if (zerop (lp-breaks lp))
          ty
          (progn (coerce-to node ty (lp-result lp)) (lp-result lp))))))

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
          (rust-error node "`break` or `continue` outside of a loop"))))

(defcheck (:break label value)
  (let ((lp (find-loop node label)))
    (incf (lp-breaks lp))
    (setf (info node :lp) lp)
    (cond (value
           (unless (lp-result lp)
             (rust-error node "can only `break` with a value inside `loop` or a labeled block"))
           (check-expr value (lp-result lp)))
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
         (x (and expected (peel expected)))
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
      (loop for (pat nil) in params
            for ty in param-types
            do (check-pattern pat ty))
      (let ((*fn-ret* ret-type) (*loops* nil))
        (check-expr body ret-type)))
    (list :fn param-types ret-type)))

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
        (put :kind (string-case kind
                     ("" :display)
                     ("?" (if (getf result :alternate) :pretty-debug :debug))
                     ("x" :hex) ("X" :upper-hex) ("b" :binary) ("o" :octal)
                     ("e" :exp) ("E" :upper-exp)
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
                        (let ((close (position #\} string :start i)))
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

(defun check-format (node args)
  "Check the arguments of a formatting macro; records the pieces for codegen."
  (unless (and args (eq (car (first args)) :lit-str))
    (rust-error node "the format string must be a string literal"))
  (let* ((pieces (parse-format-string (first args) (second (first args))))
         (positional '()) (named '()) (used '()) (next 0))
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
                        path))))
             (counted (count)
               ;; a width or a precision: as written, or (:arg expr) for the
               ;; argument that holds it, which has to be a usize
               (if (consp count)
                   (let ((expr (argument (second count) (third count))))
                     (cond ((member expr used) (must-unify expr :usize (ty-of expr)))
                           (t (check-expr expr :usize)
                              (push expr used)))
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
                                (let ((ty (shown-type ty)))
                                  (case kind
                                    (:display
                                     (unless (displayable-p ty)
                                       (rust-error expr "`~A` doesn't implement `Display`; try ~:[~;`.display()`, or ~]~
                                                         `{:?}` instead"
                                                   (type-string ty) (member ty '(:path :path-buf)))))
                                    ((:debug :pretty-debug) (known-type expr))
                                    ((:hex :upper-hex :binary :octal)
                                     (unless (int-type-p ty)
                                       (rust-error expr "`~A` cannot be formatted as hex, binary or octal"
                                                   (type-string ty))))
                                    ((:exp :upper-exp)
                                     (unless (numeric-type-p ty)
                                       (rust-error expr "`~A` cannot be formatted with `{:e}`" (type-string ty))))))))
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

(defcheck (:macro name args &optional texts)
  (string-case name
    (("println" "print" "eprintln" "eprint")
     (when args (check-format node args))
     :unit)
    ("format" (check-format node args) :string)
    (("write" "writeln")
     ;; write!(f, "...", args): into a Formatter, onto the end of a String, or
     ;; to anything of std::io that is written to, a File or a Vec<u8>
     (unless args (rust-error node "`~A!` needs something to write to" name))
     (let* ((target (peel (check-expr (first args))))
            (text (member target '(:formatter :string))))
       (unless (or text (member "Write" (io-traits-of (settle-bytes target)) :test #'string=))
         (rust-error (first args) "`~A!` writes to a `Formatter`, a `String` or something that ~
                                   implements `io::Write`, not to `~A`"
                     name (type-string target)))
       (setf (info node :io) (not text))
       (when (rest args) (check-format node (rest args)))
       (if text
           (list :result :unit :fmt-error)
           (io-result-type :unit))))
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
     (let* ((left (peel (check-expr (first args))))
            (right (peel (check-expr (second args) nil (comparison-hint left)))))
       (unless (comparable-p left right)
         (rust-error node "mismatched types: cannot compare `~A` with `~A`"
                     (type-string left) (type-string right)))
       (defer (known-type (first args)))
       (when (cddr args)
         (setf (info node :message) (list :macro "format" (cddr args)))
         (check-expr (info node :message))))
     :unit)
    ("vec"
     (let ((elt (element-hint expected '(:vec))))
       (dolist (a args) (check-expr a elt))
       (list :vec elt)))
    ("dbg"
     (if (= (length args) 1)
         (let ((ty (check-expr (first args) nil expected)))
           (defer (known-type (first args)))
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

(defmacro with-inference (&body body)
  `(let ((*tvs* nil) (*deferred* nil) (*before-defaults* nil) (*int-literals* nil) (*loops* nil)
         (*scope* nil) (*macro-ribs* nil) (*or-vars* nil) (*repl-level* nil) (*fn-ret* nil)
         (*self-type* nil)
         (*uses* nil) (*view-infos* nil) (*closure-depth* 0))
     ,@body))

(defun check-fn (item sig)
  (with-inference
    (let* ((plist (cdr item))
           ;; what the type parameters in scope mean in this body
           (*type-env* (append (fsig-env sig) *type-env*))
           (*view-bounds* (view-bounds item)))
      (setf *fn-ret* (fsig-ret sig)
            *self-type* (fsig-self-type sig))
      (when (fsig-self-kind sig)
        (setf (info item :self-var) (bind-var "self" (first (fsig-all-params sig)) t
                                              (getf plist :self-hygiene))))
      (loop for (pat nil) in (getf plist :params)
            for ty in (fsig-params sig)
            do (check-pattern pat ty))
      (check-expr (getf plist :body) *fn-ret*)
      (finish-inference)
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
                  (append (ldiff (car *move-errors*) moved) before))))))))

(defun check-global (gvar &optional self-type)
  (with-inference
    (setf *self-type* self-type)
    (check-expr (gvar-value gvar)
                (if (gvar-local gvar) (third (gvar-type gvar)) (gvar-type gvar)))
    (finish-inference)
    (check-moves (gvar-value gvar))
    (check-borrows (gvar-value gvar) :global t)))

(defun check-repl (stmts tail)
  "Check statements typed at the rust> prompt. Returns (values type new-vars
moves): MOVES is what running them does to what the prompt's variables hold,
for CHECK-MOVES-IN-STATEMENTS to know of next time."
  (with-inference
    (let ((*repl-level* :top) (*new-repl-vars* nil))
      (let ((ty (check-block-contents stmts tail nil)))
        (finish-inference)
        (let ((moves (check-moves-in-statements stmts tail)))
          (values (if tail (known-type tail ty) ty) *new-repl-vars* moves))))))
