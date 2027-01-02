;;;; parse-expr.lisp -- expressions, statements, blocks, macro invocations

(in-package :clrust.compiler)

(defparameter *binops*
  ;; token, precedence, AST operator
  '(("||" 3 :or) ("&&" 4 :and)
    ("==" 5 :eq) ("!=" 5 :ne) ("<" 5 :lt) (">" 5 :gt) ("<=" 5 :le) (">=" 5 :ge)
    ("|" 6 :bit-or) ("^" 7 :bit-xor) ("&" 8 :bit-and)
    ("<<" 9 :shl) (">>" 9 :shr)
    ("+" 10 :add) ("-" 10 :sub)
    ("*" 11 :mul) ("/" 11 :div) ("%" 11 :rem)))

(defparameter *assign-ops*
  '(("+=" :add) ("-=" :sub) ("*=" :mul) ("/=" :div) ("%=" :rem)
    ("^=" :bit-xor) ("&=" :bit-and) ("|=" :bit-or) ("<<=" :shl) (">>=" :shr)))

;;; Each of the four readers below may be handed an operand that has been
;;; read already, with all that stands close against it (see
;;; PARSE-POSTFIX-REST), and the token that it began at: the expression is
;;; then read on from there, as it would have been had the reader come to
;;; that operand itself. So a statement that began with a block goes on (see
;;; PARSE-EXPR-ENDING-WITH-ITS-BLOCK).

(defun parse-expr () (parse-assign))

(defun parse-expr-no-struct ()
  (let ((*no-struct* t)) (parse-expr)))

;;; The condition of an `if` or a `while` may be several, with `let`s among
;;; them: `if let Some(depth) = depth && depth > 3 && let Some(..) = ..`.
;;; What is made of such a chain is what a program would write that had none,
;;; an `if` in an `if` (IF-CHAIN, WHILE-CHAIN): no kind of node is only for it.

