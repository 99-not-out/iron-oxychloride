;;;; nodes.lisp -- the kinds of node in the syntax tree (docs/adr/0020)
;;;;
;;;; The tree is plain lists (docs/adr/0003). A node is a list that begins
;;;; with its kind, a keyword, and goes on with its fields: (:binary :add lhs
;;;; rhs). Every kind is declared in this file, once, with its fields in their
;;;; order and what each of them holds. The declarations are the reference of
;;;; the tree, and docs/reference/syntax-tree.md is made from them.
;;;;
;;;; A declaration says what a node may hold for the code that takes it
;;;; apart. The parser makes no more than that, and often less: the body of
;;;; a `while` that it makes is always a block, where the checker and the
;;;; back end take any expression, which a macro written in Lisp may give.
;;;;
;;;; Three things hold the tree to the declarations:
;;;;
;;;; - TREE-FAULT says what is wrong with a tree, if anything is. The suite
;;;;   asks it of the tree of every test program (tests/nodes.lisp), and the
;;;;   checker asks it of the tree that a macro written in Lisp returns.
;;;; - DEFCHECK and DEFGEN, which the checker and the back end are written
;;;;   with, take a node apart with the fields of its declaration, or the
;;;;   compiler is not built (see NODE-TAKEN-APART).
;;;; - WITH-FIELDS takes a node apart by the names of its fields.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; What is declared

(defstruct (node-kind (:constructor make-node-kind (head sort fields named documentation)))
  "A kind of node. FIELDS: each a NODE-FIELD, in their order. NAMED is true
of a kind whose fields are written each after its name, as a property list
is: (:use :imports imports :pub pub)."
  head sort fields named documentation)

(defstruct (node-field (:constructor make-node-field (name holds optional)))
  "A field of a kind of node: its name, what it HOLDS (see TREE-FAULT), and
whether a node may end before it."
  name holds optional)

(defun node-field-key (field)
  "The keyword that FIELD is written after, in a node whose fields are named."
  (intern (symbol-name (node-field-name field)) :keyword))

(defparameter *node-sorts*
  '((expression . "an expression") (pattern . "a pattern") (type . "a type")
    (statement . "a statement") (item . "an item")
    (part . "a part of another node"))
  "The sorts that a kind of node is of, each with the words for one of it. A
PART stands only where the declaration of another kind names it.")

