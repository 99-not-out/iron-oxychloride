;;;; codegen.lisp -- typed AST -> Lisp forms: infrastructure, places, patterns

(in-package :clrust)

(defvar *overflow-checks* t
  "When true (a debug build), integer overflow panics. When false (a release
build), arithmetic wraps silently.")

(defvar *fn-block* nil "Name of the block that `return` leaves.")
(defvar *fn-block-used* nil)
(defvar *uses-floats* nil "Set when the body being generated does float arithmetic.")
(defvar *uses-lisp* nil "Set when the body being generated contains lisp!(...).")
(defvar *referenced-globals* nil "Consts and statics the code being generated reads.")
(defvar *calls-functions* nil "Set when the code being generated calls a Rust function.")

(defun mentions-float-p (ty)
  (let ((ty (prune ty)))
    (cond ((float-type-p ty) t)
          ((consp ty) (cl:some #'mentions-float-p (cdr ty)))
          (t nil))))
(defvar *gen-loops* nil "Loops enclosing the code being generated, innermost first.")
(defvar *lp-names* nil "LP -> plist of block names and whether they were used.")

(defmacro defgen ((head &rest fields) &body body)
  "Define how to compile the AST node (HEAD . FIELDS) to a Lisp form."
  `(setf (get ,head 'generator)
         (lambda (node)
           (declare (ignorable node))
           (destructuring-bind ,fields (cdr node)
             (declare (ignorable ,@(remove-if (lambda (s) (member s lambda-list-keywords)) fields)))
             ,@body))))

(defun gen-plain (node)
  "The Lisp form computing the Rust expression NODE, before any conversion
its context asked for."
  (let ((form (funcall (or (get (car node) 'generator)
                           (rust-error node "cannot compile ~S yet" (car node)))
                       node)))
    ;; a `&mut T` passed where `&T` is wanted: a locative decays to its value
    (if (and (eq (info node :coerce) :shared) (locative-ref-p (ty-of node)))
        `(loc-value ,form)
        form)))

