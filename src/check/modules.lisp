;;;; modules.lisp -- modules: where a name is declared, what a name means
;;;; where it is written, and who may write it
;;;;
;;;; A crate is a tree of modules, with the crate itself at the root. Each
;;;; module has the names of what is declared in it, and its `use`
;;;; declarations; and it is a Lisp package, in which the symbols of its items
;;;; are (see ENSURE-MODULE-PACKAGE).
;;;;
;;;; The rest of the compiler knows little of the tree. Every item has one
;;;; name in the crate's tables, its key: `weigh` for a function of the crate,
;;;; `orchard::weigh` for one of the module `orchard`. FLATTEN-MODULES gives
;;;; the items of a program their keys, before anything is declared. FOLD-PATH
;;;; turns a path, as it is written and where it is written, into one that
;;;; starts with a key; SCOPED does the same for one name. Both answer as
;;;; rustc's name resolution would: a name is looked for in the block it is
;;;; written in, then in the module, where what is declared or brought in by
;;;; name comes before what a `*` brought in; and whatever is found that way
;;;; hides the standard library's.

(in-package :clrust.compiler)

;;; (the type checker, which is loaded after this, says what these are)
(defvar *type-env*)
(defvar *self-type*)
(defvar *undo-log*)
(defvar *move-errors*)

(defvar *module* nil
  "The module that the code being compiled is written in: see HERE.")

