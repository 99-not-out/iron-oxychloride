;;;; check-expr.lisp -- type-checking expressions: literals, paths, calls,
;;;; methods, fields, operators, assignment

(in-package :clrust.compiler)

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
    (push (list node ty nil) *int-literals*)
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
               (:box "Box")
               ;; HashMap, Rc; and `rc::Weak`, which is not the Weak of `sync`
               (:std (destructuring-bind (&optional name arity module)
                         (cdr (assoc (second ty) *std-generics*))
                       (declare (ignore arity))
                       (cond ((null name) nil)
                             (module (format nil "~A::~A" module name))
                             ((eq (second ty) 'weak) "rc::Weak")
                             (t name)))))))))

(defun builtin-path (segs owner-type)
  "SEGS is a path such as `T::from`, where the type parameter T (or Self, or
an alias: `type Word = u64`) stands for OWNER-TYPE. If that is a built-in
type, the path as it would be written for it, `u64::from`: what the built-in
functions are found by."
  (let* ((n (length segs))
         (owner-name (and (> n 1) (nth (- n 2) segs)))
         (known (and owner-name owner-type
                     (or (string= owner-name "Self")
                         (assoc owner-name *type-env* :test #'string=)
                         (alias-at owner-name))
                     (builtin-type-name owner-type))))
    (if known
        (append (butlast segs 2)
                (let ((cut (search "::" known))) ; io::Error is two names
                  (if cut (list (subseq known 0 cut) (subseq known (+ cut 2))) (list known)))
                (last segs))
        segs)))

(defun library-generic-named (name)
  "The type of the standard library that is written NAME<..>, with nothing
said yet of what it holds: Vec, Option, Rc. NIL if NAME names none of them."
  (cond ((string= name "Vec") (list :vec (fresh)))
        ((string= name "Option") (list :option (fresh)))
        ((string= name "Box") (list :box (fresh)))
        (t (let ((entry (find-if (lambda (entry)
                                   (and (string= (second entry) name) (null (fourth entry))))
                                 *std-generics*)))
             (and entry
                  (list* :std (first entry) (loop repeat (third entry) collect (fresh))))))))

