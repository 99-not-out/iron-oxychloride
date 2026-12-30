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
  (uses '()))                           ; its `use` declarations: USE-DECLs, the latest first

(defmethod print-object ((module module) stream)
  (print-unreadable-object (module stream :type t)
    (format stream "~:[crate~;~:*~{~A~^::~}~]" (module-path module))))

;;; What a name stands for. KIND is :FN, :CONST, :STATIC, :STRUCT, :ENUM,
;;; :TRAIT, :ALIAS or :MODULE for something declared in the crate, and KEY is
;;; then its name in the crate's tables (for a module, the MODULE). A :VARIANT
;;; is a variant of the enum whose key KEY is. A :LIBRARY is something of the
;;; standard library, and KEY is its path there, a list. An :ERROR is what a
;;; `use` that names nothing brought in.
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

(defun key-name (key)
  "The name that the key KEY ends with: what the item is called in its
module, which is what Lisp calls it after. For an item that a block declares
that is the name it was written with, a `#`, and what the block is in: see
OWN-NAME."
  (let ((cut (and (stringp key) (search "::" key :from-end t))))
    (if cut (subseq key (+ cut 2)) key)))

(defun shown-name (key)
  "A key as an error message or a `{:?}` shows it: the name alone, as it was
written."
  (let* ((name (key-name key))
         (mark (and (stringp name) (position #\# name))))
    (if mark (subseq name 0 mark) name)))

(defun folded-p (name)
  "Is NAME, the first name of a path, a key that FOLD-PATH put there?"
  (and (stringp name) (search "::" name) t))

(defun marked (key)
  "KEY as the first name of a folded path. An item of the crate itself has a
key with no `::` in it, which is what a name that was merely written looks
like: so it is given one in front."
  (if (search "::" key) key (concatenate 'string "::" key)))

(defun unmarked (name)
  (if (and (> (length name) 2) (string= "::" name :end2 2)) (subseq name 2) name))

(defun written-path (segs)
  "A path that FOLD-PATH may have folded, for saying in a message."
  (if (and segs (folded-p (first segs)))
      (cons (unmarked (first segs)) (rest segs))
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

(defun use-name (use)
  "The name that USE brings in; NIL for a `*`, and for `as _`."
  (let ((segs (use-decl-segs use)))
    (cond ((use-decl-glob use) nil)
          ((use-decl-alias use) (and (string/= (use-decl-alias use) "_") (use-decl-alias use)))
          ((string= (car (last segs)) "self") (car (last segs 2)))
          (t (car (last segs))))))

(defun use-named-path (use)
  "The path that USE names: `a::b::{self}` names `a::b`."
  (let ((segs (use-decl-segs use)))
    (if (and (cdr segs) (string= (car (last segs)) "self")) (butlast segs) segs)))

(defun library-root-p (name)
  (member name '("std" "core" "alloc") :test #'string=))

(defun module-member (module name ns &optional seen)
  "What MODULE::NAME is, as a NS (:TYPE or :VALUE): what is declared in
MODULE by that name, or what a `use` in it brings in. => the BINDING, and the
USE-DECL if it came by one. Nothing is asked about who may name it."
  (let ((own (gethash (cons ns name) (module-items module))))
    (if own
        (values own nil)
        (uses-lookup (module-uses module) name ns seen))))

(defun uses-lookup (uses name ns &optional seen)
  "What NAME means by the `use` declarations USES: one that names it comes
before one that brings it in with a `*`."
  (dolist (use uses)
    (when (equal (use-name use) name)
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
      (multiple-value-bind (binding rest)
          (walk-path segs (use-decl-home use) ns :frames (use-decl-frames use)
                                                 :seen (cons use seen) :whole t)
        (and binding
             (null rest)
             ;; `use a::b::{self}` is of the module or the type b, and not of
             ;; a function or a constant that is called b too
             (or (eq segs (use-decl-segs use))
                 (eq ns :type)
                 (eq (binding-kind binding) :library))
             binding)))))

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
                    binding)))
            (:enum (variant-binding target name))))))))

(defun scope-lookup (name ns)
  "What NAME, written here, means as a NS: => the BINDING, or NIL when it is
nothing that the crate declares or that a `use` brought in."
  (dolist (frame (frames))
    (multiple-value-bind (binding use) (uses-lookup frame name ns)
      (when binding (return-from scope-lookup (values binding use)))))
  (module-member (here) name ns))

(defun own-kind-p (kind)
  (member kind '(:fn :const :static :struct :enum :trait :alias)))

(defun scoped (name ns)
  "The key of the item of this crate that NAME means, written here, as a NS:
the name to look up in the crate's tables. NIL if it means none of them. A
name that FOLD-PATH has seen to already is the key that it says."
  (cond ((null name) nil)
        ((folded-p name) (unmarked name))
        (t (let ((binding (scope-lookup name ns)))
             (and binding (own-kind-p (binding-kind binding)) (binding-key binding))))))

(defun binding-at (key ns)
  "The BINDING of the item of this crate whose key is KEY, as a NS."
  (let ((module (root-module)) (start 0))
    (loop
      (let ((cut (search "::" key :start2 start)))
        (when (null cut)
          (return (values (gethash (cons ns (subseq key start)) (module-items module)))))
        (let ((binding (gethash (cons :type (subseq key start cut)) (module-items module))))
          (unless (and binding (eq (binding-kind binding) :module))
            (return nil))
          (setf module (binding-key binding)
                start (+ cut 2)))))))

;;; The crate's tables, by what a name means here.

(defun own-type (name)
  (let ((key (scoped name :type)))
    (and key (values (gethash key (crate-types *crate*))))))

(defun own-fn (name)
  (let ((key (scoped name :value)))
    (and key (values (gethash key (crate-fns *crate*))))))

(defun own-global (name)
  (let ((key (scoped name :value)))
    (and key (values (gethash key (crate-globals *crate*))))))

(defun own-alias (name)
  (let ((key (scoped name :type)))
    (and key (values (gethash key (crate-aliases *crate*))))))

(defun own-trait (name)
  (let ((key (scoped name :type)))
    (and key (values (gethash key (crate-traits *crate*))))))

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
         (first (first segs)))
    (cond ((string= first "crate") (setf base (root-module (module-crate home)) i 1))
          ((string= first "self") (when (> n 1) (setf base home i 1)))
          ((string= first "super") (setf base home)))
    ;; `super::super::x`, and `self::super::x`, which is `super::x`
    (when (and base (not (string= first "crate")))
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
        (multiple-value-bind (binding use)
            (cond (base (module-member base name wanted seen))
                  ;; `::core::cmp::max` starts outside the crate, where
                  ;; nothing of the program's is
                  ((rooted-p segs) nil)
                  (t (or (dolist (frame frames)
                           (multiple-value-bind (binding use) (uses-lookup frame name wanted seen)
                             (when binding (return (values binding use)))))
                         (module-member home name wanted seen))))
          (unless binding
            ;; a path of the standard library, written out: `std::mem::swap`
            (when (and (null base) (zerop i) (library-root-p name) (not last))
              (return-from walk-path
                (values (make-binding :library (copy-list segs) :pub home) nil trouble nil)))
            (return-from walk-path
              (values nil nil (or trouble (list :unresolved i base)) base)))
          ;; may it be named from here? (What is in scope may: the `use` that
          ;; brought it in was asked.)
          (when (and base (not trouble))
            (unless (if use
                        (visible-p (use-decl-vis use) (use-decl-home use) home)
                        (visible-p (binding-vis binding) (binding-home binding) home))
              (setf trouble (list :private i binding use))))
          (case (binding-kind binding)
            (:module
             (when last (return (values binding nil trouble base)))
             (setf base (binding-key binding))
             (incf i))
            (:library
             ;; `use std::collections; ... collections::HashMap`
             (return (values (make-binding :library
                                           (append (binding-key binding) (nthcdr (1+ i) segs))
                                           :pub home)
                             nil trouble base)))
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
                 (:library "struct")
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
          '("E0405" "E0424" "E0425" "E0426" "E0422" "E0432" "E0433" "E0531" "E0576" "E0603" "E0616"
            "E0624" "E0451")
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

(defun unresolved-words (name where)
  "What rustc says of NAME, which is nothing that there is WHERE: the code
and the message."
  (ecase *path-use*
    (:function (values "E0425" (format nil "cannot find function `~A` ~A" name where)))
    ;; (`self`, where there is none, has a code of its own)
    (:value (values (if (string= name "self") "E0424" "E0425")
                    (format nil "cannot find value `~A` ~A" name where)))
    (:type (values "E0425" (format nil "cannot find type `~A` ~A" name where)))
    (:trait (values "E0405" (format nil "cannot find trait `~A` ~A" name where)))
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
                                            ((module-p base) (format nil "in module `~A`" (nth (1- n) segs)))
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
              (string= first "Self")
              (assoc first *type-env* :test #'string=)
              (and (null (cdr segs)) (member first '("self" "crate" "super") :test #'string=)))
      (return-from fold-path segs))
    (multiple-value-bind (binding rest trouble base)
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
             ;; `::helper::turn`: outside the crate there are the standard
             ;; library's crates, and no other
             (when (and (rooted-p segs) (zerop n) (null base) (not (library-root-p (first segs))))
               (coded-error (segment-loc segs 0) (if (cdr segs) "E0433" "E0425")
                            "cannot find ~:[crate ~;~]`~A` in the list of imported crates"
                            (cdr segs) (first segs))
               (return-from fold-path (values segs t)))
             ;; with no module named, the name may yet be the standard library's
             (when (or base (plusp n))
               (report-unresolved segs n base)
               (return-from fold-path (values segs t)))))))
      (cond ((null binding) segs)
            (t (ecase (binding-kind binding)
                 ((:fn :const :static :struct :enum :trait :alias)
                  (cons (marked (binding-key binding)) rest))
                 (:variant
                  (list* (marked (binding-key binding)) (binding-variant binding) rest))
                 ;; what a `use` of the standard library brought in is looked
                 ;; for as it always was: see LIBRARY-IMPORT. One that a module
                 ;; hands on is the library's path.
                 (:library (if base (append (binding-key binding) rest) segs))
                 (:module segs)
                 ;; a `use` that names nothing brought it in, which has been said
                 (:error (values segs t))))))))

