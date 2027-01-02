;;;; gen-expr.lisp -- compiling expressions

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Literals and paths

;; (:WRAPPED: what a literal that does not fit its type comes to, where the
;; program allows one: see SETTLE-LITERALS)
(defgen (:lit-int value suffix) (or (info node :wrapped) value))
(defgen (:lit-float value suffix)
  (float-constant-form
   (or (info node :wrapped)
       (coerce value (if (eq (final-float (ty-of node)) :f32) 'single-float 'double-float)))))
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

(defun note-floats (sig)
  "SIG is of one of the library's functions whose call is a form in line. If it
takes a float or gives one, the function that the form is in works on floats."
  (when (cl:some #'mentions-float-p (cons (fsig-ret sig) (fsig-all-params sig)))
    (setf *uses-floats* t)))

(defun fn-value-form (sig)
  "The form of the function that SIG is the signature of, handed over."
  (cond ((in-line-p sig)
         ;; one of the library's whose call is a form: the function that is
         ;; that form
         (note-floats sig)
         (let ((vars (loop repeat (length (fsig-all-params sig))
                           collect (gensym "X"))))
           `(lambda ,vars ,(apply (fsig-emit sig) vars))))
        (t (setf *calls-functions* t)
           `(function ,(fsig-sym sig)))))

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
          (:fn (fn-value-form (info node :fsig)))
          (:unit-struct `(,(adt-ctor (info node :adt))))
          (:struct-fn `(function ,(adt-ctor (info node :adt))))
          (:variant (variant-keyword (info node :variant)))
          (:variant-fn `(function ,(variant-ctor (info node :variant))))
          (:ctor-fn (ecase (info node :ctor) (:some '#'some) (:ok '#'ok) (:err '#'err)))
          (:literal (float-constant-form (info node :value)))
          ;; Clone::clone, handed over: the closure that calls it (PATH-AS-CLOSURE)
          (:rewrite (gen-forward (info node :rewrite)))))))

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
           (heap-from-form ty `(vec-from (lisp-value ,form 'sequence ,(type-string ty)))))
          ((float-type-p ty)
           `(lisp-value (let ((v ,form)) (if (realp v) (float v ,(float-zero ty)) v))
                        ',(cl-type ty) ,(type-string ty)))
          (t `(lisp-value ,form ',(cl-type ty) ,(type-string ty))))))

(defun where-called (node)
  "Where the program that is running is told that the call NODE is: (file line
column), as `file!()` and its like say it there (see CALL-SITE)."
  (let* ((loc (if (eq (car node) :method-call) (name-loc node) (expr-start node)))
         (written (and loc (gethash loc *written-locs*)))
         (site (and written (call-site written))))
    (list (or *source-name* "")
          (+ (cond (site (tok-line site)) (loc (car loc)) (t 0)) *line-offset*)
          (cond (site (tok-col site)) (loc (cdr loc)) (t 0)))))

(defun told-from (node sig form)
  "FORM, which is the call NODE of SIG. A `#[track_caller]` is told where it is
called from; but not by another, whose own caller it is that is asked about."
  (if (and (fsig-tracks sig) (not *told-from*))
      `(calling-from ,(where-called node) ,form)
      form))

(defun future-already-p (node args)
  "Is NODE what makes a future of what an `.await` is of, and that is one?"
  (and (awaited-call-p node)
       (equal (resolve (ty-of node)) (resolve (ty-of (first args))))))

(defgen (:call callee args)
  (cond
    ((eq (info node :call) :rewrite) (gen-forward (info node :rewrite)))
    ((future-already-p node args) (gen-value (first args)))
    (t
      ;; (an argument that was ready when a later one left is dropped: see
      ;; OPERANDS-FORM, in drops.lisp)
      (let ((operands (mapcar #'value-operand args)))
        (ecase (info node :call)
          (:fn (let ((sig (info node :fsig)))
                 (if (in-line-p sig) (note-floats sig) (setf *calls-functions* t))
                 (operands-form
                  operands
                  (lambda (arg-forms)
                    (cond ((in-line-p sig)
                           (with-closures-dropped node (fsig-all-params sig) (fsig-keeps sig)
                                                  args arg-forms
                             (lambda (forms) (told-from node sig (apply (fsig-emit sig) forms)))))
                          ((eq (fsig-kind sig) :extern)
                           (from-lisp `(,(fsig-sym sig) ,@arg-forms) (fsig-ret sig)))
                          (t (told-from node sig `(,(fsig-sym sig) ,@arg-forms))))))))
          (:funcall
           (if (consumed-callee-p callee)
               ;; an FnOnce: the call is the end of the closure, and of what it owned
               (let ((f (gensym "F")) (taken (gen-value callee)))
                 (operands-form
                  operands
                  (lambda (arg-forms)
                    `(let ((,f ,taken))
                       (unwind-protect (funcall ,f ,@arg-forms)
                         (drop-value ,f))))))
               ;; (the function is found first, and then what it is given)
               (operands-form (cons (list (operand callee) callee nil) operands)
                              (lambda (forms) `(funcall ,@forms)))))
          (:some (operands-form operands (lambda (arg-forms) `(some ,@arg-forms))))
          (:ok (operands-form operands (lambda (arg-forms) `(ok ,@arg-forms))))
          (:err (operands-form operands (lambda (arg-forms) `(err ,@arg-forms))))
          (:variant (operands-form
                     operands
                     (lambda (arg-forms) `(,(variant-ctor (info node :variant)) ,@arg-forms))))
          (:struct (operands-form
                    operands
                    (lambda (arg-forms) `(,(adt-ctor (info node :adt)) ,@arg-forms)))))))))

(defun consumed-callee-p (callee)
  "Is CALLEE, the function of a call, a closure that the call uses up?"
  (and (drops-in-use-p)
       (place-expr-p callee)
       (or (fn-once-type-p (ty-of callee))
           (let ((var (and (eq (car callee) :path) (info callee :var))))
             (and var (var-once var))))))

