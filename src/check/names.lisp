;;;; names.lisp -- what a thing of Rust is called in Lisp
;;;;
;;;; A Rust name becomes a Lisp name by folding: `tide_table` is TIDE-TABLE,
;;;; and so is `TideTable`. That is what makes a Rust function an ordinary
;;;; Lisp function, under the name that a Lisp programmer expects.
;;;;
;;;; Two Rust names can come to one Lisp name: a field and a function
;;;; (`Point.x`, `fn point_x`), two types (`HttpServer`, `HTTPServer`), two
;;;; constants (`Mb`, `MB`). They are two things to Rust, and stay two here.
;;;; Each crate has one table, from what is named to its name, and one
;;;; function fills it, NAME-IN-CRATE. The first to come to a name has it,
;;;; and the next has it with ~2 after it, a character that no folded name
;;;; has. LISP-SYMBOL is the only function that makes a symbol of a name in
;;;; the table, and so the only one that interns for what a crate defines:
;;;; everything that is compiled is given its names from here, and does not
;;;; mind which of two has the plain one.
;;;;
;;;; What the program wrote comes first: its functions are named before what
;;;; is made for its structs is (DECLARE-ITEMS sees to that), so `fn point_x`
;;;; is POINT-X and the accessor of the field moves aside. A name that is
;;;; given stays given for as long as the crate is there: at the prompt, what
;;;; comes on a later line moves aside, whatever it is, since what is compiled
;;;; already calls the first by that name. Only what nothing compiled calls,
;;;; the constructor MAKE-POINT and the predicate POINT-P that are made for
;;;; people, gives its name up to whatever comes for it later.
;;;;
;;;; docs/adr/0019-a-lisp-name-comes-from-one-table.md is the decision.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Folding.  snake_case and CamelCase both become LISP-CASE.

