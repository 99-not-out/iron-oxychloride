;;;; check-expr.lisp -- type-checking expressions: literals, paths, calls,
;;;; methods, fields, operators, assignment

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Literals

(defun numeric-hint (expected)
  (and expected (numeric-type-p expected) expected))

(defcheck (:lit-int value suffix)
  (let ((ty (or suffix (fresh :int))))
    (when (and (not suffix) expected (integral-type-p expected))
      (unify ty expected))
    (push (list node ty nil) *int-literals*)
    ty))

(defcheck (:lit-float value suffix)
  (let ((ty (or suffix (fresh :float))) (x (and expected (prune expected))))
    (when (and (not suffix) x (or (float-type-p x) (and (tv-p x) (eq (tv-kind x) :float))))
      (unify ty x))
    ty))

(defcheck (:lit-bool value) :bool)
(defcheck (:lit-char value) :char)
(defcheck (:lit-str value) (str-ref))

;;; ------------------------------------------------------------------
;;; Paths

(defun type-named (name)
  "The type a path segment names: Self, a primitive, an alias, a struct or enum."
  (cond ((string= name "Self") *self-type*)
        ((type-name-keyword name))
        ((string= name "String") :string)
        ((gethash name (crate-aliases *crate*)))
        ((find-type-def name) (list :adt (adt-sym (find-type-def name))))))

(defun fn-value-type (sig) (list :fn (fsig-all-params sig) (fsig-ret sig)))

