(in-package :clrust.compiler)

;;; What a signature says of lifetimes.
;;;
;;; The types that the checker works with have no lifetimes in them, and a
;;; program does the same whatever lifetimes are written in it. They are a
;;; promise to the borrow checker, and it is the syntax that is asked what
;;; was promised (see *LIFETIMES*, in the parser). Two things are worked out
;;; of a signature here, with no more than what is written in it.
;;;
;;; The one is where a lifetime had to be written and was not: E0106.
;;;
;;; The other is its FLOW: which of the things that a function is handed
;;; the thing that it hands back can hold what was lent of. `fn longer<'a>(a:
;;; &'a str, b: &'a str) -> &'a str` says both; `fn left<'a, 'b>(a: &'a str,
;;; b: &'b str) -> &'a str` says the first. That is told by names: of the
;;; lifetimes, and of the type parameters too, since what a `T` stands for
;;; may be a reference. Where a name is in a place that a function is lent
;;; to write to, as in `fn pin<'a>(board: &mut Vec<&'a str>, note: &'a str)`,
;;; what is there may be given what the others hold under that name.
;;;
;;; A value is taken to hold what its type has room for in two parts (see
;;; the borrow checker): what a reference was lent itself, and what there is
;;; in the rest of it. So a name stands for the one or for the other, and
;;; where the rest of a type has names that are not all asked for, nothing
;;; is said of it. That forgets what is lent: it never makes any of it up.

(defparameter *iterator-traits* '("Iterator" "DoubleEndedIterator" "ExactSizeIterator")
  "The traits of the library that whatever is an iterator here has.")

(defstruct (flow (:constructor make-flow (params ret outlives missing certain lenders gathered-names)))
  params                                ; for each thing handed over, the receiver first: (top rest mut
                                        ; items), ITEMS being the name of what it gives, of what the
                                        ; library goes through: "Self::Item", "U::Item"
  ret                                   ; (reference-p top rest items) of what is handed back; NIL if that
                                        ; is nothing. ITEMS: the names in what it gives, of an iterator
  outlives                              ; ((longer . shorter) ...), as declared: `'b: 'a` is ("'b" . "'a")
  missing                               ; where a lifetime of what is handed back is not written, and
                                        ; cannot be told: ((line . col) ...)
  certain                               ; rustc is sure to say so
  lenders                               ; ((parameter . lifetimes) ...): what it could have been lent by
  gathered-names)                       ; ((name . items) ...): a type parameter of the library's that
                                        ; is made of such things, `B: FromIterator<Self::Item>`

(defparameter *no-lifetime-types*
  '("Vec" "Option" "Result" "Box" "Rc" "Arc" "Weak" "String" "HashMap" "HashSet" "BTreeMap"
    "BTreeSet" "VecDeque" "BinaryHeap" "RefCell" "Cell" "Mutex" "RwLock" "PathBuf" "Path"
    "OsString" "OsStr" "Ordering" "Duration" "Instant" "File")
  "Types of the standard library that have no lifetime of their own: what a
value of one can hold, the types it is made with say.")

(defparameter *lifetime-types*
  '("Chars" "CharIndices" "SplitWhitespace" "Iter" "IterMut" "Keys" "Values" "ValuesMut" "Ref"
    "RefMut" "Drain" "Windows" "Chunks")
  "Types of the standard library that have a lifetime, which is not often
written: those of which there is none of the same name that has no lifetime,
as there is of `Lines`.")