(defun fold-value-path (segs &optional (use :value) (ns :value))
  "FOLD-PATH for a path in an expression or a pattern, used as USE (see
*PATH-USE*). If nothing can be made of the path, that has been said, and
whatever is being compiled is given up."
  (multiple-value-bind (folded failed) (let ((*path-use* use)) (fold-path segs ns))
    (when failed (quiet-failure))
    folded))

(defun unresolved-name (where segs use)
  "The path SEGS, which is one name or the standard library's, names nothing
that there is: an error, as rustc words it for a path used as USE."
  (let ((loc (or (segment-loc segs (1- (length segs))) (node-loc where)))
        (*path-use* use))
    (multiple-value-bind (code message)
        (unresolved-words (car (last segs)) "in this scope")
      (error (loc-error loc message :code code)))))

(defun own-trait-at (segs)
  "The trait of this crate that the path SEGS names here: NIL for a path
that names nothing of the crate's, which may be the standard library's."
  (multiple-value-bind (folded failed) (let ((*path-use* :trait)) (fold-path segs :type))
    (when failed (quiet-failure))
    (and (folded-p (first folded))
         (or (and (null (cdr folded)) (own-trait (first folded)))
             (let ((loc (segment-loc segs (1- (length segs)))))
               (error (loc-error loc
                                     (format nil "expected a trait, found `~{~A~^::~}`" segs))))))))

