;;;; gen-items.lisp -- compiling macros (println! and friends) and items
;;;; (struct -> defstruct, enum -> deftype, fn -> defun, const -> defparameter)

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Format strings become FORMAT control strings

(defun spec-options (spec &rest keys)
  (loop for (key value) on spec by #'cddr
        when (and value (member key keys)) append (list key value)))

(defun shown-by-a-call-p (form)
  "Is FORM, an argument that FORMAT is given, one that may come to a `fmt` of
the program's, which may fail?"
  (and (consp form)
       (or (member (car form) '(display-string debug-string number-string))
           (and (eq (car form) 'format-text) (shown-by-a-call-p (second form))))))

(defun format-directive (form ty spec &optional shown)
  "How FORMAT should print FORM, a value of the (dereferenced) type TY, under
the format spec SPEC. Returns (values directive argument-form). SHOWN: FORM
is the items of an iterator, and that is what `{:?}` writes around them: see
SHOWN-ITERATOR."
  (let* ((ty (prune ty))
         (kind (getf spec :kind :display))
         (debug (member kind '(:debug :pretty-debug)))
         (layout (spec-options spec :fill :align :width))
         (number-layout (append layout (spec-options spec :plus :zero))))
    (flet ((text (string-form)
             (let ((options (append layout (spec-options spec :precision))))
               (values "~A" (if options `(format-text ,string-form ,@options) string-form))))
           (int (&rest options)
             (values "~A" `(format-int ,form ,@options ,@number-layout)))
           (flt (x &rest options)
             (values "~A" `(format-float ,x ,@options ,@number-layout ,@(spec-options spec :precision)))))
      (cond
        ((and (member kind '(:hex :upper-hex :binary :octal :exp :upper-exp))
              (not (integral-type-p ty)) (not (float-type-p ty)))
         ;; an impl of the program's, or a number behind a trait object
         (let ((asked (spec-options spec :fill :align :width :precision :plus :zero :alternate)))
           (values "~A" `(number-string ,form ',(resolve ty) ,kind
                                        ,@(cond ((null asked) nil)
                                                ((every #'constantp asked) `(',asked))
                                                (t `((list ,@asked))))))))
        ((member kind '(:hex :upper-hex :binary :octal))
         (apply #'int :radix (ecase kind ((:hex :upper-hex) 16) (:binary 2) (:octal 8))
                      :bits (int-bits ty)
                      (append (when (eq kind :upper-hex) '(:upper t))
                              (when (getf spec :alternate) '(:alternate t)))))
        ((member kind '(:exp :upper-exp)) ; of a float, or of an integer
         (apply #'flt form :exp t (when (eq kind :upper-exp) '(:upper t))))
        ((and (integral-type-p ty) (getf spec :radix)) ; {:x?}
         (int :radix 16 :upper (getf spec :upper) :alternate (getf spec :alternate)
              :bits (int-bits ty)))
        ((integral-type-p ty)
         (if number-layout (int) (values "~D" form)))
        ((float-type-p ty)
         (cond ((or number-layout (getf spec :precision))
                (apply #'flt form (when debug '(:debug t))))
               (debug (values "~A" `(debug-float ,form)))
               (t (values "~A" `(display-float ,form)))))
        (debug
         ;; a width or a precision is for the numbers in the value, which may be
         ;; deep inside it: the runtime sees to each (see *DEBUG-SPEC*)
         (let ((asked (spec-options spec :fill :align :width :precision :plus :zero
                                    :radix :upper))
               (pretty (eq kind :pretty-debug)))
           (values "~A" `(debug-string ,form ',(if shown
                                                   (list :shown (rest shown)
                                                         (resolve (list :vec (second ty))))
                                                   (resolve ty))
                                       ,@(cond ((null asked) (and pretty '(t)))
                                               ((every #'constantp asked) `(,pretty ',asked))
                                               ;; (a width that an argument gives)
                                               (t `(,pretty (list ,@asked))))))))
        ;; (a precision cuts `true` and a char short, as it does a string)
        ((eq ty :bool)
         (if (or layout (getf spec :precision))
             (text `(if ,form "true" "false"))
             (values "~:[false~;true~]" form)))
        ((eq ty :char)
         (if (or layout (getf spec :precision)) (text `(string ,form)) (values "~A" form)))
        ((member ty '(:str :string)) (text form))
        ((text-iter-type-p ty) (text `(iter-shown ,form)))
        ((user-display-p ty)
         ;; an `impl Display` of yours is handed the spec, and makes of it what
         ;; it will: write! ignores {:>8}, Formatter::pad honours it
         (let ((asked (spec-options spec :fill :align :width :precision :plus :zero :alternate)))
           (values "~A" `(display-string ,form ',(resolve ty)
                                         ,@(cond ((null asked) nil)
                                                 ((every #'constantp asked) `(',asked))
                                                 ;; (a width that an argument gives)
                                                 (t `((list ,@asked))))))))
        (t (text `(display-string ,form ',(resolve ty))))))))

(defun format-argument (expr)
  "(expr form type) for EXPR, an argument of a formatting macro: the form
for what is printed, and its type."
  (when (info expr :shown-place)
    (return-from format-argument
      (list expr (pointer-shown-form (gen expr) (ty-of expr) expr) :string)))
  ;; (a LazyLock is shown as one, whether or not it has made anything yet)
  (multiple-value-bind (form ty) (deref-all (gen expr) (ty-of expr) nil nil nil t)
    ;; (a Wrapping shows as the number in it, and as braces have that)
    (loop while (wrapper-inner ty)
          do (setf form (list (field-accessor (first (adt-fields (adt-of ty)))) form)
                   ty (wrapper-inner ty)))
    ;; (an iterator that `{:?}` prints is printed by its items, which are taken
    ;; from it here, once: see SHOWN-ITERATOR)
    (list expr (if (info expr :shown-iterator) `(iter-collect ,form) form) ty)))

(defun piece-as-text (piece)
  "PIECE of a format string, or the text of it if it is a `{}` whose argument
is written out, `7` or `\"oak\"`: rustc makes such a one a part of the string,
which shows in what a panic carries (see PANIC-WITH-TEXT)."
  (or (and (consp piece)
           (equal (third piece) '(:kind :display))
           (let ((expr (second piece)))
             (loop while (and (eq (car expr) :ref) (null (second expr)))
                   do (setf expr (third expr)))
             (case (car expr)
               (:lit-int (format nil "~D" (second expr)))
               (:lit-str (second expr)))))
      piece))

(defun gen-format (node)
  "For a formatting macro. Returns (values control-string argument-forms
bindings literal-text), where LITERAL-TEXT is non-NIL when nothing is
interpolated. The arguments are evaluated in the order they are written,
each of them once, whatever order the string uses them in and however often,
and all of them before any is made into text, which shows what a later one
did to it: where the argument forms alone would not do that, BINDINGS does."
  (let* ((pieces (mapcar #'piece-as-text (info node :format)))
         (control (make-string-output-stream))
         (args '()) (temps '())
         ;; (expr form type) for each argument, as they are written
         (written (mapcar #'format-argument (info node :format-args)))
         ;; those that have something to evaluate
         (effects (remove-if #'simple-form-p written :key #'second)))
    (labels ((counts (piece)
               ;; the arguments that are the width and the precision of PIECE
               (loop for key in '(:width :precision)
                     for count = (getf (third piece) key)
                     when (consp count) collect (second count)))
             (mentions (expr)
               ;; how often EXPR is printed, or is the width or precision of something
               (loop for piece in pieces
                     when (consp piece)
                       sum (+ (if (eq (second piece) expr) 1 0) (count expr (counts piece)))))
             (in-turn-p ()
               ;; are those arguments printed once each, in the order they are written?
               (and (equal (mapcar #'first effects)
                           (loop for piece in pieces
                                 when (and (consp piece) (assoc (second piece) effects))
                                   collect (second piece)))
                    (loop for piece in pieces
                          never (and (consp piece)
                                     (loop for expr in (counts piece)
                                             thereis (assoc expr effects))))))
             (settled-p (ty)
               ;; is the text of a value of the type TY settled once the value is
               ;; worked out? That of a number or of a string is. Anything else
               ;; may hold a Cell, or have an `impl Display` that looks at one.
               (let ((ty (prune ty)))
                 (or (integral-type-p ty) (float-type-p ty)
                     (member ty '(:bool :char :str :string)))))
             (overtaken-p ()
               ;; would an argument be made into text, and one after it then be
               ;; evaluated, which might change what the text should have been?
               (loop with unsettled = nil
                     for piece in pieces
                     when (consp piece)
                       do (when (and unsettled
                                     (loop for expr in (cons (second piece) (counts piece))
                                             thereis (assoc expr effects)))
                            (return t))
                          (unless (and (settled-p (third (or (assoc (second piece) written)
                                                             (format-argument (second piece)))))
                                       (not (changed-before-p (second piece))))
                            (setf unsettled t))))
             (changed-before-p (expr)
               ;; may EXPR be a variable that the string names, `{n}`, which an
               ;; argument changes first? Those that are written come before it.
               (let ((var (and (not (assoc expr written)) (info expr :var))))
                 (and var (var-mut var) t))))
      (let ((bind-all (and effects
                           (or (overtaken-p)
                               (and (rest effects) (not (in-turn-p)))))))
        (labels ((value (expr)
                   (destructuring-bind (form ty)
                       (rest (or (assoc expr written)
                                 (format-argument expr))) ; {name}: a variable the string names
                     (if (and (not (simple-form-p form))
                              ;; an argument mentioned twice is still evaluated once
                              (or bind-all (> (mentions expr) 1)))
                         (let ((entry (or (assoc expr temps)
                                          (first (push (list expr (gensym "ARG") form) temps)))))
                           (values (second entry) ty))
                         (values form ty))))
                 (counted (spec)
                   ;; SPEC, with the form for a width or precision that an argument gives
                   (let ((spec (copy-list spec)))
                     (dolist (key '(:width :precision) spec)
                       (when (consp (getf spec key))
                         (setf (getf spec key) (value (second (getf spec key)))))))))
          (dolist (piece pieces)
            (if (stringp piece)
                (loop for c across piece
                      do (when (char= c #\~) (write-char #\~ control))
                         (write-char c control))
                (destructuring-bind (expr spec) (cdr piece)
                  (multiple-value-bind (form ty) (value expr)
                    (multiple-value-bind (directive argument)
                        (format-directive form ty (counted spec) (info expr :shown-iterator))
                      (write-string directive control)
                      (push argument args))))))
          (values (get-output-stream-string control)
                  (nreverse args)
                  (append (loop for (expr) in written   ; in the order they are written
                                for temp = (assoc expr temps)
                                when temp collect (rest temp))
                          ;; and after them what the string names itself, `{LIMIT}`, as it
                          ;; first comes to each
                          (loop for temp in (reverse temps)
                                unless (assoc (first temp) written) collect (rest temp)))
                  (and (every #'stringp pieces) (apply #'concatenate 'string pieces))))))))

(defun with-bindings (bindings form)
  (if bindings `(let* ,bindings ,form) form))

(defun gen-print (node stream newline)
  (if (null (third node))
      (if newline `(terpri ,@(unless (eq stream t) (list stream))) nil)
      (multiple-value-bind (control args bindings) (gen-format node)
        (with-bindings bindings
          `(format ,stream ,(if newline (concatenate 'string control "~%") control) ,@args)))))

(defun gen-message (node &optional prefix)
  "A form computing the message of a panicking macro."
  (if (null (third node))
      prefix
      (multiple-value-bind (control args bindings literal) (gen-format node)
        (cond (literal (if prefix (format nil "~A: ~A" prefix literal) literal))
              (t (with-bindings bindings
                   `(format nil ,(if prefix (format nil "~A: ~A" prefix control) control) ,@args)))))))

;;; ------------------------------------------------------------------
;;; Macros

(defun location-string (node)
  ;; (what a macro wrote is, to the program that runs, where the macro was called)
  (let ((loc (or (gethash node *call-sites*) (node-loc node))))
    (format nil "~@[~A:~]~:[?~;~:*~{~D:~D~}~]" *source-name*
            (and loc (list (+ (car loc) *line-offset*) (cdr loc))))))

(defun read-lisp (node string)
  "The Lisp form in STRING, read in the crate's package."
  (let ((*package* (crate-package *crate*)))
    (handler-case
        (let ((forms (with-input-from-string (in string)
                       (loop for form = (read in nil in)
                             until (eq form in)
                             collect form))))
          (note-names-of-the-compiler forms)
          (if (cdr forms) `(progn ,@forms) (first forms)))
      (error (e) (rust-error node "cannot read the Lisp code in lisp!(...): ~A" e)))))

(defun writer-in-place-form (expr)
  "The form of EXPR, an enum of the program's that `write!` writes to, or what
it is lent by: see PLACED-FORM."
  (let ((ty (prune (ty-of expr))))
    (if (ref-type-p ty)
        (placed-form (gen expr) ty)
        (placed-form (gen-locative expr) (list :ref t ty)))))

(defun library-write-form (node name args)
  "The form for NODE, `NAME!(ARGS)`, a `write!` or a `writeln!` into something of
the library's."
  (let ((target (cond ((enum-in-boxes-p (behind-references (ty-of (first args))))
                       (writer-in-place-form (first args)))
                      ((not (eq (info node :io) :room)) (operand (first args)))
                      ((byte-room-ref-p (ty-of (first args))) (gen-locative (first args)))
                      (t (values (behind-form (gen (first args)) (ty-of (first args)))))))
        (newline (string= name "writeln"))
        (write (if (info node :io) 'io-write-fmt 'fmt-write)))
    (if (null (rest args))
        `(,write ,target ,(if newline "~%" ""))
        (multiple-value-bind (control arg-forms bindings) (gen-format node)
          ;; (what is written to is worked out before the arguments are)
          (let* ((first (and bindings (not (simple-form-p target)) (gensym "TO")))
                 (form `(,write ,(or first target)
                                ,(if newline (concatenate 'string control "~%") control)
                                ,@arg-forms)))
            (with-bindings (if first (cons (list first target) bindings) bindings)
              (if (and (eq write 'fmt-write) (cl:some #'shown-by-a-call-p arg-forms))
                  `(fmt-tried ,form)
                  form)))))))

(defgen (:macro name args &optional texts)
  (string-case name
    ("println" (gen-print node t t))
    ("print" (gen-print node t nil))
    ("eprintln" (gen-print node '*error-output* t))
    ("eprint" (gen-print node '*error-output* nil))
    ("format"
     (multiple-value-bind (control arg-forms bindings literal) (gen-format node)
       (if literal
           `(to-string ,literal)
           (with-bindings bindings `(fmt ,control ,@arg-forms)))))
    (("write" "writeln")
     (if (info node :expansion)         ; by a `write_fmt` that is the program's
         (gen-forward (info node :expansion))
         (library-write-form node name args)))
    ("format_args"
     (multiple-value-bind (control arg-forms bindings literal) (gen-format node)
       (or literal (with-bindings bindings `(fmt ,control ,@arg-forms)))))
    ("panic" `(panic ,(if args (gen-message node) "explicit panic")))
    ("unreachable"
     `(panic ,(gen-message node "internal error: entered unreachable code")))
    ("todo" `(panic ,(gen-message node "not yet implemented")))
    ("unimplemented" `(panic ,(gen-message node "not implemented")))
    (("assert" "debug_assert")
     `(unless ,(gen (first args))
        ,(let ((message (if (info node :message)
                            (gen (info node :message))
                            (format nil "assertion failed: ~A" (or (first texts) "(condition)")))))
           ;; (one that was not put together is carried as it stands in the program)
           (when (and (consp message) (eq (first message) 'to-string) (stringp (second message)))
             (setf message (second message)))
           `(assert-failed ,message ,@(when (stringp message) '(:text))))))
    (("assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne")
     (let* ((equal-p (member name '("assert_eq" "debug_assert_eq") :test #'string=))
            (left (gensym "LEFT")) (right (gensym "RIGHT"))
            ;; (an impl for a reference takes the two as they are)
            (left-is (ty-of (first args))) (right-is (ty-of (second args)))
            (own (reference-function left-is :eq right-is)))
       (multiple-value-bind (left-form left-type)
           (deref-all (gen (first args)) left-is nil nil nil nil (and own left-is))
         (multiple-value-bind (right-form right-type)
             (deref-all (gen (second args)) right-is nil nil nil nil (and own right-is))
           (let ((same (if own
                           (progn (setf *calls-functions* t) `(,own ,left ,right))
                           (compare-values :eq left right left-type right-type))))
             `(let ((,left ,left-form) (,right ,right-form))
                (,(if equal-p 'unless 'when) ,same
                 (assert-eq-failed ,(if equal-p "==" "!=")
                                   (debug-string ,left ',(resolve left-type))
                                   (debug-string ,right ',(resolve right-type))
                                   ,@(when (info node :message)
                                       (list (gen (info node :message))))))))))))
    ("vec" (if args
               (operands-form (mapcar #'value-operand args) (lambda (forms) `(vec ,@forms)))
               '(make-vec)))
    ("dbg"
     (cond ((null args)                 ; where it is, and no more
            `(progn (format *error-output* "[~A]~%" ,(location-string node)) nil))
           ((info node :expansion) (gen-forward (info node :expansion)))
           (t (let ((value (gensym "VALUE")) (arg (first args)))
                `(let ((,value ,(gen-value arg)))
                   (format *error-output* "[~A] ~A = ~A~%"
                           ,(location-string node) ,(or (first texts) "value")
                           (debug-string ,value ',(resolve (ty-of arg)) t))
                   ,value)))))
    ("lisp"
     (setf *uses-lisp* t)
     (from-lisp (read-lisp node (second (first args))) (ty-of node)))
    (t (gen-forward (info node :expansion)))))

;;; ------------------------------------------------------------------
;;; Structs and enums

(defun record-form (type-sym ctor fields predicate &optional (parent 'rust-object))
  `(defstruct (,type-sym (:include ,parent) (:conc-name nil)
                         (:constructor ,ctor ,(mapcar #'field-accessor fields))
                         (:predicate ,predicate) (:copier nil))
     ,@(loop for f in fields
             ;; (what is moved out of a field leaves %MOVED there: see drops.lisp)
             collect `(,(field-accessor f) (missing-field)
                       :type ,(if (needs-drop-p (field-type f)) t (cl-type (field-type f)))))))

(defun number-struct-forms (adt)
  "What defines ADT, a struct that is the number in it (NUMBER-FIELD): no
class, and what makes one and what gets at its fields, which are there for
whoever calls them. A PhantomData beside the number is in no place."
  (let* ((kept (number-field adt))
         (type (cl-type (field-type kept)))
         (made (loop for field in (adt-fields adt)
                     collect (local-symbol-called (symbol-name (field-accessor field)))))
         (number (nth (position kept (adt-fields adt)) made))
         (it (make-symbol "IT")))
    (flet ((others (names) `(declare (ignore ,@(remove number names)))))
      `((declaim (inline ,(adt-ctor adt) ,@(mapcar #'field-accessor (adt-fields adt))))
        (defun ,(adt-ctor adt) ,made
          (declare (type ,type ,number))
          ,@(when (rest made) (list (others made)))
          ,number)
        ,@(loop for field in (adt-fields adt)
                collect (if (eq field kept)
                            `(defun ,(field-accessor field) (,it) (declare (type ,type ,it)) ,it)
                            `(defun ,(field-accessor field) (,it)
                               (declare (ignore ,it))
                               (,(adt-ctor (adt-of (field-type field)))))))
        (define-same-place ,(field-accessor kept))))))

(defun constructor-form (style fields ctor rust-name where)
  "MAKE-POINT, the constructor meant for people calling from Lisp: see
CONSTRUCTOR-NAME, which RUST-NAME and WHERE are for. Named fields become
keyword arguments, each by the keyword that FIELD-KEYWORD gives it and into
a variable of that name; tuple fields are positional."
  (let* ((name (constructor-name ctor rust-name where))
         (keys (and (eq style :named)
                    (loop for f in fields
                          collect (field-keyword ctor rust-name (field-name f) where))))
         (vars (if (eq style :named)
                   (loop for key in keys collect (local-symbol-called (symbol-name key)))
                   (loop for i from 0 below (length fields)
                         collect (make-symbol (format nil "FIELD~D" i))))))
    `(defun ,name ,(if keys
                       `(&key ,@(loop for key in keys
                                      for var in vars
                                      collect `((,key ,var))))
                       vars)
       (,ctor ,@vars))))

(defun simplify-key-parameters (form)
  "(&key ((:x x))) reads better as (&key x)."
  (when form
    (destructuring-bind (head name lambda-list &rest body) form
      `(,head ,name
           ,(mapcar (lambda (p)
                      (if (and (consp p) (consp (car p))
                               (string= (symbol-name (first (car p))) (symbol-name (second (car p))))
                               (symbol-package (second (car p))))
                          (second (car p))
                          p))
                    lambda-list)
         ,@body))))

(defun record-of-all-variants (adt records)
  "The name of a struct that each of RECORDS includes, the structs of the
variants of the enum ADT, where there are very many of them; else NIL."
  ;; The type of the enum is then that struct, and not a union of as many as
  ;; there are variants. SBCL compares each part of a union with every other,
  ;; and does so for each thing of the type: a `match` of 160 variants took it
  ;; more than a second, and five where there are keywords among them.
  (and (> (length records) *many-variants*)
       (notany (lambda (record) (get record 'runtime-record)) records)
       (lisp-symbol (format nil "~A-VARIANT" (symbol-name (adt-sym adt)))
                    :type (cons "what the variants are of" (adt-name adt)) (adt-item adt)
                    :package (symbol-package (adt-sym adt)) :spare t)))

(defun enum-type-form (adt keywords records)
  "The DEFTYPE of the enum ADT: one of KEYWORDS, or a struct of RECORDS."
  (let ((parts (append (and keywords `((member ,@keywords))) records)))
    `(deftype ,(adt-sym adt) ()
       ',(if (rest parts) `(or ,@parts) (or (first parts) '(member))))))

(defun gen-adt (adt)
  "The forms defining the struct or enum ADT."
  (progn
    (ecase (adt-kind adt)
      (:struct
       (append
        (if (number-field adt)
            (number-struct-forms adt)
            (append
             (loop for field in (adt-fields adt)
                   when (get (field-accessor field) 'same-place)
                     collect `(undefine-same-place ,(field-accessor field)))
             (remove nil
                (list (record-form (adt-sym adt) (adt-ctor adt) (adt-fields adt)
                                   (predicate-name (adt-sym adt) (adt-name adt) (adt-item adt)))
                      (and (drops-in-use-p) (drop-plan-form (adt-sym adt) (adt-fields adt)))
                      ;; (a struct that a derive wrote a `clone` for is cloned by that)
                      (and (not (getf (adt-functions adt) :clone))
                           (clone-plan-form (adt-sym adt) (adt-fields adt)))))))
        (list (simplify-key-parameters
               (constructor-form (adt-style adt) (adt-fields adt) (adt-ctor adt)
                                 (adt-name adt) (adt-item adt))))
        (derived-forms adt)))
      (:enum
       (let* ((keywords (remove nil (mapcar #'variant-keyword (adt-variants adt))))
              (records (remove nil (mapcar #'variant-sym (adt-variants adt))))
              (made (remove-if-not (lambda (v)
                                     (and (variant-sym v)
                                          (not (get (variant-sym v) 'runtime-record))))
                                   (adt-variants adt)))
              (parent (record-of-all-variants adt records)))
         ;; The type comes after the structs that it is made of. One that holds
         ;; the enum itself, as `Neg(Box<Expr>)` does, would have SBCL work with
         ;; a union of structs that are not there yet, and the time that takes
         ;; doubles with each of them: 14 variants took a quarter of a minute.
         ;; A type that is not there yet, and no more is known of it, costs
         ;; nothing.
         (append
          (when parent
            (list `(defstruct (,parent (:include rust-object) (:constructor nil)
                                       (:predicate nil) (:copier nil)))))
          (loop for v in made
                collect (record-form (variant-sym v) (variant-ctor v) (variant-fields v) nil
                                     (or parent 'rust-object)))
          (list (enum-type-form adt keywords (if parent (list parent) records)))
          (loop for v in made
                append (remove nil
                                 (list (and (drops-in-use-p)
                                            (drop-plan-form (variant-sym v) (variant-fields v)))
                                       (and (not (getf (adt-functions adt) :clone))
                                            (clone-plan-form (variant-sym v) (variant-fields v)))
                                       (simplify-key-parameters
                                        (constructor-form (variant-style v) (variant-fields v)
                                                          (variant-ctor v)
                                                          (variant-path adt v) (adt-item adt))))))
          (derived-forms adt)))))))

(defun adt-registration (adt)
  "A form that re-creates the compiler's knowledge of ADT when a compiled
file is loaded into a fresh image."
  `(register-adt ',(adt-shape adt)))

;;; ------------------------------------------------------------------
;;; Functions

(defun type-declarations (vars types)
  "(declare (type ...)) clauses, one per distinct type, like a person would write."
  (let ((groups '()))
    (loop for var in vars
          for ty in types
          do (let ((cl-type (cl-type ty)))
               (unless (eq cl-type t)
                 (let ((group (assoc cl-type groups :test #'equal)))
                   (if group
                       (nconc group (list var))
                       (setf groups (nconc groups (list (list cl-type var)))))))))
    (when groups
      `((declare ,@(mapcar (lambda (g) `(type ,@g)) groups))))))

(defun return-cl-type (ty)
  (let ((ty (prune ty)))
    (if (member ty '(:unit :never)) t (cl-type ty))))

(defun mentions-symbol-p (symbol tree)
  "Does SYMBOL occur anywhere in the Lisp code TREE?"
  (loop
    (cond ((eq tree symbol) (return t))
          ((atom tree) (return nil))
          ((mentions-symbol-p symbol (car tree)) (return t))
          (t (setf tree (cdr tree))))))

(defun gen-fn (item sig)
  "=> the forms defining the function ITEM."
  (with-codegen-state
    (let ((plist (cdr item))
          (name (fsig-sym sig))
          (*told-from* (fsig-tracks sig))
          (vars '()) (wrappers '()) (ignored '()))
      (setf *fn-block* name)            ; DEFUN's own block serves `return`
      (when (fsig-self-kind sig)
        (push (var-sym (info item :self-var)) vars))
      (loop for (pat nil) in (getf plist :params)
            do (multiple-value-bind (var wrap ignore) (gen-parameter pat)
                 (push var vars)
                 (push wrap wrappers)
                 (when ignore (push var ignored))))
      (setf vars (nreverse vars))
      (let ((forms (or (call-with-temps (lambda () (block-forms (getf plist :body)))) (list nil))))
        (dolist (wrap wrappers) (setf forms (funcall wrap forms)))
        (when (fsig-self-kind sig)
          (setf forms (own-self-forms sig (first vars) forms)))
        (setf forms (in-frame forms))
        ;; Rust has nothing to say about a method that never looks at `self`
        (when (and (fsig-self-kind sig) (not (mentions-symbol-p (first vars) forms)))
          (push (first vars) ignored))
        (list `(declaim (ftype (function ,(mapcar #'cl-type (fsig-all-params sig))
                                         ,(return-cl-type (fsig-ret sig)))
                               ,name))
              `(defun ,name ,vars
                 ,(fsig-string sig)
                 ,@(type-declarations vars (fsig-all-params sig))
                 ,@(when ignored `((declare (ignore ,@ignored))))
                 ,@(float-safe forms)))))))

;;; ------------------------------------------------------------------
;;; Constants and statics

(defun gen-global (gvar)
  "=> (values form referenced-globals calls-functions-p)"
  (with-codegen-state
    (let ((value (gen-value (gvar-value gvar))))
      (when (gvar-local gvar)
        ;; the key, which makes a value for each thread that asks: see rt-threads.lisp
        (let ((inner (third (gvar-type gvar))))
          (setf value `(make-local-key (lambda () ,value)
                                       ,(and (owns-something-p inner) t)
                                       ,@(and (needs-drop-p inner)
                                              (list `',(drop-descriptor inner)))))))
      (values `(defparameter ,(gvar-sym gvar) ,(progn-form (float-safe (in-frame (list value))))
                 ,(format nil "~A ~A: ~A" (if (eq (gvar-kind gvar) :const) "const" "static")
                          (written-name (gvar-name gvar)) (type-string (gvar-type gvar))))
              *referenced-globals*
              *calls-functions*))))

(defun row-length (type)
  "How many things an array or a tuple of the TYPE holds; NIL of any other type."
  (case (type-head type)
    (:array (let ((length (prune (third type)))) (and (integerp length) length)))
    (:tuple (length (rest type)))))

(defun order-globals (entries)
  "ENTRIES is a list of (gvar form references). Returns the forms, each after
the globals its initializer reads.

Statics may point at themselves, and at each other: `static OPEN: State =
State { next: &SHUT }`, and SHUT's at OPEN. A reference to a struct is the
struct, and one to an array or a tuple is that, so each of those is there
before any of them is filled."
  (let ((done '()) (result '()) (first '()))
    (labels ((its (entry)
               (loop for g in (third entry)
                     for dependency = (assoc g entries)
                     when dependency collect dependency))
             (leads-to-itself-p (entry)
               (let ((seen '()) (open (its entry)))
                 (loop while open
                       do (let ((next (pop open)))
                            (when (eq next entry) (return t))
                            (unless (or (member next seen) (member next first))
                              (push next seen)
                              (setf open (append (its next) open)))))))
             (visit (entry)
               (unless (member entry done)
                 (push entry done)
                 (mapc #'visit (its entry))
                 (destructuring-bind (operator name value &rest more) (second entry)
                   (push (if (member entry first)
                             `(assign-into ,name ,value)
                             (list* operator name value more))
                         result)))))
      (dolist (entry entries)
        (when (and (eq (gvar-kind (first entry)) :static)
                   (or (struct-type-p (gvar-type (first entry)))
                       (row-length (gvar-type (first entry))))
                   (leads-to-itself-p entry))
          (push entry first)))
      (dolist (entry entries)
        (when (and (not (member entry first)) (leads-to-itself-p entry))
          (rust-error (gvar-value (first entry))
                      "the value of `~A` leads back to itself, which only that of a `static` ~
                       that is a struct, an array or a tuple may"
                      (shown-name (gvar-name (first entry))))))
      (mapc #'visit entries))
    (append (loop for (nil (operator name nil . more)) in (reverse first)
                  for (gvar) in (reverse first)
                  for length = (row-length (gvar-type gvar))
                  collect `(,operator ,name (unfilled ',(cl-type (gvar-type gvar))
                                                      ,@(and length (list length)))
                                      ,@more))
            (nreverse result))))