(defun convert-form (node form)
  "FORM computes NODE's own value. Where NODE stands, the checker may have
asked for more: a trait object, an iterator, another type by way of Into."
  (let ((coerce (info node :coerce)))
    (if (consp coerce)
        (ecase (first coerce)
          (:dyn (dyn-form form (second coerce)))
          (:io (io-object-form form (second coerce) node))
          (:upcast form)
          (:iter (user-iter-form form (second coerce)))
          (:as-iter `(as-iter ,form))
          (:into (conversion-form (second coerce) form (third coerce)))
          ;; passed as `impl AsRef<Path>`: a String seen as a path
          (:view (funcall (cdr (assoc (third coerce) (views-of (second coerce)) :test #'equal)) form)))
        form)))

(defun gen (node)
  "The Lisp form computing the Rust expression NODE."
  (convert-form node (gen-plain node)))

(defun gen-value (node)
  "Like GEN, for a value about to be stored or passed along. Rust copies a
`Copy` value read out of a place; where that value is a heap object here, so must we."
  (let ((form (gen-plain node)))
    (convert-form node
                  (if (and (place-expr-p node) (needs-copy-p (ty-of node)))
                      `(copy-value ,form)
                      form))))

(defun deref-all (form ty)
  "FORM computes a value of type TY. Returns a form for what lies behind all
its references and boxes, and that inner type."
  (let ((ty (prune ty)))
    (loop while (member (type-head ty) '(:ref :box))
          do (when (locative-ref-p ty) (setf form `(loc-value ,form)))
             (setf ty (prune (if (eq (car ty) :ref) (third ty) (second ty)))))
    (values form ty)))

(defun operand (node)
  "NODE's value with any references looked through (for arithmetic and comparison)."
  (values (deref-all (gen node) (ty-of node))))

(defun var-ref (var)
  (if (eq (var-kind var) :repl)
      `(symbol-value ',(var-sym var))
      (var-sym var)))

(defun simple-form-p (form)
  (or (symbolp form) (constantp form)))

(defun progn-form (forms)
  (cond ((null forms) nil)
        ((null (cdr forms)) (first forms))
        (t `(progn ,@forms))))

(defun and-form (tests)
  (cond ((null tests) t)
        ((null (cdr tests)) (first tests))
        (t `(and ,@tests))))

(defun wrap-form (ty form)
  "FORM reduced modulo 2^bits into the integer type TY."
  (if (int-signed-p ty)
      `(wrap-signed ,(int-bits ty) ,form)
      `(ldb (byte ,(int-bits ty) 0) ,form)))

;;; ------------------------------------------------------------------
;;; Places

(defun gen-place (expr &optional freeze)
  "A SETF-able form for the place EXPR. With FREEZE, sub-expressions are
evaluated once into temporaries; returns (values bindings place)."
  (let ((bindings '()))
    (labels ((frozen (form)
               (if (or (not freeze) (simple-form-p form))
                   form
                   (let ((tmp (gensym "P")))
                     (push (list tmp form) bindings)
                     tmp)))
             (object (base)
               (frozen (deref-all (gen base) (ty-of base))))
             (place (e)
               (ecase (car e)
                 (:path (gen e))
                 (:field
                  (let ((obj (object (second e))))
                    (if (info e :field)
                        `(,(field-accessor (info e :field)) ,obj)
                        `(svref ,obj ,(info e :tuple-index)))))
                 (:index
                  (let* ((obj (object (second e)))
                         (index (frozen (gen-value (third e))))
                         (reader (info e :index-impl))
                         (writer (info e :index-mut-impl)))
                    (cond ((null reader) `(vref ,obj ,index))
                          ;; x[i] on a type of yours: `index` gives the element,
                          ;; `index_mut` a `&mut` to it
                          ((null writer) (call-form reader obj index))
                          ((container-type-p (ty-of e)) (call-form writer obj index))
                          (t `(loc-value ,(call-form writer obj index))))))
                 (:unary
                  (let* ((inner (third e)) (inner-type (prune (ty-of inner))))
                    (cond ((locative-ref-p inner-type) `(loc-value ,(frozen (gen inner))))
                          ((and (eq (type-head inner-type) :box) (place-expr-p inner)) (place inner))
                          (t (gen inner))))))))
      (let ((result (place expr)))
        (values (nreverse bindings) result)))))

(defun place-form (expr) (nth-value 1 (gen-place expr)))

(defun gen-locative (expr)
  "A form making a first-class `&mut` to the place EXPR."
  (cond ((and (eq (car expr) :unary) (eq (second expr) :deref)
              (locative-ref-p (ty-of (third expr))))
         (gen (third expr)))            ; &mut *r is r
        ((place-expr-p expr)
         (multiple-value-bind (bindings place) (gen-place expr t)
           (if bindings
               `(let* ,bindings (locative ,place))
               `(locative ,place))))
        (t (let ((tmp (gensym "TMP")))
             `(let ((,tmp ,(gen-value expr))) (locative ,tmp))))))

;;; ------------------------------------------------------------------
;;; Patterns

(defun literal-test (lit form ty)
  (let ((value (gen lit)) (ty (prune ty)))
    (cond ((eq ty :bool) (if value form `(not ,form)))
          ((eq ty :char) `(char= ,form ,value))
          ((member ty '(:str :string)) `(string= ,form ,value))
          ((float-type-p ty) `(= ,form ,value))
          (t `(eql ,form ,value)))))

(defun compile-pattern (pat form)
  "Compile PAT against FORM, a form that can be evaluated repeatedly to get
the value being matched. Returns (values tests bindings): a list of test
forms, and an alist of (var . value-form)."
  (let ((tests '()) (bindings '()))
    (labels
        ((test (form) (push form tests))
         (walk-fields (pats indices accessors obj)
           (loop for p in pats
                 for i in indices
                 do (when i (walk p (funcall (nth i accessors) obj)))))
         (walk (pat form)
           (when (info pat :as-path)
             (return-from walk (walk (info pat :as-path) form)))
           (multiple-value-bind (obj inner) (deref-all form (ty-of pat))
             (ecase (car pat)
               ((:p-wild :p-rest) nil)
               (:p-bind
                (destructuring-bind (name mut by-ref sub) (cdr pat)
                  (declare (ignore name mut by-ref))
                  (let ((ty (ty-of pat)))
                    (push (cons (info pat :var)
                                (ecase (info pat :mode)
                                  (:move (if (needs-copy-p ty) `(copy-value ,form) form))
                                  (:ref form)
                                  (:ref-mut (if (container-type-p ty) form `(locative ,form)))))
                          bindings)
                    (when sub (walk sub form)))))
               (:p-lit (test (literal-test (second pat) obj inner)))
               (:p-range
                (destructuring-bind (lo hi inclusive) (cdr pat)
                  (let* ((lo (and lo (gen lo))) (hi (and hi (gen hi)))
                         (char (eq inner :char))
                         (below (and lo `(,(if char 'char<= '<=) ,lo ,obj)))
                         (above (and hi `(,(if char (if inclusive 'char<= 'char<) (if inclusive '<= '<))
                                          ,obj ,hi))))
                    (test (cond ((and lo hi inclusive) `(,(if char 'char<= '<=) ,lo ,obj ,hi))
                                ((and below above) `(and ,below ,above))
                                (t (or below above t)))))))
               (:p-ref
                (let ((ty (prune (ty-of pat))))
                  (walk (third pat) (if (locative-ref-p ty) `(loc-value ,form) form))))
               (:p-or
                (let ((alts (mapcar (lambda (alt) (multiple-value-list (compile-pattern alt form)))
                                    (second pat))))
                  (test `(or ,@(mapcar (lambda (alt) (and-form (first alt))) alts)))
                  (dolist (binding (second (first alts)))
                    (push (cons (car binding)
                                `(cond ,@(mapcar (lambda (alt)
                                                   (list (and-form (first alt))
                                                         (cdr (assoc (car binding) (second alt)))))
                                                 alts)))
                          bindings))))
               (:p-tuple
                (loop for p in (second pat)
                      for i in (info pat :indices)
                      do (when i (walk p `(svref ,obj ,i)))))
               (:p-slice
                (let* ((pats (second pat))
                       (n (length pats))
                       (rest (info pat :rest))
                       (fixed (if rest (1- n) n)))
                  (unless (info pat :array)
                    (test (if rest `(>= (length ,obj) ,fixed) `(= (length ,obj) ,fixed))))
                  (loop for p in pats
                        for i from 0
                        do (cond ((eql i rest)
                                  (when (eq (car p) :p-bind)
                                    (let ((end (if (= i (1- n)) nil `(- (length ,obj) ,(- n i 1)))))
                                      (push (cons (info p :var)
                                                  (if (eq (type-head (prune (ty-of p))) :array)
                                                      `(subseq ,obj ,i ,end)
                                                      `(slice ,obj ,i ,end)))
                                            bindings))))
                                 ((and rest (> i rest))
                                  (walk p `(aref ,obj (- (length ,obj) ,(- n i)))))
                                 (t (walk p `(aref ,obj ,i)))))))
               (:p-path
                (ecase (info pat :kind)
                  (:none (test `(eq ,obj :none)))
                  (:variant (test `(eq ,obj ,(variant-keyword (info pat :variant)))))
                  (:unit-struct nil)
                  (:const (test `(rust-equal ,obj ,(gvar-sym (info pat :gvar)))))))
               (:p-tuple-struct
                (let ((pats (third pat)) (indices (info pat :indices)))
                  (ecase (info pat :kind)
                    (:some (test `(some-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(some-value ,o))) obj))
                    (:ok (test `(ok-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(ok-value ,o))) obj))
                    (:err (test `(err-p ,obj))
                     (walk-fields pats indices (list (lambda (o) `(err-value ,o))) obj))
                    ((:variant :struct)
                     (when (info pat :variant)
                       (test `(typep ,obj ',(variant-sym (info pat :variant)))))
                     (walk-fields pats indices
                                  (mapcar (lambda (f) (lambda (o) `(,(field-accessor f) ,o)))
                                          (info pat :fields))
                                  obj)))))
               (:p-struct
                (when (info pat :variant)
                  (test `(typep ,obj ',(variant-sym (info pat :variant)))))
                (loop for (nil fpat) in (third pat)
                      do (walk fpat `(,(field-accessor (info fpat :field)) ,obj))))))))
      (walk pat form))
    (values (nreverse tests) (nreverse bindings))))

(defun bind-forms (bindings body)
  "BODY (a list of forms) with the pattern BINDINGS established around it.
Returns a list of forms. Variables of the rust> prompt become global values."
  (let ((globals (remove :local bindings :key (lambda (b) (var-kind (car b)))))
        (locals (remove :repl bindings :key (lambda (b) (var-kind (car b))))))
    (append (mapcar (lambda (b) `(setf (symbol-value ',(var-sym (car b))) ,(cdr b))) globals)
            (if locals
                (list `(let ,(mapcar (lambda (b) (list (var-sym (car b)) (cdr b))) locals)
                         ,@body))
                body))))

(defun call-with-scrutinee (expr function)
  "Call FUNCTION with a form naming EXPR's value; returns the wrapped result."
  (let ((form (gen expr)))
    (if (and (symbolp form) form (not (keywordp form)))
        (funcall function form)
        (let ((tmp (gensym "M")))
          `(let ((,tmp ,form)) ,(funcall function tmp))))))

(defun simple-binding-p (pat)
  "Is PAT just a variable name, bound by value?"
  (and (eq (car pat) :p-bind) (info pat :var) (eq (info pat :mode) :move)
       (null (fourth (cdr pat))) (not (info pat :as-path))))

(defun gen-parameter (pat)
  "For a parameter or loop pattern: (values variable wrapper ignored-p), where
WRAPPER turns body forms into body forms that destructure the variable."
  (cond ((simple-binding-p pat) (values (var-sym (info pat :var)) #'identity nil))
        ((eq (car pat) :p-wild) (values (gensym "_") #'identity t))
        (t (let ((arg (gensym "ARG")))
             (values arg
                     (lambda (body)
                       (bind-forms (nth-value 1 (compile-pattern pat arg)) body))
                     nil)))))

(defun float-safe (forms)
  "Rust's floats never trap: 1.0/0.0 is inf and 0.0/0.0 is NaN. Lisp's do."
  (if *uses-floats*
      `((with-rust-floats ,@forms))
      forms))

(defmacro with-codegen-state (&body body)
  `(let ((*fn-block* nil) (*fn-block-used* nil) (*uses-floats* nil) (*uses-lisp* nil)
         (*gen-loops* nil) (*lp-names* nil) (*referenced-globals* nil) (*calls-functions* nil))
     ,@body))

(defun contains-closure-p (tree)
  (and (consp tree)
       (or (eq (car tree) :closure)
           (loop for tail on tree while (consp tail)
                   thereis (contains-closure-p (car tail))))))

;;; ------------------------------------------------------------------
;;; Statements and blocks

(defun merge-let (binding body)
  "(let (BINDING) . BODY), flattening directly nested LETs into one LET*."
  (let ((inner (first body)))
    (if (and (null (cdr body)) (consp inner) (member (car inner) '(let let*))
             (not (and (consp (third inner)) (eq (car (third inner)) 'declare))))
        `(let* (,binding ,@(second inner)) ,@(cddr inner))
        `(let (,binding) ,@body))))

(defun gen-let (stmt rest)
  "Compile a `let`; REST is a thunk producing the forms that follow it."
  (destructuring-bind (pat syn init else-block) (cdr stmt)
    (declare (ignore syn))
    (cond
      ((and (simple-binding-p pat) (not else-block))
       (let ((var (info pat :var)) (value (and init (gen-value init))))
         (if (eq (var-kind var) :repl)
             (cons `(setf (symbol-value ',(var-sym var)) ,value) (funcall rest))
             (list (merge-let (list (var-sym var) value) (funcall rest))))))
      ((and (eq (car pat) :p-wild) (not else-block))
       (if init (cons (gen init) (funcall rest)) (funcall rest)))
      (t
       (let ((tmp (gensym "V")))
         (multiple-value-bind (tests bindings) (compile-pattern pat tmp)
           (list `(let ((,tmp ,(and init (gen init))))
                    ,@(when tests
                        `((unless ,(and-form tests)
                            ,(if else-block (gen else-block) '(match-failed)))))
                    ,@(bind-forms bindings (funcall rest))))))))))

(defun gen-body (stmts tail)
  "The forms for a block's statements and trailing expression."
  (cond ((null stmts) (and tail (list (gen-value tail))))
        (t (let ((stmt (first stmts)))
             (flet ((rest-forms () (gen-body (rest stmts) tail)))
               (ecase (car stmt)
                 (:let (gen-let stmt #'rest-forms))
                 (:expr (cons (gen (second stmt)) (rest-forms)))
                 (:item (rest-forms))))))))

(defun block-forms (block)
  "The body forms of a block expression (or of any expression)."
  (if (eq (car block) :block)
      (gen-body (second block) (third block))
      (list (gen-value block))))
