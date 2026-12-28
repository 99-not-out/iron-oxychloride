;;;; types.lisp -- Rust types as s-expressions, unification, and the crate registry
;;;;
;;;; Types:  :i32 :u8 ... :f64 :bool :char :str :string :unit :never
;;;;         (:ref mut-p T) (:box T) (:vec T) (:slice T) (:array T n)
;;;;         (:option T) (:result T E) (:tuple T...) (:adt lisp-symbol T...)
;;;;         (:fn (T...) R) (:iter T) (:dyn (trait-symbol...) impl-p)
;;;;         :formatter :fmt-error, the keywords of *OPAQUE-TYPES*,
;;;;         (:std lisp-symbol T...) for each of *STD-GENERICS*, and TV
;;;;         structs (inference variables).
;;;;
;;;; (:dyn (shape) nil) is `dyn Shape`; with a true third element it is the
;;;; `impl Shape` of a parameter or result, which is represented the same way.
;;;;
;;;; (:adt pair :i32) is `Pair<i32>`: the symbol names the generic struct, the
;;;; rest are its type arguments. The signature of a generic function or impl
;;;; is written over (:param "T"), its type parameters, and (:proj T trait
;;;; "Item"), an associated type of one; both are gone, replaced by inference
;;;; variables or by types, before a body is checked. See generics.lisp.

(in-package :clrust)

;;; ------------------------------------------------------------------
;;; Inference variables

;;; DEFAULTED: no code said what the literal is, and it was taken to be the
;;; type that a literal of its kind is when nothing says (see FINISH-INFERENCE).
(defstruct (tv (:constructor %make-tv (id kind))) id kind ref defaulted)

(defvar *tv-counter* 0)
(defvar *tvs* nil "Inference variables made while checking the current body.")

(defun fresh (&optional (kind :any))
  "A new inference variable. KIND is :any, :int ({integer}) or :float ({float})."
  (let ((v (%make-tv (incf *tv-counter*) kind)))
    (push v *tvs*)
    v))

(defun prune (ty)
  (loop while (and (tv-p ty) (tv-ref ty)) do (setf ty (tv-ref ty)))
  ty)

(defvar *trail* nil
  "Inside WITH-TRIAL-UNIFICATION: a box holding the inference variables bound so far.")

(defun bind-ref (v ty)
  (when *trail* (push v (car *trail*)))
  (setf (tv-ref v) ty)
  t)

