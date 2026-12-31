;;;; repl.lisp -- the rust> prompt

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; An output stream that knows whether it is at the start of a line, so
;;; that the prompt never lands in the middle of the program's own output.

(defclass tracking-stream (sb-gray:fundamental-character-output-stream)
  ((target :initarg :target :reader tracking-target)
   (column :initform 0 :accessor tracking-column)))

(defmethod sb-gray:stream-write-char ((stream tracking-stream) char)
  (if (char= char #\Newline)
      (setf (tracking-column stream) 0)
      (incf (tracking-column stream)))
  (write-char char (tracking-target stream)))

(defmethod sb-gray:stream-write-string ((stream tracking-stream) string &optional (start 0) end)
  (let* ((end (or end (length string)))
         (newline (position #\Newline string :start start :end end :from-end t)))
    (if newline
        (setf (tracking-column stream) (- end newline 1))
        (incf (tracking-column stream) (- end start)))
    (write-string string (tracking-target stream) :start start :end end))
  string)

(defmethod sb-gray:stream-line-column ((stream tracking-stream))
  (tracking-column stream))

(defmethod sb-gray:stream-finish-output ((stream tracking-stream))
  (finish-output (tracking-target stream)))

(defmethod sb-gray:stream-force-output ((stream tracking-stream))
  (force-output (tracking-target stream)))

;;; ------------------------------------------------------------------
;;; Looking things up by their Rust names

(defun split-path (name)
  (loop with start = 0
        for pos = (search "::" name :start2 start)
        collect (subseq name start pos)
        while pos
        do (setf start (+ pos 2))))

(defun instance-sigs (entries)
  "The functions made so far from ENTRIES, each a generic function's
template (or the plain FSIG of `impl Pair<i32>`): a list of FSIGs."
  (sort (loop for entry in entries
              append (etypecase entry
                       (fsig (list entry))
                       (gfn (loop for made being the hash-values of (gfn-instances entry)
                                  collect (car made)))))
        #'string< :key #'fsig-name))

(defun only-instance (entries)
  "The Lisp function made from a generic one, if just one has been."
  (let ((sigs (instance-sigs entries)))
    (and sigs (null (cdr sigs)) (fsig-sym (first sigs)))))

(defun squeeze (text)
  "TEXT, a type or a path as someone wrote it, without what does not matter
when comparing it with another: spaces, and the modules that names are in
\(`fmt::Display` is `Display`)."
  (let ((out (make-string-output-stream))
        (word (make-string-output-stream))
        (i 0))
    (flet ((flush () (write-string (get-output-stream-string word) out)))
      (loop while (< i (length text))
            do (let ((c (char text i)))
                 (cond ((or (alphanumericp c) (char= c #\_))
                        (write-char c word)
                        (incf i))
                       ((and (char= c #\:) (< (1+ i) (length text)) (char= (char text (1+ i)) #\:)
                             (plusp (length (get-output-stream-string word))))
                        ;; a module's name went by: forget it
                        (incf i 2))
                       ((char= c #\Space) (flush) (incf i))
                       (t (flush) (write-char c out) (incf i)))))
      (flush))
    (get-output-stream-string out)))

(defun bare-type-name (text)
  "`Tin` for `Tin<i32>`: the name of a type without its arguments."
  (subseq text 0 (position #\< text)))

(defun impl-method-entries (name crate)
  "What the impls of traits have under the path NAME, where that is more than
one function. A list of FSIGs and GFNs (see INSTANCE-SIGS), and true as a
second value if NAME is such a path at all:

  <Tin<T> as Labelled>::label   the method of `impl<T> Labelled for Tin<T>`,
                                written as the impl writes it: a function for
                                each type the impl has been used for
  Tin::label, Vec::label        the method of every impl for a `Tin<..>`
  Sink::accept                  a trait's method that is not one Lisp generic
                                function: every impl's
  <Lines as Sink>::accept       a method with type parameters of its own"
  (let* ((at (search "::" name :from-end t))
         (owner (and at (subseq name 0 at)))
         (method (and at (subseq name (+ at 2))))
         (*crate* crate)
         (found '())
         (known nil))
    (flet ((names-p (impl)
             (let ((self (type-string (timpl-self-type impl))))
               (or (string= owner self)
                   (string= owner (bare-type-name self))
                   (string= (squeeze owner)
                            (squeeze (format nil "<~A as ~A>" self (impl-trait-string impl))))))))
      (when owner
        (dolist (trait (sort (all-traits) #'string< :key #'trait-name))
          (let ((tm (gethash method (trait-methods trait))))
            (when tm
              (dolist (written (trait-impls trait))
                (when (impl-in-crate-p written crate)
                  (let ((whole (or (and (string= owner (trait-name trait)) (null (tmethod-sym tm)))
                                   (names-p written))))
                    (dolist (impl (if (timpl-params written) (impl-instances written) (list written)))
                      (when (or whole (names-p impl))
                        (let ((entry (gethash method (timpl-methods impl))))
                          (when (or (gfn-p entry) (and entry (fsig-sym entry)))
                            (setf known t)
                            (push entry found)))))
                    (when (and whole (timpl-params written))
                      (setf known t))))))))))
    (values (nreverse found) known)))

(defun typed-module (typed)
  "TYPED, a path as someone typed it at the prompt, without the modules that
it starts with. => the rest of it, and the MODULE that they name: the crate
itself, for a path that starts with none. Anyone may look into any module
from here, whatever is `pub`."
  (let* ((*crate* (crate-for *crate-package*))
         (module (root-module))
         (parts (split-path typed)))
    (when (and (cdr parts) (string= (first parts) "crate")) (pop parts))
    (loop while (cdr parts)
          do (let ((binding (gethash (cons :type (first parts)) (module-items module))))
               (unless (and binding (eq (binding-kind binding) :module)) (return))
               (setf module (binding-key binding))
               (pop parts)))
    (values (format nil "~{~A~^::~}" parts) module)))

(defmacro with-typed-path ((name typed) &body body)
  "Run BODY where TYPED, a path typed at the prompt, says: in the module that
it starts with, with NAME bound to the rest of it. What a name means there is
what it means to code written there: see OWN-TYPE and its like."
  (let ((module (gensym "MODULE")))
    `(multiple-value-bind (,name ,module) (typed-module ,typed)
       (let ((*crate* (crate-for *crate-package*))
             (*module* ,module)
             (*block-uses* '()))
         ,@body))))

(defun generic-item-sigs (typed)
  "If TYPED names something generic, the functions made from it so far, a list
of FSIGs, and true as a second value. Generic here is a function or method
with type parameters, or a method of an `impl<T>`: whatever is a Lisp function
for each set of types it is used with."
  (with-typed-path (name typed)
    (let* ((parts (split-path name))
           (found (if (cdr parts)
                      (let ((adt (own-type (first parts))))
                        (and adt (null (cddr parts)) (gethash (second parts) (adt-methods adt))))
                      (own-fn name))))
      (if (or (gfn-p found) (consp found))
          (values (instance-sigs (if (listp found) found (list found))) t)
          (multiple-value-bind (entries known) (impl-method-entries name *crate*)
            (values (instance-sigs entries) known))))))

(defun generic-struct (typed)
  "The generic struct or enum that TYPED names, if it names one."
  (with-typed-path (name typed)
    (let ((adt (and (null (cdr (split-path name))) (own-type name))))
      (and adt (adt-params adt) adt))))

(defun generic-struct-code (name)
  "The Lisp that the structs or enums made from the generic definition NAME
are: a list of forms."
  (let ((adt (generic-struct name)))
    (and adt (loop for made in (adt-instances adt)
                   append (get (adt-sym made) 'lisp-code)))))

(defun generic-item-message (name)
  "What to say when NAME was asked for as a Lisp function or struct, and is
something generic that nothing has been made from. NIL if it is not that."
  (let ((adt (generic-struct name)))
    (multiple-value-bind (sigs generic) (generic-item-sigs name)
      (cond ((and adt (null (adt-instances adt)))
             (format nil "`~A` is generic, and nothing has used it yet: there is a Lisp ~
                          ~:[type~;struct~] for each set of types it is used with."
                     name (eq (adt-kind adt) :struct)))
            ((and generic (null sigs))
             (format nil "`~A` is generic, and nothing has used it yet: there is a Lisp function ~
                          for each set of types it is used with." name))))))

(defun lookup-item (typed &key make)
  "The Lisp symbol behind the Rust name TYPED: \"add\", \"Point\", \"Point::new\",
\"MAX\", \"Shape::area\", \"<Circle as Shape>::area\" or \"tally::<i32>\", and
any of those after the modules it is in: \"ferry::hold::stow\". A Lisp name
will do as well. For one method of a generic function, the second value is
its class. `tally::<char>` may name a function that is not there yet, nothing
having used `tally` with a `char`: that is NIL, unless MAKE is true, when
naming it is taken as using it."
  (with-typed-path (name typed)
    (let ((parts (split-path name)))
      (flet ((path-item ()
               ;; ask the compiler: it knows about traits and their impls
               (multiple-value-bind (sym class unmade) (resolve-path name)
                 (when (and sym unmade)
                   (setf sym nil)
                   (when make
                     ;; (as it was typed: it is compiled as what the prompt was given)
                     (multiple-value-bind (value compilation) (process typed :repl t)
                       (declare (ignore value))
                       (let ((*package* *crate-package*))
                         (format t "~{; ~A~%~}" (c-summaries compilation))))
                     (multiple-value-setq (sym class) (resolve-path name))))
                 (values sym class)))
             (lisp-name ()
               (let ((sym (find-symbol (string-upcase name) (here-package))))
                 (and sym (or (fboundp sym) (get sym 'lisp-code)) sym))))
        (cond ((find #\< name)
               (or (lisp-name)          ; tally<i32>
                   (path-item)))
              ((cdr parts)
               (let* ((adt (own-type (first parts)))
                      (trait (own-trait (first parts)))
                      (sig (and adt (gethash (second parts) (adt-methods adt))))
                      (const (first (and adt (gethash (second parts) (adt-consts adt)))))
                      (tm (and trait (gethash (second parts) (trait-methods trait)))))
                 (cond ((fsig-p sig) (fsig-sym sig))
                       (sig (only-instance (if (listp sig) sig (list sig))))
                       (const (let ((made (first (constants-of const)))) (and made (gvar-sym made))))
                       ((and tm (tmethod-sym tm)))
                       (t (path-item)))))
              (t
               (let ((sig (own-fn name))
                     (adt (own-type name))
                     (trait (own-trait name))
                     (global (own-global name)))
                 (cond ((fsig-p sig) (fsig-sym sig))
                       (sig (only-instance (list sig)))
                       (adt (adt-sym adt))
                       (trait (trait-sym trait))
                       (global (gvar-sym global))
                       (t (lisp-name))))))))))

(defun name-like-p (text)
  "Could TEXT be the name of something, rather than code? `add`, `Point::new`,
`point.new`, `<Circle as Shape>::area`, `tally::<i32>`, `tally<i32>`."
  (and (plusp (length text))
       (or (every (lambda (c) (or (alphanumericp c) (find c "_:.-*+%"))) text)
           (and (or (char= (char text 0) #\<) (search "::<" text) (char= (char text (1- (length text))) #\>)
                    (search ">." text))
                (every (lambda (c) (or (alphanumericp c) (find c "_:<>, &()[].-*"))) text)))))

(defun sig-function (sig)
  "The Lisp function of the FSIG, as (SYMBOL . CLASS). CLASS is the struct,
where SYMBOL may be a trait's generic function and SIG its method for that
struct; NIL otherwise."
  (cons (fsig-sym sig)
        (let ((self (fsig-self-type sig)))
          (and self (struct-type-p self) (adt-sym (adt-of (resolve self)))))))

(defun item-functions (name &key make)
  "The Lisp functions behind the Rust name NAME, a list of (SYMBOL . CLASS):
one for most names (see LOOKUP-ITEM, whose two values these are, and for
MAKE), and for something generic each function made from it so far."
  (multiple-value-bind (sym class) (lookup-item name :make make)
    (if sym
        (list (cons sym class))
        (remove-duplicates (mapcar #'sig-function (generic-item-sigs name))
                           :test #'equal :from-end t))))

(defun function-names (functions)
  "The symbols of FUNCTIONS (see ITEM-FUNCTIONS), each once."
  (remove-duplicates (mapcar #'car functions) :from-end t))

(defun functions-code (functions)
  "The Lisp that FUNCTIONS (see ITEM-FUNCTIONS) are, a list of forms."
  (loop for (sym . class) in functions
        append (lisp-code-of sym class)))

(defun unknown-item-message (name)
  (or (generic-item-message name)
      (format nil "I don't know anything called `~A`." name)))

(defun require-items (name)
  "ITEM-FUNCTIONS, for a command that needs the functions to be there: makes
the one that `tally::<char>` names, and says so when there are none."
  (or (item-functions name :make t)
      (progn (format t "~A~%" (unknown-item-message name))
             nil)))

;;; ------------------------------------------------------------------
;;; Commands

(defparameter *repl-help* "Type Rust: items (fn, struct, enum, impl, const...), statements, expressions.
Definitions stay defined; `let` variables stay around; a final expression is
printed with its type. Everything you define is an ordinary Lisp function.

  :help               this text
  :quit               leave (so does end-of-input)
  :expand <rust>      show the Lisp that Rust code compiles to; with the name
                      of something already defined, show what it became
  :type <expr>        the type of an expression, without running it
  :dis <name>         disassemble a function (it is native code already)
  :ast <rust>         the syntax tree, as the s-expression macros work on
  :macroexpand-1 <call>
                      what a macro writes for a call of it, as Rust
  :macroexpand <call> the same, and again while that is one macro call itself
  :time <expr>        run an expression and report time and allocation
  :trace <name>       trace calls to a function;  :untrace [<name>]  stops
  :load <file>        compile and load a .rs file
  :test [<file>] [<name>...]
                      run the #[test] functions: of a .rs file, which is
                      compiled with them first, or else those defined so
                      far; with names, the ones that have one in theirs
  :env                what is defined
  :checks on|off      integer overflow checks (on: panic; off: wrap, like --release)
  :lisp <form>        evaluate a Lisp form in this crate's package
  ,<form>             the same
")

(defun print-ast (source)
  (multiple-value-bind (items stmts tail) (with-crate-macros (parse-repl-input source))
    (let ((*print-pretty* t) (*print-case* :downcase) (*print-right-margin* 90))
      (dolist (node (append items stmts (and tail (list tail))))
        (format t "~S~%" node)))))

(defun condition-text (condition)
  "What CONDITION has to say. Lisp has conditions that cannot say it: the one
for a struct whose definition has changed since the value was made signals
an error of its own when printed."
  (let ((stale (find-symbol "LAYOUT-INVALID" "SB-KERNEL")))
    (if (and stale (typep condition stale))
        (format nil "that value was made from an earlier definition of its struct or enum, ~
                     which has been redefined with a different shape since. Make the value again.")
        (handler-case (princ-to-string condition)
          (error () (format nil "~A (and Lisp could not print what it says)" (type-of condition)))))))

(defun impl-heading (impl)
  (format nil "impl~A ~A for ~A"
          (cond ((null (timpl-params impl)) "")
                ((timpl-item impl) (generics-string (timpl-item impl))) ; as written, bounds and all
                (t (format nil "<~{~A~^, ~}>" (timpl-params impl))))
          (impl-trait-string impl) (type-string (timpl-self-type impl))))

(defun impl-in-crate-p (impl crate)
  "Was IMPL written in CRATE? (The standard library's traits collect the
impls of every crate.)"
  (if (timpl-crate impl)
      (eq (timpl-crate impl) crate)
      (let ((package (crate-package crate))
            (adt (adt-of (timpl-self-type impl))))
        (or (and adt (eq (symbol-package (adt-sym adt)) package))
            (loop for sig being the hash-values of (timpl-methods impl)
                    thereis (and (fsig-p sig) (eq (symbol-package (fsig-sym sig)) package)))
            (loop for g being the hash-values of (timpl-consts impl)
                    thereis (eq (symbol-package (gvar-sym g)) package))))))

(defun impl-instances (impl)
  "The impls made so far from the template IMPL."
  (and (timpl-instances impl)
       (sort (loop for made being the hash-values of (timpl-instances impl) collect made)
             #'string< :key #'impl-heading)))

(defun print-environment ()
  (let* ((crate (crate-for *crate-package*))
         (*crate* crate)
         (*package* (crate-package crate)))
    (labels ((sorted (table) (sort (loop for k being the hash-keys of table collect k) #'string<))
             (signature (sig) (format t "    ~A  =>  #'~S~%" (fsig-string sig) (fsig-sym sig)))
             (template (gfn indent)
               ;; a generic function, and the Lisp functions made from it so far
               (format t "~A~A~%" indent (gfn-string gfn))
               (dolist (sig (instance-sigs (list gfn)))
                 (format t "~A    ~A  =>  #'~S~%" indent (fsig-string sig) (fsig-sym sig))))
             (constant (g)
               (when (gvar-template g)
                 (format t "    const ~A: ~A~%" (gvar-name g) (type-string (gvar-type g))))
               (dolist (made (constants-of g))
                 (format t "    ~:[~;    ~]const ~A: ~A  =>  ~S~%" (gvar-template g)
                         (gvar-name made) (type-string (gvar-type made)) (gvar-sym made))))
             (impl-members (impl)
               (dolist (const (sorted (timpl-consts impl)))
                 (constant (gethash const (timpl-consts impl))))
               (dolist (method (sorted (timpl-methods impl)))
                 (let ((sig (gethash method (timpl-methods impl))))
                   (cond ((gfn-p sig) (template sig "    ")) ; with type parameters of its own
                         ((null (fsig-sym sig)) ; of a template
                          (format t "    ~A~%" (fsig-string sig)))
                         ((and (fboundp (fsig-sym sig))
                               (typep (fdefinition (fsig-sym sig)) 'generic-function))
                          (format t "    ~A  =>  a method of #'~S~%" (fsig-string sig) (fsig-sym sig)))
                         (t (signature sig)))))))
      (dolist (name (sorted (crate-types crate)))
        (let ((adt (gethash name (crate-types crate))))
          (if (adt-params adt)
              (format t "~(~A~) ~A<~{~A~^, ~}>~@[  =>  ~{~S~^, ~}~]~%" (adt-kind adt) name
                      (params-shown adt) (mapcar #'adt-sym (adt-instances adt)))
              (format t "~(~A~) ~A  =>  ~S~%" (adt-kind adt) name (adt-sym adt)))
          (dolist (const (sorted (adt-consts adt)))
            (mapc #'constant (reverse (gethash const (adt-consts adt)))))
          (dolist (method (sorted (adt-methods adt)))
            (let ((found (gethash method (adt-methods adt))))
              (dolist (entry (if (listp found) (reverse found) (list found)))
                (if (gfn-p entry) (template entry "    ") (signature entry)))))))
      (dolist (name (sorted (crate-aliases crate)))
        (format t "~A~%" (alias-string name)))
      (dolist (name (sorted (crate-traits crate)))
        (let ((trait (gethash name (crate-traits crate))))
          (format t "trait ~A~%" name)
          (dolist (const (sorted (trait-consts trait)))
            (format t "    ~A~%" (trait-const-string trait const)))
          (dolist (tm (trait-methods-in-order trait))
            (format t "    ~A~@[  =>  #'~S~]~%" (trait-signature-string trait tm) (tmethod-sym tm)))))
      ;; impls of the crate's traits, and of the standard library's for its types
      ;; (those that are written out: what a `#[derive]` wrote is not listed)
      (dolist (trait (sort (all-traits) #'string< :key #'trait-name))
        (dolist (impl (sort (remove-if-not (lambda (impl)
                                             (and (impl-in-crate-p impl crate)
                                                  (not (timpl-derived impl))))
                                           (trait-impls trait))
                            #'string< :key #'impl-heading))
          (format t "~A~%" (impl-heading impl))
          (impl-members impl)
          ;; the impls made from a generic one, for the types it has been used with
          (dolist (made (impl-instances impl))
            (format t "~A~%" (impl-heading made))
            (impl-members made))))
      (dolist (name (sorted (crate-fns crate)))
        (let ((sig (gethash name (crate-fns crate))))
          (if (gfn-p sig)
              (template sig "")
              (format t "~:[~;extern \"Lisp\" ~]~A  =>  #'~S~%"
                      (eq (fsig-kind sig) :extern) (fsig-string sig) (fsig-sym sig)))))
      (dolist (name (sorted (crate-globals crate)))
        (let ((g (gethash name (crate-globals crate))))
          (format t "~(~A~) ~A: ~A  =>  ~S~%" (gvar-kind g) name (type-string (gvar-type g)) (gvar-sym g))))
      ;; the macros that are known here, and those of the crate that are not
      (let ((here (crate-macros crate)))
        (flet ((names (macros) (sort (mapcar #'rmacro-name macros) #'string<)))
          (format t "~{macro_rules! ~A~%~}" (names here))
          (format t "~{#[macro_export] macro_rules! ~A~%~}"
                  (names (set-difference (crate-macro-exports crate) here)))))
      (dolist (name (sorted (crate-repl-vars crate)))
        (let ((var (gethash name (crate-repl-vars crate))))
          (format t "let ~A: ~A~@[  (~A)~]~%" name (type-string (var-type var))
                  (prompt-var-note crate var)))))))

(defun print-result (value compilation)
  (let ((type (and (c-type compilation) (resolve (c-type compilation)))))
    (when (and type (not (member type '(:unit :never))) (c-body compilation))
      (showing (value compilation)
        (format t "~A : ~A~%" (debug-string value type) (type-string type))))))

(defun repl-evaluate (source &key (runner #'funcall))
  (multiple-value-bind (value compilation)
      ;; (what is typed here is wanted, a #[test] too)
      (let ((*cfg* (adjoin "test" *cfg* :test #'equal)))
        (process source :repl t :runner runner))
    (let ((*package* *crate-package*))
      (dolist (summary (c-summaries compilation))
        (format t "; ~A~%" summary)))
    (print-result value compilation)))

(defun split-sequence-on-spaces (text)
  "The words of TEXT: what stands between its spaces."
  (loop with start = 0
        for end = (position #\Space text :start start)
        for word = (subseq text start end)
        unless (string= word "") collect word
        while end
        do (setf start (1+ end))))

(defun repl-command (line)
  "Run the command on LINE. Returns :QUIT when it is time to leave."
  (let* ((space (position #\Space line))
         (name (string-downcase (subseq line 1 space)))
         (arg (if space (string-trim " " (subseq line space)) "")))
    (string-case name
      (("q" "quit" "exit") :quit)
      (("h" "help" "?") (write-string *repl-help*) nil)
      (("lisp" "l")
       (let ((*package* *crate-package*))
         (format t "~{~S~%~}" (multiple-value-list (cl:eval (read-from-string arg)))))
       nil)
      (("expand" "e")
       (let* ((named (name-like-p arg))
              (code (and named (or (functions-code (item-functions arg))
                                   (generic-struct-code arg))))
              (generic (and named (null code) (generic-item-message arg))))
         (cond (code (mapc #'print-lisp code))
               (generic (format t "~A~%" generic))
               (t (expand arg))))
       nil)
      (("type" "t")
       (let* ((*source-name* nil) (*line-offset* 0)
              (compilation (compile-source arg :repl t :keep nil)))
         (format t "~A~%" (type-string (or (c-type compilation) :unit))))
       nil)
      (("dis" "disassemble")
       (loop for (sym . class) in (require-items arg)
             do (disassemble-item sym class))
       nil)
      ("ast" (print-ast arg) nil)
      (("macroexpand" "macroexpand-1") (show-expansion arg (string= name "macroexpand")) nil)
      ("time" (repl-evaluate arg :runner (lambda (f) (time (funcall f)))) nil)
      ("trace"
       (let ((syms (function-names (require-items arg))))
         (when syms
           (cl:eval `(trace ,@syms))
           (format t "tracing ~{~(~A~)~^, ~}~%" syms)))
       nil)
      ("untrace"
       (if (string= arg "")
           (cl:eval '(untrace))
           (let ((syms (function-names (require-items arg))))
             (when syms (cl:eval `(untrace ,@syms)))))
       nil)
      ("load"
       (let ((names (load (string-trim "\"" arg))))
         (format t "; loaded ~A: ~D definition~:P~%" arg (length names)))
       nil)
      ("test"
       (let* ((words (split-sequence-on-spaces arg))
              (file (and words (string-trim "\"" (first words)))))
         (if (and file (> (length file) 3) (string-equal ".rs" file :start2 (- (length file) 3)))
             (test file :filters (rest words))
             (run-tests :filters words)))
       nil)
      ("env" (print-environment) nil)
      ("checks"
       (string-case (string-downcase arg)
         ("on" (setf *overflow-checks* t))
         ("off" (setf *overflow-checks* nil))
         (t nil))
       (format t "integer overflow ~:[wraps silently in~;panics in~] code compiled from now on~%"
               *overflow-checks*)
       nil)
      (t (format t "unknown command :~A -- try :help~%" name) nil))))

;;; ------------------------------------------------------------------
;;; The loop

(defun blank-p (line) (every (lambda (c) (member c '(#\Space #\Tab #\Return))) line))

(defun repl (&key (package *crate-package*) (debugger t) (banner t))
  "A Rust read-eval-print loop. With DEBUGGER, a panic lands in the Lisp
debugger, restarts and all; without, it is reported and the loop carries on."
  (let* ((*crate-package* (crate-package (crate-for package)))
         (out (make-instance 'tracking-stream :target *standard-output*))
         (*standard-output* out)
         (buffer ""))
    (when banner
      (format t "clrust -- Rust on ~A ~A.  :help for help, :quit to leave.~%"
              (lisp-implementation-type) (lisp-implementation-version)))
    (labels ((guarded (thunk)
               ;; => (values result nil), or (values :incomplete error) when the
               ;; input stopped too early to make sense of
               (handler-case
                   (if debugger
                       ;; (the restart's second value, T, is not for our caller)
                       (values (with-simple-restart (abort "Return to the rust> prompt.")
                                 (funcall thunk)))
                       (block panicked
                         ;; Out of stack, or of memory: rustc's program ends on
                         ;; that. Here the line is unwound as on a panic, what
                         ;; rustc's says first is said, and the prompt goes on.
                         (let ((exhausted
                                 (block exhausted
                                   (return-from panicked
                                     (handler-case
                                         (let ((*panicking* nil))
                                           (handler-bind
                                               ((rust-panic
                                                  (lambda (p)
                                                    ;; It is said first. Then what the line
                                                    ;; held is dropped, as by a thread on its
                                                    ;; way out with a panic: a lock that it
                                                    ;; had is left poisoned.
                                                    (format t "~&~A~%" p)
                                                    (setf *panicking* t)
                                                    (return-from panicked nil)))
                                                (storage-condition
                                                  (lambda (c)
                                                    (let ((lines (remove "" (exhaustion-words c)
                                                                         :test #'string=)))
                                                      (when lines
                                                        (setf *panicking* t)
                                                        (return-from exhausted lines))))))
                                             (funcall thunk)))
                                       (rust-compile-error (e) (error e))
                                       (error (e)
                                         (format t "~&Lisp error: ~A~%" (condition-text e))
                                         nil))))))
                           (settle-stack)
                           (format t "~&~{~A~%~}" exhausted)
                           nil)))
                 (rust-compile-error (e)
                   (cond ((compile-error-incomplete-p e) (values :incomplete e))
                         (t (format t "~&~A~%" e) nil)))))
             (command (text)
               (multiple-value-bind (result incomplete) (guarded (lambda () (repl-command text)))
                 (when incomplete (format t "~&~A~%" incomplete))
                 result)))
      (loop
        (fresh-line)
        (write-string (if (string= buffer "") "rust> " "  ... "))
        (finish-output)
        (let* ((line (read-line *standard-input* nil :eof))
               (trimmed (if (stringp line) (string-trim '(#\Space #\Tab #\Return) line) "")))
          (setf (tracking-column out) 0)
          (cond
            ((eq line :eof)
             (terpri)
             (return))
            ((string/= buffer "")
             (if (string= trimmed ":cancel")
                 (setf buffer "")
                 (let ((source (concatenate 'string buffer line (string #\Newline))))
                   (if (not (input-complete-p source))
                       (setf buffer source)
                       (multiple-value-bind (result incomplete)
                           (guarded (lambda () (repl-evaluate source)))
                         (declare (ignore result))
                         (cond ((and incomplete (string/= trimmed ""))
                                (setf buffer source))
                               (t ;; a blank line ends an input that never made sense
                                (when incomplete (format t "~&~A~%" incomplete))
                                (setf buffer ""))))))))
            ((string= trimmed ""))
            ((char= (char trimmed 0) #\,)
             (command (concatenate 'string ":lisp " (subseq trimmed 1))))
            ((and (> (length trimmed) 1)
                  (char= (char trimmed 0) #\:)
                  (char/= (char trimmed 1) #\:))
             (when (eq (command trimmed) :quit)
               (return)))
            (t
             (let ((source (concatenate 'string line (string #\Newline))))
               (if (not (input-complete-p source))
                   (setf buffer source)
                   (multiple-value-bind (result incomplete)
                       (guarded (lambda () (repl-evaluate source)))
                     (declare (ignore result))
                     (when incomplete (setf buffer source))))))))
        (finish-output)))
    (values)))