(defvar *block-uses* '()
  "The `use` declarations of the blocks that the code being checked is
inside, the innermost block's first: each a list of USE-DECLs. See FRAMES.")

(defvar *tainted* nil
  "True once the compiler has gone on after a mistake by putting something in
its place. What it finds wrong after that may be no mistake of the program's:
see CONSEQUENCE-P. T after a mistake in a name, which may be the name of what
would have given the rest its meaning; :FAULT where it is only that an
expression has been said to have no type (UNKNOWN-AFTER-FAULT).")

(defun name-at-fault-p ()
  "Has the compiler gone on after a mistake in a name? What a trait that was
not found would have given a type is then not known to be missing from it."
  (eq *tainted* t))

(defvar *type-faults* nil
  "True once something has been said of the types in the body that is being
checked, and the compiler has gone on: a trait that a type does not
implement, an operator that it has not got. rustc asks nothing more of such a
body: not whether its patterns leave a case out, and nothing of its moves and
its borrows. See PATTERNS-AT-FAULT-P.")

(defvar *faulted-before-defaults* nil
  "True if something had been said of the types in the body that is being
checked by the time the numbers that nothing gave a type to were taken to be
an i32 or an f64. rustc takes them to be nothing at all then, and says
nothing of what would have hung on them: `u64::from(7)` is refused, a u64
not being made From an i32, in a body of which nothing else was said, and is
passed over in one of which something was.")

(defun type-fault-code-p (code)
  "Is CODE the number of an error that rustc finds while it works out the
types of a body?"
  (member code '("E0271" "E0277" "E0282" "E0283" "E0308" "E0368" "E0369" "E0599" "E0600"
                 "E0608" "E0616")
          :test #'equal))

(defvar *pattern-checks* '()
  "What is to be asked of the body being checked once its types are known,
the latest first: functions of no arguments. Most of it is asked of the
body's patterns. See PATTERNS-AT-FAULT-P.")

(defmacro once-types-hold (&body body)
  "BODY is run when the body being checked has been gone through, if nothing
was said of its types: what rustc asks of a body only once its types are
right, and with what it asks of the body's moves. (PATTERNS-AT-FAULT-P runs
it; it finds no fault with the patterns.)"
  `(push (lambda () ,@body nil) *pattern-checks*))

(define-condition quiet-failure (rust-compile-error) ()
  (:documentation "What is being compiled cannot be gone on with, for a
mistake that has been said already."))

(defun quiet-failure ()
  (error 'quiet-failure
         :message "this could not be compiled, for a mistake that is reported elsewhere"))

(defstruct (module (:constructor %make-module) (:copier nil))
  name                                  ; "nursery"; NIL for the crate itself
  path                                  ; ("orchard" "nursery"); NIL for the crate
  parent                                ; the MODULE it is declared in
  crate
  package                               ; the Lisp package its items are named in
  (items (make-hash-table :test 'equal)) ; (namespace . name) -> BINDING: what is declared in it
  (uses '())                            ; its `use` declarations: USE-DECLs, the latest first
  (also '())                            ; of a module of the library: which of `core` and
                                        ; `alloc` have it as well, by their names
  (unsupported nil))                    ; of a module of the library: Rust has it, and it
                                        ; is not made here, nor what is in it

(defmethod print-object ((module module) stream)
  (print-unreadable-object (module stream :type t)
    (format stream "~:[crate~;~:*~{~A~^::~}~]" (module-path module))))

;;; What a name stands for. KIND is :FN, :CONST, :STATIC, :STRUCT, :ENUM,
;;; :TRAIT, :ALIAS or :MODULE for something declared in the crate, and KEY is
;;; then its name in the crate's tables (for a module, the MODULE). A :VARIANT
;;; is a variant of the enum whose key KEY is. An :ERROR is what a `use` that
;;; names nothing brought in. An :UNSUPPORTED is whatever is named in a module
;;; of the library's that is not made here, and KEY is that MODULE: Rust has
;;; the module, and what is in it is not listed. The crate may be another than the one that is
;;; being compiled: what the standard library declares is found in its
;;; modules as what a program declares is found in the program's, and
;;; LIBRARY-BINDING-P says so of it. (A :LIBRARY is something of the standard
;;; library that was not looked for there, KEY being the path as it was
;;; written: what a program names is taken that way until WALK-PATH is told
;;; otherwise, see *PATHS-LEAVE-THE-PROGRAM*.) Of a :MODULE that is a crate
;;; of the library's by its own name, VARIANT is that name, `core`; and so it
;;; is of a module of the library's that a path came to by `core` or `alloc`,
;;; which have less in their modules than `std` has.
(defstruct (binding (:constructor make-binding (kind key vis home &optional item variant))
                    (:copier nil))
  kind key
  vis                                   ; who may name it: see VISIBLE-P
  home                                  ; the MODULE it is declared in
  item                                  ; the item that declares it
  variant)                              ; of a :VARIANT: its name

(defstruct (use-decl (:copier nil))
  segs                                  ; the path, as written
  alias                                 ; `as` what, if it says
  glob                                  ; true for `path::*`
  name                                  ; the name that it brings in: see NAME-BROUGHT-IN
  vis                                   ; who may name what it brings in: a `pub use` hands it on
  home                                  ; the MODULE it is written in
  frames                                ; in a block: the `use`s in sight there, its own block's first
  failed                                ; it names nothing, which has been said
  item)                                 ; the `use` item

(defmethod print-object ((use use-decl) stream)
  (print-unreadable-object (use stream :type t)
    (format stream "~{~A~^::~}~:[~;::*~]~@[ as ~A~]"
            (use-decl-segs use) (use-decl-glob use) (use-decl-alias use))))

(defun root-module (&optional (crate *crate*))
  (or (crate-root crate)
      (setf (crate-root crate)
            (%make-module :crate crate :package (crate-package crate)))))

(defun here ()
  "The module that what is being compiled is written in. (Where the compiler
has turned to another crate, to see what a name means in the standard
library, that is the other crate itself.)"
  (if (and *module* (eq (module-crate *module*) *crate*))
      *module*
      (root-module)))

(defvar *checking* nil
  "True once what is being compiled has been read, while it is checked.")

(defun names-in-doubt-p ()
  "Is what is being checked written in a module where compile_error! stands
among the items? Of a name that nothing is found for there, nothing is said
(see *MODULES-IN-DOUBT*): in the modules inside that one, and outside it,
what a name means is known."
  (and *checking*
       *modules-in-doubt*
       (member (module-path (here)) *modules-in-doubt* :test #'equal)
       t))

(defun frames ()
  "The `use`s of the blocks that what is being compiled is written in."
  (and *module* (eq (module-crate *module*) *crate*) *block-uses*))

(defun here-package ()
  "The package that the symbols of what is being compiled are in."
  (module-package (here)))

;;; ------------------------------------------------------------------
;;; Keys

(defun item-key (module name)
  "The name in the crate's tables of the item called NAME in MODULE."
  (format nil "~{~A::~}~A" (module-path module) name))

(defun unnamed-parameter-p (name)
  "Is NAME that of a type parameter that Rust has no name for: what was
written where it stands, `impl super::Shape`? See UNNAMED-PARAMETERS. It may
have a path in it, and is no key."
  (let ((start "impl "))
    (and (stringp name) (> (length name) (length start))
         (string= name start :end1 (length start)))))

(defun key-name (key)
  "The name that the key KEY ends with: what the item is called in its
module, which is what Lisp calls it after. For an item that a block declares
that is the name it was written with, a `#`, and what the block is in: see
OWN-NAME."
  (let ((cut (and (stringp key) (not (unnamed-parameter-p key))
                  (search "::" key :from-end t))))
    (if cut (subseq key (+ cut 2)) key)))

(defun shown-name (key)
  "A key as an error message or a `{:?}` shows it: the name alone, as it was
written."
  (let* ((name (key-name key))
         (mark (and (stringp name) (position #\# name))))
    (if mark (subseq name 0 mark) name)))

(defun written-name (key)
  "KEY with the modules in it, and without what OWN-NAME put after the name."
  (let* ((name (key-name key))
         (mark (and (stringp name) (position #\# name))))
    (if mark (subseq key 0 (- (length key) (- (length name) mark))) key)))

(defun folded-p (name)
  "Is NAME, the first name of a path, a key that FOLD-PATH put there?"
  (and (stringp name) (search "::" name) (not (unnamed-parameter-p name))))

(defun marked (key &optional (crate *crate*))
  "KEY as the first name of a folded path. An item of the crate itself has a
key with no `::` in it, which is what a name that was merely written looks
like: so it is given one in front. An item of another crate, CRATE, is told
from one of this crate's by the package that the crate is, which stands in
front of its key: `::{RUST.PLANK}::timber::Timber`."
  (cond ((not (eq crate *crate*))
         (format nil "::{~A}::~A" (package-name (crate-package crate)) key))
        ((search "::" key) key)
        (t (concatenate 'string "::" key))))

(defun other-crate-key-p (name)
  "Is NAME, the first name of a folded path, of something in another crate?"
  (and (> (length name) 3) (string= "::{" name :end2 3)))

(defun unmarked (name)
  "The key that MARKED made NAME of, and the crate whose key it is."
  (cond ((other-crate-key-p name)
         (let ((end (position #\} name)))
           (values (subseq name (+ end 3)) (crate-for (subseq name 3 end)))))
        ((and (> (length name) 2) (string= "::" name :end2 2)) (values (subseq name 2) *crate*))
        (t (values name *crate*))))

(defun written-path (segs)
  "A path that FOLD-PATH may have folded, for saying in a message."
  (if (and segs (folded-p (first segs)))
      (multiple-value-bind (key crate) (unmarked (first segs))
        (cons (if (eq crate *crate*) key (format nil "~A::~A" (crate-called crate) key))
              (rest segs)))
      segs))

;;; ------------------------------------------------------------------
;;; Who may name what

(defun within-p (module ancestor)
  "Is MODULE the module ANCESTOR, or inside it?"
  (loop for m = module then (module-parent m)
        while m
          thereis (eq m ancestor)))

(defun visible-p (vis home from)
  "May code in the module FROM name what was declared in HOME with the
visibility VIS? That is :PUB, NIL for what is private to HOME, or the module
that a `pub(...)` restricts it to."
  (or (eq vis :pub)
      (within-p from (or vis home))))

(defun normal-visibility (written module &optional where)
  "WRITTEN, the visibility that the parser read on something declared in
MODULE, as VISIBLE-P wants it."
  (cond ((member written '(nil :pub)) written)
        ((module-p written) written)
        (t (let* ((segs (rest written))
                  (to (cond ((string= (first segs) "crate") (root-module (module-crate module)))
                            ((string= (first segs) "self") module)
                            ((string= (first segs) "super")
                             (or (module-parent module)
                                 (rust-error where "there are too many leading `super` keywords")))
                            (t (rust-error where "a `pub(in path)` has to start with `crate`, ~
                                                  `self` or `super`")))))
             (loop for name in (rest segs)
                   do (setf to (cond ((string= name "super")
                                      (or (module-parent to)
                                          (rust-error where "there are too many leading `super` keywords")))
                                     (t (let ((binding (gethash (cons :type name) (module-items to))))
                                          (if (and binding (eq (binding-kind binding) :module))
                                              (binding-key binding)
                                              (rust-error where "cannot find module `~A` in this `pub(in ...)`"
                                                          name)))))))
             (unless (within-p module to)
               (rust-error where "visibilities can only be restricted to ancestor modules"))
             to))))

;;; ------------------------------------------------------------------
;;; Looking a name up

(defun name-brought-in (segs alias glob)
  "The name that a `use` of the path SEGS brings in; NIL for a `*`, and for
`as _`. A USE-DECL is made with it: whatever is named in a module is looked
for among all the `use`s that are written there."
  (cond (glob nil)
        (alias (and (string/= alias "_") alias))
        ((string= (car (last segs)) "self") (car (last segs 2)))
        (t (car (last segs)))))

(defun use-named-path (use)
  "The path that USE names: `a::b::{self}` names `a::b`."
  (let ((segs (use-decl-segs use)))
    (if (and (cdr segs) (string= (car (last segs)) "self")) (butlast segs) segs)))

(defun library-root-p (name)
  (member name '("std" "core" "alloc") :test #'string=))

;;; ------------------------------------------------------------------
;;; The library's own modules
;;;
;;; The standard library is a crate, `std`, with the modules that Rust's has
;;; (docs/adr/0024): src/library/std.rs and the files under src/library/std/
;;; declare them, and declare.lisp reads those when the compiler is built. A
;;; path that leaves the program is gone on with there, by WALK-PATH, as a
;;; path is in the program's own modules. FOLD-PATH then gives it as the path
;;; that the library declares the thing at, whatever was written to come to
;;; it: `std::collections::hash_map::HashMap` for `HashMap` after a `use`,
;;; for `std::collections::HashMap`, and for `Map` after `use ... as Map`.

(defvar *std-name* (copy-seq "std")
  "The name that a path of the library's begins with when FOLD-PATH has made
it: this string and no other that reads the same. So such a path is told from
one that a program wrote, which may mean a module of the program's by `std`;
and it stays told through whatever takes the path apart and puts it together
again, as long as its first name is kept. See LIBRARY-PATH-P.")

(defun library-path-p (segs)
  "Is SEGS a path that FOLD-PATH made of something of the library's: where
the library declares it, from the crate `std`?"
  (and (consp segs) (eq (first segs) *std-name*)))

(defun library-module-p (module)
  "Is MODULE a module of the standard library, or the crate `std` itself?"
  (and module (eq (module-crate module) *std-crate*)))

(defun binding-crate (binding)
  "The crate that declares what BINDING is of."
  (let ((in (if (and (eq (binding-kind binding) :module) (module-p (binding-key binding)))
                (binding-key binding)
                (binding-home binding))))
    (and in (module-crate in))))

(defun library-binding-p (binding)
  "Is BINDING of something that the standard library declares, in one of its
modules?"
  (and (not (eq (binding-kind binding) :error))
       (eq (binding-crate binding) *std-crate*)))

(defun own-binding-p (binding)
  "Is BINDING of an item of a program's, of the crate that is being compiled
or of another that it names, which that crate's tables have by its key? (The
library has tables too, and what is in them is asked for by its path.)"
  (and (own-kind-p (binding-kind binding))
       (or (eq (binding-crate binding) *crate*)
           (not (library-binding-p binding)))))

(defun library-path (binding &optional rest)
  "The path at which the library declares what BINDING is of, from the crate
`std`, and the names REST after it: what FOLD-PATH makes of a path that names
something of the library's."
  (cons *std-name*
        (append (case (binding-kind binding)
                  (:module (module-path (binding-key binding)))
                  (:variant (append (module-path (binding-home binding))
                                    (list (key-name (binding-key binding))
                                          (binding-variant binding))))
                  (t (append (module-path (binding-home binding))
                             (list (key-name (binding-key binding))))))
                rest)))

(defun primitive-type-name-p (name)
  "Is NAME that of a type of the language itself, which no module declares:
`u8`, `f64`, `char`, `bool`, `str`?"
  (and (stringp name)
       (or (string= name "str") (type-name-keyword name))
       t))

(defvar *preludes* '()
  "The modules of the library whose names a program has without a `use`, each
with the edition that it is the first of: (2024 . `std::prelude::rust_2024`),
and 2021's, which the editions before that are given as well. Empty until the
library has been read that far.")

(defun prelude-of (crate)
  "The module whose names CRATE has without a `use`; or NIL, as above."
  (cdr (find-if (lambda (entry) (>= (crate-edition crate) (car entry))) *preludes*)))

(defun library-root-binding (name)
  "What NAME means where it names a crate of the library's, `std`, `core` or
`alloc`: the crate `std`, as a module, with the name that it went by."
  (let ((root (crate-root *std-crate*)))
    (and root
         (library-root-p name)
         (make-binding :module root :pub nil nil name))))

(defun extern-use-p (use)
  "Is USE an `extern crate`: `extern crate alloc;`, or `... as heap;`?"
  (and (getf (cdr (use-decl-item use)) :extern-crate) t))

(defun extern-crate-named (name &optional (crate *crate*))
  "The crate that an `extern crate` in CRATE itself gave the name NAME to, for
all of the crate: `alloc`, after `extern crate alloc;`."
  (dolist (use (module-uses (root-module crate)))
    (when (and (extern-use-p use) (equal (use-decl-name use) name))
      (return (named-crate-binding (first (use-decl-segs use)) crate)))))

(defun named-crate-binding (name &optional (crate *crate*))
  "The crate that `extern crate NAME;` asks for, as a module: one of the
library's, one that CRATE depends on, or CRATE, which the parser says
`crate` of where `self` was written."
  (or (and (string= name "crate") (make-binding :module (root-module crate) :pub nil nil))
      (crate-binding name crate) (library-root-binding name)))

(defun crate-binding (name &optional (crate *crate*))
  "What NAME means where it names a crate that CRATE depends on: that crate,
as a module. NIL if it has none by the name."
  (let ((other (cdr (assoc name (crate-externs crate) :test #'equal))))
    (and other (make-binding :module (root-module other) :pub nil nil))))

(defun outside-member (name ns seen &optional (crate *crate*))
  "What NAME means, as a NS, where nothing of CRATE's is called that and no
`use` brings it in: a crate that it depends on, which is not what another
crate depends on; one of the library's, `std` or `core`, or `alloc` if the
crate asked for it; or something that the prelude has. => the BINDING, and the
USE-DECL of the prelude's that hands it on."
  (or (crate-binding name crate)
      (and (member name '("std" "core") :test #'string=) (library-root-binding name))
      (extern-crate-named name crate)
      (let ((prelude (prelude-of crate)))
        (and prelude (module-member prelude name ns seen)))))

(defun unsupported-p (item)
  "Is ITEM, of the library's own text, something that Rust has and that is
not made here? It is declared for its name, `#[unsupported]`, which is what
`unsupported!` writes: so that a program that names it is not told that Rust
has no such thing."
  (and item (attr-named (getf (cdr item) :attrs) "unsupported") t))

(defun unsupported-words (what)
  "What is said of WHAT, a module of the library's or the BINDING of
something in one, that Rust has and that is not made here: in this compiler's
own words, and with no number of rustc's, which has nothing to say against
it."
  (format nil "the standard library's `std~{::~A~}` is not supported"
          (if (module-p what)
              (module-path what)
              (rest (library-path what)))))

(defun say-unsupported (loc what)
  "WHAT is a module of the library's that is not made here, or the BINDING of
one thing of the library's that is not, and something was to be made of it at
LOC: say so."
  (coded-error loc nil "~A" (unsupported-words what)))

(defun unsupported-binding-p (binding)
  "Is BINDING of something that Rust's library has and that is not made
here: whatever was named in a module that is not, or one thing that the
library's text declares for its name alone?"
  (or (eq (binding-kind binding) :unsupported)
      (and (library-binding-p binding)
           (not (eq (binding-kind binding) :module))
           (unsupported-p (binding-item binding)))))

(defun library-binding-at (path &optional (ns :type))
  "The BINDING of what the library declares at PATH, a path that FOLD-PATH
made of something of the library's, as a NS; and the names of PATH that come
after it."
  (and (library-path-p path)
       (multiple-value-bind (binding rest) (walk-path path (root-module *std-crate*) ns)
         (values binding rest))))

(defun own-flags (item)
  "Which of the library's crates ITEM says that it is in, where it says:
`#[std]`, `#[core]`, `#[alloc]` on the item itself."
  (loop for crate in '("std" "core" "alloc")
        when (attr-named (getf (cdr item) :attrs) crate) collect crate))

(defun library-has-p (binding crate)
  "Has the crate of the library's that is called CRATE, `core` or `alloc`,
what BINDING is of? What the thing says of itself, or else what the module
that declares it says: a module of `std` that `core` has too has in `core`
all that nothing says otherwise of."
  (or (string= crate "std")
      (if (eq (binding-kind binding) :module)
          (and (member crate (module-also (binding-key binding)) :test #'string=) t)
          (let ((own (and (binding-item binding) (own-flags (binding-item binding)))))
            (and (member crate (or own (module-also (binding-home binding))) :test #'string=)
                 t)))))

(defun member-seen-from (base name ns seen home)
  "MODULE-MEMBER, of the module BASE, for a path that is written in HOME:
what the library does not make `pub` is not there for a program."
  (multiple-value-bind (binding use) (module-member base name ns seen)
    (if (and binding
             (library-module-p base)
             (not (library-module-p home))
             (not (eq (if use (use-decl-vis use) (binding-vis binding)) :pub)))
        nil
        (values binding use))))

(defun module-member (module name ns &optional seen)
  "What MODULE::NAME is, as a NS (:TYPE or :VALUE): what is declared in
MODULE by that name, or what a `use` in it brings in. => the BINDING, and the
USE-DECL if it came by one. Nothing is asked about who may name it."
  (let ((own (gethash (cons ns name) (module-items module))))
    (if own
        (values own nil)
        (uses-lookup (module-uses module) name ns seen))))

(declaim (inline same-name-p))
(defun same-name-p (a b)
  "Are A and B, strings or NIL, the same name? Most are told apart by how long
they are, and a program that names much of the library asks this of each `use`
that it has, for each that it has."
  (and (= (length a) (length b)) (equal a b)))

(defun uses-lookup (uses name ns &optional seen)
  "What NAME means by the `use` declarations USES: one that names it comes
before one that brings it in with a `*`."
  (dolist (use uses)
    (when (same-name-p (use-decl-name use) name)
      ;; one that names nothing stands for whatever was meant: see CHECK-USE
      (when (use-decl-failed use)
        (return-from uses-lookup (values (make-binding :error nil :pub (use-decl-home use)) use)))
      (let ((binding (use-target use ns seen)))
        (when binding (return-from uses-lookup (values binding use))))))
  (dolist (use uses)
    (when (use-decl-glob use)
      (let ((binding (glob-member use name ns seen)))
        (when binding (return-from uses-lookup (values binding use))))))
  nil)

(defun use-target (use ns &optional seen)
  "What the `use` declaration USE, which names one thing, names as a NS."
  (unless (member use seen)
    (let ((segs (use-named-path use)))
      (flet ((walk (ns)
               (walk-path segs (use-decl-home use) ns :frames (use-decl-frames use)
                                                      :seen (cons use seen) :whole t)))
        (multiple-value-bind (binding rest trouble)
            (if (extern-use-p use)
                ;; `extern crate alloc;` is of the crate, whatever else has its name
                ;; (one of those that the crate with the `extern crate` depends on,
                ;; whichever crate it is that asks)
                (and (eq ns :type)
                     (named-crate-binding (first segs) (module-crate (use-decl-home use))))
                (walk ns))
          (and binding
               (null rest)
               ;; `use a::b::{self}` is of the module or the type b, and not of
               ;; a function or a constant that is called b too
               (or (eq segs (use-decl-segs use))
                   (eq ns :type))
               ;; a name may be a type and a value: where the one is private
               ;; and the other is not, that other is all that is brought in.
               ;; (Where nothing of it may be named, CHECK-USE has said so.)
               (not (and (eq (first trouble) :private)
                         (multiple-value-bind (other rest trouble)
                             (walk (if (eq ns :type) :value :type))
                           (and other (null rest) (null trouble)))))
               binding))))))

(defun variant-binding (enum name)
  "The variant NAME of the enum that the binding ENUM is of, if it has one."
  (let ((item (binding-item enum)))
    (and item
         (find name (getf (cdr item) :variants)
               :key (lambda (variant) (getf variant :name)) :test #'string=)
         (make-binding :variant (binding-key enum) (binding-vis enum) (binding-home enum) item name))))

(defun glob-member (use name ns &optional seen)
  "What NAME means by USE, which is `path::*`: what PATH::NAME is, if code
where the `use` is may name that."
  (unless (member use seen)
    (let ((seen (cons use seen))
          (from (use-decl-home use)))
      (multiple-value-bind (target rest)
          (walk-path (use-decl-segs use) from :type :frames (use-decl-frames use) :seen seen :whole t)
        (when (and target (null rest))
          (case (binding-kind target)
            (:module
             (multiple-value-bind (binding by) (module-member (binding-key target) name ns seen)
               (and binding
                    (if by
                        (visible-p (use-decl-vis by) (use-decl-home by) from)
                        (visible-p (binding-vis binding) (binding-home binding) from))
                    ;; (`use core::time::*;` brings in no `Instant`)
                    (or (null (binding-variant target))
                        (not (library-binding-p binding))
                        (library-has-p binding (binding-variant target)))
                    binding)))
            (:enum (variant-binding target name))))))))

(defun scope-lookup (name ns)
  "What NAME, written here, means as a NS: => the BINDING, or NIL when it is
nothing that the crate declares or that a `use` brought in."
  (dolist (frame (frames))
    (multiple-value-bind (binding use) (uses-lookup frame name ns)
      (when binding (return-from scope-lookup (values binding use)))))
  (multiple-value-bind (binding use) (module-member (here) name ns)
    (if binding
        (values binding use)
        (outside-member name ns nil))))

(defun own-kind-p (kind)
  (member kind '(:fn :const :static :struct :enum :trait :alias)))

(defun scoped (name ns)
  "The key of the item that NAME means, written here, as a NS, and the crate
that it is an item of: the name to look up in the tables of that crate. NIL if
it means no item of a program's. A name that FOLD-PATH has seen to already is
the key that it says."
  (cond ((null name) nil)
        ((folded-p name) (unmarked name))
        (t (let ((binding (scope-lookup name ns)))
             (and binding
                  (own-binding-p binding)
                  (values (binding-key binding) (binding-crate binding)))))))

(defun binding-at (key ns &optional (crate *crate*))
  "The BINDING of the item of CRATE whose key is KEY, as a NS."
  (let ((module (root-module crate)) (start 0))
    (loop
      (let ((cut (search "::" key :start2 start)))
        (when (null cut)
          (return (values (gethash (cons ns (subseq key start)) (module-items module)))))
        (let ((binding (gethash (cons :type (subseq key start cut)) (module-items module))))
          (unless (and binding (eq (binding-kind binding) :module))
            (return nil))
          (setf module (binding-key binding)
                start (+ cut 2)))))))

;;; The tables of a crate, by what a name means here.

(defun own-type (name)
  (multiple-value-bind (key crate) (scoped name :type)
    (and key (values (gethash key (crate-types crate))))))

(defun own-fn (name)
  (multiple-value-bind (key crate) (scoped name :value)
    (and key (values (gethash key (crate-fns crate))))))

(defun own-global (name)
  (multiple-value-bind (key crate) (scoped name :value)
    (and key (values (gethash key (crate-globals crate))))))

(defun own-alias (name)
  (multiple-value-bind (key crate) (scoped name :type)
    (and key (values (gethash key (crate-aliases crate))))))

(defun own-trait (name)
  (multiple-value-bind (key crate) (scoped name :type)
    (and key (values (gethash key (crate-traits crate))))))

;;; ------------------------------------------------------------------
;;; Paths
;;;
;;; WALK-PATH goes along a path from its first name, through the modules it
;;; names, to the first thing that is not a module. What it says of a path
;;; that goes wrong is in its third value: (:private n binding use) when the
;;; Nth name may not be named from where the path is written, (:unresolved n
;;; base) when the Nth name is not in the module BASE (NIL: not in scope, at
;;; the start of the path), and (:too-many-supers n module) when the Nth name
;;; is a `super` that would go above the crate.

(defun walk-path (segs home ns &key frames seen whole)
  "Resolve SEGS, a path written in the module HOME, as far as its first name
that is not a module. => the BINDING of that name; the names after it; what
went wrong on the way (see above); and the module that the name was looked
for in, if the path said one. NS is what the last name is wanted as, :TYPE or
:VALUE; a name before the last is a type or a module. FRAMES are the `use`s
of the blocks that the path is written in. With WHOLE, the path is a `use`:
all of it has to name something, so the variant of an enum is gone on to."
  (let* ((n (length segs))
         (i 0)
         (base nil)
         (trouble nil)
         (via nil)                      ; the crate of the library's that the path set out from
         (first (first segs)))
    (cond ((library-path-p segs))       ; (what FOLD-PATH made: nothing of the program's)
          ((string= first "crate") (setf base (root-module (module-crate home)) i 1))
          ;; (`$crate`, in what a macro of another crate wrote)
          ((macro-crate-name-p first) (setf base (root-module (macro-crate-named first)) i 1))
          ((string= first "self") (when (> n 1) (setf base home i 1)))
          ((string= first "super") (setf base home)))
    ;; `super::super::x`, and `self::super::x`, which is `super::x`
    (when (and base (not (string= first "crate")) (not (macro-crate-name-p first)))
      (loop while (and (< i n) (string= (nth i segs) "super"))
            do (setf base (or (module-parent base)
                              (return-from walk-path
                                (values nil nil (list :too-many-supers i home) nil))))
               (incf i)))
    (when (= i n)
      ;; `crate`, `self` or `super` and no more
      (return-from walk-path
        (values (and base (make-binding :module base :pub (module-parent base))) nil trouble base)))
    (loop
      (let* ((name (nth i segs))
             (last (= i (1- n)))
             (wanted (if last ns :type)))
        ;; Rust has the module, and nothing here says what is in it: any
        ;; name stands for something of it. A `use` may bring that in, and
        ;; what is made of it is refused (see FOLD-PATH).
        (when (and base (module-unsupported base))
          (return-from walk-path
            (values (make-binding :unsupported base :pub base)
                    (and (not whole) (nthcdr (1+ i) segs))
                    trouble base)))
        (multiple-value-bind (binding use)
            (cond (base (member-seen-from base name wanted seen home))
                  ;; a path that FOLD-PATH made starts at the library
                  ((library-path-p segs) (library-root-binding name))
                  ;; `::core::cmp::max` starts outside the crate, where
                  ;; nothing of the program's is
                  ((rooted-p segs) nil)
                  (t (or (dolist (frame frames)
                           (multiple-value-bind (binding use) (uses-lookup frame name wanted seen)
                             (when binding (return (values binding use)))))
                         (module-member home name wanted seen))))
          ;; outside the crate there are the library's crates, and what its
          ;; prelude brings in
          (when (and (null binding) (null base) (zerop i))
            ;; (in the Rust of 2015 a `use`, and a path with `::` in front, is
            ;; from the crate itself)
            (when (and (or whole (rooted-p segs))
                       (= (crate-edition (module-crate home)) 2015))
              (multiple-value-setq (binding use)
                (module-member (root-module (module-crate home)) name wanted seen)))
            (unless binding
              (multiple-value-setq (binding use)
                (outside-member name wanted seen (module-crate home)))))
          (unless binding
            (return-from walk-path
              (values nil nil (or trouble (list :unresolved i base)) base)))
          ;; may it be named from here? (What is in scope may: the `use` that
          ;; brought it in was asked.)
          (when (and base (not trouble))
            (unless (if use
                        (visible-p (use-decl-vis use) (use-decl-home use) home)
                        (visible-p (binding-vis binding) (binding-home binding) home))
              (setf trouble (list :private i binding use))))
          ;; `core::fs`, `core::time::Instant`: what `core` has not got of
          ;; what `std` has
          (cond ((and (eq (binding-kind binding) :module) (binding-variant binding))
                 (setf via (binding-variant binding)))
                ((and via (library-binding-p binding) (not (library-has-p binding via)))
                 (return-from walk-path
                   (values nil nil (or trouble (list :unresolved i base)) base))))
          (case (binding-kind binding)
            (:module
             (let ((module (binding-key binding)))
               (when last
                 (return (values (if (and via (string/= via "std") (null (binding-variant binding)))
                                     ;; (what is named in it by this is asked the same)
                                     (make-binding :module module (binding-vis binding)
                                                   (binding-home binding) (binding-item binding)
                                                   via)
                                     binding)
                                 nil trouble base)))
               (setf base module)
               (incf i)))
            (:enum
             (let ((rest (nthcdr (1+ i) segs)))
               (if (and whole rest (null (cdr rest)))
                   (let ((variant (variant-binding binding (first rest))))
                     (incf i)
                     (if variant
                         (return (values variant nil trouble base))
                         (return (values nil nil (or trouble (list :unresolved i binding)) base))))
                   (return (values binding rest trouble base)))))
            (t (return (values binding (nthcdr (1+ i) segs) trouble base)))))))))

;;; What rustc calls each kind of thing when it says that one is private.

(defun kind-words (binding ns use)
  (let ((words (ecase (binding-kind binding)
                 (:fn "function")
                 (:const "constant")
                 (:static "static")
                 (:enum "enum")
                 (:trait "trait")
                 (:alias "type alias")
                 (:module "module")
                 (:variant "variant")
                 (:struct (let ((style (getf (cdr (binding-item binding)) :style)))
                            (cond ((eq ns :type) "struct")
                                  ((eq style :unit) "unit struct")
                                  ((eq style :tuple) "tuple struct")
                                  (t "struct")))))))
    (if use (format nil "~A import" words) words)))

(defun name-error-p (e)
  "Is the error E about what a name means, or who may write it? The others
are about what the program does with what its names mean."
  (member (compile-error-code e)
          '("E0404" "E0405" "E0424" "E0425" "E0426" "E0422" "E0432" "E0433" "E0531" "E0576" "E0603"
            "E0616" "E0624" "E0451")
          :test #'equal))

(defun consequence-p (e)
  "Is the error E one that may only be there because the compiler went on
after a mistake in a name? Nothing is said of those."
  (or (typep e 'quiet-failure)
      (and *tainted* (not (name-error-p e)))))

(defvar *dropped* nil
  "The first error of this compilation that nothing was said of: see
CONSEQUENCE-P. Something else must have been said, or this is.")

(defun call-containing-errors (thunk)
  (if (not (consp *move-errors*))
      (funcall thunk)
      (let ((*tainted* *tainted*))
        (handler-case (funcall thunk)
          (rust-compile-error (e)
            (cond ((compile-error-incomplete-p e) (error e))
                  ((consequence-p e) (unless *dropped* (setf *dropped* e)))
                  (t (keep-move-errors (list e)))))))))

(defmacro containing-errors (&body body)
  "Run BODY, which checks one thing of a program: a function, a constant.
What is wrong with it is kept, to be reported with what is wrong with the
rest (see REPORT-MOVE-ERRORS), and the compiler goes on to the next thing:
rustc, too, says what is wrong with each function of a program."
  `(call-containing-errors (lambda () ,@body)))

(defun coded-error (loc code fmt &rest args)
  "A mistake that the compiler can go on after, to be reported with the
others when it has gone over the whole program: see REPORT-MOVE-ERRORS."
  (when (type-fault-code-p code) (setf *type-faults* t))
  (keep-move-errors (list (loc-error loc (apply #'format nil fmt args) :code code))))

(defun report-private (segs n binding use ns)
  (coded-error (segment-loc segs n) "E0603" "~A `~A` is private"
               (kind-words binding (if (= n (1- (length segs))) ns :type) use)
               (nth n segs)))

(defun module-words (module)
  "MODULE as rustc names one: `crate::orchard::nursery`."
  (format nil "crate~{::~A~}" (module-path module)))

(defvar *path-use* :value
  "What the path being checked is used as, for what is said when it names
nothing: :FUNCTION when it is called, :VALUE, :TYPE, :STRUCT for one with
`{ ... }` after it, :TRAIT, and :TUPLE-PATTERN or :UNIT-PATTERN in a
pattern.")

(defun no-trait-code (name)
  "The number that rustc gives to `cannot find trait NAME in this scope`:
E0405, but for `Debug` and `Hash`, which are in sight with no `use` as derive
macros and as no traits. Something by the name was found then, and it is no
trait: E0404."
  (if (member name '("Debug" "Hash") :test #'string=) "E0404" "E0405"))

(defun no-trait-error-p (e)
  "Is the error E that a name is no trait that there is?"
  (and (member (compile-error-code e) '("E0404" "E0405") :test #'equal) t))

(defun unresolved-words (name where)
  "What rustc says of NAME, which is nothing that there is WHERE: the code
and the message."
  (ecase *path-use*
    (:function (values "E0425" (format nil "cannot find function `~A` ~A" name where)))
    ;; (`self`, where there is none, has a code of its own)
    (:value (values (if (string= name "self") "E0424" "E0425")
                    (format nil "cannot find value `~A` ~A" name where)))
    (:type (values "E0425" (format nil "cannot find type `~A` ~A" name where)))
    (:trait (values (no-trait-code name) (format nil "cannot find trait `~A` ~A" name where)))
    (:struct (values "E0422" (format nil "cannot find struct, variant or union type `~A` ~A" name where)))
    (:tuple-pattern
     (values "E0531" (format nil "cannot find tuple struct or tuple variant `~A` ~A" name where)))
    (:unit-pattern
     (values "E0531" (format nil "cannot find unit struct, unit variant or constant `~A` ~A" name where)))))

(defun report-unresolved (segs n base)
  "The Nth name of the path SEGS names nothing in BASE: say so as rustc does."
  (let ((name (nth n segs))
        (loc (segment-loc segs n))
        (last (= n (1- (length segs)))))
    (cond ((not last)
           ;; something to look further in was wanted
           (cond ((null base)
                  (coded-error loc "E0433" "cannot find ~:[module or crate~;type~] `~A` in this scope"
                               (upper-case-p (char name 0)) name))
                 ((and (= n 1) (string= (first segs) "crate"))
                  (coded-error loc "E0433" "cannot find `~A` in the crate root" name))
                 (t (coded-error loc "E0433" "cannot find `~A` in `~A`" name (nth (1- n) segs)))))
          (t
           (multiple-value-bind (code message)
               (unresolved-words name (cond ((null base) "in this scope")
                                            ((and (= n 1) (string= (first segs) "crate"))
                                             "in the crate root")
                                            ((and (module-p base) (null (module-parent base)))
                                             (format nil "in crate `~A`" (nth (1- n) segs)))
                                            ;; (by all of the path that was written to come to it)
                                            ((module-p base)
                                             (format nil "in module `~{~A~^::~}`" (subseq segs 0 n)))
                                            (t (format nil "in `~A`" (nth (1- n) segs)))))
             (coded-error loc code "~A" message))))))

(defun fold-path (segs ns)
  "SEGS, a path as it is written here, with the modules that it goes through
folded into its first name: `orchard::Tree::planted` is (\"orchard::Tree\"
\"planted\"), and so is `Tree::planted` where a `use` brought Tree in. The
first name is then the key of an item of the crate, which SCOPED knows for
one; a variant that was brought in by name is the path of its enum and its
own name. A path that starts with nothing of the crate's is left as it is:
it may be the standard library's. NS is what the last name is wanted as.

What may not be named from here is said (and the path is folded all the
same, so that only that is said of it); so is a name that a module was asked
for and has not got. The second value is true if the path could not be made
sense of, and that has been said."
  (let ((first (first segs)))
    (when (or (null segs)
              (folded-p first)
              (library-path-p segs)
              (string= first "Self")
              (assoc first *type-env* :test #'string=)
              (and (null (cdr segs)) (member first '("self" "crate" "super") :test #'string=)))
      (return-from fold-path segs))
    (multiple-value-bind (binding rest trouble)
        (walk-path segs (here) ns :frames (frames))
      (when trouble
        (ecase (first trouble)
          (:private (destructuring-bind (n binding use) (rest trouble)
                      (report-private segs n binding use ns)))
          (:too-many-supers
           (destructuring-bind (n module) (rest trouble)
             (coded-error (segment-loc segs n) "E0433" "too many leading `super` keywords within `~A`"
                          (module-words module)))
           (return-from fold-path (values segs t)))
          (:unresolved
           (destructuring-bind (n base) (rest trouble)
             ;; `::helper::turn`: outside the crate there are those that it
             ;; depends on and the standard library's, and no other
             (when (and (rooted-p segs) (zerop n) (null base) (not (library-root-p (first segs)))
                        (not (crate-binding (first segs))))
               (coded-error (segment-loc segs 0) (if (cdr segs) "E0433" "E0425")
                            "cannot find ~:[crate ~;~]`~A` in the list of imported crates"
                            (cdr segs) (first segs))
               (return-from fold-path (values segs t)))
             (cond ((or base (plusp n))
                    ;; `f64::sqrt(x)` after `use std::f64;`: what a module
                    ;; with the name of a type of the language has not got
                    ;; is looked for in the type
                    (when (and (= n 1) (module-p base) (primitive-type-name-p (first segs)))
                      (return-from fold-path segs))
                    (report-unresolved segs n base)
                    (return-from fold-path (values segs t)))
                   ;; The first name of several names nothing that is in
                   ;; sight. (One name alone is for whoever asked to say what
                   ;; was wanted: a type, a value, a function.)
                   ((and (cdr segs)
                         (not (primitive-type-name-p (first segs))))
                    (report-unresolved segs 0 nil)
                    (return-from fold-path (values segs t))))))))
      (cond ((null binding) segs)
            ;; Something that Rust's library has and that is not made here.
            ;; (A trait, where a trait is wanted, is for whoever asked: a
            ;; bound that nothing is made of may name it.)
            ((and (unsupported-binding-p binding)
                  (not (and (eq (binding-kind binding) :trait) (eq *path-use* :trait))))
             (say-unsupported (segment-loc segs (- (length segs) (length rest) 1))
                              (if (eq (binding-kind binding) :unsupported)
                                  (binding-key binding)
                                  binding))
             (values segs t))
            ;; something of the library's: by the path that it is declared at
            ((library-binding-p binding)
             (if (eq (binding-kind binding) :module)
                 segs
                 (library-path binding rest)))
            (t (ecase (binding-kind binding)
                 ((:fn :const :static :struct :enum :trait :alias)
                  (cons (marked (binding-key binding) (binding-crate binding)) rest))
                 (:variant
                  (list* (marked (binding-key binding) (binding-crate binding))
                         (binding-variant binding) rest))
                 (:module segs)
                 ;; a `use` that names nothing brought it in, which has been said
                 (:error (values segs t))))))))

(defun fold-value-path (segs &optional (use :value) (ns :value))
  "FOLD-PATH for a path in an expression or a pattern, used as USE (see
*PATH-USE*). If nothing can be made of the path, that has been said, and
whatever is being compiled is given up."
  (multiple-value-bind (folded failed) (let ((*path-use* use)) (fold-path segs ns))
    (when failed (quiet-failure))
    ;; `Self::Unit::of`, `G::Unit::TEN`, `Self::Unit { n: 1 }`: of a type that
    ;; is associated with one, which ASSOCIATED-TYPE-NAMED knows by both
    ;; their names. (Of an enum it is the variant that is meant, if it has one.)
    (if (and (eq folded segs) (cdr segs) (open-subject-p (first segs))
             (or (cddr segs)
                 (and (eq use :struct) (not (resolve-adt-path segs nil)))))
        (fold-associated-type segs)
        folded)))

(defun open-subject-p (name)
  "Is NAME, the first of a path, `Self` or a type parameter that is in scope?"
  (and (stringp name)
       (or (and (string= name "Self") *self-type* t)
           (and (assoc name *type-env* :test #'string=) t))))

(defun fold-associated-type (segs)
  "SEGS, `G::Unit::TEN`, with the associated type for its first name."
  (let ((name (format nil "~A::~A" (first segs) (second segs))))
    (when (cdddr segs)
      (coded-error (segment-loc segs 0) "E0223" "ambiguous associated type")
      (quiet-failure))
    (unless (associated-type-named name)
      ;; (rustc asks no trait of a `Self` that is a type of the program's own,
      ;; in an impl that is of no trait)
      (if (and (string= (first segs) "Self") (own-type-p *self-type*)
               (notany (lambda (entry) (eql (search "Self::" (car entry)) 0)) *type-env*))
          (coded-error (segment-loc segs 0) "E0223" "ambiguous associated type")
          (coded-error (segment-loc segs 1) "E0220" "associated type `~A` not found for `~A`"
                       (second segs) (first segs)))
      (quiet-failure))
    (cons name (cddr segs))))

(defvar *scope-around-constant* '()
  "In a `const { .. }`, the variables that are in scope around it, none of
which it may name.")

(defun unresolved-name (where segs use)
  "The path SEGS, which is one name or the standard library's, names nothing
that there is: an error, as rustc words it for a path used as USE."
  (let ((loc (or (segment-loc segs (1- (length segs))) (node-loc where)))
        (*path-use* use))
    (when (and (null (cdr segs))
               (find (car segs) *scope-around-constant* :key #'var-name :test #'equal))
      (error (loc-error loc "attempt to use a non-constant value in a constant" :code "E0435")))
    (multiple-value-bind (code message)
        (unresolved-words (car (last segs)) "in this scope")
      (error (loc-error loc message :code code)))))

(defun trait-path (segs)
  "What the path SEGS names here, where a trait is wanted. => (values OWN
NAME): OWN is the trait of this crate that it names; NAME, where it names
none, is the name that STD-TRAIT knows the library's by, `Display` for
`Shown` after `use std::fmt::Display as Shown;`. Both are NIL for a path that
names nothing. (Where a path is not gone on with in the library, NAME is the
last name that was written: it may be the library's.)"
  (multiple-value-bind (folded failed) (let ((*path-use* :trait)) (fold-path segs :type))
    (when failed (quiet-failure))
    (cond ((folded-p (first folded))
           (or (and (null (cdr folded)) (own-trait (first folded)))
               (let ((loc (segment-loc segs (1- (length segs)))))
                 (error (loc-error loc
                                   (format nil "expected a trait, found `~{~A~^::~}`" segs))))))
          ((library-path-p folded)
           (let ((binding (library-binding-at folded :type)))
             (if (and binding (eq (binding-kind binding) :trait))
                 (let ((trait (library-trait-at folded)))
                   (values nil (if trait (trait-known-as trait) (car (last folded)))))
                 (let ((loc (segment-loc segs (1- (length segs)))))
                   (error (loc-error loc
                                     (format nil "expected a trait, found `~{~A~^::~}`" segs)))))))
          (t (values nil nil)))))

(defun library-trait-name (segs)
  "The name by which the library declares the trait that the path SEGS names
here, if it names one of the library's and none of the crate's."
  (nth-value 1 (trait-path segs)))

(defun library-trait-at (path)
  "The trait that the library declares at PATH, one that FOLD-PATH made."
  (and (library-path-p path)
       (values (gethash (format nil "~{~A~^::~}" (rest path)) (crate-traits *std-crate*)))))

;;; ------------------------------------------------------------------
;;; Declaring the modules of a program

(defun child-module (parent name)
  "The module NAME of PARENT, made if it is not there."
  (let ((binding (gethash (cons :type name) (module-items parent))))
    (if (and binding (eq (binding-kind binding) :module))
        (binding-key binding)
        (let ((module (%make-module :name name :parent parent :crate (module-crate parent)
                                    :path (append (module-path parent) (list name)))))
          (setf (module-package module) (ensure-module-package module))
          module))))

(defun declare-module (item parent)
  "ITEM is `mod name { ... }`, written in PARENT: => the MODULE."
  (let* ((name (getf (cdr item) :name))
         (module (child-module parent name)))
    (set-table (module-items parent) (cons :type name)
               (make-binding :module module (normal-visibility (getf (cdr item) :pub) parent item)
                             parent item))
    ;; `#[core] pub mod clone;`, in the library's own text
    (setf (module-also module)
          (loop for crate in '("core" "alloc")
                when (attr-named (getf (cdr item) :attrs) crate) collect crate)
          (module-unsupported module)
          (or (module-unsupported parent) (unsupported-p item)))
    module))

(defun add-use (module use)
  "USE is written in MODULE. It takes the place of one that said the same."
  (let ((old (module-uses module)))
    (push (lambda () (setf (module-uses module) old)) *undo-log*)
    (setf (module-uses module)
          (cons use (remove-if (lambda (other)
                                 (and (same-name-p (use-decl-name other) (use-decl-name use))
                                      (equal (use-decl-segs other) (use-decl-segs use))
                                      (equal (use-decl-alias other) (use-decl-alias use))
                                      (eq (use-decl-glob other) (use-decl-glob use))))
                               old)))))

(defun use-decls (item module)
  "The USE-DECLs that the `use` ITEM, written in MODULE, is."
  (let ((vis (normal-visibility (getf (cdr item) :pub) module item)))
    (loop for (segs alias glob) in (getf (cdr item) :imports)
          collect (make-use-decl :segs segs :alias alias :glob glob
                                 :name (name-brought-in segs alias glob)
                                 :vis vis :home module :item item))))

(defun place-item (item module &optional frames)
  "ITEM is written in MODULE: note that, give it its key for a name, and
note the name in the module. FRAMES are the `use`s of the blocks it is in,
for an item that is inside a function. => the USE-DECLs that it is, for a
`use`."
  (let* ((plist (cdr item))
         (name (getf plist :name))
         (key (and name (item-key module name)))
         (vis (and (not (member (car item) '(:use :impl :extern-lisp)))
                   (normal-visibility (getf plist :pub) module item)))
         (uses '()))
    (flet ((bind (ns kind &optional (name name) (key key) (item item))
             (set-table (module-items module) (cons ns name)
                        (make-binding kind key vis module item))))
      (ecase (car item)
        (:fn (bind :value :fn))
        (:struct
         (bind :type :struct)
         ;; (a type of the library's whose values are Lisp's own is declared
         ;; for its name, and `struct Duration;` is no value called Duration)
         (unless (or (eq (getf plist :style) :named)
                     (attr-named (getf plist :attrs) "lisp"))
           (bind :value :struct))
         ;; who may name each field
         (dolist (field (getf plist :fields))
           (setf (third field) (normal-visibility (third field) module item))))
        (:enum (bind :type :enum))
        (:trait (bind :type :trait))
        (:type-alias (bind :type :alias))
        (:const (bind :value :const))
        (:static (bind :value :static))
        (:extern-lisp
         (dolist (f (getf plist :fns))
           (let* ((name (getf (cdr f) :name))
                  (key (item-key module name)))
             (bind :value :fn name key f)
             (setf (getf (cdr f) :name) key))))
        (:use (setf uses (use-decls item module))
         (dolist (use uses) (add-use module use)))
        (:impl nil)))
    (when name (setf (getf (cdr item) :name) key))
    (setf (cdr item) (list* :module module :frames frames (cdr item)))
    uses))

(defun item-module (item)
  "The module that ITEM is written in."
  (or (getf (cdr item) :module) (root-module)))

(defvar *item-in-hand* nil
  "The item of the program that the compiler is at work on, when it is at
work on one. Where the compiler itself goes wrong, this is what it says it
was compiling: see INTERNAL-ERROR in driver.lisp.")

(defun item-crate (item)
  "The crate that ITEM is written in: the one at hand, where the item does
not say."
  (let ((module (getf (cdr item) :module)))
    (if module (module-crate module) *crate*)))

(defmacro with-item-scope ((item) &body body)
  "Run BODY where names mean what they mean where ITEM is written, and what
is wrong is said of the text that it is written in."
  (let ((i (gensym "ITEM")))
    `(let* ((,i ,item)
            (*item-in-hand* ,i)
            (*crate* (item-crate ,i))
            (*module* (item-module ,i))
            (*block-uses* (getf (cdr ,i) :frames)))
       (with-source ((getf (cdr ,i) :source))
         ,@body))))

(defmacro do-items ((item items) &body body)
  "Run BODY for each of ITEMS, where names mean what they mean where the
item is written."
  `(dolist (,item ,items)
     (with-item-scope (,item)
       ,@body)))

(define-node-table *block-frames*
  "The statements of a block that has `use` declarations in it => those, as
a list of USE-DECLs. (The list of the statements stands for the block.)")

(defun use-statement-p (x)
  (and (consp x) (eq (car x) :item) (consp (cdr x)) (consp (second x)) (eq (car (second x)) :use)))

(defun statements-with-uses-p (x)
  "Is X the statements of a block, with a `use` among them?"
  (and (consp x) (consp (car x))
       (loop for tail on x
             while (consp tail)
               thereis (use-statement-p (car tail)))))

(defun block-frame (stmts module outer)
  "The `use`s among STMTS, the statements of a block in MODULE, where OUTER
are those of the blocks around it: a list of USE-DECLs, which is made once."
  (or (gethash stmts *block-frames*)
      (let* ((frame (loop for stmt in stmts
                          when (use-statement-p stmt)
                            append (loop for use in (use-decls (second stmt) module)
                                         do (setf (use-decl-vis use) nil)
                                         collect use)))
             (frames (cons frame outer)))
        (dolist (use frame) (setf (use-decl-frames use) frames))
        (setf (gethash stmts *block-frames*) frame))))

(defun block-uses (stmts)
  "*BLOCK-USES* for what is inside the block whose statements STMTS are."
  (let ((frame (and (statements-with-uses-p stmts)
                    (block-frame stmts (here) (frames)))))
    (if frame (cons frame (frames)) *block-uses*)))

(defun syntax-label (syn)
  "A name for what SYN says, the syntax of a type or of a trait: one that
tells it from what another says. Nothing reads it but Lisp: see OWN-NAME."
  (let ((text (with-output-to-string (out)
                (labels ((say (x)
                           (cond ((null x))
                                 ((stringp x) (write-string x out))
                                 ((symbolp x) (format out "~(~A~)" x))
                                 ((atom x) (princ x out))
                                 ((eq (car x) :t-path) ; a::Pair<u8, T> is a:Pair<u8,T>
                                  (format out "~{~A~^:~}" (second x))
                                  (when (consp (third x))
                                    (write-char #\< out)
                                    (loop for (arg . more) on (third x)
                                          do (say arg)
                                             (when more (write-char #\, out)))
                                    (write-char #\> out)))
                                 ((eq (car x) :t-ref)
                                  (write-string (if (second x) "&mut-" "&") out)
                                  (say (third x)))
                                 ((eq (car x) :t-ptr)
                                  (write-string (if (second x) "*mut-" "*const-") out)
                                  (say (third x)))
                                 (t
                                  (write-char #\[ out)
                                  (loop for tail = x then (cdr tail)
                                        while (consp tail)
                                        do (say (car tail))
                                           (when (cdr tail) (write-char #\, out))
                                        finally (say tail))
                                  (write-char #\] out)))))
                  (say syn)))))
    ;; (a key is cut at its last `::`: see KEY-NAME)
    (loop for at = (search "::" text)
          while at
          do (setf text (concatenate 'string (subseq text 0 at) (subseq text (1+ at)))))
    text))

(defun own-name (name path)
  "The name in its module of the item that a block declares as NAME, where
PATH names what the block is in, from the outside in: the function, and for a
method the impl or the trait before it. `LIMIT#Kettle.boil`, for the `LIMIT`
of `impl Kettle { fn boil(..) { const LIMIT .. } }`. Nothing can write such a
name, so it is no name of the module's; what a function declares is named the
same whenever the function is compiled, and not as another function's is."
  (format nil "~A#~{~A~^.~}" name path))

(defun same-declaration-p (a b)
  "Are A and B, two items as they were read, the same but for where they
were written? (An item says where its name is, after :AT.)"
  (cond ((and (consp a) (consp b))
         (if (and (eq (car a) :at) (eq (car b) :at) (consp (cdr a)) (consp (cdr b)))
             (same-declaration-p (cddr a) (cddr b))
             (and (same-declaration-p (car a) (car b))
                  (same-declaration-p (cdr a) (cdr b)))))
        (t (equal a b))))

(defun flatten-modules (items)
  "ITEMS are the items of a program, written in the crate itself. => all of
the items in them, with those of a module where the module was, and after
them the items that are inside functions and constants; each placed in the
module that it is in (see PLACE-ITEM), with its key for a name. The second value is the
`use` declarations among them, those of blocks too: USE-DECLs."
  (let ((flat '()) (nested '()) (uses '())
        ;; (module namespace name) => what was declared by that name, as it
        ;; was read, and whether that was inside a function
        (declared (make-hash-table :test 'equal))
        (modules nil)                   ; was a module declared?
        ;; (module . name) => true of a name that a block's item was given
        (given (make-hash-table :test 'equal)))
    ;; SOURCE is the text that an item is in, where that is the file of a
    ;; module (see READ-MODULE-FILES): the item is given it, as its :SOURCE.
    ;; PATH names what an item is inside, for OWN-NAME.
    (labels ((namespaces (item)
               (case (car item)
                 ((:fn :const :static) '(:value))
                 (:struct (if (eq (getf (cdr item) :style) :named) '(:type) '(:type :value)))
                 ((:enum :trait :type-alias) '(:type))))
             (blank-p (item)
               ;; `const _: () = ..;`, of which there may be many
               (and (eq (car item) :const) (equal (getf (cdr item) :name) "_")))
             (give (name module)
               ;; NAME for an item in MODULE, or NAME#2 and so on where that is given
               (let ((name (if (gethash (cons module name) given)
                               (loop for n from 2
                                     for next = (format nil "~A#~D" name n)
                                     unless (gethash (cons module next) given)
                                       return next)
                               name)))
                 (setf (gethash (cons module name) given) t)
                 name))
             (own-names (stmts module path)
               ;; STMTS may be the statements of a block. An item among them
               ;; is kept in the module around the block, as every item is
               ;; kept in a module: under a name of its own there (see
               ;; OWN-NAME), with a `use` in the block that brings it in by
               ;; the name that it was written with. So that name means the
               ;; item in the block, and outside the block whatever else it
               ;; means there, as in Rust.
               (let ((imports '()) (seen '()))
                 (loop for tail on stmts
                       while (consp tail)
                       do (let ((stmt (car tail)))
                            (when (and (consp stmt) (eq (car stmt) :item) (consp (cdr stmt))
                                       (consp (second stmt)))
                              (dolist (item (spliced-items (second stmt)))
                                (let ((name (getf (cdr item) :name))
                                      (spaces (namespaces item)))
                                  (when (and name spaces)
                                    (unless (blank-p item)
                                      (dolist (ns spaces)
                                        (when (member (cons ns name) seen :test #'equal)
                                          (rust-error item "the name `~A` is defined multiple times" name))
                                        (push (cons ns name) seen)))
                                    ;; (another block of the function may declare one too)
                                    (let ((own (give (own-name name path) module)))
                                      (unless (blank-p item)
                                        (push (list (list "self" own) name nil) imports))
                                      (setf (getf (cdr item) :name) own))))))))
                 (when imports
                   ;; (the `use` goes first, and the list is still the list that it was)
                   (setf (cdr stmts) (cons (car stmts) (cdr stmts))
                         (car stmts) (list :item (list :use :imports (nreverse imports) :pub nil))))))
             (one-thing (item module inside)
               ;; A module that a function declares is kept in the module
               ;; around the function, by the name that it was written with:
               ;; so what two such modules of one name declare may not have
               ;; one name, though Rust would tell the two apart. (Declared
               ;; twice alike, it is one thing.)
               (let ((name (getf (cdr item) :name))
                     (ns (first (namespaces item))))
                 (when (and name ns)
                   (let* ((key (list module ns name))
                          (before (gethash key declared)))
                     (when (and before
                                (or inside (cdr before))
                                (not (same-declaration-p (car before) item)))
                       (rust-error item "`~A` is declared more than once in this module, counting ~
                                         what the modules of its functions declare: here a module ~
                                         that a function declares is kept in the module around the ~
                                         function, where a name is one thing"
                                   name))
                     (setf (gethash key declared) (cons (copy-tree item) inside))))))
             (inside-of (x path)
               ;; PATH, and what X adds to it for what is inside X
               (case (car x)
                 ((:fn :trait :const :static) (append path (list (shown-name (getf (cdr x) :name)))))
                 (:impl (append path
                                (list (format nil "~A~@[~~~A~]"
                                              (syntax-label (getf (cdr x) :type))
                                              (and (getf (cdr x) :trait)
                                                   (syntax-label (getf (cdr x) :trait)))))))
                 (t path)))
             (add (item module frames inside source path)
               (cond ((eq (car item) :mod)
                      (cond ((not (getf (cdr item) :file)))
                            (inside
                             (keep-move-errors
                              (list (compile-error
                                     (car (node-loc item)) (cdr (node-loc item))
                                     "cannot declare a file module inside a block unless it has a path attribute"
                                     :notes '(("file modules are usually placed outside of blocks, at the top level of the file"))))))
                            (t
                             (rust-error item "`mod ~A;` is a module in a file of its own, which can ~
                                               only be found for a program that is in a file itself"
                                         (getf (cdr item) :name))))
                      (setf modules t)
                      (let ((child (declare-module item module))
                            (source (or (getf (cdr item) :source) source)))
                        (with-source (source)
                          (dolist (inner (getf (cdr item) :items))
                            (add inner child nil inside source nil)))))
                     ((and inside (eq (car item) :use))) ; of a block: see BLOCK-FRAME
                     (t
                      ;; (those of a block have been given theirs, and not
                      ;; those of a module that is in one)
                      (when (blank-p item)
                        (setf (getf (cdr item) :name) (give "_" module)))
                      (one-thing item module inside)
                      (setf uses (revappend (place-item item module frames) uses))
                      ;; (one from a file that is included has its own)
                      (setf source (or (getf (cdr item) :source) source))
                      (when source (setf (getf (cdr item) :source) source))
                      (if inside (push item nested) (push item flat))
                      (when (member (car item) '(:fn :impl :trait :const :static))
                        (walk item module frames source path)))))
             (walk (x module frames source path)
               (when (consp x)
                 (cond ((eq (car x) :item)
                        ;; (a `thread_local!` there stands for the statics in it)
                        (dolist (item (spliced-items (second x)))
                          (add item module frames t source path)))
                       (t
                        (let ((path (inside-of x path)))
                          ;; the statements of a block, among the parts of this:
                          ;; their `use`s hold for all of it
                          (loop for tail on x
                                while (consp tail)
                                do (when (and (consp (car tail)) (consp (caar tail)))
                                     (own-names (car tail) module path))
                                   (when (statements-with-uses-p (car tail))
                                     (let ((frame (block-frame (car tail) module frames)))
                                       (when source
                                         (dolist (use frame)
                                           (setf (getf (cdr (use-decl-item use)) :source) source)))
                                       (setf uses (revappend frame uses)
                                             frames (cons frame frames)))))
                          (loop for tail on x
                                while (consp tail)
                                do (walk (car tail) module frames source path))))))))
      (let ((root (root-module)))
        ;; (what a crate that others name has at its root is asked about from
        ;; them too, where the text at hand is another's)
        (let ((source (and (crate-called *crate*)
                           (list *source-text* *source-name* *line-offset*))))
          (dolist (item items) (add item root nil nil source nil)))))
    (when modules (link-module-packages *crate*))
    (values (append (nreverse flat) (nreverse nested)) (nreverse uses))))

;;; ------------------------------------------------------------------
;;; What is wrong with a `use`

(defun check-use (use)
  "Say what is wrong with USE, if it names nothing, or something that may
not be named from where it is."
  (let* ((segs (use-named-path use))
         (home (use-decl-home use))
         (frames (use-decl-frames use)))
    (unless (extern-use-p use)          ; (the parser saw to it: see PARSE-EXTERN-CRATE)
      (let ((found nil) (private nil) (said nil))
        ;; (a name may be a type and a value: a `use` is of whichever may be
        ;; named here, and one that may is all that it needs)
        (dolist (ns '(:type :value))
          (multiple-value-bind (binding rest trouble)
              (walk-path segs home ns :frames frames :seen (list use) :whole t)
            (when (and binding (null rest)
                       ;; (`path::*` is of a module or an enum)
                       (or (not (use-decl-glob use))
                           (member (binding-kind binding) '(:module :enum :unsupported :error))))
              (setf found t)
              (unless trouble
                (setf private nil)
                (return)))
            (ecase (first trouble)
              (:private
               (when (and binding (not private))
                 (setf private (cons ns (rest trouble)))))
              (:too-many-supers
               (unless said
                 (destructuring-bind (n module) (rest trouble)
                   (coded-error (segment-loc segs n) "E0433"
                                "too many leading `super` keywords within `~A`" (module-words module)))
                 (setf said t)))
              ((:unresolved nil) nil))))
        ;; (a macro is called by the name that its `use` gives it: see
        ;; BRING-MACROS-IN. Nothing else is called that because of it; and a
        ;; private module that has the macro's name is not what is named.)
        (when (and (not (use-decl-glob use))
                   (if (cdr segs)
                       (let ((*module-names* (reverse (module-path home)))) (macros-brought segs))
                       (macro-named-p (first segs))))
          (setf found t private nil))
        (when private
          (destructuring-bind (ns n binding by) private
            (report-private segs n binding by ns)
            (setf said t)))
        (unless found
          (setf (use-decl-failed use) t)
          (unless said
            ;; which name is the first that names nothing?
            (multiple-value-bind (binding rest trouble)
                (walk-path segs home :type :frames frames :seen (list use) :whole t)
              (let ((n (if (eq (first trouble) :unresolved) (second trouble) (1- (length segs)))))
                (cond
                  ;; `use yard::Spar::new;`: the path goes on through
                  ;; something that is no module, a struct or a variant, and
                  ;; it is unresolved as far as that
                  ((and binding rest (not (eq (first trouble) :unresolved)))
                   (let ((at (+ (- (length segs) (length rest) 1)
                                (if (and (eq (binding-kind binding) :enum)
                                         (variant-binding binding (first rest)))
                                    1
                                    0))))
                     (coded-error (segment-loc segs at) "E0432"
                                  "unresolved import `~{~A~^::~}`" (subseq segs 0 (1+ at)))))
                  ;; `use std::println;`: a macro of the library's is called
                  ;; by its name, with the `use` or without it
                  ((and (= n 1) (null (cddr segs)) (library-root-p (first segs))
                        (or (library-macro-p (second segs) (first segs))
                            (and (string= (second segs) "thread_local")
                                 (string= (first segs) "std")))))
                  ((module-macro-p (butlast segs) (car (last segs))))
                  ;; (said where the path begins, or the part of it that is
                  ;; inside the braces of a `use a::{b, c};`)
                  ((= n (1- (length segs)))
                   (coded-error (segment-loc segs (min n (use-leaf (use-decl-segs use)))) "E0432"
                                "unresolved import `~{~A~^::~}`" segs))
                  (t (coded-error (segment-loc segs n) "E0432"
                                  "unresolved import `~{~A~^::~}`" (subseq segs 0 (1+ n)))))))))))))

(defun macro-named-p (name)
  "Is NAME that of a macro_rules! macro, defined anywhere in what is being
compiled or left to the crate by what was compiled before?"
  (flet ((named (macros) (find name macros :key #'rmacro-name :test #'string=)))
    (and (or (named *macros-defined*)
             (named (crate-macros *crate*))
             (named (crate-macro-exports *crate*)))
         t)))

;;; ------------------------------------------------------------------
;;; Who may name a field, a method, a constant of a type

(defun adt-item (adt)
  "The item that declares the struct or enum ADT, or the definition that it
was made from."
  (get (or (first (adt-instance-of adt)) (adt-sym adt)) 'rust-item))

(defun library-struct-p (adt)
  "Is ADT one of the library's structs that are written in Rust, under
src/library/, or made from one?"
  (let ((definition (gethash (adt-name adt) *builtin-types*)))
    (and definition
         (eq (adt-sym definition) (or (first (adt-instance-of adt)) (adt-sym adt))))))

(defun field-private-p (adt name)
  "May the field NAME of the struct ADT not be named here?"
  (let ((item (adt-item adt)))
    (and item
         (eq (car item) :struct)
         (let ((field (find name (getf (cdr item) :fields) :key #'first :test #'string=)))
           (and field
                (if (library-struct-p adt)
                    ;; what the library does not show of a struct of its own,
                    ;; nobody else may name: the fields of a RangeInclusive
                    (and (null (third field)) (not (eq *crate* *std-crate*)))
                    (not (visible-p (third field) (item-module item) (here)))))))))

(defun constructor-private-p (adt)
  "May the tuple struct ADT not be made, or taken apart, by its name here?
Not where a field of it may not be named."
  (and (eq (adt-kind adt) :struct)
       (cl:some (lambda (field) (field-private-p adt (field-name field))) (adt-fields adt))))

(defun say-constructor-private (loc adt &optional pattern)
  "The tuple struct ADT may not be made at LOC by its name, or taken apart
there, in a PATTERN: say so, as rustc does of one of this crate's and of one
of another's."
  (cond ((eq (item-crate (adt-item adt)) *crate*)
         (coded-error loc "E0603" "tuple struct constructor `~A` is private" (adt-name adt)))
        (pattern
         (coded-error loc "E0532" "cannot match against a tuple struct which contains private fields"))
        (t (coded-error loc "E0423" "cannot initialize a tuple struct which contains private fields"))))

(defvar *privacy* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "Who may name a function or a constant of an inherent impl: the FSIG, GFN
or GVAR => (visibility . module), the module being the one the impl is in.")

(defun note-privacy (entry member)
  "ENTRY is what MEMBER, a function or a constant of an inherent impl that is
written here, declares."
  (setf (gethash entry *privacy*)
        (cons (normal-visibility (getf (cdr member) :pub) (here) member) (here))))

(defun private-p (entry)
  "May ENTRY, a function or a constant of an inherent impl, not be named here?"
  (let ((said (gethash entry *privacy*)))
    (and said
         (not (visible-p (car said) (cdr said) (here))))))

(defun name-loc (node)
  "Where the name is that NODE ends in: the method of a method call, the
field of a field access, the last name of a path; and of a struct, an enum or an
associated type, where it is named."
  (or (and (consp node)
           (case (car node)
             ((:method-call :field) (node-loc (cddr node)))
             ;; (the cons that holds the name, wherever it is among what the
             ;; item says of itself: see NAMED-ITEM)
             ((:struct :enum :assoc-type) (node-loc (cdr (member :name (cdr node)))))
             ((:path :struct-lit :p-path :p-tuple-struct :p-struct :t-path)
              (segment-loc (second node) (1- (length (second node)))))
             (:qpath (node-loc (cdddr node))) ; <Type as Trait>::name
             (:call (and (consp (second node)) (member (car (second node)) '(:path :qpath))
                         (name-loc (second node))))))
      (node-loc node)))

(defun check-member-privacy (entry node name)
  "ENTRY is the function or the constant NAME of an inherent impl, which NODE
names. Say so if it may not be named here."
  (when (private-p entry)
    (coded-error (name-loc node) "E0624" "~A `~A` is private"
                 (cond ((gvar-p entry) "associated constant")
                       ((if (gfn-p entry)
                            (fsig-self-kind (gfn-sig entry))
                            (fsig-self-kind entry))
                        "method")
                       (t "associated function"))
                 name)))

;;; ------------------------------------------------------------------
;;; A module is a package
;;;
;;; The symbols of what a module declares are in a package of its own, named
;;; after the crate's package and the module's path: RUST-USER.ORCHARD.NURSERY
;;; for `orchard::nursery`, when the crate is in RUST-USER. In the crate's own
;;; packages each module is known by its path alone, ORCHARD.NURSERY: that is
;;; a nickname local to them, where it is not the name of a package already.

(defvar *module-packages* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "The package of a module => the MODULE.")

(defun library-package-p (package)
  "Is PACKAGE that of the standard library, the crate `std`, or of one of
its modules? RUST.STD, and RUST.STD.OPS for `std::ops`."
  (and package
       (or (eq package (crate-package *std-crate*))
           (library-module-p (gethash package *module-packages*)))))

(defun module-nickname (module)
  (format nil "~{~A~^.~}" (mapcar #'lisp-name (module-path module))))

(defun crates-in-sight (&optional (crate *crate*))
  "CRATE, every crate that it depends on, those that these depend on among
them, and the standard library, which is last."
  (let ((found '()))
    (labels ((visit (crate)
               (unless (or (eq crate *std-crate*) (member crate found))
                 (push crate found)
                 (loop for (nil . other) in (crate-externs crate) do (visit other)))))
      (visit crate))
    (nreverse (cons *std-crate* found))))

(defun crate-modules (crate)
  "Every module of CRATE, the crate itself first."
  (let ((found '()))
    (labels ((walk (module)
               (push module found)
               (let ((children '()))
                 (loop for binding being the hash-values of (module-items module)
                       do (when (and (eq (binding-kind binding) :module)
                                     (eq (module-parent (binding-key binding)) module))
                            (pushnew (binding-key binding) children)))
                 (dolist (child (sort children #'string< :key #'module-name))
                   (walk child)))))
      (walk (root-module crate)))
    (nreverse found)))

(defparameter *most-local-nicknames* 511
  "How many nicknames SBCL can look up in one package. It takes one more than
that, and from then on fails to find any.")

(defun add-local-nickname (nickname package in)
  "Have NICKNAME mean PACKAGE to what is read in the package IN, if there is
room, unless it means something there already: another package's nickname
there, or a package that is called that everywhere."
  (let ((there (sb-ext:package-local-nicknames in)))
    (unless (or (>= (length there) *most-local-nicknames*)
                (assoc nickname there :test #'string=)
                ;; (asked where no nickname is local)
                (let ((*package* (find-package :keyword))) (find-package nickname)))
      (ignore-errors (sb-ext:add-package-local-nickname nickname package in)))))

(defun ensure-module-package (module)
  "The package for MODULE, which is new: made if it is not there."
  (let* ((root (crate-package (module-crate module)))
         (package (let ((name (module-package-name root (module-path module))))
                    (or (find-package name)
                        (make-package name :use (package-use-list root))))))
    (setf (gethash package *module-packages*) module)
    package))

(defun link-module-packages (crate)
  "Have the package of each module of CRATE known by the module's path in the
packages of the crate. This is seen to whenever modules are declared, and not
only when their packages are made: a DEFPACKAGE that is evaluated again, as it
is when its file is compiled again, takes a package's local nicknames away."
  ;; They are the same for all of these, and each that is added has SBCL write
  ;; the package's whole table again. So that is done once, and the others that
  ;; had what the first had before are given the table that it has now: of a
  ;; crate with a thousand modules it took minutes. Where there are too many,
  ;; it is the modules nearest to the crate that are known.
  (let* ((modules (stable-sort (remove nil (crate-modules crate) :key #'module-package) #'<
                               :key (lambda (module) (length (module-path module)))))
         (done '()))                    ; (the table before . a package that had it)
    (dolist (package (remove-duplicates (mapcar #'module-package modules)))
      (let* ((before (sb-impl::package-%local-nicknames package))
             (like (assoc before done)))
        (cond (like (setf (sb-impl::package-%local-nicknames package)
                          (sb-impl::package-%local-nicknames (cdr like))))
              (t (dolist (module modules)
                   (when (module-path module)
                     (add-local-nickname (module-nickname module) (module-package module) package)))
                 (push (cons before package) done)))))))

(defvar *shown-public* '()
  "Symbols to show as exported from a module's package, though they are not:
those that the code being printed would have exported, had it been kept.")

(defun module-symbol-prefix (symbol)
  "What comes before the name of SYMBOL where Lisp code is shown, if it is in
the package of a module: `quarry:` for what the package exports, and
`quarry::` for the rest. That is how it is read in the crate's own package."
  (let ((module (and (symbol-package symbol)
                     (gethash (symbol-package symbol) *module-packages*))))
    (and module
         (format nil "~(~A~)~:[::~;:~]"
                 ;; (a module of the library's is no module of the crate's, and
                 ;; is read by the whole name of its package: `rust.std.ops:`)
                 (if (library-module-p module)
                     (package-name (symbol-package symbol))
                     (module-nickname module))
                 (or (eq (nth-value 1 (find-symbol (symbol-name symbol) (symbol-package symbol)))
                         :external)
                     (member symbol *shown-public*))))))

;;; ------------------------------------------------------------------
;;; `pub` is `export`
;;;
;;; The package of a module exports the symbols of what is `pub` in the
;;; module, and no others: a function's, a constant's, a struct's with its
;;; predicate and the accessors of its `pub` fields (and its constructor, if
;;; they all are), an enum's with those of its variants, a trait's with its
;;; generic functions, and those of the `pub` functions and constants of
;;; their impls. `pub(crate)` and the like are for the crate, which Lisp code
;;; in another package is not. What a `pub use` names is imported and exported
;;; again: the same symbol, in another package. The crate's own package is
;;; left alone: it may be anyone's.

(defun function-symbols (entry)
  "The Lisp functions that ENTRY is, an FSIG or a GFN: its own, or those made
from it so far; and the one that Lisp calls it by whatever the types, if it
has one: see LATE-NAME."
  (typecase entry
    (fsig (and (fsig-sym entry) (not (eq (fsig-kind entry) :extern))
               (if (fsig-late entry)
                   (list (fsig-late entry) (fsig-sym entry))
                   (list (fsig-sym entry)))))
    (gfn (append (and (gfn-late entry) (list (gfn-late entry)))
                 (loop for made being the hash-values of (gfn-instances entry)
                       for sig = (if (consp made) (car made) made)
                       when (and (fsig-p sig) (fsig-sym sig))
                         collect (fsig-sym sig))))))

(defun adt-public-symbols (adt)
  "The symbols of the struct or enum ADT that whoever may name it may use."
  (let ((item (adt-item adt))
        (symbols (list (adt-sym adt))))
    (labels ((out (sym) (when (and sym (symbolp sym)) (pushnew sym symbols)))
             (public-field-p (field)
               (or (null item)
                   (not (eq (car item) :struct))
                   (eq (third (find (field-name field) (getf (cdr item) :fields)
                                    :key #'first :test #'string=))
                       :pub)))
             (record (fields ctor rust-name all-public)
               (dolist (field fields)
                 (when (or all-public (public-field-p field)) (out (field-accessor field))))
               (when (and ctor (or all-public (every #'public-field-p fields)))
                 (out (constructor-name ctor rust-name)))))
      (unless (adt-params adt)          ; (a generic definition is no Lisp type itself)
        (ecase (adt-kind adt)
          (:struct
           (unless (number-field adt)
             (out (predicate-name (adt-sym adt) (adt-name adt))))
           (record (adt-fields adt) (adt-ctor adt) (adt-name adt) nil))
          (:enum
           ;; what a variant has is as public as the enum
           (dolist (variant (adt-variants adt))
             (when (variant-sym variant)
               (out (variant-sym variant))
               (record (variant-fields variant) (variant-ctor variant)
                       (variant-path adt variant) t))))))
      ;; the `pub` functions and constants of its impls
      (let ((def (if (adt-instance-of adt) (get (first (adt-instance-of adt)) 'adt) adt)))
        (when def
          (loop for entries being the hash-values of (adt-methods def)
                do (dolist (entry (if (listp entries) entries (list entries)))
                     (when (eq (car (gethash entry *privacy*)) :pub)
                       (mapc #'out (function-symbols entry)))))
          (loop for gvars being the hash-values of (adt-consts def)
                do (dolist (gvar gvars)
                     (when (eq (car (gethash gvar *privacy*)) :pub)
                       (mapc #'out (mapcar #'gvar-sym (constants-of gvar)))))))))
    (nreverse symbols)))

(defun binding-symbols (binding crate)
  "The Lisp symbols of what BINDING is of, an item of CRATE."
  (let ((key (binding-key binding)))
    (case (binding-kind binding)
      (:fn (function-symbols (gethash key (crate-fns crate))))
      ((:const :static)
       (let ((gvar (gethash key (crate-globals crate))))
         (and gvar (list (gvar-sym gvar)))))
      ((:struct :enum)
       (let ((adt (gethash key (crate-types crate))))
         (and adt
              (append (adt-public-symbols adt)
                      (loop for made in (adt-instances adt)
                            append (adt-public-symbols made))))))
      (:trait
       (let ((trait (gethash key (crate-traits crate))))
         (and trait
              (cons (trait-sym trait)
                    (loop for tm being the hash-values of (trait-methods trait)
                          when (tmethod-late tm)
                            collect (tmethod-late tm)))))))))

(defun module-public-symbols (module)
  "The symbols that the package of MODULE is to export. Two values: those of
what is `pub` in the module, and those of what a `pub use` in it hands on."
  (let ((crate (module-crate module)) (own '()) (handed '()))
    (loop for binding being the hash-values of (module-items module)
          do (when (eq (binding-vis binding) :pub)
               (dolist (sym (binding-symbols binding crate)) (pushnew sym own))))
    (dolist (use (module-uses module))
      (when (and (eq (use-decl-vis use) :pub) (not (use-decl-failed use)))
        (flet ((hand-on (binding)
                 (when (and binding (own-kind-p (binding-kind binding))
                            (eq (binding-crate binding) crate))
                   (dolist (sym (binding-symbols binding crate))
                     (unless (member sym own) (pushnew sym handed))))))
          (cond ((use-decl-glob use)
                 ;; `pub use path::*`: whatever is `pub` there
                 (let ((target (walk-path (use-decl-segs use) module :type :seen (list use) :whole t)))
                   (when (and target (eq (binding-kind target) :module))
                     (loop for binding being the hash-values of (module-items (binding-key target))
                           do (when (eq (binding-vis binding) :pub) (hand-on binding))))))
                ;; (under another name it would be another symbol)
                ((null (use-decl-alias use))
                 (dolist (ns '(:type :value))
                   (hand-on (use-target use ns))))))))
    (values own handed)))

(defun exporting-modules (crate)
  "The modules of CRATE whose packages export what is `pub` in them: all but
the outermost of a program, whose package is the user's own."
  (if (crate-called crate) (crate-modules crate) (rest (crate-modules crate))))

(defun public-symbols (crate)
  "Every symbol that a package of a module of CRATE is to export."
  (let ((*crate* crate))
    (loop for module in (exporting-modules crate)
          append (multiple-value-bind (own handed) (module-public-symbols module)
                   (append own handed)))))

(defun public-symbols-in-sight ()
  "Every symbol that a package of a module is to export, of the crate that
is being compiled, of those it depends on and of the library: a program that makes a `Range<usize>`
makes RUST.STD.OPS:MAKE-RANGE<USIZE>, since `Range` is `pub` in `std::ops`."
  (loop for crate in (crates-in-sight) append (public-symbols crate)))

(defun sync-exports-in-sight (crate)
  "SYNC-MODULE-EXPORTS, of CRATE and of the crates that it may name, whose
modules have what a program made of their generic types."
  (mapc #'sync-module-exports (crates-in-sight crate)))

(defun sync-module-exports (crate)
  "Have the package of each module of CRATE export what MODULE-PUBLIC-SYMBOLS
says, and nothing else."
  (let ((*crate* crate))
    (dolist (module (exporting-modules crate))
      (let ((package (module-package module))
            (wanted '()))
        (multiple-value-bind (own handed) (module-public-symbols module)
          (dolist (sym own)
            (when (eq (find-symbol (symbol-name sym) package) sym)
              (push sym wanted)))
          (dolist (sym handed)
            (multiple-value-bind (there status) (find-symbol (symbol-name sym) package)
              (cond ((eq there sym) (push sym wanted))
                    ;; a name that the module has for something of its own
                    ;; stays that
                    ((and (member status '(:internal :external))
                          (or (name-holder there :function crate)
                              (name-holder there :type crate))))
                    (t (shadowing-import sym package)
                       (push sym wanted))))))
        (do-external-symbols (sym package)
          (unless (member sym wanted) (unexport sym package)))
        (export wanted package)))))

(defun symbol-key-name (sym)
  "The name of SYM as part of another Lisp name: its own, with the path of
its module in front where it is the symbol of something in a module. Two
modules may each have a `Label`. What the library declares is known by its
name alone: `impl Add for Cube` has CUBE.ADD.ADD, and no two of the
library's traits, or of its structs, have one name (see DECLARE-LIBRARY)."
  (let ((module (and (symbol-package sym) (gethash (symbol-package sym) *module-packages*))))
    (if (and module (not (library-module-p module)))
        (format nil "~A.~A" (module-nickname module) (symbol-name sym))
        (symbol-name sym))))
