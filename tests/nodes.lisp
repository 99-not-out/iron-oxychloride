;;;; nodes.lisp -- the syntax tree against the declarations of its nodes
;;;; (docs/adr/0020). Every program of the tests and the examples is parsed,
;;;; and its tree is gone through: each node has to be of a kind that
;;;; src/syntax/nodes.lisp declares, with the fields that the declaration
;;;; gives it. And each kind that is declared has to be made by one of those
;;;; programs: a declaration is of something. Then every program that is to
;;;; compile is compiled, those of tests/files with the files of their
;;;; modules, and its tree is gone through again as the compiler leaves it:
;;;; it writes in an item where the item is, and that is declared as well.
;;;;
;;;; Before that, what the check itself says of a tree that is wrong, and that
;;;; the page of the documentation which is made from the declarations is
;;;; what they give now. Run by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/nodes.lisp
;;;;
;;;; With CLRUST_NODES_PAGE=write, the page is written again and nothing is
;;;; checked.

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-nodes-test (:use :cl))
(in-package :clrust-nodes-test)

(defvar *here* (merge-pathnames "../" (make-pathname :name nil :type nil :defaults *load-truename*)))
(defvar *page* (merge-pathnames "docs/reference/syntax-tree.md" *here*))

(defun page-now ()
  "The page, as the declarations give it."
  (with-output-to-string (out) (clrust::write-node-reference out)))

(when (equal (sb-ext:posix-getenv "CLRUST_NODES_PAGE") "write")
  (with-open-file (out *page* :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (page-now) out))
  (format t "wrote ~A~%" (enough-namestring *page* *here*))
  (sb-ext:exit :code 0))