(defmacro with-trial-unification (&body body)
  "Run BODY, then forget every binding of an inference variable it made."
  `(let ((*trail* (list nil)))
     (unwind-protect (progn ,@body)
       (dolist (v (car *trail*)) (setf (tv-ref v) nil)))))

(defparameter *int-types* '(:i8 :i16 :i32 :i64 :i128 :isize :u8 :u16 :u32 :u64 :u128 :usize))

(defun int-type-p (ty) (and (member ty *int-types*) t))
(defun float-type-p (ty) (and (member ty '(:f32 :f64)) t))
(defun int-signed-p (ty) (and (member ty '(:i8 :i16 :i32 :i64 :i128 :isize)) t))
(defun int-bits (ty)
  (ecase ty ((:i8 :u8) 8) ((:i16 :u16) 16) ((:i32 :u32) 32)
            ((:i64 :u64 :isize :usize) 64) ((:i128 :u128) 128)))
(defun int-min (ty) (if (int-signed-p ty) (- (ash 1 (1- (int-bits ty)))) 0))
(defun int-max (ty) (1- (ash 1 (if (int-signed-p ty) (1- (int-bits ty)) (int-bits ty)))))

(defun numeric-type-p (ty)
  (let ((ty (prune ty)))
    (or (int-type-p ty) (float-type-p ty)
        (and (tv-p ty) (member (tv-kind ty) '(:int :float)) t))))

(defun integral-type-p (ty)
  (let ((ty (prune ty)))
    (or (int-type-p ty) (and (tv-p ty) (eq (tv-kind ty) :int)))))

(defun tuple-type (elements) (if elements (cons :tuple elements) :unit))
(defun ref-type-p (ty) (and (consp ty) (eq (car ty) :ref)))
(defun type-head (ty) (and (consp ty) (car ty)))

(defun map-type (fn ty)
  "TY, which is not atomic, with FN applied to each type it is made of."
  (ecase (car ty)
    (:ref (list :ref (second ty) (funcall fn (third ty))))
    ((:vec :option :box :slice :iter) (list (car ty) (funcall fn (second ty))))
    (:result (list :result (funcall fn (second ty)) (funcall fn (third ty))))
    (:tuple (cons :tuple (mapcar fn (cdr ty))))
    (:array (list :array (funcall fn (second ty)) (third ty)))
    (:adt (if (cddr ty) (list* :adt (second ty) (mapcar fn (cddr ty))) ty))
    (:std (list* :std (second ty) (mapcar fn (cddr ty))))
    ((:dyn :param) ty)
    (:proj (list :proj (funcall fn (second ty)) (third ty) (fourth ty)))
    ;; (what follows the result says how it may be called: see FN-TRAIT-MARK)
    (:fn (list* :fn (mapcar fn (second ty)) (funcall fn (third ty)) (cdddr ty)))))

(defun fn-trait-mark (trait)
  "What follows the result in the type of something that is said to be an
`Fn(..)`, an `FnMut(..)` or an `FnOnce(..)`: a list of :SHARED, :MUT or :ONCE.
Nothing follows it in the type of a closure as it is written, or of a
`fn(..)`; and two types that differ in this alone are the same type."
  (cond ((equal trait "FnOnce") '(:once))
        ((equal trait "FnMut") '(:mut))
        ((equal trait "Fn") '(:shared))))

(defun fn-once-type-p (ty)
  "Is TY an `FnOnce`, boxed or not: a closure that calling uses up?"
  (let ((ty (prune ty)))
    (when (eq (type-head ty) :box) (setf ty (prune (second ty))))
    (and (eq (type-head ty) :fn) (eq (fourth ty) :once))))

(defun type-parts (ty)
  "The types that TY, which is not atomic, is made of."
  (ecase (car ty)
    (:ref (list (third ty)))
    ((:vec :option :box :slice :iter :array :proj) (list (second ty)))
    (:result (list (second ty) (third ty)))
    (:tuple (cdr ty))
    ((:adt :std) (cddr ty))
    ((:dyn :param) nil)
    (:fn (append (second ty) (list (third ty))))))

(defun resolve (ty)
  "TY with every bound inference variable replaced by what it stands for."
  (let ((ty (prune ty)))
    (if (atom ty) ty (map-type #'resolve ty))))

(defun type-vars-in (ty)
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (list ty))
          ((atom ty) nil)
          (t (loop for part in (type-parts ty) append (type-vars-in part))))))

(defun concrete-type-p (ty)
  "Is TY known in full: no inference variable left in it, and no type parameter?"
  (let ((ty (prune ty)))
    (cond ((tv-p ty) nil)
          ((atom ty) t)
          ((member (car ty) '(:param :proj)) nil)
          (t (every #'concrete-type-p (type-parts ty))))))

;;; Traits. (Before TYPE-STRING, which prints their names.)

(defstruct trait
  name                                  ; "Shape"
  sym                                   ; SHAPE: names the trait in (:dyn (shape)), and
                                        ; prefixes its generic functions, SHAPE.AREA
  params                                ; type parameters: ((name default-syntax) ...)
  supers                                ; supertraits, as type syntax
  (methods (make-hash-table :test 'equal))   ; name -> TMETHOD
  assoc-types                           ; names of associated types
  (consts (make-hash-table :test 'equal))    ; name -> the `const` item
  impls                                 ; list of TIMPL
  std                                   ; true for a trait of the standard library
  item)

(defstruct tmethod
  name
  item                                  ; the fn item: signature and, perhaps, a default body
  self-kind
  sym                                   ; the generic function, for a method of a trait of yours
  dyn-sig                               ; FSIG for a call through a trait object
  default)                              ; (item . fsig): the default body, checked for any Self

(defstruct timpl
  trait
  self-type
  args                                  ; the trait's type arguments
  explicit-args                         ; how many of them the impl wrote down
  assoc                                 ; alist: associated type name -> type
  (methods (make-hash-table :test 'equal))   ; name -> FSIG
  (consts (make-hash-table :test 'equal))    ; name -> GVAR
  defaults                              ; names of the methods and consts taken from the trait's defaults
  item
  ;; `impl<T> Trait for Wrapper<T>`: a template. See generics.lisp.
  params                                ; names of its type parameters
  bounds                                ; what they have to implement: list of BOUND
  env                                   ; *type-env* where it was written
  crate
  source                                ; where it was written: see SOURCE-CONTEXT
  instances                             ; type arguments -> the TIMPL made for them
  template                              ; of an impl made from a template: the template,
  bindings                              ; and an alist: parameter name -> type
  work                                  ; and what there is to compile for it
  use)                                  ; while those types are being inferred: the USE

(defparameter *opaque-types*
  '((:path . "Path") (:path-buf . "PathBuf") (:os-str . "OsStr") (:os-string . "OsString")
    (:path-display . "path::Display") (:strip-prefix-error . "StripPrefixError")
    (:io-error . "io::Error") (:file . "File") (:open-options . "OpenOptions")
    (:metadata . "Metadata") (:file-type . "FileType") (:dir-entry . "DirEntry")
    (:stdin . "Stdin") (:stdout . "Stdout") (:stderr . "Stderr")
    (:stdin-lock . "StdinLock") (:stdout-lock . "StdoutLock") (:stderr-lock . "StderrLock")
    (:utf8-error . "Utf8Error") (:from-utf8-error . "FromUtf8Error")
    (:try-from-int-error . "TryFromIntError") (:try-from-slice-error . "TryFromSliceError")
    (:borrow-error . "BorrowError") (:borrow-mut-error . "BorrowMutError")
    (:duration . "Duration") (:instant . "Instant")
    (:system-time . "SystemTime") (:system-time-error . "SystemTimeError")
    (:thread . "Thread") (:thread-id . "ThreadId") (:thread-builder . "thread::Builder")
    (:thread-scope . "thread::Scope") (:panic-payload . "Box<dyn Any + Send>")
    (:condvar . "Condvar") (:wait-timeout-result . "WaitTimeoutResult") (:recv-error . "RecvError")
    (:barrier . "Barrier") (:barrier-wait-result . "BarrierWaitResult")
    (:atomic-bool . "AtomicBool")
    (:atomic-i8 . "AtomicI8") (:atomic-i16 . "AtomicI16") (:atomic-i32 . "AtomicI32")
    (:atomic-i64 . "AtomicI64") (:atomic-isize . "AtomicIsize")
    (:atomic-u8 . "AtomicU8") (:atomic-u16 . "AtomicU16") (:atomic-u32 . "AtomicU32")
    (:atomic-u64 . "AtomicU64") (:atomic-usize . "AtomicUsize")
    (:once . "Once")
    (:command . "Command") (:stdio . "Stdio") (:exit-status . "ExitStatus")
    (:child-stdin . "ChildStdin") (:child-stdout . "ChildStdout") (:child-stderr . "ChildStderr"))
  "The types of the standard library that are a thing of their own at run
time, with nothing for a program to see inside: keyword . Rust name. A name
with `::` in it is one that only means the type after its module. See
builtins-io.lisp for what can be done with each.")

(defparameter *copy-opaque-types*
  '(:strip-prefix-error :file-type :utf8-error :try-from-int-error :try-from-slice-error
    :duration :instant :system-time :thread-id
    :wait-timeout-result :recv-error :exit-status)
  "Those of *OPAQUE-TYPES* that are Copy, or might as well be: nothing changes one.")

(defparameter *dropped-opaque-types* '(:file :command :child-stdin :child-stdout :child-stderr)
  "Those of *OPAQUE-TYPES* that have something done to them when their owner
is done with them: a File is shut, and the end of a pipe to another program,
and a Command shuts what it was given to hand on. See drops.lisp.")

(defparameter *std-generics*
  '((buf-reader "BufReader" 1) (buf-writer "BufWriter" 1) (cursor "Cursor" 1)
    (hash-map "HashMap" 2) (hash-set "HashSet" 1) (map-entry "Entry" 2)
    (vec-deque "VecDeque" 1) (linked-list "LinkedList" 1) (binary-heap "BinaryHeap" 1)
    (btree-map "BTreeMap" 2) (btree-set "BTreeSet" 1)
    (rc "Rc" 1) (weak "Weak" 1) (ref-cell "RefCell" 1) (cell "Cell" 1)
    (cell-ref "Ref" 1) (cell-mut "RefMut" 1)
    (arc "Arc" 1) (sync-weak "Weak" 1 "sync")
    (join-handle "JoinHandle" 1) (scoped-join-handle "ScopedJoinHandle" 1)
    (mutex "Mutex" 1) (mutex-guard "MutexGuard" 1)
    (rw-lock "RwLock" 1) (rw-read-guard "RwLockReadGuard" 1) (rw-write-guard "RwLockWriteGuard" 1)
    (poison-error "PoisonError" 1) (try-lock-error "TryLockError" 1)
    (sender "Sender" 1) (sync-sender "SyncSender" 1) (receiver "Receiver" 1)
    (send-error "SendError" 1) (try-send-error "TrySendError" 1)
    (once-lock "OnceLock" 1) (once-cell "OnceCell" 1)
    (lazy-lock "LazyLock" 1) (lazy-cell "LazyCell" 1) (local-key "LocalKey" 1))
  "The types of the standard library that are a thing of their own at run
time and take type arguments: symbol, Rust name, how many; and the module
whose type it is, where another module has one of the same name. `BufReader<File>`
is (:std buf-reader :file). See builtins-io.lisp, builtins-hash.lisp,
builtins-collections.lisp, builtins-rc.lisp and builtins-threads.lisp for
what can be done with each.")

(defun std-generic-named (name &optional module)
  "The entry of *STD-GENERICS* for the type called NAME. MODULE: the module
it was written after, or imported from, if any: `sync::Weak` is not `rc::Weak`."
  (let ((named (remove name *std-generics* :key #'second :test #'string/=)))
    (or (and module (find module named :key #'fourth :test #'equal))
        (find nil named :key #'fourth))))

(defparameter *atomic-types*
  '((:atomic-bool . :bool)
    (:atomic-i8 . :i8) (:atomic-i16 . :i16) (:atomic-i32 . :i32) (:atomic-i64 . :i64)
    (:atomic-isize . :isize)
    (:atomic-u8 . :u8) (:atomic-u16 . :u16) (:atomic-u32 . :u32) (:atomic-u64 . :u64)
    (:atomic-usize . :usize))
  "The atomic types of std::sync::atomic, and the type of what each holds.")

(defun opaque-type-p (ty) (and (keywordp ty) (assoc ty *opaque-types*) t))

(defun opaque-type-named (name &optional module qualified)
  "The opaque type that NAME means, MODULE being what it was written after,
if anything: `Path`, or the `Display` of `path::Display`. With QUALIFIED,
only a type that takes its module to name."
  (or (and module (car (rassoc (format nil "~A::~A" module name) *opaque-types* :test #'string=)))
      (and (not qualified) (car (rassoc name *opaque-types* :test #'string=)))))

(defparameter *written-with-module*
  '((mutex . "std::sync::Mutex") (rw-lock . "std::sync::RwLock")
    (mutex-guard . "std::sync::MutexGuard") (rw-read-guard . "std::sync::RwLockReadGuard")
    (rw-write-guard . "std::sync::RwLockWriteGuard")
    (sender . "std::sync::mpsc::Sender") (receiver . "std::sync::mpsc::Receiver")
    (weak . "std::rc::Weak") (sync-weak . "std::sync::Weak") (:condvar . "std::sync::Condvar"))
  "The types of the standard library that rustc writes with their modules in
what it says: the library has another type of the same name somewhere.")

(defvar *unsettled-literals* nil
  "True while a type is written out as rustc writes it before it has settled
what the number literals are that no code gives a type: see TYPE-STRING.")

(defun type-string (ty)
  "TY in Rust syntax, for messages: as rustc would write it. A literal that
no code gave a type is of the type it was taken to be, `i32` or `f64`: but
while *UNSETTLED-LITERALS* is true it is the `{integer}` or the `{float}` that
it was until then."
  (let ((ty (if *unsettled-literals*
                (loop while (and (tv-p ty) (tv-ref ty) (not (tv-defaulted ty)))
                      do (setf ty (tv-ref ty))
                      finally (return ty))
                (prune ty))))
    (cond ((tv-p ty) (ecase (tv-kind ty) (:any "_") (:int "{integer}") (:float "{float}")))
          ((assoc ty *written-with-module*) (cdr (assoc ty *written-with-module*)))
          ((assoc ty *atomic-types*)    ; (AtomicUsize is a name for this)
           (format nil "Atomic<~A>" (type-string (cdr (assoc ty *atomic-types*)))))
          ((opaque-type-p ty) (cdr (assoc ty *opaque-types*)))
          ((eq ty :unit) "()")
          ((eq ty :never) "!")
          ((eq ty :string) "String")
          ((eq ty :parse-int-error) "ParseIntError")
          ((eq ty :parse-float-error) "ParseFloatError")
          ((eq ty :formatter) "Formatter")
          ((eq ty :fmt-error) "fmt::Error")
          ((keywordp ty) (string-downcase (symbol-name ty)))
          ((stringp ty) ty)             ; a name standing for itself: see TRAIT-SIGNATURE-STRING
          (t (ecase (car ty)
               (:ref (format nil "&~:[~;mut ~]~A" (second ty) (type-string (third ty))))
               (:box (format nil "Box<~A>" (type-string (second ty))))
               (:vec (format nil "Vec<~A>" (type-string (second ty))))
               (:slice (format nil "[~A]" (type-string (second ty))))
               (:array (format nil "[~A; ~A]" (type-string (second ty)) (third ty)))
               (:option (format nil "Option<~A>" (type-string (second ty))))
               (:result (format nil "Result<~A, ~A>" (type-string (second ty)) (type-string (third ty))))
               (:tuple (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'type-string (cdr ty))
                               (= (length ty) 2)))
               (:adt (let ((adt (find-adt (second ty))))
                       (format nil "~A~@[<~{~A~^, ~}>~]"
                               (if adt (adt-name adt) (string-downcase (second ty)))
                               (mapcar #'type-string (cddr ty)))))
               ;; (rustc writes the lifetime that a guard has: Ref<'_, u32>)
               (:std (format nil "~A<~:[~;'_, ~]~{~A~^, ~}>"
                             (or (cdr (assoc (second ty) *written-with-module*))
                                 (second (assoc (second ty) *std-generics*)))
                             (guard-inner ty)
                             (mapcar #'type-string (cddr ty))))
               (:param (second ty))
               (:proj (let ((trait (get (third ty) 'trait)))
                        (if (eq (type-head (prune (second ty))) :param)
                            (format nil "~A::~A" (type-string (second ty)) (fourth ty))
                            (format nil "<~A as ~A>::~A" (type-string (second ty))
                                    (if trait (trait-name trait) "_") (fourth ty)))))
               (:fn (format nil "fn(~{~A~^, ~})~:[ -> ~A~;~]" (mapcar #'type-string (second ty))
                            (eq (prune (third ty)) :unit) (type-string (third ty))))
               (:iter (format nil "impl Iterator<Item = ~A>" (type-string (second ty))))
               (:dyn (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" (third ty)
                             (mapcar (lambda (sym)
                                       (let ((trait (get sym 'trait)))
                                         (if trait (trait-name trait) (string-downcase sym))))
                                     (second ty)))))))))

;;; ------------------------------------------------------------------
;;; Unification

(defvar *deferred* nil "Checks to run once the body's types are all known.")
(defmacro defer (&body body) `(push (lambda () ,@body) *deferred*))

