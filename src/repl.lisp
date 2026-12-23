;;;; repl.lisp -- the rust> prompt

(in-package :clrust)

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

(defun lookup-item (name)
  "The Lisp symbol behind the Rust name NAME: \"add\", \"Point\", \"Point::new\",
\"MAX\", \"Shape::area\" or \"<Circle as Shape>::area\". A Lisp name will do as
well. For one method of a generic function, the second value is its class."
  (let* ((crate (crate-for *crate-package*))
         (parts (split-path name)))
    (flet ((path-item ()
             ;; ask the compiler: it knows about traits and their impls
             (let ((item (resolve-path name)))
               (typecase item
                 (gvar (gvar-sym item))
                 (fsig (values (fsig-sym item)
                               (let ((self (fsig-self-type item)))
                                 (and self (struct-type-p self) (second (resolve self))))))))))
      (cond ((find #\< name) (path-item))
            ((cdr parts)
             (let* ((adt (gethash (first parts) (crate-types crate)))
                    (trait (gethash (first parts) (crate-traits crate)))
                    (sig (and adt (gethash (second parts) (adt-methods adt))))
                    (const (and adt (gethash (second parts) (adt-consts adt))))
                    (tm (and trait (gethash (second parts) (trait-methods trait)))))
               (cond (sig (fsig-sym sig))
                     (const (gvar-sym const))
                     ((and tm (tmethod-sym tm)))
                     (t (path-item)))))
            (t
             (let ((sig (gethash name (crate-fns crate)))
                   (adt (gethash name (crate-types crate)))
                   (trait (gethash name (crate-traits crate)))
                   (global (gethash name (crate-globals crate))))
               (cond (sig (fsig-sym sig))
                     (adt (adt-sym adt))
                     (trait (trait-sym trait))
                     (global (gvar-sym global))
                     (t (let ((sym (find-symbol (string-upcase name) (crate-package crate))))
                          (and sym (or (fboundp sym) (get sym 'lisp-code)) sym))))))))))

(defun name-like-p (text)
  "Could TEXT be the name of something, rather than code? `add`, `Point::new`,
`point.new`, `<Circle as Shape>::area`."
  (and (plusp (length text))
       (or (every (lambda (c) (or (alphanumericp c) (find c "_:.-*+%"))) text)
           (and (char= (char text 0) #\<)
                (search ">::" text)
                (every (lambda (c) (or (alphanumericp c) (find c "_:<>, &()[]"))) text)))))

(defun require-item (name)
  (multiple-value-bind (sym class) (lookup-item name)
    (if sym
        (values sym class)
        (progn (format t "I don't know anything called `~A`.~%" name) nil))))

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
  :time <expr>        run an expression and report time and allocation
  :trace <name>       trace calls to a function;  :untrace [<name>]  stops
  :load <file>        compile and load a .rs file
  :env                what is defined
  :checks on|off      integer overflow checks (on: panic; off: wrap, like --release)
  :lisp <form>        evaluate a Lisp form in this crate's package
  ,<form>             the same
")

(defun print-ast (source)
  (multiple-value-bind (items stmts tail) (parse-repl-input source)
    (let ((*print-pretty* t) (*print-case* :downcase) (*print-right-margin* 90))
      (dolist (node (append items stmts (and tail (list tail))))
        (format t "~S~%" node)))))

(defun impl-heading (impl)
  (format nil "impl ~A for ~A" (impl-trait-string impl) (type-string (timpl-self-type impl))))

(defun impl-in-crate-p (impl crate)
  "Was IMPL written in CRATE? (The standard library's traits collect the
impls of every crate.)"
  (let ((package (crate-package crate))
        (adt (adt-of (timpl-self-type impl))))
    (or (and adt (eq (symbol-package (adt-sym adt)) package))
        (loop for sig being the hash-values of (timpl-methods impl)
                thereis (eq (symbol-package (fsig-sym sig)) package))
        (loop for g being the hash-values of (timpl-consts impl)
                thereis (eq (symbol-package (gvar-sym g)) package)))))

(defun print-environment ()
  (let* ((crate (crate-for *crate-package*))
         (*crate* crate)
         (*package* (crate-package crate)))
    (flet ((sorted (table) (sort (loop for k being the hash-keys of table collect k) #'string<))
           (signature (sig) (format t "    ~A  =>  #'~S~%" (fsig-string sig) (fsig-sym sig)))
           (constant (g)
             (format t "    const ~A: ~A  =>  ~S~%" (gvar-name g) (type-string (gvar-type g)) (gvar-sym g))))
      (dolist (name (sorted (crate-types crate)))
        (let ((adt (gethash name (crate-types crate))))
          (format t "~(~A~) ~A  =>  ~S~%" (adt-kind adt) name (adt-sym adt))
          (dolist (const (sorted (adt-consts adt)))
            (constant (gethash const (adt-consts adt))))
          (dolist (method (sorted (adt-methods adt)))
            (signature (gethash method (adt-methods adt))))))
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
      (dolist (trait (sort (all-traits) #'string< :key #'trait-name))
        (dolist (impl (sort (remove-if-not (lambda (impl) (impl-in-crate-p impl crate))
                                           (trait-impls trait))
                            #'string< :key #'impl-heading))
          (format t "~A~%" (impl-heading impl))
          (dolist (const (sorted (timpl-consts impl)))
            (constant (gethash const (timpl-consts impl))))
          (dolist (method (sorted (timpl-methods impl)))
            (let ((sig (gethash method (timpl-methods impl))))
              (if (and (fboundp (fsig-sym sig))
                       (typep (fdefinition (fsig-sym sig)) 'generic-function))
                  (format t "    ~A  =>  a method of #'~S~%" (fsig-string sig) (fsig-sym sig))
                  (signature sig))))))
      (dolist (name (sorted (crate-fns crate)))
        (let ((sig (gethash name (crate-fns crate))))
          (format t "~:[~;extern \"Lisp\" ~]~A  =>  #'~S~%"
                  (eq (fsig-kind sig) :extern) (fsig-string sig) (fsig-sym sig))))
      (dolist (name (sorted (crate-globals crate)))
        (let ((g (gethash name (crate-globals crate))))
          (format t "~(~A~) ~A: ~A  =>  ~S~%" (gvar-kind g) name (type-string (gvar-type g)) (gvar-sym g))))
      (dolist (name (sorted (crate-repl-vars crate)))
        (let ((var (gethash name (crate-repl-vars crate))))
          (format t "let ~A: ~A~%" name (type-string (var-type var))))))))

(defun print-result (value compilation)
  (let ((type (and (c-type compilation) (resolve (c-type compilation)))))
    (when (and type (not (member type '(:unit :never))) (c-body compilation))
      (format t "~A : ~A~%" (debug-string value type) (type-string type)))))

(defun repl-evaluate (source &key (runner #'funcall))
  (multiple-value-bind (value compilation) (process source :repl t :runner runner)
    (let ((*package* *crate-package*))
      (dolist (summary (c-summaries compilation))
        (format t "; ~A~%" summary)))
    (print-result value compilation)))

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
       (multiple-value-bind (sym class) (and (name-like-p arg) (lookup-item arg))
         (let ((code (and sym (lisp-code-of sym class))))
           (if code
               (mapc #'print-lisp code)
               (expand arg))))
       nil)
      (("type" "t")
       (let* ((*source-name* nil) (*line-offset* 0)
              (compilation (compile-source arg :repl t :keep nil)))
         (format t "~A~%" (type-string (or (c-type compilation) :unit))))
       nil)
      (("dis" "disassemble")
       (multiple-value-bind (sym class) (require-item arg)
         (when sym (disassemble-item sym class)))
       nil)
      ("ast" (print-ast arg) nil)
      ("time" (repl-evaluate arg :runner (lambda (f) (time (funcall f)))) nil)
      ("trace"
       (let ((sym (require-item arg)))
         (when sym
           (cl:eval `(trace ,sym))
           (format t "tracing ~(~A~)~%" sym)))
       nil)
      ("untrace"
       (if (string= arg "")
           (cl:eval '(untrace))
           (let ((sym (require-item arg)))
             (when sym (cl:eval `(untrace ,sym)))))
       nil)
      ("load"
       (let ((names (load (string-trim "\"" arg))))
         (format t "; loaded ~A: ~D definition~:P~%" arg (length names)))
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
                       (handler-case (funcall thunk)
                         (rust-compile-error (e) (error e))
                         (rust-panic (p) (format t "~&~A~%" p) nil)
                         (error (e) (format t "~&Lisp error: ~A~%" e) nil)))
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