(defvar *failures* '())

(defmacro check (name form expected)
  `(let ((got (handler-case ,form
                (error (e) (list :error (remove #\Newline (princ-to-string e))))))
         (expected ,expected))
     (unless (equal got expected)
       (push (format nil "~A~%    got      ~S~%    expected ~S" ,name got expected) *failures*))))

(defun fault (tree &optional (kind 'clrust::expression))
  (clrust::tree-fault tree kind))

;;; ------------------------------------------------------------------
;;; What is said of a tree that is wrong

(check "what the parser makes has no fault"
       (mapcar #'fault (clrust::parse "feet / 6"))
       '(nil))

(check "what is no node at all"
       (fault 42)
       "42 stands where an expression is to be")

(check "a list that begins with no kind of node"
       (fault '(:frob 1))
       "(:FROB 1) begins with :FROB, which is no kind of node")

(check "a node of another sort than the place is for"
       (fault '(:t-infer))
       "(:T-INFER) stands where an expression is to be")

(check "a node with a field too few"
       (fault '(:binary :mul (:path ("x") nil)))
       "(:BINARY :MUL (:PATH (\"x\") NIL)) has 2 fields, where a :BINARY has 3: OP, LHS and RHS")

(check "and with one too many"
       (fault '(:try (:path ("x") nil) nil))
       "(:TRY (:PATH (\"x\") NIL) NIL) has 2 fields, where a :TRY has 1: OPERAND")

(check "a field that may be left out is one that may be left out"
       (list (fault '(:path ("x") nil))
             (fault '(:path ("Vec" "new") nil ((:t-path ("u8") nil))))
             (fault '(:path ("x") nil nil nil)))
       '(nil nil
         "(:PATH (\"x\") NIL NIL NIL) has 4 fields, where a :PATH has 2 or 3: SEGS, TARGS and TYPE-TARGS"))

(check "a field that holds what it is not to hold is named, with the node that it is a field of"
       (fault '(:binary :mul 7 (:lit-int 2 nil)))
       "7 stands where an expression is to be, in the LHS of (:BINARY :MUL 7 (:LIT-INT 2 NIL))")

(check "so is one of the things that a field lists"
       (fault '(:tuple ((:lit-int 1 nil) "two")))
       "\"two\" stands where an expression is to be, in the ELEMENTS of (:TUPLE ((:LIT-INT 1 NIL) \"two\"))")

(check "a node where a list of nodes is to be is taken for the list"
       (fault '(:tuple (:lit-int 1 nil)))
       ":LIT-INT stands where an expression is to be, in the ELEMENTS of (:TUPLE (:LIT-INT 1 NIL))")

(check "and what is no list at all, where one is to be"
       (fault '(:tuple 7))
       "7 stands where a list is to be, in the ELEMENTS of (:TUPLE 7)")

(check "what is wrong deep in a tree is said of the node that has it"
       (fault '(:block ((:let (:p-bind "n" nil nil nil) nil (:unary :neg) nil)) nil))
       "(:UNARY :NEG) has 1 field, where a :UNARY has 2: OP and OPERAND")

(check "a word that is none of those a field may hold"
       (fault '(:unary :twice (:lit-int 1 nil)))
       ":TWICE stands where one of :NEG, :NOT and :DEREF is to be, in the OP of (:UNARY :TWICE (:LIT-INT 1 NIL))")

(check "a part of a node that has parts of its own, and not as many as it is to have"
       (fault '(:match (:path ("n") nil) (((:p-wild) (:lit-int 0 nil)))))
       "((:P-WILD) (:LIT-INT 0 NIL)) stands where an arm of a match is to be, in the ARMS of (:MATCH (:PATH (\"n\") NIL) (((:P-WILD) (:LIT-INT 0 NIL))))")

(check "an item is its kind and then its fields by their names"
       (list (fault (first (clrust::parse "fn one() -> u8 { 1 }")) 'clrust::item)
             (fault '(:use :imports ((("std" "fmt") nil nil)) :pub nil :glob t) 'clrust::item)
             (fault '(:use :imports ((("std" "fmt") nil nil)) :pub) 'clrust::item)
             (fault '(:use :imports ((("std" "fmt") nil nil)) :imports nil) 'clrust::item)
             (fault '(:type-alias :params nil :type (:t-infer) :pub nil) 'clrust::item))
       '(nil
         "(:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB NIL :GLOB T) has :GLOB, where a :USE has IMPORTS, PUB and EXTERN-CRATE"
         "(:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB) is to be its kind and then its fields, each after its name"
         "(:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :IMPORTS NIL) has :IMPORTS twice"
         "NIL stands where a string is to be, in the NAME of (:TYPE-ALIAS :PARAMS NIL :TYPE (:T-INFER) :PUB NIL)"))

(check "a number with a point may be a ratio, as the parser gives it, or a float of Lisp's: but a whole number is an integer"
       (list (fault '(:lit-float 5/2 nil))
             (fault '(:lit-float 0.5 :f32))
             (fault '(:lit-float 2 nil))
             (fault '(:lit-int 2.0 nil)))
       '(nil nil nil
         "2.0 stands where an integer is to be, in the VALUE of (:LIT-INT 2.0 NIL)"))

(check "a tree that holds itself is not gone round for ever"
       (let ((inside (list :unary :neg nil)))
         (setf (third inside) inside)
         (and (search "holds itself" (fault inside)) t))
       t)

(check "nor is a list that has no end, or no proper one"
       (let ((names (list "a" "b")))
         (setf (cddr names) names)
         (list (fault (list :path names nil))
               (fault '(:tuple ((:lit-int 1 nil) . 2)))))
       '("(\"a\" \"b\" \"a\" \"b\" \"a\" \"b\" \"a\" \"b\" ...) stands where a list is to be, in the SEGS of (:PATH (\"a\" \"b\" \"a\" \"b\" \"a\" \"b\" \"a\" \"b\" ...) NIL)"
         "((:LIT-INT 1 NIL) . 2) stands where a list is to be, in the ELEMENTS of (:TUPLE ((:LIT-INT 1 NIL) . 2))"))

(check "a tree that is shared between two places is gone through once"
       (let ((tree '(:lit-int 1 nil)))
         (dotimes (i 200) (setf tree (list :binary :add tree tree)))
         (fault tree))
       nil)

(check "a long node is shown short"
       (fault (list :array (append (loop repeat 40 collect '(:lit-int 1 nil)) (list 2))))
       (format nil "2 stands where an expression is to be, in the ELEMENTS of (:ARRAY (~{~A~^ ~} ...))"
               (loop repeat 8 collect "(:LIT-INT 1 NIL)")))

;;; What a field holds may have parts of its own. Each way of having them is
;;; gone into, and what is wrong inside is found there.

(defun changed (item name value)
  "ITEM, a node whose fields are written after their names, with VALUE as its NAME."
  (let ((copy (copy-list item)))
    (setf (getf (cdr copy) name) value)
    copy))

(defvar *fn* (first (clrust::parse "fn one() -> u8 { 1 }")))
(defvar *use* (first (clrust::parse "use std::fmt;")))
(defvar *enum* (first (clrust::parse "enum Tide { Ebb, Flood }")))

(check "the parts of a part are gone into: the body of an arm, and its guard"
       (list (fault '(:match (:path ("n") nil) (((:p-wild) nil 7))))
             (fault '(:match (:path ("n") nil) (((:p-wild) "calm" (:lit-int 0 nil))))))
       '("7 stands where an expression is to be, in the ARMS of (:MATCH (:PATH (\"n\") NIL) (((:P-WILD) NIL 7)))"
         "\"calm\" stands where an expression is to be, in the ARMS of (:MATCH (:PATH (\"n\") NIL) (((:P-WILD) \"calm\" (:LIT-INT 0 NIL))))"))

(check "so are the two halves of a pair"
       (list (fault (changed *fn* :at '(3 . 4)) 'clrust::item)
             (fault (changed *fn* :at '(3 . "four")) 'clrust::item)
             (fault (changed *fn* :at '("three" . 4)) 'clrust::item)
             (fault (changed *fn* :at 3) 'clrust::item))
       '(nil
         "\"four\" stands where an integer is to be, in the AT of (:FN :NAME \"one\" :PARAMS NIL :RET (:T-PATH (\"u8\") NIL) :BODY ...)"
         "\"three\" stands where an integer is to be, in the AT of (:FN :NAME \"one\" :PARAMS NIL :RET (:T-PATH (\"u8\") NIL) :BODY ...)"
         "3 stands where a line and a column is to be, in the AT of (:FN :NAME \"one\" :PARAMS NIL :RET (:T-PATH (\"u8\") NIL) :BODY ...)"))

(check "and what comes after the word that something begins with"
       (list (fault (changed *use* :pub '(:in "crate" "hold")) 'clrust::item)
             (fault (changed *use* :pub '(:in "crate" 7)) 'clrust::item)
             (fault (changed *use* :pub '(:in . 7)) 'clrust::item))
       '(nil
         "7 stands where a string is to be, in the PUB of (:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB (:IN \"crate\" 7))"
         "7 stands where a list is to be, in the PUB of (:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB (:IN . 7))"))

(check "what is none of the things that a field may hold is said to be none of them"
       (list (fault (changed *use* :pub :pub) 'clrust::item)
             (fault (changed *use* :pub :private) 'clrust::item)
             (fault (changed *use* :pub '(:out "crate")) 'clrust::item)
             (fault (changed *use* :imports '(7)) 'clrust::item))
       '(nil
         ":PRIVATE stands where a visibility is to be, in the PUB of (:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB :PRIVATE)"
         "(:OUT \"crate\") stands where a visibility is to be, in the PUB of (:USE :IMPORTS (((\"std\" \"fmt\") NIL NIL)) :PUB (:OUT \"crate\"))"
         "7 stands where an import is to be, in the IMPORTS of (:USE :IMPORTS (7) :PUB NIL)"))

(check "a part whose parts are written after their names: each is gone into, and a name that it has not is not let by"
       (list (fault (changed *enum* :variants '((:name "Ebb" :style :round :fields nil :disc nil :attrs nil)))
                    'clrust::item)
             (fault (changed *enum* :variants '((:name "Ebb" :style :unit :colour 3))) 'clrust::item)
             (fault (changed *enum* :variants '((:name "Ebb" :style))) 'clrust::item))
       '(":ROUND stands where one of :UNIT, :TUPLE and :NAMED is to be, in the VARIANTS of (:ENUM :NAME \"Tide\" :VARIANTS ((:NAME \"Ebb\" :STYLE :ROUND :FIELDS NIL :DISC NIL ...)) :PUB NIL :ATTRS ...)"
         "(:NAME \"Ebb\" :STYLE :UNIT :COLOUR 3) stands where a variant of an enum is to be, in the VARIANTS of (:ENUM :NAME \"Tide\" :VARIANTS ((:NAME \"Ebb\" :STYLE :UNIT :COLOUR 3)) :PUB NIL :ATTRS ...)"
         "(:NAME \"Ebb\" :STYLE) stands where a variant of an enum is to be, in the VARIANTS of (:ENUM :NAME \"Tide\" :VARIANTS ((:NAME \"Ebb\" :STYLE)) :PUB NIL :ATTRS ...)"))

(check "a field that is to hold a node of one kind holds no other"
       (fault (changed *fn* :body '(:lit-int 1 nil)) 'clrust::item)
       "(:LIT-INT 1 NIL) stands where a :BLOCK is to be, in the BODY of (:FN :NAME \"one\" :PARAMS NIL :RET (:T-PATH (\"u8\") NIL) :BODY ...)")

(check "a string, a character, T or NIL, a vector, a keyword, a number: each is what Lisp calls so"
       (list (fault '(:lit-str 7))
             (fault '(:field (:path ("p") nil) x))
             (fault '(:lit-char "a"))
             (fault '(:lit-bool 1))
             (fault '(:lit-bytes "abc"))
             (fault '(:lit-int 1 "u8"))
             (fault '(:lit-float "2.5" nil)))
       '("7 stands where a string is to be, in the VALUE of (:LIT-STR 7)"
         "X stands where a string is to be, in the NAME of (:FIELD (:PATH (\"p\") NIL) X)"
         "\"a\" stands where a character is to be, in the VALUE of (:LIT-CHAR \"a\")"
         "1 stands where T or NIL is to be, in the VALUE of (:LIT-BOOL 1)"
         "\"abc\" stands where a vector is to be, in the VALUE of (:LIT-BYTES \"abc\")"
         "\"u8\" stands where a keyword is to be, in the SUFFIX of (:LIT-INT 1 \"u8\")"
         "\"2.5\" stands where a number is to be, in the VALUE of (:LIT-FLOAT \"2.5\" NIL)"))

(check "a statement, a pattern and a type each have their places, and nothing else stands in them"
       (list (fault '(:block ((:lit-int 1 nil)) nil))
             (fault '(:if-let (:lit-int 1 nil) (:path ("n") nil) (:block nil nil) nil))
             (fault '(:cast (:path ("n") nil) "u8")))
       '("(:LIT-INT 1 NIL) stands where a statement is to be, in the STMTS of (:BLOCK ((:LIT-INT 1 NIL)) NIL)"
         "(:LIT-INT 1 NIL) stands where a pattern is to be, in the PAT of (:IF-LET (:LIT-INT 1 NIL) (:PATH (\"n\") NIL) (:BLOCK NIL NIL) NIL)"
         "\"u8\" stands where a type is to be, in the SYN of (:CAST (:PATH (\"n\") NIL) \"u8\")"))

(defvar *placed-fn*
  (first (clrust::c-tree (nth-value 1 (clrust::compiled-forms
                                       "fn one() -> u8 { 1 }"
                                       :package (make-package "NODES-PLACED" :use '(:cl))))))
  "A function as the compiler leaves it: placed in its module.")

(check "what the compiler writes in an item when it places it is declared as well, and nothing more may be written"
       (list (loop for (name) on (cdr *placed-fn*) by #'cddr repeat 3 collect name)
             (fault *placed-fn* 'clrust::item)
             (fault (changed *placed-fn* :module 'here) 'clrust::item)
             (fault (changed *fn* :source '("fn one() -> u8 { 1 }" "one.rs" 0)) 'clrust::item)
             (fault (changed *fn* :source "one.rs") 'clrust::item)
             (fault (changed *fn* :crate 'here) 'clrust::item)
             (fault '(:binary :module here :mul (:lit-int 1 nil) (:lit-int 2 nil))))
       '((:module :frames :name)
         nil
         "HERE stands where a module is to be, in the MODULE of (:FN :MODULE HERE :FRAMES NIL :NAME \"one\" :PARAMS ...)"
         nil
         "\"one.rs\" stands where the text of a file is to be, in the SOURCE of (:FN :SOURCE \"one.rs\" :NAME \"one\" :PARAMS NIL :RET ...)"
         "(:FN :CRATE HERE :NAME \"one\" :PARAMS NIL :RET ...) has :CRATE, where a :FN has NAME, PARAMS, RET, BODY, SELF, PUB, ATTRS, AT, GENERICS, WHERE, LIFETIMES, SELF-LIFETIME, OUTLIVES, SELF-HYGIENE, SELF-POINTER, ASYNC and UNSAFE"
         "(:BINARY :MODULE HERE :MUL (:LIT-INT 1 NIL) (:LIT-INT 2 NIL)) has 5 fields, where a :BINARY has 3: OP, LHS and RHS"))

(check "a field that may be left off the end may be written as NIL"
       (list (fault '(:p-path ("None")) 'clrust::pattern)
             (fault '(:p-path ("None") nil) 'clrust::pattern)
             (fault '(:p-path ("None") 7) 'clrust::pattern))
       '(nil nil "7 stands where a :QPATH is to be, in the QPATH of (:P-PATH (\"None\") 7)"))

(check "a node ends as a list does"
       (fault '(:unary :neg . 7))
       "(:UNARY :NEG . 7) does not end as a list does")

(check "a program is items, statements and expressions, in a list"
       (list (fault (clrust::parse "fn one() -> u8 { 1 } let n = one(); n + 1") 'clrust::program)
             (fault '((:p-wild)) 'clrust::program))
       '(nil "(:P-WILD) stands where an item or a statement or an expression is to be"))

;;; ------------------------------------------------------------------
;;; The declarations, and the code that takes nodes apart

(check "a node is taken apart by the names that its declaration gives its fields"
       (list (clrust::with-fields (op rhs) (:binary '(:binary :mul (:lit-int 2 nil) (:lit-int 3 nil)))
               (list op rhs))
             (clrust::with-fields (name pub) (:type-alias '(:type-alias :name "Feet" :params nil
                                                            :type (:t-path ("u32") nil) :pub :pub))
               (list name pub))
             (clrust::with-fields (type-targs) (:path '(:path ("x") nil))
               type-targs))
       '((:mul (:lit-int 3 nil)) ("Feet" :pub) nil))

(check "an item, by the names of what the compiler writes in it as well"
       (clrust::with-fields (module name frames) (:fn *placed-fn*)
         (list (and (clrust::module-p module) t) name frames))
       '(t "one" nil))

(check "by no other name"
       (handler-case (macroexpand-1 '(clrust::with-fields (left) (:binary node) left))
         (error (e) (remove #\Newline (princ-to-string e))))
       "LEFT is no field of a :BINARY, which has OP, LHS and RHS")

(check "the checker and the back end take a node apart as it is declared, or are not built"
       (flet ((refused (form)
                (handler-case (progn (macroexpand-1 form) :built)
                  (error (e) (remove #\Newline (princ-to-string e))))))
         (list (refused '(clrust::defcheck (:binary op lhs) nil))
               (refused '(clrust::defgen (:binary op left right) nil))
               (refused '(clrust::defgen (:path segs targs type-targs) nil))
               (refused '(clrust::defcheck (:frob x) nil))
               (refused '(clrust::defcheck (:binary op lhs rhs) nil))
               (refused '(clrust::defgen (:path segs targs &optional type-targs) nil))))
       '("DEFCHECK takes a :BINARY apart as (OP LHS), and it is declared with (OP LHS RHS): see src/syntax/nodes.lisp"
         "DEFGEN takes a :BINARY apart as (OP LEFT RIGHT), and it is declared with (OP LHS RHS): see src/syntax/nodes.lisp"
         "DEFGEN takes a :PATH apart as (SEGS TARGS TYPE-TARGS), and it is declared with (SEGS TARGS &OPTIONAL TYPE-TARGS): see src/syntax/nodes.lisp"
         "DEFCHECK is of a :FROB, and no kind of node is declared by that name: see src/syntax/nodes.lisp"
         :built :built))

;;; ------------------------------------------------------------------
;;; The page that is made from the declarations

(let ((page (and (probe-file *page*)
                 (with-open-file (in *page* :external-format :utf-8)
                   (let ((text (make-string (file-length in))))
                     (subseq text 0 (read-sequence text in)))))))
  (unless (equal page (page-now))
    (push (format nil "docs/reference/syntax-tree.md is not what the declarations give: write it again with~%    ~
                       CLRUST_NODES_PAGE=write sbcl --noinform --non-interactive --load tests/nodes.lisp")
          *failures*)))

;;; ------------------------------------------------------------------
;;; Every program

(defvar *programs* 0)
(defvar *refused* 0)
(defvar *compiled* 0)
(defvar *seen* (make-hash-table :test 'eq) "A kind of node => how many of it the programs have.")

(defun tree-of (file)
  "The tree of the program in FILE, with the files of its modules; or NIL and
what the parser said, if it refused the program."
  (let ((clrust::*source-file* file)
        (clrust::*source-name* nil))
    (handler-case (values (clrust::parse (clrust::read-file file)))
      (rust:rust-compile-error (e) (values nil (remove #\Newline (princ-to-string e)))))))

(defun go-through (pattern &key (must-parse t))
  "Check the tree of every program that PATTERN names. With MUST-PARSE, one
that the parser refuses is a failure; without, it is one that says nothing.
Anything else that goes wrong in reading one is a failure."
  (let ((files (directory (merge-pathnames pattern *here*))))
    (unless files
      (push (format nil "there is no program at ~A" pattern) *failures*))
    (dolist (file files)
      (let ((name (enough-namestring file *here*)))
        (multiple-value-bind (tree said)
            (handler-case (tree-of file)
              (error (e)
                (push (format nil "~A was not read: ~A" name (remove #\Newline (princ-to-string e)))
                      *failures*)
                (values nil nil)))
          (cond (said
                 (if must-parse
                     (push (format nil "~A was not parsed: ~A" name said) *failures*)
                     (incf *refused*)))
                (tree
                 (incf *programs*)
                 (let ((fault (clrust::tree-fault tree 'clrust::program :seen *seen*)))
                   (when fault
                     (push (format nil "~A: ~A" name fault) *failures*))))))))))

(go-through "tests/*.rs")
(go-through "tests/unit/*.rs")
(go-through "examples/*.rs")
(go-through "bench/*.rs")
;; (a program that is to be refused may be one that the parser refuses)
(go-through "tests/refuse/*.rs" :must-parse nil)
(go-through "tests/unit/refuse/*.rs" :must-parse nil)

(let ((idle (remove-if (lambda (kind) (gethash kind *seen*)) (clrust::node-kinds))))
  (when idle
    (push (format nil "no program of the tests makes a node of ~:[these kinds~;this kind~], so nothing ~
                       says that ~:*~:[they are~;it is~] declared as ~:*~:[they are~;it is~] made: ~{~S~^ ~}"
                  (null (cdr idle)) idle)
          *failures*)))

;;; The trees again, as the compiler leaves them. It writes in an item where
;;; the item is, and a macro that is written in Lisp is handed the tree with
;;; that in it: so what is written there has to be declared as well.

(defun go-through-compiled (pattern &key tests)
  "Compile every program that PATTERN names, and check its tree as it is then.
With TESTS, as `clrust test` compiles it: with its #[test] functions."
  (let ((files (directory (merge-pathnames pattern *here*))))
    (unless files
      (push (format nil "there is no program at ~A" pattern) *failures*))
    (dolist (file files)
      (let ((name (enough-namestring file *here*)))
        (handler-case
            (let* ((compilation
                     (handler-bind ((warning #'muffle-warning))
                       (let ((rust:*cfg* (if tests (cons "test" rust:*cfg*) rust:*cfg*)))
                         (nth-value 1 (clrust::compiled-forms
                                       (clrust::read-file file)
                                       :package (make-package (format nil "NODES-~D" (incf *compiled*))
                                                              :use '(:cl))
                                       :file file)))))
                   (fault (clrust::tree-fault (clrust::c-tree compilation) 'clrust::program)))
              (when fault
                (push (format nil "~A, once it is compiled: ~A" name fault) *failures*)))
          (error (e)
            (push (format nil "~A was not compiled: ~A" name (remove #\Newline (princ-to-string e)))
                  *failures*)))))))

(go-through-compiled "tests/*.rs")
(go-through-compiled "tests/files/*.rs")
(go-through-compiled "tests/unit/*.rs")
(go-through-compiled "tests/unit/*.rs" :tests t)
(go-through-compiled "examples/*.rs")

(cond (*failures*
       (format t "FAIL nodes~%~{  ~A~%~}" (reverse *failures*))
       (sb-ext:exit :code 1))
      (t
       (format t "ok   nodes (the trees of ~D programs as they are read, ~:D nodes of ~D kinds, and of ~D ~
                  as they are compiled: all as declared; ~D more that are to be refused are not read)~%"
               *programs*
               (loop for count being the hash-values of *seen* sum count)
               (hash-table-count *seen*)
               *compiled*
               *refused*)))