(defun lisp-name (rust-name)
  "\"fooBar_baz\" => \"FOO-BAR-BAZ\"; \"HTTPServer\" => \"HTTP-SERVER\"."
  (let ((n (length rust-name)))
    (with-output-to-string (out)
      (dotimes (i n)
        (let ((c (char rust-name i))
              (prev (and (> i 0) (char rust-name (1- i))))
              (next (and (< (1+ i) n) (char rust-name (1+ i)))))
          (cond ((char= c #\_)
                 (write-char (if (and prev next (alphanumericp prev) (alphanumericp next)) #\- #\_) out))
                ((and (upper-case-p c) prev
                      (or (lower-case-p prev)
                          (and (upper-case-p prev) next (lower-case-p next))))
                 (write-char #\- out)
                 (write-char c out))
                (t (write-char (char-upcase c) out))))))))

;;; ------------------------------------------------------------------
;;; The table

(defvar *names-given* nil
  "While a form of RUST:RUST is compiled, a table: what a name was asked for,
(scope what wanted) as NAME-AS-WRITTEN writes them, => the name that it was
given. The form takes the table into the file that it is compiled to.")

(defvar *names-compiled-with* nil
  "While the items of a compiled file are declared in the Lisp that loads the
file: the table that *NAMES-GIVEN* was where the file was compiled. What the
file defines, it defines by those names, so each thing is given here the name
that it has there. Where it cannot be, the file is refused: see
COMPILED-ELSEWHERE.")

(defun name-as-written (key)
  "KEY, which is a scope and what is named in it, as a compiled file can hold
it and as EQUAL tells it from the others: a package is its name, and so is a
symbol that is no keyword. NIL where something in KEY cannot be written so;
the name is not kept then."
  (labels ((written (part)
             (typecase part
               (package (list :package (package-name part)))
               ((or keyword null string number character) part)
               (symbol (list :symbol
                             (and (symbol-package part) (package-name (symbol-package part)))
                             (symbol-name part)))
               (cons (cons (written (car part)) (written (cdr part))))
               (t (return-from name-as-written nil)))))
    (written key)))

(defun names-given ()
  "*NAMES-GIVEN* as a list, for a compiled file to hold: ((written . name) ...)."
  (loop for written being the hash-keys of *names-given* using (hash-value name)
        collect (cons written name)))

(defun names-compiled-with (names)
  "The table for *NAMES-COMPILED-WITH* that NAMES, a list from NAMES-GIVEN, makes."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (written . name) in names
          do (setf (gethash written table) name))
    table))

(defun compiled-elsewhere (what name &key here held)
  "Refuse a compiled file: where it was compiled WHAT is NAME in Lisp, and in
this Lisp WHAT is HERE, or NAME is what HELD is. The file defines WHAT by
NAME, so loading it would leave WHAT with two definitions, or put it in the
place of HELD."
  (flet ((shown (what)
           (if (or (stringp what) (and (consp what) (stringp (car what)) (stringp (cdr what))))
               (shown-named what)
               (format nil "`~A`" (type-string what)))))
    (rust-error nil "this was compiled where ~A is ~A in Lisp, and here ~:[that is ~A~;it is ~:*~A~]: ~
                     compile it again in this Lisp"
                (shown what) name here (and held (shown held)))))

(defun name-in-crate (what scope wanted &key otherwise spare)
  "The name that WHAT has in SCOPE of *CRATE*, a string: WANTED, if nothing
else in SCOPE has that. If something has, the name that OTHERWISE gives when
it is called, where there is such a function and that name is free; and
failing that the last name that was tried with ~2 after it, or ~3, and so on.

WHAT is what is named: anything that EQUAL tells from the other things of
the crate that want the same name. It has its name from then on, and asking
again is answered the same. SCOPE is where two things may not have one name:
EQUAL tells one scope from another.

SPARE says that nothing that is compiled calls WHAT by its name: it is there
for people, as the constructor MAKE-POINT is. Such a name is given up to
whatever else comes for it, at any time, and what had it is named again when
it is next asked for.

Second value: what has WANTED, where that is not WHAT."
  (let* ((table (crate-names *crate*))
         (asked (list :name scope what wanted))
         (written (and (or *names-given* *names-compiled-with*)
                       (name-as-written (list scope what wanted))))
         ;; (the name that a compiled file defines it by: what is made for
         ;; people is no part of that, and is named as it is anywhere)
         (compiled (and written *names-compiled-with* (not spare)
                        (gethash written *names-compiled-with*))))
    (flet ((holder (name) (values (gethash (list :holder scope name) table)))
           (take (name)
             (set-table table asked name)
             (set-table table (list :holder scope name) what)
             ;; (a spare name is kept with what asked for it, to be taken back)
             (if spare
                 (set-table table (list :spare scope name) asked)
                 (unset-table table (list :spare scope name)))
             name))
      (let* ((has (gethash asked table))
             (name (cond ((and has compiled (string/= has compiled))
                          (compiled-elsewhere what compiled :here has))
                         (has)
                         (compiled
                          (let ((held (holder compiled))
                                (given-up (gethash (list :spare scope compiled) table)))
                            (cond ((or (null held) (equal held what)) (take compiled))
                                  (given-up (unset-table table given-up) (take compiled))
                                  (t (compiled-elsewhere what compiled :held held)))))
                         (t
                          (let ((given-up (and (not spare) (gethash (list :spare scope wanted) table))))
                            (cond ((null (holder wanted)) (take wanted))
                                  (given-up (unset-table table given-up) (take wanted))
                                  (t (let ((base (if otherwise (funcall otherwise) wanted)))
                                       (take (if (and otherwise (null (holder base)))
                                                 base
                                                 (loop for n from 2
                                                       for numbered = (format nil "~A~~~D" base n)
                                                       unless (holder numbered) return numbered)))))))))))
        (when (and written *names-given*)
          (setf (gethash written *names-given*) name))
        (values name (and (string/= name wanted) (holder wanted)))))))

(defun name-holder (sym namespace &optional (crate *crate*))
  "What the symbol SYM names in NAMESPACE, if CRATE has something by that
name there: what LISP-SYMBOL was given as WHAT."
  (and (symbol-package sym)
       (values (gethash (list :holder (cons namespace (symbol-package sym)) (symbol-name sym))
                        (crate-names crate)))))

(defvar *lisp-callers* t
  "Is somebody there to call from Lisp what is being compiled? At the prompt,
in the editor and from RUST:RUST somebody is. What there is to say about a
Lisp name is said to them: that one of Common Lisp's was taken over, and that
one of two Rust names moved aside. `clrust run`, `test` and `build` say
neither, as rustc says nothing.")

(defun shown-named (what)
  "WHAT, as a note names it: `point_x`, or the constructor of `Point`."
  (if (consp what)
      (format nil "~A `~A`" (car what) (cdr what))
      (format nil "`~A`" what)))

(defun note-moved-aside (where holder what wanted name &optional keyword)
  "Say that WHAT, which would be WANTED in Lisp, is NAME, since HOLDER is
WANTED. WHERE is what declares it."
  (when (and where *lisp-callers*)
    (rust-note where "~A and ~A would both be ~:[~;:~]~A in Lisp; ~A is, and ~A is ~:[~;:~]~A"
               (shown-named holder) (shown-named what) keyword wanted
               (shown-named holder) (shown-named what) keyword name)))

(defvar *own-packages* (mapcar #'find-package '(:rust :clrust.runtime :clrust.compiler))
  "The packages of clrust itself: the interface, the runtime's and the compiler's.")

(defun own-package-p (package)
  "Is PACKAGE one of clrust's own, and so no crate's?"
  (and (member package *own-packages*) t))

(defun lisp-symbol (wanted namespace what where &key (package (here-package)) spare)
  "The symbol that names WHAT, a thing of *CRATE*, in NAMESPACE: :FUNCTION,
:TYPE or :CONSTANT, which are Lisp's, so that a function and a type may have
one symbol. It is called WANTED, or WANTED with a number after it where
something else of the crate has that name in the namespace already: see
NAME-IN-CRATE. Then that is said in a note, at WHERE, unless WHERE is NIL.

WHAT is the Rust name of what is named, `chart::mark_depth` or `Mark.depth`;
or, for what was made for something of Rust's and has no name there, a cons
of what it is and that name: (\"the constructor of\" . \"Mark\").

The symbol is in PACKAGE: the crate's own, or its module's, where what is
being compiled is in a module. A name that the package merely inherits from
another (LIST, say, from CL) is shadowed first: Rust's `fn list()` must not
redefine CL:LIST. In a package of clrust's own nothing is shadowed: what the
runtime's package has from the interface is the name that is meant.

SPARE: see NAME-IN-CRATE."
  (multiple-value-bind (name holder)
      (name-in-crate what (cons namespace package) wanted :spare spare)
    (when holder (note-moved-aside where holder what wanted name))
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((member status '(:internal :external)) sym)
            ((and status (own-package-p package)) sym)
            (status (shadow (list name) package) (find-symbol name package))
            (t (intern name package))))))

(defun moved-aside-p (sym)
  "Did what SYM names move aside for something else of its name: is it
called by a name with a number after it? (A folded name has no ~ in it.)"
  (and (find #\~ (symbol-name sym)) t))

(defun inherited-function (name)
  "The symbol called NAME that the crate's package inherits from another, if
Lisp has a function, macro or special form by that name."
  (multiple-value-bind (sym status) (find-symbol name (here-package))
    (and (eq status :inherited)
         (or (fboundp sym) (special-operator-p sym))
         sym)))

;;; ------------------------------------------------------------------
;;; What Lisp calls something generic by (docs/adr/0040)

(defvar *late-names* '()
  "What this compilation declares that is generic, and that Lisp may call by
one name whatever the types: (symbol . function) for each. The function, called
when all is declared, gives what the name is of: a list of GFNs, and of FSIGs
where a type has a method for some of the types it is made for; or, for a
method of a trait, of one (trait . tmethod). The library's are not among them.
See src/tools/late.lisp, which defines the functions.")

(defun late-name (sym entries)
  "SYM is what Lisp calls by one name what the function ENTRIES gives. => SYM."
  (push (cons sym entries) *late-names*)
  sym)

;;; ------------------------------------------------------------------
;;; What is not in the table: the names of locals, and keywords

(defun local-symbol (rust-name)
  "A symbol for a local variable. Usually the obvious one, so that lisp!(...)
can refer to Rust locals by name; but never one Lisp refuses to bind (T, PI...)."
  (local-symbol-called (lisp-name rust-name)))

(defun local-symbol-called (name)
  "A symbol for a local variable that Lisp is to see as NAME."
  (let ((package (crate-package *crate*)))
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((null status) (intern name package))
            ((or (constantp sym) (not (eq (sb-int:info :variable :kind sym) :unknown)))
             (make-symbol name))
            (t sym)))))

(defun field-keyword (ctor owner field where)
  "The keyword that the constructor which Lisp calls takes FIELD by: :X for
`Point.x`. OWNER is what the struct or the variant is called in Rust, `Point`
or `Shape::Circle`, and CTOR the symbol of what makes one, which no other
struct has: the keyword has to be the only one among the fields of that. Two
fields that fold to one keyword have one each, the first the plain one, and
that is said in a note at WHERE."
  (let ((wanted (lisp-name field))
        (what (format nil "~A.~A" owner field)))
    (multiple-value-bind (name holder) (name-in-crate what (cons :field ctor) wanted)
      (when holder (note-moved-aside where holder what wanted name t))
      (intern name :keyword))))

(defun variant-keyword-for (enum enum-name variant where)
  "The keyword that the unit variant VARIANT of an enum is: :RED for
`Lamp::Red`. ENUM is the enum's key, which is what the keyword has to be the
only one of, and ENUM-NAME what the enum is called. Two variants that fold to
one keyword have one each, the first the plain one."
  (let ((wanted (lisp-name variant))
        (what (format nil "~A::~A" enum-name variant)))
    (multiple-value-bind (name holder) (name-in-crate what (cons :variant enum) wanted)
      (when holder (note-moved-aside where holder what wanted name t))
      (intern name :keyword))))

;;; ------------------------------------------------------------------
;;; What is made for a struct, for people calling from Lisp

(defun constructor-name (ctor rust-name &optional where)
  "MAKE-POINT, for the struct that %MAKE-POINT makes: the constructor meant
for people calling from Lisp, in the package that the struct's own name is
in. RUST-NAME is what the struct, or the variant, is called in Rust."
  (lisp-symbol (format nil "MAKE-~A" (subseq (symbol-name ctor) (length "%MAKE-")))
               :function (cons "the constructor of" rust-name) where
               :package (symbol-package ctor) :spare t))

(defun variant-path (adt variant)
  "`Shape::Circle`: what VARIANT of the enum ADT is called in Rust."
  (format nil "~A::~A" (adt-name adt) (variant-name variant)))

(defun predicate-name (type-sym rust-name &optional where)
  "POINT-P, for the struct POINT, which RUST-NAME is in Rust."
  (lisp-symbol (format nil "~A-P" (symbol-name type-sym))
               :function (cons "the predicate of" rust-name) where
               :package (symbol-package type-sym) :spare t))

(defun copier-name (type-sym rust-name &optional where)
  "COPY-POINT, for the struct or enum POINT, which RUST-NAME is in Rust: the
function that copies one, where Rust does. Compiled code calls it, as it does
the accessor of a field, and so the name stays."
  (lisp-symbol (format nil "COPY-~A" (symbol-name type-sym))
               :function (cons "the copier of" rust-name) where
               :package (symbol-package type-sym)))

;;; ------------------------------------------------------------------
;;; Modules: a package each

(defun module-package-name (root path)
  "The name of the package of the module at PATH, a list of Rust names, in
the crate whose own package is ROOT: RIGGING.SPAR for `spar` in RIGGING."
  (format nil "~A.~{~A~^.~}" (package-name root) (mapcar #'lisp-name path)))
