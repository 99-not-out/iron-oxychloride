;;;; types.lisp -- Rust types as s-expressions, unification, and the crate registry
;;;;
;;;; Types:  :i32 :u8 ... :f64 :bool :char :str :string :unit :never
;;;;         (:ref mut-p T) (:box T) (:vec T) (:slice T) (:array T n)
;;;;         (:option T) (:result T E) (:tuple T...) (:adt lisp-symbol)
;;;;         (:fn (T...) R) (:iter T) (:dyn (trait-symbol...) impl-p)
;;;;         :formatter :fmt-error, and TV structs (inference variables).
;;;;
;;;; (:dyn (shape) nil) is `dyn Shape`; with a true third element it is the
;;;; `impl Shape` of a parameter or result, which is represented the same way.

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Inference variables

(defstruct (tv (:constructor %make-tv (id kind))) id kind ref)

(defvar *tv-counter* 0)
(defvar *tvs* nil "Inference variables made while checking the current body.")

(defun fresh (&optional (kind :any))
  "A new inference variable. KIND is :any, :int ({integer}) or :float ({float})."
  (let ((v (%make-tv (incf *tv-counter*) kind)))
    (push v *tvs*)
    v))

(defun prune (ty)
  (loop while (and (tv-p ty) (tv-ref ty)) do (setf ty (tv-ref ty)))
  ty)

(defvar *trail* nil
  "Inside WITH-TRIAL-UNIFICATION: a box holding the inference variables bound so far.")

(defun bind-ref (v ty)
  (when *trail* (push v (car *trail*)))
  (setf (tv-ref v) ty)
  t)

