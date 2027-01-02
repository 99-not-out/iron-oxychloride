;;;; macros.lisp -- macro_rules!: tokens matched against rules, and written again
;;;;
;;;; A macro is expanded as the program is read. The tokens of a call are
;;;; matched against the macro's rules; the rule that matches writes new
;;;; tokens; and those are read where the call stood, as an expression, as
;;;; statements, as items, as a pattern or as a type. Nothing after the parser
;;;; ever sees a macro_rules! macro, only what it wrote.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Token trees
;;;
;;; The tokens are kept in a row, as the lexer made them. A tree is one
;;; token, or all that stands between a bracket and the one that closes it.
;;; What a macro matched as an expression, a type and so on is written into
;;; its expansion between two tokens of its own, :GROUP-OPEN and :GROUP-CLOSE,
;;; which are brackets that are not written: so `$e * 2` multiplies the whole
;;; of `1 + 2`, and another macro that is handed `$e` gets it as one tree.

(defun open-bracket-p (tok)
  (or (eq (tok-kind tok) :group-open)
      (and (eq (tok-kind tok) :punct)
           (member (tok-val tok) '("(" "[" "{") :test #'string=)
           t)))

(defun close-bracket-p (tok)
  (or (eq (tok-kind tok) :group-close)
      (and (eq (tok-kind tok) :punct)
           (member (tok-val tok) '(")" "]" "}") :test #'string=)
           t)))

(defun tree-end (toks start &optional (end (length toks)))
  "The index just past the tree that starts at START among TOKS, a vector of
tokens of which those before END count. NIL if a bracket is never closed."
  (if (not (open-bracket-p (svref toks start)))
      (1+ start)
      (let ((depth 0))
        (loop for i from start below end
              do (let ((tok (svref toks i)))
                   (cond ((open-bracket-p tok) (incf depth))
                         ((close-bracket-p tok)
                          (when (zerop (decf depth)) (return (1+ i))))))))))

;;; ------------------------------------------------------------------
;;; Tokens as text
;;;
;;; stringify! says its tokens again, and rustc's way of doing that is what
;;; is followed here, since programs print the result. Two tokens that were
;;; written with nothing between them are printed so. Otherwise there is a
;;; space between them, but for a few pairs that never have one: `f (x)` is
;;; `f(x)`, and nothing is pushed away from a comma. A macro's own tokens
;;; count as written apart, whatever its definition looks like. And a line
;;; that would be longer than 78 columns is broken, by the algorithm of
;;; Oppen's "Prettyprinting" (1980), as rustc's printer breaks it.

(defparameter *keywords-in-use*
  '("as" "break" "const" "continue" "crate" "else" "enum" "extern" "false" "fn" "for"
    "if" "impl" "in" "let" "loop" "match" "mod" "move" "mut" "pub" "ref" "return"
    "self" "Self" "static" "struct" "super" "trait" "true" "type" "unsafe" "use"
    "where" "while" "async" "await" "dyn")
  "The words that Rust has a use for, in the 2021 edition.")

(defparameter *reserved-words*
  (append *keywords-in-use*
          '("abstract" "become" "box" "do" "final" "macro" "override" "priv" "typeof"
            "unsized" "virtual" "yield" "try" "_"))
  "Those, and the words that Rust keeps for itself without one.")

