;;;; parser.lisp -- tokens -> s-expression AST (infrastructure, types, patterns, items)
;;;;
;;;; The AST is plain lists headed by keywords, e.g.
;;;;   (:binary :add (:path ("a") nil) (:lit-int 1 nil))
;;;; so Lisp code (and Lisp macros) can build and take apart Rust code freely.
;;;; Source locations live in a side table keyed on the node's cons cell.

(in-package :clrust)

(defvar *toks*)
(defvar *pos*)
(defvar *no-struct* nil "True while parsing an `if`/`while`/`match` head, where `x {` is not a struct literal.")

(defvar *locs* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "AST node -> (line . col)")

(defun node-loc (node) (and (consp node) (gethash node *locs*)))

(defvar *parenthesized* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "The AST nodes that were written in parentheses. `(a.b)` is the node of
`a.b` and no other, and where it is said to be is where the `(` is: so this
is what tells where the whole of it begins from where its first part does.")

(defvar *ends* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "AST node -> (line . col) of the token that ends it, for the nodes of which
it is ever said where they end: the `}` of a block, the `;` of a statement.")

(defun node-end (node) (and (consp node) (gethash node *ends*)))

(defun mark-end (tok node)
  "Record where the token TOK is as where NODE ends. => NODE."
  (when (and tok (consp node))
    (setf (gethash node *ends*) (cons (tok-line tok) (tok-col tok))))
  node)

(defvar *lifetimes* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A type as it is written -> the lifetimes that are written in it, each as
(name line . col): the one of `&'a T`, those of `Parser<'a, 'b>` in order,
those that `dyn Shape + 'a` is bound by. The types that the checker works
with have no lifetimes, and what is written here changes nothing that a
program does: it is the borrow checker that asks what a signature says.")

(defun lifetimes-of (syn) (and (consp syn) (values (gethash syn *lifetimes*))))

(defun with-lifetimes (node lifetimes)
  "Record LIFETIMES as those written in the type NODE. => NODE."
  (when (and lifetimes (consp node))
    (setf (gethash node *lifetimes*) lifetimes))
  node)

(defvar *item-home* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A fn item -> the impl or the trait that it is written in: which says what
`Self` is in its signature, and what other type parameters there are.")

(defun item-home (item) (and (consp item) (values (gethash item *item-home*))))

(defvar *declared-lifetimes* (make-hash-table :test 'equal :synchronized t)
  "The name of a struct or an enum -> how many lifetime parameters it is
declared with; :UNSURE if two of the name have been read that differ in it.")

(defun declare-lifetimes (name count)
  (let ((had (gethash name *declared-lifetimes*)))
    (setf (gethash name *declared-lifetimes*)
          (if (and had (not (eql had count))) :unsure count))))

(defvar *generic-lifetimes* nil
  "The lifetimes that PARSE-GENERICS read the last time, each with what it is
to outlive: `<'a, 'b: 'a>` is ((\"a\") (\"b\" \"a\")).")

(defvar *where-lifetimes* nil
  "The same, of the last `where` that PARSE-WHERE read.")

(defvar *type-outlives* nil
  "The type parameters that PARSE-GENERICS read the last time, and
PARSE-WHERE since, which are bound by lifetimes, each with those: `<'a, F:
Fn() + 'a>` is ((\"F\" \"a\")).")

(defvar *self-lifetime* nil
  "The lifetime of the last `&'a self` that PARSE-PARAMS read, if it had one.")

(defun mark (tok node)
  "Record the location of TOK (a token, or another node) for NODE."
  (when (consp node)
    (let ((loc (etypecase tok
                 (tok (cons (tok-line tok) (tok-col tok)))
                 (cons (node-loc tok))
                 (null nil))))
      (when loc (setf (gethash node *locs*) loc))))
  node)

(defun rust-error (where fmt &rest args)
  "Signal a compile error at WHERE: a token, an AST node, or NIL."
  (let ((loc (etypecase where
               (tok (cons (tok-line where) (tok-col where)))
               (cons (node-loc where))
               (null nil))))
    (signal-compile-error (car loc) (cdr loc)
                          (and (typep where 'tok) (eq (tok-kind where) :eof))
                          (apply #'format nil fmt args))))

;;; ------------------------------------------------------------------
;;; Token helpers

(defun cur () (svref *toks* *pos*))
(defun la (&optional (k 1)) (svref *toks* (min (+ *pos* k) (1- (length *toks*)))))
(defun next () (prog1 (cur) (when (< *pos* (1- (length *toks*))) (incf *pos*))))

(defun tok-is (tok kind &optional val)
  (and (eq (tok-kind tok) kind) (or (null val) (equal (tok-val tok) val))))
(defun at-punct (p) (tok-is (cur) :punct p))
(defun at-kw (k) (tok-is (cur) :kw k))
(defun at-ident (&optional name) (tok-is (cur) :ident name))
(defun accept-punct (p) (when (at-punct p) (next)))
(defun accept-kw (k) (when (at-kw k) (next)))

(defun describe-tok (tok)
  (case (tok-kind tok)
    (:eof "end of input")
    (:str (format nil "string ~S" (tok-val tok)))
    (:bytes "a byte string")
    (:int (format nil "`~D`" (car (tok-val tok))))
    (:float "a float literal")
    (:char (format nil "character `~A`" (tok-val tok)))
    (:lifetime (format nil "`'~A`" (tok-val tok)))
    (t (format nil "`~A`" (tok-val tok)))))

(defun expect-punct (p)
  (if (at-punct p) (next) (rust-error (cur) "expected `~A`, found ~A" p (describe-tok (cur)))))
(defun expect-kw (k)
  (if (at-kw k) (next) (rust-error (cur) "expected `~A`, found ~A" k (describe-tok (cur)))))
(defun expect-ident ()
  (if (at-ident) (tok-val (next))
      (rust-error (cur) "expected an identifier, found ~A" (describe-tok (cur)))))

(defun expect-close-angle ()
  "Consume one `>`, splitting `>>`, `>=` and `>>=` when generics close back to back."
  (let ((tok (cur)))
    (cond ((at-punct ">") (next))
          ((at-punct ">>") (setf (tok-val tok) ">"))
          ((at-punct ">=") (setf (tok-val tok) "="))
          ((at-punct ">>=") (setf (tok-val tok) ">="))
          (t (rust-error tok "expected `>`, found ~A" (describe-tok tok))))))

(defmacro comma-list ((close) &body body)
  "Parse BODY repeatedly, separated by commas, until the punctuation CLOSE (consumed)."
  `(loop until (accept-punct ,close)
         collect (prog1 (progn ,@body)
                   (unless (at-punct ,close) (expect-punct ",")))))

;;; ------------------------------------------------------------------
;;; Types

(defparameter *primitive-type-names*
  '("i8" "i16" "i32" "i64" "i128" "isize" "u8" "u16" "u32" "u64" "u128" "usize"
    "f32" "f64" "bool" "char" "str" "String"))

(defun parse-type ()
  (let ((tok (cur)))
    (mark tok
          (cond
            ((accept-punct "&")
             (let* ((lifetime (take-lifetime))
                    (mut (and (accept-kw "mut") t)))
               (with-lifetimes (list :t-ref mut (parse-type)) (and lifetime (list lifetime)))))
            ((accept-punct "&&")
             (let* ((lifetime (take-lifetime))
                    (mut (and (accept-kw "mut") t)))
               (list :t-ref nil
                     (mark tok (with-lifetimes (list :t-ref mut (parse-type))
                                 (and lifetime (list lifetime)))))))
            ((accept-punct "(")
             (let ((elts '()) (trailing nil))
               (loop until (accept-punct ")")
                     do (push (parse-type) elts)
                        (setf trailing (and (accept-punct ",") t))
                        (unless (or trailing (at-punct ")")) (expect-punct ",")))
               (if (and (= (length elts) 1) (not trailing))
                   (first elts)
                   (list :t-tuple (nreverse elts)))))
            ((accept-punct "[")
             (let ((elt (parse-type)))
               (cond ((accept-punct ";")
                      (let ((len (parse-expr)))
                        (expect-punct "]")
                        (list :t-array elt len)))
                     (t (expect-punct "]") (list :t-slice elt)))))
            ((accept-punct "!") (list :t-never))
            ((at-ident "_") (next) (list :t-infer))
            ((accept-punct "*") (rust-error tok "raw pointers are not supported; this is a garbage-collected Rust"))
            ((or (at-kw "dyn") (at-kw "impl"))
             ;; dyn Shape + Send, impl Fn(i32) -> i32, impl Iterator<Item = u32>
             (let ((impl (string= (tok-val (next)) "impl")))
               (multiple-value-bind (bounds lifetimes) (parse-bounds)
                 (with-lifetimes (list :t-dyn bounds impl) lifetimes))))
            ((accept-punct "<")
             ;; <Type as Trait>::Name
             (let* ((ty (parse-type))
                    (trait (and (accept-kw "as") (parse-type))))
               (expect-close-angle)
               (expect-punct "::")
               (list :t-qpath ty trait (expect-ident))))
            ((at-kw "fn") (next) (parse-fn-type-tail))
            ((at-ident)
             (let ((segs (list (expect-ident))) (args nil) (lifetimes '()))
               (loop while (and (at-punct "::") (tok-is (la) :ident))
                     do (next) (push (expect-ident) segs))
               (setf segs (nreverse segs))
               (cond ((and (member (car (last segs)) '("Fn" "FnMut" "FnOnce") :test #'string=)
                           (at-punct "("))
                      (parse-fn-type-tail (car (last segs))))
                     (t
                      (when (at-punct "::") (next)) ; Vec::<T> in type position
                      (when (and (not (member (car (last segs)) *primitive-type-names* :test #'string=))
                                 (accept-punct "<"))
                        (loop
                          (cond ((tok-is (cur) :lifetime) (push (take-lifetime) lifetimes))
                                ((and (at-ident) (tok-is (la) :punct "="))
                                 ;; Iterator<Item = u32>
                                 (let ((name (expect-ident)))
                                   (next)
                                   (push (list :t-binding name (parse-type)) args)))
                                (t (push (parse-type) args)))
                          (unless (accept-punct ",") (return)))
                        (expect-close-angle))
                      (with-lifetimes (list :t-path segs (nreverse args)) (nreverse lifetimes))))))
            (t (rust-error tok "expected a type, found ~A" (describe-tok tok)))))))

(defun take-lifetime ()
  "The lifetime that comes next, if one does: (name line . col)."
  (when (tok-is (cur) :lifetime)
    (let ((tok (next)))
      (list* (tok-val tok) (tok-line tok) (tok-col tok)))))

(defun parse-bounds ()
  "Shape + Send + 'a  =>  the bounds as a list of types: and, as a second
value, the lifetimes among them (see *LIFETIMES*), which say nothing to the
checker. Neither does `?Sized`."
  (let ((bounds '()) (lifetimes '()))
    (loop
      ;; for<'a> Fn(&'a str) -> usize: the lifetimes, again, say nothing
      (when (and (tok-is (cur) :kw "for") (tok-is (la) :punct "<"))
        (next)
        (next)
        (loop until (at-punct ">")
              do (next)
                 (when (tok-is (cur) :eof) (return)))
        (expect-close-angle))
      (cond ((tok-is (cur) :lifetime) (push (take-lifetime) lifetimes))
            ((accept-punct "?") (parse-type))
            (t (push (parse-type) bounds)))
      (unless (accept-punct "+") (return)))
    (values (nreverse bounds) (nreverse lifetimes))))

(defun parse-fn-type-tail (&optional trait)
  "TRAIT: \"Fn\", \"FnMut\" or \"FnOnce\", for a closure type; NIL for `fn(..)`."
  (expect-punct "(")
  (let ((params (comma-list (")") (parse-type)))
        (ret (if (accept-punct "->") (parse-type) (list :t-tuple nil))))
    (list :t-fn params ret trait)))

;;; ------------------------------------------------------------------
;;; Patterns

(defun parse-pattern ()
  "pattern ::= simple ('|' simple)*"
  (accept-punct "|")
  (let* ((tok (cur)) (first (parse-pattern-1)))
    (if (at-punct "|")
        (let ((alts (list first)))
          (loop while (accept-punct "|") do (push (parse-pattern-1) alts))
          (mark tok (list :p-or (nreverse alts))))
        first)))

(defun parse-pattern-literal ()
  "A literal usable in a pattern, as an expression node."
  (let ((tok (cur)))
    (mark tok
          (cond ((accept-punct "-")
                 (list :unary :neg (parse-pattern-literal)))
                ((tok-is tok :int) (next) (list :lit-int (car (tok-val tok)) (cdr (tok-val tok))))
                ((tok-is tok :float) (next) (list :lit-float (car (tok-val tok)) (cdr (tok-val tok))))
                ((tok-is tok :char) (next) (list :lit-char (tok-val tok)))
                ((tok-is tok :str) (next) (list :lit-str (tok-val tok)))
                ((accept-kw "true") (list :lit-bool t))
                ((accept-kw "false") (list :lit-bool nil))
                (t (rust-error tok "expected a literal pattern, found ~A" (describe-tok tok)))))))

(defun pattern-literal-start-p ()
  (let ((tok (cur)))
    (or (member (tok-kind tok) '(:int :float :char :str))
        (at-kw "true") (at-kw "false")
        (and (at-punct "-") (member (tok-kind (la)) '(:int :float))))))

(defun parse-range-bound ()
  "One end of a range pattern: a literal, or the path of a constant."
  (if (and (at-ident) (not (at-ident "_")))
      (let ((tok (cur)) (segs (list (expect-ident))))
        (loop while (accept-punct "::") do (push (expect-ident) segs))
        (mark tok (list :path (nreverse segs) nil)))
      (parse-pattern-literal)))

(defun parse-range-rest (lo)
  "What follows the low end LO of a range pattern, if a range it is:
lo..=hi, lo..hi or lo.. ; NIL otherwise. LO is NIL for ..=hi."
  (cond ((or (accept-punct "..=") (accept-punct "..."))
         (list :p-range lo (parse-range-bound) t))
        ((accept-punct "..")
         (list :p-range lo
               (and (or (pattern-literal-start-p) (and (at-ident) (not (at-ident "_"))))
                    (parse-range-bound))
               nil))))

(defun parse-pattern-1 ()
  (let ((tok (cur)))
    (mark tok
          (cond
            ((at-ident "_") (next) (list :p-wild))
            ((accept-punct "..") (list :p-rest))
            ((at-punct "..=") (parse-range-rest nil))
            ((pattern-literal-start-p)
             (let ((lo (parse-pattern-literal)))
               (or (parse-range-rest lo) (list :p-lit lo))))
            ((accept-punct "&")
             (let ((mut (and (accept-kw "mut") t)))
               (list :p-ref mut (parse-pattern-1))))
            ((accept-punct "&&")
             (list :p-ref nil (list :p-ref nil (parse-pattern-1))))
            ((accept-punct "(")
             (let ((elts '()) (trailing nil))
               (loop until (accept-punct ")")
                     do (push (parse-pattern) elts)
                        (setf trailing (and (accept-punct ",") t))
                        (unless (or trailing (at-punct ")")) (expect-punct ",")))
               (if (and (= (length elts) 1) (not trailing) (not (eq (car (first elts)) :p-rest)))
                   (first elts)
                   (list :p-tuple (nreverse elts)))))
            ((accept-punct "[")
             (let ((elts '()))
               (loop until (accept-punct "]")
                     do (push (parse-pattern) elts)
                        (unless (at-punct "]") (expect-punct ",")))
               (list :p-slice (nreverse elts))))
            ((or (at-kw "ref") (at-kw "mut"))
             (let* ((by-ref (and (accept-kw "ref") t))
                    (mut (and (accept-kw "mut") t))
                    (name (expect-ident))
                    (sub (and (accept-punct "@") (parse-pattern-1))))
               (list :p-bind name (and mut (not by-ref)) (cond ((and by-ref mut) :ref-mut) (by-ref :ref)) sub)))
            ((at-ident)
             (let ((segs (list (expect-ident))))
               (loop while (accept-punct "::") do (push (expect-ident) segs))
               (setf segs (nreverse segs))
               (cond ((or (at-punct "..=") (at-punct "...") (at-punct ".."))
                      ;; a constant as the low end of a range: i32::MIN..=-1
                      (parse-range-rest (mark tok (list :path segs nil))))
                     ((accept-punct "(")
                      (list :p-tuple-struct segs (comma-list (")") (parse-pattern))))
                     ((and (at-punct "{") (not (and (null (cdr segs)) (lower-case-p (char (car segs) 0)))))
                      (next)
                      (let ((fields '()) (rest nil))
                        (loop until (accept-punct "}")
                              do (cond ((accept-punct "..") (setf rest t))
                                       (t (let* ((ftok (cur))
                                                 (by-ref (and (accept-kw "ref") t))
                                                 (mut (and (accept-kw "mut") t))
                                                 (name (if (tok-is (cur) :int)
                                                           (princ-to-string (car (tok-val (next))))
                                                           (expect-ident))))
                                            (push (list name
                                                        (if (and (not by-ref) (not mut) (accept-punct ":"))
                                                            (parse-pattern)
                                                            (mark ftok
                                                                  (list :p-bind name (and mut (not by-ref))
                                                                        (cond ((and by-ref mut) :ref-mut) (by-ref :ref))
                                                                        nil))))
                                                  fields))))
                                 (unless (at-punct "}") (expect-punct ",")))
                        (list :p-struct segs (nreverse fields) rest)))
                     ((cdr segs) (list :p-path segs))
                     ((accept-punct "@") (list :p-bind (car segs) nil nil (parse-pattern-1)))
                     (t (list :p-bind (car segs) nil nil nil)))))
            (t (rust-error tok "expected a pattern, found ~A" (describe-tok tok)))))))

;;; ------------------------------------------------------------------
;;; Items

(defun attribute-start-p ()
  (and (at-punct "#") (or (tok-is (la) :punct "[")
                          (and (tok-is (la) :punct "!") (tok-is (la 2) :punct "[")))))

(defun attribute-words (&rest stops)
  "The words of an attribute, up to (and not past) the first of the
punctuation STOPS that stands outside any brackets."
  (let ((depth 0) (words '()))
    (loop
      (let* ((tok (cur))
             (punct (and (eq (tok-kind tok) :punct) (tok-val tok))))
        (cond ((tok-is tok :eof) (rust-error tok "unterminated attribute"))
              ((and punct (zerop depth) (member punct stops :test #'string=))
               (return (nreverse words)))
              ((and punct (member punct '("(" "[" "{") :test #'string=)) (incf depth))
              ((and punct (member punct '(")" "]" "}") :test #'string=)) (decf depth))
              ((member (tok-kind tok) '(:ident :str :kw)) (push (tok-val tok) words)))
        (next)))))

(defun parse-cfg-condition ()
  "What stands inside #[cfg(...)] and cfg!(...): a name, name = \"value\",
not(..), all(.., ..) or any(.., ..). CFG-HOLDS-P answers it."
  (let* ((tok (next)) (name (tok-val tok)))
    (unless (member (tok-kind tok) '(:ident :kw))
      (rust-error tok "expected a cfg condition, found ~A" (describe-tok tok)))
    (cond ((accept-punct "(")
           (let ((parts (comma-list (")") (parse-cfg-condition))))
             (cond ((string= name "not")
                    (unless (= (length parts) 1)
                      (rust-error tok "`not(..)` takes one condition, not ~D" (length parts)))
                    (list :not (first parts)))
                   ((string= name "all") (cons :all parts))
                   ((string= name "any") (cons :any parts))
                   (t (rust-error tok "`~A(..)` is not a cfg condition: there are `not`, `all` and `any`"
                                  name)))))
          ((accept-punct "=")
           (let ((value (next)))
             (unless (tok-is value :str)
               (rust-error value "expected a string after `~A =`, found ~A" name (describe-tok value)))
             (list :is name (tok-val value))))
          ((string= name "true") (list :lit t))
          ((string= name "false") (list :lit nil))
          (t (list :flag name)))))

(defun parse-attributes ()
  "Parse any #[...] attributes; each becomes a list of the words inside,
e.g. #[derive(Debug, Clone)] => (\"derive\" \"Debug\" \"Clone\").

A #[cfg(...)] is answered here and now. One that holds leaves nothing behind;
one that does not leaves (\"cfg-off\"), and whoever asked for the attributes
then leaves out what they stand on (see CFG-OFF-P). #[cfg_attr(condition, ...)]
leaves the attributes it stands for when the condition holds."
  (let ((attrs '()))
    (loop while (attribute-start-p)
          do (next)
             (let ((inner (accept-punct "!")))
               (expect-punct "[")
               (cond ((and (at-ident "cfg") (tok-is (la) :punct "("))
                      (next)
                      (next)
                      (let ((holds (cfg-holds-p (parse-cfg-condition))))
                        (accept-punct ",")
                        (expect-punct ")")
                        ;; #![cfg(...)] is about the whole crate, and that is here regardless
                        (unless (or holds inner) (push (list "cfg-off") attrs))))
                     ((and (at-ident "cfg_attr") (tok-is (la) :punct "("))
                      (next)
                      (next)
                      (let ((holds (cfg-holds-p (parse-cfg-condition))))
                        (loop while (and (accept-punct ",") (not (at-punct ")")))
                              do (let ((words (attribute-words "," ")")))
                                   (when (and holds words) (push words attrs))))
                        (expect-punct ")")))
                     (t (push (attribute-words "]") attrs)))
               (expect-punct "]")))
    (nreverse attrs)))

(defun cfg-off-p (attrs)
  "Did a #[cfg(...)] among ATTRS not hold?"
  (and (attr-named attrs "cfg-off") t))

(defun skip-balanced ()
  "Skip one token, and with an opening bracket everything up to its partner."
  (let* ((tok (next))
         (close (and (eq (tok-kind tok) :punct)
                     (cdr (assoc (tok-val tok) '(("(" . ")") ("[" . "]") ("{" . "}"))
                                 :test #'string=)))))
    (when close
      (loop until (or (at-punct close) (tok-is (cur) :eof))
            do (skip-balanced))
      (expect-punct close))))

(defun configured-out-ending ()
  "How the item or statement at the cursor ends: :SEMICOLON, :BRACES (with its
first `{ ... }`, unless a `;` comes sooner) or :IF (braces, then any `else`)."
  (let ((i 0))
    (flet ((at (kind &rest values)
             (let ((tok (la i)))
               (and (eq (tok-kind tok) kind)
                    (or (null values) (member (tok-val tok) values :test #'equal))))))
      ;; what may come before the word that says what this is
      (loop
        (cond ((at :kw "pub")
               (incf i)
               (when (at :punct "(")    ; pub(crate), pub(in some::path)
                 (loop until (or (at :punct ")") (at :eof)) do (incf i))
                 (incf i)))
              ((at :ident "async" "default" "auto") (incf i))
              (t (return))))
      (cond ((at :kw "let" "use" "type" "static") :semicolon)
            ((at :kw "const")           ; a constant; but `const fn`, and `const { .. }`
             (incf i)
             (if (or (at :kw "fn" "unsafe" "extern") (at :ident "async") (at :punct "{"))
                 :braces
                 :semicolon))
            ((at :kw "if") :if)
            ((or (at :kw "fn" "struct" "enum" "trait" "impl" "mod" "extern" "unsafe"
                         "match" "while" "for" "loop")
                 (at :punct "{")
                 (at :lifetime))        ; 'outer: loop { .. }
             :braces)
            ((at :ident "union" "macro_rules")
             (incf i)
             (if (or (at :ident) (at :punct "!")) :braces :semicolon))
            (t :semicolon)))))

(defun skip-configured-out ()
  "Skip the item or statement that a #[cfg] leaves out. It has to be Rust's
grammar and nothing more, and that covers things this parser has never heard
of: so brackets are matched, and nothing else about it is looked at."
  (labels ((to-semicolon ()
             ;; a `}` here closes the block around a last expression with no `;`
             (loop until (or (at-punct "}") (tok-is (cur) :eof))
                   do (when (accept-punct ";") (return))
                      (skip-balanced)))
           (through-braces ()
             ;; true once a `{ ... }` has gone by, false when a `;` comes first
             (loop
               (cond ((or (at-punct "}") (tok-is (cur) :eof)) (return nil))
                     ((accept-punct ";") (return nil))
                     ((at-punct "{") (skip-balanced) (return t))
                     (t (skip-balanced))))))
    (let ((block (ecase (configured-out-ending)
                   (:semicolon (to-semicolon) nil)
                   (:braces (through-braces))
                   (:if (loop while (and (through-braces) (accept-kw "else")))
                        t))))
      ;; match x { .. }.len(); goes on after its braces
      (when (and block (or (at-punct ".") (at-punct "?")))
        (to-semicolon)))))

(defun attr-named (attrs name)
  (find name attrs :key #'first :test #'equal))

(defun parse-generics ()
  "<'a, T, U: Display + Clone>  =>  ((name bounds default) ...), the type
parameters with what each is bound by. Lifetimes say nothing here."
  (setf *generic-lifetimes* nil
        *type-outlives* nil)
  (when (accept-punct "<")
    (let ((params '()))
      (loop
        (cond ((at-punct ">") (return))
              ((tok-is (cur) :lifetime)
               (let ((entry (list (tok-val (next)))))
                 (when (accept-punct ":") ; 'a: 'b + 'c
                   (loop while (tok-is (cur) :lifetime)
                         do (setf entry (append entry (list (tok-val (next)))))
                            (unless (accept-punct "+") (return))))
                 (setf *generic-lifetimes* (append *generic-lifetimes* (list entry)))))
              ((at-kw "const")
               (rust-error (cur) "const generics are not supported yet: only type parameters are"))
              (t (let ((name (expect-ident)))
                   (multiple-value-bind (bounds lifetimes)
                       (and (accept-punct ":")
                            (not (or (at-punct ",") (at-punct ">") (at-punct "=")))
                            (parse-bounds))
                     (when lifetimes
                       (setf *type-outlives*
                             (append *type-outlives* (list (cons name (mapcar #'car lifetimes))))))
                     (push (list name bounds (and (accept-punct "=") (parse-type)))
                           params)))))
        (unless (accept-punct ",") (return)))
      (expect-close-angle)
      (nreverse params))))

(defun parse-alias-params ()
  "The parameters of `type Pair<'a, T, U = T> = ...`, each as (name default).
\(An alias is only another way to write a type, so parameters here need none
of what generic functions and structs would.)"
  (let ((params '()))
    (when (accept-punct "<")
      (loop
        (cond ((tok-is (cur) :lifetime) (next))
              ((at-ident)
               (let ((name (expect-ident)))
                 (push (list name (and (accept-punct "=") (parse-type))) params)))
              (t (return)))
        (unless (accept-punct ",") (return)))
      (expect-close-angle))
    (nreverse params)))

(defun parse-use-tree (prefix)
  "The rest of a `use` declaration after the path PREFIX, flattened: a list
of (segments alias glob-p). `use a::{b, c as d, e::*};` is three of them."
  (let ((segs (copy-list prefix)))
    (loop
      (cond ((accept-punct "*") (return (list (list segs nil t))))
            ((accept-punct "{")
             (let ((all '()))
               (loop until (accept-punct "}")
                     do (setf all (append all (parse-use-tree segs)))
                        (unless (accept-punct ",")
                          (expect-punct "}")
                          (return)))
               (return all)))
            ((member (tok-kind (cur)) '(:ident :kw))
             (setf segs (append segs (list (tok-val (next)))))
             (cond ((accept-punct "::"))
                   ((accept-kw "as")
                    (return (list (list segs (tok-val (next)) nil))))
                   (t (return (list (list segs nil nil))))))
            (t (rust-error (cur) "expected a path in this `use`, found ~A" (describe-tok (cur))))))))

(defun item-start-p ()
  "Is the cursor at an item, attributes aside? (ATTRIBUTE-START-P asks about those.)"
  (or (some-kw '("fn" "struct" "enum" "impl" "const" "static" "extern" "use" "mod" "trait" "type" "pub"))
      (and (at-ident "macro_rules") (tok-is (la) :punct "!"))
      (and (at-ident "thread_local") (tok-is (la) :punct "!"))
      (and (at-kw "unsafe") (or (tok-is (la) :kw "fn") (tok-is (la) :kw "impl") (tok-is (la) :kw "extern")))))

(defun some-kw (kws) (cl:some #'at-kw kws))

(defun parse-item (&optional (attrs (parse-attributes)))
  "One item, with the attributes in front of it. NIL for an item that a
#[cfg] leaves out."
  (if (cfg-off-p attrs)
      (progn (skip-configured-out) nil)
      (parse-item-1 attrs)))

(defun parse-item-1 (attrs)
  (let* ((tok (cur))
         (pub (when (accept-kw "pub")
                (when (accept-punct "(")  ; pub(crate)
                  (loop until (accept-punct ")") do (next)))
                t)))
    (accept-kw "unsafe")
    (mark tok
          (cond
            ((at-kw "fn") (parse-fn attrs pub))
            ((at-kw "struct") (parse-struct attrs pub))
            ((at-kw "enum") (parse-enum attrs pub))
            ((at-kw "impl") (parse-impl))
            ((at-kw "const") (next) (parse-const-tail :const attrs pub nil))
            ((at-kw "static")
             (next)
             (parse-const-tail :static attrs pub (and (accept-kw "mut") t)))
            ((at-kw "extern") (parse-extern))
            ((at-kw "use")
             (next)
             (accept-punct "::")
             (let ((imports (parse-use-tree '())))
               (expect-punct ";")
               (list :use :imports imports)))
            ((at-kw "type")
             (next)
             (let* ((name (expect-ident))
                    (params (parse-alias-params)))
               (expect-punct "=")
               (let ((ty (parse-type)))
                 (expect-punct ";")
                 (list :type-alias :name name :params params :type ty))))
            ((at-kw "mod") (rust-error tok "modules are not supported yet; keep everything in one crate"))
            ((at-kw "trait") (parse-trait attrs pub))
            ((at-ident "thread_local") (parse-thread-locals))
            ((at-ident "macro_rules")
             (rust-error tok "`macro_rules!` is not supported; a macro here is written in Lisp, with rust:define-rust-macro"))
            (t (rust-error tok "expected an item (fn, struct, enum, impl, ...), found ~A"
                           (describe-tok tok)))))))

(defun parse-params ()
  "Parse a parenthesised parameter list. Returns (values params self-kind)."
  (expect-punct "(")
  (setf *self-lifetime* nil)
  (let ((self-kind nil) (params '()))
    ;; self forms: self, mut self, &self, &mut self, &'a self
    (let ((save *pos*))
      (cond ((and (at-ident "self") (not (tok-is (la) :punct ":"))) (next) (setf self-kind :value))
            ((and (at-kw "mut") (tok-is (la) :ident "self")) (next) (next) (setf self-kind :value))
            ((at-punct "&")
             (next)
             (when (tok-is (cur) :lifetime) (setf *self-lifetime* (tok-val (next))))
             (let ((mut (accept-kw "mut")))
               (if (at-ident "self")
                   (progn (next) (setf self-kind (if mut :mut :ref)))
                   (setf *pos* save
                         *self-lifetime* nil)))))
      (when self-kind
        (when (accept-punct ":") (parse-type))
        (unless (at-punct ")") (expect-punct ","))))
    (loop until (accept-punct ")")
          do (let ((pat (parse-pattern-1)))
               (expect-punct ":")
               (push (list pat (parse-type)) params))
             (unless (at-punct ")") (expect-punct ",")))
    (values (nreverse params) self-kind)))

(defun parse-where ()
  "where T: Display, Option<T>: Debug, 'a: 'b  =>  ((type bounds) ...): each
type with what it is bound by."
  (setf *where-lifetimes* nil)
  (when (accept-kw "where")
    (let ((clauses '()))
      (loop until (or (at-punct "{") (at-punct ";") (tok-is (cur) :eof))
            do (cond ((tok-is (cur) :lifetime)
                      (let ((entry (list (tok-val (next)))))
                        (expect-punct ":")
                        (loop while (tok-is (cur) :lifetime)
                              do (setf entry (append entry (list (tok-val (next)))))
                                 (unless (accept-punct "+") (return)))
                        (setf *where-lifetimes* (append *where-lifetimes* (list entry)))))
                     (t (let ((ty (parse-type)))
                          (expect-punct ":")
                          (multiple-value-bind (bounds lifetimes)
                              (and (not (or (at-punct ",") (at-punct "{") (at-punct ";")))
                                   (parse-bounds))
                            ;; `F: 'a`, of a type parameter
                            (when (and lifetimes (eq (car ty) :t-path)
                                       (null (cdr (second ty))) (null (third ty)))
                              (setf *type-outlives*
                                    (append *type-outlives*
                                            (list (cons (first (second ty)) (mapcar #'car lifetimes))))))
                            (push (list ty bounds) clauses)))))
               (unless (accept-punct ",") (return)))
      (nreverse clauses))))

(defun parse-fn (attrs pub &key signature-only)
  "SIGNATURE-ONLY is true for a declaration that ends in `;`, and :MAYBE inside
a trait, where the body is optional."
  (expect-kw "fn")
  (let* ((name (expect-ident))
         (generics (parse-generics))
         (lifetimes *generic-lifetimes*))
    (multiple-value-bind (params self-kind) (parse-params)
      (let* ((self-lifetime *self-lifetime*)
             (ret (and (accept-punct "->") (parse-type)))
             (where (parse-where))
             (lifetimes (append lifetimes *where-lifetimes*))
             (outlives *type-outlives*)
             (body (cond ((and (eq signature-only :maybe) (not (at-punct ";"))) (parse-block))
                         (signature-only (expect-punct ";") nil)
                         (t (parse-block)))))
        (list :fn :name name :params params :ret ret :body body
                  :self self-kind :pub pub :attrs attrs
                  :generics generics :where where
                  ;; (what the borrow checker asks of: see *LIFETIMES*)
                  :lifetimes lifetimes :self-lifetime self-lifetime
                  :outlives outlives)))))

(defun parse-field-list ()
  "After `{`: name: Type, ...  => ((name type pub) ...), less any field that
a #[cfg] leaves out."
  (remove nil
          (comma-list ("}")
            (let* ((attrs (parse-attributes))
                   (pub (and (accept-kw "pub")
                             (progn (when (accept-punct "(") (loop until (accept-punct ")") do (next))) t)))
                   (name (expect-ident)))
              (expect-punct ":")
              (let ((ty (parse-type)))
                (and (not (cfg-off-p attrs)) (list name ty pub)))))))

(defun parse-tuple-fields ()
  "After `(`: Type, ... => ((\"0\" type pub) ...), numbered as they are left
once a #[cfg] has had its say."
  (let ((i -1))
    (remove nil
            (comma-list (")")
              (let* ((attrs (parse-attributes))
                     (pub (and (accept-kw "pub") t))
                     (ty (parse-type)))
                (and (not (cfg-off-p attrs)) (list (princ-to-string (incf i)) ty pub)))))))

(defun parse-struct (attrs pub)
  (expect-kw "struct")
  (let* ((name (expect-ident))
         (generics (parse-generics))
         (lifetimes (declare-lifetimes name (length *generic-lifetimes*)))
         (where (parse-where)))
    (declare (ignore lifetimes))
    (flet ((struct (style fields)
             (list :struct :name name :style style :fields fields :pub pub :attrs attrs
                           :generics generics :where where)))
      (cond ((accept-punct ";") (struct :unit nil))
            ((accept-punct "(")
             (let ((fields (parse-tuple-fields)))
               (setf where (append where (parse-where))) ; struct Pair<T>(T, T) where T: Copy;
               (expect-punct ";")
               (struct :tuple fields)))
            (t (expect-punct "{")
               (struct :named (parse-field-list)))))))

(defun parse-enum (attrs pub)
  (expect-kw "enum")
  (let* ((name (expect-ident))
         (generics (parse-generics))
         (lifetimes (declare-lifetimes name (length *generic-lifetimes*)))
         (where (parse-where)))
    (declare (ignore lifetimes))
    (expect-punct "{")
    (let ((variants
            (remove nil
                    (comma-list ("}")
                      (let* ((vattrs (parse-attributes))
                             (vname (expect-ident))
                             (variant
                               (append
                                (cond ((accept-punct "(")
                                       (list :name vname :style :tuple :fields (parse-tuple-fields)))
                                      ((accept-punct "{")
                                       (list :name vname :style :named :fields (parse-field-list)))
                                      ((accept-punct "=")
                                       (list :name vname :style :unit :fields nil :disc (parse-expr)))
                                      (t (list :name vname :style :unit :fields nil)))
                                ;; #[default] marks the variant that #[derive(Default)] makes
                                (list :attrs vattrs))))
                        (and (not (cfg-off-p vattrs)) variant))))))
      (list :enum :name name :variants variants :pub pub :attrs attrs
                  :generics generics :where where))))

(defun parse-associated-type ()
  "After `type`, inside a trait or an impl: Name [: Bounds] [= Type];"
  (let ((name (expect-ident)))
    (when (accept-punct ":") (parse-bounds))
    (let ((ty (and (accept-punct "=") (parse-type))))
      (expect-punct ";")
      (list :assoc-type :name name :type ty))))

(defun parse-impl ()
  "impl Type { ... }, or impl Trait for Type { ... }"
  (expect-kw "impl")
  (let* ((generics (parse-generics))
         (tok (cur))
         (first (parse-type))
         (trait (and (accept-kw "for") first))
         (ty (if trait (parse-type) first))
         (where nil))
    (when (and trait (not (eq (car trait) :t-path)))
      (rust-error tok "expected the name of a trait before `for`"))
    (setf where (parse-where))
    (expect-punct "{")
    (let ((items '()))
      (loop until (accept-punct "}")
            do (let* ((attrs (parse-attributes))
                      (itok (cur))
                      (off (cfg-off-p attrs))
                      (pub (and (not off)
                                (accept-kw "pub")
                                (progn (when (accept-punct "(") (loop until (accept-punct ")") do (next))) t))))
                 (cond (off (skip-configured-out))
                       (t (accept-kw "unsafe")
                          (push (mark itok
                                      (cond ((at-kw "fn") (parse-fn attrs pub))
                                            ((accept-kw "const") (parse-const-tail :const attrs pub nil))
                                            ((and trait (accept-kw "type")) (parse-associated-type))
                                            (t (rust-error itok "expected `fn`~:[ or `const`~;, `const` or `type`~] in impl block, found ~A"
                                                           trait (describe-tok itok)))))
                                items)))))
      (let ((impl (list :impl :type ty :trait trait :items (nreverse items)
                              :generics generics :where where)))
        (dolist (item (getf (cdr impl) :items))
          (when (eq (car item) :fn) (setf (gethash item *item-home*) impl)))
        impl))))

(defun parse-trait-params ()
  "<T, Rhs = Self>  =>  ((name default-type) ...)"
  (when (accept-punct "<")
    (let ((params '()))
      (loop
        (cond ((tok-is (cur) :lifetime) (next))
              (t (let ((name (expect-ident)))
                   (when (accept-punct ":") (parse-bounds))
                   (push (list name (and (accept-punct "=") (parse-type))) params))))
        (unless (accept-punct ",") (return)))
      (expect-close-angle)
      (nreverse params))))

(defun parse-trait (attrs pub)
  "trait Name<Params>: Supertraits { fn ...; fn ... { default } const X: T; type Y; }"
  (expect-kw "trait")
  (let* ((name (expect-ident))
         (params (parse-trait-params))
         (supers (and (accept-punct ":") (parse-bounds)))
         (items '()))
    (parse-where)                       ; `where Self: Sized` and the like change nothing here
    (expect-punct "{")
    (loop until (accept-punct "}")
          do (let ((member-attrs (parse-attributes)) (itok (cur)))
               (cond ((cfg-off-p member-attrs) (skip-configured-out))
                     (t (accept-kw "unsafe")
                        (push (mark itok
                                    (cond ((at-kw "fn") (parse-fn member-attrs nil :signature-only :maybe))
                                          ((accept-kw "const")
                                           (parse-const-tail :const member-attrs nil nil :value-optional t))
                                          ((accept-kw "type") (parse-associated-type))
                                          (t (rust-error itok "expected `fn`, `const` or `type` in a trait, found ~A"
                                                         (describe-tok itok)))))
                              items)))))
    (let ((trait (list :trait :name name :params params :supers supers :items (nreverse items)
                              :pub pub :attrs attrs)))
      (dolist (item (getf (cdr trait) :items))
        (when (eq (car item) :fn) (setf (gethash item *item-home*) trait)))
      trait)))

(defun parse-const-tail (kind attrs pub mut &key value-optional)
  (let ((name (expect-ident)))
    (expect-punct ":")
    (let* ((ty (parse-type))
           (value (if (and value-optional (at-punct ";"))
                      nil
                      (progn (expect-punct "=") (parse-expr)))))
      (expect-punct ";")
      (list kind :name name :type ty :value value :pub pub :mut mut :attrs attrs))))

(defun parse-thread-locals ()
  "thread_local! { static NAME: T = value; ... }, in brackets of any kind
=> (:thread-locals :items statics): each a :static item, marked :thread-local,
whose value is what makes a thread's own. See SPLICED-ITEMS."
  (next)
  (expect-punct "!")
  (let ((close (cond ((accept-punct "{") "}")
                     ((accept-punct "(") ")")
                     ((accept-punct "[") "]")
                     (t (rust-error (cur) "expected `{` or `(` after `thread_local!`, found ~A"
                                    (describe-tok (cur))))))
        (statics '()))
    (loop until (accept-punct close)
          do (let* ((attrs (parse-attributes))
                    (tok (cur))
                    (pub (when (accept-kw "pub")
                           (when (accept-punct "(") ; pub(crate)
                             (loop until (accept-punct ")") do (next)))
                           t)))
               (expect-kw "static")
               (let ((name (expect-ident)))
                 (expect-punct ":")
                 (let ((ty (parse-type)))
                   (expect-punct "=")
                   ;; `const { ... }` says that the value can be made as the program
                   ;; is: here it is made as any other is
                   (let ((value (if (and (at-kw "const") (tok-is (la) :punct "{"))
                                    (progn (next) (parse-block))
                                    (parse-expr))))
                     (unless (at-punct close) (expect-punct ";"))
                     (unless (cfg-off-p attrs)
                       (push (mark tok (list :static :name name :type ty :value value :pub pub
                                                     :mut nil :attrs attrs :thread-local t))
                             statics)))))))
    (unless (string= close "}") (accept-punct ";"))
    (list :thread-locals :items (nreverse statics))))

(defun spliced-items (item)
  "The items that ITEM, which was parsed as one, stands for: the statics of a
`thread_local!`, and otherwise ITEM itself. None for no item."
  (cond ((null item) nil)
        ((eq (car item) :thread-locals) (getf (cdr item) :items))
        (t (list item))))

(defun parse-extern ()
  (expect-kw "extern")
  (let ((abi-tok (cur)))
    (unless (and (tok-is abi-tok :str) (string-equal (tok-val abi-tok) "Lisp"))
      (rust-error abi-tok "only `extern \"Lisp\"` blocks are supported (there is no C here, only Lisp)"))
    (next)
    (expect-punct "{")
    (let ((fns '()))
      (loop until (accept-punct "}")
            do (let ((attrs (parse-attributes)) (tok (cur)))
                 (cond ((cfg-off-p attrs) (skip-configured-out))
                       (t (accept-kw "pub")
                          (push (mark tok (parse-fn attrs nil :signature-only t)) fns)))))
      (list :extern-lisp :fns (nreverse fns)))))

;;; ------------------------------------------------------------------
;;; Entry points

(defun call-with-tokens (src thunk)
  (let* ((*source-text* src) (*toks* (tokenize src)) (*pos* 0) (*no-struct* nil))
    (funcall thunk)))

(defun parse-program (src)
  "Parse SRC as a sequence of items. Returns a list of item nodes."
  (call-with-tokens src
    (lambda ()
      (loop until (tok-is (cur) :eof)
            append (spliced-items (parse-item))))))

(defun parse-repl-input (src)
  "Parse SRC as REPL input: any mix of items and statements, with an optional
trailing expression. Returns (values items statements tail-expression)."
  (call-with-tokens src
    (lambda ()
      (let ((items '()) (stmts '()) (tail nil))
        (flet ((statement ()
                 (multiple-value-bind (stmt is-tail) (parse-statement t)
                   (cond (is-tail (setf tail stmt))
                         (stmt (push stmt stmts))))))
          (loop until (tok-is (cur) :eof)
                do (cond ((attribute-start-p)
                          ;; in front of an item or of a statement: a #[cfg] may leave either out
                          (let ((attrs (parse-attributes)))
                            (cond ((cfg-off-p attrs) (skip-configured-out))
                                  ((item-start-p)
                                   (setf items (revappend (spliced-items (parse-item attrs)) items)))
                                  (t (statement)))))
                         ((item-start-p)
                          (setf items (revappend (spliced-items (parse-item)) items)))
                         (t (statement)))))
        (values (nreverse items) (nreverse stmts) tail)))))