(defvar *before-defaults* nil
  "What to try once a body is checked, before a number that nothing gave a
type to is given the usual one: each a function, that may know a better. See
SETTLE-BEFORE-DEFAULTS, which calls them.")
(defmacro before-defaults ((final) &body body)
  "BODY is tried once the body being checked has been gone through, and again
for as long as others like it find things out. It gives true when it has no
more to do. When nothing more is to be found out, it is called a last time
with FINAL true, and has to make do with what there is."
  `(push (lambda (,final) (declare (ignorable ,final)) ,@body) *before-defaults*))

(defvar *uses* :off
  "While a body is checked: the generic functions and impls used in it, each
a USE, to be given their Lisp functions once the body's types are known.")
(defvar *view-infos* :off
  "While a body is checked: (node . key) for what was noted about a generic
struct or enum whose type arguments were not known yet.")

(defun occurs-in (v ty) (member v (type-vars-in ty)))

(defun bind-tv (v ty)
  (cond ((tv-p ty)
         (cond ((eq (tv-kind v) :any) (bind-ref v ty))
               ((eq (tv-kind ty) :any) (bind-ref ty v))
               ((eq (tv-kind v) (tv-kind ty)) (bind-ref v ty))
               (t nil)))
        ((and (ecase (tv-kind v)
                (:any t)
                (:int (int-type-p ty))
                (:float (float-type-p ty)))
              (not (occurs-in v ty)))
         (bind-ref v ty))
        (t nil)))

(defun unify (a b)
  "Make A and B the same type, binding inference variables. True on success."
  (let ((a (prune a)) (b (prune b)))
    (cond ((eq a b) t)
          ((tv-p a) (bind-tv a b))
          ((tv-p b) (bind-tv b a))
          ((and (consp a) (consp b) (eq (car a) (car b)))
           (ecase (car a)
             (:ref (and (eq (second a) (second b)) (unify (third a) (third b))))
             ((:vec :option :box :slice :iter) (unify (second a) (second b)))
             (:result (and (unify (second a) (second b)) (unify (third a) (third b))))
             (:tuple (and (= (length a) (length b)) (every #'unify (cdr a) (cdr b))))
             (:array (and (unify (second a) (second b)) (eql (third a) (third b))))
             ((:adt :std) (and (eq (second a) (second b))
                               (= (length a) (length b))
                               (every #'unify (cddr a) (cddr b))))
             (:dyn (equal (second a) (second b)))
             ((:param :proj) (equal a b))
             (:fn (and (= (length (second a)) (length (second b)))
                       (every #'unify (second a) (second b))
                       (unify (third a) (third b))))))
          (t nil))))

(defun could-unify (a b)
  "Would A and B unify? Nothing is bound."
  (with-trial-unification (unify a b)))

(defun rc-inner (ty)
  "What the type TY points at, when it is an `Rc<T>` or an `Arc<T>`. TY is pruned."
  (and (eq (type-head ty) :std) (member (second ty) '(rc arc)) (third ty)))

(defparameter *guard-kinds* '(cell-ref cell-mut mutex-guard rw-read-guard rw-write-guard)
  "The types of the standard library that are guards: a `Ref<T>` and a
`RefMut<T>`, which a RefCell lends what it holds by, and what a Mutex and an
RwLock lend theirs by. Each is (:std kind T).")

(defparameter *mut-guard-kinds* '(cell-mut mutex-guard rw-write-guard)
  "Those of *GUARD-KINDS* that have borrowed what they have to change it.")

(defun guard-inner (ty)
  "What the type TY has borrowed, when it is a guard: see *GUARD-KINDS*. TY is pruned."
  (and (eq (type-head ty) :std) (member (second ty) *guard-kinds*) (third ty)))

(defun mut-guard-p (ty)
  "Is TY a guard that may change what it has borrowed: a `RefMut<T>`, say?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :std) (member (second ty) *mut-guard-kinds*) t)))

(defun lazy-inner (ty)
  "What the type TY makes the first time it is looked at, when it is a
`LazyLock<T>` or a `LazyCell<T>`. TY is pruned."
  (and (eq (type-head ty) :std) (member (second ty) '(lazy-lock lazy-cell)) (third ty)))

(defun pointee (ty)
  "What a value of the type TY stands for wherever more is asked of it than
it can do itself, TY being an Rc, one of a RefCell's guards, or a LazyLock.
TY is pruned."
  (or (rc-inner ty) (guard-inner ty) (lazy-inner ty)))

(defun peel (ty)
  "Strip every reference, Box, Rc and guard layer: the type auto-deref arrives at."
  (let ((ty (prune ty)))
    (loop
      (setf ty (prune (case (type-head ty)
                        (:ref (third ty))
                        (:box (second ty))
                        (t (or (pointee ty) (return)))))))
    ty))

(defun shown-type (ty)
  "What a formatting macro makes of a value of the type TY: the type that
its references, boxes, Rcs and guards come down to. Unlike PEEL, that is no
further than a LazyLock, which `{:?}` shows without looking into it, and
which `{}` does not show at all."
  (let ((ty (prune ty)))
    (loop
      (setf ty (prune (case (type-head ty)
                        (:ref (third ty))
                        (:box (second ty))
                        (t (or (rc-inner ty) (guard-inner ty) (return)))))))
    ty))

;;; ------------------------------------------------------------------
;;; How types are represented at run time

(defun adt-of (ty)
  "The struct or enum that TY is. For `Pair<i32>` that is the struct made for
those type arguments; while they are still being inferred, a view of the
generic definition with them filled in as far as they are known."
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt)
         (let ((adt (find-adt (second ty))))
           (if (and adt (cddr ty)) (adt-at adt (cddr ty)) adt)))))

(defun shared-handle-p (ty)
  "Is TY a `&File`, or a `&` to Stdin, Stdout or Stderr? Rust reads from one
and writes to one as it does the thing itself (`impl Write for &File`), and
here it is the thing itself: the stream."
  (let ((ty (prune ty)))
    (and (ref-type-p ty)
         (not (second ty))
         (member (prune (third ty)) '(:file :stdin :stdout :stderr))
         t)))

(defun container-type-p (ty)
  "Is a value of TY a heap object with identity, mutable in place?
For these, `&mut T` is simply the object. For everything else it is a locative."
  (let ((ty (prune ty)))
    (cond ((member ty '(:string :str :formatter)) t)
          ((opaque-type-p ty) (not (member ty *copy-opaque-types*)))
          ((atom ty) nil)
          (t (case (car ty)
               ;; a trait object is the object itself, or a DYN-BOX around a value
               ((:vec :tuple :array :slice :iter :dyn) t)
               ;; (an Rc is the pointer, and it is the pointer that `*r = ..` replaces)
               (:std (not (member (second ty) '(rc weak arc sync-weak))))
               ;; (and so is a `Box<dyn Trait>`: what is put in its place may be
               ;; of another type than what was there, and so another object)
               (:box (and (not (eq (type-head (prune (second ty))) :dyn))
                          (container-type-p (second ty))))
               (:adt (let ((adt (adt-of ty))) (and adt (eq (adt-kind adt) :struct))))
               ;; a `&mut &File` is the File still
               (:ref (shared-handle-p ty))
               (t nil))))))

(defun locative-ref-p (ty)
  "Is TY a `&mut T` that must be represented as a locative?"
  (let ((ty (prune ty)))
    (and (ref-type-p ty) (second ty) (not (container-type-p (third ty))))))

(defun copy-type-p (ty)
  "Rust's `Copy`."
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (and (member (tv-kind ty) '(:int :float)) t))
          ((opaque-type-p ty) (and (member ty *copy-opaque-types*) t))
          ((keywordp ty) (not (member ty '(:string :str :formatter))))
          (t (case (car ty)
               (:ref (not (second ty)))
               (:tuple (every #'copy-type-p (cdr ty)))
               (:array (copy-type-p (second ty)))
               (:option (copy-type-p (second ty)))
               (:result (and (copy-type-p (second ty)) (copy-type-p (third ty))))
               (:adt (let ((adt (adt-of ty))) (and adt (adt-copy-p adt))))
               (:fn t)
               ;; an `impl Copy`, or an `impl` of a trait that only `Copy` types
               ;; have: no more is known of it, and no more need be
               (:dyn (let ((copy (std-trait "Copy")))
                       (and copy (member copy (trait-closure (second ty))) t)))
               (t nil))))))

(defun needs-copy-p (ty)
  "A `Copy` type that is nonetheless a mutable heap object here, so reading it
out of a place has to duplicate it to keep Rust's value semantics."
  (let ((ty (prune ty)))
    (and (consp ty)
         (copy-type-p ty)
         (case (car ty)
           ((:tuple :array :option :result) t)
           (:adt (let ((adt (adt-of ty)))
                   (or (eq (adt-kind adt) :struct)
                       (cl:some #'variant-sym (adt-variants adt)))))
           ;; (an `impl Copy`: whether it is one, COPY-VALUE finds out)
           (:dyn t)
           (t nil)))))

(defun cl-type (ty)
  "The Lisp type specifier for values of the Rust type TY."
  (let ((ty (prune ty)))
    (cond ((int-type-p ty)
           (list (if (int-signed-p ty) 'signed-byte 'unsigned-byte) (int-bits ty)))
          ((eq ty :f32) 'single-float)
          ((eq ty :f64) 'double-float)
          ((eq ty :bool) 'boolean)
          ((eq ty :char) 'character)
          ((member ty '(:str :string)) 'string)
          ((eq ty :duration) 'duration) ; (rt-time.lisp: both are integers of nanoseconds)
          ((member ty '(:instant :system-time)) 'instant)
          ((atom ty) t)
          (t (case (car ty)
               (:ref (if (locative-ref-p ty) 'loc (cl-type (third ty))))
               (:box (cl-type (second ty)))
               ((:tuple :array) 'simple-vector)
               ((:vec :slice) 'vector)
               (:option '(or (member :none) some))
               (:result '(or ok err))
               (:adt (let ((adt (adt-of ty)))
                       (cond
                         ;; (an enum with no variants has no values, and its
                         ;; Lisp type is the empty one. To declare that a
                         ;; function takes that is to say that it is never
                         ;; called, and SBCL's compiler does not get through
                         ;; such a function. Nothing is lost by not saying.)
                         ((and adt (eq (adt-kind adt) :enum) (null (adt-variants adt))) t)
                         ((null (cddr ty)) (second ty))
                         ((or (null adt) (adt-view adt)) t)
                         (t (adt-sym adt)))))
               (:fn 'function)
               (:iter 'iter)
               (:std (case (second ty)
                       ((hash-map hash-set) 'hash-table)
                       ((vec-deque linked-list binary-heap) 'vector)
                       ((btree-map btree-set) 'sorted-map)
                       (t t)))
               (t t))))))

;;; ------------------------------------------------------------------
;;; Signatures and variables

(defstruct fsig
  name                                  ; Rust path, "add" or "Point::new"
  sym                                   ; the Lisp function
  params                                ; parameter types (without self)
  param-names
  ret
  self-kind                             ; nil, :value, :ref or :mut
  self-type
  kind                                  ; :fn or :extern
  conv                                  ; per parameter: NIL, or how an argument is converted
  boxed                                 ; the receiver is passed as a trait object
  env                                   ; *type-env* for the body: type parameters that
                                        ; stand for closures, or for an instance's types
  use                                   ; of a generic function at one call: the USE that
                                        ; will say which Lisp function SYM is
  flow)                                 ; what its signature says of lifetimes: a FLOW, for the
                                        ; borrow checker

;;; A generic function: `fn largest<T: PartialOrd>(items: &[T]) -> T`. Each
;;; set of type arguments it is used with gets a Lisp function of its own.
(defstruct gfn
  name                                  ; Rust path, "largest" or "Stack::push"
  item                                  ; the fn item
  params                                ; names of the type parameters, an impl's before its own
  own                                   ; how many of them are its own: what a turbofish gives
  bounds                                ; what they have to implement: list of BOUND
  sig                                   ; FSIG over (:param ...) types; SYM is not set
  env                                   ; *type-env* where it was written
  self-type                             ; of a method: Self, over (:param ...) types
  impl                                  ; of a method of `impl Trait for Type`: that TIMPL
  crate
  source                                ; the source text it was written in
  (instances (make-hash-table :test 'equal))) ; type arguments -> FSIG

;;; `T: Summary`, `C: Contains<A, B>`, `I: Iterator<Item = u32>`
(defstruct bound
  subject                               ; the type that has to implement the trait
  trait
  args                                  ; the trait's type arguments
  assoc)                                ; alist: associated type name -> type

(defstruct gvar name sym type mutable kind value   ; consts and statics
  local                                 ; one of a `thread_local!`: VALUE makes a thread's own
  home)                                 ; where it is declared: see CONSTANT-HOME
(defstruct var
  name sym type mut
  ctx                                   ; the macro expansions that wrote its name: see LOOKUP-VAR
  kind                                  ; :local or :repl
  (depth 0)                             ; how many closures it was declared inside
  once)                                 ; holds a closure that calling uses up

(defun fsig-all-params (f)
  "Parameter types including the receiver, as Lisp sees the function."
  (if (fsig-self-kind f)
      (cons (ecase (fsig-self-kind f)
              (:value (fsig-self-type f))
              (:ref (list :ref nil (fsig-self-type f)))
              (:mut (list :ref t (fsig-self-type f))))
            (fsig-params f))
      (fsig-params f)))

(defun fsig-string (f)
  (format nil "fn ~A(~{~A~^, ~})~:[ -> ~A~;~]"
          (fsig-name f)
          (append (case (fsig-self-kind f)
                    (:value (list "self")) (:ref (list "&self")) (:mut (list "&mut self")))
                  (loop for ty in (fsig-params f)
                        for name in (fsig-param-names f)
                        collect (format nil "~A: ~A" name (type-string ty))))
          (eq (prune (fsig-ret f)) :unit) (type-string (fsig-ret f))))

;;; ------------------------------------------------------------------
;;; Crates: one per Lisp package

(defstruct crate
  package
  root                                       ; the MODULE that the crate itself is: see modules.lisp
  (types (make-hash-table :test 'equal))     ; "Point" -> ADT
  (fns (make-hash-table :test 'equal))       ; "add" -> FSIG, or GFN for a generic function
  (globals (make-hash-table :test 'equal))   ; "MAX" -> GVAR
  (aliases (make-hash-table :test 'equal))   ; "Meters" -> type
  (traits (make-hash-table :test 'equal))    ; "Shape" -> TRAIT
  (repl-vars (make-hash-table :test 'equal)) ; "x" -> VAR
  repl-moves                                 ; which of them have nothing in them: see moves.lisp
  (owners (make-hash-table :test 'equal))    ; (symbol . namespace) -> Rust path
  (key-names (make-hash-table :test 'equal)) ; "RC<MODE>" -> the type named so: see TYPE-KEY-NAME
  drops                                      ; has it an Rc or an `impl Drop`? See drops.lisp
  macros                                     ; the macro_rules! macros that what is compiled next
                                             ; may call by name, the latest first: see macros.lisp
  macro-exports                              ; and those that it may call as `crate::name!`
  (recursion-limit 128)                      ; and how deep, one from another: #![recursion_limit]
  ;; held by the thread that compiles into it: see WITH-CRATE-LOCKED, in driver.lisp
  (lock (sb-thread:make-mutex :name "a crate of Rust") :read-only t))

(defvar *crate-package* (find-package :rust-user)
  "The package Rust definitions are compiled into by default.")
(defvar *crates* (make-hash-table :test 'eq :synchronized t))
(defvar *crate* nil "The crate being compiled.")

(defun crate-for (package)
  "The crate of PACKAGE, a package or the name of one. Neither has to be
there yet. Threads that ask at the same moment are given the one crate."
  (flet ((known ()
           (let ((there (find-package package)))
             (and there (gethash there *crates*)))))
    (or (known)
        (sb-ext:with-locked-hash-table (*crates*)
          (or (known)
              (let ((package (or (find-package package) (make-package package :use '(:cl)))))
                (setf (gethash package *crates*) (make-crate :package package))))))))

(defun call-with-crate-macros (thunk)
  "Call THUNK with the macros of the crate of *CRATE-PACKAGE* there for the
parser to call. Those that are defined meanwhile are gone afterwards."
  (let* ((crate (crate-for *crate-package*))
         (*macro-scope* (crate-macros crate))
         (*macro-exports* (crate-macro-exports crate))
         (*recursion-limit* (crate-recursion-limit crate))
         (*macros-defined* '())
         (*modules-in-doubt* '()))
    (funcall thunk)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (unless (find-package :clrust-std)
    (make-package :clrust-std :use '())))

(defvar *std-crate* (make-crate :package (find-package :clrust-std))
  "Where the standard library's traits, and its generic types, are declared.")

(defvar *builtin-types* (make-hash-table :test 'equal)
  "Rust name -> ADT, for the standard types that are ordinary enums.")

(setf (gethash "Ordering" *builtin-types*)
      (register-adt '(:name "Ordering" :sym ordering :kind :enum :copy t
                      :variants ((:name "Less" :style :unit :keyword :less :disc -1)
                                 (:name "Equal" :style :unit :keyword :equal :disc 0)
                                 (:name "Greater" :style :unit :keyword :greater :disc 1)))))

;;; io::ErrorKind. (Its variants are listed in rt-io.lisp, which says what
;;; each prints as.)
(setf (gethash "ErrorKind" *builtin-types*)
      (register-adt `(:name "ErrorKind" :sym error-kind :kind :enum :copy t
                      :variants ,(loop for (keyword name) in *error-kinds*
                                       for i from 0
                                       collect (list :name name :style :unit :keyword keyword :disc i)))))