(defun word-tok-p (tok) (member (tok-kind tok) '(:ident :kw)))

(defun keyword-lifetime-p (tok)
  "Is the lifetime TOK one that only Rust may name: 'static, '_, 'fn?"
  (member (tok-val tok) *reserved-words* :test #'string=))

(defun reserved-word-p (tok)
  "Is TOK a word that Rust keeps for itself? None is that is written `r#word`."
  (and (word-tok-p tok)
       (not (raw-word-p tok))
       (member (tok-val tok) *reserved-words* :test #'string=)
       t))

(defun path-word-p (tok)
  "May TOK be a name in a path: a word that is nobody's, or one of the four
that say where a path begins?"
  (and (word-tok-p tok)
       (or (not (reserved-word-p tok))
           (member (tok-val tok) '("self" "Self" "super" "crate") :test #'string=))
       t))

(defun punct-tree-p (toks i)
  "Is the tree at I one token of punctuation?"
  (let ((tok (svref toks i)))
    (and (eq (tok-kind tok) :punct) (not (open-bracket-p tok)))))

(defun space-between-p (toks i j)
  "Is there a space between the tree at I and the tree at J that comes next,
where the first was written apart from the second?"
  (let ((a (svref toks i)) (b (svref toks j)))
    (flet ((punct-is (tok &rest vals)
             (and (eq (tok-kind tok) :punct) (member (tok-val tok) vals :test #'string=))))
      (cond
        ;; `x.y`, `tup.0`
        ((and (punct-is a ".") (not (punct-tree-p toks j))) nil)
        ;; `foo,` and `x = 3;` and `x.y`
        ((and (punct-is b "," ";" ".") (not (punct-tree-p toks i))) nil)
        ;; `f(3)`, `fn(u8)`, `Self()`, `pub(crate)`: but `let (a, b)`
        ((and (word-tok-p a) (punct-is b "(") (not (fragment-tok-p a))
              (or (not (reserved-word-p a))
                  (member (tok-val a) '("fn" "Self" "pub") :test #'string=)))
         nil)
        ;; `println!`: but `if !x`
        ((and (word-tok-p a) (punct-is b "!") (not (fragment-tok-p a)) (not (reserved-word-p a))) nil)
        ;; `$x`
        ((and (punct-is a "$") (word-tok-p b)) nil)
        ;; `#[attr]`
        ((and (punct-is a "#") (punct-is b "[")) nil)
        (t t)))))

(defun fragment-tok-p (tok)
  "Is TOK a word that a macro matched as `$name:ident`? It is printed as any
other tree is, and not as a word that a bracket may lean on."
  (eq (tok-alone tok) :fragment))

(defun matched-lifetime-p (tok)
  "Is TOK a lifetime that a macro matched as `$name:lifetime`, and wrote?"
  (and (eq (tok-kind tok) :lifetime) (tok-site tok) t))

(defun tok-apart-p (tok) (and (tok-alone tok) t))

;;; What is to be printed, in a row: a string; (:break blank offset [text]),
;;; a place where the line may be broken, which is BLANK spaces if it is not,
;;; and has TEXT before the new line if it is; (:begin offset consistent), the
;;; start of a box; and :end, the end of one.

(defun print-row (toks start end)
  "The trees among TOKS from START to END as such a row, the last first."
  (let ((row '()))
    (labels ((say (x) (push x row))
             (trees (from to)
               (let ((i from))
                 (loop while (< i to)
                       do (let ((next (tree-end toks i to)))
                            (tree i next)
                            (when (and (< next to)
                                       (tok-apart-p (svref toks (1- next)))
                                       (space-between-p toks i next))
                              (say '(:break 1 0)))
                            (setf i next)))))
             (tree (from to)
               (let ((tok (svref toks from)))
                 (cond ((not (open-bracket-p tok)) (say (tok-text tok)))
                       ((and (eq (tok-kind tok) :punct) (string= (tok-val tok) "{"))
                        (let ((spaced (and (tok-apart-p tok) (< (1+ from) (1- to)))))
                          (say '(:begin 4 t))
                          (say "{")
                          (when spaced (say '(:break 1 0)))
                          (say '(:begin 0 nil))
                          (trees (1+ from) (1- to))
                          (say :end)
                          (when spaced (say '(:break 1 -4)))
                          (say "}")
                          (say :end)))
                       (t
                        (say (if (eq (tok-kind tok) :group-open) "" (tok-val tok)))
                        (say '(:begin 0 nil))
                        (trees (1+ from) (1- to))
                        (say :end)
                        (say (if (eq (tok-kind tok) :group-open) "" (tok-val (svref toks (1- to))))))))))
      (trees start end))
    row))

(defun row-sizes (row)
  "ROW as a vector, and a vector of the room that each thing in it needs: a
string its length; a box all that is in it; and a break its blank and what
follows it, up to the next place where the line could be broken instead."
  (let* ((row (coerce row 'simple-vector))
         (n (length row))
         (sizes (make-array n :initial-element 0))
         (stack '())                    ; what has no size yet, the latest first
         (total 1))
    (labels ((settle (depth)
               ;; (what a break settles: the break before it in its box, and
               ;; every box that has closed since, with the last break of each)
               (loop while stack
                     do (let* ((i (first stack)) (x (svref row i)))
                          (cond ((and (consp x) (eq (car x) :begin))
                                 (when (zerop depth) (return))
                                 (pop stack)
                                 (incf (svref sizes i) total)
                                 (decf depth))
                                ((eq x :end)
                                 (pop stack)
                                 (setf (svref sizes i) 1)
                                 (incf depth))
                                (t
                                 (pop stack)
                                 (incf (svref sizes i) total)
                                 (when (zerop depth) (return))))))))
      (dotimes (i n)
        (let ((x (svref row i)))
          (cond ((stringp x)
                 (setf (svref sizes i) (utf8-length x))
                 (incf total (svref sizes i)))
                ((eq x :end)
                 (setf (svref sizes i) -1)
                 (push i stack))
                ((eq (car x) :begin)
                 (setf (svref sizes i) (- total))
                 (push i stack))
                (t
                 (settle 0)
                 (setf (svref sizes i) (- total))
                 (push i stack)
                 (incf total (second x))))))
      (settle 0))
    (values row sizes)))

(defparameter *text-margin* 78 "How long a line of printed tokens may be.")

(defun print-row-string (row)
  "The text of ROW, broken into lines where it has to be."
  (multiple-value-bind (row sizes) (row-sizes (reverse row))
    (let ((space *text-margin*) (indent 0) (pending 0)
          (frames '()))                 ; each :fits, or (indent . consistent) of a box that is broken
      (with-output-to-string (out)
        (dotimes (i (length row))
          (let ((x (svref row i)) (size (svref sizes i)))
            (cond ((stringp x)
                   (dotimes (k pending) (write-char #\Space out))
                   (setf pending 0)
                   (write-string x out)
                   (decf space size))
                  ((eq x :end)
                   (let ((frame (pop frames)))
                     (when (consp frame) (setf indent (car frame)))))
                  ((eq (car x) :begin)
                   (cond ((> size space)
                          (push (cons indent (third x)) frames)
                          (incf indent (second x)))
                         (t (push :fits frames))))
                  (t
                   (let* ((frame (if frames (first frames) (cons 0 nil)))
                          (fits (cond ((eq frame :fits) t)
                                      ((cdr frame) nil)
                                      (t (<= size space)))))
                     (cond (fits
                            (incf pending (second x))
                            (decf space (second x)))
                           (t
                            (when (fourth x) (write-string (fourth x) out))
                            (write-char #\Newline out)
                            (setf pending (max 0 (+ indent (third x)))
                                  space (max (- *text-margin* pending) 60)))))))))))))

(defun tokens-string (toks start end)
  "What stringify! makes of the tokens among TOKS from START to END."
  (print-row-string (print-row toks start end)))

;;; ------------------------------------------------------------------
;;; An expression as text
;;;
;;; A failed `assert!(a==b)` says `assertion failed: a == b`. rustc prints
;;; there the expression that it read, and not the tokens that were written,
;;; so nothing is left of how they were spaced. Here the same is made from
;;; the tokens: which of them are operands and which are operators is told as
;;; a parser tells it, by what came before. Every expression is in a box, as
;;; it is in rustc's printer, and what is within it has the boxes and the
;;; places for a new line that rustc gives it, so that a line that is too
;;; long is broken where rustc breaks it. What a macro matched as an
;;; expression, and wrote, is in brackets where it binds less tightly than
;;; what is around it. What a macro is given is no expression to rustc, and
;;; is said as `stringify!` says it. A type or a pattern is spaced token by
;;; token, and no line is broken within one; an item in a block is spaced so
;;; too, where rustc gives it a line of its own.

(defparameter *operators-between*
  '(("=" 1 :right) ("+=" 1 :right) ("-=" 1 :right) ("*=" 1 :right) ("/=" 1 :right)
    ("%=" 1 :right) ("^=" 1 :right) ("&=" 1 :right) ("|=" 1 :right) ("<<=" 1 :right)
    (">>=" 1 :right)
    (".." 2 :none) ("..=" 2 :none)
    ("||" 3 :left) ("&&" 4 :left)
    ("==" 5 :none) ("!=" 5 :none) ("<" 5 :none) (">" 5 :none) ("<=" 5 :none) (">=" 5 :none)
    ("|" 6 :left) ("^" 7 :left) ("&" 8 :left) ("<<" 9 :left) (">>" 9 :left)
    ("+" 10 :left) ("-" 10 :left) ("*" 11 :left) ("/" 11 :left) ("%" 11 :left)
    ("as" 12 :left))
  "The operators that stand between two operands: each with how tightly it
binds, the tightest having the highest number, and the side that it goes with
in a row of its like. What stands in front of an operand binds tighter than
any (13), and what is asked of one after it tighter still (14).")

(defun expression-row (toks start end)
  "The expression that the tokens among TOKS from START to END are, as a row
for PRINT-ROW-STRING, the last first: spaced as rustc prints an expression
that it has read (see above)."
  (let ((row '()))
    (labels
        ((say (x) (push x row))
         (space () (say '(:break 1 0)))
         ;; (the box that rustc's printer has around every expression)
         (box () (say '(:begin 4 nil)))
         (end-box () (say :end))
         (text (i) (tok-text (svref toks i)))
         (kind (i) (tok-kind (svref toks i)))
         ;; (a token is known by how it was written: the parser may have made
         ;; two of a `>>`, which is still one here)
         (punct (i to &rest vals)
           (and (< i to) (eq (kind i) :punct)
                (or (null vals) (member (text i) vals :test #'string=))
                t))
         (word (i to &rest vals)
           (and (< i to) (member (kind i) '(:ident :kw))
                (or (null vals) (member (text i) vals :test #'string=))
                t))
         (lifetime (i to) (and (< i to) (eq (kind i) :lifetime)))
         (matched (i to) (and (< i to) (eq (kind i) :group-open)))
         (past (i to) (if (< i to) (or (tree-end toks i to) to) to))
         (angle-end (i to)
           ;; I is at the `<` of the types that a path is given: => the place
           ;; after the `>` that closes them
           (let ((depth 0) (j i))
             (loop while (< j to)
                   do (cond ((punct j to "<" "<-") (incf depth))
                            ((punct j to "<<") (incf depth 2))
                            ((punct j to ">") (decf depth))
                            ((punct j to ">>") (decf depth 2)))
                      (setf j (past j to))
                      (when (<= depth 0) (return)))
             j))
         (operand-at (i to)
           ;; can an operand end with what is at I? A `|` after it is then an
           ;; operator, and otherwise the start of what a closure takes
           (if (eq (kind i) :punct)
               (punct i to "?" "(" "[" "{")
               (not (word i to "return" "break" "move" "else" "if" "match" "while" "in"))))
         (top (from to &rest vals)
           ;; where the first of VALS is among the trees of [from, to): not
           ;; among the types that a path is given or that an `as` is to, and
           ;; not among what a closure takes
           (let ((i from) (operand nil))
             (loop while (< i to)
                   do (cond ((and (punct i to "::") (punct (1+ i) to "<" "<<" "<-"))
                             (setf i (angle-end (1+ i) to) operand t))
                            ((and (member (kind i) '(:punct :ident :kw))
                                  (member (text i) vals :test #'string=))
                             (return i))
                            ((and (not operand) (punct i to "|"))
                             (setf i (closure-body i to)))
                            ((word i to "as")
                             (setf i (type-end (1+ i) to) operand t))
                            (t (setf operand (operand-at i to)
                                     i (past i to)))))))
         (closure-body (i to)
           ;; I is at the `|` that opens what a closure takes: => the place
           ;; where its body starts, a block if it says what it gives
           (let* ((bar (top (1+ i) to "|"))
                  (j (if bar (1+ bar) (1+ i))))
             (if (punct j to "->")
                 (or (top j to "{") to)
                 j)))
         (split (from to sep)
           ;; the parts of [from, to) that SEP stands between, each (a . b):
           ;; and whether one stands after the last
           (let ((parts '()) (a from) (trailing nil))
             (loop
               (let ((at (top a to sep)))
                 (cond (at (push (cons a at) parts)
                           (setf a (1+ at) trailing t))
                       (t (when (< a to)
                            (push (cons a to) parts)
                            (setf trailing nil))
                          (return)))))
             (values (nreverse parts) trailing)))

         ;; ---- a type, or a pattern: token by token, and never broken

         (plain (from to)
           (let ((i from) (prev nil) (operand nil))
             (flet ((put (string role &optional operand-now)
                      (when (and prev
                                 (not (member role '(:sep :tight :leaning :close)))
                                 (not (member prev '(:tight :prefix :open))))
                        (say " "))
                      (say string)
                      (setf prev role operand operand-now)))
               (loop while (< i to)
                     do (let ((next (1+ i)))
                          (cond
                            ((matched i to)
                             (let ((end (past i to)))
                               (when (and prev (not (member prev '(:tight :prefix :open)))) (say " "))
                               (plain (1+ i) (1- end))
                               (setf prev :word operand t next end)))
                            ;; a macro, where a type or a pattern stands
                            ((and (word i to) (punct (1+ i) to "!")
                                  (punct (+ i 2) to "(" "[" "{"))
                             (put (text i) :word)
                             (setf next (past (+ i 2) to))
                             (macro-given (+ i 2) next)
                             (setf operand t))
                            ((punct i to "(" "[")
                             (let* ((end (past i to))
                                    (leaning (or operand
                                                 (and (> i from) (word (1- i) to "fn")))))
                               (multiple-value-bind (parts trailing) (split (1+ i) (1- end) ",")
                                 (put (text i) (if leaning :leaning :word))
                                 (loop for ((a . b) . more) on parts
                                       do (plain a b)
                                          (when more (say ", ")))
                                 ;; (one thing and a comma: a tuple of one)
                                 (when (and trailing (null (cdr parts)) (not leaning)
                                            (string= (text i) "("))
                                   (say ","))
                                 (say (text (1- end))))
                               (setf prev :word operand t next end)))
                            ((punct i to "{")
                             (let ((end (past i to)))
                               (multiple-value-bind (parts) (split (1+ i) (1- end) ",")
                                 (put (if parts "{ " "{") :word)
                                 (loop for ((a . b) . more) on parts
                                       do (plain a b)
                                          (when more (say ", ")))
                                 (say (if parts " }" "}")))
                               (setf prev :word operand t next end)))
                            ((or (word i to) (lifetime i to)
                                 (member (kind i) '(:int :float :str :char :bytes :c-str)))
                             (put (text i) :word
                                  (not (word i to "mut" "ref" "dyn" "impl" "const" "in" "for"
                                             "unsafe" "extern" "where" "fn"))))
                            ((punct i to "<" "<<")
                             (put (text i) (if (or operand (eq prev :tight)
                                                   (and (> i from) (word (1- i) to "for")))
                                               :leaning
                                               :word))
                             (setf prev :open))
                            ((punct i to ">" ">>") (put (text i) :close t))
                            ;; (a range that has no start is not held to what is before it)
                            ((punct i to ".." "..=" "...")
                             (put (text i) (if operand :tight :word))
                             (setf prev :tight))
                            ((punct i to "::" ".") (put (text i) :tight))
                            ((punct i to "," ";" ":") (put (text i) :sep))
                            ((punct i to "?") (put "?" (if operand :close :prefix) operand))
                            ((and (punct i to "&" "*" "-" "!" "&&") (not operand))
                             (put (text i) :word)
                             (setf prev :prefix))
                            (t (put (text i) :word)))
                          (setf i next))))))

         ;; ---- an expression: operands, and the operators between them

         (operator-at (i to)
           (and (< i to)
                (member (kind i) '(:punct :kw))
                (cdr (assoc (text i) *operators-between* :test #'string=))))
         (first-brace (from to)
           (or (top from to "{") to))
         (if-end (i to)
           ;; I is at an `if`: => the place after all that it is
           (let ((j (past (first-brace (1+ i) to) to)))
             (cond ((and (word j to "else") (word (1+ j) to "if")) (if-end (1+ j) to))
                   ((and (word j to "else") (punct (1+ j) to "{")) (past (1+ j) to))
                   (t j))))
         (path-end (j to no-struct)
           ;; J is past the first name of a path: => the place after the
           ;; path, with what a macro of that name is given, or the fields of
           ;; a struct of it
           (loop
             (cond ((and (punct j to "::") (punct (1+ j) to "<" "<<" "<-"))
                    (setf j (angle-end (1+ j) to)))
                   ((and (punct j to "::") (word (1+ j) to)) (incf j 2))
                   ((and (punct j to "!") (punct (1+ j) to "(" "[" "{"))
                    (return (past (1+ j) to)))
                   ((and (punct j to "{") (not no-struct)) (return (past j to)))
                   (t (return j)))))
         (primary-end (i to no-struct)
           (cond ((>= i to) to)
                 ((or (matched i to) (punct i to "(" "[" "{")) (past i to))
                 ;; a closure, and what else goes on to the end
                 ((or (punct i to "|" "||") (word i to "move" "return" "break" "continue" "let"))
                  to)
                 ((word i to "if") (if-end i to))
                 ((or (word i to "match" "while" "for")
                      (and (word i to "loop" "unsafe" "async" "const")
                           (or (punct (1+ i) to "{")
                               (and (word (1+ i) to "move") (punct (+ i 2) to "{")))))
                  (past (first-brace (1+ i) to) to))
                 ((and (lifetime i to) (punct (1+ i) to ":"))
                  (primary-end (+ i 2) to no-struct))
                 ((punct i to "<" "<<") (path-end (angle-end i to) to no-struct))
                 ((and (punct i to "::") (word (1+ i) to)) (path-end (+ i 2) to no-struct))
                 ((word i to) (path-end (1+ i) to no-struct))
                 (t (1+ i))))
         (step-end (j to)
           ;; what is asked of an operand at J, if anything is: => the place
           ;; after it, or NIL
           (cond ((punct j to "?") (1+ j))
                 ((punct j to "(" "[") (past j to))
                 ((and (punct j to ".") (< (1+ j) to))
                  (let ((k (+ j 2)))
                    (when (and (punct k to "::") (punct (1+ k) to "<" "<<" "<-"))
                      (setf k (angle-end (1+ k) to)))
                    (if (punct k to "(") (past k to) k)))))
         (prefix-end (i to)
           (let ((j i))
             (loop while (punct j to "-" "!" "*" "&" "&&")
                   do (incf j)
                      (when (and (punct (1- j) to "&" "&&") (word j to "mut")) (incf j)))
             j))
         (type-end (i to)
           ;; the place after the type at I, which an `as` is to
           (let ((j i))
             (loop while (or (punct j to "&" "*" "&&") (lifetime j to)
                             (word j to "mut" "const" "dyn" "impl"))
                   do (incf j))
             (cond ((>= j to) to)
                   ((or (matched j to) (punct j to "(" "[")) (past j to))
                   (t (when (punct j to "<" "<<") (setf j (angle-end j to)))
                      (loop
                        (cond ((word j to) (incf j))
                              ((punct j to "<" "<<") (setf j (angle-end j to)))
                              ((and (punct j to "::") (< (1+ j) to)) (incf j))
                              (t (return))))
                      (max j (min to (1+ i)))))))
         (items (from to no-struct)
           ;; => the operands of [from, to), each (:unit i j), and the
           ;; operators between them, each (:op i precedence side)
           (let ((i from) (found '()))
             (loop while (< i to)
                   do (let* ((last (first found))
                             (op (and last (eq (car last) :unit) (operator-at i to))))
                        (cond (op (push (list* :op i op) found)
                                  (incf i))
                              ((punct i to ".." "..=") ; a range with no start
                               (push (list :op i 2 :none) found)
                               (incf i))
                              (t (let ((j (if (and last (eq (car last) :op)
                                                   (string= (text (second last)) "as"))
                                              (type-end i to)
                                              (let ((p (prefix-end i to)))
                                                (loop with j = (primary-end p to no-struct)
                                                      for next = (step-end j to)
                                                      while next
                                                      do (setf j next)
                                                      finally (return j))))))
                                   (setf j (max j (1+ i)))
                                   (push (list :unit i j) found)
                                   (setf i j))))))
             (nreverse found)))
         (precedence (items)
           ;; how tightly what ITEMS are holds together
           (let ((ops (remove :unit items :key #'car)))
             (cond (ops (reduce #'min ops :key #'third))
                   ((cdr items) 0)
                   (t (destructuring-bind (i j) (cdr (first items))
                        (cond ((or (punct i j "|" "||")
                                   (word i j "move" "return" "break" "continue" "let"))
                               0)
                              ((punct i j "-" "!" "*" "&" "&&") 13)
                              (t 14)))))))
         (expr (from to &key (need 0) no-struct)
           ;; the expression that [from, to) is; in brackets, if it holds
           ;; together less tightly than NEED, which only what a macro matched
           ;; and wrote can
           (let* ((items (items from to no-struct))
                  (paren (and items (< (precedence items) need))))
             (when paren (say "("))
             (climb items (and no-struct (not paren)))
             (when paren (say ")"))))
         (climb (items no-struct)
           (let ((ops (remove :unit items :key #'car)))
             (cond ((null items))
                   ((null ops)
                    ;; (operands side by side: whatever that is, one after another)
                    (loop for (item . more) on items
                          do (unit item 0 no-struct)
                             (when more (space))))
                   (t
                    (let* ((lowest (reduce #'min ops :key #'third))
                           (side (fourth (find lowest ops :key #'third)))
                           (at (position-if (lambda (item)
                                              (and (eq (car item) :op) (= (third item) lowest)))
                                            items :from-end (not (eq side :right))))
                           (op (text (second (nth at items))))
                           (left (subseq items 0 at))
                           (right (subseq items (1+ at)))
                           (range (= lowest 2)))
                      (flet ((side (items need)
                               (cond ((null items))
                                     ((and (null (cdr items)) (eq (car (first items)) :unit))
                                      (unit (first items) need no-struct))
                                     (t (climb items no-struct)))))
                        (box)
                        (side left (cond (range 3)
                                         ((eq side :left) lowest)
                                         (t (+ lowest 1/2))))
                        (cond (range (say op))
                              (t (when left (space))
                                 (say op)
                                 (when right (space))))
                        (cond ((and (string= op "as") right (null (cdr right)))
                               (plain (second (first right)) (third (first right))))
                              (t (side right (cond (range 3)
                                                   ((eq side :right) lowest)
                                                   (t (+ lowest 1/2))))))
                        (end-box)))))))
         (unit (item need no-struct)
           ;; an operand, with what stands in front of it and what is asked
           ;; of it after: each of those is an expression, and has its box
           (destructuring-bind (from to) (cdr item)
             (let* ((p (prefix-end from to))
                    (q (primary-end p to no-struct))
                    (steps (loop with j = q
                                 for next = (step-end j to)
                                 while next
                                 count t
                                 do (setf j next)))
                    (prefixes 0))
               (loop with i = from
                     while (< i p)
                     do (dotimes (k (if (string= (text i) "&&") 2 1)) ; `&&x` is `& &x`
                          (box)
                          (incf prefixes))
                        (say (text i))
                        (incf i)
                        (when (word i p "mut") (say "mut ") (incf i)))
               (dotimes (k steps) (box))
               (primary p q (cond ((plusp steps) 14) ((plusp prefixes) 13) (t need)) no-struct)
               (let ((j q))
                 (loop while (< j to)
                       do (let ((next (or (step-end j to) to)))
                            (cond ((punct j to "?") (say "?"))
                                  ((punct j to "(") (listed-in j next))
                                  ((punct j to "[")
                                   (say "[") (expr (1+ j) (1- next)) (say "]"))
                                  ((punct j to ".")
                                   (say ".")
                                   (say (text (1+ j)))
                                   (let ((k (+ j 2)))
                                     (when (and (punct k next "::") (punct (1+ k) next "<" "<<" "<-"))
                                       (say "::")
                                       (let ((end (angle-end (1+ k) next)))
                                         (plain (1+ k) end)
                                         (setf k end)))
                                     (when (punct k next "(") (listed-in k next))))
                                  ;; (nothing that is known: as it is)
                                  (t (say " ") (plain j next)))
                            (when (step-end j to) (end-box))
                            (setf j next))))
               (dotimes (k prefixes) (end-box)))))
         (listed (parts)
           ;; expressions with commas between them, in a box of their own
           (say '(:begin 0 nil))
           (loop for ((a . b) . more) on parts
                 do (expr a b)
                    (when more (say ",") (space)))
           (say :end))
         (listed-in (i end)
           ;; what a call is given, in the brackets from I to END
           (say "(")
           (listed (split (1+ i) (1- end) ","))
           (say ")"))
         (primary (p q need no-struct)
           (cond ((>= p q))
                 ;; what a macro matched and wrote: an expression in itself
                 ((matched p q)
                  (if (member (tok-val (svref toks p)) '("ty" "pat" "pat_param" "path" "vis")
                              :test #'equal)
                      (plain (1+ p) (1- q))
                      (expr (1+ p) (1- q) :need need)))
                 (t (box)
                    (simple p q no-struct)
                    (end-box))))
         (simple (p q no-struct)
           (cond ((punct p q "(")
                  (multiple-value-bind (parts trailing) (split (1+ p) (1- q) ",")
                    (say "(")
                    (cond ((and parts (null (cdr parts)) (not trailing))
                           (expr (car (first parts)) (cdr (first parts))))
                          (t (listed parts)
                             (when (and parts (null (cdr parts))) (say ","))))
                    (say ")")))
                 ((punct p q "[")
                  (let ((halves (split (1+ p) (1- q) ";")))
                    (box)
                    (say "[")
                    (cond ((cdr halves) ; [0; 4]
                           (expr (car (first halves)) (cdr (first halves)))
                           (say ";")
                           (space)
                           (expr (car (second halves)) (cdr (second halves))))
                          (t (listed (split (1+ p) (1- q) ","))))
                    (say "]")
                    (end-box)))
                 ((punct p q "{") (braces nil p q))
                 ((punct p q "|" "||") (closure p q))
                 ((word p q "move")
                  (say "move")
                  (space)
                  (closure (1+ p) q))
                 ((word p q "return")
                  (say "return")
                  (when (< (1+ p) q) (say " ") (expr (1+ p) q)))
                 ((word p q "break" "continue")
                  (say (text p))
                  (let ((k (1+ p)))
                    (when (lifetime k q) (space) (say (text k)) (incf k))
                    (when (< k q) (space) (expr k q))))
                 ((word p q "let")      ; where a condition is: let PATTERN = EXPRESSION
                  (let ((eq (top (1+ p) q "=")))
                    (say "let ")
                    (plain (1+ p) (or eq q))
                    (when eq
                      (space) (say "=") (space)
                      (expr (1+ eq) q :no-struct no-struct))))
                 ((word p q "if") (conditional p q "if "))
                 ((word p q "match")
                  (let ((brace (first-brace (1+ p) q)))
                    (say '(:begin 0 t))
                    (say '(:begin 0 nil))
                    (say "match ")
                    (expr (1+ p) brace :no-struct t)
                    (space)
                    (say "{")
                    (say :end)
                    (arms brace (past brace q))
                    (say "}")
                    (say :end)))
                 ((word p q "while")
                  (let ((brace (first-brace (1+ p) q)))
                    (braces (lambda ()
                              (say "while ")
                              (expr (1+ p) brace :no-struct t)
                              (space))
                            brace (past brace q))))
                 ((word p q "for")
                  (let* ((brace (first-brace (1+ p) q))
                         (in (or (top (1+ p) brace "in") brace)))
                    (braces (lambda ()
                              (say "for ")
                              (plain (1+ p) in)
                              (space) (say "in") (space)
                              (expr (min brace (1+ in)) brace :no-struct t)
                              (space))
                            brace (past brace q))))
                 ((and (word p q "loop" "unsafe" "async" "const")
                       (or (punct (1+ p) q "{")
                           (and (word (1+ p) q "move") (punct (+ p 2) q "{"))))
                  (let ((brace (first-brace (1+ p) q)))
                    (braces (lambda ()
                              (loop for i from p below brace
                                    do (say (text i)) (say " ")))
                            brace (past brace q))))
                 ((and (lifetime p q) (punct (1+ p) q ":")) ; a label
                  (flet ((label () (say (text p)) (say ":") (space)))
                    (cond ((word (+ p 2) q "loop") ; (which is in the box of the `loop`)
                           (let ((brace (first-brace (+ p 2) q)))
                             (braces (lambda () (label) (say "loop ")) brace (past brace q))))
                          (t (label)
                             (simple (+ p 2) q no-struct)))))
                 (t (path p q))))
         (path (p q)
           (let ((k p))
             (when (punct k q "<" "<<") ; <T as Trait>::name
               (let ((end (angle-end k q)))
                 (plain k end)
                 (setf k end)))
             (loop while (< k q)
                   do (cond ((and (punct k q "::") (punct (1+ k) q "<" "<<" "<-"))
                             (say "::")
                             (let ((end (angle-end (1+ k) q)))
                               (plain (1+ k) end)
                               (setf k end)))
                            ((punct k q "::") (say "::") (incf k))
                            ((and (punct k q "!") (punct (1+ k) q "(" "[" "{"))
                             (macro-given (1+ k) q)
                             (setf k q))
                            ((punct k q "{") ; the fields of a struct
                             (fields k q)
                             (setf k q))
                            ((or (word k q) (lifetime k q)
                                 (member (kind k) '(:int :float :str :char :bytes :c-str)))
                             (say (text k))
                             (incf k))
                            ;; (nothing that is known: as it is)
                            (t (plain k q)
                               (setf k q))))))
         (macro-given (i end)
           ;; what a macro is given, in the brackets from I to END, after its
           ;; name: no expression to rustc, and said as it was written
           (flet ((given (from to)
                    (dolist (x (reverse (print-row toks from to))) (say x))))
             (cond ((not (punct i end "{"))
                    (say "!")
                    (given i end))
                   ((= (1+ i) (1- end)) (say "! {}"))
                   (t (say '(:begin 4 t))
                      (say "! {")
                      (space)
                      (say '(:begin 0 nil))
                      (given (1+ i) (1- end))
                      (say :end)
                      (say '(:break 1 -4))
                      (say "}")
                      (say :end)))))
         (fields (i end)
           ;; the fields of a struct, in the braces from I to END: where the
           ;; line is broken after the last, it has a comma
           (let ((parts (split (1+ i) (1- end) ",")))
             (cond ((null parts) (say " {}"))
                   (t (say " {")
                      (say '(:begin 0 t))
                      (space)
                      (loop for ((a . b) . more) on parts
                            do (let ((rest (punct a b "..")))
                                 (cond (rest ; ..base
                                        (say "..")
                                        (expr (1+ a) b))
                                       ((punct (1+ a) b ":")
                                        (say (text a))
                                        (say ": ")
                                        (expr (+ a 2) b))
                                       (t (expr a b)))
                                 (cond (more (say ",") (space))
                                       (rest (say '(:break 1 -4)))
                                       (t (say '(:break 1 -4 ","))))))
                      (say :end)
                      (say "}")))))
         (braces (head i end &optional (offset 0))
           ;; a block, in the braces from I to END, after what HEAD says: a
           ;; box whose lines are broken all or none, in which what is said
           ;; up to the brace is a box of its own
           (say (list :begin offset t))
           (say '(:begin 0 nil))
           (when head (funcall head))
           (say "{")
           (say :end)
           (statements (1+ i) (1- end))
           (say "}")
           (say :end))
         (statements (a to)
           ;; the statements of [a, to): each after a place where the line
           ;; may be broken, and one more such place after the last
           (let ((any nil))
             (loop while (< a to)
                   do (multiple-value-bind (b semi next) (statement-end a to)
                        (space)
                        (statement a b semi)
                        (setf any t a next)))
             (when any (say '(:break 1 -4)))))
         (macro-end (a to)
           ;; => the place after the call of a macro that starts at A, if one does
           (let ((j a))
             (loop while (and (word j to) (punct (1+ j) to "::") (word (+ j 2) to))
                   do (incf j 2))
             (and (word j to) (punct (1+ j) to "!") (punct (+ j 2) to "(" "[" "{")
                  (past (+ j 2) to))))
         (statement-end (a to)
           ;; => where the statement at A ends, whether a `;` ends it, and
           ;; where the next one starts. What ends with its block needs no
           ;; `;`, and no more does a macro that is called with braces.
           (let ((e (cond ((or (punct a to "{")
                               (word a to "if" "match" "while" "for" "loop" "unsafe")
                               (and (lifetime a to) (punct (1+ a) to ":")))
                           (primary-end a to nil))
                          (t (let ((m (macro-end a to)))
                               (and m (punct (1- m) to "}") m))))))
             (if (and e (< e to) (not (punct e to ";" "." "?")))
                 (values e nil e)
                 (let ((semi (top a to ";")))
                   (if semi
                       (values semi t (1+ semi))
                       (values to nil to))))))
         (statement (a b semi)
           (cond ((and (eql (macro-end a b) b)
                       (or semi (punct (1- b) b "}")))
                  ;; (a statement to rustc, and no expression: it has no box)
                  (path a b)
                  (when semi (say ";")))
                 ((word a b "let")
                  (let* ((eq (top (1+ a) b "=" ">=" ">>="))
                         (colon (top (1+ a) (or eq b) ":"))
                         ;; (the `else` of an `if` comes after a brace, and this one never)
                         (else (and eq
                                    (loop for e = (top (1+ eq) b "else") then (top (1+ e) b "else")
                                          while e
                                          unless (punct (1- e) b "}") return e))))
                    (box)
                    (say "let ")
                    (box)
                    (plain (1+ a) (or colon eq b))
                    (when colon
                      (say ":")
                      (space)
                      (plain (1+ colon) (or eq b))
                      ;; (what closes the type, where it was written against the `=`)
                      (when (and eq (not (punct eq b "=")))
                        (say (string-right-trim "=" (text eq)))))
                    (end-box)
                    (when eq
                      (say " =")
                      (space)
                      (expr (1+ eq) (or else b))
                      (when (and else (punct (1+ else) b "{"))
                        (braces (lambda () (say " else ")) (1+ else) (past (1+ else) b) 4)))
                    (when semi (say ";"))
                    (end-box)))
                 (t (expr a b)
                    (when semi (say ";")))))
         (closure (p q)
           ;; a closure, at the bar that opens what it takes
           (let ((k (1+ p)))
             (unless (punct p q "||")
               (let ((bar (or (top (1+ p) q "|") q)))
                 (say "|")
                 (say '(:begin 0 nil))
                 (loop for ((a . b) . more) on (split (1+ p) bar ",")
                       do (plain a b)
                          (when more (say ",") (space)))
                 (say :end)
                 (say "|")
                 (setf k (min q (1+ bar)))))
             (when (punct p q "||") (say "||"))
             (when (punct k q "->")     ; and then its body is a block
               (let ((brace (first-brace k q)))
                 (space)
                 (box)
                 (say "->")
                 (space)
                 (plain (1+ k) brace)
                 (end-box)
                 (setf k brace)))
             (when (< k q)
               (space)
               (expr k q))))
         (conditional (p q lead)
           ;; an `if` at P, after LEAD, with every `else` that it has
           (let* ((brace (first-brace (1+ p) q))
                  (after (past brace q)))
             (braces (lambda ()
                       (say lead)
                       (expr (1+ p) brace :no-struct t)
                       (space))
                     brace after)
             (when (word after q "else")
               (cond ((word (1+ after) q "if") (conditional (1+ after) q " else if "))
                     ((punct (1+ after) q "{")
                      (braces (lambda () (say " else ")) (1+ after) (past (1+ after) q)))))))
         (arms (i end)
           ;; the arms of a `match`, in the braces from I to END: one that is
           ;; no block has a comma after it, the last too
           (let ((a (1+ i)) (to (1- end)) (any nil))
             (loop while (< a to)
                   do (let* ((arrow (or (top a to "=>") to))
                             (guard (top a arrow "if"))
                             (body (min to (1+ arrow)))
                             (brace (cond ((punct body to "{") body)
                                          ((and (word body to "unsafe") (punct (1+ body) to "{"))
                                           (1+ body))))
                             (block-end (and brace (past brace to))))
                        (setf any t)
                        (space)
                        (say '(:begin 4 t))
                        (say '(:begin 0 nil))
                        (plain a (or guard arrow))
                        (space)
                        (when guard
                          (say "if")
                          (space)
                          (expr (1+ guard) arrow)
                          (space))
                        (say "=>")
                        (space)
                        (cond ((and block-end (not (punct block-end to "." "?")))
                               (when (< body brace) (say "unsafe") (space))
                               (say "{")
                               (say :end)
                               (statements (1+ brace) (1- block-end))
                               (say "}")
                               (when (< body brace) (say ","))
                               (setf a (if (punct block-end to ",") (1+ block-end) block-end)))
                              (t (let ((comma (or (top body to ",") to)))
                                   (say :end)
                                   (expr body comma)
                                   (say ",")
                                   (setf a (min to (1+ comma))))))
                        (say :end)))
             (when any (say '(:break 1 -4))))))
      (expr start end))
    row))

(defun expression-string (toks start end)
  "The expression that the tokens among TOKS from START to END are, as rustc
prints an expression that it has read: which is how a failed `assert!` says
what it was to hold. (It is words for a message and nothing else: should the
tokens be something that is not known here, they are said as `stringify!`
says them, and the program is compiled all the same.)"
  (handler-case (print-row-string (expression-row toks start end))
    (error () (tokens-string toks start end))))

(defun token-descr (tok)
  "TOK as rustc names a token in what it says of one: `x`, keyword `fn`. What
a macro matched as a name or as a lifetime, and wrote, it calls that: a
keyword is a keyword all the same."
  (case (tok-kind tok)
    (:eof "`<eof>`")
    ((:group-open :group-close) (describe-tok tok))
    (t (let ((text (tok-text tok)))
         (cond ((matched-lifetime-p tok) (format nil "lifetime `~A`" text))
               ((not (word-tok-p tok)) (format nil "`~A`" text))
               ((string= text "_") "reserved identifier `_`")
               ((member text *keywords-in-use* :test #'string=) (format nil "keyword `~A`" text))
               ((reserved-word-p tok) (format nil "reserved keyword `~A`" text))
               ((fragment-tok-p tok) (format nil "identifier `~A`" text))
               (t (format nil "`~A`" text)))))))

;;; ------------------------------------------------------------------
;;; Macros, their rules, and their expansions

(defstruct (rmacro (:constructor make-rmacro (name rules tok &aux (crate *crate*)))
                   (:constructor make-library-macro (name library &aux (crate *crate*))))
  name                                  ; "wheel"
  (home (reverse *module-names*))       ; the names of the module that it is defined in
  crate                                 ; the CRATE that it is written in: what `$crate` is in it
  rules                                 ; its RULEs, in order; :INVALID if it was defined wrongly;
                                        ; :BY-CONDITION of `cfg_select!`, which has none
  tok                                   ; the token of its name, where it is defined
  export                                ; #[macro_export] stands on it: T, or :WRITTEN if a macro wrote it
  prompt                                ; it was defined at the prompt, among the prompt's variables
  library                               ; "println", of a name that a `use` gave to the library's own
  ;; of a procedural one (see proc-macros.lisp): :DERIVE or :ATTRIBUTE, and NIL
  ;; of one that is called as `name!(..)`; and the name of its function
  kind function)

(defun macro-called (name macros &optional kind)
  "The first of MACROS that is called NAME and is of KIND: see RMACRO-KIND."
  (find-if (lambda (macro) (and (eq (rmacro-kind macro) kind) (string= (rmacro-name macro) name)))
           macros))

(defun library-macro-meant (macro)
  "The name that the library has for MACRO, where a `use` of one of the
library's made that: \"println\"."
  (rmacro-library macro))

(defmethod print-object ((macro rmacro) stream)
  (print-unreadable-object (macro stream :type t :identity t)
    (format stream "~A!" (rmacro-name macro))))

(defstruct (rule (:constructor make-rule (locs names rhs)))
  locs                                  ; what it matches: see COMPILE-MATCHER
  names                                 ; its variables, in the order of their numbers: each (name kind depth)
  rhs)                                  ; what it writes: see PARSE-TRANSCRIBER

(defstruct (expansion (:constructor make-expansion (macro call)))
  "One call of a macro. The tokens that the macro itself wrote for it are
marked with it (see TOK-CTX): that is what keeps the names in them apart from
the same names written anywhere else."
  macro                                 ; the RMACRO
  call)                                 ; the token of its name in the call

(defmethod print-object ((expansion expansion) stream)
  (print-unreadable-object (expansion stream :type t :identity t)
    (format stream "~A!" (rmacro-name (expansion-macro expansion)))))

;;; A macro of another crate's (docs/adr/0029). What a crate exports, and what
;;; a `pub use` in it hands on, another crate calls by a path, `plank::weigh!`,
;;; or by the name that a `use` brought in. A macro is found while the program
;;; is read, before the modules are there to be walked through: so a path to
;;; one is gone by as far as the crate that it starts at, and no further.

(defun crate-asked-for (name)
  "The crate that NAME, the first name of a path, means where it means one
that this crate depends on, or is the `$crate` of a macro of another's."
  (declare (notinline crate-externs))
  (cond ((macro-crate-name-p name) (macro-crate-named name))
        (*crate* (cdr (assoc name (crate-externs *crate*) :test #'equal)))))

(defun macro-crate-name (crate)
  "What `$crate` becomes in what a macro of CRATE writes in another crate: a
name that no program can write, which WALK-PATH knows for that crate."
  (declare (notinline crate-package))
  (format nil "$crate{~A}" (package-name (crate-package crate))))

(defun macro-crate-name-p (name)
  (and (> (length name) 7) (string= "$crate{" name :end2 7)))

(defun macro-crate-named (name)
  "The crate whose MACRO-CRATE-NAME is NAME."
  (declare (notinline crate-for))
  (crate-for (subseq name 7 (1- (length name)))))

(defun macros-given-by (crate)
  "The macros that CRATE has for other crates: those that it exports, and
those of others that it hands on."
  (declare (notinline crate-macro-exports crate-macros-handed-on))
  (append (crate-macro-exports crate) (crate-macros-handed-on crate)))

(defun path-from-the-crate (path)
  "PATH, which may start with `self` or `super`, as it is from the root of the
crate: `super`, in a module that is there, is `crate`. Where the parser is says
which module that is (*MODULE-NAMES*)."
  (let ((home *module-names*) (rest path))
    (when (equal (first rest) "self") (pop rest))
    (loop while (and home (equal (first rest) "super")) do (pop rest) (pop home))
    (if (or (eq rest path) (equal (first rest) "super"))
        path
        (cons "crate" (append (reverse home) rest)))))

(defun macro-item (path name)
  "The item of *MACRO-ITEMS* that the path PATH leads to, by the name NAME: the
one that is in the module that PATH is the path of. Where none is, as where
PATH goes by what a `use` has called a module, it is the one that comes
nearest; and the second value is true if another comes as near."
  (let* ((absolute (equal (first path) "crate"))
         (wanted (if absolute (rest path) (append (reverse *module-names*) path)))
         (best nil) (score -1) (unsure nil))
    (flet ((score (home)
             (cond ((equal home wanted) 1000)
                   ((and (not absolute) (equal home path)) 999)
                   ;; (`tools::weigh!`, after a `use crate::yard::tools;`)
                   ((and (not absolute) (<= (length path) (length home))
                         (equal (last home (length path)) path))
                    500)
                   (t (or (mismatch home wanted :test #'equal) 0)))))
      (dolist (item *macro-items* (values best unsure))
        (when (and (string= (first item) name) (atom (second item)))
          (let ((its (score (third item))))
            (cond ((> its score) (setf best item score its unsure nil))
                  ((and (= its score) (not (equal (third item) (third best)))) (setf unsure t)))))))))

(defun macro-of-item (item kind)
  "The macro of KIND that ITEM, of *MACRO-ITEMS*, is: of those that have its
name, the one that is defined in its module, or else in the nearest around it."
  (destructuring-bind (made home) (rest item)
    (if (rmacro-p made)
        (and (eq (rmacro-kind made) kind) made)
        (let ((best nil) (score -1))
          (flet ((consider (place macro)
                   (let ((its (if (eql (or (mismatch place home :test #'equal) (length place))
                                       (length place))
                                  (1+ (length place))
                                  0)))
                     (when (> its score) (setf best macro score its)))))
            (dolist (macro *macros-defined*)
              (when (and (eq (rmacro-kind macro) kind) (string= (rmacro-name macro) made))
                (consider (rmacro-home macro) macro)))
            (loop for (name place function) in *macros-ahead*
                  do (when (string= name made) (consider place function))))
          (if (functionp best) (funcall best) best)))))

(defun macro-by-path (path name &optional kind)
  "The macro NAME, of KIND, by a path, of which PATH is the names before it: one that a
crate gives which the path starts at; or one of this crate's own, if it is
exported, or if a `use` made an item of it. The second value is true of an
item where another is as likely (see MACRO-ITEM)."
  (let* ((path (path-from-the-crate path)) (crate (crate-asked-for (first path))))
    (flet ((named (macros) (macro-called name macros kind)))
      (if crate
          (or (named (macros-given-by crate))
              ;; (`hull::plank::weigh!`, after a `pub extern crate plank;`)
              (and (cdr path)
                   (loop for other in (crates-in-sight crate)
                           thereis (named (macros-given-by other)))))
          (multiple-value-bind (item unsure)
              (and (not (library-root-p (first path))) (macro-item path name))
            (let ((macro (and item (macro-of-item item kind))) (led (led-to-by-use path)))
              (cond (macro (values macro unsure))
                    (led (macro-by-path led name kind))
                    ((equal path '("crate")) (named *macro-exports*)))))))))

(defun led-to-by-use (path)
  "Where PATH starts with a name that a `use` in this module has given to
another crate, or to something in one, the path that leads there: of
`cordage::coil!`, after a `use hull::cordage;`. NIL where none has."
  (loop for (name leads home) in *macro-items*
        when (and (consp leads) (equal name (first path)) (equal home (reverse *module-names*)))
          return (append leads (rest path))))

(defun macros-brought (segs)
  "The macros that SEGS, the path of a `use`, names: one of each kind may have
the name. One of the library's has nothing in it but its name there."
  (let* ((name (car (last segs)))
         (from (macro-from (butlast segs) name)))
    (flet ((by (path)
             (loop for kind in '(nil :derive :attribute)
                   for macro = (macro-by-path path name kind)
                   when macro collect macro)))
      (cond ((null (cdr segs)) '())
            ((or (null from) (and (stringp from) (library-macro-p name from)))
             (list (make-library-macro name name)))
            ((consp from) (by from))
            ((eq from t) (by '("crate")))))))

(defun bring-macros-in (imports pub)
  "IMPORTS are what a `use` brings in, each (path alias glob): have the macros
among that called by the names that it gives them, from here on. PUB is :PUB
where it hands them on."
  (loop for (segs alias glob) in imports
        do (flet ((bring (macro)
                    (when (eq pub :pub) (push macro *macros-handed-on*)))
                  (at-hand (name)
                    ;; `use _weigh as weigh;`: one that is called by its name here
                    (let ((macro (find-macro name)))
                      (and macro (list macro)))))
             (when (and (not glob) (crate-asked-for (first segs)))
               ;; (see LED-TO-BY-USE; `use hull::cordage::{self};` is of `cordage`)
               (let ((leads (if (equal (last segs) '("self")) (butlast segs) segs)))
                 (push (list (or alias (car (last leads))) leads (reverse *module-names*))
                       *macro-items*)))
             (if glob
                 (let ((crate (crate-asked-for (first segs))))
                   (when crate
                     (let ((macros (macros-given-by crate)))
                       (setf *macros-by-glob* (append macros *macros-by-glob*))
                       (mapc #'bring macros))))
                 (dolist (macro (if (cdr segs) (macros-brought segs) (at-hand (first segs))))
                   (let ((called (or alias (car (last segs)))))
                     ;; (which may have been made an item by another name)
                     (unless (equal called (rmacro-name macro))
                       (setf macro (copy-rmacro macro)
                             (rmacro-name macro) called))
                     ;; (it is an item by this; and where a macro wrote the `use`,
                     ;; or it has a path, NOTE-EXPORTED-MACROS knows nothing of it)
                     (push (list called macro (reverse *module-names*)) *macro-items*)
                     ;; (one of the library's that keeps its name has that
                     ;; everywhere; and a path leads to it from here on)
                     (when (not (equal (rmacro-name macro) (rmacro-library macro)))
                       (push macro *macro-scope*))
                     (when (or (rmacro-library macro) (rmacro-function macro))
                       (push macro *macros-defined*))
                     (bring macro)))))))

(defun which-macro-is-not-told (at from name)
  "The call at the token AT, of the macro NAME by the path FROM, goes by what a
`use` has called a module, and more than one module has a macro of that name."
  (rust-error at "which macro `~{~A::~}~A!` is cannot be told here, where a `use` has given a module ~
                  another name: call it by the path of the module itself" from name))

(defun macro-in-scope (name &optional from at)
  "The macro_rules! macro that NAME names where the parser is, if one does.
With FROM, where the name is said to be from (see MACRO-CALL-AHEAD): the
one that `crate::NAME` names, or that another path does; and none, if it is
said to be the standard library's, whose macros no program's are. AT is the token that a call of it
starts at, if this is asked in order to call it: one that a macro wrote is
not to be called by the crate's path, and that is said there. It is called
all the same, as rustc calls it."
  (flet ((named (macros) (macro-called name macros)))
    (cond ((null from)
           (or (named *macro-scope*)
               (and (zerop *module-depth*) (named *macro-exports*))
               (named *macros-by-glob*)))
          ((consp from)
           (multiple-value-bind (macro unsure) (macro-by-path from name)
             (when (and macro unsure at)
               (which-macro-is-not-told at from name))
             macro))
          ((eq from t)
           (let ((macro (named *macro-exports*)))
             (when (and macro at (eq (rmacro-export macro) :written))
               (keep-move-errors
                (list (token-error at (format nil "macro-expanded `macro_export` macros from the ~
                                                   current crate cannot be referred to by absolute paths")))))
             ;; (or one that is an item of the crate itself by a `use`)
             (or macro (macro-by-path '("crate") name)))))))

(defun find-macro (name &optional from at)
  "The macro that NAME names where the parser is, if it is one whose call is read
as what the macro writes: see MACRO-IN-SCOPE. `cfg_select!` is such a one, where
no macro of the program's has the name."
  (let ((macro (macro-in-scope name from at)))
    (if (if macro
            (equal (rmacro-library macro) "cfg_select")
            (and (string= name "cfg_select")
                 (or (null from) (and (stringp from) (library-macro-p name from)))))
        (make-rmacro name :by-condition nil)
        macro)))

(defun call-site (tok)
  "The token that says where TOK is, to a program that asks while it runs:
TOK itself, unless a macro wrote it; and then the name in the call of that
macro, or of the macro that wrote that call, and so on out to the program's
own text."
  (loop while (tok-ctx tok)
        do (setf tok (expansion-call (car (last (tok-ctx tok))))))
  tok)

(defun call-notes (tok)
  "What there is to say of how the token TOK came to be where it is, if a
macro wrote it: a note for the call of that macro, one for the call of the
macro that wrote that call, and so on out to the program's own text. They are
as COMPILE-ERROR takes them, in the text that it reads. The same mistake in
what a macro writes is one mistake for each call of the macro, as it is for
rustc: and this is what tells them apart."
  (let ((calls (loop while (tok-ctx tok)
                     do (setf tok (expansion-call (car (last (tok-ctx tok)))))
                     collect tok)))
    (flet ((note (call)
             ;; (the call may be in another text than the macro is: in the
             ;; file that the macro's is a module of, or in a later line at
             ;; the prompt)
             (let ((elsewhere (foreign-source call)))
               (if elsewhere
                   (list (format nil "in this macro invocation~@[, in ~A~]" (second elsewhere))
                         (+ (tok-line call) (third elsewhere)) (tok-col call)
                         (let ((*source-text* (first elsewhere)))
                           (source-line (tok-line call))))
                   (list "in this macro invocation" (tok-line call) (tok-col call))))))
      ;; (a macro that calls itself may be a long way in, and all its calls
      ;; of itself are at one place: so no more than three calls are shown,
      ;; and none twice)
      (let ((notes (mapcar #'note calls)))
        (if (or (> (length notes) 3)
                (and (cdr notes) (equal (first notes) (second notes))))
            (list (first notes)
                  (list (format nil "~D more macro invocation~:P ~:*~[are~;is~:;are~] ~
                                     between that one and this:"
                                (- (length notes) 2)))
                  (car (last notes)))
            notes)))))

(defun mark-call-site (tok node)
  "NODE is at TOK. => NODE."
  (when (tok-ctx tok)
    (let ((site (call-site tok)))
      (setf (gethash node *call-sites*) (cons (tok-line site) (tok-col site)))))
  node)

;;; ------------------------------------------------------------------
;;; What is wrong with a macro, or with a call of one
;;;
;;; A mistake in a macro or in a call is said with the others that are found
;;; in the program, and the compiler goes on: nothing is written where the
;;; call stood, and nothing more is said of that. But rustc stops when it has
;;; read a program in which a call matched no rule of its macro, and says
;;; nothing of what it has not looked at by then: the names that mean
;;; nothing, the types that do not fit. So that is what is done here too.

(defvar *found-reading* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "An error that was found in a macro, or in a call of one, as the program
was read -> :STOP, if the compiler is to stop once the program has been read,
with only such errors said; :GOES-ON, if not.")

(defun found-reading (e) (values (gethash e *found-reading*)))

(defun keep-expansion-error (e)
  "E was signalled as a macro was defined or called: it is said with the rest
that is wrong with the program."
  (when (compile-error-incomplete-p e) (error e))
  (unless (found-reading e) (setf (gethash e *found-reading*) :goes-on))
  (keep-move-errors (list e)))

(defun matching-error (tok fmt &rest args)
  "Signal, at the token TOK, that a call matches no rule of its macro."
  (let ((e (token-error (tok-place tok) (apply #'format nil fmt args))))
    (setf (gethash e *found-reading*) :stop)
    (error e)))

;;; ------------------------------------------------------------------
;;; Defining a macro

(defparameter *fragment-kinds*
  '("block" "expr" "expr_2021" "ident" "item" "lifetime" "literal" "meta"
    "pat" "pat_param" "path" "stmt" "tt" "ty" "vis"))

(defun plain-bracket-p (tok)
  (and (eq (tok-kind tok) :punct)
       (member (tok-val tok) '("(" "[" "{") :test #'string=)
       t))

(defvar *inner-macros-local* nil
  "True while a macro is defined that says `#[macro_export(local_inner_macros)]`:
each macro that it calls by a name alone is its own crate's, as if `$crate::`
stood before the name.")

(defun inner-macros-local-p (attrs)
  "Does `#[macro_export(local_inner_macros)]` stand among ATTRS?"
  (and (member "local_inner_macros" (rest (attr-named attrs "macro_export")) :test #'equal) t))

(defun parse-macro-rules (attrs)
  "macro_rules! name { (pattern) => { what to write }; ... }, with the cursor
at `macro_rules`. From here on the macro can be called by its name, to the end
of the block or the module that this is in. => the RMACRO; NIL if the parser
is only skimming."
  (let ((start (next)))
    (expect-punct "!")
    (let* ((name-tok (cur))
           (name (if (word-tok-p name-tok)
                     (tok-val (next))
                     (rust-error name-tok "expected identifier, found ~A" (token-descr name-tok))))
           (open *pos*)
           (end (and (plain-bracket-p (cur)) (tree-end *toks* open))))
      (unless end
        (if (plain-bracket-p (cur))
            (rust-error (la (length *toks*)) "this file contains an unclosed delimiter")
            (rust-error (cur) "expected one of `!`, `(`, `[`, or `{`, found ~A" (token-descr (cur)))))
      (setf *pos* (min end (1- (length *toks*))))
      (unless (tok-is (svref *toks* open) :punct "{") (accept-punct ";"))
      (unless *skim*
        ;; (one that is exported was found before the program was read: see
        ;; NOTE-EXPORTED-MACROS)
        (let ((macro (or (find name-tok *macro-exports* :key #'rmacro-tok)
                         (let ((*inner-macros-local* (inner-macros-local-p attrs)))
                           (define-macro name name-tok *toks* open end start)))))
          (setf (rmacro-prompt macro) *at-prompt*)
          (push macro *macro-scope*)
          (push macro *macros-defined*)
          ;; One that was not found then is one that a macro wrote. It is
          ;; among the crate's own names from here on, but Rust will not have
          ;; it called by the crate's path: see FIND-MACRO.
          (when (and (attr-named attrs "macro_export") (not (rmacro-export macro)))
            (setf (rmacro-export macro) :written)
            (push macro *macro-exports*))
          macro)))))

;;; What can be wrong with the rules of a macro is of two sorts, for rustc.
;;; A kind that there is none of, a repetition that does not say how many
;;; times, a `$` before what is no name: of each of these it says what is
;;; wrong, and then makes of it what it can -- a `tt`, any number of times, a
;;; name of its own -- so that the macro is there, and its calls are looked
;;; at. After the rest it makes nothing of the macro: a variable that cannot
;;; be told from what follows it, one name for two things, a rule with a part
;;; that is in no brackets, or with a part missing. A call of such a macro
;;; says nothing, and writes nothing. Both sorts are noted here as they are
;;; found, with DEFINITION-ERROR and REFUSE-DEFINITION, and the rules are
;;; read on, so that all that rustc says of a macro is said.

(defvar *definition-errors* '()
  "What has been found wrong with the rules of the macro that is being
defined, the last of it first.")

(defvar *definition-refused* nil
  "True once something is wrong with the macro that is being defined that
nothing is made of the macro after.")

(defun definition-error (tok fmt &rest args)
  "Note what is wrong, at the token TOK, with the rules of the macro that is
being defined, and go on reading them. => NIL."
  (push (token-error (tok-place tok) (apply #'format nil fmt args)) *definition-errors*)
  nil)

(defun refuse-definition (tok fmt &rest args)
  "As DEFINITION-ERROR, of what nothing is made of the macro after."
  (setf *definition-refused* t)
  (apply #'definition-error tok fmt args))

(defun define-macro (name name-tok toks open end start)
  "The macro NAME, whose rules stand in TOKS between the bracket at OPEN and
the one before END. START is the token that its definition begins with."
  (make-rmacro name
               ;; what is wrong with it is said once, here, all of it
               (let* ((*definition-errors* '())
                      (*definition-refused* nil)
                      (rules (handler-case (parse-rules toks (1+ open) (1- end) start)
                               ;; (after this, rustc reads no more of them)
                               (rust-compile-error (e)
                                 (push e *definition-errors*)
                                 (setf *definition-refused* t)))))
                 (mapc #'keep-expansion-error (reverse *definition-errors*))
                 (if *definition-refused* :invalid rules))
               name-tok))

(defun note-exported-macros (&optional path)
  "A macro that #[macro_export] stands on can be called as `crate::name!`
from anywhere in the crate: above its definition too, and from a file that is
read before the one that it is written in. So, before the tokens at hand are
read as a program -- the file of the module that PATH names, the outermost
name first; or of the crate itself, with none -- the macros among them that
are exported are found, wherever they are, and defined. And so are those in
the files of the modules that are declared here to be in files of their own:
see LOOK-AHEAD-IN-MODULE-FILE. What a #[cfg] leaves out is left out here.

A macro that is not exported is noted, and so is a `use` of a name alone: of
a macro's, that makes the macro an item, and called by a path (see
MACRO-BY-PATH)."
  (let* ((toks *toks*) (n (length toks)) (i 0)
         (depth 0)                      ; how many `{` the cursor is inside
         (inside '())                   ; the modules it is inside: each (name depth home)
         (declared '()))
    (labels ((tok (k) (svref toks (min k (1- n))))
             (module-here () (append path (reverse (mapcar #'car inside))))
             (macro-at-p (k)
               (and (tok-is (tok k) :ident "macro_rules") (tok-is (tok (1+ k)) :punct "!")
                    (word-tok-p (tok (+ k 2))) (plain-bracket-p (tok (+ k 3)))))
             (macro-at (k attrs)
               ;; `macro_rules! name { ... }` at K, with ATTRS on it => where it ends
               (let ((end (tree-end toks (+ k 3)))
                     (name-tok (tok (+ k 2)))
                     (home (module-here)))
                 (flet ((made ()
                          (let ((*module-names* (reverse home)))
                            (define-macro (tok-val name-tok) name-tok toks (+ k 3) end (tok k)))))
                   (cond ((null end))
                         ((attr-named attrs "macro_export")
                          (let ((macro (let ((*inner-macros-local* (inner-macros-local-p attrs)))
                                         (made))))
                            (setf (rmacro-export macro) t)
                            (push macro *macro-exports*)))
                         ;; (what is wrong with it is said where it is read)
                         (t (push (list (tok-val name-tok) home
                                        (lambda () (let ((*move-errors* (list nil))) (made))))
                                  *macros-ahead*))))
                 (or end n)))
             (use-at (k)
               ;; `use` at K: the names in it that stand alone, `use a;` and
               ;; `use {a, b as c};` => where it ends
               (let ((end (or (position-if (lambda (tok) (tok-is tok :punct ";")) toks :start k) n))
                     (k (1+ k)))
                 (loop for i from k below end
                       do (cond ((tok-is (tok i) :punct "*") (pushnew '(:all) *names-used* :test #'equal))
                                ((tok-is (tok i) :kw "as")
                                 (push (cons (tok-val (tok (1+ i))) (tok-val (tok (1- i)))) *names-used*))
                                ((and (eq (tok-kind (tok i)) :ident)
                                      (not (tok-is (tok (1+ i)) :punct "::"))
                                      (not (tok-is (tok (1- i)) :kw "as")))
                                 (push (cons (tok-val (tok i)) (tok-val (tok i))) *names-used*))))
                 (when (tok-is (tok k) :punct "{") (incf k))
                 (loop while (< k end)
                       do (let ((tok (tok k)))
                            (cond ((not (eq (tok-kind tok) :ident)))
                                  ((tok-is (tok (1+ k)) :kw "as")
                                   (push (list (tok-val (tok (+ k 2))) (tok-val tok) (module-here))
                                         *macro-items*))
                                  ((or (= (1+ k) end)
                                       (tok-is (tok (1+ k)) :punct ",") (tok-is (tok (1+ k)) :punct "}"))
                                   (push (list (tok-val tok) (tok-val tok) (module-here)) *macro-items*)))
                            ;; to what is after the next comma that is in no more brackets
                            (let ((deep 0))
                              (loop until (or (>= k end)
                                              (and (zerop deep) (tok-is (tok k) :punct ",")))
                                    do (cond ((tok-is (tok k) :punct "{") (incf deep))
                                             ((tok-is (tok k) :punct "}") (decf deep)))
                                       (incf k))
                              (incf k))))
                 end))
             (module-at-p (k)
               (and (tok-is (tok k) :kw "mod") (eq (tok-kind (tok (1+ k))) :ident)
                    (or (tok-is (tok (+ k 2)) :punct "{") (tok-is (tok (+ k 2)) :punct ";"))))
             (past-visibility (k)
               ;; `pub`, `pub(..)` or nothing at K => where what is after it is
               (cond ((not (tok-is (tok k) :kw "pub")) k)
                     ((tok-is (tok (1+ k)) :punct "(") (or (tree-end toks (1+ k)) n))
                     (t (1+ k))))
             (module-at (k path)
               ;; `mod name;` or `mod name {` at K, with a #[path] on it that
               ;; says PATH, if one is => where to go on from
               (let ((name (tok-val (tok (1+ k))))
                     (home (if inside (third (first inside)) (module-home))))
                 (cond ((tok-is (tok (+ k 2)) :punct "{")
                        (incf depth)
                        (push (list name depth (home-inside home name path)) inside))
                       ;; (one in a block has no file: see FLATTEN-MODULES)
                       ((= depth (if inside (second (first inside)) 0))
                        (push (list (reverse (cons name (mapcar #'car inside))) home path)
                              declared)))
                 (+ k 3))))
      (loop while (< i n)
            do (let ((tok (tok i)))
                 (cond
                   ;; attributes, and what they stand on
                   ((and (tok-is tok :punct "#") (tok-is (tok (1+ i)) :punct "["))
                    (multiple-value-bind (attrs after)
                        (let ((*pos* i))
                          ;; (what is wrong with one is said when it is read)
                          (handler-case (let ((attrs (parse-attributes))) (values attrs *pos*))
                            (rust-compile-error () (values nil nil))))
                      (setf i (cond ((null after) (1+ i))
                                    ((cfg-off-p attrs)
                                     (let ((*pos* after))
                                       (handler-case (progn (skip-configured-out) *pos*)
                                         (rust-compile-error () after))))
                                    ((macro-at-p after) (macro-at after attrs))
                                    ((module-at-p (past-visibility after))
                                     (module-at (past-visibility after) (path-said attrs)))
                                    (t after)))))
                   ((macro-at-p i) (setf i (macro-at i '())))
                   ((module-at-p i) (setf i (module-at i nil)))
                   ((tok-is tok :kw "use") (setf i (use-at i)))
                   ;; what another macro is given, or writes, is not the program's
                   ((and (word-tok-p tok) (tok-is (tok (1+ i)) :punct "!")
                         (plain-bracket-p (tok (+ i 2))))
                    (setf i (or (tree-end toks (+ i 2)) n)))
                   ((tok-is tok :punct "{") (incf depth) (incf i))
                   ((tok-is tok :punct "}")
                    (decf depth)
                    (loop while (and inside (< depth (second (first inside)))) do (pop inside))
                    (incf i))
                   (t (incf i))))))
    (loop for (names home said) in (nreverse declared)
          do (look-ahead-in-module-file (append path names) home said))))

(defun parse-rules (toks from to start)
  "The rules that stand in TOKS from FROM to TO: each a pattern in brackets,
`=>`, and what to write in brackets, with `;` between one rule and the next.
START is the token that the definition begins with. What is wrong with a rule
is noted (see DEFINITION-ERROR), and the rules after it are read all the
same. But there are three things that rustc reads no further after, and
here they are signalled, or end the reading: no `=>` after a pattern; no `;`
after a rule; and a pattern in no brackets, once the rule of it has been
read."
  (let ((rules '()) (i from))
    (when (= i to) (rust-error start "macros must contain at least one rule"))
    (flet ((at () (svref toks i))
           (ended () (after-token (svref toks (1- i)))))
      (loop
        (let* ((bare (not (plain-bracket-p (at))))
               (lhs-end (if bare (1+ i) (tree-end toks i to)))
               (matcher (if bare
                            (refuse-definition (at) "invalid macro matcher; matchers must be ~
                                                     contained in balanced delimiters")
                            (parse-matcher toks (1+ i) (1- lhs-end)))))
          (dolist (e (check-matcher matcher))
            (push e *definition-errors*)
            (setf *definition-refused* t))
          (setf i lhs-end)
          (cond ((= i to)
                 (rust-error (ended) "expected `=>`, found end of macro arguments"))
                ((not (tok-is (at) :punct "=>"))
                 (rust-error (at) "expected `=>`, found ~A" (token-descr (at)))))
          (incf i)
          (when (= i to) (rust-error (ended) "macro definition ended unexpectedly"))
          (let* ((bracketed (plain-bracket-p (at)))
                 (rhs-end (if bracketed (tree-end toks i to) (1+ i))))
            (unless bracketed (refuse-definition (at) "macro rhs must be delimited"))
            ;; (the rule is all there: now its variables are looked at)
            (dolist (e (duplicate-bindings matcher))
              (push e *definition-errors*)
              (setf *definition-refused* t))
            (cond (*definition-refused*
                   ;; (no rule is made, then: but what is wrong with what
                   ;; this one writes is still to be said)
                   (when bracketed (parse-transcriber toks (1+ i) (1- rhs-end) '())))
                  (t
                   (multiple-value-bind (locs names) (compile-matcher matcher)
                     (push (make-rule locs names
                                      (parse-transcriber toks (1+ i) (1- rhs-end)
                                                         (mapcar #'first names)))
                           rules))))
            (setf i rhs-end))
          (when bare (return)))
        (cond ((= i to) (return))
              ((tok-is (at) :punct ";")
               (incf i)
               (when (= i to) (return)))
              (t (rust-error (at) "expected `;`, found ~A" (token-descr (at)))))))
    (nreverse rules)))

(defun kleene-op (tok)
  (and (eq (tok-kind tok) :punct)
       (cdr (assoc (tok-val tok) '(("*" . :*) ("+" . :+) ("?" . :?)) :test #'string=))))

(defun parse-repetition-end (toks i end open)
  "What follows the `)` of `$( ... )`, at I: a token to stand between what is
repeated, if there is one, and then `*`, `+` or `?`, which says how many
times it may be there. OPEN is the `(`. => (values separator operator
next-index). Where there is no such thing that is noted: of the brackets, if
nothing follows them, and else of what stands in the way, a token or all of
what is in brackets. And then it is as it is for rustc, which goes on as if
`*` had been there and nothing to stand between, after what stood in the
way. The same is made of a `?` with something to stand between the times,
which there cannot be."
  (flet ((missing (at next)
           (definition-error at "expected one of: `*`, `+`, or `?`")
           (values nil :* next)))
    (if (>= i end)
        (missing open i)
        (let* ((first (svref toks i)) (op (kleene-op first)))
          (cond (op (values nil op (1+ i)))
                ((plain-bracket-p first) (missing first (tree-end toks i end)))
                ((>= (1+ i) end) (missing first (1+ i)))
                (t
                 (let* ((second (svref toks (1+ i))) (op (kleene-op second)))
                   (cond ((null op) (missing second (tree-end toks (1+ i) end)))
                         ((eq op :?)
                          (definition-error first "the `?` macro repetition operator does ~
                                                   not take a separator")
                          (values nil :* (+ i 2)))
                         (t (values first op (+ i 2)))))))))))

(defun before-2021-p ()
  "Is the crate being read written in the Rust of 2015 or of 2018? A
`$x:pat` in it matches no `|` that is in no brackets, as `$x:pat_param` does
in any. It is all that the edition of a crate decides here."
  (declare (notinline crate-edition))
  (and *crate* (< (crate-edition *crate*) 2021)))

(defun matcher-kind (toks i end)
  "The kind of the variable whose `$` is at I in TOKS, in a pattern that
goes on to END: the word after its name and a colon. => the kind; the place
after it; and the token to point at for the variable, which is that `$`.
Where there is no kind, or none by that name, that is noted, and the variable
is a `tt`, as it is for rustc: which points at the variable, and makes
nothing of whatever stands where the kind was to be. But if that is a token
which is no word, it is what rustc points at, then and ever after."
  (let* ((dollar (svref toks i))
         (colon (and (< (+ i 2) end) (tok-is (svref toks (+ i 2)) :punct ":")))
         (kind (and colon (< (+ i 3) end) (svref toks (+ i 3)))))
    (flet ((missing (at after)
             (definition-error at "missing fragment specifier")
             (values "tt" after at)))
      (cond ((not colon) (missing dollar (+ i 2)))
            ((null kind) (missing dollar (+ i 3)))
            ((plain-bracket-p kind) (missing dollar (tree-end toks (+ i 3) end)))
            ((not (word-tok-p kind)) (missing kind (+ i 4)))
            ((member (tok-val kind) *fragment-kinds* :test #'string=)
             (values (if (and (string= (tok-val kind) "pat") (before-2021-p))
                         "pat_param"
                         (tok-val kind))
                     (+ i 4) dollar))
            (t
             ;; (a word that Rust keeps for itself is shown as the raw word
             ;; that it would have to be written as, if it can be written so)
             (let ((word (tok-val kind)))
               (definition-error dollar "invalid fragment specifier `~:[~;r#~]~A`"
                                 (and (member word *reserved-words* :test #'string=)
                                      (not (member word '("self" "Self" "super" "crate" "_")
                                                   :test #'string=)))
                                 word))
             (values "tt" (+ i 4) dollar))))))

(defun parse-matcher (toks i end)
  "The pattern of a rule, which stands in TOKS from I to END, as a list:
(:tok token) for a token that is to be there as it is; (:delim open list
close) for brackets and what is to be in them; (:var name kind token) for
`$name:kind`; and (:seq list separator operator token paren) for `$( ... )`,
where TOKEN is the `$` and PAREN the `(`. What is wrong with it is noted (see
DEFINITION-ERROR), and what rustc makes of that is made of it here, so that
the rest of the pattern is looked at as rustc looks at it."
  (let ((out '()))
    (loop while (< i end)
          do (let ((tok (svref toks i))
                   (next (and (< (1+ i) end) (svref toks (1+ i)))))
               (cond
                 ;; (a `$` that nothing follows is a token like another)
                 ((not (and (tok-is tok :punct "$") next))
                  (cond ((plain-bracket-p tok)
                         (let ((close (tree-end toks i end)))
                           (push (list :delim tok (parse-matcher toks (1+ i) (1- close))
                                       (svref toks (1- close)))
                                 out)
                           (setf i close)))
                        (t (push (list :tok tok) out)
                           (incf i))))
                 ((plain-bracket-p next)
                  ;; (other brackets than `(` are a repetition all the same)
                  (unless (tok-is next :punct "(")
                    (definition-error next "unexpected token: ~A" (tok-val next)))
                  (let* ((close (tree-end toks (1+ i) end))
                         (inner (parse-matcher toks (+ i 2) (1- close))))
                    (multiple-value-bind (sep op after) (parse-repetition-end toks close end next)
                      (push (list :seq inner sep op tok next) out)
                      (setf i after))))
                 ((tok-is next :punct "$")
                  ;; (one `$` is to be there, then)
                  (definition-error next "unexpected token: $")
                  (push (list :tok next) out)
                  (incf i 2))
                 ((word-tok-p next)
                  (multiple-value-bind (kind after at) (matcher-kind toks i end)
                    (push (list :var (tok-val next) kind at) out)
                    (setf i after)))
                 (t
                  ;; (rustc makes a variable of this, with a name of its own
                  ;; for it: which two of them then share)
                  (definition-error next "expected identifier, found ~A" (token-descr next))
                  (definition-error next "missing fragment specifier")
                  (push (list :var "<!dummy!>" "tt" next) out)
                  (incf i 2)))))
    (nreverse out)))

(defun parse-transcriber (toks i end names)
  "What a rule writes, which stands in TOKS from I to END, as a list: as
PARSE-MATCHER's, but that (:var name token) is `$name`, for a NAME among
NAMES, those of the rule's pattern; and (:crate dollar token) is `$crate`,
which a name that is called may be taken to have before it (see
*INNER-MACROS-LOCAL*). What is wrong with it is noted (see DEFINITION-ERROR)."
  (let ((out '()) (from i))
    (loop while (< i end)
          do (let ((tok (svref toks i))
                   (next (and (< (1+ i) end) (svref toks (1+ i)))))
               (cond
                 ((and (tok-is tok :punct "$") next (tok-is next :punct "("))
                  (let* ((close (tree-end toks (1+ i) end))
                         (inner (parse-transcriber toks (+ i 2) (1- close) names)))
                    (multiple-value-bind (sep op after) (parse-repetition-end toks close end next)
                      (push (list :seq inner sep op tok next) out)
                      (setf i after))))
                 ((and (tok-is tok :punct "$") next (tok-is next :ident "crate"))
                  (push (list :crate tok next) out)
                  (incf i 2))
                 ((and (tok-is tok :punct "$") next (word-tok-p next)
                       (member (tok-val next) names :test #'string=))
                  ;; (the token kept is the `$`, made as long as `$name` is)
                  (let ((whole (copy-tok tok)))
                    (when (and (tok-end next) (eq (tok-src next) (tok-src tok)))
                      (setf (tok-end whole) (tok-end next)))
                    (push (list :var (tok-val next) whole) out))
                  (incf i 2))
                 ;; (`$` is a token like another before a word that is no
                 ;; variable's, and where nothing follows it: not before this)
                 ((and (tok-is tok :punct "$") next
                       (not (word-tok-p next)) (not (plain-bracket-p next))
                       (not (tok-is next :punct "$")))
                  (definition-error next "expected identifier, found ~A" (token-descr next))
                  ;; (rustc makes a variable of the two, by a name of its own
                  ;; that no pattern has: so what is written is a `$` and
                  ;; that name, and both where the token is)
                  (flet ((there (kind val)
                           (let ((new (copy-tok next)))
                             (setf (tok-kind new) kind
                                   (tok-val new) val
                                   (tok-pos new) nil
                                   (tok-end new) nil)
                             new)))
                    (push (list :tok (there :punct "$")) out)
                    (push (list :tok (there :ident "<!dummy!>")) out))
                  (incf i 2))
                 ((plain-bracket-p tok)
                  (let ((close (tree-end toks i end)))
                    (push (list :delim tok (parse-transcriber toks (1+ i) (1- close) names)
                                (svref toks (1- close)))
                          out)
                    (setf i close)))
                 (t (when (and *inner-macros-local*
                               (tok-is tok :ident) (not (tok-is tok :ident "macro_rules"))
                               next (tok-is next :punct "!")
                               (< (+ i 2) end) (plain-bracket-p (svref toks (+ i 2)))
                               (not (and (> i from) (tok-is (svref toks (1- i)) :punct "::"))))
                      (flet ((there (kind val)
                               (let ((new (copy-tok tok)))
                                 (setf (tok-kind new) kind
                                       (tok-val new) val
                                       (tok-pos new) nil
                                       (tok-end new) nil)
                                 new)))
                        (push (list :crate (there :punct "$") (there :ident "crate")) out)
                        (push (list :tok (there :punct "::")) out)))
                    (push (list :tok tok) out)
                    (incf i)))))
    (nreverse out)))

;;; A pattern is refused if what comes after one of its variables could be
;;; taken for more of what the variable matches, now or in some later Rust:
;;; an expression may only be followed by `=>`, `,` or `;`. What may follow
;;; each kind is in the Rust Reference, under "Follow-set Ambiguity
;;; Restrictions"; the way of going through a pattern to find what can come
;;; after each variable is rustc's, so that the same patterns are refused
;;; and the same is said of them.

(defun matcher-first (elements)
  "What a match of ELEMENTS, a list as PARSE-MATCHER makes, can begin with:
a list of elements, a bracket standing for all that is in it. Second value:
true if ELEMENTS can match nothing at all."
  (let ((firsts '()))
    (dolist (el elements (values (nreverse firsts) t))
      (ecase (car el)
        ((:tok :var)
         (push el firsts)
         (return (values (nreverse firsts) nil)))
        (:delim
         (push (list :tok (second el)) firsts)
         (return (values (nreverse firsts) nil)))
        (:seq
         (destructuring-bind (inner sep op &rest more) (cdr el)
           (declare (ignore more))
           (multiple-value-bind (inner-firsts inner-empty) (matcher-first inner)
             ;; (if a time round can be nothing, the next thing may be the separator)
             (when (and sep inner-empty) (push (list :tok sep) firsts))
             (setf firsts (revappend inner-firsts firsts))
             (unless (or inner-empty (member op '(:* :?)))
               (return (values (nreverse firsts) nil))))))))))

(defun may-follow-p (next kind)
  "May NEXT, an element of a pattern (or (:close token), the bracket that
ends one), come after a variable of KIND?"
  (let ((tok (and (member (car next) '(:tok :close)) (second next))))
    (flet ((kind-is (&rest kinds) (member kind kinds :test #'string=))
           (is (&rest texts)
             (and tok (member (tok-kind tok) '(:punct :kw :ident))
                  (member (tok-val tok) texts :test #'equal)
                  t))
           (variable-of (&rest kinds)
             (and (eq (car next) :var) (member (third next) kinds :test #'string=) t)))
      (cond ((and tok (close-bracket-p tok)) t)
            ((kind-is "expr" "expr_2021" "stmt") (is "=>" "," ";"))
            ((kind-is "pat") (is "=>" "," "=" "if" "in"))
            ((kind-is "pat_param") (is "=>" "," "=" "|" "if" "in"))
            ((kind-is "path" "ty")
             (or (is "{" "[" "=>" "," ">" ">>" "=" ":" ";" "|" "as" "where")
                 (variable-of "block")))
            ((kind-is "vis")
             (or (is ",")
                 (and tok (word-tok-p tok) (string/= (tok-val tok) "priv"))
                 (and tok (may-begin-p "ty" tok))
                 (variable-of "ident" "ty" "path")))
            (t t)))))

(defun check-matcher (matcher)
  "What is wrong with the pattern MATCHER of a rule, as PARSE-MATCHER made
it: a list of errors, in the order that they are to be said in."
  (let ((wrong '()))
    (labels ((say (tok fmt &rest args)
               (push (token-error (tok-place tok) (apply #'format nil fmt args)) wrong))
             (same-p (a b)
               ;; (one thing reached twice is one; two tokens that look the
               ;; same are two, and rustc says so of each)
               (and (eq (car a) (car b))
                    (if (eq (car a) :var)
                        (eq a b)
                        (eq (second a) (second b)))))
             (shown (el)
               (if (eq (car el) :var)
                   (format nil "$~A:~A" (second el) (third el))
                   (tok-text (second el))))
             (follows (elements after)
               ;; AFTER is what can come after all of ELEMENTS. => true if
               ;; something was wrong. All that is wrong among ELEMENTS
               ;; themselves is said; but once something is wrong inside
               ;; brackets or a repetition, rustc looks no further in what
               ;; that is a part of, and neither is that done here.
               (let ((bad nil))
                 (loop for (el . rest) on elements
                       do (flet ((next-things ()
                                   (multiple-value-bind (firsts empty) (matcher-first rest)
                                     (remove-duplicates (if empty (append firsts after) firsts)
                                                        :test #'same-p :from-end t))))
                            (ecase (car el)
                              (:tok nil)
                              (:var
                               (destructuring-bind (name kind tok) (cdr el)
                                 (declare (ignore tok))
                                 (let ((nexts (next-things)))
                                   (dolist (next nexts)
                                     (unless (may-follow-p next kind)
                                       (setf bad t)
                                       (say (if (eq (car next) :var) (fourth next) (second next))
                                            "`$~A:~A` ~:[may be~;is~] followed by `~A`, which is ~
                                             not allowed for `~A` fragments"
                                            name kind (null (cdr nexts)) (shown next) kind))))))
                              (:delim
                               (when (follows (third el) (list (list :close (fourth el))))
                                 (return-from follows t)))
                              (:seq
                               (destructuring-bind (inner sep &rest more) (cdr el)
                                 (declare (ignore more))
                                 ;; after a time round: what comes after the
                                 ;; repetition, or the separator
                                 (when (follows inner (append (next-things)
                                                              (and sep (list (list :tok sep)))))
                                   (return-from follows t)))))))
                 bad))
             (empty-p (seq)
               ;; can each time round match nothing, so that there is no end of them?
               (destructuring-bind (inner sep &rest more) (cdr seq)
                 (declare (ignore more))
                 (and (null sep)
                      (every (lambda (el)
                               (or (and (eq (car el) :var) (string= (third el) "vis"))
                                   (and (eq (car el) :seq) (member (fourth el) '(:* :?)))))
                             inner))))
             (empties (elements)
               (dolist (el elements)
                 (case (car el)
                   (:delim (empties (third el)))
                   (:seq
                    (when (empty-p el)
                      (say (sixth el) "repetition matches empty token tree")
                      (throw 'done nil))    ; (the first of them is enough)
                    (empties (second el)))))))
      (follows matcher '())
      (catch 'done (empties matcher)))
    (nreverse wrong)))

(defun duplicate-bindings (matcher)
  "The variables of the pattern MATCHER that have a name which one before
them has: a list of errors, in the order of the pattern. rustc looks for
these when a rule is all there, with what it writes (see PARSE-RULES)."
  (let ((names '()) (wrong '()))
    (labels ((names-in (elements)
               (dolist (el elements)
                 (ecase (car el)
                   (:tok nil)
                   (:var (if (member (second el) names :test #'string=)
                             (push (token-error (tok-place (fourth el)) "duplicate matcher binding")
                                   wrong)
                             (push (second el) names)))
                   (:delim (names-in (third el)))
                   (:seq (names-in (second el)))))))
      (names-in matcher))
    (nreverse wrong)))

(defun compile-matcher (matcher)
  "MATCHER, as PARSE-MATCHER made it, as a row of the places that a match
can have got to: for a match is followed along every way that it can go at
once (see MATCH-RULE), and each way is a place in this row. => the row, a
vector; and the rule's variables, each (name kind depth), in the order of the
numbers they have in the row. The places:
  (:token token)            the token is to come next
  (:metavar name kind number depth token)
                            something of that kind is
  (:sequence operator variables after first-variable depth)
                            a repetition begins: it has so many variables,
                            the first numbered so, and is over at AFTER
  (:no-sep operator first)  one more of a repetition that has no separator
                            has been matched: FIRST is where another begins
  (:sep token)              the same, of one that has: TOKEN is the separator,
  (:after-sep first)        and this is the place after it
  (:eof)                    the call is to end here."
  (let ((locs (make-array 16 :adjustable t :fill-pointer 0))
        (names '())
        (count 0))
    (labels ((emit (loc) (vector-push-extend loc locs) (1- (length locs)))
             (walk (elements depth)
               (dolist (el elements)
                 (ecase (car el)
                   (:tok (emit (list :token (second el))))
                   (:delim
                    (destructuring-bind (open inner close) (cdr el)
                      (emit (list :token open))
                      (walk inner depth)
                      (emit (list :token close))))
                   (:var
                    (destructuring-bind (name kind tok) (cdr el)
                      (when (find name names :key #'first :test #'string=)
                        (rust-error tok "duplicate matcher binding"))
                      (push (list name kind depth) names)
                      (emit (list :metavar name kind count depth tok))
                      (incf count)))
                   (:seq
                    (destructuring-bind (inner sep op &rest more) (cdr el)
                      (declare (ignore more))
                      (let ((at (emit nil)) (first count))
                        (walk inner (1+ depth))
                        (cond (sep (emit (list :sep sep))
                                   (emit (list :after-sep (1+ at))))
                              (t (emit (list :no-sep op (1+ at)))))
                        (setf (aref locs at)
                              (list :sequence op (- count first) (length locs) first depth)))))))))
      (walk matcher 0)
      (emit (list :eof)))
    (values (coerce locs 'simple-vector) (nreverse names))))

;;; ------------------------------------------------------------------
;;; Matching a call against a rule
;;;
;;; A rule is not matched by trying one thing and going back to try another:
;;; every way that the match can go is followed at once, a token of the call
;;; at a time, as rustc follows them. Where no way goes on, the rule does not
;;; match. Where the only way on is something for the parser, an expression
;;; say, the parser reads one: and if it finds none there, that is a mistake
;;; in the call, even if a later rule would have matched it. And where there
;;; are two ways on of which one is for the parser, the rule cannot tell
;;; which is meant, and that is a mistake in the rule.

(defun same-token-p (a b)
  "Is B, a token of a call, what the token A of a rule stands for? Who wrote
either has no say in it."
  (let ((ka (tok-kind a)) (kb (tok-kind b)))
    (cond ((and (word-tok-p a) (word-tok-p b))
           ;; (`r#name` is not the bare word, to a macro)
           (and (string= (tok-val a) (tok-val b))
                (eq (raw-word-p a) (raw-word-p b))))
          ((not (eq ka kb)) nil)
          ((member ka '(:punct :lifetime)) (string= (tok-val a) (tok-val b)))
          ((member ka '(:int :float :str :bytes :c-str :char)) (string= (tok-text a) (tok-text b)))
          (t nil))))

(defun add-match (matches var depth match)
  "MATCHES, what the variables of a rule have matched so far, with MATCH
added to what the variable numbered VAR has, which stands inside DEPTH
repetitions. A variable inside none has one match: (kind tokens start end),
for the tokens from START to END of what the macro was given. One inside a
repetition has (:seq . matches), the latest first, a match for each time
round; and so on inwards. MATCHES itself is left as it was: other ways of
matching may be going on from it."
  (let ((new (copy-seq matches)))
    (labels ((into (seq levels)
               (if (zerop levels)
                   (list* :seq match (cdr seq))
                   (list* :seq (into (second seq) (1- levels)) (cddr seq)))))
      (setf (svref new var)
            (if (zerop depth) match (into (svref new var) (1- depth)))))
    new))

(defun settled-match (match)
  "MATCH, as ADD-MATCH left it, with each repetition's matches in a vector,
the first first."
  (if (eq (car match) :seq)
      (cons :seq (map 'vector #'settled-match (reverse (cdr match))))
      match))

(defun can-begin-expr-p (tok)
  "May an expression begin with the token TOK? As rustc decides it, by the
token alone: so it is decided whether a range has a high end, `a..b`."
  (let ((k (tok-kind tok)) (v (tok-val tok)))
    (and (or (member k '(:int :float :str :bytes :c-str :char :lifetime))
             (path-word-p tok)
             (and (word-tok-p tok) (not (raw-word-p tok))
                  (member v '("break" "continue" "false" "for" "if" "loop" "match" "move"
                              "return" "true" "unsafe" "while" "async" "static" "do" "box"
                              "try" "yield" "const" "let")
                          :test #'string=))
             (and (eq k :punct)
                  (member v '("(" "[" "{" "!" "-" "*" "&" "&&" "|" "||" ".." "..." "..=" "<" "<<"
                              "::" "#")
                          :test #'string=))
             (and (eq k :group-open)
                  (member v '("expr" "literal" "path" "block") :test #'string=)))
         t)))

(defun literal-group-p (toks pos)
  "Is what a macro matched, which begins at POS in TOKS, a literal and no
more: `7`, `-7`, `true`? It may have been matched as an expression."
  (let ((open (svref toks pos))
        (end (tree-end toks pos)))
    (cond ((string= (tok-val open) "literal") t)
          ((string/= (tok-val open) "expr") nil)
          (t (let ((i (1+ pos)) (last (- end 2)))
               (when (and (< i last) (tok-is (svref toks i) :punct "-")) (incf i))
               (and (<= i last)
                    (let ((tok (svref toks i)))
                      (if (eq (tok-kind tok) :group-open)
                          (and (eql (tree-end toks i) (1+ last)) (literal-group-p toks i))
                          (and (= i last)
                               (or (member (tok-kind tok) '(:int :float :str :bytes :c-str :char))
                                   (and (word-tok-p tok) (not (raw-word-p tok))
                                        (member (tok-val tok) '("true" "false") :test #'string=)))
                               t)))))))))

(defun may-begin-p (kind tok &optional toks pos)
  "May something of KIND, as a macro matches things, begin with the token
TOK, which is at POS in TOKS? If not, a rule that wants one here does not
match; if so, the parser is asked for one, and is to find it."
  (let ((k (tok-kind tok)) (v (tok-val tok)))
    (labels ((punct (&rest ps) (and (eq k :punct) (member v ps :test #'string=) t))
             (group (&rest kinds) (and (eq k :group-open) (member v kinds :test #'string=) t))
             (word (&rest words)
               (and (word-tok-p tok) (not (raw-word-p tok)) (member v words :test #'string=) t))
             (name () (path-word-p tok)) ; a word that is nobody's, or that a path may begin with
             (literal () (and (member k '(:int :float :str :bytes :c-str :char)) t))
             (kind-is (&rest kinds) (member kind kinds :test #'string=)))
      (cond
        ((kind-is "tt" "item" "stmt")
         (not (or (eq k :eof) (eq k :group-close) (punct ")" "]" "}"))))
        ((kind-is "ident") (and (word-tok-p tok) (string/= v "_")))
        ((kind-is "lifetime") (eq k :lifetime))
        ((kind-is "literal")
         (or (literal) (punct "-") (word "true" "false") (group "literal")
             (and (group "expr") toks (literal-group-p toks pos))))
        ;; (of what another macro matched, more may begin a block or a path
        ;; than can be read as one: rustc asks its parser, which then refuses)
        ((kind-is "block")
         (or (punct "{") (group "block" "stmt" "expr" "literal")
             ;; (and a lifetime that a macro matched, though not one that is written here)
             (matched-lifetime-p tok)))
        ((kind-is "path" "meta")
         (or (punct "::") (word-tok-p tok)
             (group "path" "ty" "meta" "stmt" "pat" "pat_param" "expr" "literal")))
        ;; (not `let`, nor `const { .. }`: in this edition a macro takes
        ;; neither for an expression)
        ((kind-is "expr" "expr_2021")
         (and (can-begin-expr-p tok) (not (word "let" "const"))))
        ((kind-is "ty")
         (or (name) (eq k :lifetime)
             (word "_" "fn" "unsafe" "extern" "impl" "dyn" "for" "typeof")
             (punct "(" "[" "!" "*" "&" "&&" "?" "<" "<<" "::")
             (group "ty" "path")))
        ;; (any word may begin a pattern, as rustc has it: the parser is the
        ;; one to say what is wrong with `fn`. But `..=` may not, nor `!`)
        ((kind-is "pat" "pat_param")
         (or (literal) (word-tok-p tok)
             (punct "(" "[" "&" "&&" "-" ".." "..." "::" "<" "<<")
             (and (kind-is "pat") (punct "|"))
             (group "pat" "pat_param" "literal" "path" "expr" "meta" "ty")))
        ((kind-is "vis")
         (or (punct ",") (word-tok-p tok) (eq k :group-open) (may-begin-p "ty" tok)))
        (t nil)))))

(defun end-token (what last fallback)
  "The token that ends what a macro was given (WHAT is :ARGUMENTS), or what it
wrote (:EXPANSION). It stands where LAST does, the last token of those, as
rustc has it: a parser that wants more than there is says so there. With no
tokens at all, it stands where the token FALLBACK does."
  (let* ((last (and last (tok-place last)))
         (eof (if last
                  (make-tok :eof what (tok-line last) (tok-col last)
                            (tok-pos last) (tok-end last) (tok-src last))
                  (make-tok :eof what (tok-line fallback) (tok-col fallback)))))
    (setf (tok-alone eof) t)
    eof))

(defun after-token (tok)
  "A token for the place just after the token TOK, to point at."
  (let* ((tok (tok-place tok))
         (new (copy-tok tok)))
    (setf (tok-site new) nil)
    (when (and (tok-pos tok) (tok-end tok))
      (incf (tok-col new) (- (tok-end tok) (tok-pos tok))))
    new))

(defun just-after (eof)
  "A token for the place just after the last token of what EOF ends (see
END-TOKEN): where rustc says that an expression is missing, or more tokens."
  (after-token eof))

(defun skim (toks pos reader)
  "Have the parser read with READER, a function, what begins at POS in TOKS,
only to find where that ends: => the place. Nothing else comes of it (see
*SKIM*), unless what is there cannot be read: that is an error."
  (let ((*toks* toks) (*pos* pos) (*no-struct* nil) (*skim* t)
        (*angle-journal* '())
        (*macro-scope* *macro-scope*) (*macro-exports* *macro-exports*)
        (*pending-defs* *pending-defs*)
        (*warnings* *warnings*) (*move-errors* (list nil))
        (*generic-lifetimes* nil) (*where-lifetimes* nil) (*type-outlives* nil)
        (*self-lifetime* nil) (*self-hygiene* nil) (*self-pointer* nil))
    (unwind-protect (progn (funcall reader) *pos*)
      (loop for (tok val col pos) in *angle-journal*
            do (setf (tok-val tok) val (tok-col tok) col (tok-pos tok) pos)))))

(defun skim-literal ()
  (cond ((and (at-group "literal" "expr") (literal-group-p *toks* *pos*))
         (setf *pos* (tree-end *toks* *pos*)))
        (t (accept-punct "-")
           (if (or (member (tok-kind (cur)) '(:int :float :str :bytes :c-str :char))
                   (at-kw "true") (at-kw "false"))
               (next)
               (rust-error (cur) "expected a literal, found ~A" (describe-tok (cur)))))))

(defun skim-statement ()
  "A statement, without the `;` that may end it; or a `;` alone, which is one
that does nothing."
  (when (accept-punct ";")
    (return-from skim-statement))
  (when (at-group "stmt")               ; what another macro matched as one
    (setf *pos* (tree-end *toks* *pos*))
    (return-from skim-statement))
  (let ((attrs (and (attribute-start-p) (parse-attributes))))
    (cond ((at-kw "let") (parse-let :bare))
          ((and (at-ident "macro_rules") (tok-is (la) :punct "!")) (parse-macro-rules attrs))
          ((item-start-p) (parse-item attrs t))
          (t (parse-statement-expr)))))

(defun matched-path-p ()
  "Does something come next that a macro matched, and that is a path: one
matched as a path, or as a type that is nothing but a path?"
  (or (at-group "path")
      (and (at-group "ty")
           (let ((first (la)))
             (or (path-word-p first) (tok-is first :punct "::") (tok-is first :group-open "path"))))))

(defun skim-path-word ()
  "Go past a name of a path: any word but those that Rust keeps for itself."
  (unless (path-word-p (cur))
    (identifier-expected (cur)))
  (next))

(defun skim-path ()
  "A path as one is written where a type is: `a::b`, `Vec<u8>`, `Vec::<u8>::new`."
  (when (matched-path-p)
    (setf *pos* (tree-end *toks* *pos*))
    (return-from skim-path))
  (when (eq (tok-kind (cur)) :group-open)
    (rust-error (cur) "expected identifier, found metavariable"))
  (accept-punct "::")
  (loop
    (skim-path-word)
    (cond ((or (at-open-angle) (and (at-punct "::") (open-angle-p (la))))
           (accept-punct "::")
           (accept-open-angle)
           (parse-generic-args t))
          ((at-punct "(")               ; Fn(u8) -> u8
           (next)
           (comma-list (")") (parse-type))
           (when (accept-punct "->") (parse-type))))
    (unless (accept-punct "::") (return))))

(defun skim-meta ()
  "What stands in the brackets of an attribute: `derive(Debug)`, `doc = \"...\"`."
  (when (at-group "meta")
    (setf *pos* (tree-end *toks* *pos*))
    (return-from skim-meta))
  ;; the name: `a::b`, without what a path may have of types; or `unsafe(...)`
  (cond ((matched-path-p)               ; (a path that a macro matched will do for the name)
         (let ((generics (generics-in-matched-path)))
           (when generics
             (rust-error generics "unexpected generic arguments in path")))
         (setf *pos* (tree-end *toks* *pos*)))
        ((eq (tok-kind (cur)) :group-open)
         (rust-error (cur) "expected identifier, found metavariable"))
        ((and (at-kw "unsafe") (tok-is (la) :punct "("))
         (next))
        (t (accept-punct "::")
           (loop
             (skim-path-word)
             (unless (accept-punct "::") (return)))))
  (cond ((plain-bracket-p (cur)) (skip-balanced))
        ((accept-punct "=") (parse-expr))))

(defun skim-fragment (kind toks pos)
  "Where what begins at POS in TOKS ends, read as a macro matches something
of KIND: \"expr\", \"ty\", \"tt\" and so on."
  (flet ((kind-is (&rest kinds) (member kind kinds :test #'string=)))
    (cond ((kind-is "tt")
           (or (tree-end toks pos)
               (rust-error (svref toks pos) "this file contains an unclosed delimiter")))
          ((kind-is "ident" "lifetime") (1+ pos))
          (t (skim toks pos
                   (cond ((kind-is "expr" "expr_2021")
                          (lambda ()
                            (when (attribute-start-p) (parse-attributes))
                            (parse-expr)))
                         ((kind-is "ty") #'parse-type)
                         ((kind-is "pat") #'parse-pattern)
                         ((kind-is "pat_param") #'parse-pattern-1)
                         ((kind-is "block") #'parse-block)
                         ((kind-is "item") #'parse-item)
                         ((kind-is "stmt") #'skim-statement)
                         ((kind-is "path") #'skim-path)
                         ((kind-is "meta") #'skim-meta)
                         ((kind-is "vis") #'parse-visibility)
                         ((kind-is "literal") #'skim-literal)))))))

(defparameter *matching-steps* 100000
  "How many steps the matching of a call may take at one token before it is
given up as one that never ends (see MATCH-RULE): far more than any pattern
takes that comes to an end.")

(defun match-rule (rule args macro)
  "Match ARGS, the tokens that MACRO was called with (and the token that
ends them), against RULE. => :SUCCESS and what the rule's variables matched,
a vector (see ADD-MATCH); or :FAILURE, the token that no way of matching had
a place for, and how far into ARGS that is; or :AMBIGUOUS, if more ways than
one of matching took all of ARGS."
  (let* ((locs (rule-locs rule))
         (pos 0)
         ;; each way that the match is going: (place . matches). The latest
         ;; is the first to be gone on with
         (ways (list (cons 0 (make-array (length (rule-names rule)) :initial-element nil)))))
    (loop
      (let ((tok (svref args pos))
            (onward '())                ; the ways that this token takes a step
            (asking '())                ; those that want the parser to read something here
            (ended '())                 ; those that are at the end, as the call is
            (steps 0))
        (loop while ways
              do (when (> (incf steps) *matching-steps*)
                   ;; a repetition of what may be nothing, gone round and
                   ;; round with no token taken: rustc never comes back
                   (matching-error tok "a repetition in the pattern of `~A` matches nothing, without end"
                                   (rmacro-name macro)))
                 (destructuring-bind (at . matches) (pop ways)
                   (let ((loc (svref locs at)))
                     (ecase (car loc)
                       (:token
                        (when (same-token-p (second loc) tok)
                          (push (cons (1+ at) matches) onward)))
                       (:sequence
                        (destructuring-bind (op variables after first depth) (cdr loc)
                          ;; each time round, each variable in it begins with no matches
                          (loop for var from first below (+ first variables)
                                do (setf matches (add-match matches var depth (list :seq))))
                          (unless (eq op :+)
                            (push (cons after matches) ways)) ; not once
                          (push (cons (1+ at) matches) ways)))
                       (:no-sep
                        (destructuring-bind (op first) (cdr loc)
                          (push (cons (1+ at) matches) ways) ; no more
                          (unless (eq op :?)
                            (push (cons first matches) ways)))) ; or once more
                       (:sep
                        (push (cons (+ at 2) matches) ways) ; no more
                        (when (same-token-p (second loc) tok)
                          (push (cons (1+ at) matches) onward)))
                       (:after-sep (push (cons (second loc) matches) ways))
                       (:metavar
                        (when (may-begin-p (third loc) tok args pos)
                          (push (cons at matches) asking)))
                       (:eof
                        (when (eq (tok-kind tok) :eof)
                          (push matches ended)))))))
        (cond
          ((eq (tok-kind tok) :eof)
           (return
             (cond ((null ended) (values :failure tok pos))
                   ((cdr ended) (values :ambiguous))
                   (t (values :success (first ended))))))
          ((and (null onward) (null asking)) (return (values :failure tok pos)))
          ((null asking)
           (setf ways onward)
           (incf pos))
          ((and (null onward) (null (cdr asking)))
           (destructuring-bind (at . matches) (first asking)
             (destructuring-bind (name kind var depth dollar) (cdr (svref locs at))
               (declare (ignore name dollar))
               (let ((end (skim-fragment kind args pos)))
                 (setf ways (list (cons (1+ at)
                                        (add-match matches var depth (list kind args pos end))))
                       pos end)))))
          (t
           (matching-error tok "local ambiguity when calling macro `~A`: multiple parsing options: ~
                            built-in NTs ~{~A~^ or ~}~[.~:;~:* or ~D other option~:P.~]"
                       (rmacro-name macro)
                       ;; (in the order that the pattern has them, as rustc
                       ;; says them: and each once, by however many ways the
                       ;; matching came to it)
                       (loop for at in (sort (remove-duplicates (mapcar #'car asking)) #'<)
                             collect (destructuring-bind (name kind &rest more) (cdr (svref locs at))
                                       (declare (ignore more))
                                       (format nil "~A ('~A')" kind name)))
                       (length (remove-duplicates (mapcar #'car onward))))))))))

;;; ------------------------------------------------------------------
;;; Writing what a rule says to write

(defun tree-writer (place)
  "Who first wrote, as a token tree, the token that is at the token PLACE:
(the `$name` . the expansion that it was written in), or NIL. Two tokens of
one place are one token if the same expansions wrote them, and not else: what
a macro writes of its own is another token for each call of it."
  (let ((src (tok-src place)) (pos (tok-pos place)))
    (and src pos
         (let ((sites (gethash src *tt-sites*)))
           (and sites (values (gethash (cons pos (tok-ctx place)) sites)))))))

(defun (setf tree-writer) (writer place)
  (let ((src (tok-src place)) (pos (tok-pos place)))
    (when (and src pos)
      (setf (gethash (cons pos (tok-ctx place))
                     (or (gethash src *tt-sites*)
                         (setf (gethash src *tt-sites*) (make-hash-table :test 'equal))))
            writer))))

(defun written-as-tree (tok dollar expansion)
  "TOK has just been written for the `$name` DOLLAR, as EXPANSION is
written: it is a token that DOLLAR matched as a token tree, or a bracket of
one. As rustc has it, the first `$name` that writes a token so leaves it
where it is. But when another writes it after that -- or the same one, for
another call of its macro -- the token is from then on where that `$name` is:
a token that is in two places is found by the place that the macro gave it.
It is the same token still, and whose it was: the caller's, of whose calls
there is nothing to say, or what a macro wrote for a call of its own. (What
one `$name` writes at each turn of a repetition, in one expansion, is written
once, for all that.)"
  (let* ((place (tok-place tok))
         (writer (cons dollar expansion))
         (known (tree-writer place)))
    (cond ((null known) (setf (tree-writer place) writer))
          ((equal known writer))
          (t (let ((there (copy-tok (tok-place dollar))))
               (setf (tok-ctx there) (tok-ctx place)
                     ;; (and there it is known by this `$name`)
                     (tree-writer there) writer)
               ;; What was matched as a name before this is where it was, for
               ;; what it means: only what is wrong with its being here is
               ;; said of the `$name` (see TOK-SITE).
               (if (tok-site tok)
                   (setf (tok-site tok) there)
                   (setf (tok-at tok) there)))))))

(defun transcribe (rule matches macro name-tok)
  "The tokens that RULE of MACRO writes, its variables having matched
MATCHES, for the call whose name is the token NAME-TOK: a vector that ends as
a text does. Every token in it is new. Those that are the macro's own are
marked with the call (see EXPANSION); what a variable matched is as it was
written, but that it stays whole: an expression that was matched stands
between two tokens that say so, as if in parentheses, and so do the rest of
what the parser read. Only a `tt`, an `ident` and a lifetime are put in bare."
  (let* ((mark (make-expansion macro name-tok))
         (bindings (loop for (name) in (rule-names rule)
                         for match across matches
                         collect (cons name (settled-match match))))
         (out '())
         (last-written nil))
    (labels ((emit (tok)
               (unless (member (tok-kind tok) '(:group-open :group-close))
                 (setf last-written tok))
               (push tok out))
             (own (tok)
               ;; a token of the macro's: who wrote it is all that is kept of
               ;; where it stood, but for a bracket, which is as close to
               ;; what is in it, and after it, as it was written
               (let ((new (copy-tok tok)))
                 (setf (tok-ctx new) (append (tok-ctx tok) (list mark)))
                 (unless (or (open-bracket-p tok) (close-bracket-p tok))
                   (setf (tok-alone new) t))
                 (emit new)))
             (seq-p (match) (eq (car match) :seq))
             (matched (name indices)
               ;; what the variable matched, this time round each repetition
               (let ((match (cdr (assoc name bindings :test #'string=))))
                 (dolist (i indices match)
                   (if (seq-p match)
                       (setf match (aref (cdr match) i))
                       (return match)))))
             (here (tok)
               ;; the `$name` TOK, for what is written in its place to be
               ;; pointed at: at that place, and for this call (a `$` that
               ;; another macro wrote is where that one put it)
               (let ((new (copy-tok (tok-place tok))))
                 (setf (tok-ctx new) (append (tok-ctx tok) (list mark)))
                 new))
             (given (match name-dollar run &aux (dollar (here name-dollar)))
               ;; RUN is true in `$($name)*` and in `$($name)+`, where what is
               ;; written is a run of the caller's tokens
               (destructuring-bind (kind toks start end) match
                 (flet ((copies (&optional alone site)
                          (loop for i from start below end
                                do (let ((new (copy-tok (svref toks i))))
                                     (when alone (setf (tok-alone new) alone))
                                     (when site (setf (tok-site new) site))
                                     (emit new))))
                        (whole ()
                          ;; What the parser read is one thing, and here
                          ;; because the `$name` is: if nothing comes after
                          ;; it, rustc says just after the `$name` that more
                          ;; was to come. (So it does of a `vis` that matched
                          ;; nothing at all.)
                          (setf last-written dollar)))
                   ;; A name or a lifetime is where it was written, for what
                   ;; it means; but it is here because `$name` is, and that is
                   ;; where rustc points if it should not be (see TOK-PLACE).
                   ;; The same goes for the two tokens around the rest.
                   (cond ((string= kind "tt")
                          (let ((before out))
                            (copies)
                            (unless (or run (= start end))
                              (let ((last out)
                                    (first (loop for cell on out
                                                 when (eq (cdr cell) before) return cell)))
                                (written-as-tree (car first) name-dollar mark)
                                (unless (eq first last)
                                  (written-as-tree (car last) name-dollar mark))))))
                         ((string= kind "ident") (copies :fragment dollar))
                         ((string= kind "lifetime") (copies t dollar))
                         ((let ((first (and (< start end) (svref toks start))))
                            (and first
                                 (eq (tok-kind first) :group-open)
                                 (string= (tok-val first)
                                          (if (string= kind "expr_2021") "expr" kind))
                                 (eql (tree-end toks start) end)))
                          ;; what another macro matched as the same kind, and
                          ;; handed to this one: it is that still, and no more
                          (let ((before out))
                            (copies)
                            ;; (its two ends are here for this `$name` now)
                            (loop for cell on out
                                  when (or (eq cell out) (eq (cdr cell) before))
                                    do (setf (tok-site (car cell)) dollar)
                                  until (eq (cdr cell) before))
                            (whole)))
                         (t (let* ((at (if (< start end) (svref toks start) dollar))
                                   (kind (if (string= kind "expr_2021") "expr" kind))
                                   (open (make-tok :group-open kind (tok-line at) (tok-col at)))
                                   (close (make-tok :group-close kind (tok-line at) (tok-col at))))
                              (setf (tok-alone close) t
                                    (tok-site open) dollar
                                    (tok-site close) dollar)
                              (emit open)
                              (copies)
                              (emit close)
                              (whole)))))))
             (times (el indices)
               ;; how many times the repetition EL is to be written: as many
               ;; as the variables in it were matched, which is to be the same
               ;; for them all
               ;; Each part says how many, (n . name) for the variable that
               ;; sets it, or nothing, or that two of its own parts differ,
               ;; (:differ . what to say): and the first of those to be found
               ;; is what is said, the innermost before what is around it.
               (let ((dollar (sixth el)))   ; (the `(`: there is where rustc points)
                 (labels ((both (a b)
                            (cond ((null a) b)
                                  ((eq (car a) :differ) a)
                                  ((null b) a)
                                  ((eq (car b) :differ) b)
                                  ((= (car a) (car b)) a)
                                  (t (cons :differ
                                           (format nil "meta-variable `~A` repeats ~D time~:P, ~
                                                        but `~A` repeats ~D time~:P"
                                                   (cdr a) (car a) (cdr b) (car b))))))
                          (all (elements)
                            (let ((so-far nil))
                              (dolist (el elements so-far)
                                (setf so-far (both so-far (one el))))))
                          (one (el)
                            (ecase (car el)
                              ((:tok :crate) nil)
                              (:delim (all (third el)))
                              (:seq (all (second el)))
                              (:var
                               (let ((match (matched (second el) indices)))
                                 (and (seq-p match)
                                      (cons (length (cdr match)) (second el))))))))
                   (let ((found (all (second el))))
                     ;; (what is wrong as a macro writes, rustc says of the
                     ;; macro: once, however many calls come to it)
                     (cond ((null found)
                            (rust-error dollar "attempted to repeat an expression containing no ~
                                                syntax variables matched as repeating at this depth"))
                           ((eq (car found) :differ)
                            (rust-error dollar "~A" (cdr found)))
                           ((and (zerop (car found)) (eq (fourth el) :+))
                            (rust-error dollar "this must repeat at least once")))
                     (car found)))))
             (walk (elements indices &optional run)
               (dolist (el elements)
                 (ecase (car el)
                   (:tok (own (second el)))
                   (:delim
                    (own (second el))
                    (walk (third el) indices)
                    (own (fourth el)))
                   (:crate
                    (destructuring-bind (dollar crate) (cdr el)
                      (let ((new (make-tok :ident
                                           (let ((home (rmacro-crate macro)))
                                             (if (eq home *crate*) "crate" (macro-crate-name home)))
                                           (tok-line dollar) (tok-col dollar)
                                           0 6 "$crate")))
                        (setf (tok-ctx new) (append (tok-ctx crate) (list mark))
                              (tok-alone new) t)
                        (emit new))))
                   (:var
                    (destructuring-bind (name dollar) (cdr el)
                      (let ((match (matched name indices)))
                        (when (seq-p match)
                          (rust-error dollar "variable `~A` is still repeating at this depth" name))
                        (given match dollar run))))
                   (:seq
                    (destructuring-bind (inner sep op &rest more) (cdr el)
                      (declare (ignore more))
                      ;; (`$($name)*` and `$($name)+`, but not `$($name)?`)
                      (let ((run (and (null sep) (null (cdr inner))
                                      (eq (car (first inner)) :var)
                                      (not (eq op :?)))))
                        (dotimes (i (times el indices))
                          (when (and sep (plusp i)) (own sep))
                          (walk inner (append indices (list i)) run)))))))))
      (walk (rule-rhs rule) '()))
    (coerce (nreverse (cons (end-token :expansion last-written name-tok) out))
            'simple-vector)))

;;; ------------------------------------------------------------------
;;; Calling a macro

(defun doc-tokens (doc like)
  "The tokens of the attribute that DOC is, a comment among the TOK-DOCS of LIKE:
`#[doc = r\" What it says\"]`, each of them where the comment is."
  (destructuring-bind (inner text line col start end) doc
    (declare (ignore start end))
    (let* ((marks (loop for at = (position #\" text) then (position #\" text :start (1+ at))
                        while at
                        maximize (- (or (position #\# text :start (1+ at) :test #'char/=)
                                        (length text))
                                    at)))
           (marks (make-string (or marks 0) :initial-element #\#))
           (written (format nil "#~:[~;!~][doc = r~A\"~A\"~A]" inner marks text marks))
           (whole (or (gethash (tok-src like) *text-sources*))))
      (when whole (setf (gethash written *text-sources*) whole))
      (let ((tokens (butlast (coerce (tokenize written) 'list))))
        (dolist (tok tokens tokens)
          (setf (tok-line tok) line
                (tok-col tok) col
                (tok-ctx tok) (tok-ctx like)
                (tok-alone tok) (or (tok-alone tok) (eq tok (car (last tokens))))))))))

(defun with-doc-attributes (toks start end)
  "What a macro is given of TOKS, from START up to END, where the bracket is
that the call ends with: a vector, in which a comment that documents something
is the attribute that it stands for."
  (if (notany #'tok-docs (subseq toks start (1+ end)))
      (subseq toks start end)
      (coerce (loop for i from start to end
                    for tok = (svref toks i)
                    append (loop for doc in (reverse (tok-docs tok))
                                 append (doc-tokens doc tok))
                    when (< i end)
                      collect (if (tok-docs tok)
                                  (let ((own (copy-tok tok))) (setf (tok-docs own) '()) own)
                                  tok))
              'simple-vector)))

(defun call-start (toks open name-tok)
  "The token that the call of a macro begins with whose bracket is at OPEN in
TOKS: its name, NAME-TOK, or what comes first of the path to it."
  (let ((i (- open 2)))
    (loop while (and (>= i 2) (tok-is (svref toks (1- i)) :punct "::") (word-tok-p (svref toks (- i 2))))
          do (decf i 2))
    (when (and (>= i 1) (tok-is (svref toks (1- i)) :punct "::")) (decf i))
    (if (>= i 0) (svref toks i) name-tok)))

(defun arm-that-holds (name-tok toks open end)
  "The tokens that `cfg_select!`, called at NAME-TOK, writes: those of the first
of its arms, in TOKS between the bracket at OPEN and the one before END, whose
condition holds, without the braces if it is in any. (Those after it are not
looked at, as rustc would.)"
  (let ((arms (concatenate 'vector (subseq toks (1+ open) (1- end))
                           (list (end-token :arguments (svref toks (- end 2)) name-tok)))))
    (with-expansion (arms)
      (loop
        (when (at-eof)
          (matching-error name-tok
                          "none of the predicates in this `cfg_select` evaluated to true"))
        (let ((holds (if (equal (tok-val (cur)) "_")
                         (next)
                         (cfg-holds-p (parse-cfg-condition)))))
          (expect-punct "=>")
          (let* ((start *pos*)
                 (braces (at-punct "{"))
                 (after (skim-fragment (if braces "tt" "expr") arms start)))
            (when holds
              (let ((arm (if braces (subseq arms (1+ start) (1- after)) (subseq arms start after))))
                (return (concatenate 'vector arm
                                     (list (end-token :expansion (svref arms (1- after))
                                                      name-tok))))))
            (setf *pos* after)
            (accept-punct ",")))))))

(defun expand-call (macro name-tok toks open end)
  "The tokens that MACRO writes for the call whose name is the token
NAME-TOK, and which it is given what stands in TOKS between the bracket at
OPEN and the one before END. NIL for a macro that was defined wrongly, of
which enough has been said."
  (when (eq (rmacro-rules macro) :invalid)
    (return-from expand-call nil))
  (when (eq (rmacro-rules macro) :by-condition)
    (return-from expand-call (arm-that-holds name-tok toks open end)))
  (when (rmacro-function macro)
    (return-from expand-call
      (proc-macro-written macro (call-start toks open name-tok) (svref toks (1- end))
                          (append (coerce (subseq toks (1+ open) (1- end)) 'list)
                                  (only-docs (svref toks (1- end)))))))
  (when (>= *expansion-depth* *recursion-limit*)
    (matching-error name-tok "recursion limit reached while expanding `~A!`" (rmacro-name macro)))
  (let* ((given (with-doc-attributes toks (1+ open) (1- end)))
         (count (length given))
         (args (make-array (1+ count)))
         (furthest nil))
    (replace args given)
    (setf (svref args count)
          (end-token :arguments (and (plusp count) (svref given (1- count))) name-tok))
    (dolist (rule (rmacro-rules macro))
      (multiple-value-bind (outcome found at) (match-rule rule args macro)
        (ecase outcome
          (:success (return-from expand-call (transcribe rule found macro name-tok)))
          ;; (which rustc says of the last thing that the macro was given)
          (:ambiguous
           (matching-error (if (plusp count) (svref args (1- count)) name-tok)
                           "ambiguity: multiple successful parses"))
          ;; of the rules that do not match, the one that got furthest says why
          (:failure (when (or (null furthest) (> at (cdr furthest)))
                      (setf furthest (cons found at)))))))
    (let ((tok (car furthest)))
      (cond ((not (eq (tok-kind tok) :eof))
             (matching-error tok "no rules expected ~A" (token-descr tok)))
            ((zerop count) (matching-error name-tok "unexpected end of macro invocation"))
            (t (matching-error (just-after tok) "unexpected end of macro invocation"))))))

(defun poisoned (tok)
  "An expression to stand where a macro call at TOK could not be expanded."
  (let ((node (mark tok (list :tuple nil))))
    (setf (gethash node *poisoned*) t)
    node))

(defun failed-expansion (tok fmt &rest args)
  "Say what is wrong with the macro call at TOK, with the rest that is found
wrong in the program. => an expression to stand in its place."
  (keep-expansion-error (token-error tok (apply #'format nil fmt args)))
  (poisoned tok))

(defun unknown-macro (tok name from)
  "There is no macro NAME to call at TOK, or none where it is said to be
FROM: `crate::NAME` is, if that is T, and `std::NAME` if it is the name of
the standard library (see MACRO-CALL-AHEAD). A name that means nothing, as
any other may be: unless it is one that means something to Rust, and that is
said instead. => an expression to stand in place of the call."
  (keep-move-errors
   (list (cond ((eq from t)
                (token-error tok (format nil "cannot find `~A` in the crate root" name)
                             :code "E0433"))
               ((consp from)
                (token-error tok (format nil "cannot find `~A` in `~A`" name
                                         (if (macro-crate-name-p (car (last from)))
                                             "$crate"
                                             (car (last from))))
                             :code "E0433"))
               ;; one of the compiler's own, where none of them is read
               ((if from (library-macro-p name from) (own-macro-p name))
                (token-error tok (format nil "`~A!` is not supported here: only where an ~
                                              expression is read"
                                         name)))
               (from
                (token-error tok (format nil "cannot find `~A` in `~A`" name from)
                             :code "E0433"
                             :label (format nil "could not find `~A` in `~A`" name from)))
               (t (token-error tok (format nil "cannot find macro `~A` in this scope" name))))))
  (poisoned tok))

(defun pathed-macro (tok segs)
  "A macro is called at TOK by the path SEGS, which is not one that leads to
a macro here: say so. => an expression to stand in place of the call."
  (let ((name (car (last segs))))
    (keep-move-errors
     (list (token-error
            tok
            (if (member (first segs) '("std" "core" "alloc") :test #'string=)
                (format nil "the standard library's `~{~A~^::~}!` is not supported" segs)
                (format nil "`~{~A~^::~}!` is not supported: a macro is called by its name, ~
                             or as `crate::~A!` if it is exported"
                        segs name)))))
    (poisoned tok)))

(defvar *expansion-watch* nil
  "If true, a function that is called for each call of a macro_rules! macro
as it is expanded, with the token of the macro's name in the call and the
tokens that the macro wrote: how the editor is shown what the call at the
cursor writes (see EXPANSION-AT).")

(defun lost-variable ()
  "An error is being signalled while what a macro wrote is read. If it is
being read at a `$` that a word follows, signal in place of that error that
there is no such variable. For a `$name` that is still there in what a macro
wrote is the name of a variable that the rule's pattern does not have; and
where rustc's parser stops with one before it, that is all rustc says,
whatever it stopped for. But not inside what rustc reads with a care of its
own (see *SAID-THERE*), where it has said what was wrong before it gets as
far as this."
  (unless *said-there*
    (let ((dollar (cur)) (word (la)))
      (when (and (tok-is dollar :punct "$") (word-tok-p word))
        (error (token-error (tok-place dollar)
                            (format nil "cannot find macro parameter `$~A` in this scope"
                                    (tok-val word))))))))

(defun call-with-expansion-of (macro name-tok instead reader)
  "The cursor is at the bracket that opens what MACRO is called with, by the
name NAME-TOK. Go past the call, and read what the macro writes for it with
READER, a function, which is to read all of it. If the call is wrong, or what
was written, that is kept to be said with the rest that is wrong with the
program; and what the function INSTEAD returns stands in for what was to be
read."
  (let* ((open *pos*)
         (end (tree-end *toks* open)))
    (unless end
      (rust-error (la (length *toks*)) "this file contains an unclosed delimiter"))
    (setf *pos* (min end (1- (length *toks*))))
    (handler-case
        (let ((written (expand-call macro name-tok *toks* open end)))
          (when (and written *expansion-watch*)
            (funcall *expansion-watch* name-tok written))
          (if (null written)
              (funcall instead)
              (let ((*expansion-depth* (1+ *expansion-depth*)))
                (with-expansion (written)
                  (multiple-value-prog1
                      (handler-bind ((rust-compile-error
                                       (lambda (e) (declare (ignore e)) (lost-variable))))
                        (funcall reader))
                    (unless (at-eof)
                      (rust-error (cur) "macro expansion ignores ~A and any tokens following"
                                  (token-descr (cur)))))))))
      (rust-compile-error (e)
        (keep-expansion-error e)
        (funcall instead)))))

(defun expand-expression (macro name-tok)
  "A call of MACRO where an expression is read: => the expression it writes."
  (setf *expanded*
        (call-with-expansion-of
         macro name-tok
         (lambda () (poisoned name-tok))
         (lambda ()
           (let ((*macro-scope* *macro-scope*) (*pending-defs* '()))
             (let ((e (parse-expr)))
               (when (at-punct ";")
                 ;; (which rustc says last of all, if it gets that far)
                 (keep-move-errors
                  (list (token-error (next) "trailing semicolon in macro used in expression position"))))
               e))))))

(defun statement-macro ()
  "If a call of a macro_rules! macro stands here as a statement of its own,
`name!(...);` or `name! { ... }`: go past it, and => (:spliced statements
tail), what it writes read as statements, with TAIL the expression that
they end with if they end with one that has no `;`. Else NIL, and nothing is
read: a call that is part of an expression is read as one."
  (multiple-value-bind (k name-tok exported) (macro-call-ahead)
    (when k
      (let* ((open (+ *pos* k 1))
             (end (tree-end *toks* open)))
        (when end
          (let* ((braces (tok-is (svref *toks* open) :punct "{"))
                 (after (svref *toks* (min end (1- (length *toks*)))))
                 (semi (tok-is after :punct ";")))
            (when (or semi
                      (tok-is after :eof)
                      (and braces
                           (not (tok-is after :punct "."))
                           (not (tok-is after :punct "?"))))
              (cond
                (*skim*
                 (when braces
                   (setf *pos* end)
                   (accept-punct ";")
                   (list :spliced '() nil)))
                (t
                 (let ((macro (find-macro (tok-val name-tok) exported (cur))))
                   (when (and macro (not (rmacro-library macro)))
                     (setf *pos* open)
                     (multiple-value-bind (stmts tail)
                         (call-with-expansion-of
                          macro name-tok
                          (lambda () (values '() nil))
                          (lambda () (parse-statement-list #'at-eof)))
                       (when (accept-punct ";")
                         ;; the `;` of the call is that of what the macro ended with
                         (when tail
                           (setf stmts (append stmts (list (mark tail (list :expr tail))))
                                 tail nil)))
                       (list :spliced stmts tail)))))))))))))

(defun parse-macro-elsewhere (context &optional members)
  "A call of a macro where no expression or statement is read: CONTEXT is
:TYPE, :PATTERN, :ITEMS, or :MEMBERS for what an `impl` or a trait holds,
which the function MEMBERS reads. => what the macro writes, read as that: a
type; a pattern; (:spliced :items items); a list of members."
  (multiple-value-bind (k name-tok exported) (macro-call-ahead)
   (let* ((name (tok-val name-tok))
          ;; where the call starts: at its path, if it is called by one
          (at (if exported (cur) name-tok))
          (instead (ecase context
                     (:type (lambda () (list :t-infer)))
                     (:pattern (lambda () (list :p-wild)))
                     (:items (lambda () (list :spliced :items '())))
                     (:members (lambda () '())))))
    (dotimes (i (1+ k)) (next))         ; up to the bracket
    (let ((braces (at-punct "{")))
      (prog1
          (cond
            (*skim* (skip-balanced) (funcall instead))
            ((and (string= name "compile_error") (not (eq exported t)))
             (let ((start *pos*))
               (skip-balanced)
               (compile-error-call at start *pos* (eq context :items))
               (funcall instead)))
            (t
             (let ((macro (find-macro name exported at)))
               (when (and macro (rmacro-library macro))
                 (setf name (rmacro-library macro) exported nil macro nil))
               (cond
                 ;; a literal, by one of those that the compiler has of its own
                 ((and (null macro) (eq context :pattern)
                       (member name '("concat" "stringify" "line" "column" "file" "module_path" "env" "cfg"
                                      "include_str" "include_bytes")
                               :test #'string=)
                       (or (null exported) (library-macro-p name exported)))
                  (list :p-lit (mark at (parse-macro-call name name-tok exported at))))
                 ;; the items of another file
                 ((and (null macro) (eq context :items) (string= name "include")
                       (or (null exported) (library-macro-p name exported)))
                  (let ((items (parse-macro-call name name-tok exported at :items)))
                    (list :spliced :items (if (eq items :none) '() items))))
                 ((null macro)
                  (skip-balanced)
                  (unknown-macro name-tok name exported)
                  (funcall instead))
                 (t
                  (call-with-expansion-of
                   macro name-tok instead
                   (ecase context
                     (:type #'parse-type)
                     (:pattern #'parse-pattern)
                     (:items (lambda ()
                               (list :spliced :items
                                     (loop do (skip-empty-vis)
                                           while (item-begins-p)
                                           append (spliced-items (parse-item))))))
                     (:members members))))))))
        (when (and (member context '(:items :members)) (not braces))
          (accept-punct ";")))))))

;;; ------------------------------------------------------------------
;;; The macros that the compiler has of its own, which the parser answers

(defun compile-error-call (tok start end &optional among-items)
  "compile_error!(\"...\"), whose brackets are at START and before END in
*TOKS*: what it says is wrong with the program, at TOK. AMONG-ITEMS is true
of one that stands where an item of a module does, or of the crate: what a
name means in that module is then in doubt (see *MODULES-IN-DOUBT*). What it
is given is read as an expression is, so that a macro may write the words:
`concat!`, `stringify!`, or one of the program's. They have to be one string."
  (when among-items
    (pushnew (reverse *module-names*) *modules-in-doubt* :test #'equal))
  (let ((*pos* (1+ start)) (*no-struct* nil)
        (close (1- end)))
    (if (>= *pos* close)
        (failed-expansion tok "compile_error! takes 1 argument")
        (let* ((first (cur))
               (given (parse-expr)))
          (accept-punct ",")
          ;; (of more than one thing rustc says so, and then what the first says)
          (when (< *pos* close)
            (keep-expansion-error (token-error tok "compile_error! takes 1 argument")))
          (if (and (consp given) (eq (car given) :lit-str)
                   (not (gethash given *parenthesized*)))
              (failed-expansion tok "~A" (second given))
              (failed-expansion first "argument must be a string literal"))))))

(defun crate-name ()
  "What rustc would call the crate that is being compiled: what its manifest
says, or else after its file."
  (cond ((cdr (assoc "CARGO_CRATE_NAME" *crate-environment* :test #'string=)))
        (*source-file*
         (substitute #\_ #\- (or (pathname-name (pathname *source-file*)) "main")))
        (t "main")))

(defun place-call (name tok)
  "line!(), column!(), file!() and module_path!(), called at TOK."
  (let ((site (call-site tok)))
    (cond ((string= name "line") (list :lit-int (+ (tok-line site) *line-offset*) :u32))
          ((string= name "column") (list :lit-int (tok-col site) :u32))
          ((string= name "file") (list :lit-str (or *source-name* "")))
          (t (list :lit-str (format nil "~A~{::~A~}" (crate-name) (reverse *module-names*)))))))

(defun latest-macros (macros)
  "MACROS, the latest first, without those that a later one of the same name
has taken the place of."
  (let ((seen '()))
    (loop for macro in macros
          for called = (cons (rmacro-kind macro) (rmacro-name macro))
          unless (member called seen :test #'equal)
            collect (progn (push called seen) macro))))