(defun resolve-value-path (node segs)
  "Type of a path used as a value (not a local variable); sets NODE's info."
  (let* ((n (length segs)) (name (car (last segs))) (builtin (builtin-variant segs)))
    (flet ((found (kind &rest more)
             (setf (info node :kind) kind)
             (loop for (k v) on more by #'cddr do (setf (info node k) v))))
      (cond
        ((eq builtin :none)
         (found :none)
         (list :option (if (third node) (resolve-type (first (third node))) (fresh))))
        (builtin
         (found :ctor-fn :ctor builtin)
         (let ((a (fresh)) (b (fresh)))
           (ecase builtin
             (:some (list :fn (list a) (list :option a)))
             (:ok (list :fn (list a) (list :result a b)))
             (:err (list :fn (list b) (list :result a b))))))
        ((= n 1)
         (let ((g (find-global name)) (f (find-fn name)) (adt (find-type-def name)))
           (cond (g (found :global :gvar g) (gvar-type g))
                 (f (found :fn :fsig f) (fn-value-type f))
                 ((and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :unit))
                  (found :unit-struct :adt adt)
                  (list :adt (adt-sym adt)))
                 ((and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :tuple))
                  (found :struct-fn :adt adt)
                  (list :fn (mapcar #'field-type (adt-fields adt)) (list :adt (adt-sym adt))))
                 (t (rust-error node "cannot find value `~A` in this scope" name)))))
        (t
         (multiple-value-bind (const-type const-value) (builtin-const segs)
           (if const-type
               (progn (found :literal :value const-value) const-type)
               (multiple-value-bind (adt variant) (resolve-adt-path segs node)
                 (cond
                   (variant
                    (ecase (variant-style variant)
                      (:unit (found :variant :variant variant) (list :adt (adt-sym adt)))
                      (:tuple (found :variant-fn :variant variant)
                       (list :fn (mapcar #'field-type (variant-fields variant))
                             (list :adt (adt-sym adt))))
                      (:named (rust-error node "`~{~A~^::~}` is a struct-like variant; write `~:*~{~A~^::~} { .. }`" segs))))
                   (t
                    (let* ((owner (adt-of (type-named (nth (- n 2) segs))))
                           (method (and owner (gethash name (adt-methods owner))))
                           (const (and owner (gethash name (adt-consts owner)))))
                      (cond (method (found :fn :fsig method) (fn-value-type method))
                            (const (found :global :gvar const) (gvar-type const))
                            (t
                             ;; a built-in function used as a value: .map(String::from)
                             (let ((bm (find-builtin-fn segs (mapcar #'resolve-type (third node)))))
                               (unless (and bm
                                            (not (functionp (bm-ret bm)))
                                            (notany (lambda (p)
                                                      (member (type-head p) '(:into-iter :range-bounds)))
                                                    (bm-params bm)))
                                 (rust-error node "cannot find `~{~A~^::~}` in this scope" segs))
                               (found :builtin-fn :bm bm)
                               (list :fn (bm-params bm) (bm-ret bm))))))))))))))))

(defcheck (:path segs targs)
  (let ((var (and (null (cdr segs)) (lookup-var (first segs)))))
    (cond (var (setf (info node :var) var) (var-type var))
          (t (resolve-value-path node segs)))))

;;; ------------------------------------------------------------------
;;; Calls

(defun check-arg (arg param)
  (cond ((and (consp param) (eq (car param) :into-iter))
         ;; anything `for` could loop over
         (let ((ty (prune (check-expr arg))) (item (second param)))
           (case (type-head ty)
             ((:iter :vec :array :slice) (must-unify arg item (second ty)))
             (:ref (let ((inner (prune (third ty))))
                     (if (member (type-head inner) '(:vec :array :slice))
                         (must-unify arg item (list :ref nil (second inner)))
                         (rust-error arg "`~A` is not an iterator" (type-string ty)))))
             (t (rust-error arg "`~A` is not an iterator" (type-string ty))))))
        ((and (consp param) (eq (car param) :peeled))
         ;; a value of this type behind any number of references
         (let ((actual (check-expr arg nil (second param))))
           (must-unify arg (second param) (peel actual))))
        ((equal param '(:range-bounds))
         ;; the range of indices given to Vec::drain: 1..3, 2.., ..
         (unless (eq (car arg) :range)
           (rust-error arg "expected a range of indices here, such as `1..3` or `..`"))
         (destructuring-bind (lo hi inclusive) (cdr arg)
           (declare (ignore inclusive))
           (when lo (check-expr lo :usize))
           (when hi (check-expr hi :usize))
           (setf (ty-of arg) (list :iter :usize)
                 (info arg :bounds) t)))
        (t (check-expr arg param))))

(defun check-args (node args params what)
  (unless (= (length args) (length params))
    (rust-error node "~A takes ~D argument~:P but ~D ~:*~[were~;was~:;were~] supplied"
                what (length params) (length args)))
  (loop for arg in args for param in params do (check-arg arg param)))

(defun check-indirect-call (node callee args)
  "Calling a closure or function value."
  (let ((ty (peel (check-expr callee))))
    (cond ((eq (type-head ty) :fn)
           (check-args node args (second ty) "this function")
           (setf (info node :call) :funcall)
           (third ty))
          ((tv-p ty)
           (let ((ret (fresh)))
             (must-unify node ty (list :fn (mapcar #'check-expr args) ret))
             (setf (info node :call) :funcall)
             ret))
          (t (rust-error node "expected a function, found `~A`" (type-string ty))))))

(defun check-path-call (node callee args expected)
  (let* ((segs (second callee))
         (n (length segs))
         (name (car (last segs)))
         (targs (mapcar #'resolve-type (third callee)))
         (builtin (builtin-variant segs))
         (x (and expected (prune expected))))
    (flet ((called (kind &rest more)
             (setf (info node :call) kind)
             (loop for (k v) on more by #'cddr do (setf (info node k) v))))
      (cond
        ((and (= n 1) (lookup-var name)) (check-indirect-call node callee args))
        ((eq builtin :some)
         (let ((a (cond (targs (first targs))
                        ((eq (type-head x) :option) (second x))
                        (t (fresh)))))
           (check-args node args (list a) "`Some`")
           (called :some)
           (list :option a)))
        ((member builtin '(:ok :err))
         (let ((a (cond (targs (first targs))
                        ((eq (type-head x) :result) (second x))
                        (t (fresh))))
               (b (cond ((second targs))
                        ((eq (type-head x) :result) (third x))
                        (t (fresh)))))
           (check-args node args (list (if (eq builtin :ok) a b)) "this variant")
           (called builtin)
           (list :result a b)))
        ((and (= n 1) (find-fn name))
         (let ((sig (find-fn name)))
           (check-args node args (fsig-params sig) (format nil "function `~A`" name))
           (called :fn :fsig sig)
           (fsig-ret sig)))
        (t
         (multiple-value-bind (adt variant) (resolve-adt-path segs node)
           (cond
             (variant
              (unless (eq (variant-style variant) :tuple)
                (rust-error node "`~{~A~^::~}` is not a tuple variant" segs))
              (check-args node args (mapcar #'field-type (variant-fields variant))
                          (format nil "variant `~{~A~^::~}`" segs))
              (called :variant :variant variant)
              (list :adt (adt-sym adt)))
             (adt
              (unless (eq (adt-style adt) :tuple)
                (rust-error node "`~A` is not a tuple struct; build it with `~:*~A { .. }`" name))
              (check-args node args (mapcar #'field-type (adt-fields adt))
                          (format nil "struct `~A`" name))
              (called :struct :adt adt)
              (list :adt (adt-sym adt)))
             (t
              (let* ((owner-type (and (> n 1) (type-named (nth (- n 2) segs))))
                     (owner (adt-of owner-type))
                     (method (and owner (gethash name (adt-methods owner))))
                     (bfn (and (not method) (find-builtin-fn segs targs))))
                (cond
                  (method
                   (check-args node args (fsig-all-params method)
                               (format nil "function `~A`" (fsig-name method)))
                   (called :fn :fsig method)
                   (fsig-ret method))
                  (bfn
                   (check-args node args (bm-params bfn) (format nil "`~{~A~^::~}`" segs))
                   (called :builtin :bm bfn)
                   (bm-result bfn node))
                  ((and owner-type args (not owner))
                   ;; i32::pow(2, 3), f64::sqrt(x): a method call in disguise
                   (let ((rewrite (list :method-call (first args) name nil (rest args))))
                     (setf (gethash rewrite *locs*) (node-loc node))
                     (called :rewrite :rewrite rewrite)
                     (let ((ty (check-expr rewrite expected)))
                       (unless (unify (peel (ty-of (first args))) owner-type)
                         (type-mismatch (first args) owner-type (ty-of (first args))))
                       ty)))
                  (t (rust-error node "cannot find function `~{~A~^::~}` in this scope" segs))))))))))))

(defcheck (:call callee args)
  (if (eq (car callee) :path)
      (check-path-call node callee args expected)
      (check-indirect-call node callee args)))

;;; ------------------------------------------------------------------
;;; Places and mutability

(defun through-refs (ty)
  "How a value of type TY reaches what it refers to: :mut, :shared or :owned."
  (let ((ty (prune ty)))
    (loop
      (case (type-head ty)
        (:ref (return (if (second ty) :mut :shared)))
        (:box (setf ty (prune (second ty))))
        (t (return :owned))))))

(defun place-problem (expr)
  "NIL if EXPR's own storage may be mutated; otherwise a string saying why not."
  (case (car expr)
    (:path
     (let ((var (info expr :var)) (g (info expr :gvar)))
       (cond (var (and (not (var-mut var))
                       (format nil "`~A` is not declared as mutable (write `let mut ~:*~A`)" (var-name var))))
             (g (and (not (gvar-mutable g))
                     (format nil "`~A` is not a `static mut`" (gvar-name g))))
             (t "it is not a variable"))))
    ((:field :index) (reach-problem (second expr)))
    (:unary (and (eq (second expr) :deref) (reach-problem (third expr))))
    (t nil)))

(defun reach-problem (expr)
  "NIL if what EXPR leads to (through any references) may be mutated."
  (ecase (through-refs (ty-of expr))
    (:mut nil)
    (:shared "it is behind a `&` reference")
    (:owned (place-problem expr))))

(defun place-expr-p (expr)
  (or (member (car expr) '(:field :index))
      (and (eq (car expr) :path) (or (info expr :var) (info expr :gvar)) t)
      (and (eq (car expr) :unary) (eq (second expr) :deref))))

;;; ------------------------------------------------------------------
;;; Method calls

(defun deref-chain (ty)
  "TY, then what each auto-deref step reaches."
  (let ((ty (prune ty)))
    (cons ty (and (member (type-head ty) '(:ref :box))
                  (deref-chain (if (eq (car ty) :ref) (third ty) (second ty)))))))

(defun lookup-method (node recv-type name targs expected)
  "Returns (values callee self-type): CALLEE is an FSIG or a BM."
  (let ((chain (deref-chain recv-type)))
    (dolist (ty chain)
      (when (and (tv-p ty) (eq (tv-kind ty) :any))
        (rust-error node "type annotations needed: the receiver's type must be known to call `.~A()`" name))
      (let* ((adt (adt-of ty))
             (found (or (and adt (gethash name (adt-methods adt)))
                        (find-builtin-method ty name targs expected))))
        (when found
          (when (and (fsig-p found) (null (fsig-self-kind found)))
            (rust-error node "`~A` is an associated function, not a method; call it as `~A(..)`"
                        name (fsig-name found)))
          (return-from lookup-method (values found ty)))))
    (let* ((inner (car (last chain)))
           (universal (universal-method inner name)))
      (if universal
          (values universal inner)
          (rust-error node "no method named `~A` found for type `~A`" name (type-string recv-type))))))

(defcheck (:method-call recv name targs args)
  (let ((recv-type (check-expr recv))
        (targs (mapcar #'resolve-type targs)))
    (multiple-value-bind (callee self-type) (lookup-method node recv-type name targs expected)
      (let* ((user (fsig-p callee))
             (self-kind (if user (fsig-self-kind callee) (bm-self callee))))
        (when (eq self-kind :mut)
          (let ((problem (reach-problem recv)))
            (when problem
              (rust-error node "cannot call `.~A()`, which needs `&mut self`: ~A" name problem))))
        (check-args node args (if user (fsig-params callee) (bm-params callee))
                    (format nil "method `~A`" name))
        (setf (info node :callee) callee
              (info node :self-type) self-type
              (info node :self-kind) self-kind)
        (if user (fsig-ret callee) (bm-result callee node))))))

;;; ------------------------------------------------------------------
;;; Fields and indexing

(defcheck (:field base name)
  (let* ((base-type (check-expr base)) (inner (peel base-type)))
    (cond ((tv-p inner)
           (rust-error node "type annotations needed: the type of this value must be known to access `.~A`" name))
          ((eq (type-head inner) :tuple)
           (let ((i (parse-integer name :junk-allowed t)))
             (unless (and i (< i (length (cdr inner))))
               (rust-error node "no field `~A` on type `~A`" name (type-string inner)))
             (setf (info node :tuple-index) i)
             (nth i (cdr inner))))
          (t
           (let* ((adt (adt-of inner))
                  (field (and adt (eq (adt-kind adt) :struct)
                              (find name (adt-fields adt) :key #'field-name :test #'string=))))
             (unless field
               (rust-error node "no field `~A` on type `~A`~:[~; (it is a method: call it with `()`)~]"
                           name (type-string base-type) (and adt (gethash name (adt-methods adt)))))
             (setf (info node :field) field)
             (field-type field))))))

(defcheck (:index base index)
  (let* ((base-type (check-expr base)) (inner (peel base-type)))
    (cond ((tv-p inner)
           (rust-error node "type annotations needed: the type of this value must be known to index it"))
          ((eq (car index) :range)
           (destructuring-bind (lo hi inclusive) (cdr index)
             (declare (ignore inclusive))
             (when lo (check-expr lo :usize))
             (when hi (check-expr hi :usize))
             (cond ((member inner '(:str :string)) (setf (info node :slice) :str) :str)
                   ((member (type-head inner) '(:vec :array :slice))
                    (setf (info node :slice) :vec)
                    (list :slice (second inner)))
                   (t (rust-error node "cannot slice a value of type `~A`" (type-string base-type))))))
          ((member (type-head inner) '(:vec :array :slice))
           (check-expr index :usize)
           (second inner))
          (t (rust-error node "cannot index into a value of type `~A`" (type-string base-type))))))

;;; ------------------------------------------------------------------
;;; Operators

(defparameter *op-names*
  '(:add "+" :sub "-" :mul "*" :div "/" :rem "%" :bit-and "&" :bit-or "|" :bit-xor "^"
    :shl "<<" :shr ">>" :eq "==" :ne "!=" :lt "<" :gt ">" :le "<=" :ge ">=" :and "&&" :or "||"))

(defun orderable-p (ty)
  (let ((ty (peel ty)))
    (or (numeric-type-p ty) (member ty '(:char :bool :str :string :unit))
        (and (consp ty)
             (case (car ty)
               ((:tuple) (every #'orderable-p (cdr ty)))
               ((:vec :array :slice :option) (orderable-p (second ty)))
               (t nil))))))

(defcheck (:unary op operand)
  (ecase op
    (:neg
     (let ((ty (peel (check-expr operand nil (numeric-hint expected)))))
       (when (eq (car operand) :lit-int)
         (let ((entry (assoc operand *int-literals*))) (when entry (setf (third entry) t))))
       (defer (let ((ty (prune ty)))
                (unless (or (float-type-p ty) (and (int-type-p ty) (int-signed-p ty)))
                  (rust-error node "cannot apply unary operator `-` to type `~A`" (type-string ty)))))
       ty))
    (:not
     (let ((ty (peel (check-expr operand nil (and expected (not (eq (type-head (prune expected)) :ref))
                                                 expected)))))
       (defer (let ((ty (prune ty)))
                (unless (or (eq ty :bool) (int-type-p ty))
                  (rust-error node "cannot apply unary operator `!` to type `~A`" (type-string ty)))))
       ty))
    (:deref
     (let ((ty (prune (check-expr operand))))
       (case (type-head ty)
         (:ref (third ty))
         (:box (second ty))
         (t (if (tv-p ty)
                (rust-error node "type annotations needed: cannot dereference a value of unknown type")
                (rust-error node "type `~A` cannot be dereferenced" (type-string ty)))))))))

(defcheck (:ref mut operand)
  (let* ((x (and expected (prune expected)))
         (inner (check-expr operand nil (and (ref-type-p x) (third x)))))
    (when mut
      (let ((problem (and (place-expr-p operand) (place-problem operand))))
        (when problem (rust-error node "cannot borrow as mutable: ~A" problem))))
    (list :ref mut inner)))

(defcheck (:binary op lhs rhs)
  (let ((op-name (getf *op-names* op)))
    (case op
      ((:and :or) (check-expr lhs :bool) (check-expr rhs :bool) :bool)
      ((:eq :ne :lt :gt :le :ge)
       (let* ((l (peel (check-expr lhs)))
              (r (peel (check-expr rhs nil l))))
         (unless (or (and (member l '(:str :string)) (member r '(:str :string)))
                     (unify l r))
           (rust-error node "mismatched types: cannot compare `~A` with `~A`"
                       (type-string l) (type-string r)))
         (unless (member op '(:eq :ne))
           (defer (unless (orderable-p l)
                    (rust-error node "binary operation `~A` cannot be applied to type `~A`"
                                op-name (type-string l)))))
         :bool))
      ((:shl :shr)
       (let ((l (peel (check-expr lhs nil (numeric-hint expected))))
             (r (peel (check-expr rhs))))
         (defer (unless (and (int-type-p (prune l)) (int-type-p (prune r)))
                  (rust-error node "no implementation for `~A ~A ~A`"
                              (type-string l) op-name (type-string r))))
         l))
      (t
       (let ((l (peel (check-expr lhs nil (numeric-hint expected)))))
         (cond ((and (eq op :add) (eq l :string))
                (check-expr rhs (str-ref))
                (setf (info node :op) :concat)
                :string)
               (t
                (let ((r (peel (check-expr rhs nil l))))
                  (unless (unify l r)
                    (rust-error node "mismatched types: cannot apply `~A` to `~A` and `~A`"
                                op-name (type-string l) (type-string r)))
                  (defer (let ((ty (prune l)))
                           (unless (or (int-type-p ty) (float-type-p ty)
                                       (and (eq ty :bool) (member op '(:bit-and :bit-or :bit-xor))))
                             (rust-error node "binary operation `~A` cannot be applied to type `~A`"
                                         op-name (type-string ty)))
                           (when (and (float-type-p ty) (member op '(:bit-and :bit-or :bit-xor)))
                             (rust-error node "no implementation for `~A ~A ~:*~:*~A`"
                                         (type-string ty) op-name))))
                  l))))))))

;;; ------------------------------------------------------------------
;;; Assignment

(defun check-assignable (node lhs)
  (unless (place-expr-p lhs)
    (rust-error node "invalid left-hand side of assignment"))
  (let ((problem (place-problem lhs)))
    (when problem (rust-error node "cannot assign to this: ~A" problem))))

(defcheck (:assign lhs rhs)
  (cond ((equal lhs '(:path ("_") nil))
         (check-expr rhs)
         (setf (info node :discard) t))
        (t
         (let ((ty (check-expr lhs)))
           (check-assignable node lhs)
           (check-expr rhs ty))))
  :unit)

(defcheck (:op-assign op lhs rhs)
  (let ((ty (prune (check-expr lhs))) (op-name (getf *op-names* op)))
    (check-assignable node lhs)
    (when (ref-type-p ty)
      (rust-error node "binary assignment operation `~A=` cannot be applied to type `~A`; dereference it first, as in `*x ~A= ..`"
                  op-name (type-string ty) op-name))
    (cond ((and (eq op :add) (eq ty :string))
           (check-expr rhs (str-ref))
           (setf (info node :op) :concat))
          ((member op '(:shl :shr))
           (let ((r (check-expr rhs)))
             (defer (unless (and (int-type-p (prune ty)) (int-type-p (peel r)))
                      (rust-error node "no implementation for `~A ~A= ~A`"
                                  (type-string ty) op-name (type-string r))))))
          (t
           ;; `x += &y` is fine: the operators are implemented for references too
           (let ((r (peel (check-expr rhs nil ty))))
             (unless (unify ty r)
               (rust-error rhs "mismatched types: cannot apply `~A=` to `~A` and `~A`"
                           op-name (type-string ty) (type-string r))))
           (defer (let ((ty (prune ty)))
                    (unless (or (int-type-p ty) (float-type-p ty)
                                (and (eq ty :bool) (member op '(:bit-and :bit-or :bit-xor))))
                      (rust-error node "binary assignment operation `~A=` cannot be applied to type `~A`"
                                  op-name (type-string ty)))))))
    :unit))
