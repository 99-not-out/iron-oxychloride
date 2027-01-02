;;;; types.lisp -- Rust types as s-expressions, unification, and the crate registry
;;;;
;;;; Types:  :i32 :u8 ... :f64 :bool :char :str :string :unit :never
;;;;         (:ref mut-p T) (:ptr mut-p T) (:box T) (:vec T) (:slice T) (:array T n)
;;;;         (:option T) (:result T E) (:tuple T...) (:adt lisp-symbol T...)
;;;;         (:fn (T...) R) (:iter T) (:dyn (trait-symbol...) impl-p T...)
;;;;         :formatter :fmt-error, the keywords of *OPAQUE-TYPES*,
;;;;         (:std lisp-symbol T...) for each of *STD-GENERICS*, and TV
;;;;         structs (inference variables).
;;;;
;;;; (:dyn (shape) nil) is `dyn Shape`; with a true third element it is the
;;;; `impl Shape` of a parameter or result, which is represented the same way.
;;;; What its traits are given comes after that: (:dyn (feed) nil :u8) is `dyn
;;;; Feed<Item = u8>`. See objects.lisp.
;;;;
;;;; (:adt pair :i32) is `Pair<i32>`: the symbol names the generic struct, the
;;;; rest are its type arguments. The signature of a generic function or impl
;;;; is written over (:param "T"), its type parameters, and (:proj T trait
;;;; "Item"), an associated type of one; both are gone, replaced by inference
;;;; variables or by types, before a body is checked. See generics.lisp. (A
;;;; trait with type parameters of its own has its arguments there as well,
;;;; where they are known: (:proj I slice-index "Output" ((:slice T))) is
;;;; `<I as SliceIndex<[T]>>::Output`.)

(in-package :clrust.compiler)

;;; ------------------------------------------------------------------
;;; Inference variables

;;; DEFAULTED: no code said what the literal is, and it was taken to be the
;;; type that a literal of its kind is when nothing says (see FINISH-INFERENCE).
;;; SIZED: it stands for a type parameter of an impl that is not `?Sized`, and
;;; is no type that has no size: a trait object, a `str` or a slice.
;;; CALLED: the (:fn ..) that it has to be possible to call it as, where it
;;; stands for the `F: Fn(..)` of an impl (see CLOSURE-PARAMETER-NAME).
;;; HINTED: the (:fn ..) that a closure is checked as which is written for it,
;;; where a closure is one of the things that it may be (see HINT-CLOSURES).
(defstruct (tv (:constructor %make-tv (id kind &optional sized called)))
  id kind ref defaulted sized called
  (hinted nil))

(defvar *tv-counter* 0)
(defvar *tvs* nil "Inference variables made while checking the current body.")

