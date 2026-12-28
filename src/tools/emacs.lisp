;;;; emacs.lisp -- what clrust.el asks of the Lisp side, over SLIME
;;;;
;;;; Emacs sends buffer text and a cursor position; the answers are plain
;;;; lists it can read:
;;;;
;;;;   (:ok TEXT [START END])          TEXT is for the echo area
;;;;   (:error MESSAGE LINE COLUMN)    a Rust compile error
;;;;
;;;; A panic is not caught here. It is a Lisp condition, so it lands in the
;;;; SLIME debugger with its restarts, which is the point.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; The top-level form around the cursor, found with the real lexer

(defun punct-p (tok text) (and (eq (tok-kind tok) :punct) (string= (tok-val tok) text)))
(defun kw-p (tok text) (and (eq (tok-kind tok) :kw) (string= (tok-val tok) text)))
(defun open-p (tok)
  (and (eq (tok-kind tok) :punct) (member (tok-val tok) '("(" "[" "{") :test #'string=)))
(defun close-p (tok)
  (and (eq (tok-kind tok) :punct) (member (tok-val tok) '(")" "]" "}") :test #'string=)))

(defparameter *block-heads*
  '("fn" "struct" "enum" "impl" "extern" "mod" "trait" "unsafe" "if" "for" "while" "loop" "match")
  "Keywords that begin a form whose closing brace ends it.")

(defun skip-angles (toks i)
  "TOKS[I] is the `<` of some type parameters; the index just past their `>`."
  (let ((depth 0))
    (loop for k from i below (length toks)
          for tok = (aref toks k)
          do (cond ((eq (tok-kind tok) :eof) (return k))
                   ((punct-p tok "<") (incf depth))
                   ((punct-p tok ">") (decf depth))
                   ((punct-p tok ">>") (decf depth 2)))
             (when (<= depth 0) (return (1+ k)))
          finally (return (length toks)))))

(defun skip-brackets (toks i)
  "TOKS[I] opens a bracket; the index just past its partner."
  (let ((depth 0))
    (loop for k from i below (length toks)
          for tok = (aref toks k)
          do (cond ((eq (tok-kind tok) :eof) (return k))
                   ((open-p tok) (incf depth))
                   ((close-p tok)
                    (when (zerop (decf depth)) (return (1+ k)))))
          finally (return (length toks)))))

(defun form-head (toks i)
  "Index of the first token of the form at I that is not an attribute or `pub`."
  (loop
    (let ((tok (aref toks i)))
      (cond ((punct-p tok "#")
             (incf i)
             (when (punct-p (aref toks i) "!") (incf i))
             (if (punct-p (aref toks i) "[")
                 (setf i (skip-brackets toks i))
                 (return i)))
            ((kw-p tok "pub")
             (incf i)
             (when (punct-p (aref toks i) "(") (setf i (skip-brackets toks i))))
            (t (return i))))))