(defvar *node-kinds* (make-hash-table :test 'eq)
  "The keyword that a node begins with => its NODE-KIND.")

(defvar *node-kind-order* '()
  "The keywords of the kinds that are declared, the one declared last first.")

(defvar *node-shapes* (make-hash-table :test 'eq)
  "The name of a shape => (words holds documentation): see DEFSHAPE.")

(defvar *placed-fields* '()
  "The fields that the compiler writes in an item when it places the item in
its module, each a NODE-FIELD: see DEFPLACED.")

(defvar *placed-documentation* nil
  "What DEFPLACED was given to say of them.")

(defvar *node-shape-order* '()
  "The names of the shapes that are declared, the one declared last first.")

(defun node-kinds ()
  "The keywords of the kinds of node that are declared, in the order of
their declarations."
  (reverse *node-kind-order*))

(defun node-shapes ()
  "The names of the shapes that are declared, in the order of their
declarations."
  (reverse *node-shape-order*))

(defun declare-node (head sort fields documentation)
  (assert (keywordp head))
  (assert (assoc sort *node-sorts*) () "~S is no sort of node" sort)
  (let ((named (eq (first fields) '&key))
        (optional nil)
        (declared '()))
    ;; (what the compiler writes in an item, it writes after a name)
    (assert (or named (not (eq sort 'item))) () "~S is an item, and the fields of an item are named" head)
    (dolist (field (if named (rest fields) fields))
      (cond ((eq field '&optional)
             (assert (not named) () "the fields of ~S are named, and any of them may be left out" head)
             (setf optional t))
            (t (destructuring-bind (name holds) field
                 (push (make-node-field name holds optional) declared)))))
    (setf (gethash head *node-kinds*)
          (make-node-kind head sort (nreverse declared) named documentation))
    (pushnew head *node-kind-order*)
    head))

(defmacro defnode (head sort fields documentation)
  "Declare the kind of node that begins with HEAD. SORT is what such a node
is: EXPRESSION, PATTERN, TYPE, STATEMENT, ITEM, or PART for one that stands
only where another declaration names it. FIELDS are its fields in their
order, each (name holds): what a field holds is written as TREE-FAULT reads
it. Those after &OPTIONAL may be left off the end of a node. If FIELDS
begins with &KEY, the fields are written each after its name, in any order,
and one that is not written is NIL."
  `(declare-node ,head ',sort ',fields ,documentation))

(defmacro defplaced (fields documentation)
  "Declare FIELDS, each (name holds), as what the compiler writes in an item
when it places the item in its module (see PLACE-ITEM): a node of the sort
ITEM may have them beside the fields of its kind. The tree that a macro
written in Lisp is handed has them, and so has the one that it hands back."
  `(setf *placed-fields* (loop for (name holds) in ',fields
                               collect (make-node-field name holds nil))
         *placed-documentation* ,documentation))

(defun node-kind-all-fields (kind)
  "The fields that a node of KIND may have: those of its kind, and for an
item those that the compiler writes in it when it places it."
  (if (eq (node-kind-sort kind) 'item)
      (append (node-kind-fields kind)
              (remove-if (lambda (placed)
                           (find (node-field-name placed) (node-kind-fields kind) :key #'node-field-name))
                         *placed-fields*))
      (node-kind-fields kind)))

(defmacro defshape (name words holds documentation)
  "Declare NAME as a word for what a field HOLDS, where that is no node but
has parts of its own: a parameter is a pattern and a type. WORDS say one of
them, as a message does: \"a parameter\"."
  `(progn
     (setf (gethash ',name *node-shapes*) (list ,words ',holds ,documentation))
     (pushnew ',name *node-shape-order*)
     ',name))

;;; ------------------------------------------------------------------
;;; Saying it

(defun shown-node (x)
  "X as a message shows it: as Lisp prints it, on one line, and no more of
it than a line has room for. (Cut short both ways, so one that holds itself
is shown as well.)"
  (let ((*print-length* 8) (*print-level* 4) (*print-pretty* nil) (*print-circle* nil)
        (*print-readably* nil) (*print-escape* t) (*print-case* :upcase)
        (*print-base* 10) (*print-radix* nil))
    (prin1-to-string x)))

(defun words-in-a-row (words)
  "WORDS in a row, as English has them: \"A\", \"A and B\", \"A, B and C\"."
  (format nil "~{~A~#[~; and ~:;, ~]~}" words))

(defun holds-words (holds)
  "What a field HOLDS, in the words of a message: \"an expression\"."
  (cond ((keywordp holds) (format nil "a ~S" holds))
        ((symbolp holds)
         (or (cdr (assoc holds *node-sorts*))
             (cdr (assoc holds '((string . "a string") (integer . "an integer") (number . "a number")
                                 (keyword . "a keyword") (boolean . "T or NIL")
                                 (character . "a character") (vector . "a vector")
                                 (anything . "anything"))))
             (first (gethash holds *node-shapes*))
             (error "~S is nothing that a field is declared to hold" holds)))
        (t (ecase (first holds)
             (optional (format nil "~A or NIL" (holds-words (second holds))))
             (list "a list")
             (tuple (format nil "a list of ~D" (length (rest holds))))
             (pair "a pair")
             (headed (format nil "a list that begins with ~S" (second holds)))
             (plist "a list of names and what they have")
             (member (format nil "one of ~A"
                             (words-in-a-row (mapcar #'prin1-to-string (rest holds)))))
             (satisfies (third holds))
             (or (format nil "~{~A~^ or ~}" (mapcar #'holds-words (rest holds))))))))

(defun node-field-words (kind)
  "The names of the fields of KIND, in a row."
  (words-in-a-row (mapcar #'node-field-name (node-kind-fields kind))))

;;; ------------------------------------------------------------------
;;; Checking a tree

(defvar *nodes-above*)                  ; the nodes that the one being gone through is inside
(defvar *nodes-done*)                   ; those that have been gone through, with no fault
(defvar *nodes-seen*)                   ; NIL, or a table: a kind => how many nodes of it

(defun tree-fault (tree holds &key seen)
  "What is wrong with TREE, in a line that names the node and says how it is
wrong; or NIL, if nothing is. TREE is to be what a field that HOLDS it would
be: EXPRESSION, ITEM, PROGRAM for what PARSE returns. The first fault that
is found is the one that is said. SEEN, a table, is given how many nodes the
tree has of each kind.

What a field holds is one of these:

  EXPRESSION, PATTERN, TYPE, STATEMENT, ITEM   a node of that sort
  a keyword                                    a node of that kind
  STRING, INTEGER, NUMBER (an integer, a ratio or a float), KEYWORD,
  CHARACTER, VECTOR, BOOLEAN (T or NIL), ANYTHING
  (OPTIONAL x)                                 an x, or NIL
  (LIST x)                                     a list, each of it an x
  (TUPLE x y ...)                              a list of an x, a y, ...
  (PAIR x y)                                   a cons of an x and a y
  (HEADED keyword x)                           a cons of the keyword and an x
  (PLIST (name x) ...)                         names, each with its x after it
  (MEMBER a b ...)                             one of these
  (SATISFIES function words)                   what the function is true of,
                                               which the words say: a module
  (OR x y ...)                                 any of these
  the name of a shape                          what DEFSHAPE gave it"
  (let ((*nodes-above* (make-hash-table :test 'eq))
        (*nodes-done* (make-hash-table :test 'eq))
        (*nodes-seen* seen))
    (catch 'tree-fault
      (check-held tree holds nil nil)
      nil)))

(defun fault (control &rest arguments)
  (throw 'tree-fault (apply #'format nil control arguments)))

(defun misplaced (value words field node)
  "VALUE is where what WORDS say is to be: in FIELD of NODE, if in any."
  (fault "~A stands where ~A is to be~@[, in the ~A of ~A~]"
         (shown-node value) words
         (and field (node-field-name field)) (and field (shown-node node))))

(defun ends-as-a-list (x)
  "How long the list X is; or NIL if it is no list, or one with no end, or
one that ends with something other than NIL."
  (and (listp x) (ignore-errors (list-length x))))

(defun node-of-sort-p (value sort)
  (and (consp value)
       (let ((kind (gethash (car value) *node-kinds*)))
         (and kind (eq (node-kind-sort kind) sort)))))

(defun node-of-no-kind-p (value)
  "Is VALUE a list that begins as a node does, with a keyword that is no kind
of node?"
  (and (consp value) (keywordp (car value))
       (not (gethash (car value) *node-kinds*))))

(defun holds-at-a-glance (value holds)
  "Does VALUE look like what HOLDS says, before its parts are looked at? (Of
several things that a field may hold, the one that it is taken for.)"
  (cond ((keywordp holds) (and (consp value) (eq (car value) holds)))
        ((symbolp holds)
         (case holds
           (anything t)
           (string (stringp value))
           (integer (integerp value))
           (number (realp value))
           (keyword (keywordp value))
           (boolean (member value '(t nil)))
           (character (characterp value))
           (vector (and (vectorp value) (not (stringp value))))
           (t (cond ((assoc holds *node-sorts*) (node-of-sort-p value holds))
                    ((gethash holds *node-shapes*)
                     (holds-at-a-glance value (second (gethash holds *node-shapes*))))
                    (t (error "~S is nothing that a field is declared to hold" holds))))))
        (t (ecase (first holds)
             (optional (or (null value) (holds-at-a-glance value (second holds))))
             (list (listp value))
             (tuple (eql (ends-as-a-list value) (length (rest holds))))
             (pair (consp value))
             (headed (and (consp value) (eq (car value) (second holds))))
             (plist (listp value))
             (member (and (member value (rest holds)) t))
             ;; (a function of the compiler's, which is not there yet when
             ;; this file is compiled)
             (satisfies (and (funcall (second holds) value) t))
             (or (cl:some (lambda (one) (holds-at-a-glance value one)) (rest holds)))))))

(defun check-held (value holds field node &optional words)
  "VALUE is to be what HOLDS says: throw what is wrong with it, if anything
is. It is in FIELD of NODE, or in nothing if they are NIL. WORDS say what
was to be there, where HOLDS is how a shape is made up and the shape has a
name."
  (flet ((misplaced-here () (misplaced value (or words (holds-words holds)) field node))
         (of-no-kind ()
           (fault "~A begins with ~S, which is no kind of node" (shown-node value) (car value))))
    (cond
      ((keywordp holds)
       (if (and (consp value) (eq (car value) holds))
           (check-node value)
           (misplaced-here)))
      ((symbolp holds)
       (cond ((assoc holds *node-sorts*)
              (cond ((node-of-sort-p value holds) (check-node value))
                    ((node-of-no-kind-p value) (of-no-kind))
                    (t (misplaced-here))))
             ((gethash holds *node-shapes*)
              (destructuring-bind (shape-words shape-holds documentation) (gethash holds *node-shapes*)
                (declare (ignore documentation))
                (check-held value shape-holds field node shape-words)))
             ((holds-at-a-glance value holds))
             (t (misplaced-here))))
      (t
       (ecase (first holds)
         (optional
          (when value (check-held value (second holds) field node words)))
         (list
          (unless (ends-as-a-list value) (misplaced-here))
          (dolist (each value) (check-held each (second holds) field node)))
         (tuple
          (unless (eql (ends-as-a-list value) (length (rest holds))) (misplaced-here))
          (loop for each in value
                for one in (rest holds)
                do (check-held each one field node)))
         (pair
          (unless (consp value) (misplaced-here))
          (check-held (car value) (second holds) field node)
          (check-held (cdr value) (third holds) field node))
         (headed
          (unless (and (consp value) (eq (car value) (second holds))) (misplaced-here))
          (check-held (cdr value) (third holds) field node))
         (plist
          (let ((length (ends-as-a-list value)))
            (unless (and length (evenp length)) (misplaced-here))
            (loop for (name nil) on value by #'cddr
                  do (unless (and (keywordp name) (assoc name (rest holds) :test #'string=))
                       (misplaced-here)))
            (loop for (name one) in (rest holds)
                  do (check-held (getf value (intern (symbol-name name) :keyword)) one field node))))
         (member
          (unless (member value (rest holds)) (misplaced-here)))
         (satisfies
          (unless (holds-at-a-glance value holds) (misplaced-here)))
         (or
          (let ((one (find-if (lambda (one) (holds-at-a-glance value one)) (rest holds))))
            (cond (one (check-held value one field node))
                  ((and (node-of-no-kind-p value)
                        (cl:some (lambda (one) (assoc one *node-sorts*)) (rest holds)))
                   (of-no-kind))
                  (t (misplaced-here))))))))))

(defun check-node (node)
  "NODE begins with a kind of node that is declared: throw what is wrong with
its fields, or with anything inside them."
  (unless (gethash node *nodes-done*)
    (when (gethash node *nodes-above*)
      (fault "~A holds itself" (shown-node node)))
    (setf (gethash node *nodes-above*) t)
    (let ((kind (gethash (car node) *node-kinds*)))
      (when *nodes-seen* (incf (gethash (car node) *nodes-seen* 0)))
      (if (node-kind-named kind)
          (check-named-fields node kind)
          (check-fields-in-order node kind)))
    (remhash node *nodes-above*)
    (setf (gethash node *nodes-done*) t)))

(defun check-fields-in-order (node kind)
  (let* ((fields (node-kind-fields kind))
         (most (length fields))
         (least (count-if-not #'node-field-optional fields))
         (count (ends-as-a-list (cdr node))))
    (unless count
      (fault "~A does not end as a list does" (shown-node node)))
    (unless (<= least count most)
      (fault "~A has ~D field~:P, where a ~S has ~A~@[: ~A~]"
             (shown-node node) count (node-kind-head kind)
             (cond ((zerop most) "none")
                   ((= least most) (format nil "~D" most))
                   ((= most (1+ least)) (format nil "~D or ~D" least most))
                   (t (format nil "~D to ~D" least most)))
             (and fields (node-field-words kind))))
    (loop for value in (cdr node)
          for field in fields
          do (check-held value (node-field-holds field) field node))))

(defun check-named-fields (node kind)
  (let* ((fields (node-kind-all-fields kind))
         (given (cdr node))
         (count (ends-as-a-list given)))
    (unless (and count (evenp count)
                 (loop for (key nil) on given by #'cddr always (keywordp key)))
      (fault "~A is to be its kind and then its fields, each after its name" (shown-node node)))
    (loop for (key nil . rest) on given by #'cddr
          do (unless (find key fields :key #'node-field-key)
               (fault "~A has ~S, where a ~S has ~A"
                      (shown-node node) key (node-kind-head kind) (node-field-words kind)))
             (when (loop for (later nil) on rest by #'cddr thereis (eq later key))
               (fault "~A has ~S twice" (shown-node node) key)))
    (dolist (field fields)
      (check-held (getf given (node-field-key field)) (node-field-holds field) field node))))

;;; ------------------------------------------------------------------
;;; Taking a node apart

(defun declared-node-kind (head who)
  (or (gethash head *node-kinds*)
      (error "~A is of a ~S, and no kind of node is declared by that name: see src/syntax/nodes.lisp"
             who head)))

(defun node-lambda-list (kind)
  "The fields of KIND as the lambda list that takes a node of it apart."
  (let ((optional nil))
    (loop for field in (node-kind-fields kind)
          when (and (node-field-optional field) (not optional))
            collect '&optional and do (setf optional t)
          collect (node-field-name field))))

(defun node-taken-apart (who head lambda-list)
  "WHO -- DEFCHECK, DEFGEN -- takes a node of the kind HEAD apart with
LAMBDA-LIST: signal an error unless that is its fields as they are declared,
by their names and in their order. So what makes a node and what takes it
apart cannot come to disagree without the compiler failing to build."
  (let ((declared (node-lambda-list (declared-node-kind head who))))
    (unless (and (= (length declared) (length lambda-list))
                 (every #'string= declared lambda-list))
      (error "~A takes a ~S apart as (~{~A~^ ~}), and it is declared with (~{~A~^ ~}): see src/syntax/nodes.lisp"
             who head lambda-list declared))))

(defmacro with-fields ((&rest names) (head node) &body body)
  "Run BODY with each of NAMES bound to the field of that name of NODE,
which is a node of the kind HEAD: (with-fields (lhs rhs) (:binary node) ...).
A name that is no field of the kind is an error where this is expanded. A
field that the node ends before is NIL. Of an item, what the compiler writes
in it is a field as well: (with-fields (name module) (:fn item) ...)."
  (let* ((kind (declared-node-kind head 'with-fields))
         (fields (node-kind-all-fields kind))
         (it (gensym "NODE")))
    `(let ((,it ,node))
       (let ,(loop for name in names
                   for position = (position name fields :key #'node-field-name :test #'string=)
                   do (unless position
                        (error "~A is no field of a ~S, which has ~A"
                               name head (node-field-words kind)))
                   collect `(,name ,(if (node-kind-named kind)
                                        `(getf (cdr ,it) ,(node-field-key (nth position fields)))
                                        `(nth ,position (cdr ,it)))))
         ,@body))))

;;; ------------------------------------------------------------------
;;; The shapes: what a field holds that is no node, and has parts

(defshape program "a program"
  (list (or item statement expression))
  "What `rust:parse` returns: the items, then the statements that are in no
item, then the expression that the text ends with, if it ends with one.")

(defshape visibility "a visibility"
  (or (member nil :pub) (headed :in (list string)) (satisfies module-p "a module"))
  "Who may name an item or a field: NIL for nobody outside its module, `:pub`
for `pub`, and `(:in . path)` for `pub(crate)`, `pub(super)` and
`pub(in path)`, with the path as it was written. Once the compiler has
placed a struct, such a path on one of its fields is the module that the
path names.")

(defshape attribute "an attribute"
  (list string)
  "An attribute, `#[derive(Debug, Clone)]`, as the words inside it:
`(\"derive\" \"Debug\" \"Clone\")`. A `#[cfg(...)]` is answered as it is read
and leaves no attribute.")

(defshape generic "a type parameter"
  (tuple string (list type) (optional type) (optional type))
  "A type parameter of a function, a struct, an enum or an impl, `T: Clone =
u8`: its name, its bounds, and the type that it is when none is given. A const
parameter, `const N: usize = 4`, has no bounds, and the type of its values
after that.")

(defshape alias-parameter "a type parameter"
  (tuple string (optional type) (optional type))
  "A type parameter of a type alias or of a trait, `Rhs = Self`: its name,
and the type that it is when none is given. A const parameter, `const N:
usize`, has the type of its values after that.")

(defshape where-clause "a clause of a `where`"
  (tuple type (list type))
  "`Option<T>: Debug` after `where`: the type, and its bounds.")

(defshape parameter "a parameter"
  (tuple pattern type)
  "A parameter of a function, `(a, b): (u8, u8)`: its pattern, and its type.
`self` is not among the parameters: `:fn` has a field for it.")

(defshape closure-parameter "a parameter of a closure"
  (tuple pattern (optional type))
  "A parameter of a closure, `n` or `n: u8`: its pattern, and its type if it
is given one.")

(defshape field "a field of a struct"
  (tuple string type visibility)
  "A field as a struct or a variant declares it: its name, its type, and who
may name it. The fields of a tuple struct are named \"0\", \"1\" and so on.")

(defshape variant "a variant of an enum"
  (plist (name string) (style (member :unit :tuple :named)) (fields (list field))
         (disc (optional expression)) (attrs (list attribute)))
  "A variant: its name; whether it is written `Name`, `Name(..)` or
`Name { .. }`; its fields; the number that it is given, `Name = 3` or `Name(..)
= 3`; and its attributes. Each is written after its name: `(:name \"Dot\" :style :unit
:fields nil :attrs nil)`.")

(defshape import "an import"
  (tuple (list string) (optional string) boolean)
  "One path of a `use`: its names, the name after `as` if there is one, and
whether it ends with `*`. `use a::{b, c as d};` has two of them.")

(defshape field-value "a field with its value"
  (tuple string expression)
  "`x: 1` in a struct literal: the field's name, and its value. `x` alone is
the name and the path `x`.")

(defshape field-pattern "a field with its pattern"
  (tuple string pattern)
  "`x: 0` in a struct pattern: the field's name, and its pattern. `x` alone
is the name and a binding of `x`.")

(defshape arm "an arm of a match"
  (tuple pattern (optional expression) expression)
  "`pattern if guard => body`: the pattern, the guard if there is one, and
the body.")

(defshape position "a line and a column"
  (pair integer integer)
  "Where something was written: `(line . column)`, both counted from 1.")

(defshape file-text "the text of a file"
  (tuple string string integer)
  "The text that something was read from, where that is not the text of the
program itself: the text, the name that its file is shown by, and the line
that the text begins at.")

;;; ------------------------------------------------------------------
;;; Expressions

(defnode :lit-int expression ((value integer) (suffix (optional keyword)))
  "A whole number, `42` or `42u8`. SUFFIX is the type written after it, as a
keyword: `:u8`.")

(defnode :lit-float expression ((value number) (suffix (optional keyword)))
  "A number with a point or an exponent, `2.5` or `1e3f32`. The parser gives
VALUE exactly as it was written, as a ratio where it is no integer: 5/2. A
macro may give a float of Lisp's. SUFFIX is `:f32` or `:f64`.")

(defnode :lit-bool expression ((value boolean))
  "`true` or `false`.")

(defnode :lit-char expression ((value character))
  "A character, `'a'`.")

(defnode :lit-str expression ((value string))
  "A string, `\"fathoms\"`, with its escapes read.")

(defnode :lit-bytes expression ((value vector))
  "A byte string, `b\"fathoms\"`: a vector of its bytes.")

(defnode :path expression ((segs (list string)) (targs (list type)) &optional (type-targs (list type)))
  "A name, `depth`, or a path, `Vec::new`. TARGS are the types that the last
name is given, `parse::<u8>`; TYPE-TARGS are those of the type before it,
`Vec::<u8>::new`.")

(defnode :qpath expression ((ty-syn type) (trait-syn (optional type)) (name string)
                            &optional (targs (list type)))
  "`<Type as Trait>::name`, or `<Type>::name` with no trait.")

(defnode :unary expression ((op (member :neg :not :deref)) (operand expression))
  "`-x`, `!x` or `*x`.")

(defnode :binary expression
    ((op (member :add :sub :mul :div :rem :and :or :eq :ne :lt :gt :le :ge
                 :bit-and :bit-or :bit-xor :shl :shr))
     (lhs expression) (rhs expression))
  "`lhs + rhs`, and everything else that is written between two operands:
arithmetic, `&&` and `||`, the comparisons, and the operators on bits.")

(defnode :assign expression ((lhs expression) (rhs expression))
  "`lhs = rhs`.")

(defnode :op-assign expression
    ((op (member :add :sub :mul :div :rem :bit-and :bit-or :bit-xor :shl :shr))
     (lhs expression) (rhs expression))
  "`lhs += rhs`, and the rest of its kind.")

(defnode :ref expression ((mut boolean) (operand expression) &optional (raw boolean))
  "`&x`, or `&mut x` where MUT is true. RAW: it is what a `&raw const x` or a
`&raw mut x` makes its pointer of, the :CAST around it, and lends nothing.")

(defnode :cast expression ((operand expression) (syn type))
  "`x as u8`.")

(defnode :pinned expression ((operand expression))
  "`pin!(x)`: OPERAND is a `&mut {x}`, which is pinned where it is.")

(defnode :try expression ((operand expression))
  "`x?`.")

(defnode :range expression ((lo (optional expression)) (hi (optional expression)) (inclusive boolean))
  "`lo..hi`, or `lo..=hi` where INCLUSIVE is true. Either end may be left
out: `..` is a range with neither.")

(defnode :field expression ((base expression) (name string))
  "`base.name`; and `pair.0`, where NAME is \"0\".")

(defnode :index expression ((base expression) (index expression))
  "`base[index]`.")

(defnode :call expression ((callee expression) (args (list expression)))
  "`callee(args)`.")

(defnode :method-call expression ((recv expression) (name string) (targs (list type))
                                  (args (list expression)))
  "`recv.name(args)`. TARGS are the types that the method is given:
`.collect::<Vec<u8>>()`.")

(defnode :macro expression ((name string) (args (list expression))
                            &optional (texts (list (optional string))))
  "A call of a macro that is the compiler's own, `println!(\"{}\", n)`, or
that Lisp defined. (A `macro_rules!` macro leaves no node: what it writes is
read where its call was.) TEXTS has the text of each argument, for the
macros that say theirs again: `dbg!` and `assert!`.")

(defnode :tuple expression ((elements (list expression)))
  "`(a, b)`. `()` is a tuple of nothing.")

(defnode :array expression ((elements (list expression)))
  "`[a, b, c]`.")

(defnode :array-repeat expression ((element expression) (count expression))
  "`[element; count]`.")

(defnode :vec-repeat expression ((element expression) (count expression))
  "`vec![element; count]`.")

(defnode :struct-lit expression ((segs (list string)) (fields (list field-value))
                                 (base (optional expression)) &optional (targs (list type)))
  "`Point { x: 1, ..base }`. SEGS is the path of the struct or of the
variant, and TARGS the types that it is given, `Pair::<u8> { .. }`.")

(defnode :rest expression ()
  "The `..` that ends `Point { x, .. }` with nothing after it: it is what
that `:struct-lit` has as its base. It is right only in a struct that is
assigned to, `Point { x, .. } = p`, which the parser makes a `:let` with a
`:p-struct` of: so the node is left only where it is wrong, for the checker
to say so.")

(defnode :closure expression ((params (list closure-parameter)) (ret (optional type))
                              (body expression) &optional (move (or boolean (list string))))
  "`|a, b: u8| a + b`. RET is the type after `->`; MOVE is true of a
`move` closure, and has the names of what one takes that takes only some of
what it names whole: as the block of an `async |a| ..` does `a`.")

(defnode :async expression ((closure :closure) (whole boolean))
  "`async { body }`, and `async move { body }`: CLOSURE is `|| { body }`, and
`move || { body }`. WHOLE is true of the one that the body of an `async fn` is.")

(defnode :awaited expression ((poll expression))
  "What `x.await` comes to: the `T` of the `Poll<T>` that POLL gives, which is
asked again, each time that the future around it is polled, until it is ready.")

(defnode :context expression ()
  "The `&mut Context` that the `async` block around it is polled with.")

(defnode :block expression ((stmts (list statement)) (tail (optional expression))
                            &optional (unsafe (member nil t :const)))
  "`{ statements; tail }`: TAIL is the expression that the block ends with,
which is its value. UNSAFE is T for an `unsafe { .. }`, and :CONST for a
`const { .. }`, which is no more unsafe than a plain one.")

(defnode :labeled-block expression ((label string) (body expression))
  "`'outer: { ... }`, a block that a `break 'outer` leaves. LABEL is the
name without its quote, \"outer\", as it is in a loop and in a `break`.")

(defnode :if expression ((condition expression) (then expression) (else (optional expression)))
  "`if condition { then } else { else }`. An `else if` is an `:if` as the
ELSE.")

(defnode :if-let expression ((pat pattern) (scrutinee expression) (then expression)
                             (else (optional expression)))
  "`if let pat = scrutinee { then } else { else }`. A condition of several,
`if let Some(n) = a && n > 3 && let Some(m) = b`, is written out: as an `if`
in an `if`, and where there is an `else`, in a `:labeled-block` that ends
with it and that the `then` leaves.")

(defnode :match expression ((scrutinee expression) (arms (list arm)))
  "`match scrutinee { arms }`.")

(defnode :chain-let expression ((pat pattern) (scrutinee expression))
  "`let pat = scrutinee` in the guard of an arm of a `match`, `Some(x) if let
Some(y) = x.get() => ..`: it stands there alone, or is joined by `&&` to what
else the guard asks.")

(defnode :matches expression ((scrutinee expression) (pat pattern) (guard (optional expression)))
  "`matches!(scrutinee, pat if guard)`.")

(defnode :loop expression ((body expression) (label (optional string)))
  "`loop { body }`, or `'label: loop { body }`.")

(defnode :while expression ((condition expression) (body expression) (label (optional string)))
  "`while condition { body }`.")

(defnode :while-let expression ((pat pattern) (scrutinee expression) (body expression)
                                (label (optional string)))
  "`while let pat = scrutinee { body }`.")

(defnode :for expression ((pat pattern) (iter expression) (body expression)
                          (label (optional string)))
  "`for pat in iter { body }`.")

(defnode :break expression ((label (optional string)) (value (optional expression)))
  "`break`, `break 'label`, `break value`.")

(defnode :continue expression ((label (optional string)))
  "`continue`, or `continue 'label`.")

(defnode :return expression ((value (optional expression)))
  "`return`, or `return value`.")

;;; ------------------------------------------------------------------
;;; Patterns

(defnode :p-wild pattern ()
  "`_`.")

(defnode :p-rest pattern ()
  "`..` among the parts of a tuple or of a slice: the ones that are not
named.")

(defnode :p-bind pattern ((name string) (mut boolean) (by-ref (member nil :ref :ref-mut))
                          (sub (optional pattern)))
  "A name that is bound: `n`, `mut n`, `ref n`, `ref mut n`. SUB is the
pattern after `@`: `n @ 1..=9`.")

(defnode :p-lit pattern ((value expression))
  "A literal, `7` or `\"north\"`: VALUE is its node. `-1` is a `:unary` of
one.")

(defnode :p-range pattern ((lo (optional expression)) (hi (optional expression)) (inclusive boolean))
  "`1..=9`, `'a'..'z'`, `..10`, `0..`. Each end is a literal or the path of a
constant.")

(defnode :p-ref pattern ((mut boolean) (sub pattern))
  "`&sub`, or `&mut sub`.")

(defnode :p-tuple pattern ((elements (list pattern)))
  "`(a, b)`.")

(defnode :p-slice pattern ((elements (list pattern)))
  "`[first, .., last]`.")

(defnode :p-path pattern ((segs (list string)) &optional (qpath (optional :qpath)))
  "A path that is matched as it stands: `None`, `Shape::Dot`, a constant.
With QPATH it is the constant of an impl, `<u8 as Limit>::MAX`: SEGS is its
name and QPATH the expression that says whose.")

(defnode :p-tuple-struct pattern ((segs (list string)) (elements (list pattern)))
  "`Some(n)`, `Shape::Circle(r, _)`.")

(defnode :p-struct pattern ((segs (list string)) (fields (list field-pattern)) (rest boolean))
  "`Point { x, y: 0, .. }`. REST is true if it ends with `..`.")

(defnode :p-or pattern ((alternatives (list pattern)))
  "`a | b`.")

;;; ------------------------------------------------------------------
;;; Types
;;;
;;; The lifetimes that a type is written with are not in its node: the
;;; table *LIFETIMES* has them (see lifetimes.lisp).

(defnode :t-path type ((segs (list string)) (args (list (or type :t-binding))))
  "A type by its name: `u8`, `Vec<u8>`, `std::fmt::Result`. ARGS are the
types that it is given.")

(defnode :t-binding part ((name string) (type type))
  "`Item = u32` among the types that a trait is given: `Iterator<Item =
u32>`.")

(defnode :t-ref type ((mut boolean) (referent type))
  "`&T`, or `&mut T`.")

(defnode :t-ptr type ((mut boolean) (referent type))
  "`*const T`, or `*mut T`: a raw pointer.")

(defnode :t-tuple type ((elements (list type)))
  "`(A, B)`. `()` is a tuple of nothing.")

(defnode :t-array type ((element type) (length expression))
  "`[T; 4]`.")

(defnode :t-slice type ((element type))
  "`[T]`.")

(defnode :t-fn type ((params (list type)) (ret type) (trait (optional string))
                      &optional (unsafe boolean))
  "`fn(u8) -> u8`; and `Fn(u8) -> u8`, where TRAIT is \"Fn\", \"FnMut\" or
\"FnOnce\". A function type with nothing after it returns `()`. UNSAFE is true
of `unsafe fn(u8)`.")

(defnode :t-dyn type ((bounds (list type)) (impl boolean))
  "`dyn Shape + Send`; or `impl Shape`, where IMPL is true.")

(defnode :t-async type ((output type))
  "What an `async fn` that is written with `-> T` returns: the future of a `T`.")

(defnode :t-qpath type ((type type) (trait (optional type)) (name string)
                        &optional (args (list type)))
  "`<T as Iterator>::Item`.")

(defnode :t-never type ()
  "`!`.")

(defnode :t-const type ((value expression))
  "The `3` of `first_chunk::<3>()`, and the `{ SLOTS * 2 }` of `Ring<u8, {
SLOTS * 2 }>`: a value among the types that a path is given. One that is only
a name is a `:t-path`, as a type is.")

(defnode :t-infer type ()
  "`_`, a type that is left to be found.")

;;; ------------------------------------------------------------------
;;; Statements

(defnode :let statement ((pat pattern) (ty (optional type)) (init (optional expression))
                         (else (optional expression)))
  "`let pat: ty = init;`, and `let pat = init else { else };`.")

(defnode :expr statement ((expression expression))
  "An expression as a statement: `tally(3);`.")

(defnode :item statement ((item (optional item)))
  "An item that is declared inside a block. ITEM is NIL where what was
written leaves nothing behind.")

;;; ------------------------------------------------------------------
;;; Items
;;;
;;; The fields of an item are written each after its name.

(defplaced
    ((module (optional (satisfies module-p "a module"))) (frames anything)
     (source (optional file-text)))
  "The compiler places every item of a program in its module before it
checks anything, and writes in the item what it found: MODULE, the module
that the item is written in; FRAMES, the `use`s of the blocks around an item
that is inside a function; and SOURCE, in a program of several files, the
text that the item was read from. The `name` of the item is from then on the
name that it has in its module, which for an item inside a function has a
`#` and the name of the function after it: `truck#hold`. A macro that is
written in Lisp is handed its arguments after that, with all of this in
them, and hands an item back as it found it.")

(defnode :fn item
    (&key (name string) (params (list parameter)) (ret (optional type)) (body (optional :block))
          (self (member nil :value :ref :mut)) (pub visibility) (attrs (list attribute))
          (at (optional position)) (generics (list generic)) (where (list where-clause))
          (lifetimes (list (list string))) (self-lifetime (optional string))
          (outlives (list (list string))) (self-hygiene anything) (self-pointer (optional type))
          (async boolean) (unsafe boolean))
  "A function. BODY is NIL for one that a trait or an `extern` block only
declares. SELF says how a method takes `self`: `:value`, `:ref` for `&self`,
`:mut` for `&mut self`; and SELF-POINTER is there for one that is written with
a pointer to a `Self`: the `Rc<Self>` of `self: Rc<Self>` and of `self:
&Rc<Self>`. AT is where its name is written. LIFETIMES are those
it is declared with, each with the ones that it outlives; SELF-LIFETIME is
the one in `&'a self`; OUTLIVES has each type parameter that is bound by
lifetimes, with them. SELF-HYGIENE is there when a macro wrote the `self`.
UNSAFE is true of an `unsafe fn`, and ASYNC of an `async fn`, whose body is
an `async move` block by now, and whose RET is the future that it returns.")

(defnode :struct item
    (&key (name string) (style (member :unit :tuple :named)) (fields (list field))
          (pub visibility) (attrs (list attribute)) (generics (list generic))
          (where (list where-clause)) (lifetimes integer))
  "A struct. STYLE is how it is written: `struct Mark;`, `struct Mark(u8);`
or `struct Mark { depth: u8 }`. LIFETIMES is how many lifetimes it is
declared with.")

(defnode :enum item
    (&key (name string) (variants (list variant)) (pub visibility) (attrs (list attribute))
          (generics (list generic)) (where (list where-clause)) (lifetimes integer))
  "An enum.")

(defnode :impl item
    (&key (type type) (trait (optional type)) (items (list (or :fn :const :assoc-type)))
          (attrs (list attribute)) (generics (list generic)) (where (list where-clause))
          (unsized (list string)) (unsafe boolean))
  "`impl Type { ... }`, or `impl Trait for Type { ... }`. UNSIZED names those
of its type parameters that are `?Sized`. UNSAFE is true of an `unsafe impl`.")

(defnode :trait item
    (&key (name string) (params (list alias-parameter)) (supers (list type))
          (where (list where-clause))
          (items (list (or :fn :const :assoc-type))) (pub visibility) (attrs (list attribute))
          (unsafe boolean) (known (list where-clause)))
  "A trait. SUPERS are the traits after its `:`, and WHERE is what it asks of
its implementors beside, as in `where u64: From<Self>`: with what it asks of
its own parameters where it names them, `trait Store<K: Hash>`, as the clause
`K: Hash`. UNSAFE is true of an `unsafe trait`. KNOWN are those of the clauses
that are known to hold wherever the trait is known to be implemented: what
`trait Names: Iterator<Item: Display>` says of the `Item`, and `type Row:
IntoIterator<Item: Display>;` in it of the `Item` of a `Row`.")

(defnode :assoc-type item
    (&key (name string) (type (optional type)) (bounds (list type)) (generics (list generic))
          (where (list where-clause)) (lifetimes integer))
  "`type Item = u32;` in an impl, or `type Item;` in a trait. BOUNDS is what a
trait asks of it, as in `type Item: Display + Clone;`. GENERICS are the type
parameters that it has of its own, `type Of<T>;`, and LIFETIMES is how many
lifetimes, `type Item<'a>;`.")

(defnode :const item
    (&key (name string) (type type) (value (optional expression)) (pub visibility)
          (mut boolean) (attrs (list attribute)))
  "`const NAME: Type = value;`. VALUE is NIL for one that a trait only
declares.")

(defnode :static item
    (&key (name string) (type type) (value (optional expression)) (pub visibility)
          (mut boolean) (attrs (list attribute)) (thread-local boolean))
  "`static NAME: Type = value;`, or `static mut`. THREAD-LOCAL is true of one
that a `thread_local!` declares.")

(defnode :type-alias item
    (&key (name string) (params (list alias-parameter)) (type type) (pub visibility)
          (attrs (list attribute)))
  "`type Name<T> = Type;`.")

(defnode :use item (&key (imports (list import)) (pub visibility) (extern-crate boolean))
  "`use path;`. EXTERN-CRATE is true of `extern crate alloc;`, which makes
the crate a name as a `use` of it would, and for all of the crate where it
is written in the crate itself.")

(defnode :mod item
    (&key (name string) (file boolean) (items (list item)) (pub visibility)
          (attrs (list attribute)) (source (optional file-text)))
  "A module. FILE is true of `mod name;` for as long as its file has not
been read. When it has, ITEMS are the items of the file, and SOURCE is its
text.")

(defnode :extern-lisp item (&key (fns (list :fn)))
  "`extern \"Lisp\" { fn ...; }`: functions that are Lisp's, declared with
the types that Rust is to take them for.")

(defnode :thread-locals item (&key (items (list :static)))
  "`thread_local! { static ...; }`, inside a block.")

;;; ------------------------------------------------------------------
;;; The page of the documentation that is made from the declarations

(defun reference-form (form)
  "FORM as a page shows it: as it is written in a Lisp file."
  (let ((*print-case* :downcase) (*print-pretty* nil) (*print-length* nil) (*print-level* nil)
        (*package* (find-package :clrust.compiler)))
    (prin1-to-string form)))

(defun reference-text (documentation &optional fields)
  "A docstring as a line of a page: its lines put end to end, and each name
of FIELDS that it has in capitals, as a docstring names a field, written as
the page writes a field."
  (let ((words '()) (word (make-string-output-stream)))
    (flet ((end-word ()
             (let ((text (get-output-stream-string word)))
               (when (plusp (length text)) (push text words)))))
      (loop for c across documentation
            do (if (member c '(#\Space #\Newline))
                   (end-word)
                   (write-char c word)))
      (end-word))
    (format nil "~{~A~^ ~}"
            (loop with quoted = nil     ; between two backquotes: what is there is Rust
                  for word in (nreverse words)
                  collect (let* ((end (or (position-if-not (lambda (c) (or (upper-case-p c) (char= c #\-)))
                                                           word)
                                          (length word)))
                                 (field (and (not quoted)
                                             (find (subseq word 0 end) fields
                                                   :key (lambda (field) (symbol-name (node-field-name field)))
                                                   :test #'string=))))
                            (when (oddp (count #\` word)) (setf quoted (not quoted)))
                            (if field
                                (format nil "`~A`~A" (reference-form (node-field-name field))
                                        (subseq word end))
                                word))))))

(defun write-node-reference (&optional (out *standard-output*))
  "Write docs/reference/syntax-tree.md to OUT: the page that has every kind
of node, as this file declares it. tests/nodes.lisp fails where the page is
not what this writes, and writes it again when it is asked to."
  (format out "# The syntax tree

clrust reads Rust into a tree of plain lists. `rust:parse` returns that tree,
`:ast` at the prompt prints it, and a macro that is written in Lisp with
`rust:define-rust-macro` is handed trees and returns one
([Lisp and Rust together](../lisp-interop.md#macros-written-in-lisp)).

```lisp
(rust:parse \"feet / 6\")
;; => ~S
```

A node is a list that begins with its kind, a keyword, and goes on with its
fields in their order. This page has every kind of node there is. It is made
from the declarations in `src/syntax/nodes.lisp`
([decision 0020](../adr/0020-the-kinds-of-node-are-declared.md)), and the
suite fails if it is not what they give.

A tree that a macro returns is checked against these declarations before it
is used. One that does not fit is refused where the macro was called, and
the error says which node is wrong, and how. Of a macro that returned
`~A`, it says:

```
~A
```

A declaration says what a node may hold. The parser makes no more than that,
and often less: the body of a `while` that it makes is always a `:block`,
and a macro may give any expression there. An item holds more than the
parser gave it once the compiler has placed it, which it has when a macro is
handed the item: see [Items](#items).

## How a field is described

| | |
| --- | --- |
| `expression`, `pattern`, `type`, `statement`, `item` | a node of that sort |
| a keyword, `:block` | a node of that kind |
| `string`, `integer`, `keyword`, `character`, `vector` | what Lisp calls so |
| `number` | an integer, a ratio or a float |
| `boolean` | `t` or `nil` |
| `anything` | whatever is there |
| `(optional x)` | an `x`, or `nil` |
| `(list x)` | a list, each of it an `x` |
| `(tuple x y)` | a list of an `x` and a `y` |
| `(pair x y)` | a cons of an `x` and a `y` |
| `(headed :in x)` | a cons of `:in` and an `x` |
| `(plist (name x))` | names as keywords, each with its `x` after it |
| `(member a b)` | `a` or `b` |
| `(satisfies f \"a module\")` | what the function `f` of the compiler is true of, which the words say |
| `(or x y)` | an `x` or a `y` |
| any other name | one of the [shapes](#shapes) at the end of the page |

A field after `&optional` may be left off the end of a node. Where the
fields come after `&key`, each is written after its name, as a keyword, in
any order, and one that is not written is `nil`.
"
          (parse "feet / 6")
          (reference-form '(:binary :div (:lit-int 6 nil)))
          (tree-fault '(:binary :div (:lit-int 6 nil)) 'expression))
  (loop for (sort heading) in '((expression "Expressions") (pattern "Patterns") (type "Types")
                                (statement "Statements") (item "Items")
                                (part "Parts of other nodes"))
        do (format out "~%## ~A~%~%" heading)
           (when (eq sort 'item)
             (format out "The fields of an item are written each after its name.~%~%~A~%~%"
                     (reference-text *placed-documentation* *placed-fields*))
             (dolist (field *placed-fields*)
               (format out "- `~A`: `~A`~%"
                       (reference-form (node-field-name field))
                       (reference-form (node-field-holds field))))
             (format out "~%The kinds of item:~%~%"))
           (dolist (head (node-kinds))
             (let* ((kind (gethash head *node-kinds*))
                    (fields (node-kind-fields kind)))
               (when (eq (node-kind-sort kind) sort)
                 (format out "- **`~A`**: ~A~%"
                         (reference-form
                          (cons head (if (node-kind-named kind)
                                         (cons '&key (mapcar #'node-field-name fields))
                                         (node-lambda-list kind))))
                         (reference-text (node-kind-documentation kind) fields))
                 (dolist (field fields)
                   (format out "  - `~A`: `~A`~%"
                           (reference-form (node-field-name field))
                           (reference-form (node-field-holds field))))))))
  (format out "~%## Shapes~%~%What a field holds that is no node, and has parts of its own.~%~%")
  (dolist (name (node-shapes))
    (destructuring-bind (words holds documentation) (gethash name *node-shapes*)
      (declare (ignore words))
      (format out "- **`~A`**: `~A`. ~A~%"
              (reference-form name) (reference-form holds) (reference-text documentation)))))
