;;;; parser.lisp -- tokens -> s-expression AST (infrastructure, types, patterns, items)
;;;;
;;;; The AST is plain lists headed by keywords, e.g.
;;;;   (:binary :add (:path ("a") nil) (:lit-int 1 nil))
;;;; so Lisp code (and Lisp macros) can build and take apart Rust code freely.
;;;; Source locations live in a side table keyed on the node's cons cell.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; What is known of a node, beside it
;;;
;;; A node is a plain list, so what is known of it besides its parts -- where
;;; it was written, which macro wrote the name in it -- is kept in tables
;;; keyed on the node itself, on the cons that it is. Every such table is made
;;; with DEFINE-NODE-TABLE, and by nothing else: that puts it in a register,
;;; and whatever makes a tree again from another, as COPY-AST does for each
;;; instance of something generic, goes by the register to have the new tree
;;; know all that the old one did (see CARRY-NODE-NOTES). A table that is made
;;; any other way is one that a copy forgets.

(defvar *node-tables* '()
  "The names of the tables that are keyed on a node of the syntax tree, as
DEFINE-NODE-TABLE made them: the latest first.")

(defmacro define-node-table (name documentation)
  "Define NAME as a table of what is known of a node of the syntax tree,
keyed on the node itself, and put it in the register of such tables. What it
has of a node, it has of the node's copies (see CARRY-NODE-NOTES). It holds a
node no longer than the node is otherwise held."
  `(progn
     (defvar ,name (make-hash-table :test 'eq :weakness :key :synchronized t)
       ,documentation)
     (pushnew ',name *node-tables*)
     ',name))

(defun carry-node-notes (node copy)
  "COPY is to stand where NODE does, in another tree: from now on every
table of the register has of COPY what it has of NODE. => COPY."
  (dolist (name *node-tables* copy)
    (let ((table (symbol-value name)))
      (multiple-value-bind (note found) (gethash node table)
        (when found (setf (gethash copy table) note))))))

(defun fit-node-tables ()
  "Make every table of the register again, with room for what it holds now
and no more. A table keeps the room that it once needed: this is for when a
long text has been read and most of its tree let go, as the library's is
while the compiler is loaded, so that an image does not carry the room."
  (dolist (name *node-tables*)
    (let* ((old (symbol-value name))
           (new (make-hash-table :test 'eq :weakness :key :synchronized t
                                 :size (max 16 (hash-table-count old)))))
      (maphash (lambda (node note) (setf (gethash node new) note)) old)
      (setf (symbol-value name) new))))

(defvar *toks*)
(defvar *pos*)
(defvar *no-struct* nil "True while parsing an `if`/`while`/`match` head, where `x {` is not a struct literal.")

(defvar *crate*)                        ; (types.lisp, which is loaded after this, says what it is)

;;; What macros ask of the parser: see macros.lisp.

(defvar *macro-scope* '()
  "The macro_rules! macros that can be called by their names where the parser
is: each an RMACRO, the one that was defined last first.")

(defvar *macro-exports* '()
  "Those that #[macro_export] stands on, wherever they were defined: they are
called as `crate::name!`, and by their names in the crate's own module.")

(defvar *macro-items* '()
  "What a `use` of a macro makes of it, `pub(crate) use weigh;`: an item of the
module, which a path leads to. Each is (name macro module): the name that it
has there; the RMACRO, or the macro's own name where that is all that has been
read (see NOTE-EXPORTED-MACROS); and the names of the module, the outermost
first. See MACRO-ITEM. In the place of the macro there may be a path, which
leads into another crate: a `use` gave it the name, and a macro may be called
by that (see LED-TO-BY-USE).")

(defvar *crate-names* '()
  "The names that an `extern crate` gave to crates that have another, as (name
. the other): \"std\" after `extern crate std as base;`, and \"crate\" after
`extern crate self as tool;`.")

(defvar *macros-ahead* '()
  "The macros of the crate that are not exported, found before it is read: each
(name module function), FUNCTION being what gives the RMACRO. One that is an
item may be called above its definition.")

(defvar *module-depth* 0 "How many modules the parser is inside.")

(defvar *names-used* '()
  "What a `use` anywhere in the crate has been seen to bring in, each (called .
name); and (:ALL) where one brings in all that there is of something. See
NOTE-EXPORTED-MACROS and FIND-PROC-MACRO.")

(defvar *stable-only* nil
  "True where a `#![feature(..)]` is refused, as every rustc but a nightly one
does: a program is asked about so, and not compiled (see AS-RUSTC). Elsewhere
it is passed over.")

(defvar *configured* nil
  "While an item is read that a derive of a procedural macro's stands on: a list
of a list, of what its #[cfg]s and #[cfg_attr]s make of its tokens: each (from
to tokens), places in *TOKS* and what is there instead.")

(defvar *macros-by-glob* '()
  "The macros of other crates that a `use plank::*;` brought in, or a
`#[macro_use] extern crate plank;`: they are called by their names where no
macro of the crate's own is called that.")

(defvar *macros-handed-on* '()
  "The macros of other crates that a `pub use` in this one hands on: they are
this crate's too, to a crate that names it.")

(defvar *macros-defined* '()
  "The macro_rules! macros that have been defined since the compiler began on
what it is compiling, wherever in it they are.")

(defparameter *recursion-limit* 128
  "How many macro calls deep the parser goes before it gives up, as rustc
does: the crate says another number with #![recursion_limit = \"...\"].")

(defvar *file-folder* nil
  "The folder of the file that is being read, a pathname, if that is not the
program's own file: what a path that is written in it is from (see
FILE-FOLDER in driver.lisp).")

(defvar *module-home* nil
  "Where the files of the modules are that are declared where the parser is:
(folder . name), the folder NAME in FOLDER, or FOLDER itself without one. NIL
where nothing has said so: then it is the folder of the program's file (see
MODULE-HOME in driver.lisp).")

(defun path-said (attrs)
  "The path that `#[path = \"..\"]` among ATTRS says: a string, or NIL."
  (second (attr-named attrs "path")))

(defvar *module-names* '()
  "The names of those modules, the innermost first.")

(defvar *in-block* nil
  "True while the parser reads the statements of a block: a module that is
declared in one has no file that it could be in.")

(defvar *modules-in-doubt* '()
  "The modules of what is being compiled in which compile_error! stands among
the items, each as the names that lead to it from the crate. An item that
would have stood in its place might have been what a name means: so what a
name means there is not known for sure, and of a name that nothing is found
for there rustc says nothing. See NAMES-IN-DOUBT-P.")

(defvar *statement-head* nil
  "Where a statement is read that is in no block, a file's own when the file
is read as the prompt's lines are: the token that it begins with. A
compile_error! that is all of such a statement is among the crate's own
items, as rustc sees it (see COMPILE-ERROR-CALL).")

(defvar *statement-start* nil
  "While the expression that a statement begins with is read: (tokens .
position), the tokens that are being read and where in them the statement
begins. A path that a macro matched is the name of a macro there, as it is
for rustc, and nowhere else in an expression (see PARSE-MATCHED-EXPR).")

(defvar *at-prompt* nil
  "True while the parser reads what the prompt was given, outside any block:
a macro that is defined there may name the prompt's variables.")

(define-node-table *call-sites*
  "A node that a macro wrote, which says where it is when the program runs,
as dbg! does -> (line . column) of the call in the program's own text.")

(defvar *expanded* nil
  "The last expression that a macro wrote: where it is, is where the macro's
tokens say, and not where the call is.")

(defmacro with-crate-macros (&body body)
  "Run BODY with the macros of the crate of *CRATE-PACKAGE* there to be
called. Those that BODY defines are gone after it."
  `(call-with-crate-macros (lambda () ,@body)))

(defvar *skim* nil
  "True while the parser reads only to find where something ends: what a
macro is to match as an expression, say. No macro is called then, none is
defined, and nothing is kept of what is read.")

(defvar *angle-journal* nil
  "While *SKIM*: each token that EXPECT-CLOSE-ANGLE split, with what it was.")

(defvar *expansion* nil
  "True while the tokens that the parser reads are those that a macro wrote.")

(defvar *expansion-depth* 0 "How many macro calls the parser is inside.")

(defvar *said-there* nil
  "True while something is read that rustc has a way of its own with when it
is wrong: it says what is wrong there and then, and reads on from where the
thing ends. Such are the statements of a block, what stands in the round
brackets of an expression or of a call of a function, the arms of a `match`,
the fields of a struct, the parameters of a function and what an `impl`
holds. It matters for one thing: see LOST-VARIABLE.")

(defvar *pending-defs* '()
  "The macros defined, among the statements being read, since the last of
those statements: the latest first. See PLACE-PENDING-DEFS.")

(define-node-table *hygiene*
  "An AST node that names a variable or a label -> the expansions that wrote
the name, if a macro did: the latest last. Two names are one only if these
are the same for both. The nodes are those of a pattern that binds a name, of
a path of one name, of a loop with a label, of a `break` or `continue` to one,
and of a string (for the names in the braces of a format string).")

(defun node-hygiene (node) (and (consp node) (values (gethash node *hygiene*))))

(defun note-hygiene (tok node)
  "NODE names what the token TOK says. => NODE."
  (when (and (consp node) (tok-ctx tok))
    (setf (gethash node *hygiene*) (tok-ctx tok)))
  node)

(define-node-table *defs-before*
  "A statement, or the expression that a block ends with -> the macros that
were defined among the statements of its block since the statement before
it, the first first. What such a macro wrote may name the variables that
there were where it was defined: see LOOKUP-VAR.")

(defun place-pending-defs (node)
  "NODE is the next statement after the macros of *PENDING-DEFS*. => NODE."
  (when (and *pending-defs* (consp node))
    (setf (gethash node *defs-before*) (reverse *pending-defs*)
          *pending-defs* '()))
  node)

(define-node-table *poisoned*
  "The expressions that stand where a macro call was that could not be
expanded. What was wrong has been said: nothing more is said of them.")

(defvar *warnings*)
(defvar *move-errors*)

(define-node-table *locs*
  "AST node -> (line . col)")

(defun node-loc (node) (and (consp node) (gethash node *locs*)))

(define-node-table *parenthesized*
  "The AST nodes that were written in parentheses. `(a.b)` is the node of
`a.b` and no other, and where it is said to be is where the `(` is: so this
is what tells where the whole of it begins from where its first part does.")

(define-node-table *ends*
  "AST node -> (line . col) of the token that ends it, for the nodes of which
it is ever said where they end: the `}` of a block, the `;` of a statement.")

(defun node-end (node) (and (consp node) (gethash node *ends*)))

(defvar *written-locs* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "A place that TOK-LOC made -> the token that it is the place of, where a
macro of this text wrote that token: what is wrong at the place is wrong for
one call of the macro, and is said to be (see LOC-NOTES). (It is keyed on the
place and not on a node: the copy of a node is at the same place, the very
cons, so this is no table of the register.)")

(defun forget-written-locs ()
  "Forget which call of a macro wrote the token at each place: of a text
that nothing more will be said about, as the library's own is once it has
been declared."
  (setf *written-locs* (make-hash-table :test 'eq :weakness :key :synchronized t)))

(defvar *included-at* nil
  "While an expression is read that is in a file of its own, `include!(..)`:
the place (line . col) of the call. The nodes of it are all said to be there,
since what is said of a node is said of the file that the node's item is in.")

(defun tok-loc (tok)
  "Where the token TOK is, (line . col), in the text that is being read. A
token that a macro of another file wrote is where the call of that macro is:
what is said of a node is said of the file that the node's item is in. (So a
token that is where a `$name` of another file is, see TOK-AT, is where it was
written, to this.)"
  (when *included-at*
    (return-from tok-loc *included-at*))
  (let* ((there (tok-at tok))
         (tok (if (and there (not (foreign-source there))) there tok))
         (foreign (foreign-source tok))
         (at (if foreign (call-site tok) tok))
         (loc (cons (tok-line at) (tok-col at))))
    (when (and (tok-ctx tok) (not foreign))
      (setf (gethash loc *written-locs*) tok))
    loc))

(defun loc-notes (loc)
  "What there is to say of the place LOC besides what is wrong there: which
call of a macro it was that wrote what is there, if one did."
  (let ((tok (and loc (gethash loc *written-locs*))))
    (and tok (call-notes tok))))

(defun loc-error (loc message &rest keys)
  "The error that MESSAGE is, at the place LOC of the text being compiled,
(line . col) as TOK-LOC made it. KEYS are COMPILE-ERROR's. If a macro wrote
what is there, the error says which call of the macro it was for."
  (apply #'compile-error (car loc) (cdr loc) message
         :notes (append (getf keys :notes) (loc-notes loc))
         keys))

(defun mark-end (tok node)
  "Record where the token TOK is as where NODE ends. => NODE."
  (when (and tok (consp node))
    (setf (gethash node *ends*) (tok-loc tok)))
  node)

(define-node-table *lifetimes*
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

(define-node-table *item-home*
  "A fn item -> the impl or the trait that it is written in: which says what
`Self` is in its signature, and what other type parameters there are.")

(defun item-home (item) (and (consp item) (values (gethash item *item-home*))))

(define-node-table *rooted-paths*
  "The paths that were written with `::` in front, as `::core::cmp::max` is:
the list of a path's names -> T. Such a path starts outside the program,
where the standard library's crates are and nothing of the program's is.")

(defun rooted (segs)
  "Note that the path SEGS, the list of its names, was written with `::` in
front. => SEGS."
  (setf (gethash segs *rooted-paths*) t)
  segs)

(defun rooted-p (segs)
  "Was the path SEGS written with `::` in front?"
  (and (consp segs) (values (gethash segs *rooted-paths*))))

(defvar *generic-lifetimes* nil
  "The lifetimes that PARSE-GENERICS read the last time, each with what it is
to outlive: `<'a, 'b: 'a>` is ((\"a\") (\"b\" \"a\")).")

(defvar *where-lifetimes* nil
  "The same, of the last `where` that PARSE-WHERE read.")

(defvar *type-outlives* nil
  "The type parameters that PARSE-GENERICS read the last time, and
PARSE-WHERE since, which are bound by lifetimes, each with those: `<'a, F:
Fn() + 'a>` is ((\"F\" \"a\")).")

(defvar *maybe-unsized* nil
  "The names of the type parameters that PARSE-GENERICS read the last time,
and PARSE-WHERE since, which may be of a type that has no size, as `T:
?Sized` says.")

(defvar *self-lifetime* nil
  "The lifetime of the last `&'a self` that PARSE-PARAMS read, if it had one.")

(defvar *self-pointer* nil
  "The type of the `self` that was read last, where that is a pointer to what
it is a method of: see TYPED-SELF.")
(defvar *self-hygiene* nil
  "The expansions that wrote the last `self` that PARSE-PARAMS read as what a
method is called on, if a macro wrote it: see *HYGIENE*.")

(defun mark (tok node)
  "Record the location of TOK (a token, or another node) for NODE."
  (when (consp node)
    (let ((loc (etypecase tok
                 (tok (tok-loc tok))
                 (cons (node-loc tok))
                 (null nil))))
      (when loc (setf (gethash node *locs*) loc))))
  node)

(defun rust-error (where fmt &rest args)
  "Signal a compile error at WHERE: a token, an AST node, or NIL."
  (let ((message (apply #'format nil fmt args)))
    (etypecase where
      ;; (the text stops too soon, if that is where: but what a macro was
      ;; given, or wrote, is all there)
      (tok (error (token-error (tok-place where) message
                               :incomplete (and (eq (tok-kind where) :eof)
                                                (null (tok-val where))))))
      (cons (let ((loc (node-loc where)))
              (error (loc-error loc message))))
      (null (signal-compile-error nil nil nil message)))))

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
    (:eof (case (tok-val tok)
            (:arguments "end of macro arguments")
            (:expansion "end of macro expansion")
            (t "end of input")))
    (:group-open (format nil "`~A` metavariable" (tok-val tok)))
    (:group-close "the end of what a macro matched")
    (:str (format nil "string ~S" (tok-val tok)))
    (:bytes "a byte string")
    (:c-str "a C string")
    (:int (format nil "`~D`" (car (tok-val tok))))
    (:float "a float literal")
    (:char (format nil "character `~A`" (tok-val tok)))
    ;; (a word, a lifetime, a mark: as rustc names them)
    (t (token-descr tok))))

(defun expect-punct (p)
  (if (at-punct p) (next) (rust-error (cur) "expected `~A`, found ~A" p (describe-tok (cur)))))
(defun expect-kw (k)
  (if (at-kw k) (next) (rust-error (cur) "expected `~A`, found ~A" k (describe-tok (cur)))))
(defun expect-ident ()
  (if (at-ident) (tok-val (next)) (identifier-expected (cur))))

(defun identifier-expected (tok)
  "Signal that a name was to stand at TOK, and none does: in rustc's words."
  (rust-error tok "expected identifier, found ~A"
              (if (eq (tok-kind tok) :group-open)
                  "metavariable"        ; (which is all that rustc says of what a macro matched)
                  (token-descr tok))))

(defun note-angle (tok)
  "TOK is about to be split, where what is read is only skimmed."
  (push (list tok (tok-val tok) (tok-col tok) (tok-pos tok)) *angle-journal*))

(defun expect-close-angle ()
  "Consume one `>`, splitting `>>`, `>=` and `>>=` when generics close back to back."
  (let ((tok (cur)))
    ;; (what is only skimmed is read again: it is put back as it was)
    (when (and *skim* (not (at-punct ">")))
      (note-angle tok))
    (cond ((at-punct ">") (next))
          ((at-punct ">>") (setf (tok-val tok) ">"))
          ((at-punct ">=") (setf (tok-val tok) "="))
          ((at-punct ">>=") (setf (tok-val tok) ">="))
          (t (rust-error tok "expected `>`, found ~A" (describe-tok tok))))))

(defun at-close-angle ()
  "Does a `>` come next that EXPECT-CLOSE-ANGLE would take: alone, or as the
first of `>>`, `>=` or `>>=`?"
  (or (at-punct ">") (at-punct ">>") (at-punct ">=") (at-punct ">>=")))

(defun open-angle-p (tok)
  "Is the token TOK a `<` that may open the types a path is given: `<`, or
the `<<` that two of them are when they open back to back, or the `<-` of
`shifted::<-3>()`?"
  (or (tok-is tok :punct "<") (tok-is tok :punct "<<") (tok-is tok :punct "<-")))

(defun at-open-angle () (open-angle-p (cur)))

(defun accept-open-angle ()
  "Consume one `<`, if one comes next: splitting `<<`, as EXPECT-CLOSE-ANGLE
splits `>>`, where generics open back to back, `Vec<<T as Shape>::Side>`.
=> true if one did."
  (let ((tok (cur)))
    (cond ((at-punct "<") (next))
          ((or (at-punct "<<") (at-punct "<-"))
           (when *skim* (note-angle tok))
           (setf (tok-val tok) (subseq (tok-val tok) 1))
           ;; (what is left of it is one further on)
           (when (tok-col tok) (incf (tok-col tok)))
           (when (tok-pos tok) (incf (tok-pos tok)))
           tok))))

(defun type-of-trait-ahead-p ()
  "Does something come next that is said of a type of a trait: a name, and
then a `=` or a `:`? There may be lifetimes between the two, which are the
type's own: the `Item<'a> =` of `Lender<Item<'a> = &'a str>`."
  (flet ((said-p (i) (or (tok-is (la i) :punct "=") (tok-is (la i) :punct ":"))))
    (and (at-ident)
         (or (said-p 1)
             (and (tok-is (la) :punct "<") (tok-is (la 2) :lifetime)
                  (loop for i from 2
                        do (cond ((or (tok-is (la i) :lifetime) (tok-is (la i) :punct ",")))
                                 ((tok-is (la i) :punct ">") (return (said-p (1+ i))))
                                 (t (return (tok-is (la i) :punct ">="))))))))))

(defun parse-generic-args (&optional bindings)
  "The types that a path is given, wherever one is: after the name of a
type, `Vec<u8>`, or after `::` where an expression or a pattern is read,
`Vec::<u8>::new()`, `.collect::<Vec<_>>()`. The cursor is past the `<` that
opens them: read them up to the `>` that closes them, and past it. => (values
types lifetimes): the types in order, and the lifetimes among them, each as
TAKE-LIFETIME has it. With BINDINGS, a type may be `Item = u32`, which says
what a type of a trait is: that is (:t-binding name type) among the types. And
it may be `Item: Display`, which asks something of it: (:t-bounded name bounds)
among them, until ASKED-OF-ITEMS or MADE-IMPLS has seen to it.
There may be no types at all, and a comma may follow the last."
  (let ((types '()) (lifetimes '()))
    (loop until (at-close-angle)
          do (cond ((tok-is (cur) :lifetime) (push (take-lifetime) lifetimes))
                   ((and bindings (type-of-trait-ahead-p))
                    (let ((tok (cur))
                          (name (expect-ident)))
                      (when (accept-open-angle)
                        (loop until (at-close-angle) do (next))
                        (expect-close-angle))
                      (push (mark tok (if (accept-punct "=")
                                          (list :t-binding name (parse-type))
                                          (progn (expect-punct ":")
                                                 (list :t-bounded name (values (parse-bounds))))))
                            types)))
                   ((const-argument-ahead-p) (push (parse-const-argument) types))
                   ((generic-arg-ahead-p)
                    (push (parse-type) types)
                    (when (and bindings (at-punct "="))
                      (rust-error (cur) "what an associated type is of some types that it is given, as in ~
                                         `Of<u8> = Vec<u8>`, is not supported yet")))
                   ;; (a second comma, or what ends something else: in rustc's words)
                   (t (rust-error (cur) "expected one of `>`, a const expression, lifetime, or type, found ~A"
                                  (token-descr (cur)))))
             (unless (accept-punct ",") (return)))
    (expect-close-angle)
    (values (nreverse types) (nreverse lifetimes))))

(defun const-argument-ahead-p ()
  "Does a value begin here, where a path is given its arguments: a literal,
of whatever kind, or an expression in braces? (A
name alone, `Ring<u8, SLOTS>`, is read as the type that it looks like: what
it names is asked when it is known what it stands for. See ARGUMENT-FOR.)"
  (let ((tok (cur)))
    (or (member (tok-kind tok) '(:int :float :str :bytes :c-str :char))
        (at-punct "{")
        (and (at-punct "-") (or (tok-is (la) :int) (tok-is (la) :float)))
        (at-kw "true") (at-kw "false")
        (at-group "literal" "expr" "block"))))

(defun parse-const-argument ()
  "One of those: (:t-const EXPRESSION)."
  (let ((tok (cur)))
    (mark tok (list :t-const (if (accept-punct "{")
                                 (prog1 (parse-expr) (expect-punct "}"))
                                 (parse-unary))))))

(defun generic-arg-ahead-p ()
  "May one of the things that a path is given begin here: a type, or what
Rust has besides types and lifetimes, a constant, which is a literal or
stands in braces?"
  (let ((tok (cur)))
    (or (may-begin-p "ty" tok)
        (member (tok-kind tok) '(:int :float :str :bytes :c-str :char))
        (tok-is tok :punct "{") (tok-is tok :punct "-")
        (tok-is tok :kw "true") (tok-is tok :kw "false"))))

(defmacro comma-list ((close) &body body)
  "Parse BODY repeatedly, separated by commas, until the punctuation CLOSE (consumed)."
  `(loop until (accept-punct ,close)
         collect (prog1 (progn ,@body)
                   (unless (at-punct ,close) (expect-punct ",")))))

;;; ------------------------------------------------------------------
;;; What a macro matched, and calls of macros

(defun at-group (&rest kinds)
  "Does something come next that a macro matched as one of KINDS, \"expr\",
\"ty\" and so on? It stands in its expansion between two tokens of its own."
  (let ((tok (cur)))
    (and (eq (tok-kind tok) :group-open)
         (member (tok-val tok) kinds :test #'string=)
         t)))

(defun end-group ()
  (if (eq (tok-kind (cur)) :group-close)
      (next)
      (rust-error (cur) "expected the end of what the macro matched here, found ~A"
                  (describe-tok (cur)))))

(defmacro in-group (&body body)
  "Read with BODY what the macro matched, all of it. It is as if it stood in
parentheses: whatever is around it has no say in how it is read."
  `(progn (next)
          (let ((*no-struct* nil))
            (prog1 (progn ,@body) (end-group)))))

(defun library-path-ahead ()
  "If the path of the standard library comes next, `std::`, `core::` or
`alloc::`, with `::` before it or without => how many tokens that is, and the
library's name."
  (let* ((k (if (at-punct "::") 1 0))
         (name (la k)))
    (when (and (eq (tok-kind name) :ident)
               (member (tok-val name) '("std" "core" "alloc") :test #'string=)
               (tok-is (la (1+ k)) :punct "::"))
      (values (+ k 2) (tok-val name)))))

(defun wanted-next (what)
  "Signal that WHAT was to come next, \"one of `!` or `::`\" say, and that
something else does: at that. Where what a macro wrote ends there, rustc has
it that the expansion is incomplete, and says so just after the last of it."
  (let ((tok (cur)))
    (if (and (eq (tok-kind tok) :eof) (eq (tok-val tok) :expansion))
        (rust-error (just-after tok)
                    "macro expansion ends with an incomplete expression: expected ~A" what)
        (rust-error tok "expected ~A, found ~A" what (token-descr tok)))))

(defun no-macro-brackets ()
  "Signal that the brackets of a macro's call were to stand here, after its
name and `!`: at what stands here."
  (wanted-next "one of `(`, `[`, or `{`"))

(defun path-ahead ()
  "If a path of two names or more comes next, `plank::timber::weigh`, with
none of what types are given => how many tokens that is, and its names but for
the last."
  (let ((k (if (at-punct "::") 1 0)) (names '()))
    (loop while (and (eq (tok-kind (la k)) :ident) (tok-is (la (1+ k)) :punct "::"))
          do (push (tok-val (la k)) names)
             (incf k 2))
    (and names (eq (tok-kind (la k)) :ident) (values (1+ k) (nreverse names)))))

(defparameter *macros-of-modules* '(("ptr" "addr_of" "addr_of_mut") ("pin" "pin") ("task" "ready"))
  "The macros that a module of the standard library has, and not its root:
the module's name, and theirs.")

(defun module-macro-p (path name)
  "Is NAME! by the path PATH, the names before its own, one of those: by the
whole of it, `std::ptr`, or by the module's name?"
  (let ((path (if (and (cdr path) (member (first path) '("std" "core") :test #'string=))
                  (rest path)
                  path)))
    (and path (null (cdr path))
         (member name (cdr (assoc (first path) *macros-of-modules* :test #'string=))
                 :test #'string=)
         t)))

(defun macro-from (path name)
  "Where the macro NAME is from that is called by the path PATH, the names
before its own: T if it is named as one that the crate exports, the library's
name if as one of its own, and PATH by any other. NIL if by none, as one of a
library's module counts: that has it by its name."
  (let* ((known (cdr (assoc (first path) *crate-names* :test #'equal)))
         (path (if known (cons known (rest path)) path)))
    (cond ((or (null path) (module-macro-p path name)) nil)
          ((cdr path) path)
          ((string= (first path) "crate") t)
          ((member (first path) '("std" "core" "alloc") :test #'string=) (first path))
          (t path))))

(defun macro-call-ahead (&optional reading)
  "If a call of a macro comes next, `name!(...)` with brackets of any kind,
or `crate::name!(...)`, or `std::name!(...)` => (values k name-token from):
how many tokens there are before its `!`, the token that is the macro's
name, and where the macro is said to be from: T if it is named as one that
the crate exports, the name of the standard library if as one of its own,
the names before its own if it is called by any other path, as in
`plank::name!(...)`, and otherwise NIL. NIL if no call comes next. The name may be a path that a
macro matched, if the path is one name: where a statement, an item, a type
or a pattern begins that names a macro as well as the name itself does.
READING is true where the parser is to read what comes next: then the name of
a macro and its `!` with no brackets after them are a call all the same, one
that is cut short, and that is signalled (see NO-MACRO-BRACKETS)."
  (flet ((bang-at (k)
           (when (tok-is (la k) :punct "!")
             (cond ((plain-bracket-p (la (1+ k))) k)
                   (reading
                    (dotimes (i (1+ k)) (next))
                    (no-macro-brackets))))))
    (multiple-value-bind (n library) (library-path-ahead)
      (cond (n (and (tok-is (la n) :ident)
                    (let ((k (bang-at (1+ n))))
                      (and k (values k (la n) library)))))
            ((and (at-group "path") (tok-is (la) :ident) (eq (tok-kind (la 2)) :group-close))
             (let ((k (bang-at 3)))
               (and k (values k (la) nil))))
            ((not (at-ident)) nil)
            ((bang-at 1) (values 1 (cur) nil))
            ((and (at-ident "crate") (tok-is (la) :punct "::") (tok-is (la 2) :ident)
                  (bang-at 3))
             (values 3 (la 2) t))
            (t (multiple-value-bind (n path) (path-ahead)
                 (let ((k (and n (bang-at n))))
                   (and k (values k (la (1- n)) (macro-from path (tok-val (la (1- n)))))))))))))

(defun braced-macro-ahead-p ()
  "Does a call of a macro with braces come next, `name! { ... }`?"
  (let ((k (macro-call-ahead)))
    (and k (tok-is (la (1+ k)) :punct "{"))))

(defun macro-definition-ahead-p ()
  "Does `macro_rules!` come next?"
  (and (at-ident "macro_rules") (tok-is (la) :punct "!")))

(defun no-macro-rules-bang ()
  "Signal what rustc says of `macro_rules` with a word after it, where an
item or a statement was to begin, if that comes next: it takes them for the
definition of a macro, which lacks its `!`. (After anything else,
`macro_rules` is a name like any other.)"
  (when (and (at-ident "macro_rules") (word-tok-p (la)))
    (rust-error (cur) "expected `!` after `macro_rules`")))

(defun no-macro-definition (tok)
  "Signal, at the token TOK, that a macro is defined there, among what an
`impl` or a trait holds."
  (rust-error tok "macro definition is not supported in `trait`s or `impl`s"))

(defun library-thread-local-ahead ()
  "If `std::thread_local!` comes next => how many tokens there are before
that name."
  (multiple-value-bind (n library) (library-path-ahead)
    (and n (string= library "std")
         (tok-is (la n) :ident "thread_local")
         (tok-is (la (1+ n)) :punct "!")
         n)))

(defmacro with-expansion ((toks) &body body)
  "Run BODY with the parser reading TOKS, the tokens that a macro wrote."
  `(let ((*toks* ,toks) (*pos* 0) (*no-struct* nil) (*expansion* t) (*said-there* nil)
         (*configured* nil)
         (*generic-lifetimes* nil) (*where-lifetimes* nil) (*type-outlives* nil)
         (*self-lifetime* nil) (*self-hygiene* nil) (*self-pointer* nil))
     ,@body))

;;; ------------------------------------------------------------------
;;; Types

(defparameter *primitive-type-names*
  '("i8" "i16" "i32" "i64" "i128" "isize" "u8" "u16" "u32" "u64" "u128" "usize"
    "f32" "f64" "bool" "char" "str" "String"))

(defvar *type-ends-at-plus* nil
  "True while the type that an `as` is to is read. A `+` after that type is
the expression's: `depth as u32 + 1` is a sum, in what a macro is given as
anywhere else. (See PARSE-TYPE, which takes a `+` for more of the type only
where a macro's tokens are measured.)")

(defun parse-type ()
  (when (macro-call-ahead t)            ; (what it writes is where its tokens say)
    (return-from parse-type (parse-macro-elsewhere :type)))
  (let ((tok (cur))
        ;; (it is so for this type, and for what a reference here is to.
        ;; A type between brackets is by itself again.)
        (ends-at-plus *type-ends-at-plus*)
        (*type-ends-at-plus* nil))
    (mark tok
          (cond
            ((at-group "ty" "path") (in-group (parse-type)))
            ((accept-punct "&")
             (let* ((lifetime (take-lifetime))
                    (mut (and (accept-kw "mut") t)))
               (with-lifetimes (list :t-ref mut (let ((*type-ends-at-plus* ends-at-plus))
                                                  (parse-type)))
                 (and lifetime (list lifetime)))))
            ((accept-punct "&&")
             (let* ((lifetime (take-lifetime))
                    (mut (and (accept-kw "mut") t)))
               (list :t-ref nil
                     (mark tok (with-lifetimes
                                   (list :t-ref mut (let ((*type-ends-at-plus* ends-at-plus))
                                                      (parse-type)))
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
            ((accept-punct "*")
             (let ((mut (and (accept-kw "mut") t)))
               (unless (or mut (accept-kw "const"))
                 (rust-error (cur) "expected `mut` or `const` keyword in raw pointer type"))
               (list :t-ptr mut (let ((*type-ends-at-plus* ends-at-plus))
                                  (parse-type)))))
            ;; for<'a> fn(&'a u8) -> &'a u8: the lifetimes say nothing here
            ((and (not *skim*) (at-kw "for") (tok-is (la) :punct "<"))
             (skip-for-lifetimes)
             (unless (some-kw '("fn" "unsafe" "extern"))
               (rust-error (cur) "expected a function pointer type, found ~A" (token-descr (cur))))
             (parse-type))
            ((or (at-kw "unsafe") (at-kw "extern")) ; unsafe extern "C" fn(u8)
             (let ((unsafe (and (accept-kw "unsafe") t)))
               (when (accept-kw "extern")
                 (when (tok-is (cur) :str) (next)))
               (expect-kw "fn")
               (parse-fn-type-tail nil unsafe)))
            ;; Where a macro only matches a type, to say it again or to leave
            ;; it out, it may be one that cannot be used here; and one that
            ;; could be used nowhere, which rustc takes as it takes the rest.
            ((and *skim* (or (at-punct "?") (tok-is (cur) :lifetime)
                             (and (at-kw "for") (tok-is (la) :punct "<"))))
             ;; bounds with no `dyn` before them: 'a + Shape, ?Sized, for<'a> fn(&'a u8)
             (multiple-value-bind (bounds lifetimes) (parse-bounds)
               (when (and (null bounds) lifetimes (tok-is tok :lifetime)
                          (not (tok-is (la -1) :punct "+")))
                 (rust-error tok "lifetime in trait object type must be followed by `+`")))
             (list :t-infer))
            ((or (at-kw "dyn") (at-kw "impl"))
             ;; dyn Shape + Send, impl Fn(i32) -> i32, impl Iterator<Item = u32>
             (let ((impl (string= (tok-val (next)) "impl")))
               (multiple-value-bind (bounds lifetimes)
                   (if (and *skim* (not (bound-start-p)))
                       (values '() '())
                       (parse-bounds))
                 (if impl
                     (made-impls bounds)
                     (let ((bounded (cl:some #'bounded-types bounds)))
                       (when (and bounded (not *skim*))
                         (rust-error (first bounded) "associated type bounds are not allowed in `dyn` types"))))
                 (with-lifetimes (list :t-dyn bounds impl) lifetimes))))
            ((accept-open-angle)
             ;; <Type as Trait>::Name
             (let* ((ty (parse-type))
                    (trait (and (accept-kw "as") (parse-type))))
               (expect-close-angle)
               (expect-punct "::")
               (let ((name (expect-ident)))
                 ;; <Type as Trait>::Name<'a, u8>
                 (if (accept-open-angle)
                     (multiple-value-bind (args lifetimes) (parse-generic-args)
                       (with-lifetimes (list* :t-qpath ty trait name (and args (list args)))
                         lifetimes))
                     (list :t-qpath ty trait name)))))
            ((at-kw "fn") (next) (parse-fn-type-tail))
            ((or (at-ident) (at-punct "::"))
             (let* ((outside (accept-punct "::")) ; ::std::string::String
                    (segs (list (expect-ident))) (toks (list (la -1))) (args nil) (lifetimes '()))
               (loop while (and (at-punct "::") (tok-is (la) :ident))
                     do (next) (push (cur) toks) (push (expect-ident) segs))
               (setf segs (mark-segments (nreverse segs) (nreverse toks)))
               (when outside (rooted segs))
               (cond ((and (member (car (last segs)) '("Fn" "FnMut" "FnOnce") :test #'string=)
                           (at-punct "("))
                      (parse-fn-type-tail (car (last segs))))
                     ((and (member (car (last segs)) '("AsyncFn" "AsyncFnMut" "AsyncFnOnce")
                                   :test #'string=)
                           (at-punct "("))
                      (parse-async-fn-type-tail (car (last segs))))
                     ;; (a macro takes `name(u8) -> u8` for a type whatever the
                     ;; name: only its use as one is refused)
                     ((and *skim* (at-punct "("))
                      (skip-balanced)
                      (when (accept-punct "->") (parse-type))
                      (list :t-infer))
                     (t
                      (when (at-punct "::") (next)) ; Vec::<T> in type position
                      (when (and (not (member (car (last segs)) *primitive-type-names* :test #'string=))
                                 (accept-open-angle))
                        ;; Vec<u8>, Parser<'a>, Iterator<Item = u32>
                        (multiple-value-setq (args lifetimes) (parse-generic-args t)))
                      (when (and *skim* (not ends-at-plus)
                                 (accept-punct "+")) ; Shape + Send, with no `dyn`
                        (when (bound-start-p) (parse-bounds)))
                      (with-lifetimes (list :t-path segs args) lifetimes)))))
            (t (rust-error tok "expected type, found ~A" (token-descr tok)))))))

(defun take-lifetime ()
  "The lifetime that comes next, if one does: (name line . col)."
  (when (tok-is (cur) :lifetime)
    (let ((tok (next)))
      (list* (tok-val tok) (tok-line tok) (tok-col tok)))))

(defun skip-for-lifetimes ()
  "Past the `for<'a, 'b>` that a bound may begin with, or what is bound."
  (when (and (tok-is (cur) :kw "for") (tok-is (la) :punct "<"))
    (next)
    (next)
    (loop until (at-punct ">")
          do (next)
             (when (tok-is (cur) :eof) (return)))
    (expect-close-angle)))

;;; `impl Iterator<Item: Display>` asks something of a type of the trait where
;;; the trait is named. There is no such thing in the tree: what it stands for
;;; is written in its place. In an `impl Trait`, that is `Item = impl Display`.
;;; Where something is asked of a type that has a name, `I: Iterator<Item:
;;; Display>`, it is one more clause of the `where`, `<I as Iterator>::Item:
;;; Display`.

(defun bounded-types (bound)
  "The (:t-bounded name bounds) among what BOUND gives its trait."
  (and (eq (car bound) :t-path)
       (remove :t-bounded (third bound) :key #'car :test-not #'eq)))

(defun made-impls (bounds)
  "BOUNDS, those of an `impl Trait`, with the `Item: Display` of each as the
`Item = impl Display` that it is there. => BOUNDS."
  (dolist (bound bounds bounds)
    (when (bounded-types bound)
      (setf (third bound)
            (mapcar (lambda (arg)
                      (if (eq (car arg) :t-bounded)
                          (mark arg (list :t-binding (second arg)
                                          (mark arg (list :t-dyn (made-impls (third arg)) t))))
                          arg))
                    (third bound))))))

(defun asked-of-items (subject bounds)
  "BOUNDS are asked of the type SUBJECT. Take the `Item: Display` out of each:
=> what they are as clauses of a `where`, ((type bounds) ...)."
  (loop for bound in bounds
        append (loop for (nil name asked) in (bounded-types bound)
                     for arg in (bounded-types bound)
                     do (setf (third bound) (remove arg (third bound)))
                     append (let* ((trait (list :t-path (second bound)
                                                (remove-if (lambda (arg)
                                                             (member (car arg) '(:t-binding :t-bounded)))
                                                           (third bound))))
                                   (item (mark arg (list :t-qpath subject (mark bound trait) name)))
                                   (within (asked-of-items item asked)))
                              (cons (list item asked) within)))))

(defvar *asked-in-generics* '()
  "What PARSE-GENERICS read the last time that belongs in a `where`, until
PARSE-WHERE takes it: see ASKED-OF-ITEMS.")

(defvar *known-of-types* '()
  "What the trait that is being read says of the types of its types, `type Row:
IntoIterator<Item: Display>;`, as the clauses of a `where`.")

(defun parse-bounds ()
  "Shape + Send + 'a  =>  the bounds as a list of types: and, as a second
value, the lifetimes among them (see *LIFETIMES*), which say nothing to the
checker. The third is true where `?Sized` is among them (see
*MAYBE-UNSIZED*)."
  (let ((bounds '()) (lifetimes '()) (unsized nil))
    (loop
      ;; for<'a> Fn(&'a str) -> usize: the lifetimes, again, say nothing
      (skip-for-lifetimes)
      (cond ((tok-is (cur) :lifetime) (push (take-lifetime) lifetimes))
            ((accept-punct "?") (parse-type) (setf unsized t))
            ;; use<'a, T>: what may be held on to of these, and of no others
            ((accept-kw "use")
             (expect-punct "<")
             (loop until (at-close-angle)
                   do (if (tok-is (cur) :lifetime) (take-lifetime) (parse-type))
                      (unless (accept-punct ",") (return)))
             (expect-close-angle))
            (t (push (parse-type) bounds)))
      ;; (a `+` may trail: `dyn Shape +`)
      (unless (and (accept-punct "+") (bound-start-p)) (return)))
    (values (nreverse bounds) (nreverse lifetimes) unsized)))

(defun bound-start-p ()
  "May a bound begin here: a trait, a lifetime, `?Sized`, `for<'a> ...`?"
  (let ((tok (cur)))
    (or (tok-is tok :lifetime)
        (tok-is tok :punct "?") (tok-is tok :punct "(") (tok-is tok :punct "::")
        (tok-is tok :kw "for") (tok-is tok :kw "use")
        (at-group "ty" "path")
        (path-word-p tok))))

(defun parse-async-fn-type-tail (trait)
  "After the name of TRAIT, `AsyncFn(u8) -> u8`: it is `Fn(u8)` with what an
`async fn` returns that is written with `-> u8`."
  (destructuring-bind (head params ret trait . more)
      (parse-fn-type-tail (subseq trait (length "Async")))
    (list* head params (list :t-async ret) trait more)))

(defun parse-fn-type-tail (&optional trait unsafe)
  "TRAIT: \"Fn\", \"FnMut\" or \"FnOnce\", for a closure type; NIL for `fn(..)`.
UNSAFE is true of an `unsafe fn(..)`."
  (unless (at-punct "(")
    ;; (which rustc says just after the `fn`)
    (rust-error (after-token (la -1)) "missing parameters for function definition"))
  (expect-punct "(")
  (let ((params (let ((*said-there* (or *said-there* (null trait))))
                  (comma-list (")")
                    ;; `fn(line: &str, _: usize)`: a name is for who reads it
                    (progn (when (and (null trait) (at-ident) (tok-is (la) :punct ":"))
                             (next)
                             (next))
                           (parse-type)))))
        (ret (if (accept-punct "->") (parse-type) (list :t-tuple nil))))
    (list* :t-fn params ret trait (and unsafe (list t)))))

;;; ------------------------------------------------------------------
;;; Patterns

(defun parse-pattern ()
  "pattern ::= simple ('|' simple)*"
  ;; (alternatives are where the first of them is, or the `|` before it)
  (let* ((bar (and (at-punct "|") (next)))
         (tok (cur))
         (first (parse-pattern-1)))
    (if (at-punct "|")
        (let ((alts (list first)))
          (loop while (accept-punct "|") do (push (parse-pattern-1) alts))
          (mark (or bar tok) (list :p-or (nreverse alts))))
        first)))

(defun parse-pattern-literal ()
  "A literal usable in a pattern, as an expression node."
  (let ((tok (cur)))
    (mark tok
          (cond ((and *skim* (at-group "expr")) ; (any will do, until it is used as a pattern)
                 (setf *pos* (tree-end *toks* *pos*))
                 (list :lit-bool t))
                ((at-group "literal" "expr") (in-group (parse-pattern-literal)))
                ((accept-punct "-")
                 (list :unary :neg (parse-pattern-literal)))
                ((tok-is tok :int) (next)
                 (note-literal-lint (list :lit-int (car (tok-val tok)) (cdr (tok-val tok)))))
                ((tok-is tok :float) (next)
                 (note-literal-lint (list :lit-float (car (tok-val tok)) (cdr (tok-val tok)))))
                ((tok-is tok :char) (next) (list :lit-char (tok-val tok)))
                ((tok-is tok :str) (next) (list :lit-str (tok-val tok)))
                ((accept-kw "true") (list :lit-bool t))
                ((accept-kw "false") (list :lit-bool nil))
                (t (rust-error tok "expected a literal pattern, found ~A" (describe-tok tok)))))))

(defun byte-string-start-p ()
  "Is a byte string next, or one that a macro matched?"
  (or (tok-is (cur) :bytes)
      (and (at-group "literal" "expr") (tok-is (la) :bytes))))

(defun parse-byte-string-pattern ()
  "`b\"ok\"` as a pattern is `[b'o', b'k']`, of an array as of a slice."
  (if (tok-is (cur) :bytes)
      (let ((tok (next)))
        (mark tok (list :p-slice
                        (map 'list (lambda (byte)
                                     (mark tok (list :p-lit (mark tok (list :lit-int byte nil)))))
                             (tok-val tok)))))
      (in-group (parse-byte-string-pattern))))

(defun left-out-p ()
  "Read the attributes in front of a parameter or a field, if it has any.
=> true if a #[cfg] leaves it out."
  (and (attribute-start-p) (cfg-off-p (parse-attributes))))

(defun pattern-literal-start-p ()
  (let ((tok (cur)))
    (or (at-group "literal" "expr")
        (member (tok-kind tok) '(:int :float :char :str))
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

(defun pattern-path ()
  "The path that a pattern begins with, as its names: written out, or what a
macro matched as a path. A second value is true of the latter."
  (flet ((names (&optional matched)
           (let* ((outside (accept-punct "::")) ; ::std::option::Option
                  (toks (list (cur))) (segs (list (expect-ident))))
             ;; (a path that a macro matched may be written as a type is: Vec<u8>)
             (loop while (or (at-punct "::") (and matched (at-open-angle)))
                   do (unless (at-open-angle) (next))
                      (cond ((accept-open-angle)
                             ;; Option::<u8>::Some(n): the types say nothing
                             ;; that the value's type does not
                             (parse-generic-args))
                            (t (push (cur) toks) (push (expect-ident) segs))))
             (setf segs (mark-segments (nreverse segs) (nreverse toks)))
             (if outside (rooted segs) segs))))
    (if (at-group "path")
        (values (in-group (names t)) t)
        (values (names) nil))))

(defun parse-pattern-1 ()
  (when (macro-call-ahead t)            ; (what it writes is where its tokens say)
    (return-from parse-pattern-1 (parse-macro-elsewhere :pattern)))
  (let ((tok (cur)))
    (mark tok
          (cond
            ((at-group "pat" "pat_param") (in-group (parse-pattern)))
            ((at-group "ty") (misplaced-type tok "pattern"))
            ((at-ident "_") (next) (list :p-wild))
            ((at-punct "..")
             ;; `..` alone is the rest of what is being taken apart; with
             ;; something after it, a range that has no low end: ..10
             (if (let ((*pos* (1+ *pos*)))
                   (or (pattern-literal-start-p) (and (at-ident) (not (at-ident "_")))))
                 (parse-range-rest nil)
                 (progn (next) (list :p-rest))))
            ((at-punct "..=") (parse-range-rest nil))
            ((byte-string-start-p) (parse-byte-string-pattern))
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
                   ;; (a pattern in parentheses is where it is itself written,
                   ;; as rustc has it: not where its `(` is)
                   (return-from parse-pattern-1 (first elts))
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
                    (name-tok (cur))
                    (name (expect-ident))
                    (sub (and (accept-punct "@") (parse-pattern-1))))
               (note-hygiene name-tok
                             (list :p-bind name (and mut (not by-ref))
                                   (cond ((and by-ref mut) :ref-mut) (by-ref :ref)) sub))))
            ((at-open-angle)
             ;; <Type as Trait>::NAME, a constant by the impl that has it
             (accept-open-angle)
             (let* ((ty (parse-type))
                    (trait (and (accept-kw "as") (parse-type))))
               (unless (at-punct ">")
                 (rust-error (cur) "expected one of `>` or `as`, found ~A" (token-descr (cur))))
               (expect-close-angle)
               (expect-punct "::")
               (let ((name (expect-ident)))
                 (cond ((or (at-punct "::") (at-punct "(") (at-punct "{"))
                        (loop while (accept-punct "::") do (expect-ident))
                        (when (or (at-punct "(") (at-punct "{")) (skip-balanced))
                        ;; (a macro may match one, to say it again or to leave it out)
                        (unless *skim*
                          (rust-error tok "a path with `<...>` before it is not supported in a pattern"))
                        (list :p-wild))
                       ;; the pattern is the constant's name, and with it the
                       ;; expression that says whose constant: see CONSTANT-BY-PATH
                       (t (list :p-path (list name) (mark tok (list :qpath ty trait name nil))))))))
            ((or (at-ident) (at-group "path") (at-punct "::"))
             (multiple-value-bind (segs matched) (pattern-path)
               (cond ((or (at-punct "..=") (at-punct "...") (at-punct ".."))
                      ;; a constant as the low end of a range: i32::MIN..=-1
                      (parse-range-rest (mark tok (list :path segs nil))))
                     ((accept-punct "(")
                      (list :p-tuple-struct segs (comma-list (")") (parse-pattern))))
                     ((at-punct "{")
                      (next)
                      (let ((fields '()) (rest nil) (*said-there* t))
                        (loop until (accept-punct "}")
                              do (cond ((accept-punct "..") (setf rest t))
                                       (t (let* ((off (left-out-p))
                                                 (ftok (cur))
                                                 (by-ref (and (accept-kw "ref") t))
                                                 (mut (and (accept-kw "mut") t))
                                                 (name-tok (cur))
                                                 (name (if (tok-is (cur) :int)
                                                           (princ-to-string (car (tok-val (next))))
                                                           (expect-ident))))
                                            (push (mark ftok
                                                        (list name
                                                              (if (and (not by-ref) (not mut) (accept-punct ":"))
                                                                  (parse-pattern)
                                                                  (note-hygiene
                                                                   name-tok
                                                                   (mark ftok
                                                                         (list :p-bind name (and mut (not by-ref))
                                                                               (cond ((and by-ref mut) :ref-mut) (by-ref :ref))
                                                                               nil))))))
                                                  fields)
                                            (when off (pop fields)))))
                                 (unless (at-punct "}") (expect-punct ",")))
                        (list :p-struct segs (nreverse fields) rest)))
                     ((or matched (cdr segs)) (list :p-path segs))
                     ((accept-punct "@")
                      (note-hygiene tok (list :p-bind (car segs) nil nil (parse-pattern-1))))
                     (t (note-hygiene tok (list :p-bind (car segs) nil nil nil))))))
            ;; (a keyword is a word: so it is as a name that rustc refuses it)
            ((eq (tok-kind tok) :kw) (identifier-expected tok))
            (t (when (accept-punct "-")   ; (the start of a number that is not there)
                 (setf tok (cur)))
               (rust-error tok "expected pattern, found ~A" (token-descr tok)))))))

;;; ------------------------------------------------------------------
;;; Items

(defun attribute-start-p ()
  (and (at-punct "#") (or (tok-is (la) :punct "[")
                          (and (tok-is (la) :punct "!") (tok-is (la 2) :punct "[")))))

(define-node-table *derive-paths*
  "A `#[derive(...)]`, as the list of words that PARSE-ATTRIBUTES makes of
it -> the paths that it names, each as it was written: the list of a path's
names, which knows where each of them stands (see SEGMENT-LOC) and whether
`::` was in front (see ROOTED-P).")

(define-node-table *attribute-places*
  "An attribute, as the list of words that PARSE-ATTRIBUTES makes of it -> where
its tokens are: (toks from to at). AT is where its `#` is, which is the first of
them unless it is out of a `cfg_attr`. See ATTRIBUTE-TOKENS.")

(define-node-table *attributes-written*
  "The attributes that PARSE-ATTRIBUTES gives, where more was there than they: a
list of them and, each in its place, of tokens with what was documented in
front of a #[cfg] or a #[cfg_attr].")

(defun note-configured (from to &optional tokens)
  "From FROM to TO, *TOKS* is to have TOKENS: see *CONFIGURED*."
  (when *configured* (push (list from to tokens) (car *configured*))))

(defun note-left-out (from)
  "A #[cfg] leaves out the field or the variant from FROM to the cursor."
  (note-configured from (if (at-punct ",") (1+ *pos*) *pos*)))

(defun derive-paths (attr)
  "The paths that ATTR, a `#[derive(...)]` of an item, names, as they were
written. NIL for one that no parser read."
  (and (consp attr) (values (gethash attr *derive-paths*))))

(defun derive-loc (item name)
  "Where a `#[derive]` of ITEM names NAME: (line . column), or NIL."
  (dolist (attr (getf (cdr item) :attrs))
    (when (equal (first attr) "derive")
      (dolist (path (derive-paths attr))
        (when (string= (car (last path)) name)
          (return-from derive-loc (segment-loc path (1- (length path)))))))))

(defun derive-words ()
  "The cursor is at the `derive` of an attribute, with `(` after it: read it,
up to its `)` and past that. => its words, as ATTRIBUTE-WORDS has them, with
the last name of each path that it names: `derive(Debug, std::clone::Clone)`
is (\"derive\" \"Debug\" \"Clone\"). How each path was written is kept, for
DERIVE-PATHS: what none of them can name is for whoever knows the modules
(see CHECK-DERIVE-PATH)."
  (next)
  (next)
  (let ((paths '()) (segs '()) (toks '()) (outside nil) (depth 0))
    (flet ((path-ends ()
             (when segs
               (let ((path (mark-segments (nreverse segs) (nreverse toks))))
                 (when outside (rooted path))
                 (push path paths)))
             (setf segs '() toks '() outside nil)))
      (loop
        (let* ((tok (cur))
               (punct (and (eq (tok-kind tok) :punct) (tok-val tok))))
          (cond ((tok-is tok :eof) (rust-error tok "unterminated attribute"))
                ((and punct (zerop depth) (string= punct ")"))
                 (next)
                 (path-ends)
                 (return))
                ((and punct (zerop depth) (string= punct ",")) (path-ends))
                ((and punct (zerop depth) (string= punct "::")) (unless segs (setf outside t)))
                ((and punct (member punct '("(" "[" "{") :test #'string=)) (incf depth))
                ((and punct (member punct '(")" "]" "}") :test #'string=)) (decf depth))
                ((and (zerop depth) (member (tok-kind tok) '(:ident :kw)))
                 (push (tok-val tok) segs)
                 (push tok toks)))
          (next))))
    (let* ((paths (nreverse paths))
           (words (cons "derive" (mapcar (lambda (path) (car (last path))) paths))))
      (setf (gethash words *derive-paths*) paths)
      words)))

(defun attribute-words (&rest stops)
  "The words of an attribute, up to (and not past) the first of the
punctuation STOPS that stands outside any brackets. A `derive(...)` is read
by DERIVE-WORDS."
  (when (and (at-ident "derive") (tok-is (la) :punct "("))
    (return-from attribute-words (derive-words)))
  (let ((depth 0) (words '()))
    (loop
      (let* ((tok (cur))
             (punct (and (eq (tok-kind tok) :punct) (tok-val tok))))
        (cond ((tok-is tok :eof) (rust-error tok "unterminated attribute"))
              ((and punct (zerop depth) (member punct stops :test #'string=))
               (return (nreverse words)))
              ((and punct (member punct '("(" "[" "{") :test #'string=)) (incf depth))
              ((and punct (member punct '(")" "]" "}") :test #'string=)) (decf depth))
              ((member (tok-kind tok) '(:ident :str :kw)) (push (tok-val tok) words))
              ;; (the 16 of `#[repr(align(16))]`)
              ((eq (tok-kind tok) :int) (push (format nil "~D" (car (tok-val tok))) words)))
        (next)))))

(defun parse-cfg-condition ()
  "What stands inside #[cfg(...)] and cfg!(...): a name, name = \"value\",
not(..), all(.., ..) or any(.., ..). CFG-HOLDS-P answers it. A macro may have
matched it, as a `meta`: `#[cfg(all($($asked),*))]`."
  (when (at-group "meta")
    (return-from parse-cfg-condition (in-group (parse-cfg-condition))))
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
           (flet ((value ()
                    (let ((value (next)))
                      (unless (tok-is value :str)
                        (rust-error value "expected a string after `~A =`, found ~A" name
                                    (describe-tok value)))
                      (list :is name (tok-val value)))))
             ;; (a macro may have been given it: `target_has_atomic = $width`)
             (if (or (at-group "literal") (at-group "expr")) (in-group (value)) (value))))
          ((string= name "true") (list :lit t))
          ((string= name "false") (list :lit nil))
          (t (list :flag name)))))

;;; Lints. One of them matters to what a program is: `overflowing_literals`,
;;; which rustc denies unless it is told otherwise, and which is what refuses
;;; a literal that does not fit its type. Where an attribute allows it, the
;;; program compiles, and the literal is what is left of it in the bits that
;;; its type has (see SETTLE-LITERALS in typeck.lisp).

(defvar *lint-levels* '()
  "What the attributes in force where the parser is reading say of lints: a
list of (lint . level), the nearest first, a level being :ALLOW, :WARN or
:DENY. Whatever an attribute can be written inside binds it again for what it
holds: a file, a module, a block; and so does what one is written before.")

(define-node-table *literal-lints*
  "The literal of a number, read where `overflowing_literals` is not denied
-> :ALLOW or :WARN. (A literal is read where it is to be: one that a macro
writes, where the macro is called.)")

(defparameter *lint-attributes*
  '(("allow" . :allow) ("expect" . :allow) ("warn" . :warn) ("deny" . :deny) ("forbid" . :deny))
  "The attributes that say how a lint is to be taken, and how.")

(defun lint-levels-with (attrs &optional (levels *lint-levels*))
  "LEVELS, and before them what the attributes ATTRS say of lints."
  (dolist (attr attrs levels)
    (let ((level (cdr (assoc (first attr) *lint-attributes* :test #'equal))))
      (when level
        (dolist (lint (rest attr))
          (push (cons lint level) levels))))))

(defun note-literal-lint (node)
  "NODE is the literal of a number, just read: what is to be done about it if
it does not fit its type is noted, where that is not to refuse it. => NODE."
  (let ((said (assoc "overflowing_literals" *lint-levels* :test #'equal)))
    (when (and said (not (eq (cdr said) :deny)))
      (setf (gethash node *literal-lints*) (cdr said)))
    node))

(defun refuse-feature (hash words)
  "WORDS are those of an attribute of the crate's, after the `#` HASH: a
`#![feature(..)]` is refused where it is to be (see *STABLE-ONLY*)."
  (when (and *stable-only* (equal (first words) "feature"))
    (error (token-error hash "`#![feature]` may not be used on the stable release channel"
                        :code "E0554"))))

(defvar *left-out-from-within* nil
  "While the items of a file or of a `mod x { .. }` are read: true once a
`#![cfg(..)]` among them did not hold. Whatever it is that holds those items is
then left out, and nothing more of it is read.")

(defun parse-attributes ()
  "Parse any #[...] attributes; each becomes a list of the words inside,
e.g. #[derive(Debug, Clone)] => (\"derive\" \"Debug\" \"Clone\").

A #[cfg(...)] is answered here and now. One that holds leaves nothing behind;
one that does not leaves (\"cfg-off\"), and whoever asked for the attributes
then leaves out what they stand on (see CFG-OFF-P). #[cfg_attr(condition, ...)]
leaves the attributes it stands for when the condition holds."
  (let ((attrs '()) (written '()))
    (loop while (attribute-start-p)
          do (let* ((from *pos*)
                    (hash (next))
                    (inner (accept-punct "!")))
               (expect-punct "[")
               (when (at-group "meta") (next)) ; what a macro matched as one: read as if written here
               (cond ((and inner (at-ident "recursion_limit") (tok-is (la) :punct "=")
                           (tok-is (la 2) :str))
                      ;; how deep the crate's macros may call, from here on
                      (let ((limit (ignore-errors (parse-integer (tok-val (la 2))))))
                        (when (and limit (>= limit 0))
                          (setf *recursion-limit* limit)))
                      (dotimes (i 3) (next)))
                     ((and (at-ident "cfg") (tok-is (la) :punct "("))
                      (next)
                      (next)
                      (let ((holds (cfg-holds-p (parse-cfg-condition))))
                        (setf written (append (only-docs hash) written))
                        (accept-punct ",")
                        (expect-punct ")")
                        ;; #![cfg(...)] is about what it is written inside
                        (cond (holds)
                              ;; (not where a macro is only being shown it)
                              (inner (unless *skim* (setf *left-out-from-within* t)))
                              (t (push (list "cfg-off") attrs)))))
                     ((and (at-ident "cfg_attr") (tok-is (la) :punct "("))
                      (next)
                      (next)
                      (let ((holds (cfg-holds-p (parse-cfg-condition))) (made '()))
                        (setf written (append (only-docs hash) written))
                        (loop while (and (accept-punct ",") (not (at-punct ")")))
                              do (let ((start *pos*) (words (attribute-words "," ")")))
                                   (when (and holds inner) (refuse-feature hash words))
                                   (when (and holds words)
                                     (setf (gethash words *attribute-places*) (list *toks* start *pos* from))
                                     (push words made)
                                     (push words written)
                                     (push (mark hash words) attrs))))
                        (expect-punct ")")
                        (when *configured*
                          (note-configured from (1+ (position-if (lambda (tok) (tok-is tok :punct "]"))
                                                                 *toks* :start *pos*))
                                           (append (only-docs hash)
                                                   (mapcan #'attribute-tokens (reverse made)))))))
                     ;; (where it stands is kept: see STRAY-TEST)
                     (t (let ((words (mark hash (attribute-words "]"))))
                          ;; #![allow(..)] is about what it is written inside
                          (when inner
                            (refuse-feature hash words)
                            (setf *lint-levels* (lint-levels-with (list words))))
                          (setf (gethash words *attribute-places*)
                                (list *toks* from
                                      (1+ (position-if (lambda (tok) (tok-is tok :punct "]"))
                                                       *toks* :start *pos*))
                                      from))
                          (push words written)
                          (push words attrs))))
               (when (eq (tok-kind (cur)) :group-close) (next))
               (expect-punct "]")))
    (setf attrs (nreverse attrs))
    (when (and attrs (cl:some #'tok-p written))
      (setf (gethash attrs *attributes-written*) (nreverse written)))
    attrs))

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
            ;; name! { ... }; and the name may be at the end of a path:
            ;; crate::name! { ... }, ::std::name! { ... }
            ((progn (when (at :punct "::") (incf i))
                    (and (at :ident)
                         (progn (incf i)
                                (loop while (and (at :punct "::") (tok-is (la (1+ i)) :ident))
                                      do (incf i 2))
                                (at :punct "!"))
                         (progn (incf i) (at :punct "{"))))
             :braces)
            (t :semicolon)))))

(defun skip-configured-out ()
  "Skip the item or statement that a #[cfg] leaves out. It has to be Rust's
grammar and nothing more, and that covers things this parser has never heard
of: so brackets are matched, and nothing else about it is looked at."
  (when (at-group "item")               ; what a macro matched as one, to its end
    (setf *pos* (tree-end *toks* *pos*))
    (return-from skip-configured-out))
  (labels ((to-semicolon ()
             ;; a `}` here closes the block around a last expression with no `;`
             (loop until (or (at-punct "}") (tok-is (cur) :eof))
                   do (when (accept-punct ";") (return))
                      (skip-balanced)))
           (through-braces ()
             ;; true once a `{ ... }` has gone by, false when a `;` comes first
             (loop with item = nil
               do
               (cond ((or (at-punct "}") (tok-is (cur) :eof)) (return nil))
                     ((accept-punct ";") (return nil))
                     ;; (the `for` of an item is none that goes round: `impl Gauge
                     ;; for ! { .. }`, `where F: for<'a> Fn(&'a T) -> ! { .. }`)
                     ((at-kw-of "impl" "fn" "struct" "enum" "trait" "mod" "extern")
                      (setf item t)
                      (next))
                     ((and (not item) (at-kw-of "if" "while" "match" "for"))
                      (next)
                      (return (through-condition)))
                     ((at-punct "{") (skip-balanced) (return t))
                     (t (skip-balanced)))))
           (at-kw-of (&rest words)
             (and (eq (tok-kind (cur)) :kw) (member (tok-val (cur)) words :test #'string=)))
           (through-condition ()
             ;; the same, just past the `if` of `if match x { .. } && y { .. }`:
             ;; braces that are part of an expression there are not those that
             ;; are looked for
             (let ((operand t)          ; true where an expression begins
                   (arms 0))            ; how many `match`es have still to come to theirs
               (loop
                 (cond ((or (at-punct "}") (tok-is (cur) :eof)) (return nil))
                       ((accept-punct ";") (return nil))
                       ((at-punct "{")
                        (skip-balanced)
                        (cond (operand (setf operand nil))
                              ((plusp arms) (decf arms))
                              (t (return t))))
                       ((at-kw-of "match") (next) (incf arms) (setf operand t))
                       (t (setf operand (or (at-kw-of "unsafe" "in")
                                            (and (eq (tok-kind (cur)) :punct)
                                                 (member (tok-val (cur))
                                                         '("=" "!" "&&" "||" "==" "!=" "<" "<=" ">="
                                                           "+" "-" "*" "/" "%" "&")
                                                         :test #'string=))))
                          (skip-balanced)))))))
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

(defvar *library-text* nil
  "True while the library's own declarations are read (src/library/std.rs).
There alone a function may be without a body, and a constant without a value:
what they are is said in Lisp.")

(defun parse-generics ()
  "<'a, T, U: Display + Clone, const N: usize>  =>  ((name bounds default nil) ...),
the type parameters with what each is bound by; and (name nil default type) for
a const parameter, with the type of its values. Lifetimes say nothing here."
  (setf *generic-lifetimes* nil
        *type-outlives* nil
        *maybe-unsized* nil
        *asked-in-generics* '())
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
               (multiple-value-bind (name default type) (parse-const-parameter)
                 (push (list name nil default type) params)))
              (t (let* ((tok (cur))
                        (name (expect-ident)))
                   (multiple-value-bind (bounds lifetimes unsized)
                       (and (accept-punct ":")
                            (not (or (at-punct ",") (at-punct ">") (at-punct "=")))
                            (parse-bounds))
                     (setf *asked-in-generics*
                           (append *asked-in-generics*
                                   (asked-of-items (mark tok (list :t-path (list name) nil)) bounds)))
                     (when unsized (push name *maybe-unsized*))
                     (when lifetimes
                       (setf *type-outlives*
                             (append *type-outlives* (list (cons name (mapcar #'car lifetimes))))))
                     (push (list name bounds (and (accept-punct "=") (parse-type)) nil)
                           params)))))
        (unless (accept-punct ",") (return)))
      (expect-close-angle)
      (nreverse params))))

(defun parse-const-parameter ()
  "`const N: usize`, or `const N: usize = 4`, among the parameters of
something: => (values name default type), the default as an argument is read,
and the type that its values are of."
  (expect-kw "const")
  (let ((name (expect-ident)))
    (expect-punct ":")
    (let ((type (parse-type)))
      (values name
              (and (accept-punct "=")
                   (if (const-argument-ahead-p) (parse-const-argument) (parse-type)))
              type))))

(defun parse-alias-params ()
  "The parameters of `type Pair<'a, T, U = T> = ...`, each as (name default nil),
and (name default type) for a `const N: usize`.
\(An alias is only another way to write a type, so parameters here need none
of what generic functions and structs would.)"
  (let ((params '()))
    (when (accept-punct "<")
      (loop
        (cond ((tok-is (cur) :lifetime) (next))
              ((at-kw "const") (push (multiple-value-list (parse-const-parameter)) params))
              ((at-ident)
               (let ((name (expect-ident)))
                 (push (list name (and (accept-punct "=") (parse-type)) nil) params)))
              (t (return)))
        (unless (accept-punct ",") (return)))
      (expect-close-angle))
    (nreverse params)))

(define-node-table *use-leaves*
  "Of the path of a `use`: how many of its names were written before the
braces that it is in, if it is in any. `use a::b::{c, d::e};` is `a::b::c`
with 2, and `a::b::d::e` with 2. What rustc says of such a path that names
nothing, it says where the part inside the braces begins.")

(defun use-leaf (segs)
  "Which name of SEGS, the path of a `use`, begins what was written of it
inside its braces: 0 for a path that is in none."
  (values (gethash segs *use-leaves* 0)))

(defun parse-use-tree (prefix &optional prefix-toks)
  "The rest of a `use` declaration after the path PREFIX, flattened: a list
of (segments alias glob-p). `use a::{b, c as d, e::*};` is three of them.
PREFIX-TOKS are the tokens that the names of PREFIX were: each list of
segments is marked with where its names are (see MARK-SEGMENTS), and with
how many of them PREFIX is (see *USE-LEAVES*)."
  (let ((segs (copy-list prefix)) (toks (copy-list prefix-toks)))
    (flet ((placed ()
             (let ((path (mark-segments (copy-list segs) toks)))
               (when prefix (setf (gethash path *use-leaves*) (length prefix)))
               path)))
      (loop
        (cond ((accept-punct "*") (return (list (list (placed) nil t))))
              ((accept-punct "{")
               (let ((all '()))
                 (loop until (accept-punct "}")
                       do (setf all (append all (parse-use-tree segs toks)))
                          (unless (accept-punct ",")
                            (expect-punct "}")
                            (return)))
                 (return all)))
              ((member (tok-kind (cur)) '(:ident :kw))
               (setf toks (append toks (list (cur)))
                     segs (append segs (list (tok-val (next)))))
               (cond ((accept-punct "::"))
                     ((accept-kw "as")
                      (return (list (list (placed) (expect-ident) nil))))
                     (t (return (list (list (placed) nil nil))))))
              (t (rust-error (cur) "expected a path in this `use`, found ~A" (describe-tok (cur)))))))))

(defun mark-segments (segs toks)
  "Record where each name of the path SEGS was written: TOKS are the tokens
they were. The cons that holds a name stands for it, so SEGMENT-LOC finds the
place of the Nth name from the list alone."
  (loop for cell on segs
        for tok in toks
        do (mark tok cell))
  segs)

(defun segment-loc (segs n)
  "Where the Nth name of the path SEGS was written: (line . column), or NIL
for a path that no parser made."
  (node-loc (nthcdr n segs)))

(defun parse-visibility ()
  "What stands in front of an item, a field or a method to say who may name
it: NIL for nothing, which is private; :PUB; or (:IN . path) for `pub(crate)`,
`pub(super)`, `pub(self)` and `pub(in some::path)`, where the path is the
module that it is public in, as it was written."
  (when (at-group "vis")                ; what a macro matched as one: it may be nothing
    (return-from parse-visibility (in-group (parse-visibility))))
  (when (accept-kw "pub")
    (cond ((and (at-punct "(")
                (or (tok-is (la) :kw "in")
                    (and (tok-is (la) :ident) (tok-is (la 2) :punct ")")
                         (member (tok-val (la)) '("crate" "self" "super") :test #'string=))))
           (next)
           (accept-kw "in")
           (let ((segs (list (expect-ident))) (toks (list (cur))))
             (loop while (accept-punct "::") do (push (cur) toks) (push (expect-ident) segs))
             (expect-punct ")")
             (cons :in (mark-segments (nreverse segs) (nreverse toks)))))
          (t :pub))))

(defun union-ahead-p ()
  "Does a union come next, `union Name`? (Anywhere else `union` is a name
like any other, as it is for rustc.)"
  (and (at-ident "union") (eq (tok-kind (la)) :ident)))

(defun const-block-ahead-p ()
  "Is the cursor at a `const { .. }`, which is an expression?"
  (and (at-kw "const") (tok-is (la) :punct "{")))

(defun async-fn-ahead-p ()
  "Is the cursor at the `async` of an `async fn`? (That is a word like another,
which Rust did not always have.)"
  (and (at-ident "async")
       (or (tok-is (la) :kw "fn")
           (and (tok-is (la) :kw "unsafe") (tok-is (la 2) :kw "fn")))))

(defun item-word-ahead-p ()
  "Is the cursor at a word that an item begins with, once it is said who may
name the item?"
  (or (some-kw '("fn" "struct" "enum" "impl" "static" "extern" "use" "mod" "trait" "type"))
      (and (at-kw "const") (not (const-block-ahead-p)))
      (async-fn-ahead-p)
      (and (at-kw "unsafe") (member (tok-val (la)) '("fn" "impl" "trait" "extern") :test #'equal)
           (eq (tok-kind (la)) :kw))
      (union-ahead-p)))

(defun item-start-p ()
  "Is the cursor at an item, attributes aside? (ATTRIBUTE-START-P asks about those.)"
  (or (item-word-ahead-p)
      (at-kw "pub")
      (at-group "item" "vis")
      (and (at-ident "macro_rules") (tok-is (la) :punct "!"))
      (and (at-ident "thread_local") (tok-is (la) :punct "!"))
      (library-thread-local-ahead)))

(defun some-kw (kws) (cl:some #'at-kw kws))

(defun test-off-p (attrs)
  "Is what ATTRS are in front of a #[test], where tests are not wanted? They
are when `test` is set in *CFG*, as `clrust test` sets it."
  (and (attr-named attrs "test")
       (not (member "test" *cfg* :test #'equal))))

(defun accept-fn-qualifiers ()
  "Go past the `const`, the `async` and the `unsafe` that a function may have in
front of its `fn`: a `const fn` is a function like any other here, which may
also be called where a constant is worked out. => (values unsafe async): was
there an `unsafe`, and was there an `async`?"
  (when (and (at-kw "const")
             (or (tok-is (la) :kw "fn")
                 (and (tok-is (la) :kw "unsafe") (tok-is (la 2) :kw "fn"))))
    (next))
  (let ((async (and (async-fn-ahead-p) (next) t)))
    (values (and (accept-kw "unsafe") t) async)))

(defun function-next-p ()
  "Is the item that comes next a function: `fn`, after whatever may stand in
front of it?"
  (let ((save *pos*))
    (parse-visibility)
    (loop while (or (some-kw '("unsafe" "const")) (at-ident "async")) do (next))
    (prog1 (at-kw "fn")
      (setf *pos* save))))

(defun stray-test (attrs)
  "Say that the #[test] among ATTRS, if there is one, is on something that is
not a function of its own. That is wrong in any build."
  (let ((test (attr-named attrs "test")))
    (when test
      (coded-error (node-loc test) nil "the `test` attribute may only be used on a free function"))))

(defun stray-derive (item attrs)
  "Say that a `#[derive]` among ATTRS, if there is one, stands in front of
ITEM, which is no struct and no enum: there is nothing there for it to write
an impl of. => ITEM."
  (when (and (consp item) (not (member (car item) '(:struct :enum))))
    (dolist (attr attrs)
      (when (equal (first attr) "derive")
        (coded-error (node-loc attr) "E0774"
                     "`derive` may only be applied to `struct`s, `enum`s and `union`s"))))
  item)

(defun test-shape-error (item attrs)
  "What is wrong with the looks of ITEM, a function that is a test with ATTRS
in front of it: the message, or NIL. (What it returns is for whoever knows
the types: see CHECK-TEST-RESULT.)"
  (let* ((plist (cdr item))
         (ret (getf plist :ret)))
    (cond ((or (getf plist :params) (getf plist :self))
           "functions used as tests can not have any arguments")
          ((and (attr-named attrs "should_panic") ret (not (equal ret '(:t-tuple nil))))
           "functions using `#[should_panic]` must return `()`")
          ((getf plist :generics)
           "functions used as tests can not have any non-lifetime generic parameters"))))

(defun parse-item (&optional (attrs (parse-attributes)) inner)
  "One item, with the attributes in front of it, or what the procedural macros
among those make of it: see PARSE-ITEM-PLAINLY."
  (if (and attrs (not *skim*) (not (cfg-off-p attrs)) (proc-macros-in-sight-p))
      (parse-item-with-macros attrs inner)
      (parse-item-plainly attrs inner)))

(defun parse-item-plainly (attrs inner)
  "One item, with the attributes in front of it. NIL for an item that a
#[cfg] leaves out, and for a #[test] in a build that is not for testing.

A #[test] makes a test of a function that stands in a module, takes nothing
and is of no type but its own. In front of anything else it is a mistake,
and so is a test of another shape: they are said, and the item is compiled
as what it is. INNER is true of an item in a block, where a test is out of
anyone's reach: that is warned of, and it is no test."
  (let ((*lint-levels* (lint-levels-with attrs)))
    (cond ((cfg-off-p attrs) (skip-configured-out) nil)
          ((not (attr-named attrs "test")) (parse-item-1 attrs))
          (t (let ((function (function-next-p))
                   (test (attr-named attrs "test")))
               (unless function (stray-test attrs))
               (cond ((test-off-p attrs) (skip-configured-out) nil)
                     ((not function) (parse-item-1 (remove test attrs)))
                     (inner
                      (rust-warn test "cannot test inner items")
                      (parse-item-1 (remove test attrs)))
                     (t (let* ((item (parse-item-1 attrs))
                               (wrong (test-shape-error item attrs)))
                          (when wrong
                            (coded-error (node-loc item) nil "~A" wrong)
                            (setf (getf (cdr item) :attrs) (remove test attrs)))
                          item))))))))

(defun generics-in-matched-path ()
  "The `<` of the first types that the path a macro matched is written with,
if it has any: the path is next (see MATCHED-PATH-P)."
  (loop for i from (1+ *pos*) below (1- (tree-end *toks* *pos*))
        for tok = (svref *toks* i)
        when (open-angle-p tok) return tok))

;;; A name where an item was to begin. No item begins with a name of the
;;; program's own: but rustc looks at what comes after it before it says so,
;;; and what it says is what is said here, wherever items are read: in a
;;; file or a module, in an `impl` or a trait, and where a macro matches an
;;; item or writes some.

(defun stray-path-ahead-p ()
  "Does a name come next, or the `::` that a path may begin with? Where an
item is to begin, that is none: see NO-ITEM-BEGINS."
  (or (at-punct "::")
      (and (at-ident) (path-word-p (cur)))))

(defun skip-empty-vis ()
  "Go past a `vis` that a macro matched nothing as, if one comes next: =>
true if one did. It says nothing: where an item may begin, it is as if it
were not there, but for what AFTER-EMPTY-VIS-P is asked about."
  (loop with skipped = nil
        while (and (at-group "vis") (eq (tok-kind (la)) :group-close))
        do (next) (next) (setf skipped t)
        finally (return skipped)))

(defun after-empty-vis-p ()
  "Is the cursor just past a `vis` that a macro matched nothing as? What a
macro matched as an item is none there: rustc has read who may name an item,
which is nobody in particular, and wants the item written out after that."
  (and (>= *pos* 2)
       (eq (tok-kind (svref *toks* (1- *pos*))) :group-close)
       (tok-is (svref *toks* (- *pos* 2)) :group-open "vis")))

(defun item-begins-p ()
  "Does something come next that is read as an item, or is said to be wrong
as one? Where a macro wrote items, what is not so much as that is left
unread: and rustc says that it is ignored."
  (and (or (attribute-start-p) (item-start-p) (stray-path-ahead-p) (at-group "path"))
       (not (and (at-group "item") (after-empty-vis-p)))))

(defun nameless-item-ahead-p (&optional (k 0))
  "Is the token that is K ahead a name with `<`, `(` or `{` after it? That
is how an item looks whose first word was left out."
  (let ((after (la (1+ k))))
    (and (eq (tok-kind (la k)) :ident)
         (or (tok-is after :punct "<") (tok-is after :punct "(") (tok-is after :punct "{")))))

(defun nameless-const-fn-ahead-p ()
  "Does `const name(` come next: a function that may be called where a
constant is worked out, with its `fn` left out?"
  (and (at-kw "const") (nameless-item-ahead-p 1) (tok-is (la 2) :punct "(")))

(defun self-parameter-ahead-p-from (k)
  "Is `self` what is written K tokens on from the cursor, as the first
parameter of a method is written: `self`, `mut self`, `&self` or `&mut self`,
with a lifetime after the `&` or without?"
  (when (tok-is (la k) :punct "&")
    (incf k)
    (when (tok-is (la k) :lifetime) (incf k)))
  (when (tok-is (la k) :kw "mut") (incf k))
  (tok-is (la k) :ident "self"))

(defun self-parameter-ahead-p ()
  "The cursor is at a `(`. Is `self` the first thing in it?"
  (self-parameter-ahead-p-from 1))

(defun nameless-item (&optional pub)
  "The cursor is at a name where an item was to begin, with `<`, `(` or `{`
after it (see NAMELESS-ITEM-AHEAD-P). rustc takes that for an item whose
first word was left out, and goes by what follows the name to say which
word: signal that, as rustc does. It is said of the name: or of PUB if that
is given, the token of a `pub` that stands right before the name."
  (let* ((name (next))
         (at (or pub name)))
    (flet ((past-tree ()
             ;; (a bracket that nothing closes is what rustc says first of all)
             (setf *pos* (or (tree-end *toks* *pos*)
                             (rust-error (la (length *toks*))
                                         "this file contains an unclosed delimiter")))))
      (when (reserved-word-p name)      ; (`self`, `crate` and the like name no item)
        (identifier-expected name))
      (when (at-punct "<")
        ;; the types that the item has, up to a `>` that is in no brackets:
        ;; and `>>` or `->` close nothing here
        (loop do (past-tree)
              until (or (at-eof) (at-punct ">") (close-bracket-p (cur))))
        (accept-punct ">"))
      (rust-error
       at "missing ~A"
       (cond ((at-punct "{")
              (cond ((tok-is (la) :punct "}")
                     "`enum` or `struct` for enum or struct definition")
                    ;; (a field has a colon after its name: with one word
                    ;; before the name, or with none)
                    ((or (tok-is (la 2) :punct ":") (tok-is (la 3) :punct ":"))
                     "`struct` for struct definition")
                    (t "`enum` for enum definition")))
             ((at-punct "(")
              (let ((method (self-parameter-ahead-p)))
                (past-tree)
                (cond ((or (at-punct "->") (at-punct "{"))
                       (if method
                           "`fn` for method definition"
                           "`fn` for function definition"))
                      ((and pub (at-punct ";")) "`struct` for struct definition")
                      (t "`fn` or `struct` for function or struct definition"))))
             (t "`fn` or `struct` for function or struct definition"))))))

(defun macro-path-item (start reach)
  "The cursor is at a path where an item was to begin: at a name, or at the
`::` before one. Only the call of a macro begins so, `path::name!(...)`. Go
along the path, and signal what rustc says where it is not that: a name is
to follow each `::`, then `!`, then brackets. A call that is all there is
one that cannot be made here (see PATHED-MACRO): that is kept to be said with
the rest, after what there is to say of the tokens from START to REACH in
front of it (see UNQUALIFIED); the call is gone past, and => NIL."
  (accept-punct "::")
  (let ((segs '()) name-tok)
    (loop (unless (path-word-p (cur)) (identifier-expected (cur)))
          (setf name-tok (next))
          (push (tok-val name-tok) segs)
          (unless (accept-punct "::") (return)))
    (unless (at-punct "!") (wanted-next "one of `!` or `::`"))
    (next)
    (unless (plain-bracket-p (cur)) (no-macro-brackets))
    (let ((braces (at-punct "{")))
      (skip-balanced)
      (unless braces (accept-punct ";")))
    (unqualified start reach)
    (pathed-macro name-tok (nreverse segs))
    nil))

(defun first-written (start reach)
  "The first of the tokens from START to REACH that was written as one: not
a mark of where what a macro matched begins or ends. NIL if there is none."
  (find-if-not (lambda (tok) (member (tok-kind tok) '(:group-open :group-close)))
               *toks* :start start :end reach))

(defun visibility-without-item (start reach)
  "Signal that the tokens from START to REACH say who may name an item, and
that no item follows them: of the first of them, where it was written."
  (rust-error (first-written start reach)
              "visibility `~A` is not followed by an item"
              (tokens-string *toks* start reach)))

(defun said-reading (tok fmt &rest args)
  "Keep an error at the token TOK that rustc's parser says and reads on
after. It is said with the rest that is wrong with the program: and with
what the reading stops at, if it does stop later, as what is wrong with a
macro is (see KEEP-EXPANSION-ERROR). (What is kept while a fragment is only
being measured is forgotten, and the fragment is read again where the macro
writes it: see SKIM.)"
  (keep-expansion-error (token-error (tok-place tok) (apply #'format nil fmt args))))

(defun unqualified (start reach &optional definition)
  "The tokens from START to REACH say who may name what follows them, and
that is the call of a macro, or the definition of one if DEFINITION is true.
Neither takes any of it: keep what rustc says of that, and go on as rustc
does, as if nothing stood there. (A call is told that it takes no `pub`,
whatever was written, and a definition what was written.)"
  (let ((vis (first-written start reach)))
    (when vis
      (if definition
          (said-reading vis "can't qualify macro_rules invocation with `~A`"
                        (tokens-string *toks* start reach))
          (said-reading vis "can't qualify macro invocation with `pub`")))))

(defun visibility-not-permitted (start reach)
  "The tokens from START to REACH say who may name what a trait holds, or
what the impl of one holds: which is as public as the trait. Keep what rustc
says of that, and go on. (rustc finds it once the whole program is read: so
it is not said if the reading stops, as what SAID-READING keeps is.)"
  (let ((vis (first-written start reach)))
    (when vis
      (keep-move-errors
       (list (token-error (tok-place vis) "visibility qualifiers are not permitted here"
                          :code "E0449"))))))

(defun visibility-before-no-item ()
  "Where statements are: does what says who may name an item come next, and
no item after it? => true then, with what rustc says of it kept, and the
cursor past it: at what rustc reads on from there, which is an expression.
Else NIL, with the cursor where it was. An item is what begins with an
item's word; or, after a bare `pub`, a name that is taken for an item whose
first word was left out (see NO-ITEM-BEGINS, which says so). The call of a
macro is none here, where it is a statement or an expression: and of the
definition of one, which takes no visibility, rustc has other words (see
UNQUALIFIED, and NO-MACRO-RULES-BANG for one that lacks its `!`). (A `vis`
that matched nothing is not asked about: see SKIP-EMPTY-VIS.)"
  (when (or (at-kw "pub") (at-group "vis"))
    (let* ((start *pos*)
           (pub (parse-visibility))
           (reach *pos*))
      (cond ((macro-definition-ahead-p)
             (unqualified start reach t)
             t)
            ((no-macro-rules-bang))
            ((or (item-word-ahead-p)
                 (and (eq pub :pub) (nameless-item-ahead-p)))
             (setf *pos* start)
             nil)
            (t (said-reading (first-written start reach)
                             "visibility `~A` is not followed by an item"
                             (tokens-string *toks* start reach))
               t)))))

(defun word-pub-before ()
  "The token before the cursor, if it is the word `pub`: written there, and
not what a macro matched as a `vis`."
  (and (plusp *pos*)
       (let ((before (svref *toks* (1- *pos*))))
         (and (tok-is before :kw "pub") before))))

(defun no-item-begins (start reach pub)
  "The cursor is at a name where an item was to begin, or at the `::` before
one (see STRAY-PATH-AHEAD-P), with nothing before it but what says who may
name the item: the tokens from START to REACH, which were read as PUB. Signal
what rustc says of that. With `<`, `(` or `{` after the name, it is an item
whose first word was left out. `macro_rules` and a word are a definition
that lacks its `!`. Otherwise a bare `pub` and one name are no item at all:
and anything else can only begin the path of a macro that is called. => NIL,
for such a call that was refused."
  (cond ((nameless-item-ahead-p) (nameless-item (word-pub-before)))
        ((no-macro-rules-bang))
        ((and (eq pub :pub) (at-ident) (not (tok-is (la) :punct "::")))
         (visibility-without-item start reach))
        (t (macro-path-item start reach))))

(defun matched-path-item ()
  "The cursor is at a path that a macro matched, where an item was to begin.
As a name that is written there (see NO-ITEM-BEGINS), it can only begin the
call of a macro: and it is the whole path, so that only `!` can come next.
Signal what rustc says where something else does, after what it says of the
types that the path is written with, and goes on from: the name of a macro
has none. (A call by a path of one name was made before this is asked: see
MACRO-CALL-AHEAD. One by any other path cannot be made here.)"
  (let ((tok (cur))
        (generics (generics-in-matched-path)))
    (when generics
      (said-reading generics "unexpected generic arguments in path"))
    (setf *pos* (tree-end *toks* *pos*))
    (cond ((at-punct "!"))
          ;; (where the path is the last of what a macro is given as an item,
          ;; that is said just after it: for each call of the macro that
          ;; wrote it there)
          ((tok-is (cur) :eof :arguments)
           (rust-error (after-token (la -1)) "expected `!`, found end of macro arguments"))
          (t (wanted-next "`!`")))
    (rust-error tok "a macro is called by its name here, and not by a longer path")))

(defun parse-item-1 (attrs)
  (skip-empty-vis)
  (when (at-group "item")               ; what a macro matched as one
    (return-from parse-item-1
      (in-group (parse-item (append attrs (parse-attributes))))))
  (let* ((tok (cur))
         (start *pos*)
         (pub (parse-visibility))
         (reach *pos*))
    (stray-derive
     (mark tok
         (multiple-value-bind (unsafe async) (accept-fn-qualifiers)
           (cond
             ;; (in the library's own text a function is declared, and what
             ;; a call of it becomes is said elsewhere: docs/adr/0025)
             ((at-kw "fn")
              (let ((function (parse-fn attrs pub :signature-only (and *library-text* :maybe)
                                                  :unsafe unsafe :async async)))
                (when (and attrs (not *skim*)) (note-proc-macro attrs function))
                function))
             ((at-kw "struct") (parse-struct attrs pub))
             ((at-kw "enum") (parse-enum attrs pub))
             ((at-kw "impl") (prog1 (parse-impl attrs unsafe) (visibility-not-permitted start reach)))
             ((nameless-const-fn-ahead-p) (next) (nameless-item))
             ((at-kw "const")
              (next)
              (parse-const-tail :const attrs pub nil :value-optional *library-text*))
             ((at-kw "static")
              (next)
              (parse-const-tail :static attrs pub (and (accept-kw "mut") t)))
             ((at-kw "extern") (parse-extern pub attrs))
             ((at-kw "use")
              (next)
              (let* ((outside (accept-punct "::")) ; use ::std::fmt;
                     (imports (parse-use-tree '())))
                (when outside
                  (dolist (import imports) (rooted (first import))))
                (expect-punct ";")
                (unless *skim* (bring-macros-in imports pub))
                (list :use :imports imports :pub pub)))
             ((at-kw "type")
              (next)
              (let* ((name (expect-ident))
                     (params (parse-alias-params)))
                (expect-punct "=")
                (let ((ty (parse-type)))
                  (expect-punct ";")
                  (list :type-alias :name name :params params :type ty :pub pub :attrs attrs))))
             ((at-kw "mod") (parse-module attrs pub tok))
             ((at-kw "trait") (parse-trait attrs pub unsafe))
             ((union-ahead-p)
              (rust-error (cur) "unions are not supported: a value here is of the type that it was made with"))
             ((and (at-ident "macro_rules") (tok-is (la) :punct "!"))
              (unqualified start reach t)
              (parse-macro-rules attrs)
              nil)
             ((and (at-ident "thread_local") (not (find-macro "thread_local")))
              (parse-thread-locals))
             ((library-thread-local-ahead) ; the library's own, whatever the program has
              (dotimes (i (library-thread-local-ahead)) (next))
              (parse-thread-locals))
             ((macro-call-ahead t)
              (unqualified start reach)
              (parse-macro-elsewhere :items))
             ((and (= *pos* reach) (at-group "path")) (matched-path-item))
             ((and (= *pos* reach) (stray-path-ahead-p))
              (no-item-begins start reach pub))
             ((> reach start) (visibility-without-item start reach))
             (*skim* (rust-error tok "expected an item keyword")) ; (as rustc has it, of what a macro is given)
             (t (rust-error tok "expected an item (fn, struct, enum, impl, ...), found ~A"
                            (describe-tok tok))))))
     attrs)))

(defvar *self-written* nil
  "While what an `impl` holds is read: the type that the impl is of, as it is
written. A `self` may be written with that for its type, as with `Self` (see
TYPED-SELF).")

(defun typed-self ()
  "The cursor is at the type that the `self` of a method is written with,
past `self:`. Read it. => (values kind lifetime pointer): what the method is
called on, as PARSE-PARAMS has it, and the lifetime of `self: &'a Self` if one
is written. `Self` is `self`, `&Self` is `&self` and `&mut Self` is `&mut
self`, and `Self` may be written out as the impl has it. Of any other, as
`Box<Self>` and `&Rc<Self>` are, POINTER is the type without its `&`: whether
it leads to a `Self` is asked when it is known (WRITTEN-RECEIVER)."
  (let ((ty (parse-type)))
    (flet ((self-p (ty)
             (or (equal ty '(:t-path ("Self") nil))
                 (and *self-written* (equal ty *self-written*)))))
      (cond ((self-p ty) (values :value nil))
            ((and (eq (car ty) :t-ref) (self-p (third ty)))
             (values (if (second ty) :mut :ref)
                     (car (first (lifetimes-of ty)))))
            ((eq (car ty) :t-ref)
             (values (if (second ty) :mut :ref) (car (first (lifetimes-of ty))) (third ty)))
            (t (values :value nil ty))))))

(defun stray-self-parameter ()
  "The cursor is at the first parameter of a function that is in no `impl`
and no trait. If that is a `self`, in any of the ways one is written, there
is nothing for it to be: rustc says so and reads on, and so is it done here.
=> true if there was one, and the cursor is past it."
  (when (self-parameter-ahead-p-from 0)
    (said-reading (cur) "`self` parameter is only allowed in associated functions")
    (when (accept-punct "&")
      (when (tok-is (cur) :lifetime) (next)))
    (accept-kw "mut")
    (next)                              ; `self`
    ;; (its type, if it has one, is whatever is written: nothing is asked of it)
    (when (accept-punct ":") (parse-type))
    t))

(defun parse-params (&optional (associated t))
  "Parse a parenthesised parameter list. Returns (values params self-kind
stray): STRAY is true if the function is not ASSOCIATED, which is to say in
an `impl` or a trait, and was written with a `self` all the same. That has
been said, and the `self` is not among the parameters."
  (expect-punct "(")
  (setf *self-lifetime* nil
        *self-hygiene* nil
        *self-pointer* nil)
  (let ((self-kind nil) (params '()) (*said-there* t)
        (stray (and (not associated) (stray-self-parameter))))
    (when stray
      (unless (at-punct ")") (expect-punct ",")))
    ;; self forms: self, mut self, &self, &mut self, &'a self; and the first
    ;; two with a type, self: &Self, mut self: Self
    (let ((save *pos*))
      (when (attribute-start-p) (parse-attributes))
      (flet ((self () (setf *self-hygiene* (tok-ctx (next)))))
        (cond (stray)
              ((or (at-ident "self")
                   (and (at-kw "mut") (tok-is (la) :ident "self")))
               (accept-kw "mut")
               (self)
               (setf self-kind :value)
               (when (accept-punct ":")
                 (multiple-value-setq (self-kind *self-lifetime* *self-pointer*)
                   (typed-self))))
              ((at-punct "&")
               (next)
               (when (tok-is (cur) :lifetime) (setf *self-lifetime* (tok-val (next))))
               (let ((mut (accept-kw "mut")))
                 (cond ((at-ident "self")
                        (self)
                        (setf self-kind (if mut :mut :ref))
                        ;; (the `&` has said the type)
                        (when (accept-punct ":")
                          (rust-error (cur) "type not allowed for shorthand `self` parameter")))
                       (t (setf *self-lifetime* nil)))))))
      (if self-kind
          (unless (at-punct ")") (expect-punct ","))
          (setf *pos* save)))
    (loop until (accept-punct ")")
          do (let ((off (left-out-p)) (pat (parse-pattern-1)))
               (expect-punct ":")
               (let ((type (parse-type)))
                 (unless off (push (list pat type) params))))
             (unless (at-punct ")") (expect-punct ",")))
    (values (nreverse params) self-kind stray)))

(defun parse-where ()
  "where T: Display, Option<T>: Debug, 'a: 'b  =>  ((type bounds) ...): each
type with what it is bound by. First what the type parameters before it were
bound by that belongs here."
  (setf *where-lifetimes* nil)
  (append (shiftf *asked-in-generics* '()) (and (accept-kw "where") (parse-where-clauses))))

(defun parse-where-clauses ()
  "What comes after a `where`, for PARSE-WHERE."
  (let ((clauses '()))
    (loop until (or (at-punct "{") (at-punct ";") (at-punct "=") (tok-is (cur) :eof))
          do (cond ((tok-is (cur) :lifetime)
                    (let ((entry (list (tok-val (next)))))
                      (expect-punct ":")
                      (loop while (tok-is (cur) :lifetime)
                            do (setf entry (append entry (list (tok-val (next)))))
                               (unless (accept-punct "+") (return)))
                      (setf *where-lifetimes* (append *where-lifetimes* (list entry)))))
                   (t (let ((ty (progn (skip-for-lifetimes) ; for<'a> &'a C: IntoIterator
                                       (parse-type))))
                        (expect-punct ":")
                        (multiple-value-bind (bounds lifetimes unsized)
                            (and (not (or (at-punct ",") (at-punct "{") (at-punct ";")))
                                 (parse-bounds))
                          (when (and unsized (eq (car ty) :t-path) (null (cdr (second ty))))
                            (push (first (second ty)) *maybe-unsized*))
                          ;; `F: 'a`, of a type parameter
                          (when (and lifetimes (eq (car ty) :t-path)
                                     (null (cdr (second ty))) (null (third ty)))
                            (setf *type-outlives*
                                  (append *type-outlives*
                                          (list (cons (first (second ty)) (mapcar #'car lifetimes))))))
                          (let ((more (asked-of-items ty bounds)))
                            (push (list ty bounds) clauses)
                            (setf clauses (revappend more clauses)))))))
             (unless (accept-punct ",") (return)))
    (nreverse clauses)))

(defun unnamed-parameters (params &optional (open-p (constantly nil)))
  "PARAMS, the parameters of a fn as they are read, ((pattern type) ...), each
that is an `impl Trait<..>`, or a reference to one, or has one in it being a
type parameter with no name in Rust: => (values params generics), the first
with one named where the `impl` stood, and what the fn declares more: its name
is what is written, as rustc has it.

A parameter that is an `impl Trait` of a trait that is given no types is left
as it is, for an object to be handed over for it, unless OPEN-P says of its
bounds that they leave a type open (see NAME-OPEN-PARAMETERS, which asks when
the traits are known). And so are those that stand for something of another kind: what is
gone through, and an `impl Into<T>`, for which the function is handed a T. An
`impl Fn(..)` is left wherever it stands, being the type of a function."
  (let ((generics '()))
    (labels ((name-of (syn)
               (let* ((written (type-syntax-string syn))
                      (again (count written generics :key #'first
                                                     :test (lambda (w name) (eql 0 (search w name))))))
                 ;; (two of them are two types)
                 (if (plusp again) (format nil "~A#~D" written (1+ again)) written)))
             (type-parameter-p (bounds inside)
               (and (every (lambda (bound) (eq (car bound) :t-path)) bounds)
                    (or inside (cl:some #'third bounds) (funcall open-p bounds))
                    (or inside (notany (lambda (bound)
                              (member (car (last (second bound)))
                                      '("Into" "Iterator" "IntoIterator" "DoubleEndedIterator"
                                        "ExactSizeIterator")
                                      :test #'string=))
                            bounds))))
             (each (syns)
               (let ((new (mapcar (lambda (syn) (named syn t)) syns)))
                 (if (every #'eq new syns) syns new)))
             (with (syn &rest parts)    ; SYN, if its parts are what they were
               (if (every #'eq parts (cdr syn))
                   syn
                   (carry-node-notes syn (cons (car syn)
                                               (append parts (nthcdr (1+ (length parts)) syn))))))
             (named (syn &optional inside)
               (case (car syn)
                 ((:t-ref :t-ptr) (with syn (second syn) (named (third syn) inside)))
                 (:t-dyn (let ((name (and (third syn) (type-parameter-p (second syn) inside)
                                          (name-of syn)))
                               (bounds (each (second syn))))
                           (cond (name
                                  (setf generics (append generics (list (list name bounds nil nil))))
                                  (carry-node-notes syn (list :t-path (list name) nil)))
                                 (t (with syn bounds)))))
                 (:t-path (with syn (second syn) (each (third syn))))
                 (:t-binding (with syn (second syn) (named (third syn) t)))
                 (:t-tuple (with syn (each (second syn))))
                 ((:t-array :t-slice) (with syn (named (second syn) t)))
                 (t syn))))
      (values (mapcar (lambda (param) (list* (first param) (named (second param)) (cddr param)))
                      params)
              generics))))

;;; ------------------------------------------------------------------
;;; `async fn`
;;;
;;; `async fn name(a: A, (b, c): B) -> T { body }` is, to Rust, a function that
;;; takes what it is given and returns an `async move` block, which has a
;;; variable for each parameter before it has the body. So what is dropped at
;;; its end is dropped as at the end of any other function; and what is made and
;;; never polled drops what it was given.

(defparameter *into-future* '("std" "future" "IntoFuture" "into_future")
  "The function that an `.await` begins with.")

(defvar *in-async* nil
  "Is what is being read in the body of an `async` block or an `async fn`, and
in no closure or function within that? Only there can there be an `.await`.")

(defun bare-parameter (param number)
  "PARAM, a parameter of an `async fn`, its NUMBERth, as one of the function
that returns the block. => (values parameter statements): and the `let`s that
the block begins with, for it."
  (destructuring-bind (pat . more) param
    (let* ((plain (and (eq (car pat) :p-bind) (null (fourth pat)) (null (fifth pat))))
           (name (if plain (second pat) (format nil "argument-~D" number))))
      (flet ((like (node) (carry-node-notes pat node)))
        (let ((variable (like (list :p-bind name nil nil nil))))
          (flet ((given (pat) (like (list :let pat nil (like (list :path (list name) nil)) nil))))
            (values (cons variable more)
                    (if plain
                        (list (given pat))
                        (list (given (like (list :p-bind name nil nil nil))) (given pat))))))))))

(defun async-body (tok params body)
  "=> (values params body): PARAMS and BODY, those of an `async fn`, as the
function's that returns the block."
  (let ((bare '()) (lets '()))
    (loop for param in params
          for number from 0
          do (multiple-value-bind (variable statements) (bare-parameter param number)
               (push variable bare)
               (setf lets (append lets statements))))
    (values (nreverse bare)
            (flet ((at (node) (mark tok node)))
              (at (list :block '()
                        (at (list :async
                                  (at (list :closure '() nil (at (list :block lets body)) t))
                                  t))))))))

(defun async-type (tok ret async)
  "What an `async fn` returns that is written with the type RET, or with none.
Each impl of a trait has a future of its own, so that a method of a trait's
returns `impl Future<Output = RET>`."
  (let ((output (or ret (mark tok (list :t-tuple nil)))))
    (mark tok
          (if (eq async :in-trait)
              (list :t-dyn
                    (list (mark tok (list :t-path (list "std" "future" "Future")
                                          (list (mark tok (list :t-binding "Output" output))))))
                    t)
              (list :t-async output)))))

(defun parse-fn (attrs pub &key signature-only associated unsafe async)
  "SIGNATURE-ONLY is true for a declaration that ends in `;`, and :MAYBE inside
a trait, where the body is optional. ASSOCIATED is true of a function that an
`impl` or a trait holds, which may have a `self`. UNSAFE is true where there
was an `unsafe` before the `fn`; and ASYNC where there was an `async`, when it
is :IN-TRAIT for a method of a trait's."
  (expect-kw "fn")
  (let* ((*lint-levels* (lint-levels-with attrs)) ; (one of an impl has not come through PARSE-ITEM)
         (name-tok (cur))
         (name (expect-ident))
         (generics (parse-generics))
         (lifetimes *generic-lifetimes*))
    (multiple-value-bind (params self-kind stray-self) (parse-params associated)
      (let* ((self-lifetime *self-lifetime*)
             (self-hygiene *self-hygiene*)
             (self-pointer *self-pointer*)
             (ret (and (accept-punct "->") (parse-type)))
             (where (parse-where))
             (lifetimes (append lifetimes *where-lifetimes*))
             (outlives *type-outlives*)
             (unnamed (multiple-value-bind (named more) (unnamed-parameters params)
                        (setf params named)
                        more))
             (*in-async* (and async t))
             (body (cond ((and (eq signature-only :maybe) (not (at-punct ";"))) (parse-block))
                         (signature-only (expect-punct ";") nil)
                         (t (parse-block)))))
        ;; (a function with a `self` that it cannot have: what was wrong with
        ;; it has been said, and nothing more is said of what it does with
        ;; that `self`)
        (when (and stray-self body)
          (setf body (mark name-tok (list :block nil (poisoned name-tok)))))
        (when async
          (setf ret (async-type name-tok ret async))
          (when body
            (multiple-value-setq (params body) (async-body name-tok params body))))
        (list* :fn :name name :params params :ret ret :body body
                   :self self-kind :pub pub :attrs attrs
                   ;; (where the name is: a test is said to be there)
                   :at (cons (tok-line name-tok) (tok-col name-tok))
                   :generics (append generics unnamed) :where where
                   ;; (what the borrow checker asks of: see *LIFETIMES*)
                   :lifetimes lifetimes :self-lifetime self-lifetime
                   :outlives outlives
                   ;; (a `self` that a macro wrote is the macro's: see *HYGIENE*)
                   (append (and self-hygiene (list :self-hygiene self-hygiene))
                           (and self-pointer (list :self-pointer self-pointer))
                           (and async (list :async t))
                           (and unsafe (list :unsafe t))))))))

(defun parse-field-list ()
  "After `{`: name: Type, ...  => ((name type pub) ...), less any field that
a #[cfg] leaves out. Each is where it begins, after its attributes: that is
where rustc says what a `#[derive]` cannot do with it."
  (let ((*said-there* t))
    (remove nil
            (comma-list ("}")
              (let* ((from *pos*)
                     (attrs (parse-attributes))
                     (start (cur))
                     (pub (parse-visibility))
                     (name (expect-ident)))
                (expect-punct ":")
                (let ((ty (parse-type)))
                  (when (cfg-off-p attrs) (note-left-out from))
                  (and (not (cfg-off-p attrs)) (mark start (list name ty pub)))))))))

(defun parse-tuple-fields ()
  "After `(`: Type, ... => ((\"0\" type pub) ...), numbered as they are left
once a #[cfg] has had its say. Each is where it begins, as a field with a
name is."
  (let ((i -1))
    (remove nil
            (comma-list (")")
              (let* ((from *pos*)
                     (attrs (parse-attributes))
                     (start (cur))
                     (pub (parse-visibility))
                     (ty (parse-type)))
                (when (cfg-off-p attrs) (note-left-out from))
                (and (not (cfg-off-p attrs))
                     (mark start (list (princ-to-string (incf i)) ty pub))))))))

(defun named-item (name-tok item)
  "ITEM, a struct, an enum or an associated type that is named by the token
NAME-TOK: the cons that holds the name stands for where it is written (see
NAME-LOC), which is where rustc says what is wrong with the type as a whole."
  (mark name-tok (cdr (member :name (cdr item))))
  item)

(defun parse-struct (attrs pub)
  "A struct. How many lifetimes it is declared with is in the item, after
:LIFETIMES: that is asked of the declaration that a name means, wherever one
is left out (see lifetimes.lisp)."
  (expect-kw "struct")
  (let* ((name-tok (cur))
         (name (expect-ident))
         (generics (parse-generics))
         (lifetimes (length *generic-lifetimes*))
         (where (parse-where)))
    (flet ((struct (style fields)
             (named-item
              name-tok
              (list :struct :name name :style style :fields fields :pub pub :attrs attrs
                            :generics generics :where where :lifetimes lifetimes))))
      (cond ((accept-punct ";") (struct :unit nil))
            ((accept-punct "(")
             (let ((fields (parse-tuple-fields)))
               (setf where (append where (parse-where))) ; struct Pair<T>(T, T) where T: Copy;
               (expect-punct ";")
               (struct :tuple fields)))
            (t (expect-punct "{")
               (struct :named (parse-field-list)))))))

(defun parse-enum (attrs pub)
  "An enum. The item says how many lifetimes it has, as a struct does."
  (expect-kw "enum")
  (let* ((name-tok (cur))
         (name (expect-ident))
         (generics (parse-generics))
         (lifetimes (length *generic-lifetimes*))
         (where (parse-where)))
    (expect-punct "{")
    (let ((variants
            (remove nil
                    ;; (rustc reads on to the `}` when a variant is wrong,
                    ;; before it says so: which comes to the same)
                    (let ((*said-there* t)) (comma-list ("}")
                      (let* ((from *pos*)
                             (vattrs (parse-attributes))
                             (vtok (cur))
                             (vname (expect-ident))
                             (variant
                               (append
                                (cond ((accept-punct "(")
                                       (list :name vname :style :tuple :fields (parse-tuple-fields)))
                                      ((accept-punct "{")
                                       (list :name vname :style :named :fields (parse-field-list)))
                                      (t (list :name vname :style :unit :fields nil)))
                                ;; (the number of one with fields is after them)
                                (and (accept-punct "=") (list :disc (parse-expr)))
                                ;; #[default] marks the variant that #[derive(Default)] makes
                                (list :attrs vattrs))))
                        (when (cfg-off-p vattrs) (note-left-out from))
                        ;; (a variant is where its name is)
                        (and (not (cfg-off-p vattrs)) (mark vtok variant))))))))
      (named-item
       name-tok
       (list :enum :name name :variants variants :pub pub :attrs attrs
                   :generics generics :where where :lifetimes lifetimes)))))

(defun parse-associated-type ()
  "After `type`, inside a trait or an impl: Name [<'a, T>] [: Bounds] [= Type]
[where ..]; or with the `where` before the `=`, as it once was written."
  (let* ((name-tok (cur))
         (name (expect-ident))
         ;; (the lifetimes that the type is given are its own, and say no more
         ;; here than any others)
         (*generic-lifetimes* nil) (*where-lifetimes* nil) (*type-outlives* nil)
         (*maybe-unsized* nil)
         (first-tok (la 1))
         (generics (parse-generics))
         (lifetimes (length *generic-lifetimes*))
         ;; (what a trait asks of the type, `type Item: Display;`: every impl
         ;; has to give it one that is that, and so it is known of it wherever
         ;; the trait is all that is known)
         (bounds (and (accept-punct ":") (values (parse-bounds))))
         (known (asked-of-items (mark name-tok (list :t-path (list "Self" name) nil)) bounds))
         (before (parse-where))
         (ty (and (accept-punct "=") (parse-type)))
         (where (append before (parse-where))))
    (expect-punct ";")
    (when (and known generics)
      (rust-error name-tok "what is asked of a type of `~A`, which is given types itself, is not supported yet"
                  name))
    (setf *known-of-types* (append *known-of-types* known))
    (when generics (mark first-tok generics)) ; (where rustc says that there are too many)
    (named-item name-tok
                (append (list :assoc-type :name name :type ty :bounds bounds)
                        (and generics (list :generics generics))
                        (and where (list :where where))
                        (list :lifetimes lifetimes)))))

(defun parse-impl (attrs &optional unsafe)
  "impl Type { ... }, or impl Trait for Type { ... }"
  (expect-kw "impl")
  (let* ((generics (parse-generics))
         (tok (cur))
         (first (parse-type))
         (trait (and (accept-kw "for") first))
         (ty (if trait (parse-type) first))
         (where nil)
         (unsized nil))
    (when (and trait (not (eq (car trait) :t-path)))
      (rust-error tok "expected the name of a trait before `for`"))
    (setf where (parse-where)
          unsized *maybe-unsized*)      ; (before its functions are read, which may have their own)
    (expect-punct "{")
    (let ((items (let ((*said-there* t) (*self-written* ty))
                   (parse-impl-members trait (lambda () (at-punct "}"))))))
      (next)
      (let ((impl (list* :impl :type ty :trait trait :items items
                               :generics generics :where where
                               (append (and attrs (list :attrs attrs))
                                       (and unsized (list :unsized unsized))
                                       (and unsafe (list :unsafe t))))))
        (dolist (item (getf (cdr impl) :items))
          (when (eq (car item) :fn) (setf (gethash item *item-home*) impl)))
        impl))))

(defun at-eof () (tok-is (cur) :eof))
(defun nothing-begins-p ()
  "Is the cursor where the members end that a macro wrote: at the end of what
it wrote, or at something that begins none (see ITEM-BEGINS-P)?"
  (or (at-eof) (not (item-begins-p))))
(defun at-group-end () (eq (tok-kind (cur)) :group-close))

(defun parse-impl-members (trait end-p)
  "What an `impl` holds, up to where END-P says it ends: its functions,
constants and types, in order. TRAIT is true in the impl of a trait. A macro
may write some of them, and may have matched some as items."
  (let ((items '()))
    (loop until (progn (skip-empty-vis) (funcall end-p))
          do (if (at-group "item")
                 (in-group
                   (setf items (revappend (parse-impl-members trait #'at-group-end) items)))
                 (let* ((attrs (parse-attributes))
                        (itok (cur))
                        (off (or (cfg-off-p attrs) (test-off-p attrs))))
                   ;; (a function of a type is no test)
                   (unless (cfg-off-p attrs) (stray-test attrs))
                   (cond
                     (off (skip-configured-out))
                     ((member-by-macro-p attrs)
                      (setf items (revappend (parse-member-by-macro
                                              attrs (lambda () (parse-impl-members trait #'nothing-begins-p)))
                                             items)))
                     (t
                       (let* ((start *pos*)
                              (pub (parse-visibility))
                              (reach *pos*))
                         (cond ((macro-definition-ahead-p)
                                (unqualified start reach t)
                                (no-macro-definition itok))
                               ((macro-call-ahead t)
                                (unqualified start reach)
                                (setf items (revappend (parse-macro-elsewhere
                                                        :members
                                                        (lambda () (parse-impl-members trait #'nothing-begins-p)))
                                                       items)))
                               ((at-group "path") (matched-path-item))
                               ((stray-path-ahead-p) (no-item-begins start reach pub))
                               (t (push (mark itok
                                             (multiple-value-bind (unsafe async) (accept-fn-qualifiers)
                                               (cond ((at-kw "fn")
                                                      (parse-fn attrs pub :associated t :unsafe unsafe
                                                                :async (and async (if trait :in-trait t))
                                                                :signature-only (and *library-text* :maybe)))
                                                     ((nameless-const-fn-ahead-p) (next) (nameless-item))
                                                     ((accept-kw "const")
                                                      (parse-const-tail :const attrs pub nil
                                                                        :value-optional *library-text*))
                                                     ((and trait (accept-kw "type")) (parse-associated-type))
                                                     ((first-written start reach)
                                                      (visibility-without-item start reach))
                                                     (t (rust-error itok "expected `fn`~:[ or `const`~;, `const` or `type`~] in impl block, found ~A"
                                                                    trait (describe-tok itok))))))
                                        items)
                                  ;; (said of a member that was read)
                                  (when trait (visibility-not-permitted start reach))))))))))
    (nreverse items)))

(defun parse-trait-params ()
  "<T, Rhs = Self>  =>  ((name default nil) ...), and (name default type) for a
`const N: usize`. The second value is what is asked of them there, `<K: Hash + Eq, V>`, as the clauses of a `where` that
says the same: `where K: Hash + Eq`."
  (when (accept-punct "<")
    (let ((params '()) (asked '()))
      (loop
        (cond ((tok-is (cur) :lifetime) (next))
              ((at-kw "const") (push (multiple-value-list (parse-const-parameter)) params))
              (t (let* ((tok (cur))
                        (name (expect-ident))
                        (bounds (and (accept-punct ":") (values (parse-bounds)))))
                   (when bounds
                     (let* ((subject (mark tok (list :t-path (list name) nil)))
                            (more (asked-of-items subject bounds)))
                       (push (list subject bounds) asked)
                       (setf asked (revappend more asked))))
                   (push (list name (and (accept-punct "=") (parse-type)) nil) params))))
        (unless (accept-punct ",") (return)))
      (expect-close-angle)
      (values (nreverse params) (nreverse asked)))))

(defun parse-trait (attrs pub &optional unsafe)
  "trait Name<Params>: Supertraits { fn ...; fn ... { default } const X: T; type Y; }"
  (expect-kw "trait")
  (let* ((name (expect-ident))
         (params-and-asked (multiple-value-list (parse-trait-params)))
         (params (first params-and-asked))
         (supers (and (accept-punct ":") (values (parse-bounds))))
         ;; what is known of its types, and of those above it, wherever the
         ;; trait is: `trait Names: Iterator<Item: Display>`
         (*known-of-types* (asked-of-items (list :t-path (list "Self") nil) supers))
         ;; (what the trait asks of its implementors beside: `where u64: From<Self>`,
         ;; and what it asks of its own parameters where it names them, which
         ;; is the same thing said there. A method that it provides may lean
         ;; on it)
         (where (append (second params-and-asked) (parse-where)))
         (items '()))
    (expect-punct "{")
    (setf items (let ((*said-there* t) (*self-written* nil))
                  (parse-trait-members (lambda () (at-punct "}")))))
    (next)
    (let ((trait (list* :trait :name name :params params :supers supers
                               :where (append where *known-of-types*)
                               :items items :pub pub :attrs attrs
                               (append (and *known-of-types* (list :known *known-of-types*))
                                       (and unsafe (list :unsafe t))))))
      (dolist (item (getf (cdr trait) :items))
        (when (eq (car item) :fn) (setf (gethash item *item-home*) trait)))
      trait)))

(defun parse-trait-members (end-p)
  "What a trait holds, up to where END-P says it ends: see PARSE-IMPL-MEMBERS."
  (let ((items '()))
    (loop until (progn (skip-empty-vis) (funcall end-p))
          do (if (at-group "item")
                 (in-group
                   (setf items (revappend (parse-trait-members #'at-group-end) items)))
                 (let ((member-attrs (parse-attributes)) (itok (cur)))
                   (unless (cfg-off-p member-attrs) (stray-test member-attrs))
                   (cond
                     ((or (cfg-off-p member-attrs) (test-off-p member-attrs)) (skip-configured-out))
                     ((member-by-macro-p member-attrs)
                      (setf items (revappend (parse-member-by-macro
                                              member-attrs (lambda () (parse-trait-members #'nothing-begins-p)))
                                             items)))
                     (t
                       ;; (what says who may name a member is read, to be refused)
                       (let* ((start *pos*)
                              (pub (parse-visibility))
                              (reach *pos*))
                         (cond ((macro-definition-ahead-p)
                                (unqualified start reach t)
                                (no-macro-definition itok))
                               ((macro-call-ahead t)
                                (unqualified start reach)
                                (setf items (revappend (parse-macro-elsewhere
                                                        :members
                                                        (lambda () (parse-trait-members #'nothing-begins-p)))
                                                       items)))
                               ((at-group "path") (matched-path-item))
                               ((stray-path-ahead-p) (no-item-begins start reach pub))
                               (t (push (mark itok
                                             (multiple-value-bind (unsafe async) (accept-fn-qualifiers)
                                               (cond ((at-kw "fn") (parse-fn member-attrs nil :signature-only :maybe
                                                                             :associated t :unsafe unsafe
                                                                             :async (and async :in-trait)))
                                                     ((nameless-const-fn-ahead-p) (next) (nameless-item))
                                                     ((accept-kw "const")
                                                      (parse-const-tail :const member-attrs nil nil :value-optional t))
                                                     ((accept-kw "type") (parse-associated-type))
                                                     ((first-written start reach)
                                                      (visibility-without-item start reach))
                                                     (t (rust-error itok "expected `fn`, `const` or `type` in a trait, found ~A"
                                                                    (describe-tok itok))))))
                                        items)
                                  (visibility-not-permitted start reach)))))))))
    (nreverse items)))

(defun parse-module (attrs pub tok)
  "mod name { ... }  => (:mod :name name :items items :pub pub :attrs attrs).
`mod name;` says that the module is in a file of its own, which is read here
and now (see READ-MODULE-FILE-HERE in driver.lisp): the macros that are known
on this line are known in that file, and those of the file are known after
this line if the module is marked #[macro_use]. A module whose file cannot be
read here keeps :FILE, for it to be said later that it cannot. TOK is where
the item begins."
  (expect-kw "mod")
  (let ((name (expect-ident)))
    (cond ((accept-punct ";")
           (let ((item (mark tok (list :mod :name name :file t :items '() :pub pub :attrs attrs)))
                 (after *macro-scope*)
                 (*left-out-from-within* nil))
             ;; (not of a module that a macro is only being shown: see SKIM;
             ;; nor of one in a block, of which FLATTEN-MODULES has more to say)
             (unless (or *skim* (and *in-block* (not (path-said attrs))))
               (let ((*in-block* nil)
                     (*macro-scope* *macro-scope*)
                     (*macros-by-glob* *macros-by-glob*)
                     (*module-depth* (1+ *module-depth*))
                     (*module-names* (cons name *module-names*))
                     (*at-prompt* nil))
                 (read-module-file-here item)
                 (when (attr-named attrs "macro_use")
                   (setf after *macro-scope*)))
               (setf *macro-scope* after))
             (and (not *left-out-from-within*) item)))
          (t (expect-punct "{")
             (let* ((after *macro-scope*)
                    (*left-out-from-within* nil)
                    (items (let ((*macro-scope* *macro-scope*)
                                 (*macros-by-glob* *macros-by-glob*)
                                 (*module-depth* (1+ *module-depth*))
                                 (*module-names* (cons name *module-names*))
                                 (*module-home* (home-inside (module-home) name (path-said attrs)))
                                 (*lint-levels* *lint-levels*)
                                 (*at-prompt* nil))
                             (prog1 (loop until (accept-punct "}")
                                          if *left-out-from-within*
                                            do (skip-balanced)
                                          else
                                            append (spliced-items (parse-item)))
                               ;; the macros of a module are gone where it ends,
                               ;; unless #[macro_use] says that they stay
                               (when (attr-named attrs "macro_use")
                                 (setf after *macro-scope*))))))
               (setf *macro-scope* after)
               (and (not *left-out-from-within*)
                    (list :mod :name name :items items :pub pub :attrs attrs)))))))

(defun parse-const-tail (kind attrs pub mut &key value-optional)
  (let ((name (expect-ident))
        (*lint-levels* (lint-levels-with attrs)))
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
                    (pub (parse-visibility)))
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
        ((member (car item) '(:thread-locals :spliced)) (getf (cdr item) :items))
        (t (list item))))

(defun parse-extern-crate (extern pub attrs)
  "The cursor is past `extern crate`, and EXTERN is the token that `extern`
was. The crates that this one depends on are there to be asked for, and the
library's three: `extern crate alloc;` makes `alloc` a name where it is
written, and everywhere in the crate if that is the crate itself; `extern
crate alloc as heap;` makes `heap` that. `std` and `core` are names without
it, and so is a crate that this one depends on. `#[macro_use]` on it, which is
among ATTRS, brings the macros of the crate in. `extern crate self as tool;`
makes `tool` the crate itself. => a `use` that says it is this (see
EXTERN-USE-P), or nothing for `as _`."
  (let* ((name-tok (cur))
         (name (if (member (tok-kind name-tok) '(:ident :kw))
                   (tok-val (next))
                   (rust-error name-tok "expected the name of a crate, found ~A"
                               (describe-tok name-tok))))
         (nameless nil)
         (alias (and (accept-kw "as")
                     (if (at-ident "_") (progn (next) (setf nameless t) nil) (expect-ident)))))
    (expect-punct ";")
    (when (and (attr-named attrs "macro_use") (crate-asked-for name))
      (setf *macros-by-glob* (append (macros-given-by (crate-asked-for name)) *macros-by-glob*)))
    (when alias
      (push (cons alias (if (string= name "self") "crate" name)) *crate-names*))
    (cond ((and (string= name "self") (not alias) (not nameless))
           (error (token-error extern "`extern crate self;` requires renaming")))
          ((string= name "self") (setf name "crate"))
          ((not (or (library-root-p name) (crate-asked-for name)))
           (error (token-error extern (format nil "can't find crate for `~A`" name)
                               :code "E0463" :label "can't find crate"))))
    (if nameless
        (list :spliced :items '())
        (list :use :imports (list (list (mark-segments (list name) (list name-tok))
                                       (and alias (string/= alias name) alias)
                                       nil))
                  :pub pub :extern-crate t))))

(defun parse-extern (&optional pub attrs)
  (let ((extern (expect-kw "extern")))
    (when (at-ident "crate")
      (next)
      (return-from parse-extern (parse-extern-crate extern pub attrs))))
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

(defvar *files-ahead* :none
  "While a program is compiled, a list: the files of modules that were looked
through before they were read, for the macros of theirs that are the crate's
(see NOTE-EXPORTED-MACROS). Each is (truename text tokens . errors): the file
is read later as the same text and the same tokens, and what was found wrong
with those macros is said then, if it is read at all.")

(defun file-ahead (text)
  "What *FILES-AHEAD* has of the file that the string TEXT is the text of."
  (and (listp *files-ahead*) (find text *files-ahead* :key #'second :test #'eq)))

(defvar *tt-sites* nil
  "While a text is read: the text of a program -> a table: (where in it a
token begins that a macro matched as a token tree and wrote . the expansions
that wrote the token) -> (the `$name` that it was first written for so . the
expansion that this was in). (See WRITTEN-AS-TREE. It is of one reading: a
text that is read again is read as it was the first time.)")

(defun call-with-tokens (src thunk)
  (let* ((*source-text* (note-text-source src))
         (*toks* (let ((ahead (file-ahead src))) (if ahead (third ahead) (tokenize src))))
         (*pos* 0) (*no-struct* nil)
         (*expansion* nil) (*skim* nil) (*expansion-depth* 0) (*pending-defs* '())
         (*tt-sites* (make-hash-table :test 'eq)))
    (funcall thunk)))

(defun parse-program (src)
  "Parse SRC as a sequence of items. Returns a list of item nodes: none, and
*LEFT-OUT-FROM-WITHIN* is true, where a `#![cfg(..)]` in it leaves it all out."
  (call-with-tokens src
    (lambda ()
      ;; (the file of a module that was looked through ahead has been)
      (unless (file-ahead src) (note-exported-macros (reverse *module-names*)))
      ;; (#![allow(..)] at the head of a file is about the file, and what its
      ;; modules hold: the file of one is read while this is bound)
      (let ((*lint-levels* *lint-levels*))
        (let ((items (loop until (or (tok-is (cur) :eof) *left-out-from-within*)
                           append (spliced-items (parse-item)))))
          (and (not *left-out-from-within*) items))))))

(defun parse-included-expression (text)
  "TEXT is that of a file that is included where an expression is read, and
holds one expression."
  (call-with-tokens text
    (lambda ()
      (let ((e (parse-expr)))
        (unless (at-eof)
          (rust-error (cur) "include macro expected single expression in source"))
        e))))

(defun parse-included-items (text)
  "TEXT is that of a file that is included among the items of a module: its
items. What is said of each is said of that file."
  (let ((*included-at* nil))
    (loop for item in (parse-program text)
          do (unless (getf (cdr item) :source)
               (nconc item (list :source (list text *source-name* *line-offset*))))
          collect item)))

(defun included-items-ahead-p ()
  "Does `include!(\"..\");` come next, of a file that begins as items do? At
the prompt, and in a file that Lisp loads, either items or an expression may
be meant, and the file is what tells."
  (multiple-value-bind (k name-tok exported) (macro-call-ahead)
    (when k
      (let* ((macro (find-macro (tok-val name-tok) exported))
             (open (+ *pos* k 1))
             (end (tree-end *toks* open))
             (path (svref *toks* (1+ open))))
        (and (if macro
                 (equal (library-macro-meant macro) "include")
                 (and (string= (tok-val name-tok) "include")
                      (or (null exported) (library-macro-p "include" exported))))
             (eql end (+ open 3))
             (eq (tok-kind path) :str)
             (tok-is (svref *toks* end) :punct ";")
             (file-begins-with-item-p (tok-val path)))))))

(defun parse-repl-input (src)
  "Parse SRC as REPL input: any mix of items and statements, with an optional
trailing expression. Returns (values items statements tail-expression)."
  (call-with-tokens src
    (lambda ()
      (note-exported-macros)
      (let ((items '()) (stmts '()) (tail nil) (*at-prompt* t))
        (flet ((statement ()
                 ;; (what a macro ended with was not the last thing, after all)
                 (when tail
                   (push (mark tail (list :expr tail)) stmts)
                   (setf tail nil))
                 (multiple-value-bind (stmt is-tail) (parse-statement t)
                   (cond ((and (consp stmt) (eq (car stmt) :spliced))
                          ;; what a macro wrote: its items are items of the prompt's
                          (dolist (s (second stmt))
                            (if (eq (car s) :item)
                                (setf items (revappend (spliced-items (second s)) items))
                                (push s stmts)))
                          (setf tail (third stmt)))
                         (is-tail (setf tail (place-pending-defs stmt)))
                         (stmt (push (place-pending-defs stmt) stmts))))))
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
                         ((included-items-ahead-p)
                          (setf items (revappend (spliced-items (parse-macro-elsewhere :items))
                                                 items)))
                         (t (statement)))))
        (values (nreverse items) (nreverse stmts) tail)))))