(defun form-end (toks i)
  "Index of the last token of the top-level form that starts at I."
  (let* ((head (form-head toks i))
         (head-tok (aref toks head))
         (block-like (or (and (eq (tok-kind head-tok) :kw)
                              (member (tok-val head-tok) *block-heads* :test #'string=))
                         (punct-p head-tok "{")
                         (eq (tok-kind head-tok) :lifetime)))
         (depth 0))
    (loop for k from head
          for tok = (aref toks k)
          for next = (and (< (1+ k) (length toks)) (aref toks (1+ k)))
          do (cond ((eq (tok-kind tok) :eof) (return (max i (1- k))))
                   ((open-p tok) (incf depth))
                   ((close-p tok)
                    (decf depth)
                    (cond ((minusp depth) (return k))
                          ((and (zerop depth) block-like (punct-p tok "}")
                                (not (and next (kw-p next "else"))))
                           (return (if (and next (punct-p next ";")) (1+ k) k)))))
                   ((and (zerop depth) (punct-p tok ";")) (return k))
                   ;; an expression nobody finished with a semicolon ends at
                   ;; a blank line
                   ((and (zerop depth) (not block-like) next
                         (not (eq (tok-kind next) :eof))
                         (> (tok-line next) (1+ (tok-line tok))))
                    (return k))))))

(defun toplevel-forms (source)
  "The top-level items and statements of SOURCE: a list of (START END LINE),
character offsets and the line that START is on."
  (let ((toks (tokenize source)) (forms '()) (i 0))
    (loop until (eq (tok-kind (aref toks i)) :eof)
          do (let ((end (form-end toks i)))
               (push (list (tok-pos (aref toks i)) (tok-end (aref toks end)) (tok-line (aref toks i)))
                     forms)
               (setf i (1+ end))))
    (nreverse forms)))

(defun form-at (source position)
  "The top-level form of SOURCE around the character offset POSITION: the one
it is in, else one that ends earlier on the same line, else the next one,
else the last."
  (let ((forms (toplevel-forms source))
        (line-start (let ((newline (position #\Newline source :end (min position (length source))
                                                               :from-end t)))
                      (if newline (1+ newline) 0))))
    (or (find-if (lambda (form) (<= (first form) position (second form))) forms)
        (find-if (lambda (form) (<= line-start (second form) position)) forms :from-end t)
        (find-if (lambda (form) (>= (first form) position)) forms)
        (car (last forms)))))

(defun function-at (source position)
  "The Rust name of the function whose definition POSITION is inside: \"add\",
\"Point::norm1\" in an impl block, \"<Circle as Shape>::area\" in the impl of a
trait, \"<Tin<T> as Shape>::area\" in `impl<T> Shape for Tin<T>`. One in a
module comes after the modules it is in, written as it is in them:
\"ferry::hold::stow\", \"ferry::<Deck as Shape>::area\". NIL if there is none."
  (let ((form (form-at source position)))
    (when form
      (let ((text (subseq source (first form) (second form))))
        (function-in (tokenize text) 0 text (- position (first form)))))))

(defun function-in (toks i text offset)
  "FUNCTION-AT, for the form that starts at token I of TOKS, the tokens of
TEXT: the name of the function in it that the character offset OFFSET into
TEXT is inside."
  (let* ((head (form-head toks i))
         (head-tok (aref toks head))
         (limit (1+ (form-end toks i))))    ; just past the form's last token
    (flet ((name-after (k)
             (let ((tok (and (< (1+ k) limit) (aref toks (1+ k)))))
               (and tok (eq (tok-kind tok) :ident) (tok-val tok))))
           (span (from to)              ; the text of the tokens FROM up to TO
             (subseq text (tok-pos (aref toks from)) (tok-end (aref toks (1- to))))))
      (cond ((kw-p head-tok "fn") (name-after head))
            ((kw-p head-tok "mod")
             ;; mod name { items }: the function of the item that OFFSET is in
             (let ((name (name-after head))
                   (brace (+ head 2)))
               (when (and name (< brace limit) (punct-p (aref toks brace) "{"))
                 (let ((k (1+ brace)))
                   (loop while (< k (1- limit))
                         do (let ((last (form-end toks k)))
                              (when (<= (tok-pos (aref toks k)) offset (tok-end (aref toks last)))
                                (let ((inner (function-in toks k text offset)))
                                  (return (and inner (format nil "~A::~A" name inner)))))
                              (setf k (1+ last))))))))
            ((kw-p head-tok "impl")
             (let* ((brace (position-if (lambda (tok) (punct-p tok "{")) toks :start head :end limit))
                    ;; impl<T: Clone> ...: the header proper starts after that
                    (start (if (and (< (1+ head) limit) (punct-p (aref toks (1+ head)) "<"))
                               (skip-angles toks (1+ head))
                               (1+ head)))
                    (stop (and brace
                               (or (position-if (lambda (tok) (kw-p tok "where")) toks
                                                :start head :end brace)
                                   brace)))
                    (for (and stop (<= start stop)
                              (position-if (lambda (tok) (kw-p tok "for")) toks
                                           :start start :end stop)))
                    (owner (cond ((null stop) nil)
                                 ((and for (< start for) (< (1+ for) stop))
                                  ;; impl Shape for Circle
                                  (format nil "<~A as ~A>" (span (1+ for) stop) (span start for)))
                                 (t (name-after (1- start)))))
                    (best nil) (depth 0))
               (loop for k from head below limit
                     for tok = (aref toks k)
                     do (cond ((open-p tok) (incf depth))
                              ((close-p tok) (decf depth))
                              ((and (= depth 1) (kw-p tok "fn") (name-after k)
                                    (or (null best) (<= (tok-pos tok) offset)))
                               (setf best (name-after k)))))
               (and owner best (format nil "~A::~A" owner best))))))))

;;; ------------------------------------------------------------------
;;; Requests

(defmacro for-emacs ((&key package) &body body)
  "Run BODY in the crate PACKAGE names. A Rust compile error becomes an
\(:error ...) answer; anything else, a panic included, is left to SLIME."
  `(let ((*crate-package* (crate-package (crate-for (or ,package *crate-package*)))))
     (handler-case (progn ,@body)
       (rust-compile-error (e)
         (list :error (princ-to-string e) (compile-error-line e) (compile-error-col e))))))

(defun line-of (source position)
  (1+ (count #\Newline source :end (min position (length source)))))

(defmacro with-warnings-collected ((var) &body body)
  "Run BODY with the compiler's warnings collected. BODY's last form sees
them in VAR, as text that is empty or ends in a newline."
  (let ((stream (gensym "WARNINGS")))
    `(let* ((,stream (make-string-output-stream))
            (*warning-output* ,stream))
       (symbol-macrolet ((,var (get-output-stream-string ,stream)))
         ,@body))))

(defun evaluate-for-emacs (source name line &optional file)
  "Compile and run SOURCE; the text to show for it. A piece of a program that
is compiled by itself is compiled with its tests: someone asked for it. FILE
is the file of the buffer that it is a piece of, if that has one: see PROCESS."
  (with-warnings-collected (warnings)
    (multiple-value-bind (value compilation)
        (let ((*cfg* (adjoin "test" *cfg* :test #'equal)))
          (process source :repl t :name name :line line :file file))
      (describe-outcome value compilation warnings))))

(defun describe-outcome (value compilation warnings)
  (with-output-to-string (*standard-output*)
    (write-string warnings)
    (let ((*package* *crate-package*))
      (format t "~{~A~^~%~}" (c-summaries compilation)))
    (let ((type (and (c-type compilation) (resolve (c-type compilation)))))
      (cond ((and type (not (member type '(:unit :never))) (c-body compilation))
             (showing (value compilation)
               (format t "~&~A : ~A" (debug-string value type) (type-string type))))
            ((and (c-body compilation) (null (c-summaries compilation)))
             (format t "()"))))))

(defun emacs-eval (source &key package name (line 1))
  "Compile and run SOURCE, which starts on line LINE of the buffer NAME."
  (for-emacs (:package package)
    (list :ok (evaluate-for-emacs source name line))))

(defun emacs-eval-at (source position &key package name file)
  "Compile and run the top-level form of SOURCE around POSITION. FILE is the
file of the buffer, if it has one: `mod name;` is the module in a file beside
that."
  (for-emacs (:package package)
    (let ((form (form-at source position)))
      (if (null form)
          (list :ok "nothing here to compile")
          (destructuring-bind (start end line) form
            ;; The form is compiled on its own. LINE, and padding as wide as
            ;; whatever precedes it on its line, keep the positions in error
            ;; messages true to the buffer.
            (let* ((line-start (let ((newline (position #\Newline source :end start :from-end t)))
                                 (if newline (1+ newline) 0)))
                   (text (concatenate 'string
                                      (make-string (- start line-start) :initial-element #\Space)
                                      (subseq source start end))))
              (list :ok (evaluate-for-emacs text name line file) start end)))))))

(defun emacs-load (source &key package name file)
  "Compile and load a whole buffer. FILE is its file, if it has one: the
modules that it says are in files of their own are looked for beside that."
  (for-emacs (:package package)
    (with-warnings-collected (warnings)
      (multiple-value-bind (value compilation) (process source :repl t :name name :file file)
        (declare (ignore value))
        (list :ok
              (format nil "~A~@[~A: ~]~D definition~:P compiled into ~A"
                      warnings name (length (c-groups compilation)) (package-name *crate-package*))
              (and (gethash "main" (crate-fns (crate-for *crate-package*))) t))))))

(defun emacs-test (source &key package name file)
  "Compile a whole buffer as it is built for testing, with its #[test]
functions, and run those. => (:ok SUMMARY REPORT): a line to say how it went,
and what Rust's own test runner would have printed. FILE is as for EMACS-LOAD."
  (for-emacs (:package package)
    (with-warnings-collected (warnings)
      (let ((compilation (let ((*cfg* (adjoin "test" *cfg* :test #'equal)))
                           (nth-value 1 (process source :repl t :name name :file file))))
            (report (make-string-output-stream)))
        (multiple-value-bind (ok passed failed ignored)
            (run-tests :package *crate-package* :names (c-tests compilation) :stream report)
          (declare (ignore ok))
          (list :ok
                (format nil "~A~@[~A: ~]~D passed; ~D failed; ~D ignored"
                        warnings name passed failed ignored)
                (get-output-stream-string report)))))))

(defun emacs-expand (source &key package)
  "The Lisp that SOURCE compiles to, as text."
  (for-emacs (:package package)
    (list :ok (with-output-to-string (out) (expand source :stream out)))))

(defun emacs-expand-at (source position &key package)
  (for-emacs (:package package)
    (let ((form (form-at source position)))
      (if (null form)
          (list :ok "")
          (destructuring-bind (start end line) form
            (declare (ignore line))
            (list :ok (with-output-to-string (out) (expand (subseq source start end) :stream out))
                  start end))))))

(defun emacs-macroexpand-at (source position &key package name file all)
  "What the macro call around POSITION writes, in SOURCE, the text of a whole
buffer: see EXPANSION-AT. => (:ok RUST START END), with where the call is; or
\(:ok MESSAGE) if there is nothing to show."
  (for-emacs (:package package)
    (multiple-value-bind (shown start end) (expansion-at source position :name name :file file :all all)
      (if shown
          (list :ok shown start end)
          (list :ok start)))))

(defun emacs-function-at (source position &key package)
  "Which function is the cursor in? => (:ok RUST-NAME LISP-NAMES NOTE), or
\(:ok nil) if it is in none. LISP-NAMES are the Lisp functions it is: one, or
for something generic one for each set of types it has been used with. NOTE
says why there are none, when that is not simply that it is not compiled."
  (for-emacs (:package package)
    (let* ((name (function-at source position))
           (syms (and name (function-names (item-functions name)))))
      (list :ok name
            (let ((*package* *crate-package*))
              (loop for sym in syms collect (string-downcase (prin1-to-string sym))))
            (and name (null syms) (generic-item-message name))))))

(defun emacs-lookup (name package)
  "The Lisp functions behind the Rust name NAME: see ITEM-FUNCTIONS.
Something generic has one for each set of types in use."
  (or (item-functions name)
      (error "~A" (or (generic-item-message name)
                      (format nil "Nothing called `~A` is defined in ~A. Compile it first (C-c C-c)."
                              name (package-name package))))))

(defun emacs-disassemble (name &key package)
  (for-emacs (:package package)
    (let ((functions (emacs-lookup name *crate-package*)))
      (list :ok (with-output-to-string (*standard-output*)
                  (loop for (sym . class) in functions
                        do (disassemble-item sym class)))))))

(defun emacs-toggle-trace (name &key package)
  (for-emacs (:package package)
    (let ((syms (function-names (emacs-lookup name *crate-package*))))
      (cond ((intersection syms (cl:eval '(trace)))
             (cl:eval `(untrace ,@syms))
             (list :ok (format nil "~{~(~A~)~^, ~} ~:[is~;are~] no longer traced" syms (cdr syms))))
            (t (cl:eval `(trace ,@syms))
               (list :ok (format nil "~{~(~A~)~^, ~} ~:[is~;are~] traced: calls show up in the REPL"
                                 syms (cdr syms))))))))

(defun emacs-run-main (&key package)
  "Call the crate's `main`. Its output goes wherever SLIME sends output."
  (for-emacs (:package package)
    (let ((code (call-main *crate-package*)))
      (finish-output)
      (list :ok (format nil "main returned~:[ (exit code ~D)~;~]" (zerop code) code)))))

(defun emacs-describe (name &key package)
  "The signature of NAME and the Lisp it became."
  (for-emacs (:package package)
    (let ((functions (emacs-lookup name *crate-package*)))
      (list :ok (with-output-to-string (out)
                  (let ((*package* *crate-package*))
                    ;; (something generic: each function made from it)
                    (loop for (sym . class) in functions
                          do (when (and (fboundp sym) (documentation sym 'function))
                               (format out ";; ~A~%;; => #'~S~%~%" (documentation sym 'function) sym))
                             (mapc (lambda (form) (print-lisp form out)) (lisp-code-of sym class))
                             (when (cdr functions) (terpri out)))))))))
