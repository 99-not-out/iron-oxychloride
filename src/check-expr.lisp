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
;; b"tide" is a `&[u8; 4]`
(defcheck (:lit-bytes value) (list :ref nil (list :array :u8 (length value))))

;;; ------------------------------------------------------------------
;;; Paths

(defun builtin-type-name (ty)
  "What Rust code calls the built-in type TY in a path: i32, String, Vec.
NIL for any other type."
  (let ((ty (prune ty)))
    (cond ((or (int-type-p ty) (float-type-p ty) (member ty '(:bool :char)))
           (string-downcase (symbol-name ty)))
          ((eq ty :string) "String")
          ((eq ty :str) "str")
          ((opaque-type-p ty) (cdr (assoc ty *opaque-types*)))
          (t (case (type-head ty)
               (:vec "Vec")
               (:option "Option")
               (:result "Result")
               (:box "Box"))))))

(defun builtin-path (segs owner-type)
  "SEGS is a path such as `T::from`, where the type parameter T (or Self)
stands for OWNER-TYPE. If that is a built-in type, the path as it would be
written for it, `u64::from`: what the built-in functions are found by."
  (let* ((n (length segs))
         (owner-name (and (> n 1) (nth (- n 2) segs)))
         (known (and owner-name owner-type
                     (or (string= owner-name "Self")
                         (assoc owner-name *type-env* :test #'string=))
                     (builtin-type-name owner-type))))
    (if known
        (append (butlast segs 2)
                (let ((cut (search "::" known))) ; io::Error is two names
                  (if cut (list (subseq known 0 cut) (subseq known (+ cut 2))) (list known)))
                (last segs))
        segs)))

(defun path-owner-type (segs type-targs)
  "The type that SEGS, the path of a function, says it belongs to: the Vec of
`Vec::new`. `io::Error::new` is the standard library's, whatever else the
program calls Error, and so is `std::time::Duration::new`."
  (let* ((written (butlast segs))
         (full (imported-path written)))
    (or (and (cdr full)
             (or (opaque-type-named (car (last full)) (nth (- (length full) 2) full) t)
                 (and (member (first full) '("std" "core") :test #'string=)
                      (opaque-type-named (car (last full))))))
        (type-named (car (last written)) type-targs))))

(defun type-named (name &optional targs)
  "The type a path segment names: Self, a primitive, an alias, a struct or
enum. TARGS are the types of a turbofish on it, as in `Pair::<i32>::new`; the
type arguments of a generic struct or enum are otherwise left to inference."
  (cond ((string= name "Self") *self-type*)
        ((type-name-keyword name))
        ((string= name "String") :string)
        ((string= name "str") :str)
        ((cdr (assoc name *type-env* :test #'string=)))
        ((alias-type name targs))
        ((find-type-def name)
         (let ((ty (adt-type (find-type-def name))))
           (loop for given in targs
                 for arg in (cddr ty)
                 do (unify arg given))
           ty))
        ((opaque-type-named name))))

(defun fn-value-type (sig) (list :fn (fsig-all-params sig) (fsig-ret sig)))

(defun resolve-value-path (node segs)
  "Type of a path used as a value (not a local variable); sets NODE's info."
  (let* ((n (length segs)) (name (car (last segs))) (builtin (builtin-variant segs))
         (*call-site* (cons node (and (eq (car node) :path) (mapcar #'resolve-type (third node))))))
    (labels ((found (kind &rest more)
               (setf (info node :kind) kind)
               (loop for (k v) on more by #'cddr do (setf (info node k) v)))
             (turbofish (ty)
               ;; Wrapper::<i32>(5), Shape::<f64>::Dot
               (loop for syn in (or (fourth node) (third node))
                     for arg in (cddr ty)
                     do (must-unify node arg (resolve-type syn)))
               ty)
             (variant-value (variant ty)
               (ecase (variant-style variant)
                 (:unit (found :variant :variant variant) (turbofish ty))
                 (:tuple (found :variant-fn :variant variant)
                  (list :fn (mapcar #'field-type (variant-fields variant)) (turbofish ty)))
                 (:named (rust-error node "`~{~A~^::~}` is a struct-like variant; write `~:*~{~A~^::~} { .. }`"
                                     (written-path segs))))))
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
                 (f (let ((sig (if (gfn-p f)  ; largest::<i32>, or just `largest`
                                   (use-gfn f node :targs (mapcar #'resolve-type (third node)))
                                   f)))
                      (found :fn :fsig sig)
                      (fn-value-type sig)))
                 ((and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :unit))
                  (multiple-value-bind (adt variant ty) (located adt nil)
                    (declare (ignore variant))
                    (found :unit-struct :adt adt)
                    (turbofish ty)))
                 ((and adt (eq (adt-kind adt) :struct) (eq (adt-style adt) :tuple))
                  (when (constructor-private-p adt)
                    (coded-error (name-loc node) "E0603" "tuple struct constructor `~A` is private"
                                 (adt-name adt)))
                  (multiple-value-bind (adt variant ty) (located adt nil)
                    (declare (ignore variant))
                    (found :struct-fn :adt adt)
                    (list :fn (mapcar #'field-type (adt-fields adt)) (turbofish ty))))
                 (t
                  ;; a variant that `use` brought into scope; or a constant or a
                  ;; function of the standard library
                  (multiple-value-bind (adt variant) (imported-variant name)
                    (if variant
                        (multiple-value-bind (adt variant ty) (located adt variant)
                          (declare (ignore adt))
                          (variant-value variant ty))
                        (multiple-value-bind (const-type const-value) (builtin-const segs)
                          (let ((bm (and (not const-type)
                                         (builtin-fn-value segs (mapcar #'resolve-type (third node))))))
                            (cond (const-type (found :literal :value const-value) const-type)
                                  (bm (found :builtin-fn :bm bm)
                                      (list :fn (bm-params bm) (bm-ret bm)))
                                  ((folded-p name)
                                   ;; a struct with named fields, a trait, an alias
                                   (rust-error node "expected a value, found `~A`"
                                               (shown-name name)))
                                  (t (unresolved-name node segs :value)))))))))))
        (t
         (multiple-value-bind (const-type const-value) (builtin-const segs)
           (if const-type
               (progn (found :literal :value const-value) const-type)
               (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs node)
                 (declare (ignore adt))
                 (cond
                   (variant (variant-value variant adt-type))
                   (t
                    (let* ((owner-type (type-named (nth (- n 2) segs)
                                                   (mapcar #'resolve-type (fourth node))))
                           (owner (and (not (default-self-path-p (nth (- n 2) segs)))
                                       (adt-of owner-type)))
                           (method (and owner
                                        (inherent-method owner-type name node
                                                         (mapcar #'resolve-type (third node)))))
                           ;; Lorry::WHEELS may be the trait's: `impl Vehicle for Lorry`
                           (const (or (and owner (gethash name (adt-consts owner)))
                                      (and owner-type (trait-const owner-type name))))
                           (candidates (and owner-type (not method) (not const)
                                            (trait-function-candidates owner-type name))))
                      (cond (method (found :fn :fsig method) (fn-value-type method))
                            (const (check-member-privacy const node name)
                                   (found :global :gvar const) (gvar-type const))
                            ((and candidates (null (cdr candidates)))
                             (found :fn :fsig (cdr (first candidates)))
                             (fn-value-type (cdr (first candidates))))
                            ((and (= n 2) (null owner-type) (string= name "from")
                                  (eq (find-trait (first segs)) (std-trait "From")))
                             ;; .map_err(From::from)
                             (let ((bm (from-function node)))
                               (found :builtin-fn :bm bm)
                               (list :fn (bm-params bm) (bm-ret bm))))
                            (t
                             ;; a built-in function used as a value: .map(String::from)
                             (let ((bm (builtin-fn-value segs (mapcar #'resolve-type (third node)))))
                               (unless bm
                                 (let* ((trait (and (= n 2) (null owner-type) (find-trait (first segs))))
                                        (tm (and trait (gethash name (trait-methods trait)))))
                                   ;; Solid::volume, not called: whose volume?
                                   (when tm
                                     (rust-error node "`~{~A~^::~}` cannot be used as a value here, only called; write ~
                                                       ~:[`<Type as ~A>::~A`~;a closure, `|x| x.~*~A()`~]"
                                                 (written-path segs) (tmethod-self-kind tm)
                                                 (trait-name trait) name)))
                                 (progn
                                   (unresolved-path segs)
                                   (rust-error node "cannot find `~{~A~^::~}` in this scope"
                                               (written-path segs))))
                               (found :builtin-fn :bm bm)
                               (list :fn (bm-params bm) (bm-ret bm))))))))))))))))

(defcheck (:path segs targs &optional type-targs)
  (let ((var (and (null (cdr segs)) (lookup-var (first segs) (node-hygiene node)))))
    (cond (var (setf (info node :var) var) (var-type var))
          ;; what the path means where it is written: see modules.lisp
          (t (resolve-value-path node (fold-value-path segs :value))))))

;;; ------------------------------------------------------------------
;;; Calls

(defun fit-iterable (arg ty item)
  "ARG, of type TY, stands where anything `for` could loop over is wanted,
with items of the type ITEM."
  (let ((ty (prune ty)))
    (loop while (eq (type-head ty) :box) do (setf ty (prune (second ty))))
    (let ((entries (hash-iteration ty))) ; a HashMap or a HashSet, or a reference to one
      (when entries
        (must-unify arg item entries)
        (setf (info arg :coerce) (list :hash-iter ty))
        (return-from fit-iterable)))
    (case (type-head ty)
      ((:iter :vec :array :slice) (must-unify arg item (second ty)))
      (:ref (let ((inner (prune (third ty))))
              (if (member (type-head inner) '(:vec :array :slice))
                  (must-unify arg item (list :ref nil (second inner)))
                  (rust-error arg "`~A` is not an iterator" (type-string ty)))))
      (t (let ((impl (iterator-impl ty)))  ; a type of yours with `impl Iterator`
           (unless impl (rust-error arg "`~A` is not an iterator" (type-string ty)))
           (must-unify arg item (iterator-item-type impl))
           (setf (info arg :coerce) (list :iter impl)))))))

(defun check-arg (arg param)
  (cond ((and (consp param) (eq (car param) :into-iter))
         ;; anything `for` could loop over
         (fit-iterable arg (check-expr arg) (second param)))
        ((and (consp param) (eq (car param) :peeled))
         ;; a value of this type behind any number of references
         (let ((actual (check-expr arg nil (second param))))
           (must-unify arg (second param) (peel actual))
           (when (rc-layer-p actual)    ; an `&Rc<T>`, or a guard, where a `&T` will do
             (setf (info arg :coerce) (list :deref actual)))))
        ((and (consp param) (eq (car param) :key))
         ;; what a HashMap is asked about: a reference to a key
         (check-key-argument arg (second param)))
        ((equal param '(:path-like))
         ;; whatever will do for a path: a &str, a String, a PathBuf ...
         (require-path-like arg (check-expr arg)))
        ((equal param '(:bytes-like))
         ;; and for what is written to a file: text, or bytes
         (require-bytes-like arg (check-expr arg)))
        ((equal param '(:error-payload)) (check-error-payload arg))
        ;; what an integer can be made `from`: an integer, or a bool
        ((equal param '(:int-or-bool))
         (let ((ty (prune (check-expr arg))))
           (unless (eq ty :bool) (must-unify arg (fresh :int) ty))))
        ;; what a Command is given: see builtins-process.lisp
        ((equal param '(:stdio-like)) (require-stdio-like arg (check-expr arg)))
        ((equal param '(:path-likes)) (require-path-likes arg (check-expr arg)))
        ((equal param '(:path-like-pairs)) (require-path-like-pairs arg (check-expr arg)))
        ((and (consp param) (member (car param) '(:reader :writer)))
         (check-io-argument arg param))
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

(defun coerce-args (args params)
  "ARGS were checked already, with nothing expected of them (to see which of
several functions they fit). Hold each to its parameter type."
  (loop for arg in args
        for param in params
        do (cond ((and (consp param) (eq (car param) :into-iter))
                  (fit-iterable arg (ty-of arg) (second param)))
                 ((and (consp param) (eq (car param) :peeled))
                  (must-unify arg (second param) (peel (ty-of arg))))
                 ((equal param '(:path-like)) (require-path-like arg (ty-of arg)))
                 ((equal param '(:bytes-like)) (require-bytes-like arg (ty-of arg)))
                 ((equal param '(:int-or-bool))
                  (let ((ty (prune (ty-of arg))))
                    (unless (eq ty :bool) (must-unify arg (fresh :int) ty))))
                 ((equal param '(:stdio-like)) (require-stdio-like arg (ty-of arg)))
                 ((equal param '(:path-likes)) (require-path-likes arg (ty-of arg)))
                 ((equal param '(:path-like-pairs)) (require-path-like-pairs arg (ty-of arg)))
                 ((or (equal param '(:range-bounds)) (equal param '(:error-payload))
                      (and (consp param) (member (car param) '(:reader :writer :key))))
                  (check-arg arg param))
                 (t (coerce-to arg (ty-of arg) param)))))

(defun check-iter-argument (arg param)
  "ARG is passed for a parameter declared to take anything that can be looped
over, `impl IntoIterator<Item = T>`: the function gets an iterator."
  (let ((ty (check-expr arg)))
    (fit-iterable arg ty (second (prune param)))
    (unless (or (info arg :coerce) (eq (type-head (peel ty)) :iter))
      (setf (info arg :coerce) (list :as-iter)))))

(defun check-args (node args params what &optional conversions)
  "Check the arguments ARGS of the call NODE against the parameter types
PARAMS. CONVERSIONS says which parameters were declared `impl Into<T>`, and
which `impl IntoIterator`."
  (unless (= (length args) (length params))
    (rust-error node "~A takes ~D argument~:P but ~D ~:*~[were~;was~:;were~] supplied"
                what (length params) (length args)))
  (if (info node :args-checked)
      (coerce-args args params)
      (loop for arg in args
            for param in params
            do (case (pop conversions)
                 (:into (check-into-argument arg param))
                 (:iter (check-iter-argument arg param))
                 (:view (check-view-argument arg param))
                 (t (check-arg arg param))))))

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
  (let* ((written (second callee))
         ;; what the path means where it is written (see modules.lisp), unless
         ;; it is a variable
         (hygiene (node-hygiene callee))
         (segs (if (and (null (cdr written)) (lookup-var (first written) hygiene))
                   written
                   (fold-value-path written :function)))
         (n (length segs))
         (name (car (last segs)))
         (targs (mapcar #'resolve-type (third callee)))
         (type-targs (mapcar #'resolve-type (fourth callee)))
         (builtin (builtin-variant segs))
         (x (and expected (prune expected)))
         (*call-site* (cons node targs)))
    (flet ((called (kind &rest more)
             (setf (info node :call) kind)
             (loop for (k v) on more by #'cddr do (setf (info node k) v))))
      (cond
        ((and (= n 1) (lookup-var name hygiene)) (check-indirect-call node callee args))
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
         (let* ((f (find-fn name))
                ;; a generic function: its signature for the types of this call
                (sig (if (gfn-p f) (use-gfn f node :targs targs) f)))
           (check-args node args (fsig-params sig) (format nil "function `~A`" (car (last written)))
                       (fsig-conv sig))
           (settle-use sig)
           (called :fn :fsig sig)
           (fsig-ret sig)))
        ;; std::path::Path::new(..) is the standard library's, whatever the
        ;; program calls `Path`
        ((and (member (first segs) '("std" "core" "alloc") :test #'string=)
              (find-builtin-fn segs targs))
         (let ((bfn (find-builtin-fn segs targs)))
           (check-args node args (bm-params bfn) (format nil "`~{~A~^::~}`" segs))
           (called :builtin :bm bfn)
           (bm-result bfn node)))
        (t
         (multiple-value-bind (adt variant adt-type) (resolve-adt-path segs node)
           ;; Wrapper::<i32>(5), Shape::<f64>::Circle(1.0)
           (when adt
             (loop for given in (or type-targs targs)
                   for arg in (cddr adt-type)
                   do (must-unify node arg given))
             (when (and x (eq (type-head x) :adt)) ; what is wanted says what the fields are
               (unify adt-type x)))
           (cond
             (variant
              (unless (eq (variant-style variant) :tuple)
                (rust-error node "`~{~A~^::~}` is not a tuple variant" written))
              (check-args node args (mapcar #'field-type (variant-fields variant))
                          (format nil "variant `~{~A~^::~}`" written))
              (called :variant :variant variant)
              adt-type)
             (adt
              (unless (eq (adt-style adt) :tuple)
                (rust-error node "`~A` is not a tuple struct; build it with `~:*~A { .. }`"
                            (car (last written))))
              ;; it cannot be made by someone who may not name all of it
              (when (constructor-private-p adt)
                (coded-error (name-loc callee) "E0603" "tuple struct constructor `~A` is private"
                             (adt-name adt)))
              (check-args node args (mapcar #'field-type (adt-fields adt))
                          (format nil "struct `~A`" (car (last written))))
              (called :struct :adt adt)
              adt-type)
             (t
              (let* ((owner-name (and (> n 1) (nth (- n 2) segs)))
                     (owner-type (and owner-name (path-owner-type segs type-targs)))
                     (owner (and (not (default-self-path-p owner-name)) (adt-of owner-type)))
                     (method (and owner (inherent-method owner-type name node targs)))
                     ;; Shape::area(&c): the path names a trait. std::io::Write is
                     ;; the library's, whatever the program calls Write
                     (trait (and owner-name (not owner-type)
                                 (or (and (member (first segs) '("std" "core") :test #'string=)
                                          (std-trait owner-name))
                                     (find-trait owner-name))))
                     ;; Point::from(x), Lorry::parked("LRY 1"): a function of one of the type's traits
                     (candidates (and owner-type (not method)
                                      (trait-function-candidates owner-type name)))
                     ;; T::from(n), where T turns out to be u64: u64::from(n)
                     (builtin-segs (builtin-path segs owner-type))
                     (chosen (and candidates
                                  (choose-candidate node args candidates
                                                    (format nil "function `~{~A~^::~}`" written)
                                                    :optional (and (find-builtin-fn builtin-segs targs) t)
                                                    :expected x)))
                     (bfn (and (not method) (not chosen) (not trait)
                               (find-builtin-fn builtin-segs targs))))
                (cond
                  (method
                   (check-args node args (fsig-all-params method)
                               (format nil "function `~A`" (fsig-name method))
                               (fsig-all-conv method))
                   (settle-use method)
                   (called :fn :fsig method)
                   (fsig-ret method))
                  (chosen
                   (unify (timpl-self-type (car chosen)) owner-type)
                   (settle-use (cdr chosen))
                   (called :fn :fsig (cdr chosen))
                   (fsig-ret (cdr chosen)))
                  ((and trait args (trait-std trait)
                        (member (trait-name trait) *io-traits* :test #'string=))
                   ;; io::Write::flush(&mut out): a method, called the long way round
                   (let ((rewrite (list :method-call (first args) name nil (rest args))))
                     (setf (gethash rewrite *locs*) (node-loc node))
                     (called :rewrite :rewrite rewrite)
                     (check-expr rewrite expected)))
                  (trait (check-trait-call node trait name args expected))
                  ((and owner-type (null args) (string= name "default") (null bfn)
                        (has-default-p owner-type))
                   ;; Settings::default(), by way of #[derive(Default)]
                   (called :builtin :bm (make-bm nil nil owner-type
                                                 (lambda () (default-form owner-type))))
                   owner-type)
                  (bfn
                   ;; `Box::new(|| ..)` where a `Box<dyn Fn()>` is wanted: that
                   ;; is what the closure is written for
                   (let ((ret (bm-ret bfn)))
                     (when (and (consp ret) (eq (car ret) :box) (eq (type-head x) :box)
                                (eq (type-head (prune (second x))) :fn)
                                (equal (bm-params bfn) (list (second ret)))
                                (eq (car (first args)) :closure))
                       (unify (second ret) (second x))))
                   (check-args node args (bm-params bfn) (format nil "`~{~A~^::~}`" written))
                   (called :builtin :bm bfn)
                   (let ((ret (bm-result bfn node)))
                     ;; Vec::new() for a T that is Vec<u8>: a Vec<u8>
                     (unless (eq builtin-segs segs) (unify ret owner-type))
                     ;; Vec::<u8>::new(): the type is written out, and what
                     ;; makes one of it makes that
                     (when (and (fourth callee)
                                (member name '("new" "with_capacity" "default" "from" "from_iter")
                                        :test #'string=))
                       (let ((named (handler-case
                                        (resolve-type (list :t-path (butlast written) (fourth callee)))
                                      (rust-compile-error () nil))))
                         (when named (unify ret named))))
                     ret))
                  ((and owner-type args (not owner))
                   ;; i32::pow(2, 3), f64::sqrt(x): a method call in disguise
                   (let ((rewrite (list :method-call (first args) name nil (rest args))))
                     (setf (gethash rewrite *locs*) (node-loc node))
                     (called :rewrite :rewrite rewrite)
                     (let ((ty (check-expr rewrite expected)))
                       (unless (unify (peel (ty-of (first args))) owner-type)
                         (type-mismatch (first args) owner-type (ty-of (first args))))
                       ty)))
                  ((and (= n 1) (not (folded-p name)))
                   (unresolved-name callee written :function))
                  ((and (= n 1) (not (lookup-var name hygiene)))
                   ;; a struct with named fields, a constant, a trait
                   (rust-error node "expected a function, found `~A`" (car (last written))))
                  (t (unresolved-path written)
                     (rust-error node "cannot find function `~{~A~^::~}` in this scope" written))))))))))))

(defcheck (:call callee args)
  (setf (info node :args-checked) nil)
  (case (car callee)
    (:path (check-path-call node callee args expected))
    (:qpath (check-qualified-call node callee args expected)) ; <Lorry as Vehicle>::parked("LRY 1")
    (t (check-indirect-call node callee args))))

;;; ------------------------------------------------------------------
;;; Places and mutability

(defun through-refs (ty)
  "How a value of type TY reaches what it refers to: :mut, :shared or :owned."
  (let ((ty (prune ty)))
    (loop
      (case (type-head ty)
        (:ref (return (if (second ty) :mut :shared)))
        (:box (setf ty (prune (second ty))))
        (t (cond
             ;; what a RefMut has borrowed is changed by whoever may change the RefMut
             ((mut-guard-p ty) (setf ty (prune (third ty))))
             ;; what an Rc holds has other owners, who do not expect it to
             ;; change; and what a Ref has borrowed was lent to be read
             (t (return (if (pointee ty) :shared :owned)))))))))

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
    (:unary (and (eq (second expr) :deref) (deref-problem (third expr))))
    (t nil)))

(defun deref-problem (expr)
  "NIL if what EXPR points at may be mutated: what `*EXPR` names, one step on
and no further. (`*slot = Rc::clone(&b)` puts another Rc where `slot` points,
whatever may be done through an Rc.)"
  (let ((ty (prune (ty-of expr))))
    (cond ((eq (type-head ty) :ref) (and (not (second ty)) "it is behind a `&` reference"))
          ;; what an Rc holds has other owners, and what a Ref has borrowed
          ;; was lent to be read
          ((and (pointee ty) (not (mut-guard-p ty))) "it is behind a `&` reference")
          ;; a Box owns what it points at, and a RefMut may change what it has
          ;; borrowed: for whoever may change the Box, or the RefMut
          (t (place-problem expr)))))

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
    (cons ty (case (type-head ty)
               (:ref (deref-chain (third ty)))
               (:box (deref-chain (second ty)))
               (t (and (pointee ty) (deref-chain (pointee ty))))))))

(defun lookup-method (node recv-type name targs expected)
  "Returns (values callee self-type): CALLEE is an FSIG or a BM. A method of
the type itself comes first, then one a trait gives it, at each step of the
auto-deref; last, what every type can do (clone, to_string...)."
  (let* ((chain (deref-chain recv-type))
         (inner (car (last chain))))
    (when (and (member name '("into" "try_into") :test #'string=)
               (not (let ((adt (adt-of inner))) (and adt (gethash name (adt-methods adt))))))
      ;; which conversion this is depends on the type wanted, not on the receiver's
      (return-from lookup-method
        (values (conversion-method node recv-type name expected) inner)))
    (dolist (ty chain)
      (when (and (tv-p ty) (eq (tv-kind ty) :any))
        (rust-error node "type annotations needed: the receiver's type must be known to call `.~A()`" name))
      (let* ((adt (adt-of ty))
             (found (or (default-self-method ty name)
                        (and adt (inherent-method ty name node targs))
                        (find-builtin-method ty name targs expected)
                        (and (not (member (type-head ty) '(:ref :box)))
                             (or (trait-method node ty name expected)
                                 (iterator-bridge ty name targs expected))))))
        (when found
          (when (and (fsig-p found) (null (fsig-self-kind found)))
            (rust-error node "`~A` is an associated function, not a method; call it as `~A(..)`"
                        name (fsig-name found)))
          (return-from lookup-method (values found ty)))))
    (let ((universal (or (and (eq inner :string) (trait-method node :str name)) ; String derefs to str
                         (universal-method inner name (and (cl:some #'ref-type-p chain) t)))))
      (if universal
          (values universal (if (fsig-p universal) :str inner))
          (multiple-value-bind (heading bound)
              (and (concrete-type-p inner) (unmet-impl-bound inner name))
            (rust-error node "no method named `~A` found for type `~A`~@[~A~]" name
                        (type-string recv-type)
                        (and heading
                             (format nil ": `~A` has one, but the trait bound `~A` is not satisfied"
                                     heading bound))))))))

(defun require-index-mut-through (node expr)
  "EXPR is about to be written to, or borrowed mutably. Wherever it goes
through `x[i]` on a type of yours, that takes IndexMut."
  (loop
    (case (car expr)
      (:field (setf expr (second expr)))
      (:index (when (info expr :index-impl) (require-index-mut node expr))
       (setf expr (second expr)))
      (:unary (if (eq (second expr) :deref) (setf expr (third expr)) (return)))
      (t (return)))))

(defun check-method-call (node expected recv name targs args)
  (setf (info node :args-checked) nil)
  (let ((recv-type (check-expr recv))
        (targs (mapcar #'resolve-type targs)))
    (multiple-value-bind (callee self-type)
        (let ((*call-site* (cons node targs)))
          (lookup-method node recv-type name targs expected))
      (let* ((user (fsig-p callee))
             (self-kind (if user (fsig-self-kind callee) (bm-self callee))))
        (when (eq self-kind :mut)
          (let ((problem (if (and (ref-type-p self-type) (eq self-type (prune recv-type)))
                             ;; `impl Read for &[u8]`: it is the reference itself that
                             ;; changes, so that is what has to be mutable
                             (place-problem recv)
                             (reach-problem recv))))
            (when problem
              (rust-error node "cannot call `.~A()`, which needs `&mut self`: ~A" name problem)))
          (require-index-mut-through node recv))
        (check-args node args (if user (fsig-params callee) (bm-params callee))
                    (format nil "method `~A`" name)
                    (and user (fsig-conv callee)))
        (when user (settle-use callee))
        (setf (info node :callee) callee
              (info node :self-type) self-type
              (info node :self-kind) self-kind)
        (if user (fsig-ret callee) (bm-result callee node))))))

(defcheck (:method-call recv name targs args)
  ;; a range is an iterator here, and has forgotten its ends by the time it
  ;; is one: `contains` is answered where the range is written
  (if (and (eq (car recv) :range) (string= name "contains") (= (length args) 1))
      (check-range-contains node recv (first args))
      (check-method-call node expected recv name targs args)))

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
             (when (field-private-p adt name)
               (coded-error (name-loc node) "E0616" "field `~A` of struct `~A` is private"
                            name (adt-name adt)))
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
          ((hash-map-type-p inner)      ; map[&key]
           (check-key-argument index (third inner))
           (setf (info node :map-index) t)
           (fourth inner))
          ((index-method node inner index)) ; a type of yours with `impl Index`
          (t (rust-error node "cannot index into a value of type `~A`" (type-string base-type))))))

;;; ------------------------------------------------------------------
;;; Operators

(defparameter *op-names*
  '(:add "+" :sub "-" :mul "*" :div "/" :rem "%" :bit-and "&" :bit-or "|" :bit-xor "^"
    :shl "<<" :shr ">>" :eq "==" :ne "!=" :lt "<" :gt ">" :le "<=" :ge ">=" :and "&&" :or "||"))

(defun orderable-p (ty)
  "Can values of TY be compared with `<`? Yes if it is PartialOrd: built in,
derived, or implemented by hand."
  (let ((ty (peel ty)))
    (or (numeric-type-p ty)
        (member ty '(:char :bool :str :string :unit :path :path-buf :os-str :os-string
                     :duration :instant))
        (and (consp ty)
             (case (car ty)
               ((:tuple) (every #'orderable-p (cdr ty)))
               ((:vec :array :slice :option) (orderable-p (second ty)))
               ;; a RefCell or a Cell is compared as what is in it
               (:std (and (member (second ty) '(ref-cell cell)) (orderable-p (third ty))))
               (:adt (let ((adt (adt-of ty)))
                       (and adt
                            (or (intersection '("PartialOrd" "Ord") (adt-derives adt) :test #'string=)
                                (trait-impls-for (std-trait "PartialOrd") ty)
                                (trait-impls-for (std-trait "Ord") ty))
                            t)))
               (t nil))))))

(defcheck (:unary op operand)
  (ecase op
    (:neg
     (let* ((ty (peel (check-expr operand nil (numeric-hint expected))))
            (method (and (not (primitive-operand-p ty)) (operator-method :neg ty))))
       (when (eq (car operand) :lit-int)
         (let ((entry (assoc operand *int-literals*))) (when entry (setf (third entry) t))))
       (cond (method                    ; your `impl Neg`
              (setf (info node :op-method) method)
              (fsig-ret method))
             (t
              (defer (let ((ty (prune ty)))
                       (unless (or (float-type-p ty) (and (int-type-p ty) (int-signed-p ty)))
                         (rust-error node "cannot apply unary operator `-` to type `~A`" (type-string ty)))))
              ty))))
    (:not
     (let* ((ty (peel (check-expr operand nil (and expected (not (eq (type-head (prune expected)) :ref))
                                                  expected))))
            (method (and (not (primitive-operand-p ty)) (operator-method :not ty))))
       (cond (method                    ; your `impl Not`
              (setf (info node :op-method) method)
              (fsig-ret method))
             (t
              (defer (let ((ty (prune ty)))
                       (unless (or (eq ty :bool) (int-type-p ty))
                         (rust-error node "cannot apply unary operator `!` to type `~A`" (type-string ty)))))
              ty))))
    (:deref
     (let ((ty (prune (check-expr operand))))
       (case (type-head ty)
         (:ref (third ty))
         (:box (second ty))
         (t (cond
              ((pointee ty))
              ((tv-p ty)
                (rust-error node "type annotations needed: cannot dereference a value of unknown type"))
              (t
                (rust-error node "type `~A` cannot be dereferenced" (type-string ty))))))))))

(defcheck (:ref mut operand)
  (let* ((x (and expected (prune expected)))
         (inner (check-expr operand nil (and (ref-type-p x) (third x)))))
    (when mut
      (let ((problem (and (place-expr-p operand) (place-problem operand))))
        (when problem (rust-error node "cannot borrow as mutable: ~A" problem)))
      (require-index-mut-through node operand))
    (list :ref mut inner)))

(defun comparable-p (l r &optional (equality t))
  "May a value of the type L be compared with one of the type R, both with
their references taken off? Settles what that says about the two types. A
String compares with a str, a PathBuf with a Path, and an OsString with an
OsStr or a str; and, for EQUALITY, a Vec, an array and a slice of things that
compare do so in any pairing."
  (let ((l (prune l)) (r (prune r)))
    (or (and (member l '(:str :string)) (member r '(:str :string)))
        (and (member l '(:path :path-buf)) (member r '(:path :path-buf)))
        (and (member l '(:os-str :os-string)) (member r '(:os-str :os-string :str :string)))
        (and (member l '(:str :string)) (member r '(:os-str :os-string)))
        (and equality
             (member (type-head l) '(:vec :array :slice))
             (member (type-head r) '(:vec :array :slice))
             (not (eq (car l) (car r)))
             (comparable-p (peel (second l)) (peel (second r))))
        (unify l r))))

(defcheck (:binary op lhs rhs)
  (let ((op-name (getf *op-names* op)))
    (case op
      ((:and :or) (check-expr lhs :bool) (check-expr rhs :bool) :bool)
      ((:eq :ne :lt :gt :le :ge)
       (let* ((l (peel (check-expr lhs)))
              (r (peel (check-expr rhs nil l)))
              (method (comparison-method op l r)))
         (cond
           (method                      ; your `impl PartialEq` or `impl PartialOrd`
            (setf (info node :cmp-method) method))
           (t
            (unless (comparable-p l r (member op '(:eq :ne)))
              (rust-error node "mismatched types: cannot compare `~A` with `~A`"
                          (type-string l) (type-string r)))
            (unless (member op '(:eq :ne))
              (defer (unless (orderable-p l)
                       (rust-error node "binary operation `~A` cannot be applied to type `~A`"
                                   op-name (type-string l)))))))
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
               ;; &a | &b on two HashSets: a new set
               ((and (hash-set-type-p l) (set-operator op))
                (must-unify rhs l (peel (check-expr rhs nil l)))
                (setf (info node :op) (set-operator op))
                l)
               ((let* ((r (peel (check-expr rhs nil l)))
                       (method (and (not (and (primitive-operand-p l) (primitive-operand-p r)))
                                    (operator-method op l :r r))))
                  (when method          ; your `impl Add<R> for L`
                    (setf (info node :op-method) method)
                    (fsig-ret method))))
               ;; a Duration or an Instant: the library's own operators
               ((multiple-value-bind (type function) (time-operator op l (peel (ty-of rhs)))
                  (when type
                    (setf (info node :library-op) function)
                    type)))
               (t
                (let ((r (peel (ty-of rhs))))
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
    (when problem (rust-error node "cannot assign to this: ~A" problem)))
  (require-index-mut-through node lhs))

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
          ((member ty '(:duration :instant))
           ;; `total += lap`, `deadline -= grace`: what `+` or `-` makes of the
           ;; two has to be what is assigned to
           (multiple-value-bind (type function) (time-operator op ty (peel (check-expr rhs)))
             (unless (eq type ty)
               (rust-error node "binary assignment operation `~A=` cannot be applied to type `~A`"
                           op-name (type-string ty)))
             (setf (info node :library-op) function)))
          ((not (primitive-operand-p ty))
           ;; only your `impl AddAssign` can make sense of this
           (let* ((r (peel (check-expr rhs)))
                  (method (operator-method op ty :r r :assign t)))
             (unless method
               (rust-error node "binary assignment operation `~A=` cannot be applied to type `~A`"
                           op-name (type-string ty)))
             (setf (info node :op-method) method)))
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