(defun with-closures-dropped (node params keeps args arg-forms call)
  "The form of NODE, a call of something of the library's that takes PARAMS:
CALL makes it from the forms of its arguments. A closure written among ARGS
for the library to call, and which owns what it captured, is dropped when the
call is over, for the library will not do it; unless the result is an
iterator, which goes on calling the closure, or the function KEEPS what it is
given, as `thread::spawn` does, for the thread to drop. What comes before such
a closure is worked out before it is made, and takes what it owns."
  (let* ((owning (loop for arg in args
                       for spec in params
                       collect (and (eq (car arg) :closure) (info arg :owning)
                                    ;; (not `Box::new(|| ..)`, which keeps it)
                                    (consp spec) (eq (car spec) :fn))))
         (last (position-if #'identity owning :from-end t))
         (bindings '()) (closures '()) (forms '()))
    (loop for form in arg-forms
          for closure-p in owning
          for i from 0
          do (cond (closure-p
                    (let ((closure (gensym "CLOSURE")))
                      (push (list closure form) bindings)
                      (push closure closures)
                      (push closure forms)))
                   ((and last (< i last) (consp form) (not (member (car form) '(quote function))))
                    (let ((before (gensym "BEFORE")))
                      (push (list before form) bindings)
                      (push before forms)))
                   (t (push form forms))))
    (if (or (null closures) keeps (eq (type-head (prune (ty-of node))) :iter))
        (funcall call arg-forms)
        `(let* ,(reverse bindings)
           (unwind-protect ,(funcall call (reverse forms))
             ,@(mapcar (lambda (closure) `(drop-value ,closure)) (reverse closures)))))))

(defun gen-receiver (recv self-kind self-type)
  "The form passed as `self`. And, where the method is given a value that is
nobody's until the call takes it, how that value is dropped: see OPERAND-HOW."
  (let ((recv-type (prune (ty-of recv))))
    (ecase self-kind
      ;; (a method of the Rc itself, `rc.clone()`, is given the Rc; and one of
      ;; a `&T`, as `<&T as Clone>::clone` is, the `&T` that the receiver is or
      ;; leads to, and not what is behind it)
      (:ref (values (deref-all (gen recv) recv-type nil nil nil nil self-type) nil))
      (:value
       ;; taken by value, the receiver is the method's now, unless it is
       ;; reached through a reference, an Rc or a guard (and so is a copy
       ;; of what is there)
       (let ((lent (or (ref-type-p recv-type) (guard-inner recv-type)
                       (and (rc-inner recv-type)
                            (not (equal (resolve recv-type) (resolve self-type)))))))
         (multiple-value-bind (form inner)
             (deref-all (if lent (gen recv) (gen-value recv)) recv-type nil nil nil nil self-type)
           (values (if (and (needs-copy-p inner) (or (place-expr-p recv) (ref-type-p recv-type))
                            ;; (GEN-VALUE has made a copy of what is copied as it is)
                            (or lent (not (needs-copy-p recv-type))))
                       (copy-form form inner)
                       form)
                   ;; (what a Box holds is the Box: but nothing further in is
                   ;; the value that was taken)
                   (and (not lent)
                        (let ((held recv-type) (inner (resolve inner)))
                          (loop until (equal (resolve held) inner)
                                while (eq (type-head held) :box)
                                do (setf held (prune (second held))))
                          (equal (resolve held) inner))
                        (operand-how recv))))))
      (:mut
       (values (cond ((container-type-p self-type)
                      (values (deref-all (gen-to-change recv) recv-type nil nil nil nil self-type)))
                     ;; (unless it is the `&mut` itself that is lent, to a
                     ;; method of a trait that `&mut W` has)
                     ((and (locative-ref-p recv-type)
                           (not (equal (resolve recv-type) (resolve self-type))))
                      (gen recv))
                     ((guard-layer-p recv-type) (guarded-locative (gen recv) recv-type))
                     (t (gen-locative recv)))
               nil)))))

(defun receiver-operand (recv self-kind self-type)
  "The receiver of a method call, RECV, as a part of the call for OPERANDS-FORM."
  (multiple-value-bind (form how) (gen-receiver recv self-kind self-type)
    (list form recv how)))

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
             (receiver (receiver-operand recv (info node :self-kind) (info node :self-type)))
             (operands (cons receiver (mapcar #'value-operand args))))
        (when (or (mentions-float-p (ty-of recv)) (mentions-float-p (ty-of node)))
          (setf *uses-floats* t))
        (unless (in-line-p callee) (setf *calls-functions* t))
        ;; (the receiver, and then each argument: what was ready when a later
        ;; one left is dropped)
        (operands-form
         operands
         (lambda (forms)
           (if (in-line-p callee)
               (with-closures-dropped node (cons nil (fsig-params callee)) (fsig-keeps callee)
                                      (cons recv args) forms
                 (lambda (forms) (apply (fsig-emit callee) forms)))
               (told-from node callee `(,(fsig-sym callee) ,@forms))))))))

;;; ------------------------------------------------------------------
;;; Fields, indexing, references

(defgen (:field base name) (place-form node))

(defun text-slice-p (node)
  "Is NODE `text[a..b]`, a part of a String or of a `str`?"
  (and (eq (car node) :index) (eq (info node :slice) :str)))

(defun slice-form (node &optional in-place)
  "The form of NODE, which is `row[a..b]` or `text[a..b]`. A part of a row is
the row's own elements. A part of text is a copy of it, unless IN-PLACE: see
GEN-TO-CHANGE."
  (destructuring-bind (base index) (cdr node)
    (let ((text (and (eq (info node :slice) :str) (if in-place :in-place t)))
          (object (deref-all (if in-place (gen-to-change base) (gen base)) (ty-of base))))
      (if (info node :sliced-by)        ; by a `Range<usize>` that is a value of its own
          (sliced-by-range-form object (deref-all (gen index) (ty-of index))
                                (info node :sliced-by) text)
          (destructuring-bind (lo hi inclusive) (cdr index)
            `(,(case text (:in-place 'str-slice-mut) ((t) 'str-slice) (t 'slice))
              ,object ,(and lo (gen lo)) ,(and hi (gen hi)) ,@(when inclusive '(t))))))))

(defun gen-to-change (node)
  "The form of NODE where what it gives is there to be changed: the operand
of `&mut`, or what a method that takes `&mut self` is called on. A String, a
Vec or a part of a Vec is the thing itself whatever it is wanted for. A part
of a String is not, being a copy for whoever only reads it: here it is the
String's own text, and so is the part that it is a part of in turn
(`&mut text[2..][..3]`)."
  (let ((*to-change* t))
    (if (text-slice-p node)
        (slice-form node t)
        (gen node))))

(defgen (:index base index)
  (if (info node :slice)
      (slice-form node)
      (place-form node)))

(defgen (:ref mut operand &optional raw)
  (cond ((and mut (locative-ref-p (ty-of node))) (gen-locative operand))
        (mut (gen-to-change operand))
        (t (gen operand))))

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
                    (float-constant-form (with-rust-floats (funcall fn a b))))
                   (t (setf *uses-floats* t)
                      ;; (so it does of any nought over itself: see F64/)
                      (if (and (eq op :div) (not (and (floatp b) (not (zerop b)))))
                          `(,(if (eq ty :f64) 'f64/ 'f32/) ,a ,b)
                          `(,fn ,a ,b))))))
          ((eq ty :bool)
           ;; `&` and `|` are not `&&` and `||`: the right side is worked out
           ;; whatever the left one was, and after it
           (flet ((both (test)
                    (if (simple-form-p b)
                        `(,test ,a ,b)
                        (let ((left (gensym "LEFT")))
                          `(let ((,left ,a)) (,test ,b ,left))))))
             (ecase op
               (:bit-and (both 'and))
               (:bit-or (both 'or))
               (:bit-xor `(not (eq ,a ,b))))))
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
  (compare-values op (operand lhs) (operand rhs) (peel (ty-of lhs)) (peel (ty-of rhs))))

(defun operator-operand (node takes)
  "NODE, an operand of an operator that a method of the program's answers
for, where the method takes a TAKES: as a part of the call for OPERANDS-FORM.
It is handed over by value, unless what the method takes there is a
reference, as in `impl Add<&Grid> for &Grid`. An operand is of the very type
that the method takes, references and all: so an Rc is handed over as the Rc,
to `impl Add<Rc<Grid>> for Grid`, and not as what it points at."
  (let ((is (prune (ty-of node))))
    (loop
      (case (type-head is)
        (:ref (setf is (prune (third is))))
        (:box (setf is (prune (second is))))
        (t (return))))
    (receiver-operand node (if (ref-type-p (prune takes)) :ref :value) is)))

(defun compared-operand (node takes)
  "NODE, one of the two that a method of the program's compares, where the
method takes a TAKES, `&Cow<str>`: what the references and the boxes of NODE
lead to, as far as that and no further."
  (values (deref-all (gen node) (ty-of node) nil nil nil nil (third (prune takes)))))

(defun operator-operands (method &rest nodes)
  "NODES, the operands of an operator that METHOD answers for, as the parts
of a call for OPERANDS-FORM."
  (mapcar #'operator-operand nodes (fsig-all-params method)))

(defgen (:binary op lhs rhs)
  (let ((method (info node :op-method))
        (comparison (info node :cmp-method)))
    (cond
      (method                           ; your `impl Add<R> for L`
       (operands-form (operator-operands method lhs rhs)
                      (lambda (forms) (apply #'call-form method forms))))
      (comparison                       ; your `impl PartialEq`, `impl PartialOrd`
       (let ((call (destructuring-bind (left right) (fsig-all-params comparison)
                     (call-form comparison (compared-operand lhs left)
                                (compared-operand rhs right)))))
         (if (info node :cmp-as-it-is)
             call                       ; (the `ne` or the `lt` that it wrote again)
             (ecase op
               (:eq call)
               (:ne `(not ,call))
               ((:lt :gt :le :ge) `(ordering-test ,op ,call))))))
      (t
       (case op
         ;; (each side is over, and what it made dropped, before the next)
         (:and `(and ,(with-temps (gen lhs)) ,(with-temps (gen rhs))))
         (:or `(or ,(with-temps (gen lhs)) ,(with-temps (gen rhs))))
         ((:eq :ne :lt :gt :le :ge) (compare-form op lhs rhs))
         (t (case (cond ((info node :library-op) :library)
                        ((info node :cow) :cow)
                        (t (info node :op)))
              (:cow `(cow-add ,(gen-value lhs) ,(gen-value rhs)))
              ;; a Duration or an Instant: see TIME-OPERATOR
              (:library (library-call-form (info node :library-op) (ty-of lhs) (operand lhs)
                                           (ty-of rhs) (operand rhs)))
              (:concat `(str-concat ,(gen lhs) ,(operand rhs)))
              ((nil) (arith-form op (ty-of node) (operand lhs) (operand rhs)))
              ;; two HashSets, or two BTreeSets: a new one, of clones, which
              ;; is told of its elements what those two were (KEY-FUNCTIONS)
              (t `(,(collector-of (ty-of node))
                   (iter-cloned (,(info node :op) ,(operand lhs) ,(operand rhs))
                                ,@(clone-how (third (prune (ty-of node)))))
                   ,@(let ((keyed (key-functions (ty-of node))))
                       (when keyed (cons nil keyed))))))))))))

(defun library-call-form (how left a right b)
  "The form of an operator that the library has between two of its types, LEFT
and RIGHT, of the values of the forms A and B. HOW is as LIBRARY-OPERATOR has it: the
function that is called, or that it is a number's in other clothes."
  (if (consp how)
      (wrapped-form (second how) (operand-number left) a (operand-number right) b)
      `(,how ,a ,b)))

(defun wrapped-form (op type a &optional right b)
  "`a OP b`, or `OP a`, of a `Wrapping` or a `Saturating`, which is the type TYPE:
a new one. See WRAPPED-NUMBER-FORM."
  `(,(adt-ctor (adt-of type)) ,(wrapped-number-form op type a right b)))

(defun wrapped-in-place-form (op type place right b)
  "`place OP= b`, of one of those: the one that is there is changed."
  (let ((object (gensym "OBJECT")))
    `(let ((,object ,place))
       (setf (,(field-accessor (first (adt-fields (adt-of type)))) ,object)
             ,(wrapped-number-form op type object right b))
       nil)))

(defun wrapped-number-form (op type a &optional right b)
  "What the operator OP makes of the numbers in A, a TYPE, and in B, cut off or held
to the nearest that fits: the number. B is of the type RIGHT: another of those, or
a number as it is."
  (multiple-value-bind (int kind) (wrapper-inner type)
    (let* ((int (final-int int)) (bits (int-bits int)) (signed (int-signed-p int))
           (wraps (string= kind "wrapping"))
           (within (field-accessor (first (adt-fields (adt-of type)))))
           (b (and right (if (wrapper-inner (peel right)) `(,within ,b) b))))
      (labels ((fitted (form)
                 (cond ((not wraps) `(saturate ,form ,bits ,signed))
                       (signed `(wrap-signed ,bits ,form))
                       (t `(ldb (byte ,bits 0) ,form))))
               ;; (the least of a signed type by -1 is the one quotient that
               ;; does not fit; and 0 is what is left over, but a Saturating is
               ;; no help there)
               (divided (by-minus-one)
                 (if signed
                     `(let ((n (,within ,a)) (d ,b))
                        (if (= d -1) ,by-minus-one ,(arith-form op int 'n 'd)))
                     (arith-form op int `(,within ,a) b))))
        (ecase op
          (:add (fitted `(+ (,within ,a) ,b)))
          (:sub (fitted `(- (,within ,a) ,b)))
          (:mul (fitted `(* (,within ,a) ,b)))
          (:div (divided (fitted '(- n))))
          (:rem (if wraps (divided 0) (arith-form op int `(,within ,a) b)))
          ((:bit-and :bit-or :bit-xor) (arith-form op int `(,within ,a) b))
          (:shl (fitted `(ash (,within ,a) (mod ,b ,bits))))
          (:shr `(ash (,within ,a) (- (mod ,b ,bits))))
          (:neg (fitted `(- (,within ,a))))
          (:not (not-form int `(,within ,a))))))))

(defun negate-form (ty x)
  "`-x`, where the form X computes a number of the type TY."
  (let ((ty (operand-number ty)))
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
      (apply #'call-form (info node :op-method)
             (mapcar #'first (operator-operands (info node :op-method) operand)))
      (ecase (if (info node :library-op) :wrapped op)
        (:wrapped (wrapped-form op (operand-number (ty-of operand)) (operand operand)))
        ;; (-129, where an i8 that does not fit is allowed: see SETTLE-LITERALS)
        (:neg (or (info node :wrapped)
                  (negate-form (ty-of node) (operand operand))))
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

(defun lent-object (place)
  "The expression in PLACE, what is assigned to, that is a reference to a heap
object which PLACE is the whole of: the `r` of `*r`, and of `**r` where r is to
a Box, which is what is in it. NIL where a variable, a field or an element is to
be given another object."
  (loop while (and (eq (car place) :unary) (eq (second place) :deref))
        do (setf place (third place))
           (let ((pointer (unpinned (ty-of place))))
             (cond ((ref-type-p pointer) (return (and (not (locative-ref-p pointer)) place)))
                   ((not (or (eq (type-head pointer) :box) (kept-inner pointer))) (return nil))))))

(defgen (:assign lhs rhs)
  (cond ((info node :discard) (gen rhs))
        ((lent-object lhs)
         ;; *r = value, where r refers to a heap object: overwrite it in place
         (value-first (gen-value rhs)
                      (lambda (new) (assign-into-form (gen (lent-object lhs)) new (ty-of lhs)))))
        ((and (eq (car lhs) :unary) (eq (second lhs) :deref) (ptr-type-p (ty-of (third lhs))))
         ;; *p = value: what is there is dropped, and VALUE is put there
         (let ((ty (ty-of lhs)) (new (gensym "NEW")) (at (gensym "AT")))
           `(let* ((,new ,(gen-value rhs)) (,at ,(gen (third lhs))))
              ,@(when (needs-drop-p ty) (list (drop-form (pointed-form at ty) ty)))
              ,(pointer-put-form at new ty))))
        ((and (eq (car lhs) :index) (info lhs :index-mut-impl) (container-type-p (ty-of lhs)))
         ;; x[i] = value, where `index_mut` hands back a heap object
         (value-first (gen-value rhs)
                      (lambda (new) (assign-into-form (place-to-change-form lhs) new (ty-of lhs)))))
        ((needs-drop-p (ty-of lhs))
         ;; what was there is dropped. (The new value first: `x = f(x)` moves
         ;; out of the place, and then there is nothing in it to drop.)
         (let ((new (gensym "NEW")))
           `(let ((,new ,(gen-value rhs)))
              ,(drop-form `(shiftf ,(place-to-change-form lhs) ,new) (ty-of lhs)))))
        (t (value-first (gen-value rhs)
                        (lambda (new)
                          (let ((place (place-to-change-form lhs)))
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
           (call-form method (values (gen-receiver lhs :mut (fsig-self-type method)))
                      (first (operator-operand rhs (first (fsig-params method))))))
          ((info node :cow)             ; `cow += "text"`
           (multiple-value-bind (bindings place) (let ((*to-change* t)) (gen-place lhs t))
             (with-bindings bindings
               `(,(if (symbolp place) 'setq 'setf) ,place (cow-add ,place ,(gen-value rhs))))))
          ((or (eq (info node :op) :concat) (info node :library-op))
           ;; `+=` that the library gives a meaning to: the place, then what is added
           (multiple-value-bind (bindings place) (let ((*to-change* t)) (gen-place lhs t))
             (with-bindings bindings
               (cond ((eq (info node :op) :concat) `(push-str ,place ,(operand rhs)))
                     ((wrapper-inner (ty-of lhs))
                      (wrapped-in-place-form op (ty-of lhs) place (ty-of rhs) (operand rhs)))
                     (t `(,(if (symbolp place) 'setq 'setf) ,place
                          (,(info node :library-op) ,place ,(operand rhs))))))))
          (t                            ; on numbers: what is added, then the place
           (value-first (operand rhs)
                        (lambda (by)
                          (multiple-value-bind (bindings place) (let ((*to-change* t)) (gen-place lhs t))
                            (with-bindings bindings
                              `(,(if (symbolp place) 'setq 'setf) ,place
                                ,(arith-form op (ty-of lhs) place by))))))))))

(defgen (:pinned operand)
  (gen-value operand))

(defgen (:cast operand syn)
  (ecase (info node :cast-how)          ; what the checker made of it
    ;; The value itself, passed on: as what it was coerced to, or as what it
    ;; was already. (Passed on, and so no temporary of the statement: who has
    ;; the value of the cast has this one.)
    ((:coercion :same) (gen-value operand))
    (:pointer (pointer-cast-form (gen-value operand) (third (prune (ty-of operand)))
                                 (third (prune (ty-of node)))))
    (:first-item `(row-start ,(gen-value operand)))
    (:address (wrap-form (ty-of node) (pointer-address-form (gen-value operand)
                                                            (third (prune (ty-of operand))))))
    (:function `(object-pointer ,(gen-value operand)))
    (:function-address (wrap-form (ty-of node) `(pointer-address (object-pointer ,(gen-value operand)) 1)))
    (:from-address `(bare-pointer ,(wrap-form :usize (gen-value operand))))
    (:conversion
     (let ((from (prune (ty-of operand))) (to (prune (ty-of node))) (x (gen operand)))
       (flet ((fit (form lo hi)
                ;; FORM is an integer in [lo, hi]: wrap it into TO unless it always fits
                (if (and (<= (int-min to) lo) (<= hi (int-max to))) form (wrap-form to form))))
         (cond ((and (int-type-p from) (int-type-p to)) (fit x (int-min from) (int-max from)))
               ((and (int-type-p from) (float-type-p to)) `(float ,x ,(float-zero to)))
               ((and (float-type-p from) (int-type-p to))
                (setf *uses-floats* t)
                `(float-to-int ,x ,(int-bits to) ,(int-signed-p to)))
               ((float-type-p from)
                (setf *uses-floats* t)
                `(coerce ,x ',(cl-type to)))
               ((eq from :char) (fit `(char-code ,x) 0 #x10FFFF))
               ((eq from :bool) `(if ,x 1 0))
               ;; (that X is a u8 is said again, of a sum: SBCL 2.6.11 may ask for
               ;; the characters of all that it could be before it was checked,
               ;; -255 among them, and fail)
               ((eq to :char) `(code-char ,(if (consp x) `(sb-ext:truly-the (unsigned-byte 8) ,x) x)))
               (t (let ((variants (adt-variants (adt-of from))))
                    (fit `(ecase ,x ,@(mapcar (lambda (v) (list (variant-keyword v) (variant-disc v)))
                                               variants))
                         (reduce #'min variants :key #'variant-disc)
                         (reduce #'max variants :key #'variant-disc))))))))))

(defun poll-variant (ty name)
  "Of TY, a `Poll<T>`, the variant that is called NAME."
  (find name (adt-variants (adt-of (resolve ty))) :key #'variant-name :test #'string=))

(defun as-returned (form node)
  "FORM, a Result that the `?` NODE returns, as what its function gives: in a
Poll, or in an Option in one, where that is so."
  (destructuring-bind (&optional how . ty) (info node :returned)
    (if how
        `(,(variant-ctor (poll-variant ty "Ready")) ,(if (eq how :poll-option) `(some ,form) form))
        form)))

(defun returned-by-try (node result)
  "What the `?` NODE does with RESULT, a variable, where that is an Err."
  (let ((conversion (info node :conversion)))
    `(return-from ,*fn-block*
       ,(as-returned (if conversion
                         ;; (what gives the conversion, now that the types are known)
                         `(err ,(conversion-form (funcall (first conversion)) `(err-value ,result)
                                                 (second conversion)))
                         result)
                     node))))

(defun gen-polled-try (node operand)
  "The `?` NODE of OPERAND, a Poll with a Result in it: see POLLED-RESULT."
  (let* ((polled (gensym "POLLED")) (r (gensym "R"))
         (ready (poll-variant (ty-of operand) "Ready"))
         (taken `(if (ok-p ,r) (ok-value ,r) ,(returned-by-try node r))))
    `(let ((,polled ,(gen-value operand)))
       (if (eq ,polled ,(variant-keyword (poll-variant (ty-of operand) "Pending")))
           ,polled
           (let ((,r (,(field-accessor (first (variant-fields ready))) ,polled)))
             (,(variant-ctor (poll-variant (ty-of node) "Ready"))
              ,(if (eq (info node :polled) :poll-option)
                   `(if (some-p ,r)
                        (let ((,r (some-value ,r))) (some ,taken))
                        :none)
                   taken)))))))

(defgen (:try operand)
  (let ((r (gensym "R")))
    (setf *fn-block-used* t)
    (ecase (if (info node :polled) :poll (info node :kind))
      (:poll (gen-polled-try node operand))
      (:result `(let ((,r ,(gen-value operand)))
                  (if (ok-p ,r) (ok-value ,r) ,(returned-by-try node r))))
      (:option `(let ((,r ,(gen-value operand)))
                  (if (some-p ,r) (some-value ,r) (return-from ,*fn-block* :none)))))))

;;; ------------------------------------------------------------------
;;; Aggregates

(defun row-form (elements)
  "The form of a row that is made of the values of ELEMENTS: a tuple, an
array, or what a Vec is made of. What was ready when a later one left is
dropped: see OPERANDS-FORM, in drops.lisp."
  (operands-form (mapcar #'value-operand elements) (lambda (forms) `(vector ,@forms))))

(defgen (:tuple elements)
  (and elements (row-form elements)))

(defgen (:array elements) (row-form elements))

(defun repeated-form (function element count &optional count-node)
  "[x; n], or vec![x; n]: x and clones of it. Where n is nought, nothing takes
x, and it is dropped. COUNT is the form for n, and COUNT-NODE the expression
it was made from, if it is one that is worked out when the program runs."
  (let* ((type (ty-of element))
         (drop (drop-descriptor type))
         (clone (clone-how type))
         (how (cond (clone `(',drop ,@clone))
                    (drop `(',drop)))))
    (if count-node
        (operands-form (list (value-operand element) (list count count-node nil))
                       (lambda (forms) `(,function ,@forms ,@how)))
        `(,function ,(gen-value element) ,count ,@how))))

(defgen (:array-repeat element count) (repeated-form 'array-repeat element (info node :length)))
(defgen (:vec-repeat element count)
  ;; (the count is written after the element, and worked out after it)
  (repeated-form 'vec-repeat element (gen count) count))

(defgen (:range lo hi inclusive)
  (cond ((info node :adt)               ; a value of its own: see builtins-ranges.lisp
         ;; (a RangeInclusive has a flag besides)
         `(,(adt-ctor (info node :adt)) ,@(and lo (list (gen-value lo))) ,@(and hi (list (gen-value hi)))
           ,@(when (and lo inclusive) '(nil))))
        ((eq (info node :bounds) :keys) ; keys for BTreeMap::range: see SORTED-BOUNDS
         `(list ,(and lo t) ,(and lo (gen-value lo)) ,(and hi t) ,(and hi (gen-value hi))
                ,(and inclusive t)))
        ((info node :bounds)            ; indices for drain(): see SLICE-RANGE
         (if inclusive
             `(list ,(and lo (gen lo)) ,(gen hi))
             `(cons ,(and lo (gen lo)) ,(and hi (gen hi)))))
        ((eq (prune (second (prune (ty-of node)))) :char)
         `(char-range-iter ,(gen lo) ,(and hi (gen hi)) ,inclusive))
        ((null hi) `(range-from-iter ,(gen lo) ,@(number-limits (second (prune (ty-of node))))))
        (inclusive `(range-iter ,(gen lo) (1+ ,(gen hi))))
        (t `(range-iter ,(gen lo) ,(gen hi)))))

(defgen (:struct-lit segs fields base &optional targs)
  (let ((variant (info node :variant)))
    ;; (`Cold {}` is the `Cold` that has nothing in it)
    (or (and variant (variant-keyword variant))
        (struct-literal-form node fields base))))

(defun struct-literal-form (node fields base)
  "The form that makes the struct, or the variant with something in it, of the
literal NODE, which has FIELDS and a BASE to take the rest from."
  (let* ((adt (info node :adt))
         (variant (info node :variant))
         (defs (if variant (variant-fields variant) (adt-fields adt)))
         (ctor (if variant (variant-ctor variant) (adt-ctor adt)))
         ;; the fields as they are written, and after them what the rest is
         ;; taken from: a field that was ready when a later one left is
         ;; dropped (see OPERANDS-FORM, in drops.lisp)
         (operands (append (loop for (nil value) in fields collect (value-operand value))
                           (and base (list (list (gen base) base nil))))))
    (flet ((value-of (def alist) (cdr (assoc (field-name def) alist :test #'string=))))
      (operands-form
       operands
       (lambda (forms)
         (let ((values (loop for (name) in fields
                             for form in forms
                             collect (cons name form))))
           (if (and (null base)
                    (or (every (lambda (v) (simple-form-p (cdr v))) values)
                        (equal (mapcar #'car values) (mapcar #'field-name defs))))
               `(,ctor ,@(mapcar (lambda (def) (value-of def values)) defs))
               ;; evaluate in source order, then build
               (let ((temps (mapcar (lambda (v) (cons (car v) (gensym (string-upcase (car v)))))
                                    values))
                     (base-tmp (gensym "BASE")))
                 `(let (,@(mapcar (lambda (v tmp) (list (cdr tmp) (cdr v))) values temps)
                        ,@(when base `((,base-tmp ,(car (last forms))))))
                    (,ctor ,@(mapcar
                              (lambda (def)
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
                                            ((needs-copy-p ty) (copy-form form ty))
                                            ((needs-drop-p ty) `(shiftf ,form '%moved))
                                            (t form)))))
                              defs)))))))))))

;;; ------------------------------------------------------------------
;;; Control flow

(defgen (:block stmts tail &optional unsafe) (progn-form (gen-body stmts tail)))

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

(defun guarded-tests (tests bindings guard)
  "TESTS, and the GUARD of the arm that they are of, if it has one."
  (if guard
      (append tests (list (progn-form (bind-forms bindings (list (with-temps (gen guard)))))))
      tests))

(defgen (:if-let pat scrutinee then else)
  (call-with-scrutinee scrutinee
    (lambda (m)
      (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
        (let ((then-forms (bind-forms bindings (body-forms then) :owning t)))
          (if else
              `(if ,(and-form tests) ,(progn-form then-forms) ,(progn-form (body-forms else)))
              `(when ,(and-form tests) ,@then-forms)))))
    :owned (binds-whole-p pat)
    :patterns (list pat)))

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
  (if (and (null (rest arms)) (null (second (first arms)))
           (simple-binding-p (first (first arms)))
           (not (place-expr-p scrutinee)))
      (gen-named (first (first arms)) scrutinee (third (first arms)))
      (gen-match node scrutinee arms)))

(defun gen-named (pat value body)
  "`match value { name => body }`, where VALUE is in no place yet: what it is
made of stays until the statement is over, which is all that a `let` would do
otherwise."
  (let* ((var (info pat :var)) (made (gen-value value)))
    (merge-let (list (var-sym var) made)
               (owned-forms (var-sym var) (var-type var) (clause-forms body))
               (number-type (var-type var)))))

(defun gen-match (node scrutinee arms)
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
                  (subject (behind-references-form m (ty-of scrutinee))))
              (cond ((eq (car (last keys)) t) `(case ,subject ,@clauses))
                    (exhaustive `(ecase ,subject ,@clauses))
                    (t `(case ,subject ,@clauses (t (match-failed))))))
            (gen-arms arms m scrutinee exhaustive))))
    :owned (cl:some (lambda (arm) (binds-whole-p (first arm))) arms)
    :patterns (mapcar #'first arms)))

(defun gen-arms (arms m scrutinee exhaustive)
  "ARMS, of a `match` on SCRUTINEE, which the form M names, as a COND with a
clause for each. EXHAUSTIVE: they cover every case."
  (let ((exhausted nil) (clauses '()))
    (loop for (arm . rest) on arms
          until exhausted
          do (destructuring-bind (pat guard body) arm
               (when (and guard (let-in-p guard))
                 (push (list '() (gen-arm-with-let arm m scrutinee
                                                   (gen-arms rest m scrutinee exhaustive)))
                       clauses)
                 (return (setf exhausted t)))
               (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
                 (when (and (null tests) (null guard)) (setf exhausted t))
                 ;; when the arms cover every case, the last needs no test
                 (when (and exhaustive (null rest) (null guard))
                   (setf tests nil exhausted t))
                 (push `(,(guarded-tests tests bindings guard)
                         ,@(bind-forms bindings (clause-forms body) :owning t))
                       clauses))))
    (unless exhausted (push '(() (match-failed)) clauses))
    (tidy-cond (clauses-form (nreverse clauses)))))

(defun gen-arm-with-let (arm m scrutinee otherwise)
  "ARM, of a `match` as GEN-ARMS has it, whose guard has a `let`; and then the
form OTHERWISE, where it is not taken. What the `let` binds is there in the
body: so the body is in the middle of the guard, and leaves all of it with what
it comes to.

  (block arm
    (when (some-p m) (let ((x m)) (when-let (y (get x)) (return-from arm body))))
    otherwise)"
  (destructuring-bind (pat guard body) arm
    (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
      (let* ((arm (make-symbol "ARM"))
             ;; (a `None` is read as a binder, and has no variable)
             (vars (loop for binder in (append (pattern-binders pat) (guard-binders guard))
                         when (info binder :var) collect it))
             (names (mapcar #'var-sym vars)))
        ;; What PAT takes is taken once the guard has held, and by then a name
        ;; may mean what the guard bound: so each has a name of its own, if
        ;; they have not.
        (when (or (names-in-p names (cons m (mapcar #'cdr bindings)))
                  (/= (length names) (length (remove-duplicates names))))
          (dolist (var (remove-duplicates vars))
            (setf (var-sym var) (make-symbol (symbol-name (var-sym var))))))
        `(block ,arm
           (when ,(and-form tests)
             ,@(bind-forms bindings (taken-if-held guard bindings body arm)))
           ,otherwise)))))

(defun taken-if-held (guard bindings body arm)
  "The forms that do BODY and leave the block ARM with what it comes to, if
GUARD holds. What BINDINGS, which are around them, take is taken then, and
dropped after BODY, and after what GUARD bound: where GUARD does not hold,
nothing was taken and nothing is dropped."
  (let* ((owners (remove-if-not (lambda (b) (needs-drop-p (var-type (car b)))) bindings))
         (held (gensym "HELD")))
    (multiple-value-bind (marks choices)
        (taken-marks owners (mapcar (lambda (b) (var-sym (car b))) owners))
      (let ((form (with-temps
                    (gen-guard guard
                               (lambda ()
                                 (let ((body (clause-forms body)))
                                   `(return-from ,arm
                                      ,(if owners
                                           `(let ,choices ,@marks (setf ,held t) ,@body)
                                           (progn-form body)))))))))
        (if owners
            `((let ((,held nil))
                ,(reduce (lambda (form b)
                           `(unwind-protect ,form
                              (when ,held ,(drop-form (var-sym (car b)) (var-type (car b))))))
                         (reverse owners)
                         :initial-value form)))
            (list form))))))

(defun guard-binders (guard)
  "The `:p-bind` nodes of the `let`s in GUARD."
  (case (first guard)
    (:chain-let (pattern-binders (second guard)))
    (:binary (and (let-in-p guard)
                  (append (guard-binders (third guard)) (guard-binders (fourth guard)))))))

(defun gen-guard (guard then)
  "The form that THEN returns, where the condition GUARD holds."
  (cond ((eq (first guard) :chain-let)
         (destructuring-bind (pat scrutinee) (rest guard)
           (call-with-scrutinee scrutinee
             (lambda (m)
               (multiple-value-bind (tests bindings) (compile-pattern-at pat m scrutinee)
                 `(when ,(and-form tests)
                    ,@(bind-forms bindings (list (funcall then)) :owning t))))
             :owned (binds-whole-p pat)
             :patterns (list pat))))
        ((let-in-p guard)
         (gen-guard (third guard) (lambda () (gen-guard (fourth guard) then))))
        (t `(when ,(with-temps (gen guard)) ,(funcall then)))))

(defun tidy-cond (form)
  "(cond (t x)) is x, and a two-way COND with single-form branches is an IF."
  (let ((clauses (and (eq (car form) 'cond) (cdr form))))
    (cond ((null clauses) form)
          ((and (null (cdr clauses)) (eq (car (first clauses)) t))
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
        (and-form (guarded-tests tests bindings guard))))))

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
                          :owned (binds-whole-p pat)
                          :patterns (list pat)))))))

(defgen (:for pat iter body label)
  (multiple-value-bind (var wrap) (gen-parameter pat)
    ;; A number that a Vec or an iterator hands out is declared to be one, as
    ;; a `let` declares its own. (What counts through a range needs no telling:
    ;; the Lisp compiler works its type out from where it starts and ends.)
    (let ((type (and (simple-binding-p pat) (number-type (var-type (info pat :var)))))
          ;; `for x in row.iter_mut()`, where `x` says where an item is kept:
          ;; what the body goes through it to is marked (see *ROW-PLACES*)
          (place (and (simple-binding-p pat)
                      (locative-ref-p (ty-of pat))
                      (let ((variable (info pat :var)))
                        (and (eq (var-kind variable) :local)
                             ;; (`for mut x`: the name may be given another place)
                             (not (var-mut variable))
                             (list variable (make-symbol (symbol-name var))
                                   (list 'loc-value var)))))))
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
      (gen-loop node
                (lambda ()
                  (if place
                      (replace-in-code (second (third place)) (second place)
                                       (let ((*row-places* (cons place *row-places*)))
                                         (funcall wrap (body-forms body))))
                      (funcall wrap (body-forms body))))
                (lambda (forms)
                  (ecase (info node :iter)
                    (:range
                     (destructuring-bind (lo hi inclusive) (cdr iter)
                       (if (null hi)
                           ;; (the number after is worked out before the turn)
                           (destructuring-bind (high low) (number-limits (second (prune (ty-of iter))))
                             `(loop with coming of-type (integer * ,high) = ,(gen lo)
                                    for ,var ,@(when type `(of-type ,type)) = coming
                                    do (setf coming (number-after ,var ,high ,low))
                                       ,@forms))
                           `(loop for ,var from ,(gen lo)
                                  ,(if inclusive 'to 'below) ,(gen hi)
                                  do ,@forms))))
                    (:vec (if (needs-drop-p (ty-of pat))
                              ;; `for x in v`: each turn takes one out of the Vec,
                              ;; and what a `break` leaves there is dropped with it
                              (taking-loop (deref-all (gen-value iter) (ty-of iter))
                                           (ty-of pat) var forms)
                              ;; (an array that is `Copy` is copied, as it is
                              ;; wherever it is given away: the loop goes
                              ;; through its own, whatever the body does to
                              ;; the one that it was copied from)
                              `(loop for ,var ,@(when type `(of-type ,type))
                                     across ,(deref-all (gen-value iter) (ty-of iter))
                                     do ,@forms)))
                    (:vec-mut
                     (multiple-value-bind (vector inner) (deref-all (gen iter) (ty-of iter))
                       (cond ((container-type-p (second inner))
                              `(loop for ,var across ,vector do ,@forms))
                             (place (row-places-loop var (third place) vector forms))
                             (t `(do-iter (,var (vec-iter-mut ,vector)) ,@forms)))))
                    (:iter (iterating-loop pat iter var type forms
                                           (and place (third place))))))))))

(defun row-places-loop (var through row forms)
  "The loop of a `for` over the places of the items of ROW, a form for a
vector: `for x in row.iter_mut()` or `for x in &mut row`, where an item is
not a thing that is changed where it is, but a number or an enum or a
`Box<dyn Trait>`, so that `x` has to say where the item is kept. VAR is the
loop's variable and FORMS are its body, in which THROUGH is what was written
wherever the body goes through the variable (see *ROW-PLACES*). That is
written as the item where it lies in the row. So a body that does nothing
else with its variable, as most do, has no place made for it; and for one
that hands the place on, or keeps it, one is made in each turn, as a row
that is asked for its places makes them."
  (let* ((items (gensym "ITEMS"))
         (i (gensym "I"))
         (at (gensym "AT"))
         (item `(aref ,items ,at))
         (forms (replace-in-code item through forms)))
    `(let ((,items ,row))
       (loop for ,i of-type fixnum from 0 below (length ,items)
             ;; (LOOP steps one variable. A place or a closure that the body
             ;; makes, and that is kept after its turn, has to have one of its
             ;; own for where in the row it is.)
             do (let* ((,at ,i)
                       ,@(when (mentions-symbol-p var forms) `((,var (locative ,item)))))
                  ,@forms)))))

(defun taking-loop (items item-type var forms)
  "The loop of a `for` that has taken a row of things by value: ITEMS is the
form of the row, a vector, and what is in it is of the type ITEM-TYPE and has
to be dropped. Each turn takes one out of the row for VAR, and runs FORMS;
what the loop leaves there, when it is left early, is dropped with the row."
  (let ((row (gensym "ITEMS")) (i (gensym "I")))
    `(let ((,row ,items))
       (unwind-protect
            (loop for ,i from 0 below (length ,row)
                  do (let ((,var (shiftf (aref ,row ,i) '%moved)))
                       ,@forms))
         ,(drop-form row (list :vec item-type))))))

(defun owning-loop (owner owner-type iterator var type forms)
  "The loop of a `for` that has taken something by value which is not a row
of things, and has to be dropped: OWNER is its form, and it is of the type
OWNER-TYPE. ITERATOR makes, of a form for it, the form of the iterator that
hands out what VAR is given in each turn. The loop owns it: so it is dropped
when the loop is over, however it is left."
  (let ((own (gensym "OWNER")))
    `(let ((,own ,owner))
       (unwind-protect
            (do-iter (,var ,(funcall iterator own) ,@(when type (list type)))
              ,@forms)
         ,(drop-form own owner-type)))))

(defun iterating-loop (pat iter var type forms &optional through)
  "The loop of a `for` over ITER, which is neither counted through nor a
Vec. It hands out, in each turn, what the variable VAR is given, to be
declared to be of the Lisp type TYPE if that is one; FORMS are the body.
THROUGH is for an iterator that turns out to be the places of a row,
`row.iter_mut()`: see ROW-PLACES-LOOP.

What `for` goes through by value it takes, as a call takes its argument: a
place is left with nothing to drop. And then the loop owns it. A map, a set,
a queue or a heap is laid out as a row, which each turn takes one thing out
of. An iterator of the program's own is dropped when the loop is over, and
so is the receiving end of a channel."
  (let* ((whole (ty-of iter))
         (coerce (info iter :coerce))
         (how (and (consp coerce) (first coerce)))
         ;; (for one of the library's collections: the type, less any Box)
         (kind (and (eq how :hash-iter) (prune (second coerce)))))
    (flet ((plain ()
             ;; (what is behind a `&mut` has been made an iterator already)
             (let ((items (if (or (eq how :lent-items)
                                  ;; (of an enum, that is given where it is)
                                  (and (eq how :iter) (locative-ref-p whole)))
                              (gen-value iter)
                              (deref-all (gen-value iter) whole))))
               ;; `for x in row.iter_mut()`, where each `x` is a place
               (if (and through (consp items) (eq (car items) 'vec-iter-mut)
                        (consp (cdr items)) (null (cddr items)))
                   (row-places-loop var through (second items) forms)
                   `(do-iter (,var ,items ,@(when type (list type))) ,@forms)))))
      (cond ((and kind (ref-type-p kind)) (plain)) ; `for (key, value) in &map`
            ((and kind (std-kind-p kind 'receiver))
             (owning-loop (gen-taken iter) whole (lambda (own) (hash-iter-form own kind))
                          var type forms))
            (kind
             (if (needs-drop-p (ty-of pat))
                 (taking-loop (taken-row-form (values (deref-all (gen-taken iter) whole)) kind)
                              (ty-of pat) var forms)
                 (plain)))
            ;; an `impl Iterator` of the program's
            ((and (eq how :iter) (not (ref-type-p (prune whole))) (needs-drop-p whole))
             (owning-loop (gen-taken iter) whole (lambda (own) (user-iter-form own (second coerce)))
                          var type forms))
            ;; an `impl IntoIterator`, whose `into_iter` is given it: what that
            ;; makes is the loop's, if it is an iterator of the program's too
            ((eq how :into-iter)
             (let* ((made (cdr (assoc "IntoIter" (timpl-assoc (second coerce)) :test #'string=)))
                    (theirs (and made (iterator-impl made))))
               (if (and theirs (needs-drop-p made))
                   (owning-loop (into-iter-call (gen-taken iter) (second coerce)) made
                                (lambda (own) (user-iter-form own theirs))
                                var type forms)
                   (plain))))
            (t (plain))))))

(defun taken-row-form (form kind)
  "FORM computes a collection of the library's, of the type KIND, that a
`for` has taken by value. => a form for what is in it as a row, in the order
that it is gone through: a vector that each turn takes one thing out of. A
queue or a heap is that row already; of a map it is made, and holds an entry
for each key, the key and its value; of a set, each thing that is in it."
  (cond ((row-like-p kind) form)
        ((set-type-p kind) `(coerce (table-keys ,form) 'simple-vector))
        (t `(coerce (table-entries ,form) 'simple-vector))))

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

(defun taking-function (node make)
  "The function that the closure NODE is, which MAKE writes, and what that
takes. => (values captures function). It is written out twice: see \"What a
closure takes\" in drops.lisp."
  (let* ((*told-from* nil)
         (depth (or (info node :depth) (1+ (length *closure-frames*))))
         (frame (make-cframe :depth depth))
         (function (let ((*closure-frames* (cons frame *closure-frames*)))
                     (funcall make)))
         (captures (closure-captures frame (fifth node))))
    ;; a closure that moves something out of what it took can be called once
    (setf (info node :once) (and (cframe-moves frame) t)
          (info node :owning) (and (cl:some (lambda (capture) (needs-drop-p (path-type (car capture))))
                                            captures)
                                   t))
    (when captures
      (let ((*captures* (append captures *captures*))
            (*closure-frames* (cons (make-cframe :depth depth) *closure-frames*)))
        (setf function (funcall make))))
    (values captures function)))

(defgen (:closure params ret body &optional move)
  (multiple-value-call #'capture-forms
    (taking-function node (lambda () (gen-closure-function node)))))

;;; ------------------------------------------------------------------
;;; `async`
;;;
;;; The future that an `async` block is has the function that its body is, with
;;; an AWAIT for each `.await`: see rt-async.lisp, which cuts it there.

(defvar *async-task* nil
  "The variable that has the future whose body is being written.")

(defgen (:async closure whole)
  (let ((*async-task* (make-symbol "TASK")) (floats nil))
    (multiple-value-bind (captures function)
        (taking-function closure (lambda ()
                                   (multiple-value-bind (form its-floats)
                                       (gen-async-function (fourth closure))
                                     (setf floats its-floats)
                                     form)))
      (let ((made `(make-async-block ,function ,(captures-release captures)
                                     '(,(resolve (async-output (ty-of node))) . ,floats))))
        (if captures
            `(let ,(loop for (path . variable) in captures
                         collect (list variable (capture-take path)))
               ,made)
            made)))))

(defun gen-async-function (body)
  "The form of the function that BODY, that of an `async` block, is; and does it
work with any floats? The traps are masked by whoever polls it."
  (let* ((*fn-block* (make-symbol "ASYNC"))
         (*fn-block-used* nil)
         (*gen-loops* nil)
         (*uses-floats* nil)
         (forms (or (call-with-temps (lambda () (block-forms body))) (list nil))))
    (values `(async-lambda (,*async-task*)
               ,@(if *fn-block-used* `((block ,*fn-block* ,@forms)) forms))
            *uses-floats*)))

(defgen (:context)
  `(task-context ,*async-task*))

(defgen (:awaited poll)
  (destructuring-bind (future context) (third poll)
    (declare (ignore context))
    (let* ((variable (third (second future))) ; of (:pinned (:ref t variable))
           (form (if (async-output (ty-of variable))
                     `(await ,(gen-plain variable) ,*async-task*)
                     `(await-poll ,(gen-value poll)
                                  ,(field-accessor
                                    (first (variant-fields (poll-variant (ty-of poll) "Ready")))))))
           (number (number-type (ty-of node))))
      (if number `(the ,number ,form) form))))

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