;;; env::VarError, whose NotUnicode holds the OsString that was not text.
(setf (gethash "VarError" *builtin-types*)
      (register-adt '(:name "VarError" :sym var-error :kind :enum
                      :derives ("Debug" "PartialEq" "Eq" "Clone")
                      :variants ((:name "NotPresent" :style :unit :keyword :not-present :disc 0)
                                 (:name "NotUnicode" :style :tuple
                                  :sym var-error-not-unicode :ctor %make-var-error-not-unicode :disc 1
                                  :fields (("0" :os-string var-error-not-unicode-0)))))))

;;; mpsc::TryRecvError and RecvTimeoutError: why nothing was received. (What
;;; each prints as is said in rt-sync.lisp.)
(setf (gethash "TryRecvError" *builtin-types*)
      (register-adt '(:name "TryRecvError" :sym try-recv-error :kind :enum :copy t
                      :derives ("Debug" "PartialEq" "Eq" "Clone")
                      :variants ((:name "Empty" :style :unit :keyword :empty :disc 0)
                                 (:name "Disconnected" :style :unit :keyword :disconnected :disc 1))))
      (gethash "RecvTimeoutError" *builtin-types*)
      (register-adt '(:name "RecvTimeoutError" :sym recv-timeout-error :kind :enum :copy t
                      :derives ("Debug" "PartialEq" "Eq" "Clone")
                      :variants ((:name "Timeout" :style :unit :keyword :timeout :disc 0)
                                 (:name "Disconnected" :style :unit :keyword :disconnected :disc 1)))))