(defun lifetime-name (name)
  (concatenate 'string "'" name))

;;; How many lifetimes a type of the program's has is said where it is
;;; declared, and the struct or the enum item keeps it (:LIFETIMES). Which
;;; declaration a path means, where it is written, is for the modules to say
;;; (WALK-PATH): once the items of a program have their places there, that
;;; is asked, and the answer is of the one declaration that is meant,
;;; whatever else has its name, in another module or in what was compiled
;;; before.
;;;
;;; A text is gone over once before that, when it has only been read
;;; (WRITTEN-LIFETIME-ERRORS), and then there is the text to go by: what the
;;; module that a name is written in declares itself, which is what the name
;;; means there; what the module that a path names declares, where the path
;;; says which module that is; and, failing those, what the text declares by
;;; the name anywhere, where all of it agrees. Where none of that can be
;;; relied on, nothing is known, and nothing is said.


(defvar *text-types* nil
  "While a text that has been read is gone over, with none of it declared:
a table of what it declares by each name that is a type. Name -> a list of
(what . where). WHAT is the number of lifetimes of a struct or an enum, or
:OTHER for whatever else has the name: an alias, a trait, what a `use` calls
by another name than its own, or brings in from the standard library. WHERE
is the names of the modules that it is declared in, the outermost first;
:BLOCK inside a fn; :IMPORT for a `use`. Under (:MODULE . names), true if the
text has the module of those names; under :STD-GLOB, true if a `use` brings
in all of a module of the standard library. NIL when no text is being gone
over so.")

(defvar *scopes* nil
  "With *TEXT-TYPES*: what is in sight where the text is being gone over. A
list of lists of items: those of each block that this is inside, the
innermost first, and after them those of the module. A name that stands alone
means what the first of them that has it says. :UNSEEN where that cannot be
told.")

(defvar *modules-around* nil
  "With *TEXT-TYPES*: the names of the modules that what is being gone over
is in, the outermost first. :BLOCK in a module that a block declares, which
has no place among them.")

(defvar *text-root* nil
  "With *TEXT-TYPES*: the items of the text that are in no module of it.")

(defun item-lifetimes (item)
  "How many lifetimes the struct or the enum ITEM is declared with: NIL if
the item does not say."
  (let ((count (and (consp item) (getf (cdr item) :lifetimes))))
    (and (integerp count) count)))

(defun text-types (tree)
  "*TEXT-TYPES*, for TREE: all that was read of a text."
  (let ((table (make-hash-table :test 'equal)))
    (labels ((note (name what where)
               (when (stringp name) (push (cons what where) (gethash name table))))
             (walk (x path)
               (when (consp x)
                 (cond ((and (member (car x) '(:struct :enum)) (eq (second x) :name))
                        (note (third x) (or (item-lifetimes x) :other) path))
                       ((and (member (car x) '(:type-alias :trait)) (eq (second x) :name))
                        (note (third x) :other path))
                       ((and (eq (car x) :use) (eq (second x) :imports))
                        (loop for (segs alias glob) in (third x)
                              do (let ((library (library-root-p (first segs))))
                                   (cond (glob (when library (setf (gethash :std-glob table) t)))
                                         ((or alias library)
                                          (note (or alias (car (last segs))) :other :import)))))))
                 (let ((path (cond ((eq path :block) :block)
                                   ((and (eq (car x) :mod) (eq (second x) :name))
                                    (let ((path (append path (list (third x)))))
                                      (setf (gethash (cons :module path) table) t)
                                      path))
                                   ((and (eq (car x) :fn) (eq (second x) :name)) :block)
                                   (t path))))
                   (loop for tail on x
                         while (consp tail)
                         do (walk (car tail) path))))))
      ;; (loose statements are a block too)
      (destructuring-bind (&optional items &rest loose) tree
        (walk items '())
        (walk loose :block)))
    table))

(defun crate-types-named (name)
  "What the crate has by NAME that is a type, from what was compiled before:
as *TEXT-TYPES* has what a text declares."
  (declare (notinline module-items module-path binding-kind binding-item))
  (let ((found '()))
    (dolist (module (crate-modules *crate*) found)
      (let ((binding (gethash (cons :type name) (module-items module))))
        (when binding
          (case (binding-kind binding)
            ((:struct :enum)
             (push (cons (or (item-lifetimes (binding-item binding)) :other) (module-path module))
                   found))
            ((:alias :trait) (push (cons :other (module-path module)) found))))))))

(defun lifetimes-by-name (name)
  "How many lifetimes the structs and the enums called NAME have, by what
the text being gone over declares and by what the crate had before, which the
text does not declare again. => (values count known): KNOWN and no COUNT, if
they differ, or if something else has the name."
  (let* ((written (gethash name *text-types*))
         (before (remove-if (lambda (entry)
                              (member (cdr entry) written :key #'cdr :test #'equal))
                            (crate-types-named name)))
         (all (append written before)))
    (cond ((null all) (values nil nil))
          ((and (integerp (car (first all)))
                (every (lambda (entry) (eql (car entry) (car (first all)))) all))
           (values (car (first all)) t))
          (t (values nil t)))))

(defun named-in-scope (items name kinds)
  "What ITEMS, those of a module or of a block, say that NAME is. => (values
declared import glob): the items of KINDS that declare it; what the first
`use` that brings something in by that name says, (path alias glob); and
whether a `use` brings in all of something, which may have the name."
  (let ((declared '()) (import nil) (glob nil))
    (dolist (item items)
      (when (consp item)
        (cond ((eq (car item) :use)
               (dolist (entry (getf (cdr item) :imports))
                 (destructuring-bind (path &optional alias star) entry
                   (cond (star (setf glob t))
                         ((and (null import) (equal (or alias (car (last path))) name))
                          (setf import entry))))))
              ((and (member (car item) kinds) (equal (getf (cdr item) :name) name))
               (push item declared)))))
    (values (nreverse declared) import glob)))

(defun module-of-path (modules &optional (depth 0))
  "Which module the path MODULES names, written where the text is being gone
over. => (values names what). WHAT is :TEXT if it is the module of the text
that is in the modules NAMES, the outermost first; :LIBRARY if it is one of
the standard library's; :GLOB if a `use` that brings in all of something may
have brought it; NIL if nothing that is in sight has the name it starts with."
  (let ((first (first modules)))
    (cond ((> depth 8) (values nil :glob)) ; (`use a::b as a;`, and such)
          ((library-root-p first) (values nil :library))
          ((string= first "crate") (values (rest modules) :text))
          ((member first '("self" "super") :test #'string=)
           (let ((base *modules-around*)
                 (rest (if (string= first "self") (rest modules) modules)))
             (cond ((eq base :block) (values nil :glob))
                   (t
                    (loop while (and rest (string= (first rest) "super"))
                          do (when (null base) (return-from module-of-path nil))
                             (setf base (butlast base))
                             (pop rest))
                    (values (append base rest) :text)))))
          ((not (listp *scopes*)) (values nil :glob))
          (t
           ;; a name: of a module that is in sight, or what a `use` calls so
           (loop for scopes on *scopes*
                 do (multiple-value-bind (declared import glob)
                        (named-in-scope (first scopes) first '(:mod))
                      (cond (declared
                             ;; (a module in a block has no place that is known)
                             (return (if (and (null (cdr scopes)) (listp *modules-around*))
                                         (values (append *modules-around* modules) :text)
                                         (values nil :glob))))
                            (import
                             (return (let ((*scopes* scopes))
                                       (module-of-path (append (first import) (rest modules))
                                                       (1+ depth)))))
                            (glob (return (values nil :glob))))))))))

(defun library-lifetimes-known-p (name)
  "Is NAME a type of the language's or of the standard library's, of which
the tables here say how many lifetimes it has?"
  (or (member name *primitive-type-names* :test #'string=)
      (member name *no-lifetime-types* :test #'string=)
      (member name *lifetime-types* :test #'string=)))

(defun read-lifetimes (segs)
  "How many lifetimes the type that the path SEGS names has, as far as the
text that is being gone over says, of which nothing is declared yet (see
*TEXT-TYPES*). => (values count known name): KNOWN and no COUNT, if it is
one of the program's own of which this cannot be told; neither, if it is not
the program's, and then NAME is what the standard library calls it."
  (let* ((name (car (last segs)))
         (seen (listp *scopes*))
         ;; (what was compiled before is in sight of what is in no module)
         (root (and seen (eq (car (last *scopes*)) *text-root*))))
    (labels ((by-chance ()
               ;; the text does not say where the name is from: it is one
               ;; of the program's, if the program has it and the standard
               ;; library cannot be meant
               (multiple-value-bind (count known) (lifetimes-by-name name)
                 (cond ((not known) (values nil nil name))
                       ((or (library-lifetimes-known-p name) (gethash :std-glob *text-types*))
                        (values nil t))
                       (t (values count t)))))
             (by-path (path)
               ;; PATH names it through modules: by what the module declares,
               ;; if the text says which module that is and has it
               (let ((own (car (last path))))
                 (multiple-value-bind (names what) (module-of-path (butlast path))
                   (let ((found (and (eq what :text)
                                     (remove-if-not (lambda (entry) (equal (cdr entry) names))
                                                    (gethash own *text-types*)))))
                     (cond ((eq what :library) (values nil nil own))
                           ((and found (null (cdr found)))
                            (values (and (integerp (car (first found))) (car (first found))) t))
                           ;; nothing in sight has the name that the path
                           ;; starts with: what was compiled before may, for
                           ;; what is in no module
                           ((null what)
                            (if root (declared-lifetimes path) (values nil nil own)))
                           (t
                            ;; What was compiled before may have it: in a
                            ;; module that the text does not write again, or
                            ;; in the crate itself. Or else it goes by its
                            ;; name, unless it was given another.
                            (multiple-value-bind (count known)
                                (if (and (eq what :text)
                                         (or (null names)
                                             (not (gethash (cons :module names) *text-types*))))
                                    (declared-lifetimes (cons "crate" (append names (list own))))
                                    (values nil nil))
                              (cond (known (values count t))
                                    ((string/= own name) (values nil t))
                                    (t (by-chance)))))))))))
      (cond ((cdr segs) (by-path segs))
            ((not seen) (by-chance))
            (t
             ;; what the nearest block that says, or the module, says of it
             (loop for scopes on *scopes*
                   do (multiple-value-bind (declared import glob)
                          (named-in-scope (first scopes) name '(:struct :enum :type-alias :trait))
                        (cond (declared
                               (return-from read-lifetimes
                                 (values (and (null (cdr declared))
                                              (member (car (first declared)) '(:struct :enum))
                                              (item-lifetimes (first declared)))
                                         t)))
                              ;; `use ledger::Entry;`, `use std::slice::Iter;`
                              ((cdr (first import))
                               (return-from read-lifetimes
                                 (let ((*scopes* scopes)) (by-path (first import)))))
                              (import (return-from read-lifetimes (values nil t)))
                              ;; `use ledger::*;` may bring it in, or not
                              (glob (return-from read-lifetimes (by-chance))))))
             ;; nothing in the text says what it is
             (if root
                 (declared-lifetimes segs)
                 (values nil nil name)))))))

(defun declared-lifetimes (segs)
  "How many lifetimes the type that the path SEGS names has, written where
the compiler is: by the declaration that the modules say it means. => (values
count known name), as READ-LIFETIMES gives them."
  (declare (notinline binding-kind binding-item binding-key))
  (multiple-value-bind (binding rest)
      (if (folded-p (first segs))
          (multiple-value-bind (key crate) (unmarked (first segs))
            (values (binding-at key :type crate) (rest segs)))
          (walk-path segs (here) :type :frames (frames)))
    (cond ((null binding) (values nil nil (car (last segs))))
          ;; (what the library declares does not say yet how many lifetimes
          ;; a type of its has: that is known by the type's name)
          ((library-binding-p binding)
           (values nil nil (if (own-kind-p (binding-kind binding))
                               (key-name (binding-key binding))
                               (car (last segs)))))
          ((and (null rest) (member (binding-kind binding) '(:struct :enum)))
           (values (item-lifetimes (binding-item binding)) t))
          (t (values nil t)))))

(defun unwritten-lifetimes (segs)
  "How many lifetimes the type that the path SEGS names has, which need not
be written where it is named: NIL if that is not known. => (values count
sure): SURE if it is known from the declaration."
  (multiple-value-bind (count known name)
      (if *text-types* (read-lifetimes segs) (declared-lifetimes segs))
    (cond (count (values count t))
          (known nil)
          ((member name *primitive-type-names* :test #'string=) (values 0 t))
          ((member name *no-lifetime-types* :test #'string=) (values 0 t))
          ((member name *lifetime-types* :test #'string=) (values 1 nil))
          (t nil))))

(defun type-names (syn scope self-names elided &key output unnamed library)
  "The names in the type SYN, as it is written, of what a value of it can
hold that was lent: its lifetimes, each as \"'a\", and its type parameters,
which SCOPE has the names of. SELF-NAMES are those of `Self`. ELIDED is
called for a lifetime that is not written, with where it would be and whether
that one is there is known for sure: it gives its name, or NIL. UNNAMED is
called for an `impl Trait`, which is a type parameter with no name, with the
names of the lifetimes that it is bound by, and gives it one; with OUTPUT,
the names of all the type parameters there are, an `impl Trait` is one that
is handed back, and can hold what any of those does. With LIBRARY, SYN is in
the library's own text, and `U::Item` is a name of its own: see FLOW-PARAMS.
=> (values names unsure written). UNSURE: a type is named of which it is
not known what lifetimes it has. WRITTEN: the lifetimes that are those of
SYN itself, and not of `Self`."
  (let ((names '()) (unsure nil) (written '()))
    (labels ((add (name)
               (when name (pushnew name names :test #'equal)))
             (lifetime (entry syn sure &optional where)
               ;; ENTRY: (name line . col) as it is written, or NIL: and then
               ;; it would be written at WHERE, or where SYN starts
               (let ((name (if (and entry (string/= (car entry) "_"))
                               (lifetime-name (car entry))
                               (funcall elided
                                        (cond (entry (cdr entry))
                                              (where)
                                              (t (node-loc syn)))
                                        sure))))
                 (when name
                   (pushnew name written :test #'equal)
                   (add name))))
             (walk (syn)
               (case (car syn)
                 (:t-ref
                  (lifetime (first (lifetimes-of syn)) syn t)
                  (walk (third syn)))
                 (:t-path
                  (destructuring-bind (segs args) (cdr syn)
                    (let ((name (car (last segs))))
                      (cond ((and (null (cdr segs)) (null args) (member name scope :test #'string=))
                             (add name))
                            ((and (null (cdr segs)) (string= name "Self"))
                             (mapc #'add self-names))
                            ((and (cdr segs) (member (first segs) (cons "Self" scope) :test #'string=))
                             ;; `T::Item`: what that is cannot be told here
                             (cond ((and library (string= name "Item"))
                                    (add (format nil "~{~A~^::~}" segs)))
                                   ;; (what a trait's own says of `Self` it says of what
                                   ;; that is as well, `Self::IntoIter`: but for what
                                   ;; an operator makes, which is a value of its own)
                                   ((and library (string= (first segs) "Self")
                                         (string/= name "Output"))
                                    (mapc #'add self-names))
                                   ;; (of `T::Item<'a>`, that it is lent for 'a, and
                                   ;; may hold what T does)
                                   ((lifetimes-of syn)
                                    (dolist (entry (lifetimes-of syn)) (lifetime entry syn t))
                                    (if (string= (first segs) "Self")
                                        (mapc #'add self-names)
                                        (add (first segs)))
                                    (mapc #'walk args))
                                   (t (setf unsure t))))
                            (t
                             (let ((given (lifetimes-of syn)))
                               (if given
                                   (dolist (entry given) (lifetime entry syn t))
                                   (multiple-value-bind (count sure) (unwritten-lifetimes segs)
                                     (if count
                                         ;; (after the name of the type, which
                                         ;; is the last of the path's)
                                         (let ((where (and (cdr segs) (null args)
                                                           (segment-loc segs (1- (length segs))))))
                                           (dotimes (i count) (lifetime nil syn sure where)))
                                         (setf unsure t)))))
                             (mapc #'walk args))))))
                 ((:t-binding :t-ptr) (walk (third syn)))
                 (:t-tuple (mapc #'walk (second syn)))
                 ((:t-array :t-slice :t-async) (walk (second syn)))
                 (:t-dyn
                  (dolist (entry (lifetimes-of syn)) (lifetime entry syn t))
                  (dolist (bound (second syn))
                    ;; (the lifetimes in `Fn(&str) -> &str` are its own)
                    (when (eq (car bound) :t-path) (mapc #'walk (third bound))))
                  (when (third syn)
                    (cond (output (mapc #'add output))
                          (unnamed
                           (add (funcall unnamed
                                         (loop for entry in (lifetimes-of syn)
                                               unless (string= (car entry) "_")
                                                 collect (lifetime-name (car entry)))))))))
                 ((:t-qpath) (setf unsure t))
                 (t nil))))
      (walk syn))
    (values (nreverse names) unsure (nreverse written))))

(defun type-position (syn scope self-names elided &rest keys)
  "=> (values top rest unsure written reference-p). If the type SYN is a
reference as it is written, TOP is its lifetime and REST the names in what it
refers to; if not, TOP is NIL and REST the names in all of it. See
TYPE-NAMES."
  (if (eq (car syn) :t-ref)
      (let* ((entry (first (lifetimes-of syn)))
             (top (if (and entry (string/= (car entry) "_"))
                      (lifetime-name (car entry))
                      (funcall elided (if entry (cdr entry) (node-loc syn)) t))))
        (multiple-value-bind (rest unsure written)
            (apply #'type-names (third syn) scope self-names elided keys)
          (values top rest unsure
                  (if top (adjoin top written :test #'equal) written)
                  t)))
      (multiple-value-bind (rest unsure written)
          (apply #'type-names syn scope self-names elided keys)
        (values nil rest unsure written nil))))

(defun item-written (syn)
  "The type of the things that it gives, as it is written, if SYN is the type
of an iterator that says so: `impl Iterator<Item = &'a str>`, or a Box of a
`dyn` one."
  (case (car syn)
    (:t-dyn
     (dolist (bound (second syn))
       (when (and (eq (car bound) :t-path)
                  (member (car (last (second bound))) *iterator-traits* :test #'string=))
         (let ((binding (find-if (lambda (arg)
                                   (and (eq (car arg) :t-binding) (string= (second arg) "Item")))
                                 (third bound))))
           (when binding (return (third binding)))))))
    (:t-path (and (string= (car (last (second syn))) "Box")
                  (third syn)
                  (item-written (first (third syn)))))))

(defun iterator-names (item)
  "The type parameters of ITEM, a fn or the `impl` or the trait that one is
in, that are gone through: ((name . items) ...), ITEMS being the name of
what each gives, `U::Item` or what `U: IntoIterator<Item = Self::Item>` says."
  (loop for (name bounds) in (getf (cdr item) :generics)
        append (loop for bound in bounds
                     when (and (eq (car bound) :t-path)
                               (member (car (last (second bound)))
                                       (cons "IntoIterator" *iterator-traits*) :test #'string=))
                       collect (let ((said (find-if (lambda (arg)
                                                      (and (eq (car arg) :t-binding)
                                                           (string= (second arg) "Item")))
                                                    (third bound))))
                                 (cons name
                                       (if (and said (eq (car (third said)) :t-path))
                                           (format nil "~{~A~^::~}" (second (third said)))
                                           (format nil "~A::Item" name)))))))

(defun gathered-names (item)
  "The type parameters of ITEM, a fn of the library's, that are made of what
is gone through: `B: FromIterator<Self::Item>` is (\"B\" . \"Self::Item\")."
  (loop for (name bounds) in (getf (cdr item) :generics)
        append (loop for bound in bounds
                     when (and (eq (car bound) :t-path)
                               (member (car (last (second bound))) '("FromIterator" "Extend")
                                       :test #'string=)
                               (eq (car (first (third bound))) :t-path))
                       collect (cons name (format nil "~{~A~^::~}"
                                                  (second (first (third bound))))))))

(defun find-part (syn kind)
  "The first part of the type SYN, as it is written, that is of KIND."
  (cond ((atom syn) nil)
        ((eq (car syn) kind) syn)
        (t (loop for part in (cdr syn)
                   thereis (if (and (consp part) (keywordp (car part)))
                               (find-part part kind)
                               (and (listp part)
                                    (loop for each in part thereis (find-part each kind))))))))

(defun signature-flow (item &key library)
  "What the signature of the fn ITEM says of what is lent: a FLOW. LIBRARY:
it is one of the library's own text."
  (let* ((plist (cdr item))
         (home (item-home item))
         (home-scope (and home
                          (mapcar #'first (getf (cdr home) (if (eq (car home) :impl) :generics :params)))))
         (scope (append (mapcar #'first (getf plist :generics)) home-scope))
         (gone-through (and library
                            (append (iterator-names item)
                                    (and home (iterator-names home))
                                    (and home (eq (car home) :trait)
                                         (list (cons "Self" "Self::Item"))))))
         (anon 0)
         (unnamed '())
         (self (getf plist :self))
         ;; (in `self: Pin<&mut Self>`, that of the `&`)
         (pointer (and (eq self :value) (getf plist :self-pointer)))
         (pointer-lifetime nil)
         (count 0) (only nil) (unsure nil)
         (params '()) (lenders '())
         ;; `F: 'a`: what an F holds was lent for as long as 'a is, at least
         (outlives (append
                    ;; (what an `impl AsRef<T>` gives a `&T` of is a part of it, and
                    ;; what an `impl Extend<A>` is given is put in it: the two hold
                    ;; the same)
                    (and library home (eq (car home) :trait)
                         (loop for name in home-scope
                               collect (cons name "Self") collect (cons "Self" name)))
                    (loop for (name . bounds) in (getf plist :outlives)
                          append (loop for bound in bounds
                                       collect (cons name (lifetime-name bound)))))))
    (flet ((fresh (loc sure)
             (declare (ignore loc sure))
             (incf anon)))
      (let ((self-names (if (and home (eq (car home) :impl))
                            (type-names (getf (cdr home) :type) home-scope nil #'fresh
                                        :library library)
                            (list "Self"))))
        ;; what the method is called on
        (when self
          (push (cond
                  (pointer
                   (let* ((lent (find-part pointer :t-ref))
                          (name (car (first (lifetimes-of lent)))))
                     (when lent
                       (setf pointer-lifetime
                             (if (and name (string/= name "_")) (lifetime-name name) (incf anon))))
                     (list nil
                           (type-names pointer scope self-names
                                       (lambda (loc sure)
                                         (declare (ignore loc sure))
                                         pointer-lifetime)
                                       :library library)
                           nil nil)))
                  ((member self '(:ref :mut))
                    (list (let ((name (getf plist :self-lifetime)))
                            (if (and name (string/= name "_")) (lifetime-name name) (incf anon)))
                          self-names
                          (eq self :mut)
                          (cdr (assoc (first self-names) gone-through :test #'equal))))
                  (t
                    (list nil self-names nil
                          (cdr (assoc (first self-names) gone-through :test #'equal)))))
                params))
        (dolist (param (getf plist :params))
          (destructuring-bind (pat syn) param
            (multiple-value-bind (top rest maybe written)
                (type-position syn scope self-names #'fresh
                               :library library
                               :unnamed (lambda (bounds)
                                          (let ((name (format nil "impl#~D" (incf anon))))
                                            (push name unnamed)
                                            (dolist (bound bounds)
                                              (push (cons name bound) outlives))
                                            name)))
              (when maybe (setf unsure t))
              ;; rustc counts the lifetimes of each parameter, and adds them up
              (incf count (length written))
              (when written
                (push (cons (if (eq (car pat) :p-bind) (second pat) "_") (length written)) lenders)
                (setf only (first written)))
              (push (list top rest (and (eq (car syn) :t-ref) (second syn) t)
                          (cdr (assoc (first rest) gone-through :test #'equal)))
                    params))))
        (let* ((params (nreverse params))
               ;; the lifetime that those which are not written in what is
               ;; handed back are: that of `&self`; or the only one there is
               (source (cond ((member self '(:ref :mut)) (first (first params)))
                             (pointer-lifetime)
                             ((= count 1) only)))
               (missing '()) (all-sure t)
               (ret (let ((syn (getf plist :ret)))
                      (and syn
                           (multiple-value-bind (top rest maybe written reference-p)
                               (type-position syn scope self-names
                                              (lambda (loc sure)
                                                (or source
                                                    (progn (push loc missing)
                                                           (unless sure (setf all-sure nil))
                                                           nil)))
                                              :library library
                                              :output (append (and library self '("Self"))
                                                              scope unnamed))
                             (declare (ignore maybe written))
                             ;; (the `clone()` of what goes through something gives
                             ;; what that gives)
                             (let ((of (if (and library
                                                (or (equal (second syn) '("Self" "IntoIter"))
                                                    (and self (equal syn '(:t-path ("Self") nil)))))
                                           '(:t-path ("Self" "Item") nil)
                                           (item-written syn))))
                               ;; (one of the library's that keeps the closure it is
                               ;; given: that is held by what it gives)
                               (when (attr-named (getf plist :attrs) "keeps")
                                 (setf rest (append rest (loop for (nil held) in params append held))))
                               ;; (the future that an `async fn` returns holds all
                               ;; that the function was given)
                               (when (eq (car syn) :t-async)
                                 (setf rest (remove-duplicates
                                             (loop for (top held) in params
                                                   when top collect top
                                                   append held)
                                             :test #'equal)))
                               (list reference-p top rest
                                     (and of (values (type-names of scope self-names
                                                                 (lambda (loc sure)
                                                                   (declare (ignore loc sure))
                                                                   source)
                                                                 :library library))))))))))
          (make-flow params ret
                     (append (loop for (name . bounds) in (getf plist :lifetimes)
                                   append (loop for bound in bounds
                                                collect (cons (lifetime-name name)
                                                              (lifetime-name bound))))
                             outlives)
                     (nreverse missing)
                     (and missing all-sure
                          (not (member self '(:ref :mut)))
                          (or (>= count 2) (and (= count 0) (not unsure))))
                     (nreverse lenders)
                     (and library (gathered-names item))))))))

;;; ------------------------------------------------------------------
;;; E0106

(defun lenders-text (lenders)
  "The end of rustc's help for a lifetime that is not written: what the
reference could have been lent by."
  (flet ((one (lender)
           (if (= (cdr lender) 1)
               (format nil "`~A`" (car lender))
               (format nil "one of `~A`'s ~D lifetimes" (car lender) (cdr lender)))))
    (cond ((null lenders) "but there is no value for it to be borrowed from")
          ((and (null (cdr lenders)) (> (cdr (first lenders)) 1))
           (format nil "but the signature does not say which ~A it is borrowed from"
                   (one (first lenders))))
          ((null (cdr lenders)) nil)
          ((null (cddr lenders))
           (format nil "but the signature does not say whether it is borrowed from ~A or ~A"
                   (one (first lenders)) (one (second lenders))))
          (t (format nil "but the signature does not say whether it is borrowed from ~{~A, ~}or ~A"
                     (mapcar #'one (butlast lenders)) (one (car (last lenders))))))))

(defun missing-lifetime-error (locs &optional help)
  (loc-error (first locs)
             (format nil "missing lifetime specifier~P" (length locs))
             :code "E0106"
             :label "expected named lifetime parameter"
             :notes (and help (list (list (format nil "help: ~A" help))))))

(defun field-lifetime-errors (syn &optional scope)
  "The errors that the type SYN of a field is, which has to name every
lifetime that it has. SCOPE: the names of the type parameters of what the
field is of."
  (let ((errors '()))
    (type-names syn scope nil
                (lambda (loc sure)
                  (when (and sure loc)
                    (push (missing-lifetime-error (list loc)) errors))
                  nil))
    (nreverse errors)))

(defun written-lifetime-errors (tree)
  "The errors in TREE, all that was read of a program, that are of
lifetimes which had to be written and were not. TREE is the items that are
in no module, and after them whatever else was read: statements, at the
prompt."
  (let* ((errors '())
         (*text-types* (text-types tree))
         (*text-root* (first tree))
         (*scopes* (list *text-root*))
         (*modules-around* '()))
    (labels ((fields (fields item)
               ;; each is (name type pub)
               (let ((scope (mapcar #'first (getf (cdr item) :generics))))
                 (dolist (field fields)
                   (setf errors (append errors (field-lifetime-errors (second field) scope))))))
             (walk (x)
               (when (consp x)
                 (cond ((and (eq (car x) :fn) (eq (second x) :name))
                        (let ((flow (signature-flow x)))
                          (when (flow-certain flow)
                            (let ((text (lenders-text (flow-lenders flow))))
                              (setf errors
                                    (append errors
                                            (list (missing-lifetime-error
                                                   (flow-missing flow)
                                                   (and text
                                                        (format nil "this function's return type ~
                                                                     contains a borrowed value, ~A"
                                                                text)))))))))
                        (walk (getf (cdr x) :body)))
                       ((and (eq (car x) :mod) (eq (second x) :name))
                        ;; (the module of a file: what is wrong in it is said
                        ;; of that file. And what is in a module sees nothing
                        ;; of the blocks that the module is in.)
                        (with-source ((getf (cdr x) :source))
                          (let* ((in-block (or (not (listp *scopes*)) (cdr *scopes*)
                                               (eq *modules-around* :block)))
                                 (*scopes* (if (eq *scopes* :unseen)
                                               :unseen
                                               (list (getf (cdr x) :items))))
                                 (*modules-around* (if in-block
                                                     :block
                                                     (append *modules-around* (list (third x))))))
                            (walk (getf (cdr x) :items)))))
                       ((and (eq (car x) :struct) (eq (second x) :name))
                        (fields (getf (cdr x) :fields) x))
                       ((and (eq (car x) :enum) (eq (second x) :name))
                        (dolist (variant (getf (cdr x) :variants))
                          (fields (getf variant :fields) x)))
                       ;; a block: its items are in sight of all that is in it
                       ((and (eq (car x) :block) (listp (second x)))
                        (flet ((item-p (stmt)
                                 (and (consp stmt) (eq (car stmt) :item) (consp (cdr stmt))
                                      (listp (second stmt)))))
                          (let ((*scopes* (if (eq *scopes* :unseen)
                                              :unseen
                                              (cons (loop for stmt in (second x)
                                                          when (item-p stmt)
                                                            append (spliced-items (second stmt)))
                                                    *scopes*))))
                            (dolist (stmt (second x))
                              (walk (if (item-p stmt) (second stmt) stmt)))
                            (walk (cddr x)))))
                       ;; (an item that no block was seen to hold)
                       ((eq (car x) :item)
                        (let ((*scopes* :unseen))
                          (walk (cdr x))))
                       (t (loop for tail on x
                                while (consp tail)
                                do (walk (car tail))))))))
      (walk tree))
    errors))