;;; ------------------------------------------------------------------
;;; What `use` brought in from the standard library

(defun library-import (name)
  "The path in the standard library that NAME, written here, was brought in
as by a `use`: (\"std\" \"mem\" \"swap\") for `exchange`, after `use
std::mem::swap as exchange;`."
  (dolist (ns '(:type :value))
    (let ((binding (scope-lookup name ns)))
      (when binding
        (return (and (eq (binding-kind binding) :library) (binding-key binding)))))))

(defun library-globs ()
  "The modules of the standard library that a `use path::*` brought in here."
  (let ((found '()) (seen '()))
    (labels ((look (uses)
               (dolist (use uses)
                 (when (and (use-decl-glob use) (not (member use seen)))
                   (push use seen)
                   (let ((target (walk-path (use-decl-segs use) (use-decl-home use) :type
                                            :frames (use-decl-frames use) :seen (list use) :whole t)))
                     (when target
                       (case (binding-kind target)
                         (:library (pushnew (binding-key target) found :test #'equal))
                         ;; `use super::*` brings what the module above brought in
                         (:module (look (module-uses (binding-key target)))))))))))
      (mapc #'look (frames))
      (look (module-uses (here))))
    (nreverse found)))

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
    (link-module-package module)
    module))

(defun add-use (module use)
  "USE is written in MODULE. It takes the place of one that said the same."
  (let ((old (module-uses module)))
    (push (lambda () (setf (module-uses module) old)) *undo-log*)
    (setf (module-uses module)
          (cons use (remove-if (lambda (other)
                                 (and (equal (use-decl-segs other) (use-decl-segs use))
                                      (equal (use-decl-alias other) (use-decl-alias use))
                                      (eq (use-decl-glob other) (use-decl-glob use))))
                               old)))))

(defun use-decls (item module)
  "The USE-DECLs that the `use` ITEM, written in MODULE, is."
  (let ((vis (normal-visibility (getf (cdr item) :pub) module item)))
    (loop for (segs alias glob) in (getf (cdr item) :imports)
          collect (make-use-decl :segs segs :alias alias :glob glob :vis vis :home module :item item))))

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
         (unless (eq (getf plist :style) :named) (bind :value :struct))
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

(defmacro with-item-scope ((item) &body body)
  "Run BODY where names mean what they mean where ITEM is written, and what
is wrong is said of the text that it is written in."
  (let ((i (gensym "ITEM")))
    `(let* ((,i ,item)
            (*item-in-hand* ,i)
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
them the items that are inside functions; each placed in the module that it
is in (see PLACE-ITEM), with its key for a name. The second value is the
`use` declarations among them, those of blocks too: USE-DECLs."
  (let ((flat '()) (nested '()) (uses '())
        ;; (module namespace name) => what was declared by that name, as it
        ;; was read, and whether that was inside a function
        (declared (make-hash-table :test 'equal))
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
                                    (dolist (ns spaces)
                                      (when (member (cons ns name) seen :test #'equal)
                                        (rust-error item "the name `~A` is defined multiple times" name))
                                      (push (cons ns name) seen))
                                    (let* ((own (own-name name path))
                                           ;; (another block of the function may declare one too)
                                           (own (if (gethash (cons module own) given)
                                                    (loop for n from 2
                                                          for next = (format nil "~A#~D" own n)
                                                          unless (gethash (cons module next) given)
                                                            return next)
                                                    own)))
                                      (setf (gethash (cons module own) given) t
                                            (getf (cdr item) :name) own)
                                      (push (list (list "self" own) name nil) imports))))))))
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
                 (:fn (append path (list (shown-name (getf (cdr x) :name)))))
                 (:trait (append path (list (shown-name (getf (cdr x) :name)))))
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
                      (let ((child (declare-module item module))
                            (source (or (getf (cdr item) :source) source)))
                        (with-source (source)
                          (dolist (inner (getf (cdr item) :items))
                            (add inner child nil inside source nil)))))
                     ((and inside (eq (car item) :use))) ; of a block: see BLOCK-FRAME
                     (t
                      (one-thing item module inside)
                      (setf uses (append uses (place-item item module frames)))
                      (when source (setf (getf (cdr item) :source) source))
                      (if inside (push item nested) (push item flat))
                      (when (member (car item) '(:fn :impl :trait))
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
                                       (setf uses (append uses frame)
                                             frames (cons frame frames)))))
                          (loop for tail on x
                                while (consp tail)
                                do (walk (car tail) module frames source path))))))))
      (let ((root (root-module)))
        (dolist (item items) (add item root nil nil nil nil))))
    (values (append (nreverse flat) (nreverse nested)) uses)))