;;; sync::atomic::Ordering, which is not cmp::Ordering: it is kept under its
;;; module's name as well as its own. See LIBRARY-TYPE-AT.
(setf (gethash "atomic::Ordering" *builtin-types*)
      (register-adt '(:name "Ordering" :sym atomic-ordering :kind :enum :copy t
                      :derives ("Debug" "PartialEq" "Eq" "Clone" "Hash")
                      :variants ((:name "Relaxed" :style :unit :keyword :relaxed :disc 0)
                                 (:name "Release" :style :unit :keyword :release :disc 1)
                                 (:name "Acquire" :style :unit :keyword :acquire :disc 2)
                                 (:name "AcqRel" :style :unit :keyword :acq-rel :disc 3)
                                 (:name "SeqCst" :style :unit :keyword :seq-cst :disc 4)))))

(defun library-type-at (path)
  "The enum or struct of the standard library that PATH, a list of names,
ends at: found by its last name, and by the module before that where two
modules each have one of the name."
  (let ((name (car (last path)))
        (module (and (cdr path) (nth (- (length path) 2) path))))
    (or (and module (gethash (format nil "~A::~A" module name) *builtin-types*))
        (gethash name *builtin-types*))))

;;; What a name means where it is written is the business of modules.lisp:
;;; NAME here is as it is written, or a key that FOLD-PATH made of a path.