(defvar *never-given* '()
  "The types that nothing in the current body has given a value to but what is
never there: each with what it is if nothing else says so. That is `()` for
what a closure gives back that never does, `|| panic!()`, and for what is made
of a `panic!()`; and it is Infallible for what is made of a value of that
type, since that is a type like any other.")

(defun fresh (&optional (kind :any) sized called)
  "A new inference variable. KIND is :any, :int ({integer}) or :float ({float})."
  (let ((v (%make-tv (incf *tv-counter*) kind sized called)))
    (push v *tvs*)
    v))

(defun prune (ty)
  "TY, or what is known by now of the inference variable that it is. The
length of an array may have been one, as it is of what `map` makes of
another, and is a number here where that is known."
  (loop while (and (tv-p ty) (tv-ref ty)) do (setf ty (tv-ref ty)))
  (if (and (consp ty) (eq (first ty) :array) (tv-p (third ty)) (tv-ref (third ty)))
      (list :array (second ty) (prune (third ty)))
      ty))

(defvar *as-written* nil
  "True while the body of something generic is checked as it is written,
where it is declared (docs/adr/0023): a type parameter stands for itself
there, and all that is known of it is its bounds. Nothing is made from a
template then, and nothing is compiled from what is checked: an instance is
checked again with its types, and takes what was decided here (DECISION-OF).")

(defvar *provided-by* nil
  "The trait whose method is being checked as written, where it is one that
the trait provides and `Self` stands for itself: NIL elsewhere.")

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
    ((:ref :ptr) (list (car ty) (second ty) (funcall fn (third ty))))
    ((:vec :option :box :slice :iter) (list (car ty) (funcall fn (second ty))))
    (:result (list :result (funcall fn (second ty)) (funcall fn (third ty))))
    (:tuple (cons :tuple (mapcar fn (cdr ty))))
    ;; (its length is a number: but for the `[T; N]` of an impl of the
    ;; library's, where it is a parameter, or what that stands for this time)
    (:array (list :array (funcall fn (second ty))
                  (if (integerp (third ty)) (third ty) (funcall fn (third ty)))))
    (:adt (if (cddr ty) (list* :adt (second ty) (mapcar fn (cddr ty))) ty))
    (:std (list* :std (second ty) (mapcar fn (cddr ty))))
    (:param ty)
    (:dyn (if (cdddr ty)
              (list* :dyn (second ty) (third ty) (mapcar fn (cdddr ty)))
              ty))
    ;; (no type of a value: what a function of the library's takes that is
    ;; given the ends of a range. See STANDING-TYPE)
    (:range-bounds ty)
    (:key-range (list :key-range (funcall fn (second ty))))
    (:proj (list* :proj (funcall fn (second ty)) (third ty) (fourth ty)
                  (cond ((sixth ty) (list (mapcar fn (fifth ty)) (mapcar fn (sixth ty))))
                        ((fifth ty) (list (mapcar fn (fifth ty)))))))
    ;; (what follows the result says how it may be called: see FN-TRAIT-MARK)
    (:fn (list* :fn (mapcar fn (second ty)) (funcall fn (third ty)) (cdddr ty)))))

(defun fn-trait-mark (trait &optional unsafe)
  "What follows the result in the type of something that is said to be an
`Fn(..)`, an `FnMut(..)` or an `FnOnce(..)`: a list of :SHARED, :MUT or :ONCE;
and of an `unsafe fn(..)`, with UNSAFE, a list of :UNSAFE. Nothing follows it
in the type of a closure as it is written, or of a `fn(..)`; and two types
that differ in this alone are the same type."
  (cond (unsafe '(:unsafe))
        ((equal trait "FnOnce") '(:once))
        ((equal trait "FnMut") '(:mut))
        ((equal trait "Fn") '(:shared))))

(defun unsafe-fn-type-p (ty)
  "Is TY an `unsafe fn(..)`?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :fn) (eq (fourth ty) :unsafe))))

(defun fn-pointer-type-p (ty)
  "Is TY a function, and no closure that a trait is known of: `fn(u8) -> u8`?"
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :fn) (member (fourth ty) '(nil :unsafe)) t)))

(defun fn-once-type-p (ty)
  "Is TY an `FnOnce`, boxed or not: a closure that calling uses up?"
  (let ((ty (prune ty)))
    (when (eq (type-head ty) :box) (setf ty (prune (second ty))))
    (and (eq (type-head ty) :fn) (eq (fourth ty) :once))))

(defun closure-parameter-name (ty)
  "The name of the type parameter that TY stands for, where it is the `F: Fn(..)`
of an impl. That may be a Box of a closure, or a reference to one, where the
type that the impl is for has such a thing in F's place: so it is a parameter
of the impl like any other, which is written as what it can be called as, with
its name after the mark. (The `F: Fn(..)` of a function has none: what is given
to a function there is called, and that is all.)"
  (and (eq (type-head ty) :fn) (fifth ty)))

(defun called-in (ty wanted)
  "What is called where a TY is, a closure or a Box of one, a reference to one
or an AssertUnwindSafe of one, if it may be called as WANTED is. NIL if it may
not, or is none of these."
  (let ((ty (prune ty)))
    (case (type-head ty)
      (:fn (and (not (unsafe-fn-type-p ty)) (called-as-p ty wanted) ty))
      (:box (called-in (second ty) wanted))
      (:adt (and (eq (fourth wanted) :once) (vouched-for ty) (called-in (vouched-for ty) wanted)))
      (:ref (if (second ty)
                (and (not (eq (fourth wanted) :shared)) (called-in (third ty) wanted))
                (called-in (third ty) (list :fn (second wanted) (third wanted) :shared)))))))

(defun boxed-fn (ty)
  "The `dyn Fn(..)` that TY is a Box of, or a Box of a Box. NIL of any other type."
  (let ((in (prune ty)))
    (and (eq (type-head in) :box)
         (progn (loop while (eq (type-head in) :box) do (setf in (prune (second in))))
                (and (eq (type-head in) :fn) in)))))

(defun called-as-p (ty wanted)
  "May TY, a closure's type, be called as often, and by as many, as WANTED asks?
An `Fn` is an `FnMut` too, and both are an `FnOnce`. What says nothing of it may."
  (let ((kinds '(:shared :mut :once)))
    (<= (or (position (fourth ty) kinds) 0)
        (or (position (fourth wanted) kinds) 2))))

(defun type-parts (ty)
  "The types that TY, which is not atomic, is made of."
  (ecase (car ty)
    ((:ref :ptr) (list (third ty)))
    ((:vec :option :box :slice :iter) (list (second ty)))
    (:proj (cons (second ty) (append (fifth ty) (sixth ty))))
    (:array (if (integerp (third ty)) (list (second ty)) (list (second ty) (third ty))))
    (:result (list (second ty) (third ty)))
    (:tuple (cdr ty))
    ((:adt :std) (cddr ty))
    ((:param :range-bounds) nil)
    (:dyn (cdddr ty))
    (:key-range (cdr ty))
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

(defun const-value-p (x)
  "Is X, which stands among the types that something is given, a value: what
a const parameter stands for? It is a Lisp integer, a Lisp character, or
:TRUE or :FALSE, and none of those is a type (docs/adr/0028)."
  (or (integerp x) (characterp x) (eq x :true) (eq x :false)))

(defun concrete-type-p (ty)
  "Is TY known in full: no inference variable left in it, and no type parameter?"
  (let ((ty (prune ty)))
    (cond ((tv-p ty) nil)
          ((atom ty) t)
          ((or (member (car ty) '(:param :proj)) (closure-parameter-name ty)) nil)
          (t (every #'concrete-type-p (type-parts ty))))))

;;; Traits. (Before TYPE-STRING, which prints their names.)

(defstruct trait
  name                                  ; "Shape"
  sym                                   ; SHAPE: names the trait in (:dyn (shape)), and
                                        ; prefixes its generic functions, SHAPE.AREA
  params                                ; type parameters: ((name default-syntax) ...)
  supers                                ; supertraits, as type syntax
  (methods (make-hash-table :test 'equal))   ; name -> TMETHOD
  assoc-types                           ; names of associated types, in the order they are declared
  assoc-given                           ; of `type Of<T>`, what it is given: ((name generic ...) ...)
  (consts (make-hash-table :test 'equal))    ; name -> the `const` item
  impls                                 ; list of TIMPL
  (open :unknown)                       ; what an object of it has to say: see OPEN-TYPES
  own                                   ; what `impl dyn Trait { .. }` gives an object of it: an
                                        ; ADT, for its methods and its consts (INHERENT-HOLDER)
  std                                   ; true for a trait of the standard library
  known-as                              ; what the compiler calls one of those: see STD-TRAIT
  item)

(defstruct tmethod
  name
  item                                  ; the fn item: signature and, perhaps, a default body
  self-kind
  sym                                   ; the generic function, for a method of a trait of yours
  late                                  ; that, or what Lisp calls it by if it is none: see LATE-NAME
  default                               ; (item . fsig): the default body, checked for any Self
  default-asks-self)                    ; does that do something else for each Self? See CHECK-TRAIT

;;; What the objects of a trait that is given types call: see objects.lisp.

(defstruct object-functions
  trait
  args                                  ; TRAIT<ARGS>, whose objects these are for
  crate                                 ; that they are named in
  names                                 ; method -> the generic function: an alist, in order
  defaults                              ; what the trait provides, checked for any `Self`: a list of
                                        ; (generic-function fn-item fsig asks-self)
  (types (make-hash-table :test 'equal))) ; the types that have methods on them -> OBJECT-METHODS

(defstruct object-methods
  functions
  type                                  ; whose methods on FUNCTIONS these are
  work)                                 ; what there is to compile: a list of (name fn-item fsig)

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
  derived                               ; true of one that a `#[derive]` wrote: see DERIVE-IMPLS
  function                              ; of one of the library's: see IMPL-FUNCTION-NAMED
  written                               ; or true: its functions are there, in Rust
  ;; `impl<T> Trait for Wrapper<T>`: a template. See generics.lisp.
  params                                ; names of its type parameters
  unsized                               ; those of them that are `?Sized`: T of one that is derived
  bounds                                ; what they have to implement: list of BOUND
  env                                   ; *type-env* where it was written
  crate
  source                                ; where it was written: see SOURCE-CONTEXT
  instances                             ; type arguments -> the TIMPL made for them
  template                              ; of an impl made from a template: the template,
  bindings                              ; and an alist: parameter name -> type
  work                                  ; and what there is to compile for it
  use)                                  ; while those types are being inferred: the USE

(defstruct held-back
  "A method that the trait provides, of an impl that it may not be called of."
  impl                                  ; the TIMPL, made from a template
  work                                  ; what there is to compile for it: an entry of TIMPL-WORK
  wanted)                               ; true once something calls it

(defparameter *opaque-types*
  '((:path . "Path") (:path-buf . "PathBuf") (:os-str . "OsStr") (:os-string . "OsString")
    (:c-str . "CStr") (:c-string . "CString") (:nul-error . "NulError")
    (:into-string-error . "IntoStringError")
    (:from-bytes-with-nul-error . "FromBytesWithNulError")
    (:from-bytes-until-nul-error . "FromBytesUntilNulError")
    (:path-display . "path::Display") (:strip-prefix-error . "StripPrefixError")
    (:io-error . "io::Error") (:file . "File") (:owned-fd . "OwnedFd") (:borrowed-fd . "BorrowedFd")
    (:join-paths-error . "JoinPathsError") (:open-options . "OpenOptions")
    (:metadata . "Metadata") (:file-type . "FileType") (:dir-entry . "DirEntry")
    (:pipe-reader . "PipeReader") (:pipe-writer . "PipeWriter")
    (:stdin . "Stdin") (:stdout . "Stdout") (:stderr . "Stderr")
    (:stdin-lock . "StdinLock") (:stdout-lock . "StdoutLock") (:stderr-lock . "StderrLock")
    (:utf8-error . "Utf8Error") (:from-utf8-error . "FromUtf8Error")
    (:try-from-int-error . "TryFromIntError") (:try-from-slice-error . "TryFromSliceError")
    (:try-reserve-error . "TryReserveError")
    (:from-utf16-error . "FromUtf16Error")
    (:parse-bool-error . "ParseBoolError") (:parse-char-error . "ParseCharError")
    (:decode-utf16-error . "DecodeUtf16Error") (:access-error . "AccessError")
    (:char-try-from-error . "CharTryFromError") (:try-from-char-error . "TryFromCharError")
    (:borrow-error . "BorrowError") (:borrow-mut-error . "BorrowMutError")
    (:duration . "Duration") (:float-secs-error . "TryFromFloatSecsError") (:instant . "Instant") (:default-hasher . "DefaultHasher")
    (:random-state . "RandomState")
    (:system-time . "SystemTime") (:system-time-error . "SystemTimeError")
    (:location . "Location") (:thread . "Thread") (:thread-id . "ThreadId") (:thread-builder . "thread::Builder")
    (:thread-scope . "thread::Scope") (:panic-hook-info . "PanicHookInfo") (:type-id . "TypeId")
    (:condvar . "Condvar") (:wait-timeout-result . "WaitTimeoutResult") (:recv-error . "RecvError")
    (:barrier . "Barrier") (:barrier-wait-result . "BarrierWaitResult")
    (:atomic-bool . "AtomicBool")
    (:atomic-i8 . "AtomicI8") (:atomic-i16 . "AtomicI16") (:atomic-i32 . "AtomicI32")
    (:atomic-i64 . "AtomicI64") (:atomic-isize . "AtomicIsize")
    (:atomic-u8 . "AtomicU8") (:atomic-u16 . "AtomicU16") (:atomic-u32 . "AtomicU32")
    (:atomic-u64 . "AtomicU64") (:atomic-usize . "AtomicUsize")
    (:once . "Once")
    (:command . "Command") (:stdio . "Stdio") (:exit-status . "ExitStatus")
    (:child-stdin . "ChildStdin") (:child-stdout . "ChildStdout") (:child-stderr . "ChildStderr")
    (:exit-code . "ExitCode") (:empty . "Empty") (:sink . "Sink") (:repeat . "io::Repeat")
    (:io-slice . "IoSlice") (:io-slice-mut . "IoSliceMut")
    (:fmt-arguments . "Arguments")
    (:debug-struct . "DebugStruct") (:debug-tuple . "DebugTuple") (:debug-list . "DebugList")
    (:debug-set . "DebugSet") (:debug-map . "DebugMap")
    (:ipv4-addr . "Ipv4Addr") (:ipv6-addr . "Ipv6Addr") (:socket-addr-v4 . "SocketAddrV4")
    (:socket-addr-v6 . "SocketAddrV6") (:addr-parse-error . "AddrParseError")
    (:tcp-stream . "TcpStream") (:tcp-listener . "TcpListener")
    (:waker . "Waker") (:context . "Context"))
  "The types of the standard library that are a thing of their own at run
time, with nothing for a program to see inside: keyword . Rust name. A name
with `::` in it is one that only means the type after its module. See
builtins-io.lisp for what can be done with each.")

(defparameter *copy-opaque-types*
  '(:file-type :borrowed-fd :utf8-error :try-from-int-error :try-from-slice-error
    :char-try-from-error :try-from-char-error :access-error
    :from-bytes-with-nul-error :from-bytes-until-nul-error
    :duration :instant :system-time :thread-id :type-id :location
    :wait-timeout-result :recv-error :exit-status :exit-code :empty :sink :io-slice :fmt-arguments
    :ipv4-addr :ipv6-addr :socket-addr-v4 :socket-addr-v6)
  "Those of *OPAQUE-TYPES* that are Copy. The suite holds the list to rustc
\(tests/impls.lisp): a type of the library is Copy here if it is for rustc, and
a value of one that is not is gone once it has been handed over.")

(defparameter *dropped-opaque-types*
  '(:file :owned-fd :pipe-reader :pipe-writer :command :child-stdin :child-stdout :child-stderr :tcp-stream :tcp-listener
    :waker :stdin-lock :stdout-lock :stderr-lock)
  "Those of *OPAQUE-TYPES* that have something done to them when their owner
is done with them: a File is shut, a socket and the end of a pipe to another
program, a Command shuts what it was given to hand on, and a StdoutLock lets
the other threads write. See drops.lisp.")

(defparameter *std-generics*
  '((buf-reader "BufReader" 1) (buf-writer "BufWriter" 1) (cursor "Cursor" 1) (take "Take" 1 "io")
    (hash-map "HashMap" 3) (hash-set "HashSet" 2)
    (build-hasher-default "BuildHasherDefault" 1) (occupied-entry "OccupiedEntry" 2)
    (vacant-entry "VacantEntry" 2) (ordered-occupied-entry "OccupiedEntry" 2 "btree_map")
    (ordered-vacant-entry "VacantEntry" 2 "btree_map")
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
    (lazy-lock "LazyLock" 1) (lazy-cell "LazyCell" 1) (local-key "LocalKey" 1)
    (discriminant "Discriminant" 1) (peek-mut "PeekMut" 1)
    (manually-drop "ManuallyDrop" 1) (maybe-uninit "MaybeUninit" 1) (unsafe-cell "UnsafeCell" 1)
    (atomic-ptr "AtomicPtr" 1)
    (non-zero "NonZero" 1) (pin "Pin" 1) (async-block "AsyncBlock" 1))
  "The types of the standard library that are a thing of their own at run
time and take type arguments: symbol, Rust name, how many; and the module
whose type it is, where another module has one of the same name. `BufReader<File>`
is (:std buf-reader :file). See builtins-io.lisp, builtins-hash.lisp,
builtins-collections.lisp, builtins-rc.lisp and builtins-threads.lisp for
what can be done with each.")

(defun type-argument-defaults (kind)
  "What the type arguments of KIND, a type of *STD-GENERICS*, are where they
are left out, as the library declares it: a list as long as its parameters
with NIL for each that has no default, or shorter. `HashMap<K, V, S =
RandomState>` has one for its S. See CHECK-LISP-OWN-TYPE."
  (get kind 'argument-defaults))

(defun arguments-shown (ty)
  "The type arguments of TY, a (:std KIND T...), without those at its end that
are what they would be if they were left out: rustc leaves them out as well."
  (let ((args (cddr ty)) (defaults (type-argument-defaults (second ty))))
    (if defaults
        (loop with shown = (reverse args)
              for default in (reverse defaults)
              while (and default (equal (prune (first shown)) default))
              do (pop shown)
              finally (return (nreverse shown)))
        args)))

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

(defparameter *written-with-path*
  '((:io-error . "std::io::Error") (:fmt-error . "std::fmt::Error") (:once . "std::sync::Once")
    (:location . "Location<'_>") (:thread-builder . "Builder") (:path-display . "std::path::Display<'_>")
    (:io-slice . "IoSlice<'_>") (:io-slice-mut . "IoSliceMut<'_>")
    (:stdin-lock . "StdinLock<'_>") (:stdout-lock . "StdoutLock<'_>")
    (:stderr-lock . "StderrLock<'_>") (:borrowed-fd . "BorrowedFd<'_>")
    ("PrefixComponent" . "PrefixComponent<'_>")
    (:thread-scope . "Scope<'_, '_>")
    (:panic-hook-info . "PanicHookInfo<'_>") (:formatter . "Formatter<'_>")
    (:context . "Context<'_>") (:fmt-arguments . "Arguments<'_>") (:debug-struct . "DebugStruct<'_, '_>")
    (:debug-tuple . "DebugTuple<'_, '_>") (:debug-list . "DebugList<'_, '_>")
    (:debug-set . "DebugSet<'_, '_>") (:debug-map . "DebugMap<'_, '_>")
    ("Alignment" . "std::fmt::Alignment")
    (ordering . "std::cmp::Ordering") (atomic-ordering . "std::sync::atomic::Ordering")
    (socket-addr . "std::net::SocketAddr")
    (try-recv-error . "std::sync::mpmc::TryRecvError")
    (recv-timeout-error . "std::sync::mpmc::RecvTimeoutError")
    ("Range" . "std::ops::Range") ("RangeInclusive" . "std::ops::RangeInclusive")
    ("RangeFrom" . "std::ops::RangeFrom") ("RangeToInclusive" . "std::ops::RangeToInclusive")
    (try-lock-error . "std::sync::TryLockError") (cursor . "std::io::Cursor")
    (take . "std::io::Take") (:repeat . "std::io::Repeat") ("Chain" . "std::io::Chain")
    ("Ready" . "std::future::Ready")
    ("entry" . "std::collections::btree_map::Entry")
    ("hash_map::entry" . "std::collections::hash_map::Entry")
    (peek-mut . "std::collections::binary_heap::PeekMut") (:empty . "std::io::Empty")
    (occupied-entry . "std::collections::hash_map::OccupiedEntry")
    (vacant-entry . "std::collections::hash_map::VacantEntry")
    (ordered-occupied-entry . "std::collections::btree_map::OccupiedEntry")
    (ordered-vacant-entry . "std::collections::btree_map::VacantEntry"))
  "More of the same, for what rustc says of a bound that is not met: there
it writes these with the whole path, or without their module, and the prompt
goes on writing them as a program does. Keyed as *WRITTEN-WITH-MODULE* is,
by the Lisp name of a struct or an enum of the library's, and by the name in
Rust of one that src/library/std.rs declares. (Which names rustc writes a
path for is a matter of which the whole library has twice: tests/impls.lisp
holds this list to what rustc writes.)")

(defparameter *traits-written-with-path*
  '(("Display" . "std::fmt::Display") ("Error" . "std::error::Error")
    ("Pointer" . "std::fmt::Pointer") ("Read" . "std::io::Read") ("Write" . "std::io::Write") ("fmt::Write" . "std::fmt::Write"))
  "The traits of the library that rustc writes with their path in what it
says, for the same reason.")

(defvar *as-rustc-names* nil
  "True while a type is written out for one of rustc's messages that names
the library's types as *WRITTEN-WITH-PATH* has them: see TYPE-SAID.")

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
          ((and *as-rustc-names* (assoc ty *written-with-path*))
           (cdr (assoc ty *written-with-path*)))
          ((assoc ty *written-with-module*) (cdr (assoc ty *written-with-module*)))
          ((assoc ty *atomic-types*)    ; (AtomicUsize is a name for this)
           (format nil "Atomic<~A>" (type-string (cdr (assoc ty *atomic-types*)))))
          ((and (consp ty) (eq (second ty) 'atomic-ptr)) ; (and so is AtomicPtr)
           (format nil "Atomic<~A>" (type-string (list :ptr t (third ty)))))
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
          ;; (what a const parameter stands for: `Ring<u8, 16>`, `Mark<'x'>`)
          ((integerp ty) (format nil "~D" ty))
          ((characterp ty) (format nil "'~A'" (char-escape-debug ty)))
          ((async-output ty) (format nil "impl Future<Output = ~A>" (type-string (async-output ty))))
          (t (ecase (car ty)
               (:ref (format nil "&~:[~;mut ~]~A" (second ty) (type-string (third ty))))
               (:ptr (format nil "*~:[const~;mut~] ~A" (second ty) (type-string (third ty))))
               (:box (format nil "Box<~A>" (type-string (second ty))))
               (:vec (format nil "Vec<~A>" (type-string (second ty))))
               (:slice (format nil "[~A]" (type-string (second ty))))
               (:array (format nil "[~A; ~A]" (type-string (second ty))
                               (if (integerp (third ty)) (third ty) (type-string (third ty)))))
               (:option (format nil "Option<~A>" (type-string (second ty))))
               (:result (format nil "Result<~A, ~A>" (type-string (second ty)) (type-string (third ty))))
               (:tuple (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'type-string (cdr ty))
                               (= (length ty) 2)))
               (:adt (let ((adt (find-adt (second ty))))
                       ;; (and that of a Cow: Cow<'_, str>)
                       (format nil "~A~@[<~{~A~^, ~}>~]"
                               (cond ((and *as-rustc-names*
                                           (or (cdr (assoc (second ty) *written-with-path*))
                                               (and adt
                                                    (library-package-p
                                                     (symbol-package (second ty)))
                                                    (cdr (or (assoc (adt-name adt) *written-with-path*
                                                                    :test #'equal)
                                                             ;; (one of two that have the name)
                                                             (assoc (get (second ty) 'kind-name)
                                                                    *written-with-path*
                                                                    :test #'equal)))))))
                                     (adt (adt-name adt))
                                     (t (string-downcase (second ty))))
                               (append (and (get (second ty) 'runtime-record) '("'_"))
                                       (mapcar #'type-string (cddr ty))))))
               ;; (rustc writes the lifetime that a guard has: Ref<'_, u32>)
               (:std (format nil "~A<~:[~;'_, ~]~{~A~^, ~}>"
                             (or (and *as-rustc-names*
                                      (cdr (assoc (second ty) *written-with-path*)))
                                 (cdr (assoc (second ty) *written-with-module*))
                                 (second (assoc (second ty) *std-generics*)))
                             (or (guard-inner ty) (map-entry-type-p ty)
                                 (and *as-rustc-names* (eq (second ty) 'scoped-join-handle)))
                             (mapcar #'type-string (arguments-shown ty))))
               ;; (rustc writes a type of a type parameter in full, with its
               ;; trait: the program's `T::Item` is `<T as Iterator>::Item`.
               ;; A parameter that is an iterator has one for its items, which
               ;; is named as the program names it: see STANDING-TYPE.)
               (:range-bounds "impl RangeBounds<usize>")
               (:key-range (format nil "impl RangeBounds<~A>" (type-string (second ty))))
               (:param (let* ((name (name-given-back (second ty)))
                              (at (and *as-rustc-names* (search "::" name))))
                         (if at
                             (format nil "<~A as Iterator>::~A" (subseq name 0 at)
                                     (subseq name (+ at 2)))
                             name)))
               (:proj (let ((trait (get (third ty) 'trait)))
                        (format nil "~A::~A~@[<~{~A~^, ~}>~]"
                                (if (and (not *as-rustc-names*)
                                         (eq (type-head (prune (second ty))) :param))
                                    (type-string (second ty))
                                    (format nil "<~A as ~A~@[<~{~A~^, ~}>~]>" (type-string (second ty))
                                            (if trait (trait-name trait) "_")
                                            (mapcar #'type-string (fifth ty))))
                                (fourth ty)
                                (mapcar #'type-string (sixth ty)))))
               (:fn (format nil "~:[~;unsafe ~]fn(~{~A~^, ~})~:[ -> ~A~;~]" (eq (fourth ty) :unsafe)
                            (mapcar #'type-string (second ty))
                            (eq (prune (third ty)) :unit) (type-string (third ty))))
               (:iter (format nil "impl Iterator<Item = ~A>" (type-string (second ty))))
               (:dyn (format nil "~:[dyn~;impl~] ~{~A~^ + ~}" (third ty)
                             (mapcar (lambda (sym given)
                                       (let ((trait (get sym 'trait)))
                                         (if trait
                                             (object-trait-string trait given)
                                             (string-downcase sym))))
                                     (second ty) (object-arguments ty)))))))))

(defun object-trait-string (trait given)
  "TRAIT as it is written in a `dyn TRAIT`, with what it is GIVEN there, which
is as OBJECT-ARGUMENTS has it: `Handler<Event>`, `Source<Item = u8>`."
  (destructuring-bind (args . assoc) given
    (format nil "~A~@[<~{~A~^, ~}>~]" (trait-said-name trait)
            (append (loop for arg in args
                          unless (eq arg :self) collect (type-string arg))
                    (loop for (name . ty) in assoc
                          unless (eq ty :unsaid)
                            collect (format nil "~A = ~A" name (type-string ty)))))))

(defun trait-said-name (trait)
  "The name of TRAIT as a message has it: with its path, where rustc writes
that and the message is one of rustc's that does (see *AS-RUSTC-NAMES*)."
  (or (and *as-rustc-names* (trait-std trait)
           (cdr (assoc (trait-known-as trait) *traits-written-with-path* :test #'string=)))
      (trait-name trait)))

(defun type-said (ty)
  "TY as rustc writes it where it says that a bound is not met: the
library's types by the names that it has for them there, and a number that
nothing gave a type as the `{integer}` or the `{float}` that it was."
  (let ((*as-rustc-names* t) (*unsettled-literals* t))
    (type-string ty)))

;;; ------------------------------------------------------------------
;;; Unification

;; (what the runtime writes a type with, in a message of its own: see WRITTEN-TYPE)
(setf *type-writer* 'type-string)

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

(defun bind-called (v ty)
  "V, which has to be something that can be called, is TY, if TY can be. One
that is a closure is written as what V is called as, so that every closure is
one type there."
  (let* ((called (tv-called v))
         (found (called-in ty called)))
    (and found
         (unify found called)
         (not (occurs-in v ty))
         (bind-ref v (if (eq (type-head (prune ty)) :fn) called ty)))))

(defun bind-tv (v ty)
  (cond ((tv-p ty)
         (cond ((tv-called v)
                (and (eq (tv-kind ty) :any)
                     (or (null (tv-called ty)) (unify (tv-called v) (tv-called ty)))
                     (bind-ref ty v)))
               ((and (eq (tv-kind v) :any)
                     ;; (what is left is the one of which more is known)
                     (not (and (tv-sized v) (eq (tv-kind ty) :any) (not (tv-sized ty)))))
                (bind-ref v ty))
               ((eq (tv-kind ty) :any) (bind-ref ty v))
               ((eq (tv-kind v) (tv-kind ty)) (bind-ref v ty))
               (t nil)))
        ((tv-called v) (bind-called v ty))
        ((and (ecase (tv-kind v)
                (:any (not (and (tv-sized v) (unsized-type-p ty))))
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
             ((:ref :ptr) (and (eq (second a) (second b)) (unify (third a) (third b))))
             ((:vec :option :box :slice :iter) (unify (second a) (second b)))
             (:result (and (unify (second a) (second b)) (unify (third a) (third b))))
             (:tuple (and (= (length a) (length b)) (every #'unify (cdr a) (cdr b))))
             (:array (and (unify (second a) (second b))
                          (or (eql (third a) (third b))
                              ;; (a length that an impl of the library's leaves open)
                              (and (not (and (integerp (third a)) (integerp (third b))))
                                   (unify (third a) (third b))))))
             ((:adt :std) (and (eq (second a) (second b))
                               (= (length a) (length b))
                               (every #'unify (cddr a) (cddr b))))
             ;; (whether it was written `dyn` or `impl` tells no two apart)
             (:dyn (and (equal (second a) (second b))
                        (= (length a) (length b))
                        (every #'unify (cdddr a) (cdddr b))))
             (:param (equal a b))
             ;; `<I as SliceIndex<[T]>>::Output` is itself, however much of it was
             ;; found out on the way
             (:proj (destructuring-bind ((subject trait name &optional args own)
                                         (other same-trait same-name &optional other-args other-own))
                        (list (cdr a) (cdr b))
                      (and (eq trait same-trait)
                           (string= name same-name)
                           (or (null args) (null other-args)
                               (= (length args) (length other-args)))
                           (= (length own) (length other-own))
                           (unify subject other)
                           (every #'unify args other-args)
                           (every #'unify own other-own))))
             (:fn (and (= (length (second a)) (length (second b)))
                       (every #'unify (second a) (second b))
                       (unify (third a) (third b))))))
          (t nil))))

(defun open-type-p (ty)
  "Is TY a type of which nothing is known?"
  (let ((ty (prune ty)))
    (and (tv-p ty) (eq (tv-kind ty) :any))))

(defun counted-pointer-p (ty)
  "Is TY, which is pruned, an Rc, an Arc or a Weak of one?"
  (and (eq (type-head ty) :std) (member (second ty) '(rc arc weak sync-weak)) t))

(defun could-unify (a b)
  "Would A and B unify? Nothing is bound."
  (with-trial-unification (unify a b)))

(defun rc-inner (ty)
  "What the type TY points at, when it is an `Rc<T>` or an `Arc<T>`. TY is pruned."
  (and (eq (type-head ty) :std) (member (second ty) '(rc arc)) (third ty)))

(defparameter *guard-kinds* '(cell-ref cell-mut mutex-guard rw-read-guard rw-write-guard peek-mut)
  "The types of the standard library that are guards: a `Ref<T>` and a
`RefMut<T>`, which a RefCell lends what it holds by, and what a Mutex and an
RwLock lend theirs by; and what a BinaryHeap lends its greatest by. Each is
\(:std kind T).")

(defparameter *dropped-kinds*
  (append '(rc weak arc sync-weak sender sync-sender receiver) *guard-kinds*)
  "The generic types of the standard library whose values have something done
to them when their owner is done with them, whatever they hold: see
drops.lisp. (*DROPPED-OPAQUE-TYPES* has those that are not generic.)")

(defparameter *cells*
  '(cell ref-cell unsafe-cell once-cell once-lock mutex rw-lock sender sync-sender atomic-ptr)
  "The generic types of the standard library that what they hold is changed
in by whoever has a `&` to one: so that what a `Cell<T>` holds is a T for
as long as the cell is there, and nothing that lives less long.")

(defun dropped-type-in-p (ty)
  "Is there a type in TY whose values are dropped, or one that may turn out
to hold such a value, as a LazyLock may in its closure?"
  (let ((ty (prune ty)))
    (cond ((atom ty) (and (member ty *dropped-opaque-types*) t))
          ((and (eq (car ty) :std)
                (or (member (second ty) *dropped-kinds*)
                    (member (second ty) '(lazy-lock lazy-cell))))
           t)
          (t (cl:some #'dropped-type-in-p (type-parts ty))))))

(defparameter *mut-guard-kinds* '(cell-mut mutex-guard rw-write-guard peek-mut)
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

(defun kept-inner (ty)
  "What the type TY keeps from being dropped, when it is a `ManuallyDrop<T>`,
which is nothing but a T here. TY is pruned."
  (and (eq (type-head ty) :std) (eq (second ty) 'manually-drop) (third ty)))

(defun pin-inner (ty)
  "The pointer that the type TY promises to leave where it is, when it is a
`Pin<P>`, which is nothing but that pointer here: the P. So is an IoSlice the
`&[u8]` that it was made of, and an IoSliceMut the `&mut [u8]`. TY is pruned."
  (case ty
    (:io-slice '(:ref nil (:slice :u8)))
    (:io-slice-mut '(:ref t (:slice :u8)))
    (t (and (eq (type-head ty) :std) (eq (second ty) 'pin) (third ty)))))

(defun async-output (ty)
  "What the future TY gives, when it is an `async` block."
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :std) (eq (second ty) 'async-block) (third ty))))

(defun unpinned (ty)
  "TY, or the pointer that it is where it is a Pin: pruned."
  (loop (setf ty (prune ty))
        (if (pin-inner ty) (setf ty (pin-inner ty)) (return ty))))

(defun number-inner (ty)
  "What integer the type TY is, when it is a `NonZero<T>`, which is nothing but
that number here. TY is pruned."
  (and (eq (type-head ty) :std) (eq (second ty) 'non-zero) (third ty)))

(defun place-inner (ty)
  "What the type TY is a place for, when it is a `MaybeUninit<T>`. It is a T
here, or :UNINIT where there is none yet. TY is pruned."
  (and (eq (type-head ty) :std) (eq (second ty) 'maybe-uninit) (third ty)))

(defun map-entry-type-p (ty)
  "Is the type TY what a variant of a map's `Entry` holds? TY is pruned."
  (and (eq (type-head ty) :std)
       (member (second ty) '(occupied-entry vacant-entry ordered-occupied-entry ordered-vacant-entry))
       t))

(defun cow-inner (ty)
  "What the type TY lends, or owns, when it is a `Cow<B>`: the B. TY is
pruned. (The mark is put on the name of the enum when it is declared, with
`#[records]`: see ADT-DESCRIPTION.)"
  (and (eq (type-head ty) :adt) (equal (get (second ty) 'runtime-record) "cow") (third ty)))

(defun cow-owns (ty)
  "What the type TY, a `Cow<B>`, has when it owns it: `<B as ToOwned>::Owned`."
  (field-type (first (variant-fields (find "Owned" (adt-variants (adt-of ty))
                                           :key #'variant-name :test #'string=)))))

(defun pointee (ty)
  "What a value of the type TY stands for wherever more is asked of it than
it can do itself, TY being an Rc, one of a RefCell's guards, a LazyLock, a
Cow, a ManuallyDrop, or a Pin, of any pointer. TY is pruned."
  (or (rc-inner ty) (guard-inner ty) (lazy-inner ty) (cow-inner ty) (kept-inner ty)
      (and (pin-inner ty)
           (let ((pointer (unpinned ty)))
             (case (type-head pointer)
               (:ref (third pointer))
               (:box (second pointer))
               (t (pointee pointer)))))))

(defun lent-to-change-p (ty)
  "May whoever may change a value of the type TY, which is a POINTEE's, change
what it points at: a RefMut, a ManuallyDrop, a `Pin<&mut T>`, a `Pin<Box<T>>`?"
  (let* ((ty (prune ty)) (pointer (unpinned ty)))
    (or (mut-guard-p pointer) (and (kept-inner pointer) t)
        (and (pin-inner ty)
             (case (type-head pointer)
               (:ref (second pointer))
               (:box t))))))

(defun behind-references (ty)
  "TY without the references that it begins with: what a pattern takes apart."
  (let ((ty (prune ty)))
    (loop while (eq (type-head ty) :ref) do (setf ty (prune (third ty))))
    ty))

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
                        (t (or (rc-inner ty) (guard-inner ty) (cow-inner ty) (pin-inner ty)
                               (return)))))))
    ty))

;;; ------------------------------------------------------------------
;;; A struct that is a number
;;;
;;; `#[repr(transparent)] struct Seat(u32)` is the number in it when the program
;;; runs, as docs/adr/0044 has it. What makes one and what gets at its fields are
;;; functions all the same (NUMBER-STRUCT-FORMS), so that who makes one or looks
;;; into it need not ask. Who keeps the place of one has to, and who would go by
;;; the class of a value.

(defun number-field (adt &optional (depth 0))
  "The field that ADT is when the program runs, where it is a struct that is
the number in it: the only one that is no PhantomData. Else NIL. DEPTH: in how
many others it is, for one that has itself in it has no end."
  (and adt
       (eq (adt-kind adt) :struct)
       (transparent-p adt)
       (< depth 32)
       (let ((fields (remove-if (lambda (field)
                                  (let ((ty (prune (field-type field))))
                                    (and (eq (type-head ty) :adt) (phantom-data-p (find-adt (second ty))))))
                                (adt-fields adt))))
         (and fields
              (null (rest fields))
              (number-kept (field-type (first fields)) (1+ depth))
              (first fields)))))

(defun transparent-p (adt) (member "transparent" (adt-repr adt) :test #'string=))

(defun number-kept (ty &optional (depth 0))
  "The type of the number that a value of the type TY is when the program runs: TY
itself, if it is a number's, a `bool`, a `char` or a `NonZero`; what is in it, if it
is a struct that is that; or NIL."
  (let ((ty (prune ty)))
    (cond ((or (int-type-p ty) (float-type-p ty) (member ty '(:bool :char))) ty)
          ((number-inner ty) ty)
          ((eq (type-head ty) :adt)
           (let* ((def (find-adt (second ty)))
                  (field (and def (transparent-p def)
                              ;; (none is made for the types it is given: see ADT-DEFINITION)
                              (number-field (if (cddr ty) (make-view def (cddr ty)) def) depth))))
             (and field (number-kept (field-type field) (1+ depth))))))))

(defun number-struct-p (ty)
  "Is TY a struct that is the number in it when the program runs?"
  (and (eq (type-head (prune ty)) :adt) (number-kept ty) t))

(defun number-field-p (field)
  "Is FIELD the number that its struct is?"
  (and (field-owner field) (eq field (number-field (field-owner field)))))

(defun field-place-form (field object)
  "The place of FIELD in what the form OBJECT is the place of. That of the
number that a struct is, is the struct's own."
  (if (number-field-p field)
      object
      `(,(field-accessor field) ,object)))

;;; ------------------------------------------------------------------
;;; How types are represented at run time

(defun adt-of (ty)
  "The struct or enum that TY is. For `Pair<i32>` that is the struct made for
those type arguments; while they are still being inferred, a view of the
generic definition with them filled in as far as they are known."
  (let ((ty (prune ty)))
    (and (eq (type-head ty) :adt)
         (let ((adt (find-adt (second ty))))
           (cond ((and adt (cddr ty)) (adt-at adt (cddr ty)))
                 (t (when (get (second ty) 'library-type) (want-library-type adt))
                    adt))))))

(defun shared-handle-p (ty)
  "Is TY a `&File`, a `&TcpStream`, or a `&` to Stdin, Stdout, Stderr or an
end of a pipe? Rust reads from one and writes to one as it does the thing
itself (`impl Write for &File`), and here it is the thing itself: the stream."
  (let ((ty (prune ty)))
    (and (ref-type-p ty)
         (not (second ty))
         (member (prune (third ty)) '(:file :stdin :stdout :stderr :tcp-stream :pipe-reader :pipe-writer))
         t)))

(defun container-type-p (ty)
  "Is a value of TY a heap object with identity, mutable in place?
For these, `&mut T` is simply the object. For everything else it is a locative."
  (let ((ty (prune ty)))
    (cond ((member ty '(:string :str :formatter)) t)
          ((eq ty :io-slice-mut) nil)    ; (it is a pointer, as a Pin is)
          ((opaque-type-p ty) (not (member ty *copy-opaque-types*)))
          ((atom ty) nil)
          (t (case (car ty)
               ;; a trait object is the object itself, or a DYN-BOX around a value
               ((:vec :tuple :array :slice :iter :dyn) t)
               ;; (an Rc is the pointer, and it is the pointer that `*r = ..` replaces)
               ;; (nor can what is in no place yet be changed in it)
               (:std (cond ((or (kept-inner ty) (pin-inner ty)) (container-type-p (third ty)))
                           (t (not (member (second ty) '(rc weak arc sync-weak maybe-uninit non-zero))))))
               ;; (and so is a `Box<dyn Trait>`: what is put in its place may be
               ;; of another type than what was there, and so another object)
               (:box (and (not (eq (type-head (prune (second ty))) :dyn))
                          (container-type-p (second ty))))
               (:adt (let ((adt (adt-of ty)))
                       (and adt (eq (adt-kind adt) :struct) (not (number-struct-p ty)))))
               ;; a `&mut &File` is the File still
               (:ref (shared-handle-p ty))
               (t nil))))))

(defun ptr-type-p (ty)
  "Is TY a raw pointer, `*const T` or `*mut T`?"
  (eq (type-head (prune ty)) :ptr))

(defun locative-ref-p (ty)
  "Is TY a `&mut T` that must be represented as a locative?"
  (let ((ty (prune ty)))
    (and (ref-type-p ty) (second ty) (not (container-type-p (third ty))))))

(defun copy-type-p (ty)
  "Rust's `Copy`."
  (let ((ty (prune ty)))
    (cond ((tv-p ty) (and (member (tv-kind ty) '(:int :float)) t))
          ((opaque-type-p ty) (and (member ty *copy-opaque-types*) t))
          ((keywordp ty)
           (not (member ty '(:string :str :formatter :parse-int-error :parse-float-error))))
          (t (case (car ty)
               (:ref (not (second ty)))
               (:ptr t)
               ;; what a channel hands back when it did not take it; and which
               ;; variant something is, whatever that is
               (:std (or (member (second ty) '(discriminant non-zero))
                         (and (member (second ty) '(send-error try-send-error manually-drop
                                                    maybe-uninit pin))
                              (copy-type-p (third ty)))))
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
                   (if (eq (adt-kind adt) :struct)
                       (not (number-struct-p ty))
                       (cl:some #'variant-sym (adt-variants adt)))))
           ;; (an `impl Copy`: whether it is one, COPY-VALUE finds out)
           (:dyn t)
           (:std (and (member (second ty) '(manually-drop maybe-uninit pin)) (needs-copy-p (third ty))))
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
          ((member ty '(:waker :context)) 'waker) ; (a Context has that in it alone)
          ((atom ty) t)
          (t (case (car ty)
               ;; (an array that is referred to may be a part of a longer row:
               ;; see ARRAY-PART)
               (:ref (cond ((locative-ref-p ty) 'loc)
                           ((eq (type-head (prune (third ty))) :array) 'vector)
                           (t (cl-type (third ty)))))
               (:ptr 'pointer)
               (:box (cl-type (second ty)))
               ((:tuple :array) 'simple-vector)
               ((:vec :slice) 'vector)
               (:option '(or (member :none) some))
               (:result '(or ok err))
               (:adt (let ((adt (adt-of ty)))
                       (cond
                         ((number-struct-p ty) (cl-type (number-kept ty)))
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
                       ((manually-drop non-zero pin) (cl-type (third ty)))
                       (async-block 'async-block)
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
  receiver                              ; of a method with a `self: Rc<Self>`: that type, and of
                                        ; `self: &Rc<Self>` the same, for a SELF-KIND of :ref
  kind                                  ; :fn or :extern
  conv                                  ; per parameter: NIL, or how an argument is converted: see
                                        ; CHECK-ARGS
  boxed                                 ; the receiver is passed as a trait object
  env                                   ; *type-env* for the body: type parameters that
                                        ; stand for closures, or for an instance's types
  use                                   ; of a generic function at one call: the USE that
                                        ; will say which Lisp function SYM is
  held-back                             ; of a method that is compiled when something calls it:
                                        ; a HELD-BACK (see HOLD-BACK-DEFAULTS)
  called                                ; true where something has been found to call it, while
                                        ; it is not known of which impl it is
  flow                                  ; what its signature says of lifetimes: a FLOW, for the
                                        ; borrow checker; of a conversion a function that gives it
  promise                               ; of what a bound promises a type parameter: the impl
                                        ; that stands for the bound (see PROMISED-IMPLS)
  asks                                  ; of a method that a trait provides to the types that
                                        ; meet a `where` of its own: what that asks of the type
                                        ; this is for, a list of BOUND (see REQUIRE-PROVIDED)
  emit                                  ; of a function of the library's that has no body: what
                                        ; makes the form of this call, from the forms of its
                                        ; arguments (src/library/functions.lisp)
  keeps                                 ; of such a function that is given a closure: whether it
                                        ; keeps it, and for how long (see CLOSURE-KEPT)
  drops                                 ; true of one of the library's that takes or gives what
                                        ; has to be dropped: a crate that uses it has such values
  unsafe                                ; true of an `unsafe fn`; :SINCE-2024, of one that is
                                        ; none in a crate of an earlier edition: see FSIG-UNSAFE-P
  tracks                                ; true of a `#[track_caller]`: it is told where it was
                                        ; called from (see TOLD-FROM)
  late)                                 ; of a method that a type made of a generic one has for
                                        ; itself: the function that Lisp calls it by: see LATE-NAME

;;; A generic function: `fn largest<T: PartialOrd>(items: &[T]) -> T`. Each
;;; set of type arguments it is used with gets a Lisp function of its own.
(defstruct gfn
  name                                  ; Rust path, "largest" or "Stack::push"
  item                                  ; the fn item
  params                                ; names of the type parameters, an impl's before its own
  own                                   ; how many of them are its own: what a turbofish gives
  bounds                                ; what they have to implement: list of BOUND
  own-bounds                            ; of a method of a type's own impl: those of BOUNDS that it
                                        ; asks itself, and not its impl: see IMPL-BOUND-P
  sig                                   ; FSIG over (:param ...) types; SYM is not set
  env                                   ; *type-env* where it was written
  self-type                             ; of a method: Self, over (:param ...) types
  late                                  ; the function that Lisp calls it by, whatever the types: see
                                        ; LATE-NAME
  impl                                  ; of a method of `impl Trait for Type`: that TIMPL
  crate
  source                                ; the source text it was written in
  emit                                  ; of a function of the library's that has no body: what
                                        ; makes the form of a call, from the types that the
                                        ; call settled and the forms of its arguments
  (instances (make-hash-table :test 'equal))) ; type arguments -> FSIG

;;; `T: Summary`, `C: Contains<A, B>`, `I: Iterator<Item = u32>`
(defstruct bound
  subject                               ; the type that has to implement the trait
  trait
  args                                  ; the trait's type arguments
  assoc                                 ; alist: associated type name -> type
  own                                   ; what that one is given, of `F::Of<u8>`: see GIVEN-ITS-OWN
  origin)                               ; of one written out for a use: the bound as declared

(defstruct gvar name sym type mutable kind value   ; consts and statics
  local                                 ; one of a `thread_local!`: VALUE makes a thread's own
  home                                  ; where it is declared: see CONSTANT-HOME
  template)                             ; of one that depends on the type parameters of its
                                        ; impl, over which TYPE is then: a GCONST

(defstruct gconst
  "What it takes to make a constant for each set of types from `const MASK:
usize = N - 1;`, in an impl that has an N. See CONST-INSTANCE."
  name item params bounds crate source
  adt                                   ; the struct or enum whose impl it is in
  (instances (make-hash-table :test 'equal))) ; types -> GVAR

(defun constants-of (gvar)
  "GVAR alone; or the constants made from it so far, where it depends on the
type parameters of its impl."
  (if (gvar-template gvar)
      (sort (loop for made being the hash-values of (gconst-instances (gvar-template gvar))
                  collect made)
            #'string< :key #'gvar-name)
      (list gvar)))

(defun gvar-self-type (gvar)
  "What `Self` is where the constant GVAR is declared, or NIL."
  (second (gvar-home gvar)))

(defstruct var
  name sym type mut
  ctx                                   ; the macro expansions that wrote its name: see LOOKUP-VAR
  kind                                  ; :local or :repl
  (depth 0)                             ; how many closures it was declared inside
  once)                                 ; holds a closure that calling uses up

(defun fsig-called-on (f)
  "The type of the value that the method F is called on, without the `&` that
its SELF-KIND says: a `Self`, or a pointer to one."
  (or (fsig-receiver f) (fsig-self-type f)))

(defun fsig-all-params (f)
  "Parameter types including the receiver, as Lisp sees the function."
  (if (fsig-self-kind f)
      (cons (ecase (fsig-self-kind f)
              (:value (fsig-called-on f))
              (:ref (list :ref nil (fsig-called-on f)))
              (:mut (list :ref t (fsig-called-on f))))
            (fsig-params f))
      (fsig-params f)))

(defun fsig-string (f)
  (format nil "fn ~A(~{~A~^, ~})~:[ -> ~A~;~]"
          (fsig-name f)
          (append (if (fsig-receiver f)
                      (list (format nil "self: ~A" (type-string (first (fsig-all-params f)))))
                      (case (fsig-self-kind f)
                        (:value (list "self")) (:ref (list "&self")) (:mut (list "&mut self"))))
                  (loop for ty in (fsig-params f)
                        for name in (fsig-param-names f)
                        collect (format nil "~A: ~A" name (type-string ty))))
          (eq (prune (fsig-ret f)) :unit) (type-string (fsig-ret f))))

;;; ------------------------------------------------------------------
;;; Crates: one per Lisp package

(defstruct crate
  package
  called                                     ; "plank", what other crates call it: NIL of a program's,
                                             ; which none does. See src/tools/crates.lisp
  externs                                    ; the crates that it may name: (("plank" . CRATE) ...)
  (edition 2021)                             ; which Rust it is written in: `$x:pat` asks
  root                                       ; the MODULE that the crate itself is: see modules.lisp
  (types (make-hash-table :test 'equal))     ; "Point" -> ADT
  (fns (make-hash-table :test 'equal))       ; "add" -> FSIG, or GFN for a generic function
  (globals (make-hash-table :test 'equal))   ; "MAX" -> GVAR
  (aliases (make-hash-table :test 'equal))   ; "Meters" -> type
  (traits (make-hash-table :test 'equal))    ; "Shape" -> TRAIT
  (objects (make-hash-table :test 'equal))   ; a trait and what it is given -> the generic functions
                                             ; for its objects: see src/check/objects.lisp
  (repl-vars (make-hash-table :test 'equal)) ; "x" -> VAR
  repl-moves                                 ; which of them have nothing in them: see moves.lisp
  (names (make-hash-table :test 'equal))     ; what is named -> its Lisp name, and back: see names.lisp
  drops                                      ; has it an Rc or an `impl Drop`? See drops.lisp
  kept                                       ; the KEPT-CRATE that it was last compiled as: see kept.lisp
  macros                                     ; the macro_rules! macros that what is compiled next
                                             ; may call by name, the latest first: see macros.lisp
  macro-exports                              ; and those that it may call as `crate::name!`
  macros-by-glob                             ; those of others that `use plank::*;` lets it call
  macros-handed-on                           ; and that a `pub use` in it hands on
  (recursion-limit 128)                      ; and how deep, one from another: #![recursion_limit]
  (late (make-hash-table :test 'eq :synchronized t)) ; what Lisp calls something generic by -> what gives
                                             ; what that is: see LATE-NAME
  (asked (make-hash-table :test 'equal :synchronized t)) ; what Lisp has asked of it: see src/tools/late.lisp
  names-compiler                             ; a name of clrust's own that its `lisp!`s and `extern "Lisp"`s
                                             ; have, if any: an executable of it keeps the compiler
  ;; held by the thread that compiles into it: see WITH-CRATE-LOCKED, in driver.lisp
  (lock (sb-thread:make-mutex :name "a crate of Rust") :read-only t))

;; (*CRATE-PACKAGE*, the package that Rust is compiled into unless another is
;; named, is the runtime's: RUN-TESTS looks for a crate's tests there)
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
         (*macros-by-glob* (crate-macros-by-glob crate))
         (*macros-handed-on* '())
         (*recursion-limit* (crate-recursion-limit crate))
         (*macros-defined* '())
         (*names-used* '())
         (*macro-items* '())
         (*crate-names* '())
         (*macros-ahead* '())
         (*modules-in-doubt* '()))
    (funcall thunk)))

;;; The standard library is the crate `std`, and its package is RUST.STD: a
;;; module of it is a package under that, RUST.STD.OPS for `std::ops`, as a
;;; module of a program's is under the program's (docs/adr/0024). What the
;;; library declares in Rust that has a Lisp name of its own is in them.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (unless (find-package :rust.std)
    (make-package :rust.std :use '())))

(defvar *std-crate* (make-crate :package (find-package :rust.std))
  "The crate `std`: what the standard library declares in Rust, in its
modules. See src/library/declare.lisp.")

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

;;; net::IpAddr and SocketAddr, each one of two kinds of address. (What each
;;; prints as and hashes as is said in rt-net.lisp.)
(setf (gethash "IpAddr" *builtin-types*)
      (register-adt '(:name "IpAddr" :sym ip-addr :kind :enum :copy t
                      :variants ((:name "V4" :style :tuple :sym ip-addr-v4 :ctor make-ip-addr-v4 :disc 0
                                  :fields (("0" :ipv4-addr ip-addr-v4-0)))
                                 (:name "V6" :style :tuple :sym ip-addr-v6 :ctor make-ip-addr-v6 :disc 1
                                  :fields (("0" :ipv6-addr ip-addr-v6-0))))))
      (gethash "SocketAddr" *builtin-types*)
      (register-adt '(:name "SocketAddr" :sym socket-addr :kind :enum :copy t
                      :variants ((:name "V4" :style :tuple :sym socket-addr-v4 :ctor make-socket-addr-v4
                                  :disc 0 :fields (("0" :socket-addr-v4 socket-addr-v4-0)))
                                 (:name "V6" :style :tuple :sym socket-addr-v6 :ctor make-socket-addr-v6
                                  :disc 1 :fields (("0" :socket-addr-v6 socket-addr-v6-0)))))))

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
modules each have one of the name. What is in an enum is a variant of it, and
none of them: `Poll::Ready`."
  (let ((name (car (last path)))
        (module (and (cdr path) (nth (- (length path) 2) path))))
    (or (and module (gethash (format nil "~A::~A" module name) *builtin-types*))
        (and (not (and module (gethash module *builtin-types*)))
             (gethash name *builtin-types*)))))

;;; What a name means where it is written is the business of modules.lisp:
;;; NAME here is as it is written, or a key that FOLD-PATH made of a path.

(defun find-fn (name) (own-fn name))
(defun find-global (name) (own-global name))