(defvar *chain-lets* nil
  "While a condition is read, a list that begins with :CHAIN and then has the
`let`s found in it; or with :GUARD, while that of an arm of a `match` is. They
are (:chain-let pattern scrutinee), which is in no tree that a parser hands on
but in such a guard.")

(defun parse-chain-let ()
  "A `let` in a condition, up to the `&&` or the `{` after it."
  (let ((tok (next)) (pat (parse-pattern)))
    (expect-punct "=")
    (let ((node (mark tok (list :chain-let pat (parse-binary 5)))))
      (push node (rest *chain-lets*))
      node)))

(defun let-in-p (node)
  "Is the condition NODE a `let`, or are there any among what its `&&` join?"
  (case (first node)
    (:chain-let t)
    (:binary (and (eq (second node) :and)
                  (or (let-in-p (third node)) (let-in-p (fourth node)))))))

(defun parse-guard ()
  "The condition of an arm of a `match`. It stays as it was written, whatever
`let`s are among what its `&&` join: what they bind is there in the arm."
  (let* ((*chain-lets* (list :guard)) (guard (parse-expr)))
    (labels ((placed (node)
               (cond ((gethash node *parenthesized*) 0)
                     ((eq (first node) :chain-let) 1)
                     ((let-in-p node) (+ (placed (third node)) (placed (fourth node))))
                     (t 0))))
      (when (< (placed guard) (length (rest *chain-lets*)))
        (rust-error (second *chain-lets*) "expected expression, found `let` statement")))
    guard))

(defun parse-condition ()
  "The parts of a condition, each to be asked if the one before it held: an
expression, or a (:chain-let pattern scrutinee)."
  (let* ((*chain-lets* (list :chain)) (condition (parse-expr-no-struct))
         (parts '()) (placed 0))
    (labels ((part (node)
               (cond ((eq (first node) :chain-let) (incf placed) (push node parts))
                     ((let-in-p node) (part (third node)) (part (fourth node)))
                     ;; (two expressions that stand side by side are one)
                     ((and parts (not (eq (first (first parts)) :chain-let)))
                      (push (mark node (list :binary :and (pop parts) node)) parts))
                     (t (push node parts)))))
      (part condition))
    ;; `!let ..`, or `let .. || ..`
    (when (< placed (length (rest *chain-lets*)))
      (rust-error (second *chain-lets*) "expected expression, found `let` statement"))
    (nreverse parts)))

(defun if-parts (parts then)
  "`if` the first of PARTS holds, and then the next, THEN."
  (dolist (part (reverse parts) then)
    (setf then (mark part
                     (if (eq (first part) :chain-let)
                         (list :if-let (second part) (third part) then nil)
                         (list :if part then nil))))))

(defun a-block (at stmts &optional tail)
  (mark at (list :block stmts tail)))

(defun if-chain (parts then else)
  "What `if` PARTS THEN `else` ELSE is. Of several with an ELSE, the ELSE is
what comes after the `if`s in a block, and THEN is what leaves that block:

  'if: { if a { if let P = b { break 'if then } } else }"
  (cond ((and (null (rest parts)) (eq (first (first parts)) :chain-let))
         (list :if-let (second (first parts)) (third (first parts)) then else))
        ((null (rest parts)) (list :if (first parts) then else))
        ((null else) (if-parts parts then))
        ;; (no label of a program's is spelt with a space, and of two chains
        ;; one inside the other each `break` is of the nearest)
        (t (let ((leave (mark then (list :break "if let" then))))
             (list :labeled-block "if let"
                   (a-block (first parts)
                            (list (mark (first parts)
                                        (list :expr (if-parts parts (a-block then '() leave)))))
                            else))))))

(defun while-chain (parts body)
  "What `while` PARTS BODY is: with several,

  loop { if a { if let P = b { body; continue; } } break; }"
  (flet ((statement (at node) (mark at (list :expr (mark at node)))))
    (cond ((and (null (rest parts)) (eq (first (first parts)) :chain-let))
           (list :while-let (second (first parts)) (third (first parts)) body nil))
          ((null (rest parts)) (list :while (first parts) body nil))
          (t (list :loop
                   (a-block body
                            (list (mark (first parts)
                                        (list :expr
                                              (if-parts parts
                                                        (a-block body (list (statement body body)
                                                                            (statement body (list :continue nil)))))))
                                  (statement body (list :break nil nil))))
                   nil)))))

(defun expr-end-p ()
  "True when the current token cannot begin an expression."
  (let ((tok (cur)))
    (or (tok-is tok :eof)
        (eq (tok-kind tok) :group-close)
        (and (eq (tok-kind tok) :punct)
             (member (tok-val tok) '(")" "]" "}" "," ";" "=>" "$") :test #'string=))
        (and *no-struct* (at-punct "{")))))

(defun assignee-pattern-p (lhs)
  "Is LHS, the left-hand side of an `=`, a pattern that takes a value apart:
a tuple, an array, or a struct with its fields?"
  (case (car lhs)
    ((:tuple :array :struct-lit) t)
    (:call (let ((callee (second lhs)))
             (and (eq (car callee) :path)
                  (upper-case-p (char (car (last (second callee))) 0)))))))

(defun destructuring-assignment (tok lhs rhs)
  "`(a, b) = rhs` as the block that Rust makes of it: a `let` that takes RHS
apart into variables of its own, `%0` and `%1`, then an assignment to each
place from its variable, from left to right."
  (let ((places '()))
    (labels ((place (expr)
               (let ((name (format nil "%~D" (length places))))
                 (push (cons name expr) places)
                 (list :p-bind name nil nil nil)))
             (pattern (expr)
               (mark expr
                     (cond ((equal expr '(:path ("_") nil)) (list :p-wild))
                           ((equal expr '(:range nil nil nil)) (list :p-rest))
                           ((not (assignee-pattern-p expr)) (place expr))
                           (t (ecase (car expr)
                                (:tuple (list :p-tuple (mapcar #'pattern (second expr))))
                                (:array (list :p-slice (mapcar #'pattern (second expr))))
                                (:call (list :p-tuple-struct (second (second expr))
                                             (mapcar #'pattern (third expr))))
                                (:struct-lit
                                 (destructuring-bind (segs fields base &optional targs) (cdr expr)
                                   (declare (ignore targs))
                                   (when (and base (not (eq (car base) :rest)))
                                     ;; (it may end with `..` alone, and no more)
                                     (rust-error base "functional record updates are not allowed in ~
                                                       destructuring assignments"))
                                   (list :p-struct segs
                                         (loop for (name value) in fields
                                               collect (list name (pattern value)))
                                         (and base t)))))))))
             (store (name place)
               (mark place (list :expr (mark place (list :assign place
                                                         (mark place (list :path (list name) nil))))))))
      (let ((taken (mark tok (list :let (pattern lhs) nil rhs nil))))
        (list :block
              (cons taken (loop for (name . place) in (reverse places) collect (store name place)))
              nil)))))

(defun parse-assign (&optional operand (start (cur)))
  (let* ((lhs (parse-range operand start)) (tok (cur)))
    (cond ((accept-punct "=")
           (let ((rhs (parse-assign)))
             (mark tok (if (assignee-pattern-p lhs)
                           (destructuring-assignment tok lhs rhs)
                           (list :assign lhs rhs)))))
          ((and (eq (tok-kind tok) :punct) (assoc (tok-val tok) *assign-ops* :test #'string=))
           (next)
           (mark tok (list :op-assign (second (assoc (tok-val tok) *assign-ops* :test #'string=))
                           lhs (parse-assign))))
          (t lhs))))

(defun parse-range (&optional operand (tok (cur)))
  (let ((lo (if (and (null operand) (or (at-punct "..") (at-punct "..=")))
                nil
                (parse-binary 3 operand))))
    (cond ((or (at-punct "..") (at-punct "..="))
           (let* ((dots (next))
                  (inclusive (string= (tok-val dots) "..="))
                  ;; there is a high end if an expression may begin here: and
                  ;; in `for i in 0.. { }` the brace is the loop's
                  (hi (and (can-begin-expr-p (cur))
                           (not (and *no-struct* (at-punct "{")))
                           (parse-binary 3))))
             (when (and inclusive (null hi))
               (error (token-error dots "inclusive range with no end" :code "E0586")))
             (mark tok (list :range lo hi inclusive))))
          (t lo))))

(defun parse-binary (min-prec &optional operand)
  (let ((lhs (parse-cast operand))
        (compared nil))                 ; the token of a comparison just read
    (loop
      (let* ((tok (cur))
             (entry (and (eq (tok-kind tok) :punct)
                         (assoc (tok-val tok) *binops* :test #'string=))))
        (unless (and entry (>= (second entry) min-prec)) (return lhs))
        ;; `a < b < c` is nothing in Rust, which rustc says of the first of the two
        (when (= (second entry) 5)
          (when compared
            (rust-error compared "comparison operators cannot be chained"))
          (setf compared tok))
        (next)
        (let ((rhs (parse-binary (1+ (second entry)))))
          (setf lhs (mark tok (list :binary (third entry) lhs rhs))))))))

(defun parse-cast (&optional operand)
  (let ((e (or operand (parse-unary))))
    (loop while (at-kw "as")
          do (let ((tok (next)))
               (setf e (mark tok (list :cast e (let ((*type-ends-at-plus* t))
                                                 (parse-type)))))))
    e))

(defun parse-lent ()
  "What stands after a `&`: where a range without a start does, all of that."
  (if (or (at-punct "..") (at-punct "..=")) (parse-range) (parse-unary)))

(defun raw-borrow (tok mut operand)
  "`&raw const OPERAND`, or `&raw mut OPERAND`, at TOK: the pointer that a
reference to the place would be cast to."
  (mark tok (list :cast (mark tok (list :ref mut operand t))
                  (list :t-ptr mut (list :t-infer)))))

(defun parse-raw-borrow (tok)
  "After the `&` TOK, at the `raw` of a `&raw const x` or a `&raw mut x`."
  (next)
  (let ((mut (string= (tok-val (next)) "mut")))
    (raw-borrow tok mut (parse-unary))))

(defun parse-unary ()
  (let ((tok (cur)))
    (cond ((accept-punct "-") (mark tok (list :unary :neg (parse-unary))))
          ((accept-punct "!") (mark tok (list :unary :not (parse-unary))))
          ((accept-punct "*") (mark tok (list :unary :deref (parse-unary))))
          ((accept-punct "&")
           (let ((mut (and (accept-kw "mut") t)))
             (if (and (not mut) (at-ident "raw")
                      (or (tok-is (la) :kw "const") (tok-is (la) :kw "mut")))
                 (parse-raw-borrow tok)
                 (mark tok (list :ref mut (parse-lent))))))
          ((accept-punct "&&")
           (let ((mut (and (accept-kw "mut") t)))
             (mark tok (list :ref nil (mark tok (list :ref mut (parse-lent)))))))
          (t (parse-postfix-rest (parse-primary))))))

(defun parse-element ()
  "One of a list of expressions, an argument or an element, where attributes
may stand in front of it. => NIL if a #[cfg] leaves it out."
  (if (attribute-start-p)
      (let ((attrs (parse-attributes)))
        (cond ((cfg-off-p attrs) (setf *pos* (skim *toks* *pos* #'parse-expr)) nil)
              (t (let ((*lint-levels* (lint-levels-with attrs))) (parse-expr)))))
      (parse-expr)))

(defmacro element-list ((close))
  "The expressions of a list, up to the punctuation CLOSE (consumed)."
  `(remove nil (comma-list (,close) (parse-element))))

(defun parse-args ()
  "After `(`: comma-separated expressions up to `)`."
  (let ((*no-struct* nil))
    (element-list (")"))))

(defun awaited (tok e)
  "`e.await`, where TOK is the `await`; or nothing, where rustc says that it
cannot be."
  (when (at-punct "(")
    (said-reading (cur) "incorrect use of `await`")
    (next)
    (parse-args))
  (cond (*in-async* (awaited-expr tok e))
        (t (keep-expansion-error
            (token-error (tok-place tok)
                         "`await` is only allowed inside `async` functions and blocks"
                         :code "E0728"))
           (poisoned tok))))

(defun awaited-expr (tok e)
  "`e.await`, where TOK is the `await`, is what Rust says that it is:

    match IntoFuture::into_future(e) {
        mut future => loop {
            match Future::poll(Pin::new_unchecked(&mut future), context) {
                Poll::Ready(value) => break value,
                Poll::Pending => the function stops here, until it is polled
            }
        }
    }

The loop is an `:awaited` of the poll."
  (flet ((at (node) (mark tok node)))
    (let ((future "the future"))        ; (which no program can name)
      (at (list :match
                (at (list :call (at (list :path (copy-list *into-future*) nil))
                          (list e)))
                (list (list (at (list :p-bind future t nil nil))
                            nil
                            (at (list :awaited
                                      (at (list :call
                                                (at (list :path (list "std" "future" "Future" "poll")
                                                          nil))
                                                (list (at (list :pinned
                                                                (at (list :ref t
                                                                          (at (list :path (list future)
                                                                                    nil))))))
                                                      (at (list :context))))))))))))))

(defun async-block-ahead-p ()
  "Is the cursor at the `async` of an `async { .. }` or an `async move { .. }`?"
  (and (at-ident "async")
       (or (tok-is (la) :punct "{")
           (and (tok-is (la) :kw "move") (tok-is (la 2) :punct "{")))))

(defun async-closure-ahead-p ()
  "Is the cursor at the `async` of an `async |x| ..` or an `async move |x| ..`?"
  (and (at-ident "async")
       (let ((after (if (tok-is (la) :kw "move") (la 2) (la))))
         (or (tok-is after :punct "|") (tok-is after :punct "||")))))

(defun parse-async-closure ()
  "`async |a, b| body` is `|a, b| async { body }`, where the block takes what
the closure is given. What the closure has taken the block is lent, unless it
moves that out: so that one that is written with `move` can be called again."
  (let* ((tok (next)) (move (and (accept-kw "move") t)))
    (destructuring-bind (params ret body . more) (rest (parse-closure move t))
      (declare (ignore more))
      (multiple-value-bind (params body) (async-body tok params body)
        (let ((inner (second (third body))))
          (setf (fifth inner) (mapcar (lambda (param) (second (first param))) params)))
        (mark tok (list :closure params (and ret (mark tok (list :t-async ret))) body move))))))

(defun parse-async-block ()
  (let* ((tok (next))
         (move (and (accept-kw "move") t)))
    (mark tok (list :async
                    (mark tok (list :closure '() nil (let ((*in-async* t)) (parse-block)) move))
                    nil))))

(defun parse-postfix-rest (e)
  (loop
    (let ((tok (cur)))
      (cond
        ((accept-punct "?") (setf e (mark tok (list :try e))))
        ((and (at-punct ".") (tok-is (la) :ident "await"))
         (next)
         (setf e (awaited (next) e)))
        ((accept-punct ".")
         ;; (where the name is, is noted on the cons that holds it: see NAME-LOC)
         (cond ((tok-is (cur) :int)
                (let ((ntok (cur)))
                  (setf e (mark tok (list :field e (princ-to-string (car (tok-val (next)))))))
                  (mark ntok (cddr e))))
               ;; neither a name nor a number: rustc says so, and reads on
               ;; as if there had been no `.`
               ((member (tok-kind (cur)) '(:punct :str :bytes :c-str :char :lifetime))
                (keep-expansion-error
                 (token-error (tok-place (cur))
                              (format nil "unexpected token: ~A" (token-descr (cur))))))
               (t
                (let* ((ntok (cur)) (name (expect-ident)) (targs nil))
                  (when (and (at-punct "::") (open-angle-p (la)))
                    (next)
                    (accept-open-angle)
                    (setf targs (parse-generic-args)))
                  (if (accept-punct "(")
                      (setf e (mark tok (list :method-call e name targs (parse-args))))
                      (setf e (mark tok (list :field e name))))
                  (mark ntok (cddr e))))))
        ((accept-punct "(")
         (setf e (mark tok (list :call e (let ((*said-there* t)) (parse-args))))))
        ((accept-punct "[")
         (let ((idx (let ((*no-struct* nil)) (parse-expr))))
           (expect-punct "]")
           (setf e (mark tok (list :index e idx)))))
        (t (return e))))))

;;; ------------------------------------------------------------------
;;; Primary expressions

(defun parse-primary ()
  (let* ((tok (cur))
         (node
           (case (tok-kind tok)
            (:int (next) (note-literal-lint (list :lit-int (car (tok-val tok)) (cdr (tok-val tok)))))
            (:float (next) (note-literal-lint (list :lit-float (car (tok-val tok)) (cdr (tok-val tok)))))
            ;; (the names in the braces of a format string are the string's)
            (:str (next) (note-hygiene tok (list :lit-str (tok-val tok))))
            (:bytes (next) (list :lit-bytes (tok-val tok)))
            (:c-str (next) (c-string tok))
            (:char (next) (list :lit-char (tok-val tok)))
            (:lifetime
             (next)
             (when (keyword-lifetime-p tok)
               (rust-error (tok-itself tok) "labels cannot use keyword names"))
             (let* ((colon (accept-punct ":"))
                    (after (cur)))
               ;; (rustc says both of `'a 1`, and this first)
               (unless (or (at-punct "{") (at-group "block") (some-kw '("loop" "while" "for")))
                 (rust-error after "expected `while`, `for`, `loop` or `{` after a label"))
               (unless colon
                 (rust-error after "labeled expression must be followed by `:`")))
             (let ((e (parse-primary)))
               (unless (member (car e) '(:loop :while :while-let :for :block))
                 (rust-error tok "a label must be followed by a loop"))
               ;; the label is always the last element of a loop node
               (note-hygiene tok
                             (if (eq (car e) :block)
                                 (list :labeled-block (tok-val tok) e)
                                 (append (butlast e) (list (tok-val tok)))))))
            (:kw (parse-keyword-expr tok))
            (:punct (parse-punct-expr tok))
            (:ident (cond ((async-block-ahead-p) (parse-async-block))
                          ((async-closure-ahead-p) (parse-async-closure))
                          (t (parse-path-expr tok))))
            (:group-open (parse-matched-expr tok))
            (t (expression-expected tok)))))
    ;; (what a macro wrote is where the macro's tokens say, not where the call is)
    (if (eq node *expanded*) node (mark tok node))))

(defun parse-matched-expr (tok)
  "What a macro matched, where an expression is read: an expression, a
literal, a block or a path, each whole whatever stands beside it. Nothing
else that a macro matches is an expression: not a type, though it be a path.
A path is whole, too, so a `!` after it calls no macro: but for the path
that a statement begins with, which rustc reads as it reads a name there."
  (cond ((at-group "expr" "literal") (in-group (parse-expr)))
        ((at-group "block") (parse-block))
        ((at-group "path")
         (multiple-value-bind (k name-tok)
             (and *statement-start*
                  (eq *toks* (car *statement-start*))
                  (= *pos* (cdr *statement-start*))
                  (macro-call-ahead t))
           (cond (k (dotimes (i (1+ k)) (next))
                    (parse-macro-call (tok-val name-tok) name-tok))
                 (t (in-group (let ((outside (accept-punct "::"))) ; ::std::mem::swap
                                (parse-path-expr (cur) t outside)))))))
        ((at-group "ty") (misplaced-type tok "expression"))
        (t (expression-expected tok))))

(defun misplaced-type (tok what)
  "A type that a macro matched stands at TOK, where WHAT is read, an
\"expression\" or a \"pattern\": say that it may not, as rustc does."
  (if (tok-is (svref *toks* (min (tree-end *toks* *pos*) (1- (length *toks*)))) :punct "::")
      ;; `$t::new()`, which is to be `<$t>::new()`
      (rust-error tok "missing angle brackets in associated item path")
      (rust-error tok "expected ~A, found `ty` metavariable" what)))

(defun parse-punct-expr (tok)
  (cond
    ((attribute-start-p)
     (error (token-error (tok-itself tok) "attributes on expressions are experimental" :code "E0658")))
    ((accept-punct "(")
     (let ((*no-struct* nil) (elts '()) (trailing nil) (*said-there* t))
       (loop until (accept-punct ")")
             do (let ((elt (parse-element))) (when elt (push elt elts)))
                (setf trailing (and (accept-punct ",") t))
                (unless (or trailing (at-punct ")")) (expect-punct ",")))
       (cond ((and (= (length elts) 1) (not trailing))
              (when (consp (first elts))
                (setf (gethash (first elts) *parenthesized*) t))
              (first elts))
             (t (list :tuple (nreverse elts))))))
    ((accept-punct "[")
     (let ((*no-struct* nil))
       (if (accept-punct "]")
           (list :array nil)
           (let ((first (parse-element)))
             (cond ((accept-punct ";")
                    (let ((n (parse-expr)))
                      (expect-punct "]")
                      (list :array-repeat first n)))
                   (t (unless (at-punct "]") (expect-punct ","))
                      (list :array (remove nil (cons first (element-list ("]")))))))))))
    ((at-punct "{") (parse-block))
    ((or (at-punct "|") (at-punct "||")) (parse-closure))
    ;; ::std::mem::swap, a path from outside the crate
    ((at-punct "::")
     (next)
     (unless (at-ident) (identifier-expected (cur)))
     (parse-path-expr (cur) nil t))
    ((accept-open-angle)
     ;; <Type as Trait>::name, a path that says which impl it means;
     ;; <Type as Trait>::name::<T>, when the function has type parameters too;
     ;; <Type as Trait>::Part::name, which is <<Type as Trait>::Part>::name
     (let* ((ty (parse-type))
            (trait (and (accept-kw "as") (parse-type))))
       (expect-close-angle)
       (expect-punct "::")
       (loop while (and (at-ident) (tok-is (la) :punct "::") (tok-is (la 2) :ident))
             do (setf ty (mark tok (list :t-qpath ty trait (expect-ident)))
                      trait nil)
                (expect-punct "::"))
       (let* ((named (cur))
              (name (expect-ident))
              (targs nil))
         (when (and (at-punct "::") (open-angle-p (la)))
           (next)
           (accept-open-angle)
           (setf targs (parse-generic-args)))
         (let ((node (list :qpath ty trait name targs)))
           ;; (the cons that holds the name stands for it, as in a path: NAME-LOC)
           (mark named (cdddr node))
           node))))
    (t (expression-expected tok))))

(defun parse-keyword-expr (tok)
  (let ((kw (tok-val tok)))
    (cond
      ((string= kw "true") (next) (list :lit-bool t))
      ((string= kw "false") (next) (list :lit-bool nil))
      ((string= kw "if") (parse-if))
      ((string= kw "match") (parse-match))
      ((string= kw "loop") (next) (list :loop (parse-block) nil))
      ((string= kw "while")
       (next)
       (let ((parts (parse-condition)))
         (while-chain parts (parse-block))))
      ((and (string= kw "let") *chain-lets*
            (or *no-struct* (eq (first *chain-lets*) :guard)))
       (parse-chain-let))
      ((string= kw "for")
       (next)
       (let ((pat (parse-pattern)))
         (expect-kw "in")
         (let ((iter (parse-expr-no-struct)))
           (list :for pat iter (parse-block) nil))))
      ((string= kw "unsafe")
       (next)
       ;; (the block that was read is a node of its own already, with its marks)
       (nconc (parse-block) (list t)))
      ;; `const { .. }`, which is worked out where it stands here
      ((const-block-ahead-p)
       (next)
       (nconc (parse-block) (list :const)))
      ((string= kw "return")
       (next)
       (list :return (if (expr-end-p) nil (parse-expr))))
      ((string= kw "break")
       (next)
       (let* ((label (and (tok-is (cur) :lifetime) (next)))
              (node (list :break (and label (tok-val label)) (if (expr-end-p) nil (parse-expr)))))
         (when label (mark label (cdr node))) ; (where the label is: see FIND-LOOP)
         (if label (note-hygiene label node) node)))
      ((string= kw "continue")
       (next)
       (let* ((label (and (tok-is (cur) :lifetime) (next)))
              (node (list :continue (and label (tok-val label)))))
         (when label (mark label (cdr node)))
         (if label (note-hygiene label node) node)))
      ((string= kw "move") (next) (parse-closure t))
      (t (expression-expected tok)))))

(defun parse-if ()
  (expect-kw "if")
  (flet ((else-part ()
           (when (accept-kw "else")
             (if (at-kw "if")
                 (let ((tok (cur))) (mark tok (parse-if)))
                 (parse-block)))))
    (let* ((parts (parse-condition)) (then (parse-block)))
      (if-chain parts then (else-part)))))

(defun parse-match ()
  (expect-kw "match")
  (let ((scrut (parse-expr-no-struct)) (arms '()))
    (expect-punct "{")
    (let ((*no-struct* nil) (*said-there* t))
      (loop until (accept-punct "}")
            do (let* ((attrs (parse-attributes))
                      (pat (parse-pattern))
                      (guard (and (accept-kw "if") (parse-guard))))
                 (expect-punct "=>")
                 (let ((body (parse-expr-ending-with-its-block)))
                   (unless (cfg-off-p attrs) ; an arm that a #[cfg] leaves out
                     (push (list pat guard body) arms))
                   (unless (accept-punct ",")
                     (unless (or (at-punct "}") (block-like-p body))
                       (rust-error (cur) "expected `,` or `}` after match arm, found ~A"
                                   (describe-tok (cur)))))))))
    (list :match scrut (nreverse arms))))

(defun parse-closure (&optional move async)
  "MOVE: it was written `move |..| ..`, and takes what it mentions by value.
ASYNC: an `async` was in front of it."
  (let ((params '()))
    (cond ((accept-punct "||"))
          (t (expect-punct "|")
             (loop until (accept-punct "|")
                   do (let* ((off (left-out-p)) (pat (parse-pattern-1))
                             (type (and (accept-punct ":") (parse-type))))
                        (unless off (push (list pat type) params)))
                      (unless (at-punct "|") (expect-punct ",")))))
    (let* ((ret (and (accept-punct "->") (parse-type)))
           (body (let ((*in-async* async)) (if ret (parse-block) (parse-expr)))))
      (list :closure (nreverse params) ret body move))))

(defun parse-path-expr (tok &optional matched outside)
  "A path is (:path segments type-arguments [type-arguments-of-the-type]):
`largest::<i32>` has the first kind, `Pair::<i32>::new` the second. MATCHED
is true of a path that a macro matched as one: it is all there is to read,
and it may be written as a type is, `Vec<u8>` for `Vec::<u8>`. OUTSIDE is
true of one that has `::` in front (see ROOTED)."
  (let ((segs (list (expect-ident))) (toks (list tok)) (targs nil) (type-targs nil)
        (generics nil))                 ; the `<` of the first types that the path is given
    (loop while (or (at-punct "::") (and matched (at-open-angle)))
          do (unless (at-open-angle) (next))
             (cond ((at-open-angle)
                    (unless generics (setf generics (cur)))
                    (accept-open-angle)
                    (setf targs (parse-generic-args)))
                   (t (when targs       ; those belonged to the type before this name
                        (setf type-targs targs targs nil))
                      (push (cur) toks)
                      (push (expect-ident) segs))))
    (let ((name-tok (first toks)))      ; (the last name's)
      (setf segs (mark-segments (nreverse segs) (nreverse toks)))
      (when outside (rooted segs))
      (cond
        (matched
         (cond (type-targs (list :path segs targs type-targs))
               ((cdr segs) (list :path segs targs))
               (t (note-hygiene tok (list :path segs targs)))))
        ;; macro invocation: name!(...), crate::name!(...), std::name!(...)
        ((and (at-punct "!")
              (let ((from (macro-from (butlast segs) (car (last segs)))))
                (or (atom from)
                    (macro-by-path from (car (last segs)))
                    (crate-asked-for (first from))))
              (null targs)
              (member (tok-val (la)) '("(" "[" "{") :test #'equal)
              (eq (tok-kind (la)) :punct))
         ;; (the call starts at the path, and that at its `::` if it has one in front)
         (let ((at (if (and (cdr segs) (>= *pos* 4) (tok-is (svref *toks* (- *pos* 4)) :punct "::"))
                       (svref *toks* (- *pos* 4))
                       tok)))
           (next)
           (parse-macro-call (car (last segs)) name-tok
                             (macro-from (butlast segs) (car (last segs)))
                             at)))
        ;; a macro by any other path, which Rust has for one that a `use`
        ;; made an item of: and here a macro is no item
        ((and (at-punct "!") (cdr segs) (null targs) (null type-targs)
              (member (tok-val (la)) '("(" "[" "{") :test #'equal)
              (eq (tok-kind (la)) :punct))
         (next)
         (skip-balanced)
         (pathed-macro name-tok segs))
        ;; the name of a macro, and no brackets after its `!`
        ((and (at-punct "!") (not (plain-bracket-p (la))))
         (next)
         (no-macro-brackets))
        ;; (nor is a macro given types, as a function can be)
        ((and (at-punct "!") generics)
         (rust-error generics "generic arguments in macro path"))
        ;; struct literal: Name { ... }
        ((and (at-punct "{") (not *no-struct*))
         (next)
         (parse-struct-literal segs targs))
        (type-targs (list :path segs targs type-targs))
        ;; (one name may be a variable's: and a macro's variables are its own)
        ((cdr segs) (list :path segs targs))
        (t (note-hygiene tok (list :path segs targs)))))))

(defun parse-struct-literal (segs targs)
  "After the `{` of `Name { field: value, .. }`."
  (let ((fields '()) (base nil) (*no-struct* nil) (*said-there* t))
    (loop until (accept-punct "}")
          do (cond ((accept-punct "..")
                    ;; `..` and no more: the rest of the fields, where the
                    ;; struct is one that is assigned to. (Where it is not,
                    ;; something is missing just after the `..`.)
                    (setf base (if (at-punct "}")
                                   (mark (after-token (la -1)) (list :rest))
                                   (parse-expr))))
                   (t (let* ((attrs (parse-attributes))
                             (ftok (cur))
                             (name (if (tok-is ftok :int)
                                       (princ-to-string (car (tok-val (next))))
                                       (expect-ident)))
                             (value (if (accept-punct ":")
                                        (parse-expr)
                                        (note-hygiene ftok (mark ftok (list :path (list name) nil))))))
                        (unless (cfg-off-p attrs) ; a field that a #[cfg] leaves out
                          (push (mark ftok (list name value)) fields)))))
             (unless (at-punct "}") (expect-punct ",")))
    (list :struct-lit segs (nreverse fields) base targs)))

(defun c-string (tok)
  "What the literal TOK, `c\"text\"`, stands for: a CStr of its bytes."
  (flet ((marked (node) (mark tok node)))
    (marked
     (list :block '()
           (marked (list :call
                         (marked (list :path (rooted (list "std" "ffi" "CStr"
                                                           "from_bytes_with_nul_unchecked"))
                                       '()))
                         (list (marked (list :lit-bytes (tok-val tok))))))
           t))))

(defun expression-expected (tok)
  "Signal that an expression was to begin at TOK, and none does: in rustc's words."
  (cond ((and (eq (tok-kind tok) :kw) (string= (tok-val tok) "let"))
         (rust-error tok "expected expression, found `let` statement"))
        ((not (eq (tok-kind tok) :eof))
         (rust-error tok "expected expression, found ~A" (token-descr tok)))
        ;; (at the end of what there is, rustc says so just after the last of it)
        ((eq (tok-val tok) :expansion)
         (rust-error (just-after tok)
                     "macro expansion ends with an incomplete expression: expected expression"))
        ;; (and has words of its own for the end of what a macro was given)
        (t (rust-error (just-after tok) "expected expression, found ~A" (describe-tok tok)))))

(defun concat-piece ()
  "One of the literals that concat! is given, as the text that it adds."
  (when (at-group "literal" "expr")     ; what a macro matched as one
    (return-from concat-piece (in-group (concat-piece))))
  (let* ((tok (cur))
         (minus (and (at-punct "-") (member (tok-kind (la)) '(:int :float)) (next)))
         (lit (cur)))
    (flet ((signed (text) (if minus (concatenate 'string "-" text) text)))
      (case (tok-kind lit)
        (:int (next) (signed (princ-to-string (car (tok-val lit)))))
        (:float
         (next)
         ;; as it was written, without what says how wide it is
         (let* ((text (remove #\_ (tok-text lit)))
                (suffix (cdr (tok-val lit)))
                (bare (if suffix (subseq text 0 (- (length text) 3)) text)))
           (signed bare)))
        (:str (next) (tok-val lit))
        (:char (next) (string (tok-val lit)))
        (:bytes (rust-error lit "cannot concatenate a byte string literal"))
        (t
         (let ((e (parse-expr)))
           (case (car e)
             (:lit-str (second e))
             (:lit-bool (if (second e) "true" "false"))
             (:lit-int (princ-to-string (second e)))
             (:lit-char (string (second e)))
             (t (rust-error tok "expected a literal")))))))))

(defparameter *checked-macros*
  '("println" "print" "eprintln" "eprint" "format" "format_args" "write" "writeln"
    "panic" "unreachable" "todo" "unimplemented" "assert" "debug_assert"
    "assert_eq" "assert_ne" "debug_assert_eq" "debug_assert_ne" "dbg" "lisp")
  "The macros that are no business of the parser's but to read what they are
given as expressions: the checker knows what each makes of those.")

(defun own-macro-p (name)
  "Is NAME! a macro that the compiler has of its own, to be called where an
expression is read?"
  (and (or (member name *checked-macros* :test #'string=)
           (member name '("concat" "cfg" "try" "vec" "matches" "stringify" "line" "column" "file"
                          "module_path" "compile_error" "env" "option_env" "addr_of" "addr_of_mut"
                          "pin" "ready" "include" "include_str" "include_bytes" "cfg_select")
                   :test #'string=))
       t))

(defun library-macro-p (name library)
  "Is NAME! one of those macros, and one that the standard library has by
the path LIBRARY, \"std\", \"core\" or \"alloc\"? `core` has none that
prints, or that makes a String or a Vec; `alloc` has the two that make those,
and no other; `lisp!` is nobody's but ours, and those of a module are not
its (see *MACROS-OF-MODULES*). By any other path, a list, it has none."
  (and (own-macro-p name)
       (stringp library)
       (not (member name '("lisp" "addr_of" "addr_of_mut" "pin" "ready") :test #'string=))
       (let ((heap (member name '("format" "vec") :test #'string=)))
         (cond ((string= library "std") t)
               ((string= library "alloc") heap)
               (t (not (or heap
                           (member name '("println" "print" "eprintln" "eprint" "dbg")
                                   :test #'string=))))))))

(defun parse-environment-call (name at close)
  "What `env!` or `option_env!`, NAME, is given, up to CLOSE. => the value
that the variable has as this is compiled: a string, or the option of one."
  (let* ((start (cur)) (args (comma-list (close) (parse-expr)))
         (value (and (eq (first (first args)) :lit-str)
                     (environment-value (second (first args))))))
    (flet ((wrong (where fmt &rest args)
             (keep-expansion-error (token-error where (apply #'format nil fmt args)))
             (poisoned at))
           (of-option (name &optional types)
             (list :path (rooted (list "std" "option" "Option" name)) types)))
      (cond ((or (null args) (cddr args) (and (cdr args) (string= name "option_env")))
             (wrong at "~:[option_env! takes 1 argument~;`env!()` takes 1 or 2 arguments~]"
                    (string= name "env")))
            ((notevery (lambda (arg) (eq (first arg) :lit-str)) args)
             (wrong start "expected string literal"))
            ((string= name "option_env")
             (if value
                 (list :call (mark at (of-option "Some")) (list (mark at (list :lit-str value))))
                 (of-option "None" (list '(:t-ref nil (:t-path ("str") nil))))))
            (value (list :lit-str value))
            ((second args) (wrong at "~A" (second (second args))))
            (t (wrong at "environment variable `~A` not defined at compile time"
                      (second (first args))))))))

(defun parse-include-call (name at close as)
  "What `include!`, `include_str!` or `include_bytes!`, NAME, called at AT, is
given, up to CLOSE: the path of a file, from the folder of the file that the
call is in. => what stands for the call; for `include!`, that is the
expression in the file, or its items where AS is :ITEMS, and :NONE if it
could not be read."
  (let* ((start (cur)) (args (comma-list (close) (parse-expr)))
         (path (and (eq (first (first args)) :lit-str) (second (first args)))))
    (flet ((said (node) (if (eq as :items) :none node)))
      (cond ((/= (length args) 1) (said (failed-expansion at "~A! takes 1 argument" name)))
            ((null path) (said (failed-expansion start "argument must be a string literal")))
            ((string= name "include_str")
             (let ((text (text-of-file path at))) (if (stringp text) (list :lit-str text) text)))
            ((string= name "include_bytes")
             (let ((bytes (bytes-of-file path at)))
               (if (vectorp bytes) (list :lit-bytes bytes) bytes)))
            ((eq as :items)
             (let ((items '()))
               (if (call-with-included-file
                    path at (lambda (text) (setf items (parse-included-items text)) t))
                   items
                   :none)))
            (t (let ((*included-at* (tok-loc at)))
                 (or (call-with-included-file path at #'parse-included-expression)
                     (poisoned at))))))))

(defun parse-macro-call (name tok &optional from (at tok) as)
  "A call of the macro NAME, where an expression is read: TOK is its name,
and the bracket that opens what it is given comes next. FROM is T of
`crate::name!(...)`, and the library's name of `std::name!(...)`: see
MACRO-CALL-AHEAD; AT is the token that the call starts at, and AS is for
`include!` (see PARSE-INCLUDE-CALL). A macro_rules!
macro writes the expression, and what it wrote is read in place of the call;
the rest are known here or to the checker."
  (when *skim*                          ; where it ends is all that is asked
    (skip-balanced)
    (return-from parse-macro-call (list :tuple nil)))
  (let ((macro (find-macro name from at)))
    (cond ((null macro))
          ((library-macro-meant macro) (setf name (library-macro-meant macro) from nil))
          (t (return-from parse-macro-call (expand-expression macro tok)))))
  (let ((start *pos*) (end (tree-end *toks* *pos*)))
    (unless end (rust-error (la (length *toks*)) "this file contains an unclosed delimiter"))
    (flet ((given () (tokens-string *toks* (1+ start) (1- end)))
           (taken () (setf *pos* end)))
      (cond
        ((cond ((eq from t))
               (from (not (library-macro-p name from)))
               (t (not (or (own-macro-p name) (lisp-macro-p name)))))
         (taken)
         (return-from parse-macro-call (unknown-macro tok name from)))
        ((string= name "stringify")     ; its tokens, said again: they are not read
         (taken)
         (return-from parse-macro-call (list :lit-str (given))))
        ((string= name "compile_error")
         (taken)
         (return-from parse-macro-call
           (compile-error-call at start end (and *statement-head* (eq at *statement-head*)))))
        ((member name '("line" "column" "file" "module_path") :test #'string=)
         (taken)
         (return-from parse-macro-call (place-call name tok))))))
  (let* ((open (tok-val (next)))
         (close (cond ((string= open "(") ")") ((string= open "[") "]") (t "}")))
         (*no-struct* nil)
         ;; (the macros that Rust has read what they are given in ways of
         ;; their own)
         (*said-there* t))
    (cond
      ((string= name "concat")          ; what its literals say, end to end
       (list :lit-str
             (apply #'concatenate 'string (comma-list (close) (concat-piece)))))
      ((member name '("env" "option_env") :test #'string=)
       (parse-environment-call name at close))
      ((member name '("include" "include_str" "include_bytes") :test #'string=)
       (parse-include-call name at close as))
      ((string= name "cfg")             ; answered here, like the attribute
       (let ((holds (cfg-holds-p (parse-cfg-condition))))
         (accept-punct ",")
         (expect-punct close)
         (list :lit-bool holds)))
      ((member name '("addr_of" "addr_of_mut") :test #'string=)
       (let ((e (parse-expr)))          ; what `&raw const e` was before Rust 1.82
         (accept-punct ",")
         (expect-punct close)
         (raw-borrow tok (string= name "addr_of_mut") e)))
      ((string= name "pin")
       (let ((e (parse-expr)))
         (accept-punct ",")
         (expect-punct close)
         (list :pinned (mark tok (list :ref t (mark tok (list :block '() e)))))))
      ((string= name "ready")
       (let ((e (parse-expr)))
         (accept-punct ",")
         (expect-punct close)
         (flet ((at (node) (mark tok node))
                (named (variant) (list "std" "task" "Poll" variant)))
           (list :match e
                 (list (list (at (list :p-tuple-struct (named "Ready")
                                       (list (at (list :p-bind "value" nil nil nil)))))
                             nil (at (list :path '("value") nil)))
                       (list (at (list :p-path (named "Pending")))
                             nil
                             (at (list :return (at (list :path (named "Pending") nil))))))))))
      ((string= name "try")             ; try!(e) is what `e?` was before Rust 2018
       (let ((e (parse-expr)))
         (accept-punct ",")
         (expect-punct close)
         (list :try e)))
      ((string= name "vec")
       (if (accept-punct close)
           (list :macro "vec" nil)
           (let ((first (parse-element)))
             (cond ((accept-punct ";")
                    (let ((n (parse-expr)))
                      (expect-punct close)
                      (list :vec-repeat first n)))
                   (t (accept-punct ",")
                      (list :macro "vec" (remove nil (cons first (element-list (close))))))))))
      ((string= name "matches")
       (let ((e (parse-expr)))
         (expect-punct ",")
         (let* ((pat (parse-pattern))
                (guard (and (accept-kw "if") (parse-expr))))
           (accept-punct ",")
           (expect-punct close)
           (list :matches e pat guard))))
      (t (let* ((texts '())
                (args (comma-list (close)
                        (let* ((from *pos*)
                               (expr (parse-expr)))
                          ;; What the macro was given, for the macros that
                          ;; say it again: by its tokens, whether the program
                          ;; wrote them or a macro did. `dbg!` says them as
                          ;; `stringify!` does, spaced as they were written;
                          ;; a failed `assert!` says its condition as the
                          ;; expression that rustc read, which is spaced in
                          ;; one way only.
                          (push (cond ((string= name "dbg")
                                       (tokens-string *toks* from *pos*))
                                      ((and (null texts)
                                            (member name '("assert" "debug_assert")
                                                    :test #'string=))
                                       (expression-string *toks* from *pos*)))
                                texts)
                          expr))))
           (mark-call-site tok (mark tok (list :macro name args (nreverse texts)))))))))

;;; ------------------------------------------------------------------
;;; Blocks and statements

(defun block-like-p (node)
  (and (consp node)
       (member (car node) '(:block :labeled-block :if :if-let :match :loop :while :while-let :for))))

(defun parse-expr-ending-with-its-block ()
  "An expression where a statement or the body of a `match` arm begins. One
that begins with a block, or with what has one -- an `if`, a `match`, a loop
-- ends where that does: after it `(a, b)` is not the arguments of a call,
nor `[a, b]` an index, nor `-1` the rest of a difference, but what comes
next, the next statement or the pattern of the next arm. Only a `.` or a `?`
carries it on: and what it is carried on to is an operand like any other, of
the operators, the casts and the assignment that may follow."
  (if (or (at-punct "{") (tok-is (cur) :lifetime) (const-block-ahead-p)
          (some-kw '("if" "match" "loop" "while" "for" "unsafe")))
      (let* ((start (cur))
             (prim (parse-primary)))
        (if (or (at-punct ".") (at-punct "?"))
            (parse-assign (parse-postfix-rest prim) start)
            prim))
      (parse-expr)))

(defun parse-let (&optional repl)
  "REPL is :BARE for a `let` whose `;` is not its own to read: one that a
macro is to match, or has matched, as a statement."
  (expect-kw "let")
  (let* ((pat (parse-pattern))
         (ty (and (accept-punct ":") (parse-type)))
         (init (and (accept-punct "=") (parse-expr)))
         (else-block (and (accept-kw "else") (parse-block))))
    ;; at the rust> prompt, a final `let x = 5` may omit its semicolon
    (let ((semi (unless (or (eq repl :bare) (and repl (tok-is (cur) :eof)))
                  (expect-punct ";"))))
      (mark-end semi (list :let pat ty init else-block)))))

(defun parse-statement-expr ()
  "The expression that a statement begins with, read from where the statement
begins (see *STATEMENT-START*)."
  (let ((*statement-start* (cons *toks* *pos*)))
    (parse-expr-ending-with-its-block)))

(defun parse-statement (&optional repl)
  "Parse one statement. Returns (values node tail-p left-out): TAIL-P is true
when NODE is a bare trailing expression (the value of the block, or of the
REPL input), LEFT-OUT when a #[cfg] left the statement out."
  (let ((tok (cur)) (written nil)
        (*statement-head* (and (not *in-block*) (cur))))
    (labels ((expression (e &optional ends-itself)
               ;; the statement that the expression E is, or the value of the
               ;; block if nothing comes after it. ENDS-ITSELF is true of one
               ;; that needs no `;`, as one that ends with its block needs none
               (let ((semi (accept-punct ";")))
                 (cond (semi (values (mark-end semi (mark tok (list :expr e))) nil))
                       ((if repl
                            (at-eof)
                            (or (at-punct "}") (and *expansion* (at-eof))))
                        (values e t))
                       ;; (nor is more said of a macro call of which enough was)
                       ((or ends-itself (block-like-p e) (gethash e *poisoned*))
                        (values (mark tok (list :expr e)) nil))
                       ;; (which rustc says there and then, of a statement
                       ;; that is an expression)
                       (t (let ((*said-there* t))
                            (rust-error (cur) "expected `;`, found ~A" (describe-tok (cur))))))))
             (definition (attrs)
               ;; a macro, for the statements that come after it
               (let ((macro (parse-macro-rules attrs)))
                 (when macro (push macro *pending-defs*))
                 (values nil nil))))
      (cond
        ((accept-punct ";") (values nil nil))
        ((at-group "stmt")
         ;; what a macro matched as a statement: its `;`, if it has one, comes after
         (next)
         (cond ((at-kw "let")
                (let ((stmt (mark tok (parse-let :bare))))
                  (end-group)
                  (values (mark-end (accept-punct ";") stmt) nil)))
               ((or (attribute-start-p) (item-start-p))
                (let ((item (parse-item (parse-attributes) t)))
                  (end-group)
                  (values (mark tok (list :item item)) nil)))
               (t (let ((e (let ((*no-struct* nil)) (parse-statement-expr))))
                    (end-group)
                    (expression e)))))
        ((attribute-start-p)
         ;; attributes in front of a statement: all they can say is #[cfg], whether it is there
         (let ((attrs (parse-attributes)))
           (cond ((cfg-off-p attrs) (skip-configured-out) (values nil nil t))
                 ((and (at-ident "macro_rules") (tok-is (la) :punct "!")) (definition attrs))
                 ((item-start-p) (values (mark tok (list :item (parse-item attrs t))) nil))
                 ;; (and how a lint is to be taken in the statement)
                 (t (let ((*lint-levels* (lint-levels-with attrs)))
                      (parse-statement repl))))))
        ((at-kw "let") (values (mark tok (parse-let repl)) nil))
        ((and (at-ident "macro_rules") (tok-is (la) :punct "!")) (definition '()))
        ((no-macro-rules-bang))
        ((setf written (statement-macro)) (values written nil))
        ;; What says who may name an item, and no item after it: a `vis`
        ;; that matched nothing, or a visibility of which that is now said.
        ;; rustc reads on, and wants an expression there. So a `let` is
        ;; none, which rustc says before it reads the `let`: nor is what a
        ;; macro matched as an item; and a path that one matched is whole
        ;; there, and the name of no macro
        ((or (skip-empty-vis) (visibility-before-no-item))
         (cond ((at-kw "let")
                (said-reading (cur) "expected expression, found `let` statement")
                (parse-statement repl))
               ((at-group "item" "path") (expression (parse-expr-ending-with-its-block)))
               (t (parse-statement repl))))
        ((item-start-p) (values (mark tok (list :item (parse-item))) nil))
        ;; A call with braces of a macro that the compiler has of its own,
        ;; `println! { "one" }`: a statement by itself, as a block is, and
        ;; what comes after it is the next statement. Only a `.` or a `?`
        ;; carries it on, and then it is an expression to its end.
        ((braced-macro-ahead-p)
         (let* ((*statement-start* (cons *toks* *pos*))
                (call (parse-primary)))
           (if (or (at-punct ".") (at-punct "?"))
               (expression (parse-assign (parse-postfix-rest call) tok))
               (expression call t))))
        (t (expression (parse-statement-expr)))))))

(defun parse-statement-list (end-p &optional repl)
  "The statements from here to where END-P says they end. => (values
statements tail): TAIL is the expression that they end with, if they end with
one and it has no `;`. A macro may write several of them: and it may define
a macro, which the next statement is then marked with (see *DEFS-BEFORE*)."
  (let ((stmts '()) (tail nil)
        (last nil))   ; the last statement, if all that came after it was left out
    (loop until (funcall end-p)
          do ;; (what a macro ended with was not the last thing, after all)
             (when tail
               (push (mark tail (list :expr tail)) stmts)
               (setf tail nil))
             (multiple-value-bind (stmt tail-p left-out) (parse-statement repl)
               (setf last (if left-out (or last (first stmts))))
               (cond ((and (consp stmt) (eq (car stmt) :spliced))
                      (setf stmts (revappend (second stmt) stmts)
                            tail (third stmt)))
                     (tail-p (setf tail (place-pending-defs stmt)))
                     (stmt (push (place-pending-defs stmt) stmts)))))
    ;; `#[cfg(unix)] { 3 } #[cfg(not(unix))] { 4 }`: the first is what the
    ;; block ends with, if it has no `;`
    (when (and last (null tail) (eq (first last) :expr) (null (gethash last *ends*)))
      (setf tail (second (pop stmts)))
      (let ((defs (gethash last *defs-before*)))
        (when defs (setf (gethash tail *defs-before*) defs))))
    (values (nreverse stmts) tail)))

(defun parse-block ()
  (when (at-group "block")              ; what a macro matched as one
    (return-from parse-block (in-group (parse-block))))
  (when (tok-is (cur) :lifetime)
    ;; (a rule that wants a block is tried with a lifetime that another macro
    ;; matched: see MAY-BEGIN-P)
    (cond ((keyword-lifetime-p (cur))
           (rust-error (tok-itself (cur)) "labels cannot use keyword names"))
          ((tok-is (la) :punct ":")
           (rust-error (cur) "block label not supported here"))
          (t (rust-error (la) "expected `while`, `for`, `loop` or `{` after a label"))))
  (let ((tok (cur)) (*no-struct* nil))
    (expect-punct "{")
    (multiple-value-bind (stmts tail)
        ;; (the macros that are defined in a block are gone where it ends)
        (let ((*macro-scope* *macro-scope*) (*pending-defs* '()) (*at-prompt* nil)
              (*in-block* t) (*said-there* t) (*left-out-from-within* nil)
              (*lint-levels* *lint-levels*)) ; (#![allow(..)] in a body is about the body)
          (parse-statement-list (lambda () (at-punct "}"))))
      (mark-end (next) (mark tok (list :block stmts tail))))))

;;; ------------------------------------------------------------------

(defun parse (src)
  "Parse Rust source into its s-expression AST: a list of items and statements."
  (with-crate-macros
    (multiple-value-bind (items stmts tail) (parse-repl-input src)
      (append items stmts (and tail (list tail))))))