(defun find-type-def (name)
  (or (own-type name) (values (gethash name *builtin-types*))))
(defun find-fn (name) (own-fn name))
(defun find-global (name) (own-global name))

;;; ------------------------------------------------------------------
;;; Names.  snake_case and CamelCase both become LISP-CASE.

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

(defun global-symbol (name &optional (package (here-package)))
  "The symbol called NAME for defining things on: the crate's own, or its
module's, where what is being compiled is in a module (or in PACKAGE, where
it belongs to something of another module). A name merely inherited from
another package (LIST, say, from CL) is shadowed first: Rust's `fn list()`
must not redefine CL:LIST."
  (progn
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((member status '(:internal :external)) sym)
            (status (shadow (list name) package) (find-symbol name package))
            (t (intern name package))))))

(defun inherited-function (name)
  "The symbol called NAME that the crate's package inherits from another, if
Lisp has a function, macro or special form by that name."
  (multiple-value-bind (sym status) (find-symbol name (here-package))
    (and (eq status :inherited)
         (or (fboundp sym) (special-operator-p sym))
         sym)))

(defun local-symbol (rust-name)
  "A symbol for a local variable. Usually the obvious one, so that lisp!(...)
can refer to Rust locals by name; but never one Lisp refuses to bind (T, PI...)."
  (let ((name (lisp-name rust-name)) (package (crate-package *crate*)))
    (multiple-value-bind (sym status) (find-symbol name package)
      (cond ((null status) (intern name package))
            ((or (constantp sym) (not (eq (sb-int:info :variable :kind sym) :unknown)))
             (make-symbol name))
            (t sym)))))

(defun claim (sym namespace rust-path where)
  "Record that RUST-PATH owns SYM in NAMESPACE; complain when two different
Rust names collapse onto the same Lisp name."
  (let* ((key (cons sym namespace))
         (owner (gethash key (crate-owners *crate*))))
    (when (and owner (string/= owner rust-path))
      (rust-error where "`~A` and `~A` both map to the Lisp name ~A; rename one of them"
                  owner rust-path sym))
    (set-table (crate-owners *crate*) key rust-path)
    sym))