;;; ------------------------------------------------------------------
;;; What is wrong with a `use`

(defun check-use (use)
  "Say what is wrong with USE, if it names nothing, or something that may
not be named from where it is."
  (let* ((segs (use-named-path use))
         (home (use-decl-home use))
         (frames (use-decl-frames use)))
    (unless (and (library-root-p (first segs))
                 (not (gethash (cons :type (first segs)) (module-items home))))
      (let ((found nil) (said nil))
        (dolist (ns '(:type :value))
          (multiple-value-bind (binding rest trouble)
              (walk-path segs home ns :frames frames :seen (list use) :whole t)
            (when (and binding (null rest)
                       ;; (`path::*` is of a module or an enum)
                       (or (not (use-decl-glob use))
                           (member (binding-kind binding) '(:module :enum :library :error))))
              (setf found t))
            (when (and trouble (not said))
              (ecase (first trouble)
                (:private
                 (when binding
                   (destructuring-bind (n binding by) (rest trouble)
                     (report-private segs n binding by ns)
                     (setf said t))))
                (:too-many-supers
                 (destructuring-bind (n module) (rest trouble)
                   (coded-error (segment-loc segs n) "E0433"
                                "too many leading `super` keywords within `~A`" (module-words module)))
                 (setf said t))
                (:unresolved nil)))))
        (unless found
          (setf (use-decl-failed use) t)
          (unless said
            ;; which name is the first that names nothing?
            (multiple-value-bind (binding rest trouble)
                (walk-path segs home :type :frames frames :seen (list use) :whole t)
              (declare (ignore binding rest))
              (let ((n (if (eq (first trouble) :unresolved) (second trouble) (1- (length segs)))))
                (cond
                  ;; a macro, which a `use` makes an item of in Rust: and here
                  ;; a macro is no item
                  ((and (= n (1- (length segs))) (macro-named-p (car (last segs))))
                   (coded-error (segment-loc segs n) nil
                                "`use` of the macro `~A` is not supported: a macro is called ~
                                 by its name, below the line that defines it"
                                (car (last segs))))
                  ((= n (1- (length segs)))
                   (coded-error (segment-loc segs 0) "E0432"
                                "unresolved import `~{~A~^::~}`" segs))
                  (t (coded-error (segment-loc segs n) "E0432"
                                  "unresolved import `~{~A~^::~}`" (subseq segs 0 (1+ n)))))))))))))

(defun macro-named-p (name)
  "Is NAME that of a macro_rules! macro, defined anywhere in what is being
compiled or left to the crate by what was compiled before?"
  (flet ((named (macros) (find name macros :key #'rmacro-name :test #'string=)))
    (and (or (member name *macros-defined* :test #'string=)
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
  "Is ADT one of the library's structs that are written in Rust, or made from
one? See *STD-TYPES-SOURCE*."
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
                    (and (eq (module-crate (item-module item)) *crate*)
                         (not (visible-p (third field) (item-module item) (here))))))))))

(defun constructor-private-p (adt)
  "May the tuple struct ADT not be made, or taken apart, by its name here?
Not where a field of it may not be named."
  (and (eq (adt-kind adt) :struct)
       (cl:some (lambda (field) (field-private-p adt (field-name field))) (adt-fields adt))))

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
         (eq (module-crate (cdr said)) *crate*)
         (not (visible-p (car said) (cdr said) (here))))))

(defun name-loc (node)
  "Where the name is that NODE ends in: the method of a method call, the
field of a field access, the last name of a path; and of a struct or an enum,
where it is named."
  (or (and (consp node)
           (case (car node)
             ((:method-call :field) (node-loc (cddr node)))
             ;; (the cons that holds the name, wherever it is among what the
             ;; item says of itself: see NAMED-ITEM)
             ((:struct :enum) (node-loc (cdr (member :name (cdr node)))))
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

(defun module-nickname (module)
  (format nil "~{~A~^.~}" (mapcar #'lisp-name (module-path module))))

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

(defun add-local-nickname (nickname package in)
  "Have NICKNAME mean PACKAGE to what is read in the package IN, unless it
means something there already: another package's nickname there, or a package
that is called that everywhere."
  (unless (or (eq package in)
              ;; (asked where no nickname is local)
              (let ((*package* (find-package :keyword))) (find-package nickname))
              (assoc nickname (sb-ext:package-local-nicknames in) :test #'string=))
    (ignore-errors (sb-ext:add-package-local-nickname nickname package in))))

(defun ensure-module-package (module)
  "The package for MODULE, which is new: made if it is not there."
  (let* ((root (crate-package (module-crate module)))
         (package (let ((name (module-package-name root (module-path module))))
                    (or (find-package name)
                        (make-package name :use (package-use-list root))))))
    (setf (gethash package *module-packages*) module)
    package))

(defun link-module-package (module)
  "Have the package of MODULE known by the module's path in the other
packages of its crate, and theirs in it. This is seen to whenever a module is
declared, and not only when its package is made: a DEFPACKAGE that is
evaluated again, as it is when its file is compiled again, takes a package's
local nicknames away."
  (let ((package (module-package module))
        (nickname (module-nickname module)))
    (dolist (other (crate-modules (module-crate module)))
      (when (and (module-package other) (not (eq other module)))
        (add-local-nickname nickname package (module-package other))
        (when (module-path other)
          (add-local-nickname (module-nickname other) (module-package other) package))))))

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
         (format nil "~(~A~)~:[::~;:~]" (module-nickname module)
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
from it so far."
  (typecase entry
    (fsig (and (fsig-sym entry) (not (eq (fsig-kind entry) :extern)) (list (fsig-sym entry))))
    (gfn (loop for made being the hash-values of (gfn-instances entry)
               for sig = (if (consp made) (car made) made)
               when (and (fsig-p sig) (fsig-sym sig))
                 collect (fsig-sym sig)))))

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
           (out (predicate-name (adt-sym adt) (adt-name adt)))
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
          (loop for gvar being the hash-values of (adt-consts def)
                do (when (eq (car (gethash gvar *privacy*)) :pub)
                     (out (gvar-sym gvar)))))))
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
                          when (tmethod-sym tm)
                            collect (tmethod-sym tm)))))))))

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
                 (when (and binding (own-kind-p (binding-kind binding)))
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

(defun public-symbols (crate)
  "Every symbol that a package of a module of CRATE is to export."
  (let ((*crate* crate))
    (loop for module in (rest (crate-modules crate))
          append (multiple-value-bind (own handed) (module-public-symbols module)
                   (append own handed)))))

(defun sync-module-exports (crate)
  "Have the package of each module of CRATE export what MODULE-PUBLIC-SYMBOLS
says, and nothing else."
  (let ((*crate* crate))
    (dolist (module (rest (crate-modules crate)))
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
modules may each have a `Label`."
  (let ((module (and (symbol-package sym) (gethash (symbol-package sym) *module-packages*))))
    (if module
        (format nil "~A.~A" (module-nickname module) (symbol-name sym))
        (symbol-name sym))))