(defmacro with-trial-unification (&body body)
  "Run BODY, then forget every binding of an inference variable it made."
  `(let ((*trail* (list nil)))
     (unwind-protect (progn ,@body)
       (dolist (v (car *trail*)) (setf (tv-ref v) nil)))))

(defparameter *int-types* '(:i8 :i16 :i32 :i64 :i128 :isize :u8 :u16 :u32 :u64 :u128 :usize))

(defun int-type-p (ty) (and (member ty *int-types*) t))
(defun float-type-p (ty) (and (member ty '(:f32 :f64)) t))
(defun int-signed-p (ty) (and (member ty '(:i8 :i16 :i32 :i64 :i128 :isize)) t))
(defun int-bits (ty)
  (ecase ty ((:i8 :u8) 8) ((:i16 :u16) 16) ((:i32 :u32) 32)
            ((:i64 :u64 :isize :usize) 64) ((:i128 :u128) 128)))
(defun int-min (ty) (if (int-signed-p ty) (- (ash 1 (1- (int-bits ty)))) 0))
(defun int-max (ty) (1- (ash 1 (if (int-signed-p ty) (1- (int-bits ty)) (int-bits ty)))))

(defun numeric-type-p (ty)
  (let ((ty (prune ty)))
    (or (int-type-p ty) (float-type-p ty)
        (and (tv-p ty) (member (tv-kind ty) '(:int :float)) t))))

(defun integral-type-p (ty)
  (let ((ty (prune ty)))
    (or (int-type-p ty) (and (tv-p ty) (eq (tv-kind ty) :int)))))

(defun tuple-type (elements) (if elements (cons :tuple elements) :unit))
(defun ref-type-p (ty) (and (consp ty) (eq (car ty) :ref)))
(defun type-head (ty) (and (consp ty) (car ty)))

(defun resolve (ty)
  "TY with every bound inference variable replaced by what it stands for."
  (let ((ty (prune ty)))
    (if (atom ty)
        ty
        (ecase (car ty)
          (:ref (list :ref (second ty) (resolve (third ty))))
          ((:vec :option :box :slice :iter) (list (car ty) (resolve (second ty))))
          (:result (list :result (resolve (second ty)) (resolve (third ty))))
          (:tuple (cons :tuple (mapcar #'resolve (cdr ty))))
          (:array (list :array (resolve (second ty)) (third ty)))
          ((:adt :dyn) ty)
          (:fn (list :fn (mapcar #'resolve (second ty)) (resolve (third ty))))))))

(defun type-vars-in (ty)
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (list ty))
          ((atom ty) nil)
          (t (ecase (car ty)
               (:ref (type-vars-in (third ty)))
               ((:vec :option :box :slice :iter :array) (type-vars-in (second ty)))
               (:result (append (type-vars-in (second ty)) (type-vars-in (third ty))))
               (:tuple (mapcan #'type-vars-in (cdr ty)))
               ((:adt :dyn) nil)
               (:fn (append (mapcan #'type-vars-in (second ty)) (type-vars-in (third ty)))))))))

;;; Traits. (Before TYPE-STRING, which prints their names.)

(defstruct trait
  name                                  ; "Shape"
  sym                                   ; SHAPE: names the trait in (:dyn (shape)), and
                                        ; prefixes its generic functions, SHAPE.AREA
  params                                ; type parameters: ((name default-syntax) ...)
  supers                                ; supertraits, as type syntax
  (methods (make-hash-table :test 'equal))   ; name -> TMETHOD
  assoc-types                           ; names of associated types
  (consts (make-hash-table :test 'equal))    ; name -> the `const` item
  impls                                 ; list of TIMPL
  std                                   ; true for a trait of the standard library
  item)

(defstruct tmethod
  name
  item                                  ; the fn item: signature and, perhaps, a default body
  self-kind
  sym                                   ; the generic function, for a method of a trait of yours
  dyn-sig                               ; FSIG for a call through a trait object
  default)                              ; (item . fsig): the default body, checked for any Self

(defstruct timpl
  trait
  self-type
  args                                  ; the trait's type arguments
  explicit-args                         ; how many of them the impl wrote down
  assoc                                 ; alist: associated type name -> type
  (methods (make-hash-table :test 'equal))   ; name -> FSIG
  (consts (make-hash-table :test 'equal))    ; name -> GVAR
  defaults                              ; names of the methods and consts taken from the trait's defaults
  item)

(defun type-string (ty)
  "TY in Rust syntax, for messages."
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (ecase (tv-kind ty) (:any "_") (:int "{integer}") (:float "{float}")))
          ((eq ty :unit) "()")
          ((eq ty :never) "!")
          ((eq ty :string) "String")
          ((eq ty :parse-int-error) "ParseIntError")
          ((eq ty :parse-float-error) "ParseFloatError")
          ((eq ty :formatter) "Formatter")
          ((eq ty :fmt-error) "fmt::Error")
          ((keywordp ty) (string-downcase (symbol-name ty)))
          ((stringp ty) ty)             ; a name standing for itself: see TRAIT-SIGNATURE-STRING
          (t (ecase (car ty)
               (:ref (format nil "&~:[~;mut ~]~A" (second ty) (type-string (third ty))))
               (:box (format nil "Box<~A>" (type-string (second ty))))
               (:vec (format nil "Vec<~A>" (type-string (second ty))))
               (:slice (format nil "[~A]" (type-string (second ty))))
               (:array (format nil "[~A; ~A]" (type-string (second ty)) (third ty)))
               (:option (format nil "Option<~A>" (type-string (second ty))))
               (:result (format nil "Result<~A, ~A>" (type-string (second ty)) (type-string (third ty))))
               (:tuple (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'type-string (cdr ty))
                               (= (length ty) 2)))
               (:adt (let ((adt (find-adt (second ty))))
                       (if adt (adt-name adt) (string-downcase (second ty)))))
               (:fn (format nil "fn(~{~A~^, ~})~:[ -> ~A~;~]" (mapcar #'type-string (second ty))
                            (eq (prune (third ty)) :unit) (type-string (third ty))))
               (:iter (format nil "impl Iterator<Item = ~A>" (type-string (second ty))))
               (:dyn (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" (third ty)
                             (mapcar (lambda (sym)
                                       (let ((trait (get sym 'trait)))
                                         (if trait (trait-name trait) (string-downcase sym))))
                                     (second ty)))))))))

;;; ------------------------------------------------------------------
;;; Unification

(defvar *deferred* nil "Checks to run once the body's types are all known.")
(defmacro defer (&body body) `(push (lambda () ,@body) *deferred*))

