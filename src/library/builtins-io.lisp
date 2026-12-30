;;;; builtins-io.lisp -- more of the standard library: paths, and what is done
;;;; with them. As in builtins.lisp, each method has a signature for the
;;;; checker and an emitter for codegen; rt-path.lisp is what the code calls.

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; What does for a path
;;;
;;; Rust takes `P: AsRef<Path>` wherever it wants a path, and `S: AsRef<OsStr>`
;;; where it wants part of one. The same types are both. A parameter written
;;; (:path-like) here takes any of them, by value or behind references, and
;;; so does one written (:os-like), which is the second of the two; at run
;;; time OS-TEXT gets its text. (:os-like :lent) is the `&S` of `Path::new`:
;;; a reference to one of them.

(defparameter *path-likes* '(:str :string :path :path-buf :os-str :os-string))

(defun unmet-argument-said (node subject trait-name args &optional at)
  "NODE was given where the library wants what implements a trait, and is
not known to do: SUBJECT is the type that is to implement TRAIT-NAME<ARGS>
for that. True, with rustc's E0277 said, where the table has no such impl:
of the type that is the reason, at AT if that is given, and else at NODE and
inside it, as of any bound that a function has (SAY-UNMET)."
  (let ((trait (std-trait trait-name)))
    (when (and node trait (eq (implements subject trait args) :no))
      (say-unmet (or at node) subject trait args)
      t)))

(defun require-path-like (node ty &optional part at lent)
  "A value of the type TY is given where a path is wanted, or PART of one.
AT is where rustc says so of what is none, if that is not at NODE. LENT is
true where a reference is what is taken, as by `Path::new`: what is none is
of the wrong type then, and what is one is asked for what it refers to."
  (flet ((verdict ()
           (let ((known (prune ty)) (inner (peel ty)))
             (cond ((and lent (not (ref-type-p known)) (not (eq known :never))
                         (not (and (tv-p known) (eq (tv-kind known) :any))))
                    (if node
                        (say-operand-mismatch node (list :ref nil (fresh)) known)
                        (type-mismatch node (list :ref nil (fresh)) known))
                    t)
                   ((member inner *path-likes*) t)
                   ((unmet-argument-said node (if (and lent (ref-type-p known)) (third known) ty)
                                         "AsRef" (list (if part :os-str :path))
                                         (or at (and lent node (expr-start node))))
                    t)
                   ((and (tv-p inner) (eq (tv-kind inner) :any)) nil)
                   ;; (a type parameter that is promised to be one, `P: AsRef<Path>`,
                   ;; in a body that is only checked as written: each instance
                   ;; hands over what it has)
                   ((and *as-written* (type-has-params-p inner)) t)
                   ;; (what Rust has an impl for, and nothing here carries out)
                   (t (rust-error node "a `~A` is not taken for a path here: a `&str`, a `String`, a ~
                                        `Path`, a `PathBuf` or an `OsStr` will do"
                                  (type-string ty)))))))
    (unless (verdict)
      (defer (unless (verdict)
               (rust-error node "type annotations needed: a path is wanted here, and nothing says ~
                                 what this is"))))))

(defun path-like-param-p (param)
  "Is PARAM, a parameter of a built-in function, one that takes whatever will
do for a path, or for part of one?"
  (and (consp param) (member (car param) '(:path-like :os-like)) t))

(defun require-path-like-param (node ty param)
  "REQUIRE-PATH-LIKE, of what is given for the parameter PARAM of a built-in
function: (:path-like), (:os-like) or (:os-like :lent)."
  (require-path-like node ty (eq (car param) :os-like) nil (and (member :lent (cdr param)) t)))

(defun open-path-likes (params)
  "PARAMS, the parameters of a built-in function, for when it stands as a
value, as in `.map(PathBuf::from)`: its type has to say what it takes, so
anything path-like becomes a type still to be found out, and held to that."
  (mapcar (lambda (param)
            (if (path-like-param-p param)
                (let ((ty (fresh)))
                  (defer (require-path-like-param nil ty param))
                  ty)
                param))
          params))

;;; ------------------------------------------------------------------
;;; x.as_ref()
;;;
;;; Which AsRef that is depends on what is wanted of it: `let p: &Path =
;;; name.as_ref();`. In a generic function it is the bound that says, as in
;;; `fn open<P: AsRef<Path>>(at: P) { at.as_ref() ... }`; CHECK-FN notes those.

(defvar *view-bounds* nil
  "While the body of a function is checked: (type . view) for each of its
type parameters that is bounded by AsRef<View>, TYPE being what the parameter
stands for, references taken off.")

(defun view-bounds (item)
  "What the bounds of the fn ITEM say AsRef gives of its type parameters."
  (let ((found '()))
    (flet ((note (subject-syn bounds)
             (dolist (bound bounds)
               (when (and (eq (car bound) :t-path)
                          (member (car (last (second bound))) '("AsRef" "AsMut" "Borrow" "BorrowMut")
                                  :test #'string=)
                          (= (length (third bound)) 1))
                 (push (cons (peel (resolve (resolve-type subject-syn)))
                             (resolve (resolve-type (first (third bound)))))
                       found)))))
      (loop for (name bounds) in (getf (cdr item) :generics)
            do (note (list :t-path (list name) nil) bounds))
      (loop for (subject bounds) in (getf (cdr item) :where)
            do (note subject bounds)))
    (nreverse found)))

(defun views-of (ty)
  "What `.as_ref()` can make of a value of the type TY, each (view . emitter);
the first is what it makes when nothing says which is wanted."
  (flet ((same (x) x)
         (path (x) `(as-fs-path ,x))
         (text (x) `(os-text ,x))
         (bytes (x) `(str-bytes ,x)))
    (case ty
      ((:str :string) (list (cons :str #'same) (cons :path #'path) (cons :os-str #'same)
                            (cons '(:slice :u8) #'bytes)))
      ((:path :path-buf) (list (cons :path #'same) (cons :os-str #'text)))
      ((:os-str :os-string) (list (cons :os-str #'same) (cons :path #'path))))))

(defun view-method (ty expected &optional itself)
  "x.as_ref(), for a value of the type TY. With ITSELF, x.borrow(): then the
value as it is is one of the things that it can be seen as, which a String is
not to `as_ref()`."
  (let* ((views (views-of ty))
         (x (and expected (prune expected)))
         (wanted (and (ref-type-p x) (resolve (third x))))
         (bound (cdr (assoc ty *view-bounds* :test #'equal)))
         (view (cond ((assoc wanted views :test #'equal) wanted)
                     ((assoc bound views :test #'equal) bound)
                     (t (car (first views))))))
    (cond ((and itself (equal ty (or bound wanted)))
           (make-bm :ref nil (list :ref nil ty) (lambda (x) x)))
          (views
           (make-bm :ref nil (list :ref nil view) (cdr (assoc view views :test #'equal)))))))

(defun lent-method (ty expected &optional mutable)
  "x.borrow(), for a value of the type TY that has no `borrow` of its own:
what `Borrow` lends of it. A bound says which Borrow that is, as in `fn
total<V: Borrow<[u32]>>(v: V)` (see *VIEW-BOUNDS*), or else the type that is
wanted; with neither it is the value as it is, which anything lends. A Vec
and an array lend a slice as well, and what is in a Box or an Rc has been
come to by the time this is asked. With MUTABLE, x.borrow_mut(), which is
`BorrowMut`: the same, lent to be changed."
  (let* ((x (and expected (prune expected)))
         (wanted (and (ref-type-p x) (resolve (third x))))
         (view (or (cdr (assoc ty *view-bounds* :test #'equal)) wanted))
         (mode (if mutable :mut :ref)))
    (if (and (eq (type-head view) :slice) (member (type-head ty) '(:vec :array)))
        (make-bm mode nil (list :ref mutable (list :slice (second ty))) (lambda (x) x))
        (make-bm mode nil (list :ref mutable ty) (lambda (x) x)))))

(defun lent-text-method (ty expected)
  "x.borrow_mut(), for a str or a String TY: the str that it is, to be
changed; or the String itself, where that is what a bound or the type that is
wanted asks for."
  (let* ((x (and expected (prune expected)))
         (wanted (and (ref-type-p x) (resolve (third x))))
         (view (or (cdr (assoc ty *view-bounds* :test #'equal)) wanted)))
    (make-bm :mut nil (list :ref t (if (and (eq ty :string) (eq view :string)) :string :str))
             (lambda (x) x))))

(defun row-view-method (ty expected &optional mutable)
  "x.as_ref(), for a Vec, an array or a slice TY: the slice that it is; or the
Vec itself, where that is what a bound or the type that is wanted asks for,
as in `fn rows<V: AsRef<Vec<u8>>>(v: V)`. With MUTABLE, x.as_mut(): the same,
to be changed."
  (let* ((x (and expected (prune expected)))
         (wanted (and (ref-type-p x) (resolve (third x))))
         (view (or (cdr (assoc ty *view-bounds* :test #'equal)) wanted))
         (mode (if mutable :mut :ref)))
    (if (and (eq (type-head ty) :vec) (eq (type-head view) :vec))
        (make-bm mode nil (list :ref mutable ty) (lambda (x) x))
        (make-bm mode nil (list :ref mutable (list :slice (second ty))) (lambda (x) x)))))

(defun view-parameter (syn)
  "For a parameter declared `impl AsRef<T>`: the syntax of T. The function
itself is handed a `&T`, made where it is called."
  (and (eq (car syn) :t-dyn)
       (third syn)
       (null (cdr (second syn)))
       (let ((bound (first (second syn))))
         (and (eq (car bound) :t-path)
              (string= (car (last (second bound))) "AsRef")
              (= (length (third bound)) 1)
              (first (third bound))))))

(defun check-view-argument (arg param)
  "ARG is passed for a parameter declared `impl AsRef<T>`; PARAM is `&T`."
  (let* ((actual (check-expr arg))
         (from (peel actual))
         (view (resolve (third param))))
    (if (assoc view (views-of from) :test #'equal)
        (setf (info arg :coerce) (list :view from view)) ; a String as a &Path, say
        (coerce-to arg actual param))))

;;; ------------------------------------------------------------------
;;; Path and PathBuf

(defun path-method (ty name expected)
  (let ((owned (eq ty :path-buf))
        (path-ref (list :ref nil :path))
        (os-ref (list :ref nil :os-str))
        (like (list '(:path-like)))
        (os-like (list '(:os-like))))
    (flet ((part (fn) (rt :ref nil (list :option os-ref) fn)))
      (string-case name
        ("parent" (rt :ref nil (list :option path-ref) 'fs-path-parent))
        ("file_name" (part 'fs-path-file-name))
        ("file_stem" (part 'fs-path-file-stem))
        ("extension" (part 'fs-path-extension))
        (("is_absolute" "has_root") (rt :ref nil :bool 'fs-path-absolute-p))
        ("is_relative" (builtin :ref nil :bool (p) `(not (fs-path-absolute-p ,p))))
        ("join" (rt :ref like :path-buf 'fs-path-join))
        ("with_file_name" (rt :ref os-like :path-buf 'fs-path-with-file-name))
        ("with_extension" (rt :ref os-like :path-buf 'fs-path-with-extension))
        ("starts_with" (rt :ref like :bool 'fs-path-starts-with))
        ("ends_with" (rt :ref like :bool 'fs-path-ends-with))
        ("strip_prefix" (rt :ref like (list :result path-ref :strip-prefix-error) 'fs-path-strip-prefix))
        ("iter" (rt :ref nil (list :iter os-ref) 'fs-path-iter))
        ("ancestors" (rt :ref nil (list :iter path-ref) 'fs-path-ancestors))
        ("display" (builtin :ref nil :path-display (p) p))
        ("to_str" (builtin :ref nil (list :option (str-ref)) (p) `(some (os-text ,p))))
        ;; (a Cow<str> in Rust; every path here is text, so there is nothing to lose)
        ("to_string_lossy" (builtin :ref nil :string (p) `(to-string (os-text ,p))))
        ("as_os_str" (builtin :ref nil os-ref (p) `(os-text ,p)))
        (("to_path_buf" "to_owned") (rt :ref nil :path-buf 'fs-path-from))
        ;; a `&Path` is Copy: cloning one makes no PathBuf
        ("clone" (if owned
                     (rt :ref nil :path-buf 'fs-path-from)
                     (builtin :ref nil path-ref (p) p)))
        ("as_ref" (view-method ty expected))
        ("borrow" (view-method ty expected t))
        ("as_path" (and owned (builtin :ref nil path-ref (p) p)))
        ("into_os_string" (and owned (builtin :value nil :os-string (p) `(to-string (os-text ,p)))))
        ("push" (and owned (rt :mut like :unit 'fs-path-push)))
        ("extend" (and owned
                       (extend-method ty nil (lambda (p parts) `(fs-path-extend ,p ,parts)))))
        ("pop" (and owned (rt :mut nil :bool 'fs-path-pop)))
        ("set_file_name" (and owned (rt :mut os-like :unit 'fs-path-set-file-name)))
        ("set_extension" (and owned (rt :mut os-like :bool 'fs-path-set-extension)))
        ("clear" (and owned (builtin :mut nil :unit (p) `(progn (setf (fs-path-text ,p) "") nil))))))))

;;; ------------------------------------------------------------------
;;; OsStr and OsString: text, as a str and a String are

(defun os-str-method (ty name expected)
  (let ((owned (eq ty :os-string))
        (os-ref (list :ref nil :os-str)))
    (string-case name
      ("len" (rt :ref nil :usize 'str-len))
      ("is_empty" (builtin :ref nil :bool (s) `(zerop (length ,s))))
      ("to_str" (builtin :ref nil (list :option (str-ref)) (s) `(some ,s)))
      ("to_string_lossy" (rt :ref nil :string 'to-string))
      (("to_os_string" "to_owned") (rt :ref nil :os-string 'to-string))
      ("clone" (if owned
                   (rt :ref nil :os-string 'to-string)
                   (builtin :ref nil os-ref (s) s)))
      ("as_ref" (view-method ty expected))
      ("borrow" (view-method ty expected t))
      ("as_os_str" (and owned (builtin :ref nil os-ref (s) s)))
      ("into_string" (and owned (builtin :value nil (list :result :string :os-string) (s) `(ok ,s))))
      ("push" (and owned (builtin :mut (list '(:os-like)) :unit (s more) `(push-str ,s (os-text ,more)))))
      ("extend" (and owned
                     (extend-method ty nil (lambda (s parts) `(os-string-extend ,s ,parts)))))
      ("clear" (and owned (builtin :mut nil :unit (s) `(progn (setf (fill-pointer ,s) 0) nil))))
      ("eq_ignore_ascii_case"
       (builtin :ref (list '(:os-like)) :bool (a b) `(string-equal ,a (os-text ,b)))))))

;;; ------------------------------------------------------------------
;;; std::io: what is read from, and what is written to
;;;
;;; At run time a reader is a Lisp stream (a File, stdin), a BYTE-READER (a
;;; Cursor, or bytes handed over to be read), or a locative to a `&[u8]`,
;;; which reading moves along. A writer is a Lisp stream, a Vec<u8>, or a
;;; BYTE-READER around one. A BufReader or a BufWriter is the very thing it
;;; was made around: nothing is held back here, so there is nothing to buffer.
;;; A `dyn Read` is likewise the reader itself. rt-io.lisp does the reading.

(defun io-result-type (ty) (list :result ty :io-error))

(defun byte-type-p (ty) (eq (prune ty) :u8))

(defun settle-bytes (ty)
  "A value of the type TY is about to be read from or written to. Whatever
it holds that is not known yet is bytes: the Vec::new() of
BufWriter::new(Vec::new()) is a Vec<u8>. Returns TY."
  (let ((inner (prune ty)))
    (case (type-head inner)
      ((:vec :slice :array)
       (let ((element (prune (second inner))))
         (when (tv-p element) (unify element :u8))))
      (:ref (settle-bytes (third inner)))
      ((:box :std) (settle-bytes (car (last inner))))))
  ty)

(defun bytes-type-p (ty)
  "Does a value of the type TY, references aside, hold bytes: a Vec<u8>, a
[u8], a [u8; N]?"
  (let ((ty (peel ty)))
    (and (member (type-head ty) '(:vec :slice :array))
         (byte-type-p (second ty)))))

(defun byte-slice-ref-p (ty)
  "Is TY `&[u8]`? Rust reads from one by moving it along."
  (let ((ty (prune ty)))
    (and (ref-type-p ty)
         (not (second ty))
         (eq (type-head (prune (third ty))) :slice)
         (byte-type-p (second (prune (third ty)))))))

(defparameter *io-traits* '("Read" "BufRead" "Write"))

(defun io-traits-of (ty)
  "Which of Read, BufRead and Write the type TY implements: their names."
  (let ((ty (prune ty)))
    (and (not (tv-p ty))
         (loop for name in *io-traits*
               when (implements-p ty (std-trait name)) collect name))))

(defun io-object-type-p (ty)
  "Is TY a `dyn Read`, a `dyn Write` or the like: a trait object that is, at
run time, the reader or the writer itself?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :dyn)
         (every (lambda (sym)
                  (let ((trait (get sym 'trait)))
                    (and trait (trait-std trait)
                         (member (trait-name trait) *io-traits* :test #'string=))))
                (second ty)))))

(defun io-core (ty)
  "What a reader or a writer of the type TY comes down to, with the
references and the buffers around it taken off."
  (let ((ty (prune ty)))
    (cond ((ref-type-p ty) (io-core (third ty)))
          ((and (eq (type-head ty) :std) (member (second ty) '(buf-reader buf-writer)))
           (io-core (third ty)))
          (t ty))))

(defun lent-io-p (actual)
  "Is a value of the type ACTUAL, made a `dyn Read` or a `dyn Write`, one that
the trait object has only borrowed, and that would be dropped if it were taken
for the trait object's own? A `&mut Tap` is, where a Tap needs dropping."
  (and (drops-in-use-p)
       (null (drop-descriptor actual))
       (needs-drop-p (io-core actual))))

(defun io-object-form (form actual node)
  "FORM computes NODE's value, of the type ACTUAL, which is to be read from
or written to. Bytes handed over to be read need their place in them kept; a
reader that is only lent is marked as that (LEND, in rt-io.lisp); anything
else is ready as it is."
  (cond ((and (byte-slice-ref-p actual)
              (not (locative-ref-p (ty-of node)))) ; a `&mut &[u8]` keeps its place itself
         `(make-byte-reader ,form))
        ((lent-io-p actual) `(lend ,form))
        (t form)))

(defun require-io (node ty trait)
  "A value of the type TY is given where TRAIT, Read or Write, is wanted."
  (flet ((verdict ()
           (cond ((member trait (io-traits-of ty) :test #'string=) t)
                 ;; (what is lent to be changed is asked for what it is itself,
                 ;; as by `io::copy`, and rustc points at the whole of it)
                 ((unmet-argument-said node
                                       (let ((inner (prune ty)))
                                         (if (and (ref-type-p inner) (second inner)) (third inner) ty))
                                       trait nil (and node (expr-start node)))
                  t)
                 ((type-vars-in ty) nil)
                 ;; (what Rust has an impl for, and nothing here carries out)
                 (t (rust-error node "a `~A` is not ~:[written to~;read from~] here~@[: ~A~]"
                                (type-string ty) (string= trait "Read")
                                (let ((inner (prune ty)))
                                  (and (ref-type-p inner) (not (second inner))
                                       (io-traits-of (list :ref t (third inner)))
                                       "it is read from and written to through a `&mut`")))))))
    (unless (verdict)
      (defer (unless (verdict)
               (rust-error node "type annotations needed: something to ~:[write to~;read from~] is ~
                                 wanted here, and nothing says what this is"
                           (string= trait "Read")))))))

(defun cannot-write-error (node ty)
  "The error that rustc reports of NODE, which is of the type TY and was
given to `write!` to be written into, where nothing in Rust writes into such
a type: E0599, of the `write_fmt` that the macro calls on it. NIL where the
table has an impl of `Write` for TY, or TY a `write_fmt` of its own."
  (let ((trait (std-trait "Write"))
        (known (prune ty)))
    (when (and (eq (implements known trait) :no)
               (not (own-member-p (peel known) "write_fmt")))
      (let ((said (type-said known)))
        (if (find-if (lambda (impl) (heading-fits-p impl known nil)) (trait-impls trait))
            ;; a `&mut` of what is not written into: there is an impl, and it
            ;; asks what the type has not got
            (loc-error (expr-start node)
                       (format nil "the method `write_fmt` exists for ~A `~A`, but its trait bounds were not satisfied"
                               (type-kind-word known) said)
                       :code "E0599"
                       :label (format nil "method cannot be called on `~A` due to unsatisfied trait bounds"
                                      said)
                       :notes (list (list (format nil "the following trait bounds were not satisfied:~%~A"
                                                  (unmet-bound-said known trait nil)))))
            (loc-error (expr-start node)
                       (format nil "cannot write into `~A`" said)
                       :code "E0599"
                       :label (format nil "method not found in `~A`" said)
                       :notes (list (list "must implement `io::Write`, `fmt::Write`, or have a `write_fmt` method"))))))))

(defun check-io-argument (arg param)
  "ARG is passed where a reader or a writer is taken by value: PARAM is
\(:reader T) or (:writer T), T being the type it turns out to have."
  (let ((actual (settle-bytes (check-expr arg))))
    (must-unify arg (second param) actual)
    (require-io arg actual (if (eq (car param) :reader) "Read" "Write"))
    (when (byte-slice-ref-p actual)
      (setf (info arg :coerce) (list :io actual)))))

(defun require-bytes-like (node ty)
  "A value of the type TY is given where `impl AsRef<[u8]>` is wanted: what
fs::write is to put in the file."
  (settle-bytes (peel ty))
  (flet ((verdict ()
           (let ((inner (peel ty)))
             (cond ((or (member inner '(:str :string)) (bytes-type-p inner)) t)
                   ((unmet-argument-said node ty "AsRef" (list (list :slice :u8))) t)
                   ((type-vars-in inner) nil)
                   ;; (what Rust has an impl for, and nothing here carries out)
                   (t (rust-error node "a `~A` is not taken for text or bytes here" (type-string ty)))))))
    (unless (verdict)
      (defer (unless (verdict)
               (rust-error node "type annotations needed: text or bytes are wanted here, and ~
                                 nothing says what this is"))))))

(defun check-error-payload (arg)
  "ARG is what an io::Error is made from: a message, or another error."
  (let* ((actual (check-expr arg))
         (boxed (list :box (trait-object-type (std-trait "Error"))))
         (conversion (find-conversion actual boxed)))
    (cond (conversion (setf (info arg :coerce) (list :into conversion boxed)))
          (t
           ;; (the box that rustc names is of an error that can be sent to
           ;; another thread, which no type here says)
           (let ((said (type-said actual))
                 (box "Box<(dyn std::error::Error + Send + Sync + 'static)>"))
             (say-kept
              (loc-error (expr-start arg)
                         (format nil "the trait bound `~A: Into<~A>` is not satisfied" said box)
                         :code "E0277"
                         :label (format nil "the trait `std::error::Error` is not implemented for `~A`"
                                        said)
                         :notes (list (list (format nil "required for `~A` to implement `From<~A>`"
                                                    box said))
                                      (list (format nil "required for `~A` to implement `Into<~A>`"
                                                    said box))))))))))

;;; Methods. SELF is the type of the receiver they were found for.

(defun taken-reader-drop (call self)
  "How the reader that CALL, a method call, is made on is dropped by the
method, which takes it whole and was found for the type SELF: what DROP-AS
\(rt-rc.lisp) is told. NIL where there is nothing to do, and where the reader
is only lent to the call: reached through a reference, an Rc or a guard, as
`(&mut reader).lines()` is, or named by a path."
  (and (consp call)
       (eq (car call) :method-call)
       (let ((ty (prune (ty-of (second call)))))
         (loop while (eq (type-head ty) :box)
               do (setf ty (prune (second ty))))
         (and (eq ty (prune self))
              (drop-descriptor ty)))))

(defun reading-method (self params item function)
  "A method that takes the reader it is called on whole and gives an
iterator over what is read from it, each ITEM in an io::Result: FUNCTION, of
rt-io.lisp, makes it. The reader is the iterator's from then on, to drop:
FUNCTION is told how, after the arguments, where there is something to do."
  (let ((call nil))
    (make-bm :value params
             ;; (asked once the call is checked, and told which call it is)
             (lambda (node)
               (setf call node)
               (list :iter (io-result-type item)))
             (lambda (reader &rest arguments)
               (let ((how (taken-reader-drop call self)))
                 `(,function ,reader ,@arguments ,@(and how `(',how))))))))

(defun reader-method (name self)
  "A method of Read."
  (let ((buffer (list :ref t (list :slice :u8))))
    (string-case name
      ("read" (rt :mut (list buffer) (io-result-type :usize) 'io-read))
      ("read_exact" (rt :mut (list buffer) (io-result-type :unit) 'io-read-exact))
      ("read_to_end" (rt :mut (list (list :ref t (list :vec :u8))) (io-result-type :usize)
                         'io-read-to-end))
      ("read_to_string" (rt :mut (list (list :ref t :string)) (io-result-type :usize)
                            'io-read-to-string))
      ("bytes" (reading-method self nil :u8 'io-bytes))
      ("by_ref" (builtin :mut nil (list :ref t self) (r) r)))))

(defun buf-reader-method (name self)
  "A method of BufRead."
  (string-case name
    ("read_line" (rt :mut (list (list :ref t :string)) (io-result-type :usize) 'io-read-line))
    ("lines" (reading-method self nil :string 'io-lines))
    ("read_until" (rt :mut (list :u8 (list :ref t (list :vec :u8))) (io-result-type :usize)
                      'io-read-until))
    ("split" (reading-method self (list :u8) (list :vec :u8) 'io-split))))

(defun writer-method (name self)
  "A method of Write."
  (let ((bytes (list :ref nil (list :slice :u8))))
    (string-case name
      ("write" (rt :mut (list bytes) (io-result-type :usize) 'io-write))
      ("write_all" (rt :mut (list bytes) (io-result-type :unit) 'io-write-all))
      ("flush" (rt :mut nil (io-result-type :unit) 'io-flush))
      ("by_ref" (builtin :mut nil (list :ref t self) (w) w)))))

(defun io-trait-method (ty name)
  "The method NAME that Read, BufRead or Write gives the type TY.
=> the method; and which of the three traits has it, by its name."
  (let ((traits (io-traits-of ty)))
    (loop for (trait . table) in '(("Read" . reader-method)
                                   ("BufRead" . buf-reader-method)
                                   ("Write" . writer-method))
          do (when (member trait traits :test #'string=)
               (let ((method (funcall table name ty)))
                 (when method (return (values method trait))))))))

(defun own-io-method (ty name)
  "The method NAME that Read or Write provides for TY, a struct of the
program's own that implements the trait: read_to_string, write_all and so
on, which rt-io.lisp does by calling the struct's `read` or `write`. What
the impl itself defines is found as any trait method is."
  (let ((traits (io-traits-of ty)))
    (and traits
         (notany (lambda (trait)
                   (cl:some (lambda (impl) (gethash name (timpl-methods impl)))
                            (trait-impls-for (std-trait trait) ty)))
                 traits)
         (io-trait-method ty name))))

(defun slice-reader-method (ty name)
  "`impl Read for &[u8]`. What is read is left behind, so a method that
takes `&mut self` takes a `&mut &[u8]`: a locative, to where the slice is
kept. One that takes the reader whole is given its bytes."
  (let* ((inner (prune (third ty)))
         (method (and (not (second ty))
                      (eq (type-head inner) :slice)
                      (or (reader-method name ty) (buf-reader-method name ty))
                      ;; (a slice's own `split` is another thing altogether)
                      (not (vec-method inner name))
                      (byte-slice-ref-p (settle-bytes ty))
                      (io-trait-method ty name))))
    (cond ((null method) nil)
          ((eq (bm-self method) :value)
           (make-bm :value (bm-params method) (bm-ret method)
                    (lambda (bytes &rest arguments)
                      (apply (bm-emit method) `(make-byte-reader ,bytes) arguments))))
          (t method))))

(defun shared-handle-method (ty name)
  "`impl Read for &File`, `impl Write for &File` and the like. It is the
reference that such a method borrows mutably, and the File that it uses."
  (and (shared-handle-p ty) (io-trait-method ty name)))

(defun vec-writer-method (ty name)
  "`impl Write for Vec<u8>`: what is written goes on the end."
  (and (eq (car ty) :vec)
       (member name '("write" "write_all" "flush") :test #'string=)
       (byte-type-p (second (settle-bytes ty)))
       (writer-method name ty)))

(defun std-generic-method (ty name)
  "The method NAME of a BufReader<R>, a BufWriter<W> or a Cursor<T>."
  (destructuring-bind (kind inner) (cdr (settle-bytes ty))
    (let ((inner (prune inner)))
      (flet ((whole (form-of)
               ;; what it was made around, which a BufReader of bytes no longer has
               (and (not (byte-slice-ref-p inner))
                    (string-case name
                      ("get_ref" (make-bm :ref nil (list :ref nil inner) form-of))
                      ("get_mut" (and (container-type-p inner)
                                      (make-bm :mut nil (list :ref t inner) form-of)))
                      ("into_inner"
                       (if (eq kind 'buf-writer)
                           ;; (in Rust the error is an IntoInnerError, which holds the writer)
                           (make-bm :value nil (io-result-type inner)
                                    (lambda (w) `(ok ,(funcall form-of w))))
                           (make-bm :value nil inner form-of)))))))
        (or (ecase kind
              (buf-reader (whole (lambda (r) `(reader-inner ,r))))
              (buf-writer (whole #'identity))
              (cursor
               (or (whole (lambda (c) `(cursor-inner ,c)))
                   (string-case name
                     ("position" (builtin :ref nil :u64 (c) `(byte-reader-pos ,c)))
                     ("set_position" (builtin :mut (list :u64) :unit (c to)
                                       `(progn (setf (byte-reader-pos ,c) ,to) nil)))))))
            (io-trait-method ty name))))))

(defun io-error-method (name)
  (string-case name
    ("kind" (rt :ref nil (list :adt 'error-kind) 'io-error-kind))
    ("raw_os_error" (rt :ref nil (list :option :i32) 'io-error-raw-os-error))))

(defun open-options-method (name)
  (flet ((flag (accessor)
           ;; each gives the options back, to say more of: `.read(true).open(path)`
           (make-bm :mut (list :bool) (list :ref t :open-options)
                    (lambda (o on) `(let ((o ,o)) (setf (,accessor o) ,on) o)))))
    (string-case name
      ("read" (flag 'open-options-read))
      ("write" (flag 'open-options-write))
      ("append" (flag 'open-options-append))
      ("truncate" (flag 'open-options-truncate))
      ("create" (flag 'open-options-create))
      ("create_new" (flag 'open-options-create-new))
      ;; (a File is shut when it is dropped: see drops.lisp)
      ("open" (setf (crate-drops *crate*) t)
              (rt :ref (list '(:path-like)) (io-result-type :file) 'open-options-open)))))

(defun file-type-test (name of)
  "is_file, is_dir or is_symlink, asked of the form that OF makes of the receiver."
  (let ((test (string-case name
                ("is_file" 'file-type-file-p)
                ("is_dir" 'file-type-dir-p)
                ("is_symlink" 'file-type-symlink-p))))
    (and test (make-bm :ref nil :bool (lambda (x) `(,test ,(funcall of x)))))))

(defun metadata-method (name)
  (or (file-type-test name (lambda (m) `(fs-meta-file-type ,m)))
      (string-case name
        ("len" (rt :ref nil :u64 'fs-meta-size))
        ("file_type" (rt :ref nil :file-type 'fs-meta-file-type)))))

(defun dir-entry-method (name)
  (string-case name
    ("path" (rt :ref nil :path-buf 'dir-entry-path))
    ("file_name" (builtin :ref nil :os-string (e) `(to-string (dir-entry-name ,e))))
    ;; (neither follows a symbolic link: an entry that is one says so)
    ("metadata" (builtin :ref nil (io-result-type :metadata) (e)
                  `(fs-symlink-metadata (dir-entry-path ,e))))
    ("file_type" (builtin :ref nil (io-result-type :file-type) (e)
                   `(fs-file-type (dir-entry-path ,e))))))

(defun path-disk-method (name)
  "What a Path can find out from the disk."
  (let ((entries (list :iter (io-result-type :dir-entry))))
    (flet ((test (function) (make-bm :ref nil :bool (lambda (p) `(path-type-p ,p #',function)))))
      (string-case name
        ("exists" (rt :ref nil :bool 'path-exists-p))
        ("is_file" (test 'file-type-file-p))
        ("is_dir" (test 'file-type-dir-p))
        ("is_symlink" (builtin :ref nil :bool (p) `(path-type-p ,p #'file-type-symlink-p nil)))
        ("try_exists" (rt :ref nil (io-result-type :bool) 'fs-exists))
        ("metadata" (rt :ref nil (io-result-type :metadata) 'fs-metadata))
        ("symlink_metadata" (rt :ref nil (io-result-type :metadata) 'fs-symlink-metadata))
        ("read_dir" (rt :ref nil (io-result-type entries) 'fs-read-dir))
        ("canonicalize" (rt :ref nil (io-result-type :path-buf) 'fs-canonicalize))
        ("read_link" (rt :ref nil (io-result-type :path-buf) 'fs-read-link))))))

(defun io-iterator-type (name module arity)
  "The standard library's own names for what reading yields: io::Lines<B>,
fs::ReadDir. ARITY checks how many type arguments were written."
  (flet ((yields (ty n) (funcall arity n) (list :iter (io-result-type ty))))
    (if (equal module "io")
        (string-case name
          ("Lines" (yields :string 1))
          ("Split" (yields (list :vec :u8) 1))
          ("Bytes" (yields :u8 1)))
        (string-case name
          ("ReadDir" (yields :dir-entry 0))))))

;;; ------------------------------------------------------------------
;;; Dispatch: see FIND-BUILTIN-METHOD and BUILTIN-FN-AT

(defun io-method (ty name expected)
  "The method NAME of TY, one of the standard library's types that are a
keyword here."
  (case ty
    ((:path :path-buf) (or (path-method ty name expected) (path-disk-method name)))
    ((:os-str :os-string) (os-str-method ty name expected))
    (:io-error (io-error-method name))
    (:open-options (open-options-method name))
    (:once (call-once-method name))
    (:command (command-method name))
    (:exit-status (exit-status-method name))
    (:metadata (metadata-method name))
    (:file-type (file-type-test name #'identity))
    (:dir-entry (dir-entry-method name))
    (:utf8-error (string-case name
                   ("valid_up_to" (rt :ref nil :usize 'utf8-error-valid-up-to))
                   ("error_len" (builtin :ref nil (list :option :usize) (e)
                                  `(option-of (utf8-error-error-len ,e))))))
    (:from-utf8-error (string-case name
                        ("utf8_error" (builtin :ref nil :utf8-error (e) e))
                        ("as_bytes" (rt :ref nil (list :ref nil (list :slice :u8)) 'utf8-error-bytes))
                        ("into_bytes" (rt :value nil (list :vec :u8) 'utf8-error-bytes))))
    (t (or (case ty
             (:file (string-case name
                      ("metadata" (rt :ref nil (io-result-type :metadata) 'file-metadata))
                      ("set_len" (rt :ref (list :u64) (io-result-type :unit) 'file-set-len))
                      (("sync_all" "sync_data") (rt :ref nil (io-result-type :unit) 'file-sync))))
             (:stdin (string-case name
                       ;; Stdin locks itself for these, so `&self` will do
                       ("read_line" (rt :ref (list (list :ref t :string)) (io-result-type :usize)
                                        'io-read-line))
                       ("lines" (rt :value nil (list :iter (io-result-type :string)) 'io-lines))
                       ("lock" (builtin :ref nil :stdin-lock (s) s))))
             (:stdout (and (string= name "lock") (builtin :ref nil :stdout-lock (s) s)))
             (:stderr (and (string= name "lock") (builtin :ref nil :stderr-lock (s) s))))
           (io-trait-method ty name)))))

(defun io-function (segs)
  "The function that the path SEGS names, if a type or a module of this file
has one."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (module (and (> n 2) (nth (- n 3) segs)))
         (like (list '(:path-like)))
         (both (list '(:path-like) '(:path-like)))
         (r (fresh)))
    (flet ((fn (params ret emit) (make-bm nil params ret emit))
           (call (params ret function)
             (make-bm nil params ret (lambda (&rest arguments) `(,function ,@arguments)))))
      (string-case head
        ("Path" (string-case last
                  ("new" (fn (list '(:os-like :lent)) (list :ref nil :path)
                             (lambda (s) `(as-fs-path ,s))))))
        ("PathBuf" (string-case last
                     ("new" (fn nil :path-buf (lambda () '(make-fs-path ""))))
                     ("from" (fn like :path-buf (lambda (s) `(fs-path-from ,s))))))
        ("OsStr" (string-case last
                   ("new" (fn (list '(:os-like :lent)) (list :ref nil :os-str)
                              (lambda (s) `(os-text ,s))))))
        ("OsString" (string-case last
                      ("new" (fn nil :os-string (lambda () '(new-string))))
                      ("from" (fn like :os-string (lambda (s) `(to-string (os-text ,s)))))))
        ;; bytes that may be text
        ("String" (string-case last
                    ("from_utf8" (call (list (list :vec :u8)) (list :result :string :from-utf8-error)
                                       'string-from-utf8))
                    ;; (a Cow<str> in Rust, which only makes a String when it has to)
                    ("from_utf8_lossy" (call (list (list :ref nil (list :slice :u8))) :string
                                             'string-from-utf8-lossy))))
        ("str" (string-case last
                 ("from_utf8" (call (list (list :ref nil (list :slice :u8)))
                                    (list :result (str-ref) :utf8-error)
                                    'str-from-utf8))))
        ("File" (string-case last
                  ;; (a File is shut when it is dropped: see drops.lisp)
                  ("open" (setf (crate-drops *crate*) t)
                          (call like (io-result-type :file) 'file-open))
                  ("create" (setf (crate-drops *crate*) t)
                            (call like (io-result-type :file) 'file-create))
                  ("create_new" (setf (crate-drops *crate*) t)
                                (call like (io-result-type :file) 'file-create-new))
                  ("options" (call nil :open-options 'make-open-options))))
        ("OpenOptions" (string-case last
                         ("new" (call nil :open-options 'make-open-options))))
        ("fs"
         (if (equal module "unix")
             ;; std::os::unix::fs
             (string-case last
               ("symlink" (call both (io-result-type :unit) 'fs-symlink)))
             (string-case last
               ("read" (call like (io-result-type (list :vec :u8)) 'fs-read))
               ("read_to_string" (call like (io-result-type :string) 'fs-read-to-string))
               ("write" (call (list '(:path-like) '(:bytes-like)) (io-result-type :unit) 'fs-write))
               ("create_dir" (call like (io-result-type :unit) 'fs-create-dir))
               ("create_dir_all" (call like (io-result-type :unit) 'fs-create-dir-all))
               ("remove_file" (call like (io-result-type :unit) 'fs-remove-file))
               ("remove_dir" (call like (io-result-type :unit) 'fs-remove-dir))
               ("remove_dir_all" (call like (io-result-type :unit) 'fs-remove-dir-all))
               ("rename" (call both (io-result-type :unit) 'fs-rename))
               ("copy" (call both (io-result-type :u64) 'fs-copy))
               ("hard_link" (call both (io-result-type :unit) 'fs-hard-link))
               ("read_dir" (call like (io-result-type (list :iter (io-result-type :dir-entry)))
                                 'fs-read-dir))
               ("metadata" (call like (io-result-type :metadata) 'fs-metadata))
               ("symlink_metadata" (call like (io-result-type :metadata) 'fs-symlink-metadata))
               ("exists" (call like (io-result-type :bool) 'fs-exists))
               ("canonicalize" (call like (io-result-type :path-buf) 'fs-canonicalize))
               ("read_link" (call like (io-result-type :path-buf) 'fs-read-link)))))
        ("io" (string-case last
                ("stdin" (fn nil :stdin (lambda () '*standard-input*)))
                ("stdout" (fn nil :stdout (lambda () '*standard-output*)))
                ("stderr" (fn nil :stderr (lambda () '*error-output*)))
                ;; io::copy(&mut reader, &mut writer)
                ("copy" (let ((w (fresh)))
                          (call (list (list :reader r) (list :writer w)) (io-result-type :u64)
                                'io-copy)))
                ("read_to_string" (call (list (list :reader r)) (io-result-type :string)
                                        'io-read-all-text))))
        ("Error"
         (and (equal module "io")
              (let ((kind (list :adt 'error-kind)))
                (string-case last
                  ("new" (call (list kind '(:error-payload)) :io-error 'io-error-custom))
                  ("other" (fn (list '(:error-payload)) :io-error
                               (lambda (payload) `(io-error-custom :other ,payload))))
                  ("from" (call (list kind) :io-error 'io-error-of-kind))
                  ("from_raw_os_error" (call (list :i32) :io-error 'os-error))
                  ("last_os_error" (fn nil :io-error (lambda () '(os-error (sb-alien:get-errno)))))))))
        ("BufReader" (string-case last
                       ("new" (fn (list (list :reader r)) (list :std 'buf-reader r)
                                  (lambda (reader) `(buffer-reader 8192 ,reader))))
                       ("with_capacity" (call (list :usize (list :reader r))
                                              (list :std 'buf-reader r) 'buffer-reader))))
        ("BufWriter" (string-case last
                       ("new" (fn (list (list :writer r)) (list :std 'buf-writer r) #'identity))
                       ("with_capacity" (fn (list :usize (list :writer r)) (list :std 'buf-writer r)
                                            (lambda (capacity writer)
                                              (declare (ignore capacity))
                                              writer)))))
        ("Cursor" (string-case last
                    ("new" (call (list r) (list :std 'cursor r) 'make-cursor))))
        ("env" (string-case last
                 ("current_dir" (call nil (io-result-type :path-buf) 'current-dir))
                 ("temp_dir" (call nil :path-buf 'temp-dir))
                 ("var" (call like (list :result :string (list :adt 'var-error)) 'env-var))
                 ("set_var" (call both :unit 'env-set-var))
                 ("remove_var" (call like :unit 'env-remove-var))))))))