(defun lacking-default (ty)
  "The type that TY has no Default for the want of: what the Rc of a RefCell
of it holds."
  (let ((ty (prune ty)))
    (cond ((eq (type-head ty) :box) (lacking-default (second ty)))
          ((and (eq (type-head ty) :std)
                (member (second ty) '(rc arc ref-cell cell mutex rw-lock)))
           (lacking-default (third ty)))
          (t ty))))

(defun check-library-default (node ty)
  "`Vec::default()`, `<Rc<Cell<u8>>>::default()`: the Default of TY, a type
of the library, which has one where what it holds has one. What that is may
only be known later, so that is when it is looked into."
  (defer (unless (has-default-p ty)
           (let ((lacking (lacking-default ty)))
             (if (tv-p (prune lacking))
                 (rust-error node "type annotations needed for `~A`" (type-string ty))
                 (rust-error node "the trait bound `~A: Default` is not satisfied"
                             (type-string lacking))))))
  (setf (info node :call) :builtin
        (info node :bm) (make-bm nil nil ty (lambda () (default-form ty))))
  ty)

(defun path-for-builtins (segs)
  "SEGS, the path of a constant, as it would be written for the built-in type
that its owner stands for, where that is `Self` or an alias: `Word::MAX` is
`u64::MAX` after `type Word = u64`."
  (let* ((n (length segs))
         (owner-name (and (> n 1) (nth (- n 2) segs))))
    (if (and owner-name
             (or (and (string= owner-name "Self") *self-type*)
                 (alias-at owner-name)))
        (builtin-path segs (type-named owner-name))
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
        (builtin
         ;; None::<u8> and Option::<u8>::None, Some::<u8>, Result::<u8, String>::Ok:
         ;; what is in it is of the types written, after either name
         (let* ((named (mapcar #'resolve-type
                               (and (eq (car node) :path) (or (fourth node) (third node)))))
                (a (or (first named) (fresh)))
                (b (or (second named) (fresh))))
           (cond ((eq builtin :none)
                  (found :none)
                  (list :option a))
                 (t
                  (found :ctor-fn :ctor builtin)
                  (ecase builtin
                    (:some (list :fn (list a) (list :option a)))
                    (:ok (list :fn (list a) (list :result a b)))
                    (:err (list :fn (list b) (list :result a b))))))))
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
         (multiple-value-bind (const-type const-value) (builtin-const (path-for-builtins segs))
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
              (cond ((member (type-head inner) '(:vec :array :slice))
                     (must-unify arg item (list :ref nil (second inner))))
                    ((fit-gone-into arg ty item)) ; impl IntoIterator for &Locker
                    (t (rust-error arg "`~A` is not an iterator" (type-string ty))))))
      (t (let ((impl (iterator-impl ty)))  ; a type of yours with `impl Iterator`
           (multiple-value-bind (kind held) (and (not impl) (range-kind ty))
             (cond (impl
                    (must-unify arg item (iterator-item-type impl))
                    (setf (info arg :coerce) (list :iter impl)))
                   ((fit-gone-into arg ty item)) ; or with `impl IntoIterator`
                   ((and kind (stepped-type-p held)) ; a `Range<T>` that is a value of its own
                    (must-unify arg item held)
                    (note-range-struct ty)
                    (setf (info arg :coerce) (list :range-iter ty)))
                   (t (rust-error arg "`~A` is not an iterator" (type-string ty))))))))))

(defun fit-gone-into (arg ty item)
  "ARG, of type TY, stands where something to go through is wanted, with
items of the type ITEM. If TY is a type of yours with an `impl IntoIterator`,
or a reference with one, that is how: its `into_iter` is called where ARG
stands. True if so."
  (let ((impl (into-iterator-impl ty)))
    (when impl
      (unify (timpl-self-type impl) ty)
      (must-unify arg item (iterator-item-type impl))
      (setf (info arg :coerce) (list :into-iter impl))
      t)))

(defun fit-iterable-or-refs (arg ty item)
  "ARG, of type TY, stands where a Vec is given what to put in it: anything
`for` could loop over, whose items are of the type ITEM, or are references to
it where a copy of each will do. (`impl Extend<&T> for Vec<T>`, for a T that
is Copy.)"
  (let ((given (fresh)))
    (fit-iterable arg ty given)
    (let ((given (prune given)) (wanted (prune item)))
      (cond ((and (ref-type-p given) (not (second given))
                  (not (tv-p wanted)) (not (ref-type-p wanted))
                  (could-unify (third given) wanted))
             (must-unify arg item (third given))
             (setf (info arg :items-copied) item)
             (defer (unless (copy-type-p item)
                      (rust-error arg "the trait bound `Vec<~A>: Extend<&~:*~A>` is not satisfied"
                                  (type-string item)))))
            (t (must-unify arg item given))))))

(defun check-arg (arg param)
  (cond ((and (consp param) (eq (car param) :into-iter))
         ;; anything `for` could loop over
         (fit-iterable arg (check-expr arg (gone-through arg)) (second param)))
        ((and (consp param) (eq (car param) :into-iter-or-refs))
         (fit-iterable-or-refs arg (check-expr arg (gone-through arg)) (second param)))
        ((and (consp param) (eq (car param) :peeled))
         ;; a value of this type behind any number of references
         (let ((actual (check-expr arg nil (second param))))
           (must-unify arg (second param) (peel actual))
           (when (rc-layer-p actual)    ; an `&Rc<T>`, or a guard, where a `&T` will do
             (setf (info arg :coerce) (list :deref actual)))))
        ((and (consp param) (eq (car param) :comparable))
         ;; what `eq` is given: something this type has an `==` for, however borrowed
         (let ((actual (check-expr arg nil (second param))))
           (unless (comparable-p (peel (second param)) (peel actual))
             (type-mismatch arg (second param) (peel actual)))
           (when (rc-layer-p actual)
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
        ;; what a number is made `from`, in `u64::from(x)`: see PRIMITIVE-FROM
        ((and (consp param) (eq (car param) :source))
         (must-unify arg (second param) (check-expr arg))
         (funcall (third param)))
        ;; what a method of `str` looks for: see TEXT-PATTERN-P
        ((equal param '(:pattern)) (require-text-pattern arg (check-expr arg)))
        ;; what a Command is given: see builtins-process.lisp
        ((equal param '(:stdio-like)) (require-stdio-like arg (check-expr arg)))
        ((equal param '(:path-likes)) (require-path-likes arg (check-expr arg)))
        ((equal param '(:path-like-pairs)) (require-path-like-pairs arg (check-expr arg)))
        ((and (consp param) (member (car param) '(:reader :writer)))
         (check-io-argument arg param))
        ((and (equal param '(:range-bounds)) (not (eq (car arg) :range)))
         ;; ... or a `Range<usize>` that is a value of its own
         (let ((ty (prune (check-expr arg))))
           (multiple-value-bind (kind item) (range-kind ty)
             (unless kind
               (rust-error arg "expected a range of indices here, such as `1..3` or `..`"))
             (must-unify arg :usize item)
             (note-range-struct ty)
             (setf (info arg :coerce) (list :range-bounds ty)))))
        ((equal param '(:range-bounds))
         ;; the range of indices given to Vec::drain: 1..3, 2.., ..
         (destructuring-bind (lo hi inclusive) (cdr arg)
           (declare (ignore inclusive))
           (when lo (check-expr lo :usize))
           (when hi (check-expr hi :usize))
           (setf (ty-of arg) (list :iter :usize)
                 (info arg :bounds) t)))
        ((and (consp param) (eq (car param) :key-range))
         ;; the range of keys given to BTreeMap::range: 'a'..'m', 3.., ..
         (unless (eq (car arg) :range)
           (rust-error arg "expected a range of keys here, such as `1..3` or `..`"))
         (destructuring-bind (lo hi inclusive) (cdr arg)
           (declare (ignore inclusive))
           (let ((key (second param)))
             (when lo (must-unify lo key (check-expr lo key)))
             (when hi (must-unify hi key (check-expr hi key)))
             (setf (ty-of arg) (list :iter key)
                   (info arg :bounds) :keys))))
        (t (check-expr arg param))))

(defun coerce-args (args params)
  "ARGS were checked already, with nothing expected of them (to see which of
several functions they fit). Hold each to its parameter type."
  (loop for arg in args
        for param in params
        do (cond ((and (consp param) (eq (car param) :into-iter))
                  (fit-iterable arg (ty-of arg) (second param)))
                 ((and (consp param) (eq (car param) :into-iter-or-refs))
                  (fit-iterable-or-refs arg (ty-of arg) (second param)))
                 ((and (consp param) (eq (car param) :peeled))
                  (must-unify arg (second param) (peel (ty-of arg))))
                 ((and (consp param) (eq (car param) :comparable))
                  (unless (comparable-p (peel (second param)) (peel (ty-of arg)))
                    (type-mismatch arg (second param) (peel (ty-of arg)))))
                 ((equal param '(:path-like)) (require-path-like arg (ty-of arg)))
                 ((equal param '(:bytes-like)) (require-bytes-like arg (ty-of arg)))
                 ((and (consp param) (eq (car param) :source))
                  (must-unify arg (second param) (ty-of arg))
                  (funcall (third param)))
                 ((equal param '(:pattern)) (require-text-pattern arg (ty-of arg)))
                 ((equal param '(:stdio-like)) (require-stdio-like arg (ty-of arg)))
                 ((equal param '(:path-likes)) (require-path-likes arg (ty-of arg)))
                 ((equal param '(:path-like-pairs)) (require-path-like-pairs arg (ty-of arg)))
                 ((or (equal param '(:range-bounds)) (equal param '(:error-payload))
                      (and (consp param) (member (car param) '(:reader :writer :key :key-range))))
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
             (loop for (k v) on more by #'cddr do (setf (info node k) v)))
           (as-written-out (ret)
             ;; Vec::<u8>::new(), std::vec::Vec::<u8>::new(): the type is written
             ;; out, and what makes one of it makes that. => RET, the type made.
             (when (and (fourth callee)
                        (member name '("new" "with_capacity" "default" "from" "from_iter")
                                :test #'string=))
               (let* ((type-segs (butlast written))
                      (named (handler-case
                                 (resolve-type
                                  ;; (::std::vec::Vec::<u8>::new(): the type is
                                  ;; looked for where the function was)
                                  (list :t-path (if (rooted-p written) (rooted type-segs) type-segs)
                                        (fourth callee)))
                               (rust-compile-error () nil))))
                 (when named (unify ret named))))
             ret))
      (cond
        ((and (= n 1) (lookup-var name hygiene)) (check-indirect-call node callee args))
        ;; Some::<u64>(n) and Option::<u64>::Some(n), Ok::<u8, String>(n) and
        ;; Result::<u8, String>::Ok(n): what is in it is of the types written,
        ;; after either name
        ((eq builtin :some)
         (let* ((named (or type-targs targs))
                (a (cond (named (first named))
                         ((eq (type-head x) :option) (second x))
                         (t (fresh)))))
           (check-args node args (list a) "`Some`")
           (called :some)
           (list :option a)))
        ((member builtin '(:ok :err))
         (let* ((named (or type-targs targs))
                (a (cond (named (first named))
                         ((eq (type-head x) :result) (second x))
                         (t (fresh))))
                (b (cond ((second named))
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
           (as-written-out (bm-result bfn node))))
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
                   (method-the-long-way node (first args) name (rest args) expected))
                  ((and owner-name (not owner-type) args
                        (member owner-name *method-traits* :test #'string=)
                        (or (null trait) (trait-std trait)))
                   ;; ToString::to_string(&n), IntoIterator::into_iter(row): the same
                   (if (and (string= name "from_iter") (null (rest args)))
                       (collected-the-long-way node (first args) expected)
                       (method-the-long-way node (first args) name (rest args) expected)))
                  (trait (check-trait-call node trait name args expected))
                  ((and owner-name (not owner-type) (null args) (string= name "default")
                        (null bfn) (not trait) (library-generic-named owner-name))
                   ;; Vec::default(), Rc::default(): of what, is to be seen
                   (check-library-default node (library-generic-named owner-name)))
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
                     (as-written-out ret)))
                  ((and owner-name args (null (rest args)) (string= name "from_iter")
                        (not owner) (not trait)
                        (or owner-type (library-generic-named owner-name)))
                   ;; Vec::from_iter(items), String::from_iter(chars): what
                   ;; `collect()` makes of them, where that type is wanted
                   (let ((ty (or owner-type (library-generic-named owner-name))))
                     (loop for given in type-targs
                           for arg in (cond ((atom ty) '())
                                            ((eq (car ty) :std) (cddr ty))
                                            (t (cdr ty)))
                           do (must-unify node arg given))
                     (collected-the-long-way node (first args) ty)))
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

(defun reference-method (node ty name expected &optional above)
  "The method NAME that an impl of a trait for a reference gives TY, which is
a step of the auto-deref: `impl Tally for &Grid`. For a `&Grid`, that is a
method of the impl that takes `self`, which is the reference. For a Grid it
is the same, the Grid being borrowed for the call; and where the Grid was
come to through a `&Grid`, which is what ABOVE says, the step before, it may
be a method that takes `&self` as well: that is a reference to the `&Grid`."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:ref (and (not (second ty))
                 (or (trait-method node ty name expected '(:value))
                     ;; (a `&&str`, and a method of `impl Loud for &str` that
                     ;; takes `&self`: that is what it is)
                     (let ((to (prune (third ty))))
                       (and (ref-type-p to) (not (second to))
                            (trait-method node to name expected '(:ref)))))))
      (:box nil)
      (t (and (not (tv-p ty))
              (trait-method node (list :ref nil ty) name expected
                            (unless (and (ref-type-p above) (not (second above)))
                              '(:value))))))))

(defun lent-to-reference-method (ty)
  "What a method of an impl for a reference is lent, when it is found for TY,
a step of the auto-deref: TY without the `&`s that it begins with."
  (let ((ty (prune ty)))
    (if (and (ref-type-p ty) (not (second ty)))
        (lent-to-reference-method (third ty))
        ty)))

(defun unsized-view (ty)
  "What a String, a Vec or an array is to a trait that is implemented for
`str` or for a slice: the last step of the auto-deref."
  (let ((ty (prune ty)))
    (cond ((eq ty :string) :str)
          ((member (type-head ty) '(:vec :array)) (list :slice (second ty))))))

(defun into-iter-of-a-reference (found ty above name targs expected)
  "`into_iter`, where it is asked of a reference. FOUND is the library's
`into_iter` for TY, a Vec, a slice, an array, a map, a set or a queue: the one
that takes the collection and gives away what it held. ABOVE is the step of
the auto-deref before TY. Where that is a reference to TY, rustc has found a
method before it comes to this one: that of `IntoIterator for &Vec<T>`, which
is `iter()`, or of `IntoIterator for &mut Vec<T>`, which is `iter_mut()`; and
the reference is lent for the call, as it is to those, and not used up.
=> (values method name) for the method of TY that answers, and what it is
called; NIL where FOUND is the one."
  (let ((above (and above (prune above))))
    (when (and (string= name "into_iter")
               (bm-p found) (eq (bm-self found) :value)
               (ref-type-p above)
               (member (type-head ty) '(:vec :slice :array :std)))
      (let* ((known-as (if (second above) "iter_mut" "iter"))
             (method (find-builtin-method ty known-as targs expected)))
        ;; (there is no `IntoIterator for &mut HashSet<T>`: rustc goes on to the
        ;; one that takes the set, and then refuses to move it out of the reference)
        (and method (values method known-as))))))

(defun cloned-reference (ty above)
  "TY is a step of the auto-deref from the receiver of a `.clone()` or a
`.to_owned()`, come to through ABOVE, the step before it; and no method of
the program's own answers for it there. => the type of the reference that
the call copies, where a reference is what it copies, and not what the
reference refers to. A `&&T` refers to a `&T`, which is Clone as every `&`
is: the `&T` is what is copied. A `&T` whose T is not Clone is the next that
rustc comes to that is: there, it is the `&T`. (Not in what was written for
any type: see WRITTEN-FOR-ANY-TYPE-P.)"
  (flet ((shared-p (ty) (and (ref-type-p ty) (not (second ty)))))
    (let ((ty (prune ty)))
      (cond ((and (shared-p ty) (shared-p (prune (third ty)))) (prune (third ty)))
            ((and above (shared-p above)
                  (not (written-for-any-type-p))
                  (never-clone-p ty))
             above)))))

(defun lookup-method (node recv-type name targs expected)
  "Returns (values callee self-type lent known-as): CALLEE is an FSIG or a BM.
A method of the type itself comes first, then one a trait gives it, at each
step of the auto-deref; last, what every type can do (clone, to_string...).
LENT: the method is that of an impl for a reference to SELF-TYPE, and so is
lent the receiver whichever way it takes `self`. KNOWN-AS: the name that the
library's tables have CALLEE under, where it is not NAME: see
INTO-ITER-OF-A-REFERENCE."
  (let* ((chain (deref-chain recv-type))
         (inner (car (last chain)))
         (above nil)
         (cloning (member name '("clone" "to_owned") :test #'string=)))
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
        ;; `<&T as Clone>::clone`: the reference is what is copied. (That a
        ;; Vec can be cloned, as the tables have it, says nothing of a Vec of
        ;; what is not Clone.)
        (when (and cloning (not (fsig-p found)))
          (let ((copied (cloned-reference ty above)))
            (when copied
              (return-from lookup-method
                (values (universal-method copied name nil expected) copied)))))
        (when found
          (when (and (fsig-p found) (null (fsig-self-kind found)))
            (rust-error node "`~A` is an associated function, not a method; call it as `~A(..)`"
                        name (fsig-name found)))
          (multiple-value-bind (lending known-as)
              (into-iter-of-a-reference found ty above name targs expected)
            (return-from lookup-method
              (if lending
                  (values lending ty nil known-as)
                  (values found ty))))))
      (let ((found (reference-method node ty name expected above)))
        (when found
          (return-from lookup-method (values found (lent-to-reference-method ty) t))))
      (setf above ty))
    (let* ((view (unsized-view inner))
           (found (and view
                       (or (and (not (eq view :str)) (trait-method node view name expected))
                           (reference-method node view name expected)))))
      ;; a Vec is a slice to `impl Tally for [i32]`, and to `impl Tally for &[i32]`
      (when found
        (return-from lookup-method
          (values found view (ref-type-p (prune (fsig-self-type found)))))))
    (let ((universal (or (and (eq inner :string) (trait-method node :str name)) ; String derefs to str
                         (universal-method inner name (and (cl:some #'ref-type-p chain) t)
                                           expected))))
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

(defparameter *asked-of-a-range-value* '("is_empty" "start" "end" "into_inner" "clone" "hash")
  "The methods that a range has as the value it is, and not as an iterator.")

(defun check-method-call (node expected recv name targs args)
  (setf (info node :args-checked) nil)
  (let ((recv-type (cond ((eq (car *checked-receiver*) recv) (cdr *checked-receiver*))
                         ;; `(1..n).map(..)`: the range is gone through here;
                         ;; `(1..n).is_empty()` asks the value
                         ((member name *asked-of-a-range-value* :test #'string=) (check-expr recv))
                         (t (check-expr recv (gone-through recv)))))
        (targs (mapcar #'resolve-type targs)))
    (multiple-value-bind (callee self-type lent known-as)
        (let ((*call-site* (cons node targs)))
          (lookup-method node recv-type name targs expected))
      (let* ((user (fsig-p callee))
             (self-kind (cond (lent :ref) ; `impl Tally for &Grid`: the reference is what it takes
                              (user (fsig-self-kind callee))
                              (t (bm-self callee)))))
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
              (info node :self-kind) self-kind
              (info node :known-as) known-as)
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

(defun sliced-by-range-value (node inner index)
  "Where INDEX is a `Range<usize>` that is a value of its own, and INNER the
type of a row or of text: the type of that part of it, which NODE is then."
  (when (or (member inner '(:str :string)) (member (type-head inner) '(:vec :array :slice)))
    (let ((ty (prune (check-expr index))))
      (multiple-value-bind (kind item) (range-kind ty)
        (cond (kind
               (must-unify index :usize item)
               (note-range-struct ty)
               (setf (info node :slice) (if (member inner '(:str :string)) :str :vec)
                     (info node :sliced-by) ty)
               (if (member inner '(:str :string)) :str (list :slice (second inner))))
              ((member inner '(:str :string))
               (rust-error node "the type `str` cannot be indexed by `~A`" (type-string ty)))
              (t
               ;; an index, then: as it would be had it been checked as one
               (must-unify index :usize ty)
               (second inner)))))))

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
          ((sliced-by-range-value node inner index))
          ((member (type-head inner) '(:vec :array :slice))
           (check-expr index :usize)
           (second inner))
          ((map-type-p inner)           ; map[&key]
           (check-key-argument index (third inner))
           (setf (info node :map-index) t)
           (fourth inner))
          ((deque-type-p inner)         ; queue[i]
           (check-expr index :usize)
           (setf (info node :deque-index) t)
           (third inner))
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
                     :duration :instant :system-time))
        (and (consp ty)
             (case (car ty)
               ((:tuple) (every #'orderable-p (cdr ty)))
               ((:vec :array :slice :option) (orderable-p (second ty)))
               ;; a RefCell or a Cell is compared as what is in it
               ;; (and a VecDeque or a LinkedList, as a Vec is)
               ;; and a BTreeMap or a BTreeSet, entry by entry
               (:std (and (member (second ty) '(ref-cell cell vec-deque linked-list
                                                btree-map btree-set))
                          (every #'orderable-p (cddr ty))))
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
     (let* ((as-it-is (check-expr operand nil (numeric-hint expected)))
            (ty (peel as-it-is))
            (method (and (not (primitive-operand-p ty))
                         (or (operator-method :neg as-it-is)
                             (let ((loose (operator-method :neg ty)))
                               (when loose (operator-refused node "-" as-it-is nil))
                               loose)))))
       (when (eq (car operand) :lit-int)
         (let ((entry (assoc operand *int-literals*))) (when entry (setf (third entry) node))))
       (cond (method                    ; your `impl Neg`
              (setf (info node :op-method) method)
              (fsig-ret method))
             (t
              (defer (let ((ty (prune ty)))
                       (unless (or (float-type-p ty) (and (int-type-p ty) (int-signed-p ty)))
                         (rust-error node "cannot apply unary operator `-` to type `~A`" (type-string ty)))))
              ty))))
    (:not
     (let* ((as-it-is (check-expr operand nil (and expected (not (eq (type-head (prune expected)) :ref))
                                                   expected)))
            (ty (peel as-it-is))
            (method (and (not (primitive-operand-p ty))
                         (or (operator-method :not as-it-is)
                             (let ((loose (operator-method :not ty)))
                               (when loose (operator-refused node "!" as-it-is nil))
                               loose)))))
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

(defun sequence-type-p (ty)
  (member (type-head ty) '(:vec :array :slice)))

(defun held-comparable-p (l r)
  "May what one Vec, array or slice holds, of the type L, be compared for
equality with what another holds, of the type R? What is of one type may;
and so may a String and a &str, and two rows of things that may, each
borrowed or not: a `Vec<String>` is equal to a `Vec<&str>`, and a
`Vec<Vec<u8>>` to a `Vec<&[u8]>`."
  (let ((l (prune l)) (r (prune r)))
    (if (could-unify l r)
        (unify l r)
        (let ((bare-l (prune (peel l))) (bare-r (prune (peel r))))
          (or (and (member bare-l '(:str :string)) (member bare-r '(:str :string)))
              (and (sequence-type-p bare-l) (sequence-type-p bare-r)
                   (comparable-p bare-l bare-r)))))))

(defun comparison-hint (ty)
  "What TY, the type of the left of an `==`, says of the type of the right:
the same, but that where a Vec, an array or a slice on the left holds text,
the right is free to hold the other kind, a `vec![\"a\"]` for a Vec<String>."
  (let ((ty (prune ty)))
    (flet ((held (elt)
             (let ((bare (prune (peel elt))))
               (cond ((member bare '(:str :string)) (fresh))
                     ((sequence-type-p bare) (comparison-hint elt))
                     (t elt)))))
      (case (type-head ty)
        ((:vec :slice) (list (car ty) (held (second ty))))
        (:array (list :array (held (second ty)) (third ty)))
        (:ref (list :ref (second ty) (comparison-hint (third ty))))
        (t ty)))))

(defun comparable-p (l r &optional (equality t))
  "May a value of the type L be compared with one of the type R, both with
their references taken off? Settles what that says about the two types. A
String compares with a str, a PathBuf with a Path, and an OsString with an
OsStr or a str; and, for EQUALITY, a Vec, an array and a slice of things that
compare do so in any pairing (but two arrays are of one length)."
  (let ((l (prune l)) (r (prune r)))
    (or (and (member l '(:str :string)) (member r '(:str :string)))
        (and (member l '(:path :path-buf)) (member r '(:path :path-buf)))
        (and (member l '(:os-str :os-string)) (member r '(:os-str :os-string :str :string)))
        (and (member l '(:str :string)) (member r '(:os-str :os-string)))
        (and equality
             (sequence-type-p l)
             (sequence-type-p r)
             (or (not (and (eq (car l) :array) (eq (car r) :array)))
                 (eql (third l) (third r)))
             (held-comparable-p (second l) (second r)))
        ;; a VecDeque, with a Vec, an array or a slice on its right
        (and equality
             (deque-type-p l)
             (member (type-head r) '(:vec :array :slice))
             (comparable-p (peel (third l)) (peel (second r))))
        (unify l r))))

(defcheck (:binary op lhs rhs)
  (let ((op-name (getf *op-names* op)))
    (case op
      ((:and :or) (check-expr lhs :bool) (check-expr rhs :bool) :bool)
      ((:eq :ne :lt :gt :le :ge)
       (let* ((l (peel (check-expr lhs)))
              (r (peel (check-expr rhs nil (if (member op '(:eq :ne)) (comparison-hint l) l))))
              (method (comparison-method op l r)))
         (cond
           (method                      ; your `impl PartialEq` or `impl PartialOrd`
            (setf (info node :cmp-method) method))
           (t
            (unless (comparable-p l r (member op '(:eq :ne)))
              (rust-error node "mismatched types: cannot compare `~A` with `~A`"
                          (type-string l) (type-string r)))
            ;; a BinaryHeap is not equal to another, nor unequal: it has no `==`
            (when (member op '(:eq :ne))
              (defer (when (heap-type-p l)
                       (rust-error node "binary operation `~A` cannot be applied to type `~A`"
                                   op-name (type-string l)))))
            (unless (member op '(:eq :ne))
              (defer (unless (orderable-p l)
                       (rust-error node "binary operation `~A` cannot be applied to type `~A`"
                                   op-name (type-string l)))))))
         :bool))
      ((:shl :shr)
       (let* ((left (check-expr lhs nil (numeric-hint expected)))
              (l (peel left))
              (right (check-expr rhs))  ; what it is shifted by is a type of its own
              (r (peel right))
              (method (and (not (and (primitive-operand-p l) (primitive-operand-p r)))
                           (or (operator-method op left :r right)
                               (let ((loose (operator-method op l :r r)))
                                 (when loose (operator-refused node op-name left right))
                                 loose)))))
         (cond (method                  ; your `impl Shl<R> for L`
                (setf (info node :op-method) method)
                (fsig-ret method))
               (t
                (defer (unless (and (int-type-p (prune l)) (int-type-p (prune r)))
                         ;; (a number is shifted behind a `&` too: only what
                         ;; is no number is named with the `&` it has)
                         (flet ((named (whole peeled)
                                  (type-string (if (int-type-p (prune peeled)) peeled whole))))
                           (rust-error node "no implementation for `~A ~A ~A`"
                                       (named left l) op-name (named right r)))))
                l))))
      (t
       (let* ((left (check-expr lhs nil (numeric-hint expected)))
              (l (peel left)))
         (cond ((and (eq op :add) (eq l :string))
                (check-expr rhs (str-ref))
                (setf (info node :op) :concat)
                :string)
               ;; &a | &b on two HashSets, or two BTreeSets: a new set
               ((and (set-type-p l) (set-operator op))
                (must-unify rhs l (peel (check-expr rhs nil l)))
                (setf (info node :op) (set-operator op))
                l)
               ((let* ((right (check-expr rhs nil l))
                       (r (peel right))
                       (method (and (not (and (primitive-operand-p l) (primitive-operand-p r)))
                                    (or (operator-method op left :r right)
                                        (let ((loose (operator-method op l :r r)))
                                          (when loose (operator-refused node op-name left right))
                                          loose)))))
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
          ((member ty '(:duration :instant :system-time))
           ;; `total += lap`, `deadline -= grace`: what `+` or `-` makes of the
           ;; two has to be what is assigned to
           (multiple-value-bind (type function) (time-operator op ty (peel (check-expr rhs)))
             (unless (eq type ty)
               (rust-error node "binary assignment operation `~A=` cannot be applied to type `~A`"
                           op-name (type-string ty)))
             (setf (info node :library-op) function)))
          ((not (primitive-operand-p ty))
           ;; only your `impl AddAssign` can make sense of this
           (let* ((right (check-expr rhs))
                  (method (or (operator-method op ty :r right :assign t)
                              (let ((loose (operator-method op ty :r (peel right) :assign t)))
                                (when loose
                                  (operator-refused node (format nil "~A=" op-name) ty right))
                                loose))))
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