(defun occurs-in (v ty) (member v (type-vars-in ty)))

(defun bind-tv (v ty)
  (cond ((tv-p ty)
         (cond ((eq (tv-kind v) :any) (bind-ref v ty))
               ((eq (tv-kind ty) :any) (bind-ref ty v))
               ((eq (tv-kind v) (tv-kind ty)) (bind-ref v ty))
               (t nil)))
        ((and (ecase (tv-kind v)
                (:any t)
                (:int (int-type-p ty))
                (:float (float-type-p ty)))
              (not (occurs-in v ty)))
         (bind-ref v ty))
        (t nil)))

(defun unify (a b)
  "Make A and B the same type, binding inference variables. True on success."
  (let ((a (prune a)) (b (prune b)))
    (cond ((eq a b) t)
          ((tv-p a) (bind-tv a b))
          ((tv-p b) (bind-tv b a))
          ((and (consp a) (consp b) (eq (car a) (car b)))
           (ecase (car a)
             (:ref (and (eq (second a) (second b)) (unify (third a) (third b))))
             ((:vec :option :box :slice :iter) (unify (second a) (second b)))
             (:result (and (unify (second a) (second b)) (unify (third a) (third b))))
             (:tuple (and (= (length a) (length b)) (every #'unify (cdr a) (cdr b))))
             (:array (and (unify (second a) (second b)) (eql (third a) (third b))))
             (:adt (eq (second a) (second b)))
             (:dyn (equal (second a) (second b)))
             (:fn (and (= (length (second a)) (length (second b)))
                       (every #'unify (second a) (second b))
                       (unify (third a) (third b))))))
          (t nil))))

(defun could-unify (a b)
  "Would A and B unify? Nothing is bound."
  (with-trial-unification (unify a b)))

(defun peel (ty)
  "Strip every reference and Box layer: the type auto-deref arrives at."
  (let ((ty (prune ty)))
    (loop while (member (type-head ty) '(:ref :box))
          do (setf ty (prune (if (eq (car ty) :ref) (third ty) (second ty)))))
    ty))

;;; ------------------------------------------------------------------
;;; How types are represented at run time

(defun adt-of (ty)
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt) (find-adt (second ty)))))

(defun container-type-p (ty)
  "Is a value of TY a heap object with identity, mutable in place?
For these, `&mut T` is simply the object. For everything else it is a locative."
  (let ((ty (prune ty)))
    (cond ((member ty '(:string :str :formatter)) t)
          ((atom ty) nil)
          (t (case (car ty)
               ;; a trait object is the object itself, or a DYN-BOX around a value
               ((:vec :tuple :array :slice :iter :dyn) t)
               (:box (container-type-p (second ty)))
               (:adt (let ((adt (adt-of ty))) (and adt (eq (adt-kind adt) :struct))))
               (t nil))))))

(defun locative-ref-p (ty)
  "Is TY a `&mut T` that must be represented as a locative?"
  (let ((ty (prune ty)))
    (and (ref-type-p ty) (second ty) (not (container-type-p (third ty))))))

(defun copy-type-p (ty)
  "Rust's `Copy`."
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (and (member (tv-kind ty) '(:int :float)) t))
          ((keywordp ty) (not (member ty '(:string :str :formatter))))
          (t (case (car ty)
               (:ref (not (second ty)))
               (:tuple (every #'copy-type-p (cdr ty)))
               (:array (copy-type-p (second ty)))
               (:option (copy-type-p (second ty)))
               (:result (and (copy-type-p (second ty)) (copy-type-p (third ty))))
               (:adt (let ((adt (adt-of ty))) (and adt (adt-copy-p adt))))
               (:fn t)
               (t nil))))))

(defun needs-copy-p (ty)
  "A `Copy` type that is nonetheless a mutable heap object here, so reading it
out of a place has to duplicate it to keep Rust's value semantics."
  (let ((ty (prune ty)))
    (and (consp ty)
         (copy-type-p ty)
         (case (car ty)
           ((:tuple :array :option :result) t)
           (:adt (let ((adt (adt-of ty)))
                   (or (eq (adt-kind adt) :struct)
                       (cl:some #'variant-sym (adt-variants adt)))))
           (t nil)))))

(defun cl-type (ty)
  "The Lisp type specifier for values of the Rust type TY."
  (let ((ty (prune ty)))
    (cond ((int-type-p ty)
           (list (if (int-signed-p ty) 'signed-byte 'unsigned-byte) (int-bits ty)))
          ((eq ty :f32) 'single-float)
          ((eq ty :f64) 'double-float)
          ((eq ty :bool) 'boolean)
          ((eq ty :char) 'character)
          ((member ty '(:str :string)) 'string)
          ((atom ty) t)
          (t (case (car ty)
               (:ref (if (locative-ref-p ty) 'loc (cl-type (third ty))))
               (:box (cl-type (second ty)))
               ((:tuple :array) 'simple-vector)
               ((:vec :slice) 'vector)
               (:option '(or (member :none) some))
               (:result '(or ok err))
               (:adt (second ty))
               (:fn 'function)
               (:iter 'iter)
               (t t))))))

;;; ------------------------------------------------------------------
;;; Signatures and variables

(defstruct fsig
  name                                  ; Rust path, "add" or "Point::new"
  sym                                   ; the Lisp function
  params                                ; parameter types (without self)
  param-names
  ret
  self-kind                             ; nil, :value, :ref or :mut
  self-type
  kind                                  ; :fn or :extern
  conv                                  ; per parameter: NIL, or how an argument is converted
  boxed)                                ; the receiver is passed as a trait object

(defstruct gvar name sym type mutable kind value)  ; consts and statics
(defstruct var name sym type mut kind)             ; locals; KIND is :local or :repl

(defun fsig-all-params (f)
  "Parameter types including the receiver, as Lisp sees the function."
  (if (fsig-self-kind f)
      (cons (ecase (fsig-self-kind f)
              (:value (fsig-self-type f))
              (:ref (list :ref nil (fsig-self-type f)))
              (:mut (list :ref t (fsig-self-type f))))
            (fsig-params f))
      (fsig-params f)))

(defun fsig-string (f)
  (format nil "fn ~A(~{~A~^, ~})~:[ -> ~A~;~]"
          (fsig-name f)
          (append (case (fsig-self-kind f)
                    (:value (list "self")) (:ref (list "&self")) (:mut (list "&mut self")))
                  (loop for ty in (fsig-params f)
                        for name in (fsig-param-names f)
                        collect (format nil "~A: ~A" name (type-string ty))))
          (eq (prune (fsig-ret f)) :unit) (type-string (fsig-ret f))))

;;; ------------------------------------------------------------------
;;; Crates: one per Lisp package

(defstruct crate
  package
  (types (make-hash-table :test 'equal))     ; "Point" -> ADT
  (fns (make-hash-table :test 'equal))       ; "add" -> FSIG
  (globals (make-hash-table :test 'equal))   ; "MAX" -> GVAR
  (aliases (make-hash-table :test 'equal))   ; "Meters" -> type
  (traits (make-hash-table :test 'equal))    ; "Shape" -> TRAIT
  (imports (make-hash-table :test 'equal))   ; variants brought in by `use`: see IMPORTED-VARIANT
  (repl-vars (make-hash-table :test 'equal)) ; "x" -> VAR
  (owners (make-hash-table :test 'equal)))   ; (symbol . namespace) -> Rust path

(defvar *crate-package* (find-package :rust-user)
  "The package Rust definitions are compiled into by default.")
(defvar *crates* (make-hash-table :test 'eq))
(defvar *crate* nil "The crate being compiled.")

(defun crate-for (package)
  (let ((package (or (find-package package) (make-package package :use '(:cl)))))
    (or (gethash package *crates*)
        (setf (gethash package *crates*) (make-crate :package package)))))

(defvar *builtin-types* (make-hash-table :test 'equal)
  "Rust name -> ADT, for the standard types that are ordinary enums.")

(setf (gethash "Ordering" *builtin-types*)
      (register-adt '(:name "Ordering" :sym ordering :kind :enum :copy t
                      :variants ((:name "Less" :style :unit :keyword :less :disc -1)
                                 (:name "Equal" :style :unit :keyword :equal :disc 0)
                                 (:name "Greater" :style :unit :keyword :greater :disc 1)))))

(defun find-type-def (name)
  (or (gethash name (crate-types *crate*)) (gethash name *builtin-types*)))
(defun find-fn (name) (gethash name (crate-fns *crate*)))
(defun find-global (name) (gethash name (crate-globals *crate*)))

;;; ------------------------------------------------------------------
;;; Names.  snake_case and CamelCase both become LISP-CASE.

(defun lisp-name (rust-name)
  "\"fooBar_baz\" => \"FOO-BAR-BAZ\"; \"HTTPServer\" => \"HTTP-SERVER\"."
  (let ((n (length rust-name)))
    (with-output-to-string (out)
      (dotimes (i n)
        (let ((c (char rust-name i))
              (prev (and (> i 0) (char rust-name (1- i))))
              (next (and (< (1+ i) n) (char rust-name (1+ i)))))
          (cond ((char= c #\_)
                 (write-char (if (and prev next (alphanumericp prev) (alphanumericp next)) #\- #\_) out))
                ((and (upper-case-p c) prev
                      (or (lower-case-p prev)
                          (and (upper-case-p prev) next (lower-case-p next))))
                 (write-char #\- out)
                 (write-char c out))
                (t (write-char (char-upcase c) out))))))))

(defun global-symbol (name)
  "The crate's own symbol called NAME, for defining things on. A name merely
inherited from another package (LIST, say, from CL) is shadowed first: Rust's
`fn list()` must not redefine CL:LIST."
  (let ((package (crate-package *crate*)))
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((member status '(:internal :external)) sym)
            (status (shadow (list name) package) (find-symbol name package))
            (t (intern name package))))))

(defun inherited-function (name)
  "The symbol called NAME that the crate's package inherits from another, if
Lisp has a function, macro or special form by that name."
  (multiple-value-bind (sym status) (find-symbol name (crate-package *crate*))
    (and (eq status :inherited)
         (or (fboundp sym) (special-operator-p sym))
         sym)))

(defun local-symbol (rust-name)
  "A symbol for a local variable. Usually the obvious one, so that lisp!(...)
can refer to Rust locals by name; but never one Lisp refuses to bind (T, PI...)."
  (let ((name (lisp-name rust-name)) (package (crate-package *crate*)))
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((null status) (intern name package))
            ((or (constantp sym) (not (eq (sb-int:info :variable :kind sym) :unknown)))
             (make-symbol name))
            (t sym)))))

(defun claim (sym namespace rust-path where)
  "Record that RUST-PATH owns SYM in NAMESPACE; complain when two different
Rust names collapse onto the same Lisp name."
  (let* ((key (cons sym namespace))
         (owner (gethash key (crate-owners *crate*))))
    (when (and owner (string/= owner rust-path))
      (rust-error where "`~A` and `~A` both map to the Lisp name ~A; rename one of them"
                  owner rust-path sym))
    (set-table (crate-owners *crate*) key rust-path)
    sym))
