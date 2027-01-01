;;;; std_sigs.lisp -- every function that the library declares, against rustc
;;;; (docs/adr/0025). A function or a method of the library's is declared in
;;;; Rust, in src/library/std.rs and the files under src/library/std/: its
;;;; name, how it takes `self`, its parameters, its result and its bounds.
;;;; Rust's library has to have that function, at that path, taking and giving
;;;; those types under those bounds. So of each declaration rustc was asked a
;;;; line of Rust that compiles only if it has, and of each bound a line with
;;;; the bound left out, which must not compile; tests/std_sigs.expected holds
;;;; what rustc said (tests/std_sigs.py writes that file). Here the questions
;;;; are made again from the declarations as they are now, and each has to
;;;; have the answer that the declaration needs:
;;;;
;;;;     <Option<T>>::unwrap_or_default
;;;;         fn Q<T>() where T: Default {
;;;;             let _: fn(Option<T>) -> T = <Option<T>>::unwrap_or_default; }
;;;;     <Option<T>>::unwrap_or_default without T: Default
;;;;         fn Q<T>() { let _: fn(Option<T>) -> T = <Option<T>>::unwrap_or_default; }
;;;;
;;;; rustc's answer to the first has to be `yes`, and to the second the number
;;;; of an error. A function item is a `fn(..) -> ..` only of the very types
;;;; that it takes and gives: nothing is converted on the way, as it would be
;;;; if the function were called. Lifetimes that the declaration leaves out
;;;; are written out, as Rust reads them into it: that of `&self` is `'s`, and
;;;; what comes back has it. Of a function that gives `impl Iterator<..>`,
;;;; which no `fn(..)` can say, the question is a function that hands on what
;;;; the library's gives, as that.
;;;;
;;;; The check asks one way. It finds a declaration that takes what Rust's
;;;; does not, and a bound that Rust has not; it does not find one that takes
;;;; less than Rust's does. The few of which rustc does not say what the
;;;; declaration needs are listed here with the reason, and docs/known-gaps.md
;;;; has them: one that is listed and no longer differs fails the check. Run
;;;; by tests/run.sh:
;;;;
;;;;   sbcl --non-interactive --load tests/std_sigs.lisp
;;;;
;;;; CLRUST_SIGS=questions prints the questions, each after `? `, and what
;;;; each module has in sight, each after `@ `, and compares nothing: that is
;;;; what tests/std_sigs.py gives to rustc.

