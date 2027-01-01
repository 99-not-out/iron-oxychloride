;;;; late.lisp -- Lisp calls Rust whose types nobody has said (docs/adr/0040)
;;;;
;;;; Rust is bound when it is compiled: a call of something generic is a call
;;;; of the function that was made for the types of that call, TALLY<I32>. Lisp
;;;; is bound when it is run. So Lisp has one more function for each generic
;;;; one, TALLY, that no Rust ever calls: it reads the types off what it is
;;;; given, has the compiler make the function for them if there is none yet,
;;;; and calls that.
;;;;
;;;; The rest is what else Lisp wants of Rust when it does not say a type: to
;;;; call what a path names (RUST:CALL), to have what is in an Ok (RUST:VALUE),
;;;; and to go through whatever Rust's `for` would (RUST:DO-EACH).

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; The type that a value of Lisp's has in Rust
;;;
;;; A type here is one of the compiler's, with :_ in the place of what the
;;; value does not say, as `_` is written in Rust: an empty vector is a `Vec`
;;; of that. An integer that is no i32 is (:WIDE integer), which is no type and
;;; is refused if nothing else says what it is.

(defun element-type-of (vector)
  "The Rust type of the elements of VECTOR, if Lisp made it to hold those of
one type: :U8 of a vector of octets."
  (let ((type (array-element-type vector)))
    (case type
      ((t nil) nil)
      (double-float :f64)
      (single-float :f32)
      ((character base-char) :char)
      (bit :u8)
      (fixnum :i64)
      (t (when (and (consp type) (member (car type) '(signed-byte unsigned-byte)))
           (cdr (find-if (lambda (entry) (<= (second type) (car entry)))
                         (if (eq (car type) 'signed-byte)
                             '((8 . :i8) (16 . :i16) (32 . :i32) (64 . :i64))
                             '((8 . :u8) (16 . :u16) (32 . :u32) (64 . :u64))))))))))

(defun struct-type-of (value)
  "The type of VALUE, a struct or a variant with fields of Rust's: the
parameters are part of what it is. NIL of any other structure of Lisp's."
  (let* ((name (type-of value))
         (adt (or (find-adt name) (get name 'variant-of))))
    (and adt (null (adt-params adt)) (cons :adt (or (adt-instance-of adt) (list (adt-sym adt)))))))

(defun enum-type-of (keyword)
  "The type of KEYWORD, a variant without fields, if only one enum of Rust's
has one of the name. (An Option's `None` is in no type of its own.)"
  (let ((enums (and (not (eq keyword :none)) (get keyword 'rust-enums))))
    (when (and enums (null (rest enums)))
      (let ((adt (find-adt (first enums))))
        (and adt (null (adt-params adt))
             (cons :adt (or (adt-instance-of adt) (list (adt-sym adt)))))))))

(defun type-said-by (value)
  "The type that VALUE is taken for where nothing else says what it is, or :_.
Second value: is it surely of that type? A number may be of any type of
number, and a text a `String`."
  (typecase value
    (string (values '(:ref nil :str) nil))
    ((signed-byte 32) (values :i32 nil))
    (integer (values (list :wide value) nil))
    (double-float (values :f64 t))
    (single-float (values :f32 t))
    (character (values :char t))
    ((member t nil) (values :bool t))
    (vector (let ((of (element-type-of value)))
              (cond (of (values (list :vec of) t))
                    ((zerop (length value)) (values '(:vec :_) nil))
                    (t (values (list :vec (values (type-said-by (aref value 0)))) nil)))))
    (some (multiple-value-bind (of surely) (type-said-by (some-value value))
            (values (list :option of) surely)))
    (ok (values (list :result (values (type-said-by (ok-value value))) :_) nil))
    (err (values (list :result :_ (values (type-said-by (err-value value)))) nil))
    (keyword (let ((type (enum-type-of value))) (values (or type :_) (and type t))))
    (hash-table (values (append (table-type-of value '(hash-set hash-map)) '(:random-state)) nil))
    (async-block (values (list :std 'async-block (async-block-gives value)) t))
    (structure-object (let ((type (struct-type-of value)))
                        (cond (type (values type t))
                              ((sorted-map-p value)
                               (values (table-type-of value '(btree-set btree-map)) nil))
                              (t (values :_ nil)))))
    (t (values :_ nil))))

(defun table-type-of (table heads)
  "The type of TABLE, a set or a map: HEADS are what each is called."
  (let ((entry (funcall (the function (iter-next (table-iterator table)))))
        (set (table-set-p table)))
    (flet ((type (place)
             (cond ((eq entry '%done) :_)
                   (t (values (type-said-by (if set entry (aref entry place))))))))
      (if set
          (list :std (first heads) (type 0))
          (list :std (second heads) (type 0) (type 1))))))

(defun mentions-p (word type)
  "Is WORD, :_ or :WIDE, anywhere in TYPE?"
  (if (consp type)
      (cl:some (lambda (part) (mentions-p word part)) type)
      (eq type word)))

;;; ------------------------------------------------------------------
;;; Which types a call is for

(defstruct (plan (:constructor make-plan (name entry formals params &optional (names '()))))
  "What is called, and how its types are read off what it is called with."
  name                                  ; what Rust calls it, for what is said when it is refused
  entry                                 ; a GFN, or an FSIG; NIL for a path of RUST:CALL
  formals                               ; the types of what it takes, over (:param ...)
  params                                ; which of those there are, in order
  names                                 ; what it calls what it takes
  (trait nil)                           ; whose method it is, if NAME is a path from where that is
  (made '()))                           ; a list of (types . (function . type of what it gives)):
                                        ; replaced and never changed, since threads read it

(defun match-types (formal type note)
  "TYPE is a type that is known, in the place of FORMAL: NOTE what that says of
the parameters in FORMAL."
  (cond ((atom formal) nil)
        ((eq (car formal) :param) (funcall note (second formal) type t))
        ((and (consp type) (eq (car type) (car formal)) (= (length type) (length formal)))
         (loop for part in (cdr formal)
               for its in (cdr type)
               do (match-types part its note)))))

(defun read-types-off (formal value note)
  "VALUE is given for what is of the type FORMAL. Call NOTE with each parameter
in FORMAL that VALUE says something of, the type, and whether it is surely
that."
  (labels ((elements (of value)
             (when (vectorp value)
               (let ((type (element-type-of value)))
                 (cond (type (match-types of type note))
                       ((plusp (length value)) (read-types-off of (aref value 0) note)))))))
    (when (consp formal)
      (when (loc-p value) (setf value (loc-value value)))
      (case (car formal)
        (:param (multiple-value-bind (type surely) (type-said-by value)
                  (unless (eq type :_) (funcall note (second formal) type surely))))
        (:ref (read-types-off (third formal) value note))
        (:box (read-types-off (second formal) value note))
        ((:slice :vec) (elements (second formal) value))
        (:array (elements (second formal) value)
         (when (vectorp value) (match-types (third formal) (length value) note)))
        (:option (when (some-p value) (read-types-off (second formal) (some-value value) note)))
        (:result (cond ((ok-p value) (read-types-off (second formal) (ok-value value) note))
                       ((err-p value) (read-types-off (third formal) (err-value value) note))))
        (:iter (let ((of (second formal)))
                 (cond ((vectorp value) (elements of value))
                       ((consp value) (read-types-off of (first value) note))
                       ((some-p value) (read-types-off of (some-value value) note))
                       ((or (hash-table-p value) (sorted-map-p value))
                        (let ((type (type-said-by value)))
                          (unless (mentions-p :_ type)
                            (match-types of (if (table-set-p value) (third type) (list :tuple (third type) (fourth type)))
                                         (lambda (param type surely)
                                           (declare (ignore surely))
                                           (funcall note param type nil))))))
                       ((and (typep value 'structure-object) (struct-type-of value))
                        (match-types of (nth-value 1 (each-of value)) note)))))
        (:tuple (when (and (vectorp value) (= (length value) (length (cdr formal))))
                  (loop for part in (cdr formal)
                        for its across value
                        do (read-types-off part its note))))
        (:adt (when (typep value 'structure-object)
                (match-types formal (struct-type-of value) note)))
        (:std (case (second formal)
                ((rc arc) (when (rc-cell-p value)
                            (read-types-off (third formal) (rc-value value) note)))
                ((ref-cell cell mutex rw-lock)
                 (when (ref-cell-p value)
                   (read-types-off (third formal) (ref-cell-value value) note)))
                ((vec-deque linked-list binary-heap) (elements (third formal) value))
                ((hash-map hash-set btree-map btree-set)
                 (when (or (hash-table-p value) (sorted-map-p value))
                   (when (hash-table-p value)
                     (match-types (car (last formal)) :random-state note))
                   (let ((entry (funcall (the function (iter-next (table-iterator value))))))
                     (cond ((eq entry '%done))
                           ((table-set-p value) (read-types-off (third formal) entry note))
                           (t (read-types-off (third formal) (aref entry 0) note)
                              (read-types-off (fourth formal) (aref entry 1) note))))))))))))

(defun types-for (plan args)
  "What ARGS say of the parameters of PLAN: for each a type, or NIL. What is
sure goes before what is only taken for something, and otherwise the first
goes before the rest."
  (let ((params (plan-params plan)))
    (when params
      (let ((types (make-list (length params) :initial-element nil))
            (sure '()))
        (flet ((note (param type surely)
                 (let* ((place (nthcdr (or (position param params :test #'equal)
                                           (return-from note))
                                       types))
                        (was-sure (member param sure :test #'equal)))
                   (when (or (null (car place))
                             (and surely (not was-sure))
                             (and (not was-sure) (mentions-p :_ (car place))
                                  (not (mentions-p :_ type))))
                     (setf (car place) type)
                     (when surely (push param sure))))))
          (declare (dynamic-extent #'note))
          (loop for formal in (plan-formals plan)
                for arg in args
                do (read-types-off formal arg #'note)))
        types))))

(defun filled (type)
  "TYPE for the compiler to work with: something still to be found out in the
place of each :_ in it, and of NIL."
  (labels ((fill-in (type)
             (cond ((eq type :_) (fresh))
                   ((atom type) type)
                   (t (mapcar #'fill-in type)))))
    (if type (fill-in type) (fresh))))

;;; ------------------------------------------------------------------
;;; Having a function made

(defun place-of-call (node)
  "Say that NODE is where the text of the call starts, which is all there is."
  (setf (gethash node *locs*) (cons 1 1))
  node)

(defun refuse-late (plan code fmt &rest args)
  "The call that PLAN is of is refused."
  (error (loc-error (cons 1 1) (apply #'format nil fmt args)
                    :code code
                    :notes (and (plan-params plan)
                                (list (list (format nil "help: say the types in Rust, as in `(rust:call \"~A::<..>\" ..)`"
                                                    (plan-name plan))))))))

(defun call-as-planned (plan made args)
  "Call MADE, the function that PLAN has for ARGS. What Rust takes as an
iterator may be anything that `for` goes through."
  (apply (the (or symbol function) made)
         (if (find :iter (plan-formals plan) :key #'type-head)
             (loop for formal in (plan-formals plan)
                   for arg in args
                   collect (if (eq (type-head formal) :iter) (values (each-of arg)) arg))
             args)))

(defun check-what-is-given (plan types args)
  "Refuse the call that PLAN is of if ARGS are too many or too few, or if one
of them says only that it is not what a number is taken for."
  (let ((wanted (length (plan-formals plan)))
        (given (length args)))
    (unless (= wanted given)
      (error (loc-error (cons 1 1)
                        (format nil "this function takes ~D argument~:P but ~D argument~:P ~:*~[were~;was~:;were~] supplied"
                                wanted given)
                        :code "E0061")))
    (dolist (type types)
      (when (mentions-p :wide type)
        (labels ((wide (type)
                   (cond ((atom type) nil)
                         ((eq (car type) :wide) (second type))
                         (t (cl:some #'wide type)))))
          (refuse-late plan nil "~D is no `i32`, which is what `~A` takes a number for where nothing says its type"
                       (wide type) (plan-name plan)))))))

(defun shown-call (plan)
  "The call that PLAN is of, as it is shown where something is wrong with it."
  (format nil "~A(~{~A~^, ~})" (plan-name plan) (plan-names plan)))

(defmacro compiling-for-lisp ((crate) &body body)
  "Run BODY, which compiles something into CRATE for a call from Lisp."
  (let ((c (gensym "CRATE")))
    `(let* ((,c ,crate)
            (*crate-package* (crate-package ,c))
            (*source-name* nil) (*source-file* nil) (*line-offset* 0)
            (*lisp-callers* nil))
       (with-crate-locked (,c) ,@body))))

(defun make-for-types (plan types args)
  "The function that the generic one of PLAN is for TYPES, made now if there is
none: the one that Rust would use. => (symbol . the type of what it gives)."
  (let ((gfn (plan-entry plan))
        (sig nil))
    (compiling-for-lisp ((gfn-crate gfn))
      (install-definitions
       (compile-source
        (shown-call plan)
        :ask (lambda ()
               (check-what-is-given plan types args)
               (with-inference
                 (setf sig (use-gfn gfn (place-of-call (list :path (list (plan-name plan)) nil nil))))
                 (let ((bindings (use-bindings (fsig-use sig))))
                   (loop for (nil . open) in bindings
                         for type in types
                         do (when type (unify open (filled type))))
                   (handler-bind
                       ((rust-compile-error
                          (lambda (e)
                            (declare (ignore e))
                            (let ((unknown (find-if (lambda (binding)
                                                      (not (concrete-type-p (resolve (cdr binding)))))
                                                    bindings)))
                              (when unknown
                                (refuse-late plan "E0282"
                                             "type annotations needed: no argument of `~A` says what `~A` is"
                                             (plan-name plan) (car unknown)))))))
                     (finish-inference))
                   (setf sig (cons (fsig-sym sig) (resolve (fsig-ret sig)))))))))
      sig)))

(defun made-for (plan args)
  "What PLAN calls when it is given ARGS: (function . the type of what it
gives), made now if this is the first time for such types."
  (let ((types (types-for plan args)))
    (or (and (= (length args) (length (plan-formals plan)))
             (cdr (assoc types (plan-made plan) :test #'equal)))
        (let ((made (if (plan-entry plan)
                        (make-for-types plan types args)
                        (make-for-path plan types args))))
          (sb-ext:atomic-push (cons types made) (plan-made plan))
          made))))

;;; ------------------------------------------------------------------
;;; The function that Lisp calls something generic by

(defstruct (late (:constructor make-late (path entries checks)))
  "What the Lisp function of something generic goes by."
  path                                  ; what Rust calls it
  entries                               ; what it is: one, or one for each type that has it for itself
  checks                                ; is arithmetic checked in what is made for it?
  (plans nil)                           ; for each entry: see PLANS-OF
  function)                             ; the Lisp function

(defun plan-of (entry)
  "The PLAN for ENTRY: a GFN, an FSIG, or a trait with one of its methods."
  (if (consp entry)
      (destructuring-bind (trait . tm) entry
        (asking-only ("" (item-crate (trait-item trait)))
          (with-inference
            (plan-over (format nil "~A::~A" (trait-name trait) (tmethod-name tm))
                       (taken-by-trait trait tm)
                       trait))))
      (let ((sig (if (gfn-p entry) (gfn-sig entry) entry)))
        (make-plan (fsig-name sig) entry (fsig-all-params sig)
                   (and (gfn-p entry) (gfn-params entry))
                   (append (and (fsig-self-kind sig) (list "self")) (fsig-param-names sig))))))

(defun plans-of (late)
  "The PLANs of LATE, which are made when it is called for the first time."
  (or (late-plans late)
      (setf (late-plans late) (mapcar #'plan-of (late-entries late)))))

(defun plan-for (late args)
  "Which of what LATE is of is called with ARGS: where several types that are
made of a generic one have a method of the name, the one of the type that the
first argument is of."
  (let ((plans (plans-of late)))
    (if (null (rest plans))
        (first plans)
        (labels ((fits-p (formal type)
                   (cond ((equal formal type))
                         ((or (atom formal) (atom type)) nil)
                         ((eq (car formal) :param))
                         ((eq (car formal) :ref) (fits-p (third formal) type))
                         (t (and (= (length formal) (length type)) (every #'fits-p formal type))))))
          (let ((type (and args (type-said-by (if (loc-p (first args)) (loc-value (first args)) (first args))))))
            (or (find-if (lambda (plan) (and (plan-formals plan) (fits-p (first (plan-formals plan)) type)))
                         plans)
                (refuse-here (shown-call (first plans)) "E0599"
                             "no function `~A` is found for what it is called with" (late-path late))))))))

(defun refuse-here (text code fmt &rest args)
  "Refuse a call, of which TEXT is what is shown."
  (with-source ((list text nil 0))
    (error (loc-error (cons 1 1) (apply #'format nil fmt args) :code code))))

(defun late-made (late args)
  "What LATE calls when it is given ARGS: see MADE-FOR. Second value: the PLAN."
  (let* ((plan (plan-for late args))
         (entry (plan-entry plan)))
    (values (if (fsig-p entry)
                (cons (fsig-sym entry) (fsig-ret entry))
                (let ((*overflow-checks* (late-checks late)))
                  (made-for plan args)))
            plan)))

(defun late-call (late args)
  "Call what LATE is of with ARGS."
  (multiple-value-bind (made plan) (late-made late args)
    (call-as-planned plan (car made) args)))

(defun signature-in-full (entry)
  "ENTRY as Rust writes it: see PLAN-OF."
  (cond ((consp entry) (trait-signature-string (car entry) (cdr entry)))
        ((gfn-p entry) (gfn-string entry))
        (t (fsig-string entry))))

(defun define-for-all-types (sym late)
  "SYM is a generic function of Lisp's, for a method of a trait. LATE is called
where it has no method for what it is given: no Rust has asked for one yet. It
has none more for that, since the methods that it has are what implements the
trait; and what is no value of Rust's is what CLOS says it is."
  (let ((function (fdefinition sym)))
    (setf (late-function late) function)
    (defmethod no-applicable-method ((generic (eql function)) &rest args)
      (if (eq (type-said-by (if (loc-p (first args)) (loc-value (first args)) (first args))) :_)
          (call-next-method)
          ;; (asked for by its name: this form holds the last method that it
          ;; made, and would hold LATE, and the crate that it is of)
          (late-call (get sym 'late) args)))))

(defun forget-for-all-types (sym)
  "Nothing calls SYM any more: take back what DEFINE-FOR-ALL-TYPES did for it,
if it did. (Lisp would hold the function for as long as it runs.)"
  (let ((function (and (fboundp sym) (fdefinition sym))))
    (when (typep function 'generic-function)
      (let ((method (find-method #'no-applicable-method '() (list (list 'eql function)) nil)))
        (when method (remove-method #'no-applicable-method method))))))

(defun define-late-functions (names)
  "Give each of NAMES, which are *LATE-NAMES*, its function. Returns an entry
for each that was a function that Rust may have been compiled to call, as
CHANGED-SIGNATURES does: it is none that Rust can call any more."
  (let ((changed '()))
    (loop for (sym . entries) in (remove-duplicates names :key #'car :from-end t)
          do (let* ((entries (funcall entries))
                    (first (first entries))
                    (late (make-late (cond ((consp first)
                                            (format nil "~A::~A" (trait-name (car first)) (tmethod-name (cdr first))))
                                           (t (fsig-name (if (gfn-p first) (gfn-sig first) first))))
                                     entries *overflow-checks*)))
               (setf (get sym 'late) late)
               (if (and (consp first) (tmethod-sym (cdr first)))
                   (define-for-all-types sym late)
                   (let ((was (signature-of sym (get sym 'lisp-code))))
                     (when was
                       (push (cons sym was) changed)
                       (remprop sym 'lisp-code)
                       ;; (Lisp was told what the function that had the name
                       ;; gives, and warns that it is told something else now)
                       (handler-bind ((warning #'muffle-warning))
                         (proclaim `(ftype function ,sym))))
                     (setf (late-function late) (lambda (&rest args) (late-call late args))
                           (fdefinition sym) (late-function late)
                           (documentation sym 'function)
                           (format nil "~{~A~^~%~}" (mapcar #'signature-in-full entries)))))))
    changed))

(defun define-late-functions-of (package names)
  "Give each of NAMES its function: symbols that the crate of PACKAGE has for
what is generic in it. (A form of RUST:RUST's, for where that is evaluated: a
compiled file is loaded where nothing of it has been defined.)"
  (let ((crate (crate-for package)))
    (define-late-functions (loop for sym in names collect (cons sym (gethash sym (crate-late crate)))))
    (values)))

;;; ------------------------------------------------------------------
;;; What a path of Rust's names, and what an expression is for a type

(defun kept-for (key make)
  "What MAKE gives, a function, or what it gave for KEY when it was last asked,
in the crate of *CRATE-PACKAGE*, if nothing has been declared since."
  (let* ((table (crate-asked (crate-for *crate-package*)))
         (now (car **definitions-kept**))
         (kept (gethash key table)))
    (if (and kept (eql (car kept) now))
        (cdr kept)
        (let ((made (funcall make)))
          (setf (gethash key table) (cons now made))
          made))))

(defun compiled-as (source types &optional trait)
  "The function that SOURCE, an expression of Rust's, is where one is wanted
that takes what is of TYPES. It is written in the crate of *CRATE-PACKAGE*; or,
if TRAIT is given, where that is. => (function . the type of what it gives)."
  (compiling-for-lisp ((if trait (item-crate (trait-item trait)) (crate-for *crate-package*)))
    (let ((compilation
            (compile-source source :repl t
                                   :wanted (lambda (check)
                                             (let ((*module* (and trait (getf (cdr (trait-item trait)) :module)))
                                                   (*block-uses* (and trait (getf (cdr (trait-item trait)) :frames))))
                                               (funcall check (lambda ()
                                                                (list :fn (mapcar #'filled types) (fresh)))))))))
      (install-definitions compilation)
      (let* ((function (run-body compilation))
             (name (sb-kernel:%fun-name function)))
        ;; (one that has a name is called by it: it may be defined again)
        (cons (if (and name (symbolp name) (fboundp name) (eq (fdefinition name) function))
                  name
                  function)
              (third (c-type compilation)))))))

(defun taken-by-trait (trait tm)
  "What TM, a method of TRAIT, takes: whose it is depends on what it is given."
  (with-trait-scope (trait)
    (let* ((*self-type* (fresh))
           (*type-env* (append (trait-env trait (loop repeat (length (trait-params trait)) collect (fresh)))
                               (mapcar (lambda (name) (cons (format nil "Self::~A" name) (fresh)))
                                       (trait-assoc-types trait)))))
      (fsig-all-params (make-signature (tmethod-item tm) (tmethod-name tm) nil
                                       :self-type *self-type* :generic t)))))

(defun plan-over (path formals &optional trait)
  "The PLAN for PATH, which takes what is of the types FORMALS: what is still to
be found out in those is what each call says. PATH is written where TRAIT is,
if that is given."
  (let ((open '()))
    (labels ((opened (type)
               (let ((type (prune type)))
                 (cond ((or (tv-p type) (member (type-head type) '(:param :proj)))
                        (unless (member type open :test #'equal) (setf open (append open (list type))))
                        (list :param (position type open :test #'equal)))
                       ((atom type) type)
                       (t (mapcar #'opened type))))))
      (let* ((formals (mapcar #'opened formals))
             (plan (make-plan path nil formals (loop for i below (length open) collect i))))
        (setf (plan-trait plan) trait)
        plan))))

(defun path-plan (path count)
  "The PLAN for the function that PATH names in Rust, which is called with
COUNT arguments. What it takes is what the compiler says that a function by
that path takes; or, where it cannot say without knowing more, anything."
  (with-crate-locked ((crate-for *crate-package*))
    (asking-only (path)
      (multiple-value-bind (items stmts tail) (with-crate-macros (parse-repl-input path))
        (unless (and tail (null items) (null stmts) (member (car tail) '(:path :qpath)))
          (rust-error nil "`rust:call` is given the path of a function, and not `~A`" path))
        (or (handler-case
                (with-inference
                  (let* ((segs (and (eq (car tail) :path) (rest (second tail)) (fold-value-path (second tail))))
                         (trait (and segs (trait-before-last segs)))
                         (tm (and trait (gethash (car (last segs)) (trait-methods trait)))))
                    (if tm
                        (plan-over path (taken-by-trait trait tm))
                        (let ((type (prune (check-expr tail (list :fn (loop repeat count collect (fresh))
                                                                  (fresh))))))
                          (and (eq (type-head type) :fn) (plan-over path (second type)))))))
              (rust-compile-error () nil))
            (with-inference (plan-over path (loop repeat count collect (fresh)))))))))

(defun make-for-path (plan types args)
  "What the path of PLAN names for TYPES: see COMPILED-AS."
  (with-source ((list (plan-name plan) nil 0))
    (check-what-is-given plan types args))
  (compiled-as (plan-name plan)
               (mapcar (lambda (formal)
                         (labels ((written (type)
                                    (cond ((atom type) type)
                                          ((eq (car type) :param) (or (nth (second type) types) :_))
                                          (t (mapcar #'written type)))))
                           (written formal)))
                       (plan-formals plan))
               (plan-trait plan)))

(defun call-made (path args)
  "What `(rust:call PATH ARGS...)` calls: see MADE-FOR. Second value: the PLAN."
  (let ((plan (kept-for path (lambda () (path-plan path (length args))))))
    (values (made-for plan args) plan)))

(defun call (path &rest args)
  "Call the function that PATH, a string, names in Rust, in the crate of
RUST:*CRATE-PACKAGE*, with ARGS. What the arguments do not say of its types is
said there: (rust:call \"parsed::<u8>\" \"12\")."
  (multiple-value-bind (made plan) (call-made path args)
    (call-as-planned plan (car made) args)))

;;; ------------------------------------------------------------------
;;; What is in an Ok or a Some

(define-condition returned-error (error)
  ((value :initarg :value :reader returned-error-value)
   (message :initarg :message :reader returned-error-message))
  (:report (lambda (c stream) (write-string (returned-error-message c) stream)))
  (:documentation "Rust gave Lisp an Err, or a None, and Lisp wanted what is
in an Ok or a Some: see RUST:VALUE. The value is what is in the Err, or :NONE."))

(defun signature-of-function (sym)
  "The FSIG of the function that SYM is the Lisp name of, if it is one of
Rust's that has a name of its own."
  (let* ((package (symbol-package sym))
         (module (and package (gethash package *module-packages*)))
         (crate (if module (module-crate module) (and package (gethash package *crates*)))))
    (labels ((look (entry)
               (typecase entry
                 (fsig (when (eq (fsig-sym entry) sym) (return-from signature-of-function entry)))
                 (gfn (loop for made being the hash-values of (gfn-instances entry)
                            do (look (if (consp made) (car made) made))))
                 (list (mapc #'look entry)))))
      (when crate
        (loop for entry being the hash-values of (crate-fns crate) do (look entry))
        (loop for adt being the hash-values of (crate-types crate)
              do (loop for entry being the hash-values of (adt-methods adt) do (look entry)))
        (let ((*crate* crate))
          (dolist (trait (all-traits))
            (dolist (written (trait-impls trait))
              (dolist (impl (cons written (and (timpl-params written) (impl-instances written))))
                (loop for entry being the hash-values of (timpl-methods impl) do (look entry))))))
        nil))))

(defun type-given-by (name args)
  "The type of what the function called NAME gives when it is called with
ARGS, if it is one of Rust's. NIL if that is not known."
  (let ((late (get name 'late)))
    (cond ((eq name 'call) (cdr (call-made (first args) (rest args))))
          ((and late (eq (late-function late) (fdefinition name))) (cdr (late-made late args)))
          (t (let ((sig (signature-of-function name))) (and sig (fsig-ret sig)))))))

(defun type-of-error (value)
  "The type of VALUE, which was in an Err, as far as it says so itself."
  (if (stringp value)
      :string
      (let ((type (type-said-by value)))
        (unless (or (mentions-p :_ type) (mentions-p :wide type)) type))))

(defun said-by-error (value type)
  "What VALUE, an error of TYPE, says for itself: its Display, or its Debug if
it has none."
  (or (and (stringp value) value)
      (and type
           (loop for source in '("|error| format!(\"{error}\")" "|error| format!(\"{error:?}\")")
                 for made = (let ((types (list (list :ref nil type))))
                              (kept-for (cons source types)
                                        (lambda ()
                                          (handler-case (compiled-as source types)
                                            (rust-compile-error () nil)))))
                 when made return (funcall (car made) value)))
      (princ-to-string value)))

(defun nothing-in (value called)
  "VALUE is no Ok and no Some. CALLED is a function that gives the name of the
function that gave it and what that was called with, or NIL if it was no call."
  (typecase value
    (err (let* ((error (err-value value))
                (type (and called (destructuring-bind (name . args) (funcall called)
                                    (type-given-by name args)))))
           (error 'returned-error
                  :value error
                  :message (said-by-error error (if (eq (type-head type) :result)
                                                    (third type)
                                                    (type-of-error error))))))
    ((eql :none) (error 'returned-error :value :none :message "there is nothing in it: it is `None`"))
    (t (error 'type-error :datum value :expected-type '(or ok err some (eql :none))))))

(defmacro value (form)
  "What is in the Ok or the Some that FORM gives, a call of a function of
Rust's: (rust:value (parsed \"12\")). If it gives an Err, that is an error of
Lisp's, a RUST:RETURNED-ERROR, which says what the Display of the error in it
says; and so is a None. It is a macro because an error of Rust's need not say
itself what type it is of, `Refusal::Full` being :FULL: the function does."
  (let ((name (and (consp form) (car form)))
        (result (gensym "RESULT")))
    (flet ((contents (form called)
             `(let ((,result ,form))
                (typecase ,result
                  (ok (ok-value ,result))
                  (some (some-value ,result))
                  (t (nothing-in ,result ,called))))))
      (if (and name (symbolp name) (not (macro-function name)) (not (special-operator-p name)))
          (let ((args (loop repeat (length (cdr form)) collect (gensym "ARG"))))
            `(let ,(mapcar #'list args (cdr form))
               ,(contents (cons name args) `(lambda () (list ',name ,@args)))))
          (contents form nil)))))

;;; ------------------------------------------------------------------
;;; What Rust's `for` goes through

(defun table-set-p (table)
  "Is TABLE, a hash table or an ordered collection, a set?"
  (if (hash-table-p table) (hash-set-p table) (sorted-set-p table)))

(defun table-iterator (table)
  "Through the hash table or the ordered collection TABLE, as `for` goes
through one: each key with its value as a tuple, or each element of a set."
  (if (table-set-p table)
      (hash-map-keys table)
      (hash-map-iter table)))

(defun gone-through-as (type)
  "How Rust goes through what is of TYPE, a type of the program's: a function
that gives the iterator, with what that is of. If it is none itself, the
IntoIterator that a reference to it has is taken before its own, since the
value is there afterwards."
  (kept-for (list :gone-through type)
            (lambda ()
              (or (loop for (source given) in `(("|all| Iterator::map(all, |each| each)" ,type)
                                                ("|all| all.into_iter().map(|each| each)" (:ref nil ,type))
                                                ("|all| all.into_iter().map(|each| each)" ,type))
                          thereis (handler-case (compiled-as source (list given))
                                    (rust-compile-error () nil)))
                  (refuse-here (type-string type) "E0277" "`~A` is not an iterator" (type-string type))))))

(defun each-of (value)
  "What Rust's `for` would go through, given VALUE: one of the runtime's
iterators. Second value: the type of what it gives, where VALUE is of a type
of the program's."
  (when (loc-p value) (setf value (loc-value value)))
  (cond ((or (hash-table-p value) (sorted-map-p value)) (table-iterator value))
        ((receiver-p value) (receiver-iter value))
        ((and (typep value 'structure-object) (struct-type-of value))
         (destructuring-bind (function . gives) (gone-through-as (struct-type-of value))
           (values (funcall function value) (second gives))))
        (t (as-iter value))))

(defmacro do-each ((var form &optional result) &body body)
  "Run BODY with VAR as each thing that Rust's `for` would go through, given
what FORM gives: a vector, a map, an iterator, or a struct that a crate wrote
an Iterator or an IntoIterator for. RETURN leaves it, and otherwise it gives
RESULT."
  (let ((next (gensym "NEXT")) (each (gensym "EACH")))
    `(let ((,next (iter-next (each-of ,form))))
       (declare (type function ,next))
       (loop (let ((,each (funcall ,next)))
               (when (eq ,each '%done) (return ,result))
               (let ((,var ,each)) ,@body))))))
