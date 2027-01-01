;;;; macroexpand.lisp -- what a macro writes, shown as Rust
;;;;
;;;; RUST:MACROEXPAND-1 and RUST:MACROEXPAND are to macro_rules! what their
;;;; namesakes are to DEFMACRO: given a call, they give back what the macro
;;;; writes for it, and nothing is compiled. What a macro writes is tokens,
;;;; and here they are shown as somebody would have written them: spaced as
;;;; Rust is spaced, a statement to a line, and what is in braces set in from
;;;; what is around it. (stringify! says tokens again as well, in rustc's own
;;;; way, which programs print and so depend on: see macros.lisp. This is for
;;;; a reader.)

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; The tokens that are written out

(defun written-tokens (toks)
  "The tokens of TOKS, which a macro wrote, without those that are not
written: what the macro matched as a fragment stands among them as one thing,
whatever it is made of, and where that changes what is meant an expression
is shown in parentheses."
  (let ((out '())
        (end (or (position :eof toks :key #'tok-kind) (length toks))))
    (labels ((punct (tok &rest vals)
               (and tok (eq (tok-kind tok) :punct) (member (tok-val tok) vals :test #'string=)))
             (nothing-before-p (tok)
               ;; does what stands before leave an expression to itself?
               (or (null tok)
                   (punct tok "(" "[" "{" "," ";" ":" "=" "=>" "+=" "-=" "*=" "/=" "%=" "^=" "&="
                          "|=" "<<=" ">>=")
                   (and (eq (tok-kind tok) :kw) (not (string= (tok-val tok) "as")))))
             (nothing-after-p (tok)
               (or (null tok) (eq (tok-kind tok) :eof) (punct tok ")" "]" "}" "," ";" "=>" "{")))
             (loose-p (from to)
               ;; is anything here, outside all brackets, that binds less
               ;; tightly than a call or a path does?
               (let ((i from))
                 (loop while (< i to)
                       do (let ((tok (svref toks i)))
                            (when (case (tok-kind tok)
                                    (:punct (not (or (open-bracket-p tok)
                                                     (punct tok "." "::" "?")
                                                     ;; (the `!` of a macro call)
                                                     (and (punct tok "!")
                                                          (> i from) (word-tok-p (svref toks (1- i)))
                                                          (< (1+ i) to) (open-bracket-p (svref toks (1+ i)))))))
                                    ((:kw :lifetime) t)
                                    (t nil))
                              (return t))
                            (setf i (or (tree-end toks i to) to))))))
             (bracket (text like)
               (let ((tok (copy-tok like)))
                 (setf (tok-kind tok) :punct (tok-val tok) text (tok-src tok) nil)
                 tok))
             (walk (from to before after)
               ;; BEFORE and AFTER are the tokens on either side
               (let ((i from))
                 (loop while (< i to)
                       do (let* ((tok (svref toks i))
                                 (next (or (tree-end toks i to) to))
                                 (ahead (if (< next to) (svref toks next) after)))
                            (cond ((eq (tok-kind tok) :group-open)
                                   (cond ((or (not (member (tok-val tok) '("expr" "literal") :test #'equal))
                                              (not (loose-p (1+ i) (1- next)))
                                              (and (nothing-before-p before) (nothing-after-p ahead)))
                                          (walk (1+ i) (1- next) before ahead))
                                         (t (push (bracket "(" tok) out)
                                            (walk (1+ i) (1- next) nil nil)
                                            (push (bracket ")" tok) out))))
                                  ((open-bracket-p tok)
                                   (push tok out)
                                   (walk (1+ i) (1- next) tok (svref toks (1- next)))
                                   (push (svref toks (1- next)) out))
                                  (t (push tok out)))
                            (setf before (svref toks (1- next))
                                  i next))))))
      (walk 0 end nil nil))
    (coerce (nreverse out) 'simple-vector)))

;;; ------------------------------------------------------------------
;;; A line of them

(defun type-arguments-close-p (v i to)
  "Does the `<` at I in V open something that a `>` closes before TO, with
nothing between the two that type arguments cannot hold?"
  (let ((open 1) (j (1+ i)))
    (loop while (< j to)
          do (let ((tok (svref v j)))
               (cond ((not (eq (tok-kind tok) :punct)) (incf j))
                     ((member (tok-val tok) '("(" "[") :test #'string=)
                      (setf j (or (tree-end v j to) to)))
                     ((string= (tok-val tok) "<") (incf open) (incf j))
                     ((member (tok-val tok) '(">" ">=") :test #'string=)
                      (when (zerop (decf open)) (return t))
                      (incf j))
                     ((member (tok-val tok) '(">>" ">>=") :test #'string=)
                      (when (<= (decf open 2) 0) (return t))
                      (incf j))
                     ((member (tok-val tok) '("," "::" "&" "*" "+" "=" ":" "?" "->" "-" "!") :test #'string=)
                      (incf j))
                     (t (return nil)))))))

(defvar *run-together* (make-hash-table :test 'equal :synchronized t)
  "Two pieces of punctuation, as (first . second) -> whether they would be
read as something else if the second were written straight after the first.")

(defun run-together-p (first second)
  "Would the punctuation FIRST and SECOND, written with nothing between them,
be read as anything but the two of them?"
  (let ((key (cons first second)))
    (multiple-value-bind (known found) (gethash key *run-together*)
      (if found
          known
          (setf (gethash key *run-together*)
                (let ((toks (ignore-errors (tokenize (concatenate 'string first second)))))
                  (not (and toks
                            (= (length toks) 3)
                            (equal (tok-val (svref toks 0)) first)
                            (equal (tok-val (svref toks 1)) second)))))))))

(defun code-text (v from to)
  "The tokens of V from FROM to TO as one line of Rust."
  (with-output-to-string (out)
    (let ((before nil)                  ; the token before this one
          (role nil)                    ; what that one is there for: see THIS, below
          (operand nil)                 ; did it end something that an operator may follow?
          (depth 0)                     ; how many brackets are open
          (angles '())                  ; the depth at each `<` of type arguments that is open
          (bars '())                    ; and at each `|` that opened a closure's parameters
          (braces '()))                 ; for each `{` that is open: is it `a::{b, c}`?
      (flet ((punct (tok &rest vals)
               (and tok (eq (tok-kind tok) :punct) (member (tok-val tok) vals :test #'string=) t))
             (kw (tok &rest vals)
               (and tok (eq (tok-kind tok) :kw) (member (tok-val tok) vals :test #'string=) t))
             (ident-p (tok) (and tok (eq (tok-kind tok) :ident))))
        (loop for i from from below to
              do (let* ((tok (svref v i))
                        (this
                          ;; :PREFIX, an operator on what comes next; :BANG, of
                          ;; a macro call; :OPEN and :CLOSE, of type arguments,
                          ;; and :CLOSE-SET, which closes them in one token
                          ;; with the `=` after them; :BAR-OPEN, :BAR-CLOSE and
                          ;; :BARS, of a closure
                          (cond
                            ((not (eq (tok-kind tok) :punct)) nil)
                            ((punct tok "!")
                             (if (or (and operand (ident-p before)) (punct before "#")) :bang :prefix))
                            ((punct tok "&" "*" "-" "&&" "?") (if operand nil :prefix))
                            ;; (`$name:kind`, in a macro that a macro wrote)
                            ((and (punct tok ":") (>= (- i from) 2) (punct (svref v (- i 2)) "$")) :prefix)
                            ((punct tok "<")
                             (cond ((or (punct before "::") (kw before "impl" "for")) :open)
                                   ((ident-p before)
                                    (and (or (upper-case-p (char (tok-val before) 0))
                                             (and (>= (- i from) 2)
                                                  (kw (svref v (- i 2)) "fn" "struct" "enum" "trait" "type")))
                                         (type-arguments-close-p v i to)
                                         :open))
                                   ((not operand) :open)))
                            ((punct tok ">") (and angles (= (car angles) depth) :close))
                            ((punct tok ">>")
                             (and (cdr angles) (= (car angles) (cadr angles) depth) :close))
                            ((punct tok ">=") (and angles (= (car angles) depth) :close-set))
                            ((punct tok ">>=")
                             (and (cdr angles) (= (car angles) (cadr angles) depth) :close-set))
                            ((punct tok "|")
                             (cond ((and bars (= (car bars) depth)) :bar-close)
                                   ((not operand) :bar-open)))
                            ((punct tok "||") (if operand nil :bars))))
                        (space
                          (cond
                            ((null before) nil)
                            ((punct tok ")" "]" "," ";") nil)
                            ((punct before "(" "[") nil)
                            ((punct tok "}") (not (or (punct before "{") (car braces))))
                            ((punct before "{") (not (car braces)))
                            ((member role '(:prefix :bar-open :open)) nil)
                            ((eq role :bang) (not (punct tok "(" "[")))
                            ((or (punct before "." "$" "#") (punct tok ".")) nil)
                            ((punct before "::") nil)
                            ((punct tok "::") (not (or (member (tok-kind before) '(:ident :kw))
                                                       (eq role :close))))
                            ((punct tok ".." "..=" "...") (not operand))
                            ((punct before ".." "..=" "...")
                             (not (or (member (tok-kind tok) '(:ident :int :float :str :char :bytes :c-str :lifetime))
                                      (punct tok "(" "[" "-" "&" "*" "!"))))
                            ((member this '(:bang :close :close-set :bar-close)) nil)
                            ((punct tok "?") (not operand))
                            ((punct tok ":") nil)
                            ((eq this :open) (not (member (tok-kind before) '(:ident :kw))))
                            ((punct tok "(")
                             (not (or (ident-p before) (kw before "fn" "pub")
                                      (punct before ")" "]") (eq role :close))))
                            ((punct tok "[") (not (or (ident-p before) (punct before ")" "]"))))
                            (t t))))
                   (when (punct tok ")" "]" "}")
                     (decf depth)
                     (when (punct tok "}") (pop braces))
                     (loop while (and angles (> (car angles) depth)) do (pop angles))
                     (loop while (and bars (> (car bars) depth)) do (pop bars)))
                   ;; (`& &x` is not `&&x`: but `Vec<Vec<u8>>` closes twice either way)
                   (when (or space
                             (and before
                                  (eq (tok-kind before) :punct) (eq (tok-kind tok) :punct)
                                  (not (and (eq role :close) (eq this :close)))
                                  (run-together-p (tok-val before) (tok-val tok))))
                     (write-char #\Space out))
                   (let ((text (tok-text tok)))
                     (if (eq this :close-set)
                         (format out "~A =" (subseq text 0 (1- (length text))))
                         (write-string text out)))
                   (case this
                     (:open (push depth angles))
                     ((:close :close-set)
                      (pop angles)
                      (when (punct tok ">>" ">>=") (pop angles)))
                     (:bar-open (push depth bars))
                     (:bar-close (pop bars)))
                   (when (punct tok "(" "[" "{")
                     (when (punct tok "{") (push (punct before "::") braces))
                     (incf depth))
                   (setf operand (case (tok-kind tok)
                                   ((:ident :int :float :str :char :bytes :c-str) t)
                                   (:punct (or (punct tok ")" "]" "}")
                                               (eq this :close)
                                               (and (punct tok "?") (not (eq this :prefix)))))
                                   (t nil))
                         before tok
                         role this)))))))

;;; ------------------------------------------------------------------
;;; Lines

(defparameter *code-width* 60
  "How long what is in braces may be, and stay on the line that it is on.")

(defun code-lines (v)
  "The tokens of V as lines of Rust, the last first: each (indent . text)."
  (let ((lines '()))
    (labels ((punct (tok &rest vals)
               (and (eq (tok-kind tok) :punct) (member (tok-val tok) vals :test #'string=) t))
             (kw (tok &rest vals)
               (and (eq (tok-kind tok) :kw) (member (tok-val tok) vals :test #'string=) t))
             (say (indent text) (push (cons indent text) lines))
             (trees (from to test)
               ;; is TEST true of a tree between FROM and TO?
               (let ((i from))
                 (loop while (< i to)
                       do (let ((next (or (tree-end v i to) to)))
                            (when (funcall test i next) (return t))
                            (setf i next)))))
             (statements-p (from to)
               (trees from to (lambda (i next) (declare (ignore next)) (punct (svref v i) ";"))))
             (heads-p (from open)
               ;; do the braces at OPEN belong to what the line from FROM
               ;; begins with: an item, or a statement that is all block?
               (let ((i from))
                 (loop while (and (< (1+ i) open) (punct (svref v i) "#"))
                       do (setf i (or (tree-end v (if (punct (svref v (1+ i)) "!") (+ i 2) (1+ i)) open)
                                      open)))
                 (when (and (< i open) (kw (svref v i) "pub"))
                   (incf i)
                   (when (and (< i open) (punct (svref v i) "("))
                     (setf i (or (tree-end v i open) open))))
                 (let ((j i))
                   (loop while (and (< j open)
                                    (or (kw (svref v j) "const" "async" "unsafe" "extern")
                                        (eq (tok-kind (svref v j)) :str)))
                         do (incf j))
                   (or (and (< j open)
                            (kw (svref v j) "fn" "impl" "trait" "mod" "struct" "enum" "if" "while"
                                "for" "loop" "match" "else"))
                       ;; `unsafe { ... }`, `extern "C" { ... }`
                       (and (> j i) (= j open))))))
             (block-p (open close start)
               ;; are the braces from OPEN to before CLOSE set out on lines
               ;; of their own? START is where the line that they are on begins.
               (and (> (- close open) 2)
                    (or (heads-p start open)
                        (trees (1+ open) (1- close)
                               (lambda (i next)
                                 (or (punct (svref v i) ";" "=>")
                                     (and (punct (svref v i) "{") (block-p i next (1+ open))))))
                        (> (length (code-text v open close)) *code-width*))))
             (holds-block-p (open close)
               ;; is there a block among what the brackets from OPEN to
               ;; before CLOSE hold: `spawn(move || { ... })`?
               (trees (1+ open) (1- close)
                      (lambda (i next)
                        (let ((tok (svref v i)))
                          (cond ((punct tok "{")
                                 (or (> (length (code-text v i next)) *code-width*)
                                     (trees (1+ i) (1- next)
                                            (lambda (k next)
                                              (declare (ignore next))
                                              (punct (svref v k) ";" "=>")))))
                                ((punct tok "(" "[") (holds-block-p i next)))))))
             (lay (from to indent by-comma)
               (let ((start from) (i from)
                     (inside 0)         ; how many brackets the line is inside, that hold a block
                     (closed nil))      ; true if the line begins with the `}` of a block
                 (flet ((line (upto)
                          (let ((text (code-text v start upto)))
                            (cond ((and closed (plusp (length text)))
                                   (say indent (format nil "}~:[ ~;~]~A"
                                                       (punct (svref v start) ";" "," "." "?" ")" "]")
                                                       text)))
                                  (closed (say indent "}"))
                                  ((plusp (length text)) (say indent text))))
                          (setf start upto
                                closed nil)))
                   (loop while (< i to)
                         do (let* ((tok (svref v i))
                                   (next (or (tree-end v i to) to)))
                              (cond ((and (punct tok "(" "[") (holds-block-p i next))
                                     ;; (the line goes on into them)
                                     (incf inside)
                                     (setf next (1+ i)))
                                    ((punct tok ")" "]") (decf inside))
                                    ;; an attribute has the line to itself
                                    ((and (= i start) (not closed) (punct tok "#") (< (1+ i) to)
                                          (punct (svref v (1+ i)) "["))
                                     (setf next (or (tree-end v (1+ i) to) to))
                                     (line next))
                                    ((and (punct tok "{") (block-p i next start))
                                     (let ((head (code-text v start i)))
                                       (say indent (format nil "~:[~;} ~]~A~:[~; ~]{"
                                                           closed head (plusp (length head)))))
                                     (lay (1+ i) (1- next) (+ indent 4)
                                          (not (statements-p (1+ i) (1- next))))
                                     (setf start next
                                           closed t)
                                     ;; does the line go on after the `}`?
                                     (unless (and (< next to)
                                                  (or (kw (svref v next) "else" "as")
                                                      (punct (svref v next) ";" "," "." "?" ")" "]")))
                                       (line next)))
                                    ((plusp inside))
                                    ((punct tok ";") (line (1+ i)))
                                    ((and by-comma (punct tok ",")) (line (1+ i))))
                              (setf i next)))
                   (line to)))))
      (lay 0 (length v) 0 nil))
    lines))

(defun tokens-code (toks)
  "What a macro wrote, the tokens TOKS, as Rust."
  (format nil "~{~A~^~%~}"
          (loop for (indent . text) in (reverse (code-lines (written-tokens toks)))
                collect (concatenate 'string (make-string indent :initial-element #\Space) text))))

;;; ------------------------------------------------------------------
;;; One step, and all of them

(defun call-written (toks)
  "If the tokens TOKS are one call of a macro_rules! macro that is known
here, and nothing more than a `;` after it => what the macro writes for the
call: tokens. Else NIL."
  (let ((*toks* toks) (*pos* 0))
    (multiple-value-bind (k name-tok exported) (macro-call-ahead)
      (let* ((open (and k (1+ k)))
             (end (and k (tree-end toks open)))
             (macro (and end (find-macro (tok-val name-tok) exported))))
        (when (and macro
                   (not (rmacro-library macro))
                   (let ((rest (if (tok-is (svref toks end) :punct ";") (1+ end) end)))
                     (eq (tok-kind (svref toks (min rest (1- (length toks))))) :eof)))
          (expand-call macro name-tok toks open end))))))

(defun lisp-macro-call (tree)
  "If the syntax tree TREE is a call of a macro that Lisp defined => what that
macro returns for it, and true."
  (when (and (consp tree) (eq (car tree) :macro))
    (let ((expander (gethash (second tree) *rust-macros*)))
      (when expander
        (values (apply expander (third tree)) t)))))

(defun expansion-step (form)
  "One step for FORM: tokens, which are a vector; or what a macro that Lisp
defined returned, Rust in a string or a syntax tree. => what the macro that
FORM is a call of makes of it, and true; or NIL, if it is not a call of one."
  (etypecase form
    (string (call-with-tokens form (lambda () (expansion-step *toks*))))
    (vector
     (let ((written (call-written form)))
       (if written
           (values written t)
           ;; (a call of one that Lisp defined is known by its tree)
           (lisp-macro-call
            (ignore-errors
             (with-expansion (form)
               (let ((e (parse-expr)))
                 (and (tok-is (cur) :eof) e))))))))
    (list (lisp-macro-call form))))

(defun expansion-shown (form)
  (if (and (vectorp form) (not (stringp form)))
      (tokens-code form)
      form))

(defun expand-macro-call (source package all)
  "What RUST:MACROEXPAND-1 returns for SOURCE, or with ALL what RUST:MACROEXPAND does."
  (let ((*crate-package* (crate-package (crate-for package)))
        (*source-name* nil)
        (*source-file* nil)
        (*line-offset* 0)
        (*move-errors* :signal))
    (with-crate-macros
      (call-with-tokens source
        (lambda ()
          (multiple-value-bind (form expanded) (expansion-step *toks*)
            (cond ((not expanded) (values source nil))
                  (t (when all
                       (loop
                         (multiple-value-bind (next again) (expansion-step form)
                           (unless again (return))
                           (setf form next))))
                     (values (expansion-shown form) t)))))))))

(defun macro-call-name (source)
  "If the Rust in SOURCE is one call of a macro, by its looks, and nothing
more than a `;` after it => the name of the macro, and where it is said to be
from: see MACRO-CALL-AHEAD."
  (let ((toks (ignore-errors (tokenize source))))
    (when toks
      (let ((*toks* toks) (*pos* 0))
        (multiple-value-bind (k name-tok from) (macro-call-ahead)
          (let ((end (and k (tree-end toks (1+ k)))))
            (when (and end
                       (eq (tok-kind (svref toks (if (tok-is (svref toks end) :punct ";")
                                                     (1+ end)
                                                     end)))
                           :eof))
              (values (tok-val name-tok) from))))))))

(defun show-expansion (source all &optional (stream *standard-output*))
  "Print what RUST:MACROEXPAND-1 makes of SOURCE, or RUST:MACROEXPAND with
ALL: or why there is nothing to show."
  (multiple-value-bind (shown expanded) (expand-macro-call source *crate-package* all)
    (multiple-value-bind (name from) (macro-call-name source)
      (cond ((and expanded (stringp shown)) (format stream "~A~%" shown))
            (expanded
             (let ((*print-pretty* t) (*print-case* :downcase) (*print-right-margin* 90))
               (format stream "~S~%" shown)))
            ((null name) (format stream "that is not a call of a macro~%"))
            ((eq from t) (format stream "cannot find `~A` in the crate root~%" name))
            ((if from
                 (or (library-macro-p name from)
                     (and (string= from "std") (string= name "thread_local")))
                 (or (own-macro-p name) (string= name "thread_local")))
             (format stream "`~A!` is the compiler's own: `:expand` shows the Lisp that a call of it becomes~%"
                     name))
            (from (format stream "cannot find `~A` in `~A`~%" name from))
            (t (format stream "cannot find macro `~A` in this scope~%" name))))))

(defun macro-call-around (toks position)
  "The call of a macro among the tokens TOKS, those of a program's text, that
POSITION in that text is in: the innermost, if it is in several. => (values
the token of the macro's name, where the call starts in the text, where it
ends), or NIL."
  (let ((found nil) (n (length toks)))
    (dotimes (i (- n 2))
      (let ((tok (svref toks i)))
        (when (and (eq (tok-kind tok) :ident)
                   (tok-is (svref toks (1+ i)) :punct "!")
                   (plain-bracket-p (svref toks (+ i 2))))
          (let* ((end (tree-end toks (+ i 2)))
                 (start (if (and (>= i 2)
                                 (tok-is (svref toks (1- i)) :punct "::")
                                 (tok-is (svref toks (- i 2)) :ident "crate"))
                            (tok-pos (svref toks (- i 2)))
                            (tok-pos tok))))
            (when (and end
                       (<= start position (tok-end (svref toks (1- end))))
                       (or (null found) (> start (second found))))
              (setf found (list tok start (tok-end (svref toks (1- end))))))))))
    (values-list found)))

(defun expansion-at (source position &key name file all)
  "What the macro call around POSITION in SOURCE writes, where SOURCE is the
text of a whole program, as RUST:MACROEXPAND-1 shows it, or as
RUST:MACROEXPAND does with ALL. Nothing has to have been compiled, and
nothing is: the program is read, and the macros that are known where the
call stands are the ones that count. NAME and FILE are as for PROCESS.
=> (values the Rust, where the call starts in SOURCE, where it ends); or NIL
and what there is to say instead. What is wrong with the call is signalled."
  (multiple-value-bind (target start end) (macro-call-around (tokenize source) position)
    (unless target
      (return-from expansion-at (values nil "no macro is called here")))
    (let* ((written nil)
           (stopped nil)                ; what the program could not be read past
           (*expansion-watch*
             (lambda (name-tok toks)
               (when (if written
                         ;; (is this call all of what was last written?)
                         (and all
                              (let ((*toks* written) (*pos* 0))
                                (multiple-value-bind (k tok) (macro-call-ahead)
                                  (and k (eq tok name-tok)
                                       (let ((end (tree-end written (1+ k))))
                                         (and end
                                              (eq (tok-kind (svref written
                                                                   (if (tok-is (svref written end) :punct ";")
                                                                       (1+ end)
                                                                       end)))
                                                  :eof)))))))
                         (and (eq (tok-src name-tok) source)
                              (eql (tok-pos name-tok) (tok-pos target))))
                 (setf written toks))))
           ;; the program is read, and no more: what is wrong with a macro
           ;; or with a call is kept as it is found
           (wrong (let ((*source-name* name)
                        (*source-file* file)
                        (*line-offset* 0)
                        (*crate* (crate-for *crate-package*))
                        (*move-errors* (list nil))
                        (*warnings* '())
                        (*module-files* '())
                        (*files-ahead* '()))
                    (setf stopped (handler-case (progn (with-crate-macros (parse-repl-input source))
                                                       nil)
                                    (rust-compile-error (e) e)))
                    (reverse (car *move-errors*)))))
      (flet ((own-p ()
               (or (own-macro-p (tok-val target))
                   (member (tok-val target) '("thread_local") :test #'string=)))
             (here ()
               ;; the first thing that is wrong in the call itself
               (let ((last (find end (tokenize source) :key #'tok-end)))
                 (flet ((place (e) (list (compile-error-line e) (compile-error-col e)))
                        (before-p (a b)
                          (or (< (first a) (first b))
                              (and (= (first a) (first b)) (< (second a) (second b))))))
                   (first
                    (sort (remove-if-not
                           (lambda (e)
                             (let ((at (place e)))
                               (and (first at) (second at) last
                                    (equal (compile-error-source e) name)
                                    (not (before-p at (list (tok-line target) (tok-col target))))
                                    (not (before-p (list (tok-line last) (1+ (tok-col last))) at)))))
                           (append wrong (and stopped (list stopped))))
                          #'before-p :key #'place))))))
        (cond (written (values (tokens-code written) start end))
              ((own-p)
               (values nil (format nil "`~A!` is the compiler's own macro: it writes no Rust to show"
                                   (tok-val target))))
              ((here)
               (let ((e (here)))
                 (setf (compile-error-more e) nil)
                 (error e)))
              ;; (the program could not be read as far as the call, it may be)
              (stopped (error stopped))
              (t (values nil (format nil "nothing is written for this call of `~A!`: ~
                                          the program never makes it"
                                     (tok-val target)))))))))

(defun macroexpand-1 (source &key (package *crate-package*))
  "If the Rust in the string SOURCE is one call of a macro => what the macro
writes for it, and true: as Rust in a string for a macro_rules! macro, laid
out as it would be written; for a macro that Lisp defined, what its function
returned. Nothing is compiled. Else => SOURCE and NIL: as for a call of a
macro that is the compiler's own, like `println!`. A call that its macro has
no rule for signals RUST-COMPILE-ERROR, as it does when it is compiled."
  (expand-macro-call source package nil))

(defun macroexpand (source &key (package *crate-package*))
  "RUST:MACROEXPAND-1, and again for as long as what was written is itself
one call of a macro. The calls inside it are left as they are, as they are by
CL:MACROEXPAND."
  (expand-macro-call source package t))