(require :asdf)
(asdf:load-asd (merge-pathnames "../clrust.asd" (or *load-truename* *default-pathname-defaults*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system :clrust))

(defpackage :clrust-sigs-test (:use :cl))
(in-package :clrust-sigs-test)

(defvar *here* (merge-pathnames "../" (make-pathname :name nil :type nil :defaults *load-truename*)))

;;; ------------------------------------------------------------------
;;; A signature, written out as Rust
;;;
;;; The types of a declaration are written again from the tree that the
;;; parser made of them, with each lifetime that the declaration leaves out
;;; given a name: where it is left out says which.

(defvar *self* nil "What `Self` is, as Rust: the type that the `impl` is of.")
(defvar *named* nil "The lifetimes that the question names, each as it is written: \"'a\".")
(defvar *made* 0 "How many lifetimes have been made up for those left out.")
(defvar *where* :inner
  "Where the type that is being written stands: :INPUT, among what the
function takes, where a lifetime that is left out is one of its own; :OUTPUT,
in what it gives, where one that is left out is *SOURCE*; :INNER, where what
is left out stays so, as in a bound.")
(defvar *source* nil "The lifetime that those left out of what a function gives are.")
(defvar *consts* nil "The names among the parameters that are numbers: `const N: usize`.")
(defvar *lifted* nil
  "(name . bounds) of each parameter made for an `impl Trait` among what the
function takes, which no `fn(..)` can say.")
(defvar *declared* nil
  "The lifetimes that the declaration has for its own, each as it is
written: one that is named in a `Fn(..)` and is not among them is that
`Fn(..)`'s own, `for<'a> Fn(&'a T)`.")

(defvar *own-traits* '()
  "The traits that the library declares without `pub`, which are not ones that
a program may name yet, `Pattern` for one: (name . impls) of each.")
(defvar *standing* '()
  "What stands in the question for a type parameter that asks one of
*OWN-TRAITS*, since the question cannot: (name . type), the type as Rust.")
(defvar *by* nil
  "The `impl` of one of *OWN-TRAITS* that the question is asked with, if it is
asked with one: what it says of its own parameters is said in the question.")

(defvar *within* nil "The lifetime of the reference that what is being written is behind.")
(defvar *outlasting* '()
  "What a reference to a reference asks: `&'a &'b str` is a type only where
the inner one is there for as long as the outer, \"'b: 'a\".")

(defun outlasts (lifetime)
  "LIFETIME, as it is written, is in what a reference refers to: note what
that asks of it."
  (when (and *within* (string/= *within* lifetime) (string/= lifetime "'_"))
    (pushnew (format nil "~A: ~A" lifetime *within*) *outlasting* :test #'string=)))

(defun named (name)
  "The lifetime NAME, as it is written, noted among those that the question names."
  (let ((text (format nil "'~A" name)))
    (unless (string= name "static")
      (pushnew text *named* :test #'string=))
    text))

(defun left-out ()
  "What a lifetime that is left out is written as, where the type stands;
NIL where it stays left out."
  (ecase *where*
    (:input (named (format nil "e~D" (incf *made*))))
    (:output *source*)
    (:inner nil)))

(defun lifetime-text (entry)
  "ENTRY is a lifetime as the parser keeps it, (name . where)."
  (if (string= (car entry) "_")
      (or (left-out) "'_")
      (named (car entry))))

(defun path-text (segs)
  (cond ((and (string= (first segs) "Self") (null (rest segs)))
         (or *self* (error "`Self` in a declaration that is in no impl")))
        ((string= (first segs) "Self")
         (format nil "<~A>::~{~A~^::~}" *self* (rest segs)))
        ((string= (first segs) "crate")
         (format nil "std::~{~A~^::~}" (rest segs)))
        ((and (null (rest segs)) (cdr (assoc (first segs) *standing* :test #'string=))))
        (t (format nil "~{~A~^::~}" segs))))

(defun length-text (expr)
  "The length of an array, as it is written: a number, or the name of one."
  (case (car expr)
    (:path (format nil "~{~A~^::~}" (second expr)))
    (:lit-int (format nil "~D" (second expr)))
    (t (error "the length of an array that is not written out: ~S" expr))))

(defun type-text (syn)
  "The type SYN, as Rust."
  (ecase (car syn)
    (:t-path
     (destructuring-bind (segs args) (cdr syn)
       (let* ((lifetimes (mapcar #'lifetime-text (clrust::lifetimes-of syn)))
              (given (append lifetimes (mapcar #'type-text args))))
         (dolist (lifetime lifetimes) (outlasts lifetime))
         (format nil "~A~@[<~{~A~^, ~}>~]" (path-text segs) given))))
    (:t-binding (format nil "~A = ~A" (second syn) (type-text (third syn))))
    (:t-ref
     (destructuring-bind (mut referent) (cdr syn)
       (let* ((entry (first (clrust::lifetimes-of syn)))
              (lifetime (if entry (lifetime-text entry) (left-out)))
              (inside (let ((*within* lifetime)) (type-text referent)))
              ;; (`&(dyn A + 'a)`: a `+` after a `&` wants its brackets)
              (several (and (eq (car referent) :t-dyn)
                            (or (cdr (second referent)) (clrust::lifetimes-of referent)))))
         (when lifetime (outlasts lifetime))
         (format nil "&~@[~A ~]~:[~;mut ~]~:[~A~;(~A)~]" lifetime mut several inside))))
    (:t-ptr (format nil "*~:[const~;mut~] ~A" (second syn) (type-text (third syn))))
    (:t-tuple (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'type-text (second syn))
                      (= (length (second syn)) 1)))
    (:t-slice (format nil "[~A]" (type-text (second syn))))
    (:t-array (format nil "[~A; ~A]" (type-text (second syn)) (length-text (third syn))))
    (:t-fn
     (destructuring-bind (params ret trait) (cdr syn)
       ;; (the lifetimes left out of a `Fn(&T) -> &U` are its own; and so is
       ;; one that it names and the declaration has not)
       (let* ((outer *named*)
              (text (let ((*where* :inner) (*named* '()) (*outlasting* '()))
                      (prog1 (format nil "~A(~{~A~^, ~})~@[ -> ~A~]" (or trait "fn")
                                     (mapcar #'type-text params) (and ret (type-text ret)))
                        (setf outer (append *named* outer)))))
              (own (remove-if (lambda (name)
                                (or (member name *declared* :test #'string=)
                                    (member name *named* :test #'string=)))
                              (remove-duplicates (ldiff outer *named*) :test #'string=))))
         (dolist (name (ldiff outer *named*))
           (unless (member name own :test #'string=)
             (pushnew name *named* :test #'string=)))
         (format nil "~@[for<~{~A~^, ~}> ~]~A" (sort own #'string<) text))))
    (:t-dyn
     (destructuring-bind (bounds impl) (cdr syn)
       (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" impl
               (append (let ((*where* (if impl *where* :inner)))
                         (mapcar #'type-text bounds))
                       (mapcar #'lifetime-text (clrust::lifetimes-of syn))))))
    (:t-qpath
     (destructuring-bind (type trait name) (cdr syn)
       ;; (what the trait's own `impl` says it is, where no program can name
       ;; the trait)
       (when (and trait (own-trait-of trait))
         (return-from type-text (said-by-the-impl name)))
       (format nil "<~A~@[ as ~A~]>::~A" (type-text type) (and trait (type-text trait)) name)))
    (:t-never "!")
    (:t-infer "_")))

(defun assoc-type-said (by name)
  "The associated type NAME of the `impl` BY, a part of the tree."
  (let ((item (find-if (lambda (item)
                         (and (eq (car item) :assoc-type) (equal (getf (cdr item) :name) name)))
                       (getf (cdr by) :items))))
    (and item (getf (cdr item) :type))))

(defun said-by-the-impl (name)
  "The associated type NAME of the `impl` that *BY* is, as Rust: a type of
that `impl`, whose parameters are its own."
  (let ((said (assoc-type-said *by* name))
        (*standing* '()))
    (if said
        (type-text said)
        ;; (asked of a type that has not the trait: what comes back is nothing)
        "()")))

(defun input-text (syn)
  "The type SYN of something that the function takes. An `impl Trait` there
is a parameter of the question's, with the trait for its bound."
  (let ((*where* :input))
    (if (and (eq (car syn) :t-dyn) (third syn))
        (let ((name (format nil "I~D" (1+ (length *lifted*)))))
          (setf *lifted*
                (append *lifted*
                        (list (cons name
                                    (let ((*where* :inner))
                                      (append (mapcar #'type-text (second syn))
                                              (mapcar #'lifetime-text
                                                      (clrust::lifetimes-of syn))))))))
          name)
        (type-text syn))))

(defun mentioned-p (name texts)
  "Is NAME, a parameter, a word of one of TEXTS, types as Rust?"
  (flet ((word-char-p (char) (or (alphanumericp char) (char= char #\_))))
    (loop for text in texts
            thereis (loop for start = (search name text) then (search name text :start2 (1+ start))
                          while start
                            thereis (and (or (zerop start)
                                             (not (word-char-p (char text (1- start)))))
                                         (let ((end (+ start (length name))))
                                           (or (= end (length text))
                                               (not (word-char-p (char text end))))))))))

(defun lengths-named (syn)
  "The names that SYN, a part of a declaration, has for the length of an array."
  (let ((names '()))
    (labels ((walk (part)
               (when (consp part)
                 (when (and (eq (car part) :t-array) (consp (third part))
                            (eq (car (third part)) :path))
                   (pushnew (first (second (third part))) names :test #'string=))
                 (when (listp (cdr part))
                   (mapc #'walk part)))))
      (walk syn))
    names))

;;; ------------------------------------------------------------------
;;; The question that a declaration is

(defstruct (bound (:constructor make-bound (subject text)))
  subject                               ; what it is asked of, as Rust
  text)                                 ; and what is asked: a trait, as Rust

(defun declared-bounds (generics wheres)
  "What GENERICS and WHERES, the type parameters and the `where` of an impl
or of a fn, ask: a BOUND for each trait that each asks."
  (let ((*where* :inner))
    (append (loop for (name bounds) in generics
                  append (loop for bound in bounds
                               collect (make-bound name (type-text bound))))
            (loop for (type bounds) in wheres
                  append (loop for bound in bounds
                               collect (make-bound (type-text type) (type-text bound)))))))

(defun own-trait-of (bound)
  "(name . impls) of the trait that BOUND asks, if it is one of *OWN-TRAITS*."
  (and (eq (car bound) :t-path)
       (assoc (car (last (second bound))) *own-traits* :test #'string=)))

(defun own-asked (impl fn)
  "The bounds of the declaration FN, in the `impl` IMPL, that ask one of
*OWN-TRAITS*: (n type bound) of each, N being which of the declaration's
bounds it is, from 0, as DECLARED-BOUNDS has them."
  (let ((n -1) (asked '()))
    (flet ((note (type bounds)
             (dolist (bound bounds)
               (incf n)
               (when (own-trait-of bound) (push (list n type bound) asked)))))
      (loop for (name bounds) in (append (getf (cdr impl) :generics) (getf (cdr fn) :generics))
            do (note (list :t-path (list name) nil) bounds))
      (loop for (type bounds) in (append (getf (cdr impl) :where) (getf (cdr fn) :where))
            do (note type bounds)))
    (nreverse asked)))

(defun standing-for (type bound parameters by)
  "What stands for those of PARAMETERS that TYPE and the arguments of its
BOUND, `Self: FloatToInt<Int>`, have, for BY, the `impl` of the trait, to be
what gives TYPE the trait: (name . type), the type a part of the tree. NIL if
it cannot be."
  (let ((standing '()))
    (labels ((stand (asked has)
               (let ((name (and (eq (car asked) :t-path) (null (rest (second asked)))
                                (first (second asked)))))
                 (cond ((member name parameters :test #'equal)
                        (push (cons name has) standing))
                       ;; (a `[T]` for a `[V]`)
                       ((and (eq (car asked) :t-slice) (eq (car has) :t-slice))
                        (stand (second asked) (second has)))
                       (t (string= (type-text asked) (type-text has)))))))
      (flet ((binding-p (arg) (eq (car arg) :t-binding)))
        (and (loop for asked in (cons type (remove-if #'binding-p (third bound)))
                   for has in (cons (getf (cdr by) :type) (third (getf (cdr by) :trait)))
                   always (stand asked has))
             ;; (`R: Try<Output = B>`: what the `impl` says its `Output` is; and
             ;; of `Try<Output = ()>`, a parameter of the `impl`'s is that)
             (loop for (nil name asked) in (remove-if-not #'binding-p (third bound))
                   for has = (assoc-type-said by name)
                   always (or (stand asked has)
                              (when (assoc (first (second has)) (getf (cdr by) :generics)
                                           :test #'equal)
                                (setf standing (subst asked has standing :test #'equal)))))
             standing)))))

(defun stand-ins (own-asked parameters &key without by)
  "What stands in a question for the parameter that the bounds OWN-ASKED are
all about: (name . type), the type a part of the tree. It is a type that the
library's text gives each of the traits, in the `impl` BY or, where that is
NIL, in the first that asks nothing itself. Where WITHOUT is one of those
bounds it is a type that has the others and not that one, or a `bool` if
there is none: that has none of these traits. NIL if BY will not do."
  (let ((left-out (find without own-asked :key #'first))
        (*where* :inner))               ; (types are compared: no lifetime is made up)
    (flet ((has-p (by bound)
             (find (type-text (getf (cdr by) :type)) (cdr (own-trait-of bound))
                   :key (lambda (impl) (type-text (getf (cdr impl) :type))) :test #'string=))
           (standing (asked impl)
             (standing-for (second asked) (third asked) parameters impl)))
      (or (loop for asked in own-asked
                  thereis (and (not (eq asked left-out))
                               (loop for impl in (cdr (own-trait-of (third asked)))
                                       thereis (and (if by
                                                        (eq impl by)
                                                        (null (getf (cdr impl) :generics)))
                                                    (loop for other in own-asked
                                                          for has = (has-p impl (third other))
                                                          always (if (eq other left-out)
                                                                     (not has)
                                                                     (or (eq other asked) has)))
                                                    (standing asked impl)))))
          (and left-out
               (loop for (name)
                       in (loop for impl in (cdr (own-trait-of (third left-out)))
                                  thereis (standing left-out impl))
                     collect (cons name (list :t-path (list "bool") nil))))))))

(defun impl-for-the-rest (own-asked parameters)
  "The `impl` that a question is asked with where none that asks nothing
itself gives what OWN-ASKED asks: the first that may be the one."
  (and own-asked
       (not (stand-ins own-asked parameters))
       (loop for (nil nil bound) in own-asked
               thereis (find-if (lambda (impl) (stand-ins own-asked parameters :by impl))
                                (cdr (own-trait-of bound))))))

(defun asked-of-self (self)
  "What a type of the library's asks of its own lifetimes, where SELF is one
that does: the parser keeps the `'b: 'a` of a function, and drops that of an
`impl`."
  (and (loop for name in '("DebugStruct" "DebugTuple" "DebugList" "DebugSet" "DebugMap")
               thereis (eql 0 (search (format nil "~A<'a, 'b>" name) self)))
       (list "'b: 'a")))

(defun boxed-self (self)
  "What a function of an impl of SELF is found by in Rust: of `Box<[T]>` and
of `Box<str>`, `[T]` and `str`, whose own impls have it with a `self:
Box<Self>`; and so of a Path, of an OsStr and of a `dyn Error`."
  (let ((end (1- (length self))))
    (if (or (member self '("Box<str>" "Box<Path>" "Box<OsStr>" "Box<dyn Error>") :test #'string=)
            (and (> end 5) (string= (subseq self 0 5) "Box<[")
                 (char= (char self (1- end)) #\])))
        (subseq self 4 end)
        self)))

(defun own-self (self)
  "SELF, the type of an impl, as Rust's has it: what a `dyn Error` is can be
asked where nothing in it is lent, and a `&'s dyn Error` is one that may be."
  (if (string= self "dyn Error") "(dyn Error + 'static)" self))

(defun question-text (impl fn path &key without more by)
  "The line of Rust that compiles if Rust's library has the function that FN
declares, in the `impl` IMPL or, where IMPL is NIL, at PATH: with WITHOUT,
which counts the bounds of the declaration from 0, the line with that bound
left out, which must not compile if the bound is one that Rust's library has.
MORE is bounds that the declaration has not and Rust's has, as Rust. A bound
on a trait that no program may name is asked by what is put in the place of
the parameter: see STAND-INS, which is told BY. The second value is what the function
is called in the question, and the third the bounds that the declaration has,
after which come those of BY."
  (let* ((*named* '()) (*made* 0) (*lifted* '()) (*standing* '()) (*outlasting* '())
         (fn-plist (cdr fn))
         (impl-plist (cdr impl))
         (*declared* (loop for (name) in (getf fn-plist :lifetimes)
                           collect (format nil "'~A" name)))
         (own-asked (own-asked impl fn))
         (declared-generics (append (getf impl-plist :generics) (getf fn-plist :generics)))
         (by (or by (impl-for-the-rest own-asked (mapcar #'first declared-generics))))
         (*by* by)
         (*consts* (lengths-named (list (getf impl-plist :type) (getf fn-plist :params)
                                        (getf fn-plist :ret) (getf (cdr by) :type))))
         ;; what `Self` is: a lifetime that the impl leaves out of it is one
         ;; of the question's
         (*self* (and impl (let ((*where* :input) (*self* nil))
                             (own-self (type-text (getf impl-plist :type))))))
         (of-self *named*)
         (self (getf fn-plist :self))
         (self-lifetime (and (member self '(:ref :mut))
                             (let ((written (getf fn-plist :self-lifetime)))
                               (if (and written (string/= written "_"))
                                   (named written)
                                   (named "s")))))
         ;; (what is lent has to be there for as long as it is: an `&'s
         ;; Entry<'a, K, V>` is a type only where `'a: 's`)
         (*outlasting* (and self-lifetime
                            (loop for lifetime in of-self
                                  unless (string= lifetime self-lifetime)
                                    collect (format nil "~A: ~A" lifetime self-lifetime))))
         (taken (progn
                  (setf *named* (if self (append (and self-lifetime (string/= self-lifetime "'static")
                                                       (list self-lifetime))
                                                  of-self)
                                    '()))
                  (when own-asked
                    (setf *standing*
                          (let ((*where* :input))
                            (loop for (name . type)
                                    in (or (stand-ins own-asked (mapcar #'first declared-generics)
                                                      :without without :by by)
                                           (error "nothing can stand for what ~A asks"
                                                  (getf fn-plist :name)))
                                  collect (cons name (type-text type)))))
                    (when impl
                      (setf *self* (let ((*where* :input) (*self* nil))
                                     (type-text (getf impl-plist :type))))))
                  (append (case self
                            ;; (and `self: Pin<&mut Self>` is that, and no
                            ;; `&self` is of one)
                            (:value (list (if (getf fn-plist :self-pointer)
                                              (input-text (getf fn-plist :self-pointer))
                                              *self*)))
                            (:ref (list (format nil "&~A ~A" self-lifetime
                                                (if (getf fn-plist :self-pointer)
                                                    (input-text (getf fn-plist :self-pointer))
                                                    *self*))))
                            (:mut (list (format nil "&~A mut ~A" self-lifetime *self*))))
                          (mapcar (lambda (param) (input-text (second param)))
                                  (getf fn-plist :params)))))
         ;; what a lifetime that is left out of what comes back is: that of
         ;; `&self`, or the only one there is among what is taken
         (*source* (or self-lifetime
                       (and *named* (null (cdr *named*)) (first *named*))))
         (ret-syn (getf fn-plist :ret))
         (opaque (and ret-syn (eq (car ret-syn) :t-dyn) (third ret-syn)))
         (given (and ret-syn (let ((*where* :output)) (type-text ret-syn))))
         (bounds (append (declared-bounds declared-generics
                                          (append (getf impl-plist :where) (getf fn-plist :where)))
                         ;; (a parameter of BY is its own, whatever stands for
                         ;; one of the declaration's by the same name)
                         (let ((*standing* '()))
                           (declared-bounds (getf (cdr by) :generics) (getf (cdr by) :where)))))
         (outlives (let ((*where* :inner))
                     (append (loop for (name . longer) in (getf fn-plist :outlives)
                                   append (loop for lifetime in longer
                                                collect (format nil "~A: ~A" name
                                                                (named lifetime))))
                             (and *self* (asked-of-self *self*))
                             (loop for (name . longer) in (getf fn-plist :lifetimes)
                                   append (loop for lifetime in longer
                                                collect (format nil "~A: ~A" (named name)
                                                                (named lifetime)))))))
         (*named* (remove-duplicates (append *named* of-self) :test #'string=))
         (names (append (remove-if (lambda (name) (assoc name *standing* :test #'string=))
                                   (mapcar #'first declared-generics))
                        (mapcar #'first (getf (cdr by) :generics))))
         (types (remove-if (lambda (name) (member name *consts* :test #'string=)) names))
         (kept (loop for bound in bounds
                     for i from 0
                     unless (or (eql i without) (find i own-asked :key #'first)) collect bound))
         (called (if impl
                     (format nil "<~A>::~A" (boxed-self *self*) (getf fn-plist :name))
                     path))
         ;; (a parameter of its own that nothing it takes says is given to it)
         (own (loop for (name) in (getf fn-plist :generics)
                    collect (or (cdr (assoc name *standing* :test #'string=)) name)))
         (asked-for (format nil "~A~:[~;::<~{~A~^, ~}>~]" called
                            (find-if-not (lambda (name) (mentioned-p name taken)) own)
                            own))
         (pointer (if (getf fn-plist :unsafe) "unsafe fn" "fn"))
         (parameters
           (append (sort (copy-list *named*) #'string<)
                   (loop for name in names
                         collect (if (member name *consts* :test #'string=)
                                     (format nil "const ~A: usize" name)
                                     name))
                   (mapcar #'car *lifted*)))
         (asked
           (append (loop for bound in kept
                         collect (format nil "~A: ~A" (bound-subject bound) (bound-text bound)))
                   more
                   (loop for (name . traits) in *lifted*
                         collect (format nil "~A: ~{~A~^ + ~}" name traits))
                   outlives
                   (sort (copy-list *outlasting*) #'string<)
                   ;; (a `&'s Option<T>` is a type only where `T: 's`, and a
                   ;; `&'static LocalKey<T>` where `T: 'static`)
                   (loop for name in (append types (mapcar #'car *lifted*))
                         append (loop for lifetime in (append (sort (copy-list *named*) #'string<)
                                                              (and (equal self-lifetime "'static")
                                                                   (list self-lifetime)))
                                      collect (format nil "~A: ~A" name lifetime))))))
    (values
     (if opaque
         (format nil "fn Q~@[<~{~A~^, ~}>~](~{~A~^, ~}) -> ~A~@[ where ~{~A~^, ~}~] ~
                      { let _: ~A(~{~A~^, ~}) -> _ = ~A; ~A(~{~A~^, ~}) }"
                 parameters
                 (loop for type in taken for i from 0 collect (format nil "a~D: ~A" i type))
                 given asked pointer taken asked-for asked-for
                 (loop for nil in taken for i from 0 collect (format nil "a~D" i)))
         (format nil "fn Q~@[<~{~A~^, ~}>~]()~@[ where ~{~A~^, ~}~] ~
                      { let _: ~A(~{~A~^, ~})~@[ -> ~A~] = ~A; }"
                 parameters asked pointer taken given asked-for))
     called
     bounds)))

(defun given-questions (declarations)
  "The questions that each `impl` of each of *OWN-TRAITS* is: it is asked with
the first of DECLARATIONS, each (impl fn module), that it can be; and then
without what it asks itself. (A trait that no declaration asks, and only other
impls do, is not asked about here: those are what tests/impls.lisp asks about.)"
  (flet ((asked-with-p (given declaration)
           (destructuring-bind (impl fn module) declaration
             (declare (ignore module))
             (let ((own-asked (own-asked impl fn))
                   (ret (getf (cdr fn) :ret))
                   (*self* (and impl (type-text (getf (cdr impl) :type)))))
               (and (find-if (lambda (asked) (member given (cdr (own-trait-of (third asked)))))
                             own-asked)
                    ;; (what an `impl Trait` that comes back has borrowed has
                    ;; to be named in a function that hands it on)
                    (not (and ret (eq (car ret) :t-dyn) (third ret)))
                    (stand-ins own-asked
                               (mapcar #'first (append (getf (cdr impl) :generics)
                                                       (getf (cdr fn) :generics)))
                               :by given))))))
    (loop for (name . impls) in *own-traits*
          when (loop for (impl fn) in declarations
                     thereis (find name (own-asked impl fn)
                                   :key (lambda (asked) (first (own-trait-of (third asked))))
                                   :test #'string=))
          append
          (loop for given in impls
                for (impl fn module)
                  = (or (find-if (lambda (declaration) (asked-with-p given declaration)) declarations)
                        (error "no function of the library's asks for `~A: ~A`"
                               (type-text (getf (cdr given) :type))
                               (type-text (getf (cdr given) :trait))))
                for home = (format nil "~{~A~^::~}" (clrust::module-path module))
                for path = (format nil "std::~A" (getf (cdr fn) :name))
                for heading = (format nil "impl ~A for ~A" (type-text (getf (cdr given) :trait))
                                      (type-text (getf (cdr given) :type)))
                for its = (length (declared-bounds (getf (cdr given) :generics)
                                                   (getf (cdr given) :where)))
                append
                (multiple-value-bind (text called bounds) (question-text impl fn path :by given)
                  (declare (ignore called))
                  (cons (list heading home "yes" text :impl)
                        (loop for i from (- (length bounds) its) below (length bounds)
                              for bound = (nth i bounds)
                              collect (list (format nil "~A without ~A: ~A" heading
                                                    (bound-subject bound) (bound-text bound))
                                            home "no"
                                            (question-text impl fn path :by given :without i)
                                            :without))))))))

(defparameter *lacking* (make-hash-table :test 'equal)
  "The declarations that lack a bound that Rust's has, each by what it is
called, with the bounds as Rust has them: the question is asked with them, so that
the rest of the declaration is still held to rustc's; and without them, which
rustc has to refuse while the declaration lacks them.")

(defun questions-of (impl fn module)
  "The questions that the declaration FN is, in the `impl` IMPL or, where
that is NIL, in MODULE: each (label module want text kind). The first is the
declaration, which rustc has to compile, and its kind is :DECLARED; the rest
are it with one bound left out, which rustc has to refuse, :WITHOUT. A
declaration that is listed as lacking a bound of Rust's is asked with that
bound, and then as it is, :AS-DECLARED, which rustc has to refuse."
  (let ((home (format nil "~{~A~^::~}" (clrust::module-path module)))
        ;; (a fn of a module is called by its path from the crate, once the
        ;; modules have been gone through)
        (path (format nil "std::~A" (getf (cdr fn) :name))))
    (multiple-value-bind (text called bounds) (question-text impl fn path)
      (let ((more (gethash called *lacking*)))
        (append
         ;; (with a bound that the declaration is listed as lacking, the
         ;; question is the declaration and that bound; and the declaration
         ;; as it is has to be refused, or it lacks nothing)
         (if more
             (list (list called home "yes" (question-text impl fn path :more more) :declared)
                   (list (format nil "~A as it is declared" called) home "no" text
                         :as-declared))
             (list (list called home "yes" text :declared)))
         (loop for bound in bounds
               for i from 0
               ;; (that whatever has a trait has it is no bound of its functions;
               ;; and `where Self: Sized` says of what there are objects, which
               ;; tests/objects_of_the_library.rs asks: what stands for `Self`
               ;; here has a size)
               unless (or (and (zerop i) (getf (cdr impl) :of-a-trait))
                          (and (getf (cdr impl) :of-a-trait)
                               (equal (bound-text bound) "Sized")))
               collect (list (format nil "~A without ~A: ~A" called
                                     (bound-subject bound) (bound-text bound))
                             home "no"
                             (question-text impl fn path :without i :more more)
                             :without)))))))

(defun value-test (value)
  "What is asked of a constant of the library's, `HELD` in the question, for
it to be VALUE, which is what the compiler has for it, as Rust: a float bit
by bit, so that a NaN is one too. NIL of a value that rustc cannot compare
where a constant is worked out: a moment, whose type alone is asked."
  (typecase value
    (integer (format nil "HELD == ~D" value))
    (character (format nil "HELD as u32 == ~D" (char-code value)))
    (single-float (format nil "HELD.to_bits() == ~D" (ldb (byte 32 0) (sb-kernel:single-float-bits value))))
    (double-float (format nil "HELD.to_bits() == ~D"
                          (ldb (byte 64 0) (logior (ash (sb-kernel:double-float-high-bits value) 32)
                                                   (sb-kernel:double-float-low-bits value)))))))

(defun constant-questions (impl item module)
  "The question that the constant ITEM is, declared in the `impl` IMPL or,
where that is NIL, in MODULE: a list of the one, as QUESTIONS-OF has them.
rustc compiles it if Rust's library has the constant, of that type and with
that value. None of one that is declared for its name alone."
  (let* ((*named* '()) (*made* 0) (*lifted* '()) (*declared* '()) (*consts* '()) (*source* "'static")
         (*self* (and impl (let ((*where* :input) (*self* nil))
                             (type-text (getf (cdr impl) :type)))))
         (name (getf (cdr item) :name))
         (path (if impl (format nil "~A::~A" *self* name) (format nil "std::~A" name)))
         (entry (gethash path clrust::*library-constants*)))
    (when entry
      (let ((called (if impl (format nil "<~A>::~A" *self* name) path))
            (test (and (not (member (car entry) '(:system-time :duration)))
                       (value-test (cdr entry)))))
        (list (list called
                    (format nil "~{~A~^::~}" (clrust::module-path module))
                    "yes"
                    (format nil "fn Q() { const HELD: ~A = ~A;~@[ const _: () = assert!(~A);~] }"
                            (let ((*where* :output)) (type-text (getf (cdr item) :type)))
                            called test)
                    :constant))))))

;;; ------------------------------------------------------------------
;;; What the library declares

(defun unsupported-p (item)
  (and (clrust::attr-named (getf (cdr item) :attrs) "unsupported") t))

(defun named-by-a-program-p (impl member)
  "Is MEMBER, of the `impl` IMPL, one that a program may name? What is not
`pub` is there for the library's own text."
  (or (getf (cdr impl) :of-a-trait)
      (not (eq (car member) :fn))
      (getf (cdr member) :pub)))

(defun own-traits (items)
  "*OWN-TRAITS*, as ITEMS, those of the library's text, have them."
  (loop for item in items
        when (and (eq (car item) :trait) (not (getf (cdr item) :pub)) (not (unsupported-p item)))
          collect (let* ((path (getf (cdr item) :name)) ; (with its module: `str::Pattern`)
                         (at (search "::" path :from-end t))
                         (name (if at (subseq path (+ at 2)) path)))
                    (cons name
                          (remove-if-not
                           (lambda (other)
                             (and (eq (car other) :impl)
                                  (getf (cdr other) :trait)
                                  (equal (last (second (getf (cdr other) :trait))) (list name))))
                           items)))))

(defun impl-of-whatever-has (trait)
  "What TRAIT, the declaration of a trait, is asked as: an `impl` for a type
parameter that has the trait, of whatever the trait's own parameters are."
  (list :impl
        :of-a-trait t
        :module (clrust::item-module trait)
        :generics (cons (list "Own"
                              (list (list :t-path
                                          (list (clrust::shown-name (getf (cdr trait) :name)))
                                          (loop for (name) in (getf (cdr trait) :params)
                                                collect (list :t-path (list name) nil)))))
                        (loop for (name) in (getf (cdr trait) :params)
                              collect (list name '())))
        :type (list :t-path (list "Own") nil)
        :items (getf (cdr trait) :items)))

(defun library-questions ()
  "=> (values questions sights). The questions of every function that the
library's text declares: of a module, of a type in an `impl` of no trait, and
of whatever has a trait that a program can name. And what each module that has
one has in sight, as the lines of `use` that say so to rustc: (module . lines)."
  (multiple-value-bind (items uses)
      (clrust::with-library-declarations (clrust::read-library))
    (let ((questions '()) (homes '()) (declarations '())
          (*own-traits* (own-traits items)))
      (dolist (item items)
        (let ((module (clrust::item-module item)))
          (when (and (eq (car item) :trait) (getf (cdr item) :pub) (not (unsupported-p item)))
            (setf item (impl-of-whatever-has item)))
          (case (car item)
            (:impl
             (unless (getf (cdr item) :trait)
               (dolist (member (remove-if (lambda (member)
                                            (or (unsupported-p member)
                                                (not (named-by-a-program-p item member))))
                                          (getf (cdr item) :items)))
                 (pushnew module homes)
                 (when (eq (car member) :fn) (push (list item member module) declarations))
                 (dolist (question (if (eq (car member) :fn)
                                       (questions-of item member module)
                                       (constant-questions item member module)))
                   (push question questions)))))
            (:fn
             ;; (one that is not `pub` is there for the library's own text)
             (unless (or (unsupported-p item) (not (getf (cdr item) :pub)))
               (pushnew module homes)
               (push (list nil item module) declarations)
               (dolist (question (questions-of nil item module))
                 (push question questions))))
            (:const
             (unless (unsupported-p item)
               (pushnew module homes)
               (dolist (question (constant-questions nil item module))
                 (push question questions)))))))
      (setf questions (append (nreverse questions) (given-questions (reverse declarations))))
      (values
       questions
       (loop for module in (reverse homes)
             for path = (clrust::module-path module)
             collect (cons (format nil "~{~A~^::~}" path)
                           (cons (format nil "use std::~{~A::~}*;" path)
                                 (loop for use in uses
                                       when (eq (clrust::use-decl-home use) module)
                                         collect (let ((segs (clrust::use-decl-segs use)))
                                                   (format nil "use ~A~:[~;::*~]~@[ as ~A~];"
                                                           (path-text segs)
                                                           (clrust::use-decl-glob use)
                                                           (clrust::use-decl-alias use)))))))))))

(defun question-line (question)
  "QUESTION as it is given to rustc and kept with its answer: what it is
called, the module it is asked in, the answer that the declaration needs and
the line of Rust, with a tab between."
  (format nil "~{~A~^~C~}" (loop for (part . more) on (subseq question 0 4)
                                 collect part when more collect #\Tab)))

;;; ------------------------------------------------------------------
;;; What rustc said

(defun rustc-answers ()
  "tests/std_sigs.expected, as a table: the line of a question => rustc's answer."
  (let ((answers (make-hash-table :test 'equal)))
    (with-open-file (in (merge-pathnames "tests/std_sigs.expected" *here*)
                        :if-does-not-exist nil)
      (when in
        (loop for line = (read-line in nil)
              while line
              do (let ((tab (position #\Tab line)))
                   (when tab
                     (setf (gethash (subseq line (1+ tab)) answers) (subseq line 0 tab)))))))
    answers))

;;; ------------------------------------------------------------------
;;; Where the two differ, and why

(defparameter *differences* (make-hash-table :test 'equal)
  "The questions of which rustc does not say what the declaration needs,
each by what it is called, with the reason: docs/known-gaps.md has them.")

(defun differing (reason &rest labels)
  "Rustc has not what the declarations called LABELS say, for REASON."
  (dolist (label labels)
    (setf (gethash label *differences*) (format nil reason))))

(defun lacking (reason label &rest bounds)
  "The declaration called LABEL has not BOUNDS, which Rust's has, for REASON."
  (setf (gethash label *lacking*) bounds)
  (differing reason label))

;; The closure that `catch_unwind` takes is to be `UnwindSafe` in Rust: one
;; that has a `&mut` in it, or a `Cell`, is refused there unless it is given
;; in an `AssertUnwindSafe`. Nothing here says which values a panic may leave
;; half done, so any closure is taken.
(lacking "`UnwindSafe` is not kept track of: any closure may be given to `catch_unwind`"
         "std::panic::catch_unwind" "F: UnwindSafe")

;; What a `Pin` is made of by these two is to lead to something that is
;; `Unpin` in Rust. Nothing here says which types are not.
(lacking "`Unpin` is not kept track of: a `Pin` may be made of a pointer to anything"
         "<Pin<Ptr>>::new" "Ptr::Target: Unpin")
(lacking "`Unpin` is not kept track of: what is pinned may be taken out of its `Pin`"
         "<Pin<Ptr>>::into_inner" "Ptr::Target: Unpin")

;; An `IntoInnerError<BufWriter<W>>` in Rust, with the writer in it.
(differing "the error is an `io::Error` here, and has no writer in it"
           "<BufWriter<W>>::into_inner")

;; What the compiler of Rust puts in where it is called, and no function that
;; a variable could hold: so rustc is not to be asked what type it has.
(differing "`transmute` is an intrinsic, and has no `fn(..)` type that it could be asked by"
           "std::mem::transmute")

;; Its two are to be `FnPtr`, a trait that a program may not name yet.
(differing "`FnPtr` is not there: anything may be given to `fn_addr_eq`"
           "std::ptr::fn_addr_eq")

;; A `LazyLock<T, F>` in Rust, where F is the type of the closure, and is
;; `fn() -> T` where it is not written. Here a `LazyLock<T>` has any closure.
(differing "the closure has no type parameter of its own: a `LazyLock<T>` may have any"
           "<LazyCell<T>>::new" "<LazyLock<T>>::new")

;; In Rust a struct with what it vouches for inside it, which is called as
;; the closure inside is. Here what it is given passes through as it is.
(differing "`AssertUnwindSafe(f)` is `f` itself, and not a struct with `f` in it"
           "std::panic::AssertUnwindSafe")

;;; ------------------------------------------------------------------
;;; The check

(defun run ()
  (multiple-value-bind (questions sights) (library-questions)
    (cond
      ((equal (sb-ext:posix-getenv "CLRUST_SIGS") "questions")
       (loop for (module . lines) in sights
             do (format t "@ ~A~C~{~A~^ ~}~%" module #\Tab lines))
       (dolist (question questions)
         (format t "? ~A~%" (question-line question)))
       t)
      (t
       (let ((answers (rustc-answers))
             (unasked 0) (wrong '()) (listed 0) (declarations 0) (bounds 0) (constants 0)
             (impls 0)
             (seen (make-hash-table :test 'equal)))
         (dolist (question questions)
           (destructuring-bind (label module want text kind) question
             (declare (ignore module want text))
             (let* ((line (question-line question))
                    (answer (gethash line answers))
                    (yes (equal answer "yes")))
               (setf (gethash line seen) t)
               (flet ((wrong (control &rest arguments)
                        (push (apply #'format nil control arguments) wrong)))
                 (cond
                   ((null answer) (incf unasked))
                   ((eq kind :declared)
                    (incf declarations)
                    (cond ((gethash label *lacking*)
                           ;; (asked with the bounds that it lacks)
                           (incf listed)
                           (unless yes
                             (wrong "~A: rustc says ~A, and Rust's library is to have it ~
                                     with ~{~A~^, ~}"
                                    label answer (gethash label *lacking*))))
                          ((gethash label *differences*)
                           (if yes
                               (wrong "~A is listed as differing, and does not" label)
                               (incf listed)))
                          ((not yes)
                           (wrong "~A: rustc says ~A: Rust's library has not that function ~
                                   as it is declared"
                                  label answer))))
                   ((eq kind :constant)
                    (incf constants)
                    (unless yes
                      (wrong "~A: rustc says ~A: Rust's library has not that constant, of ~
                              that type and with that value"
                             label answer)))
                   ((eq kind :impl)
                    (incf impls)
                    (unless yes
                      (wrong "~A: rustc says ~A: Rust's library has not that impl" label answer)))
                   ((eq kind :as-declared)
                    (when yes
                      (wrong "~A: rustc has it so, and it is listed as lacking a bound" label)))
                   (t
                    (incf bounds)
                    (when yes
                      (wrong "~A: rustc has it so, and the bound is not one that Rust's ~
                              library has"
                             label))))))))
         (let ((stale (loop for line being the hash-keys of answers
                            count (not (gethash line seen))))
               (unknown (loop for label being the hash-keys of *differences*
                              unless (find label questions :key #'first :test #'string=)
                                collect label)))
           (cond
             ((or wrong (plusp unasked) (plusp stale) unknown)
              (format t "FAIL std_sigs (~D of ~D)~%" (+ (length wrong) unasked stale (length unknown))
                      (length questions))
              (when (plusp unasked)
                (format t "  ~D question~:P that rustc was not asked: python3 tests/std_sigs.py~%"
                        unasked))
              (when (plusp stale)
                (format t "  ~D answer~:P to what is no longer asked: python3 tests/std_sigs.py~%"
                        stale))
              (dolist (label unknown)
                (format t "  ~A is listed as differing, and is not a question~%" label))
              (dolist (line (reverse wrong))
                (format t "  ~A~%" line))
              nil)
             (t
              (format t "ok   std_sigs (~:D functions that the library declares, ~:D of their ~
                         bounds, ~:D constants and ~:D impls of traits with no name yet: rustc ~
                         has each, and refuses each function without its bound~
                         ~[~:;; ~:*~D listed as differing, with the reason~])~%"
                      declarations bounds constants impls listed)
              t))))))))

(sb-ext:exit :code (if (run) 0 1))
