;;;; gen-expr.lisp -- compiling expressions

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Literals and paths

(defgen (:lit-int value suffix) value)
(defgen (:lit-float value suffix)
  (coerce value (if (eq (final-float (ty-of node)) :f32) 'single-float 'double-float)))
(defgen (:lit-bool value) value)
(defgen (:lit-char value) value)
(defgen (:lit-str value) value)
(defgen (:lit-bytes value) `(quote ,value))

(defun global-form (g)
  "A form for the value of the const or static G."
  (pushnew g *referenced-globals*)
  (cond ((and (eq (gvar-kind g) :const) (not (copy-type-p (gvar-type g))))
         ;; every use of a `const` is a fresh value
         (clone-form (gvar-sym g) (gvar-type g)))
        ;; a number is read as one of its type: the variable is a special one,
        ;; which may be given anything, and the Lisp compiler knows no more of it
        ((number-type (gvar-type g)) `(the ,(number-type (gvar-type g)) ,(gvar-sym g)))
        (t (gvar-sym g))))

(defgen (:path segs targs &optional type-targs)
  (let ((var (info node :var)))
    (if var
        (let ((path (list var)))
          (unless *in-place* (note-path path))
          (or (captured path)           ; the closure being written took it
              (var-ref var)))
        (ecase (info node :kind)
          (:none :none)
          (:global (global-form (info node :gvar)))
          ;; (a global that is given a function has to wait for it, as one that calls it)
          (:fn (setf *calls-functions* t)
           `(function ,(fsig-sym (info node :fsig))))
          (:unit-struct `(,(adt-ctor (info node :adt))))
          (:struct-fn `(function ,(adt-ctor (info node :adt))))
          (:variant (variant-keyword (info node :variant)))
          (:variant-fn `(function ,(variant-ctor (info node :variant))))
          (:ctor-fn (ecase (info node :ctor) (:some '#'some) (:ok '#'ok) (:err '#'err)))
          (:literal (info node :value))
          (:builtin-fn
           (let* ((bm (info node :bm))
                  (vars (loop repeat (length (bm-params bm)) collect (gensym "X"))))
             `(lambda ,vars ,(apply (bm-emit bm) vars))))))))

;;; ------------------------------------------------------------------
;;; Calls

(defun from-lisp (form ty)
  "Wrap FORM, which calls into Lisp, so its result is checked (and where
harmless, converted) to be a value of the Rust type TY."
  (let ((ty (prune ty)))
    (cond ((eq ty :unit) `(progn ,form nil))
          ((eq ty :never) form)
          ((eq ty :bool) `(and ,form t))
          ((eq ty :string) `(to-string (lisp-value ,form 'string "String")))
          ((or (eq (type-head ty) :vec) (queue-type-p ty)) ; a list will do, or any vector
           `(vec-from (lisp-value ,form 'sequence ,(type-string ty))))
          ((heap-type-p ty)             ; and is made a heap of, whatever order it came in
           `(heap-from (vec-from (lisp-value ,form 'sequence ,(type-string ty)))))
          ((float-type-p ty)
           `(lisp-value (let ((v ,form)) (if (realp v) (float v ,(float-zero ty)) v))
                        ',(cl-type ty) ,(type-string ty)))
          (t `(lisp-value ,form ',(cl-type ty) ,(type-string ty))))))

(defgen (:call callee args)
  (if (eq (info node :call) :rewrite)
      (gen-forward (info node :rewrite))
      (let ((arg-forms (mapcar #'gen-value args)))
        (ecase (info node :call)
          (:fn (let ((sig (info node :fsig)))
                 (setf *calls-functions* t)
                 (if (eq (fsig-kind sig) :extern)
                     (from-lisp `(,(fsig-sym sig) ,@arg-forms) (fsig-ret sig))
                     `(,(fsig-sym sig) ,@arg-forms))))
          (:funcall
           (if (consumed-callee-p callee)
               ;; an FnOnce: the call is the end of the closure, and of what it owned
               (let ((f (gensym "F")))
                 `(let ((,f ,(gen-value callee)))
                    (unwind-protect (funcall ,f ,@arg-forms)
                      (drop-value ,f))))
               `(funcall ,(operand callee) ,@arg-forms)))
          (:some `(some ,@arg-forms))
          (:ok `(ok ,@arg-forms))
          (:err `(err ,@arg-forms))
          (:variant `(,(variant-ctor (info node :variant)) ,@arg-forms))
          (:struct `(,(adt-ctor (info node :adt)) ,@arg-forms))
          (:builtin (with-closures-dropped node (info node :bm) args arg-forms
                      (lambda (forms) (apply (bm-emit (info node :bm)) forms))))))))

(defun consumed-callee-p (callee)
  "Is CALLEE, the function of a call, a closure that the call uses up?"
  (and (drops-in-use-p)
       (place-expr-p callee)
       (or (fn-once-type-p (ty-of callee))
           (let ((var (and (eq (car callee) :path) (info callee :var))))
             (and var (var-once var))))))

(defun with-closures-dropped (node bm args arg-forms call)
  "The form of NODE, a call to BM, which is something of the library's: CALL
makes it from the forms of its arguments. A closure written among ARGS for
the library to call, and which owns what it captured, is dropped when the
call is over, for the library will not do it; unless the result is an
iterator, which goes on calling the closure, or BM keeps what it is given, as
`thread::spawn` does, for the thread to drop."
  (let ((bindings '()) (forms '()))
    (loop for arg in args
          for form in arg-forms
          for spec in (bm-params bm)
          do (cond ((and (eq (car arg) :closure) (info arg :owning)
                         (consp spec) (eq (car spec) :fn)) ; (not `Box::new(|| ..)`, which keeps it)
                    (let ((closure (gensym "CLOSURE")))
                      (push (list closure form) bindings)
                      (push closure forms)))
                   (t (push form forms))))
    (if (or (null bindings) (bm-keeps bm) (eq (type-head (prune (ty-of node))) :iter))
        (funcall call arg-forms)
        `(let ,(reverse bindings)
           (unwind-protect ,(funcall call (reverse forms))
             ,@(mapcar (lambda (binding) `(drop-value ,(first binding))) (reverse bindings)))))))

(defun gen-receiver (recv self-kind self-type)
  "The form passed as `self`."
  (let ((recv-type (prune (ty-of recv)))
        ;; a method of the Rc itself, `rc.clone()`, is given the Rc
        (to-rc (and self-type (rc-inner (prune self-type)) t)))
    (ecase self-kind
      (:ref (values (deref-all (gen recv) recv-type to-rc)))
      (:value
       (multiple-value-bind (form inner)
           ;; taken by value, the receiver is the method's now, unless it is
           ;; reached through a reference, an Rc or a guard (and so is a copy
           ;; of what is there)
           (deref-all (if (or (ref-type-p recv-type) (guard-inner recv-type)
                              (and (rc-inner recv-type) (not to-rc)))
                          (gen recv)
                          (gen-value recv))
                      recv-type to-rc)
         (if (and (needs-copy-p inner) (or (place-expr-p recv) (ref-type-p recv-type)))
             `(copy-value ,form)
             form)))
      (:mut
       (cond ((container-type-p self-type) (values (deref-all (gen recv) recv-type)))
             ((locative-ref-p recv-type) (gen recv))
             ((guard-layer-p recv-type) (guarded-locative (gen recv) recv-type))
             (t (gen-locative recv)))))))

(defun range-contains-form (range item)
  "`(lo..hi).contains(&x)`: the ends are worked out first, then x."
  (destructuring-bind (lo hi inclusive) (cdr range)
    (multiple-value-bind (item-form ty) (deref-all (gen item) (ty-of item))
      (let ((low (gensym "LOW")) (high (gensym "HIGH")) (x (gensym "X")))
        `(let* (,@(when lo `((,low ,(operand lo))))
                ,@(when hi `((,high ,(operand hi))))
                (,x ,item-form))
           (declare (ignorable ,x))
           (and ,@(when lo (list (compare-values :le low x ty)))
                ,@(when hi (list (compare-values (if inclusive :le :lt) x high ty)))))))))

(defgen (:method-call recv name targs args)
  (if (info node :range-contains)
      (range-contains-form recv (first args))
      (let* ((callee (info node :callee))
             (recv-form (gen-receiver recv (info node :self-kind) (info node :self-type)))
             (arg-forms (mapcar #'gen-value args)))
        (when (or (mentions-float-p (ty-of recv)) (mentions-float-p (ty-of node)))
          (setf *uses-floats* t))
        (cond ((fsig-p callee)
               (setf *calls-functions* t)
               `(,(fsig-sym callee) ,recv-form ,@arg-forms))
              (t (with-closures-dropped node callee args arg-forms
                   (lambda (forms) (apply (bm-emit callee) recv-form forms))))))))

;;; ------------------------------------------------------------------
;;; Fields, indexing, references

(defgen (:field base name) (place-form node))

(defgen (:index base index)
  (cond ((info node :sliced-by)         ; by a `Range<usize>` that is a value of its own
         (sliced-by-range-form (deref-all (gen base) (ty-of base))
                               (deref-all (gen index) (ty-of index))
                               (info node :sliced-by)
                               (eq (info node :slice) :str)))
        ((info node :slice)
         (destructuring-bind (lo hi inclusive) (cdr index)
           `(,(if (eq (info node :slice) :str) 'str-slice 'slice)
             ,(deref-all (gen base) (ty-of base))
             ,(and lo (gen lo)) ,(and hi (gen hi)) ,@(when inclusive '(t)))))
        (t (place-form node))))

(defgen (:ref mut operand)
  (if (and mut (locative-ref-p (ty-of node)))
      (gen-locative operand)
      (gen operand)))

;;; ------------------------------------------------------------------
;;; Operators

(defun shift-count (count ty)
  "The form COUNT, for how far an integer of the type TY is shifted. Where
overflow is not checked for, a count of the type's width or more goes round,
as rustc has it: in an i32, 1 << 33 is 1 << 1."
  (let ((most (1- (int-bits ty))))
    (cond (*overflow-checks* count)
          ((integerp count) (logand count most))
          (t `(logand ,count ,most)))))

(defun arith-form (op ty a b)
  (let ((ty (prune ty)))
    (cond ((float-type-p ty)
           (let ((fn (ecase op (:add '+) (:sub '-) (:mul '*) (:div '/) (:rem 'float-rem))))
             (cond ((and (floatp a) (floatp b))
                    ;; Fold literals here, under Rust's rules. Left to itself the
                    ;; Lisp compiler reasons about 0.0/0.0 as if NaN did not exist.
                    (with-rust-floats (funcall fn a b)))
                   (t (setf *uses-floats* t)
                      `(,fn ,a ,b)))))
          ((eq ty :bool)
           (ecase op
             (:bit-and `(and ,a ,b))
             (:bit-or `(or ,a ,b))
             (:bit-xor `(not (eq ,a ,b)))))
          (t
           (ecase op
             ((:add :sub :mul)
              (if *overflow-checks*
                  `(,(int-op ty (ecase op (:add "+") (:sub "-") (:mul "*"))) ,a ,b)
                  (wrap-form ty `(,(ecase op (:add '+) (:sub '-) (:mul '*)) ,a ,b))))
             (:div `(,(int-op ty "/") ,a ,b))
             (:rem `(,(int-op ty "-REM") ,a ,b))
             (:bit-and `(logand ,a ,b))
             (:bit-or `(logior ,a ,b))
             (:bit-xor `(logxor ,a ,b))
             (:shl `(,(int-op ty "<<") ,a ,(shift-count b ty)))
             (:shr `(,(int-op ty ">>") ,a ,(shift-count b ty))))))))

(defun compare-form (op lhs rhs)
  (compare-values op (operand lhs) (operand rhs) (peel (ty-of lhs))))

(defun compare-values (op a b ty)
  "A form comparing the values of the forms A and B, both of the type TY."
  (progn
    (flet ((pick (&rest names) (nth (position op '(:eq :ne :lt :gt :le :ge)) names)))
      (cond ((numeric-type-p ty)
             (when (float-type-p (prune ty)) (setf *uses-floats* t))
             `(,(pick '= '/= '< '> '<= '>=) ,a ,b))
            ((eq ty :char)
             `(,(pick 'char= 'char/= 'char< 'char> 'char<= 'char>=) ,a ,b))
            ((and (member ty '(:str :string)) (member op '(:eq :ne)))
             (if (eq op :eq) `(string= ,a ,b) `(not (string= ,a ,b))))
            ((and (eq ty :bool) (member op '(:eq :ne)))
             (if (eq op :eq) `(eq ,a ,b) `(not (eq ,a ,b))))
            ((and (member op '(:eq :ne)) (adt-of ty)
                  (every #'variant-keyword (adt-variants (adt-of ty)))
                  (adt-variants (adt-of ty)))
             (if (eq op :eq) `(eq ,a ,b) `(not (eq ,a ,b))))
            ((and (adt-of ty) (eq (adt-kind (adt-of ty)) :enum) (not (member op '(:eq :ne))))
             ;; #[derive(PartialOrd)]: variants rank in the order they were declared
             (let ((order `(enum-compare ',(adt-sym (adt-of ty)) ,a ,b)))
               (ecase op
                 (:lt `(minusp ,order))
                 (:gt `(plusp ,order))
                 (:le `(not (plusp ,order)))
                 (:ge `(not (minusp ,order))))))
            (t (ecase op
                 (:eq `(rust-equal ,a ,b))
                 (:ne `(not (rust-equal ,a ,b)))
                 (:lt `(minusp (rust-compare ,a ,b)))
                 (:gt `(plusp (rust-compare ,a ,b)))
                 (:le `(not (plusp (rust-compare ,a ,b))))
                 (:ge `(not (minusp (rust-compare ,a ,b))))))))))

(defun owned-operand (node)
  "NODE's value, handed to a function that takes it by value: any references
looked through, and copied where Rust would copy."
  (gen-receiver node :value nil))

(defun operator-operands (method &rest nodes)
  "The values of NODES, the operands of an operator that METHOD answers for:
each is handed over by value, unless what the method takes there is a
reference, as in `impl Add<&Grid> for &Grid`."
  (loop for node in nodes
        for takes in (fsig-all-params method)
        collect (if (ref-type-p (prune takes))
                    (gen-receiver node :ref nil)
                    (owned-operand node))))

(defgen (:binary op lhs rhs)
  (let ((method (info node :op-method))
        (comparison (info node :cmp-method)))
    (cond
      (method                           ; your `impl Add<R> for L`
       (apply #'call-form method (operator-operands method lhs rhs)))
      (comparison                       ; your `impl PartialEq`, `impl PartialOrd`
       (let ((call (call-form comparison (operand lhs) (operand rhs))))
         (ecase op
           (:eq call)
           (:ne `(not ,call))
           ((:lt :gt :le :ge) `(ordering-test ,op ,call)))))
      (t
       (case op
         ;; (each side is over, and what it made dropped, before the next)
         (:and `(and ,(with-temps (gen lhs)) ,(with-temps (gen rhs))))
         (:or `(or ,(with-temps (gen lhs)) ,(with-temps (gen rhs))))
         ((:eq :ne :lt :gt :le :ge) (compare-form op lhs rhs))
         (t (case (if (info node :library-op) :library (info node :op))
              ;; a Duration or an Instant: see TIME-OPERATOR
              (:library `(,(info node :library-op) ,(operand lhs) ,(operand rhs)))
              (:concat `(str-concat ,(gen lhs) ,(operand rhs)))
              ((nil) (arith-form op (ty-of node) (operand lhs) (operand rhs)))
              ;; two HashSets, or two BTreeSets: a new one, of clones
              (t `(,(collector-of (ty-of node))
                   (iter-cloned (,(info node :op) ,(operand lhs) ,(operand rhs))
                                ,@(clone-how (third (prune (ty-of node))))))))))))))

(defun negate-form (ty x)
  "`-x`, where the form X computes a number of the type TY."
  (let ((ty (prune ty)))
    (cond ((float-type-p ty) (if (realp x) (- x) `(- ,x)))
          ((integerp x) (- x))
          (*overflow-checks* `(,(int-op ty "-NEG") ,x))
          (t (wrap-form ty `(- ,x))))))

(defun not-form (ty x)
  "`!x`, where the form X computes a bool or an integer of the type TY."
  (let ((ty (prune ty)))
    (cond ((eq ty :bool) `(not ,x))
          ((int-signed-p ty) `(lognot ,x))
          (t `(ldb (byte ,(int-bits ty) 0) (lognot ,x))))))

(defgen (:unary op operand)
  (if (info node :op-method)            ; your `impl Neg`, `impl Not`
      (apply #'call-form (info node :op-method) (operator-operands (info node :op-method) operand))
      (ecase op
        (:neg (negate-form (ty-of node) (operand operand)))
        (:not (not-form (ty-of node) (operand operand)))
        (:deref (place-form node)))))

(defun value-first (value assign)
  "The form that ASSIGN makes of a form for the value of an assignment, VALUE
having been evaluated before anything in it: Rust works out the value of an
assignment, and then the place that the value goes to."
  (if (simple-form-p value)
      (funcall assign value)
      (let ((new (gensym "NEW")))
        `(let ((,new ,value)) ,(funcall assign new)))))

(defgen (:assign lhs rhs)
  (cond ((info node :discard) (gen rhs))
        ((and (eq (car lhs) :unary) (eq (second lhs) :deref)
              (let ((inner (prune (ty-of (third lhs)))))
                (and (ref-type-p inner) (not (locative-ref-p inner)))))
         ;; *r = value, where r refers to a heap object: overwrite it in place
         (value-first (gen-value rhs)
                      (lambda (new) (assign-into-form (gen (third lhs)) new (ty-of lhs)))))
        ((and (eq (car lhs) :index) (info lhs :index-mut-impl) (container-type-p (ty-of lhs)))
         ;; x[i] = value, where `index_mut` hands back a heap object
         (value-first (gen-value rhs)
                      (lambda (new) (assign-into-form (place-form lhs) new (ty-of lhs)))))
        ((needs-drop-p (ty-of lhs))
         ;; what was there is dropped. (The new value first: `x = f(x)` moves
         ;; out of the place, and then there is nothing in it to drop.)
         (let ((new (gensym "NEW")))
           `(let ((,new ,(gen-value rhs)))
              ,(drop-form `(shiftf ,(place-form lhs) ,new) (ty-of lhs)))))
        (t (value-first (gen-value rhs)
                        (lambda (new)
                          (let ((place (place-form lhs)))
                            (if (symbolp place) `(setq ,place ,new) `(setf ,place ,new))))))))

(defun assign-into-form (target value type)
  "The form that overwrites the heap object computed by TARGET, of the type
TYPE, with VALUE. What it held is dropped first, if it has to be."
  (if (needs-drop-p type)
      (let ((object (gensym "TARGET")) (new (gensym "NEW")))
        `(let ((,object ,target) (,new ,value))
           ,(drop-form object type)
           (assign-into ,object ,new)))
      `(assign-into ,target ,value)))

(defgen (:op-assign op lhs rhs)
  (let ((method (info node :op-method)))
    (cond (method                       ; your `impl AddAssign`
           (call-form method (gen-receiver lhs :mut (fsig-self-type method))
                      (if (ref-type-p (prune (first (fsig-params method))))
                          (gen-receiver rhs :ref nil)
                          (owned-operand rhs))))
          ((or (eq (info node :op) :concat) (info node :library-op))
           ;; `+=` that the library gives a meaning to: the place, then what is added
           (multiple-value-bind (bindings place) (gen-place lhs t)
             (with-bindings bindings
               (if (eq (info node :op) :concat)
                   `(push-str ,place ,(operand rhs))
                   `(,(if (symbolp place) 'setq 'setf) ,place
                     (,(info node :library-op) ,place ,(operand rhs)))))))
          (t                            ; on numbers: what is added, then the place
           (value-first (operand rhs)
                        (lambda (by)
                          (multiple-value-bind (bindings place) (gen-place lhs t)
                            (with-bindings bindings
                              `(,(if (symbolp place) 'setq 'setf) ,place
                                ,(arith-form op (ty-of lhs) place by))))))))))

(defgen (:cast operand syn)
  (if (eq (info node :cast-how) :coercion)
      (gen-value operand)               ; the value itself, passed on as what it was coerced to
      (let ((from (prune (ty-of operand))) (to (prune (ty-of node))) (x (gen operand)))
        (flet ((fit (form lo hi)
                 ;; FORM is an integer in [lo, hi]: wrap it into TO unless it always fits
                 (if (and (<= (int-min to) lo) (<= hi (int-max to))) form (wrap-form to form))))
          (cond ((equal (resolve from) (resolve to)) x)
                ((and (int-type-p from) (int-type-p to)) (fit x (int-min from) (int-max from)))
                ((and (int-type-p from) (float-type-p to)) `(float ,x ,(float-zero to)))
                ((and (float-type-p from) (int-type-p to))
                 (setf *uses-floats* t)
                 `(float-to-int ,x ,(int-bits to) ,(int-signed-p to)))
                ((float-type-p from)
                 (setf *uses-floats* t)
                 `(coerce ,x ',(cl-type to)))
                ((eq from :char) (fit `(char-code ,x) 0 #x10FFFF))
                ((eq from :bool) `(if ,x 1 0))
                ((eq to :char) `(code-char ,x))
                (t (let ((variants (adt-variants (adt-of from))))
                     (fit `(ecase ,x ,@(mapcar (lambda (v) (list (variant-keyword v) (variant-disc v)))
                                                variants))
                          (reduce #'min variants :key #'variant-disc)
                          (reduce #'max variants :key #'variant-disc)))))))))

(defgen (:try operand)
  (let ((r (gensym "R")))
    (setf *fn-block-used* t)
    (ecase (info node :kind)
      (:result
       (let ((conversion (info node :conversion)))
         `(let ((,r ,(gen-value operand)))
            (if (ok-p ,r)
                (ok-value ,r)
                (return-from ,*fn-block*
                  ,(if conversion
                       `(err ,(conversion-form (first conversion) `(err-value ,r) (second conversion)))
                       r))))))
      (:option `(let ((,r ,(gen-value operand)))
                  (if (some-p ,r) (some-value ,r) (return-from ,*fn-block* :none)))))))

;;; ------------------------------------------------------------------
;;; Aggregates

(defgen (:tuple elements)
  (and elements `(vector ,@(mapcar #'gen-value elements))))

(defgen (:array elements) `(vector ,@(mapcar #'gen-value elements)))
(defun repeated-form (function element count)
  "[x; n], or vec![x; n]: x and clones of it. Where n is nought, nothing takes
x, and it is dropped."
  (let* ((type (ty-of element))
         (drop (drop-descriptor type))
         (clone (clone-how type)))
    `(,function ,(gen-value element) ,count
                ,@(cond (clone `(',drop ,@clone))
                        (drop `(',drop))))))

(defgen (:array-repeat element count) (repeated-form 'array-repeat element (info node :length)))
(defgen (:vec-repeat element count) (repeated-form 'vec-repeat element (gen count)))

(defgen (:range lo hi inclusive)
  (cond ((info node :adt)               ; a `Range<T>` of its own: see builtins-ranges.lisp
         `(,(adt-ctor (info node :adt)) ,(gen-value lo) ,(gen-value hi) ,@(when inclusive '(nil))))
        ((eq (info node :bounds) :keys) ; keys for BTreeMap::range: see SORTED-BOUNDS
         `(list ,(and lo t) ,(and lo (gen-value lo)) ,(and hi t) ,(and hi (gen-value hi))
                ,(and inclusive t)))
        ((info node :bounds)            ; indices for drain(): see SLICE-RANGE
         (if inclusive
             `(list ,(and lo (gen lo)) ,(gen hi))
             `(cons ,(and lo (gen lo)) ,(and hi (gen hi)))))
        ((eq (prune (second (prune (ty-of node)))) :char)
         `(char-range-iter ,(gen lo) ,(and hi (gen hi)) ,inclusive))
        ((null hi) `(range-from-iter ,(gen lo)))
        (inclusive `(range-iter ,(gen lo) (1+ ,(gen hi))))
        (t `(range-iter ,(gen lo) ,(gen hi)))))

(defgen (:struct-lit segs fields base &optional targs)
  (let* ((adt (info node :adt))
         (variant (info node :variant))
         (defs (if variant (variant-fields variant) (adt-fields adt)))
         (ctor (if variant (variant-ctor variant) (adt-ctor adt)))
         (values (loop for (name value) in fields collect (cons name (gen-value value)))))
    (flet ((value-of (def alist) (cdr (assoc (field-name def) alist :test #'string=))))
      (if (and (null base)
               (or (every (lambda (v) (simple-form-p (cdr v))) values)
                   (equal (mapcar #'car values) (mapcar #'field-name defs))))
          `(,ctor ,@(mapcar (lambda (def) (value-of def values)) defs))
          ;; evaluate in source order, then build
          (let ((temps (mapcar (lambda (v) (cons (car v) (gensym (string-upcase (car v))))) values))
                (base-tmp (gensym "BASE")))
            `(let (,@(mapcar (lambda (v tmp) (list (cdr tmp) (cdr v))) values temps)
                   ,@(when base `((,base-tmp ,(gen base)))))
               (,ctor ,@(mapcar (lambda (def)
                                  (or (value-of def temps)
                                      ;; `..base`: the rest is moved out of the base,
                                      ;; which keeps what was not wanted of it
                                      (let ((form `(,(field-accessor def) ,base-tmp))
                                            (ty (field-type def))
                                            (path (and base (place-path base))))
                                        (when (and path (not (copy-type-p ty)))
                                          (note-path (append path (list def)) :move))
                                        (cond ((maybe-owning-p ty)
                                               `(take-if-owning ,form ,(needs-copy-p ty)))
                                              ((needs-copy-p ty) `(copy-value ,form))
                                              ((needs-drop-p ty) `(shiftf ,form '%moved))
                                              (t form)))))
                                defs))))))))

;;; ------------------------------------------------------------------
;;; Control flow

(defgen (:block stmts tail) (progn-form (gen-body stmts tail)))

(defun clause-forms (node) (or (body-forms node) (list nil)))

(defgen (:if condition then else)
  (let ((clauses (list (cons (with-temps (gen condition)) then))) (rest else))
    ;; an else-if chain becomes one COND
    (loop while (and rest (eq (car rest) :if))
          do (push (cons (with-temps (gen (second rest))) (third rest)) clauses)
             (setf rest (fourth rest)))
    (setf clauses (nreverse clauses))
    (cond ((and (null (cdr clauses)) (null rest))
           `(when ,(car (first clauses)) ,@(body-forms then)))
          ((null (cdr clauses))
           `(if ,(car (first clauses))
                ,(progn-form (body-forms then))
                ,(progn-form (body-forms rest))))
          (t `(cond ,@(mapcar (lambda (c) `(,(car c) ,@(clause-forms (cdr c)))) clauses)
                    ,@(when rest `((t ,@(clause-forms rest)))))))))

(defun guarded-test (tests bindings guard)
  (and-form (if guard
                (append tests (list (progn-form (bind-forms bindings (list (with-temps (gen guard)))))))
                tests)))

(defgen (:if-let pat scrutinee then else)
  (call-with-scrutinee scrutinee
    (lambda (m)
      (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
        (let ((then-forms (bind-forms bindings (body-forms then) :owning t)))
          (if else
              `(if ,(and-form tests) ,(progn-form then-forms) ,(progn-form (body-forms else)))
              `(when ,(and-form tests) ,@then-forms)))))
    (binds-whole-p pat)))

(defun case-keys (pat)
  "If PAT matches by EQL against constants: the list of them. T for a
catch-all. Otherwise :NO."
  (case (car pat)
    (:p-wild t)
    (:p-lit (let ((value (gen (second pat))))
              (if (or (integerp value) (characterp value)) (list value) :no)))
    (:p-path (case (info pat :kind)
               (:variant (list (variant-keyword (info pat :variant))))
               (:none (list :none))
               (t :no)))
    (:p-bind (if (info pat :as-path) (case-keys (info pat :as-path)) :no))
    (:p-or (let ((keys '()))
             (dolist (alt (second pat) keys)
               (let ((k (case-keys alt)))
                 (if (listp k) (setf keys (append keys k)) (return :no))))))
    (t :no)))

(defgen (:match scrutinee arms)
  (call-with-scrutinee scrutinee
    (lambda (m)
      (let ((keys (mapcar (lambda (arm) (if (second arm) :no (case-keys (first arm)))) arms))
            (exhaustive (info node :exhaustive)))
        (if (and (cdr arms) (not (member :no keys)) (not (member t (butlast keys))))
            ;; all constants: a CASE
            (let ((clauses (loop for (nil nil body) in arms
                                 for k in keys
                                 ;; (case x (:a ..)) reads better than (case x ((:a) ..)),
                                 ;; but a bare NIL, T or OTHERWISE key means something else
                                 collect `(,(if (and (consp k) (null (cdr k))
                                                     (not (member (first k) '(nil t otherwise))))
                                                (first k)
                                                k)
                                           ,@(clause-forms body))))
                  (subject (deref-all m (ty-of scrutinee))))
              (cond ((eq (car (last keys)) t) `(case ,subject ,@clauses))
                    (exhaustive `(ecase ,subject ,@clauses))
                    (t `(case ,subject ,@clauses (t (match-failed))))))
            (let ((exhausted nil) (last-arm (car (last arms))))
              (tidy-cond
               `(cond ,@(loop for arm in arms
                             collect
                             (destructuring-bind (pat guard body) arm
                               (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
                                 (when (and (null tests) (null guard)) (setf exhausted t))
                                 ;; when the arms cover every case, the last needs no test
                                 (when (and exhaustive (eq arm last-arm) (null guard))
                                   (setf tests nil exhausted t))
                                 `(,(guarded-test tests bindings guard)
                                   ,@(bind-forms bindings (clause-forms body) :owning t)))))
                     ,@(unless exhausted '((t (match-failed))))))))))
    (cl:some (lambda (arm) (binds-whole-p (first arm))) arms)))

(defun tidy-cond (form)
  "(cond (t x)) is x, and a two-way COND with single-form branches is an IF."
  (let ((clauses (cdr form)))
    (cond ((and (null (cdr clauses)) (eq (car (first clauses)) t))
           (progn-form (cdr (first clauses))))
          ((and (= (length clauses) 2)
                (eq (car (second clauses)) t)
                (= (length (first clauses)) 2)
                (= (length (second clauses)) 2))
           `(if ,(car (first clauses)) ,(second (first clauses)) ,(second (second clauses))))
          (t form))))

(defgen (:matches scrutinee pat guard)
  (call-with-scrutinee scrutinee
    (lambda (m)
      (multiple-value-bind (tests bindings) (compile-pattern pat m)
        (guarded-test tests bindings guard)))))

;;; loops

(defstruct (lp-names (:constructor make-lp-names (break continue)))
  break continue break-used continue-used)

(defun names-of (lp)
  (or (cdr (assoc lp *lp-names*))
      (let ((names (make-lp-names (make-symbol (if (lp-label lp) (string-upcase (lp-label lp)) "BREAK"))
                                  (make-symbol "CONTINUE"))))
        (push (cons lp names) *lp-names*)
        names)))

(defun loop-forms (forms)
  "FORMS as the body of a LOOP, which takes compound forms only."
  (or (mapcar (lambda (f) (if (consp f) f `(progn ,f))) forms) '((progn))))

(defun gen-loop (node body-thunk make-loop)
  "BODY-THUNK returns the body forms; MAKE-LOOP wraps them in a looping form
that establishes a NIL block."
  (let* ((lp (info node :lp))
         (names (names-of lp))
         (forms (let ((*gen-loops* (cons lp *gen-loops*))) (funcall body-thunk))))
    (when (lp-names-continue-used names)
      (setf forms `((block ,(lp-names-continue names) ,@forms))))
    (let ((form (funcall make-loop (loop-forms forms))))
      (if (lp-names-break-used names)
          `(block ,(lp-names-break names) ,form)
          form))))

(defgen (:loop body label)
  (gen-loop node (lambda () (body-forms body)) (lambda (forms) `(loop ,@forms))))

(defgen (:while condition body label)
  (gen-loop node (lambda () (body-forms body))
            (lambda (forms) `(loop while ,(with-temps (gen condition)) do ,@forms))))

(defgen (:while-let pat scrutinee body label)
  (gen-loop node (lambda () (body-forms body))
            (lambda (forms)
              ;; each turn is a statement of its own: what `stack.pop()` made
              ;; and the pattern did not take is dropped before the next
              `(loop ,(with-temps
                        (call-with-scrutinee scrutinee
                          (lambda (m)
                            (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
                              `(if ,(and-form tests)
                                   ,(progn-form (bind-forms bindings forms :owning t))
                                   (return))))
                          (binds-whole-p pat)))))))

(defgen (:for pat iter body label)
  (multiple-value-bind (var wrap) (gen-parameter pat)
    ;; A number that a Vec or an iterator hands out is declared to be one, as
    ;; a `let` declares its own. (What counts through a range needs no telling:
    ;; the Lisp compiler works its type out from where it starts and ends.)
    (let ((type (and (simple-binding-p pat) (number-type (var-type (info pat :var))))))
      ;; LOOP steps one binding; a closure made in the body must capture its own
      (when (and (simple-binding-p pat) (contains-closure-p body))
        (let* ((inner var)
               (previous wrap)
               ;; (and it is that one, which the body sees, that is declared)
               (declared (and type `((declare (type ,type ,inner))))))
          (setf type nil
                var (make-symbol (symbol-name inner))
                wrap (let ((outer var))
                       (lambda (forms)
                         `((let ((,inner ,outer)) ,@declared ,@(funcall previous forms))))))))
      (gen-loop node (lambda () (funcall wrap (body-forms body)))
                (lambda (forms)
                  (ecase (info node :iter)
                    (:range
                     (destructuring-bind (lo hi inclusive) (cdr iter)
                       `(loop for ,var from ,(gen lo)
                              ,@(cond ((null hi) nil)
                                      (inclusive `(to ,(gen hi)))
                                      (t `(below ,(gen hi))))
                              do ,@forms)))
                    (:vec (if (needs-drop-p (ty-of pat))
                              ;; `for x in v`: each turn takes one out of the Vec,
                              ;; and what a `break` leaves there is dropped with it
                              (let ((items (gensym "ITEMS")) (i (gensym "I")))
                                `(let ((,items ,(deref-all (gen-value iter) (ty-of iter))))
                                   (unwind-protect
                                        (loop for ,i from 0 below (length ,items)
                                              do (let ((,var (shiftf (aref ,items ,i) '%moved)))
                                                   ,@forms))
                                     ,(drop-form items (list :vec (ty-of pat))))))
                              `(loop for ,var ,@(when type `(of-type ,type))
                                     across ,(deref-all (gen iter) (ty-of iter))
                                     do ,@forms)))
                    (:vec-mut
                     (multiple-value-bind (vector inner) (deref-all (gen iter) (ty-of iter))
                       (if (container-type-p (second inner))
                           `(loop for ,var across ,vector do ,@forms)
                           `(do-iter (,var (vec-iter-mut ,vector)) ,@forms))))
                    (:iter `(do-iter (,var ,(deref-all (gen iter) (ty-of iter))
                                           ,@(when type (list type)))
                              ,@forms))))))))

(defgen (:labeled-block label body)
  (let* ((lp (info node :lp))
         (names (names-of lp))
         (forms (let ((*gen-loops* (cons lp *gen-loops*))) (block-forms body))))
    `(block ,(lp-names-break names) ,@forms)))

(defgen (:break label value)
  (let* ((lp (info node :lp))
         (names (names-of lp))
         (value-forms (and value (list (gen-value value)))))
    (cond ((and (eq lp (first *gen-loops*)) (not (eq (lp-kind lp) :block)))
           `(return ,@value-forms))
          (t (setf (lp-names-break-used names) t)
             `(return-from ,(lp-names-break names) ,@value-forms)))))

(defgen (:continue label)
  (let ((names (names-of (info node :lp))))
    (setf (lp-names-continue-used names) t)
    `(return-from ,(lp-names-continue names))))

(defgen (:return value)
  (setf *fn-block-used* t)
  `(return-from ,*fn-block* ,@(and value (list (gen-value value)))))

(defgen (:closure params ret body &optional move)
  ;; written out twice: see "What a closure takes" in drops.lisp
  (let* ((depth (or (info node :depth) (1+ (length *closure-frames*))))
         (frame (make-cframe :depth depth))
         (function (let ((*closure-frames* (cons frame *closure-frames*)))
                     (gen-closure-function node)))
         (captures (closure-captures frame move)))
    ;; a closure that moves something out of what it took can be called once
    (setf (info node :once) (and (cframe-moves frame) t)
          (info node :owning) (and (cl:some (lambda (capture) (needs-drop-p (path-type (car capture))))
                                            captures)
                                   t))
    (when captures
      (let ((*captures* (append captures *captures*))
            (*closure-frames* (cons (make-cframe :depth depth) *closure-frames*)))
        (setf function (gen-closure-function node))))
    (capture-forms captures function)))

(defun gen-closure-function (node &aux (params (second node)) (body (fourth node)))
  "The LAMBDA form for the closure NODE."
  (let ((vars '()) (wrappers '()) (ignored '()) (typed '()) (floats nil) (form nil))
    (loop for (pat nil) in params
          do (multiple-value-bind (var wrap ignore) (gen-parameter pat)
               (push var vars)
               (push wrap wrappers)
               (when ignore (push var ignored))
               ;; a number that it is given is declared to be one, as a function's is
               (let ((type (and (simple-binding-p pat) (number-type (var-type (info pat :var))))))
                 (when type (push (cons var type) typed)))))
    (let* ((*fn-block* (make-symbol "CLOSURE"))
           (*fn-block-used* nil)
           (*gen-loops* nil)
           (*uses-floats* nil)
           (forms (or (call-with-temps (lambda () (block-forms body))) (list nil))))
      (dolist (wrap wrappers) (setf forms (funcall wrap forms)))
      (when *fn-block-used* (setf forms `((block ,*fn-block* ,@forms))))
      (setf floats *uses-floats*
            form `(lambda ,(reverse vars)
                    ,@(when ignored `((declare (ignore ,@ignored))))
                    ,@(type-declaration (reverse typed))
                    ,@(float-safe forms))))
    ;; the closure may outlive this function, so it masks float traps itself
    (when floats (setf *uses-floats* t))
    form))
