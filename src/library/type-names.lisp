;;;; std::any::type_name: what a type is called, in full, as rustc says it to a
;;;; program: `alloc::vec::Vec<crate::deck::Mast>`.
;;;;
;;;; That is not how a message writes a type (TYPE-STRING), nor always the path
;;;; that a program has for it: a type of the library's is named after the
;;;; module that it is written in, which may be one that no program can name,
;;;; of whichever of Rust's three crates that is in.
;;;;
;;;; An iterator that is not a type of the program's is only known here by what
;;;; it gives, and a closure and a function by what they take and give: so
;;;; those are not called what rustc calls them (docs/known-gaps.md).

(in-package :clrust.compiler)

(defparameter *written-in*
  '(("alloc::borrow" "borrow" "Cow")
    ("alloc::boxed" "boxed" "Box")
    ("alloc::collections" "collections" "TryReserveError")
    ("alloc::collections::binary_heap" "collections::binary_heap" "BinaryHeap" "PeekMut")
    ("alloc::collections::btree::map" "collections::btree_map" "BTreeMap")
    ("alloc::collections::btree::map::entry" "collections::btree_map" "Entry" "OccupiedEntry"
     "VacantEntry")
    ("alloc::collections::btree::set" "collections::btree_set" "BTreeSet")
    ("alloc::collections::linked_list" "collections::linked_list" "LinkedList")
    ("alloc::collections::vec_deque" "collections::vec_deque" "VecDeque")
    ("alloc::io::buf_read" "io" "BufRead")
    ("alloc::io::buffered::bufreader" "io" "BufReader")
    ("alloc::io::buffered::bufwriter" "io" "BufWriter")
    ("alloc::io::read" "io" "Read")
    ("alloc::io::util" "io" "Bytes" "Lines" "Split")
    ("alloc::rc" "rc" "Rc" "Weak")
    ("alloc::string" "string" "FromUtf16Error" "FromUtf8Error" "String" "ToString")
    ("alloc::sync" "sync" "Arc" "Weak")
    ("alloc::vec" "vec" "Vec")
    ("alloc::vec::into_iter" "vec" "IntoIter")
    ("core::any" "any" "TypeId" "Any")
    ("core::array" "array" "TryFromSliceError")
    ("core::borrow" "borrow" "Borrow" "BorrowMut")
    ("core::cell" "cell" "BorrowError" "BorrowMutError" "Cell" "Ref" "RefCell" "RefMut")
    ("core::cell::lazy" "cell" "LazyCell")
    ("core::cell::once" "cell" "OnceCell")
    ("core::char" "char" "TryFromCharError")
    ("core::char::convert" "char" "CharTryFromError" "ParseCharError")
    ("core::char::decode" "char" "DecodeUtf16Error")
    ("core::cmp" "cmp" "Ordering" "Reverse" "PartialEq" "PartialOrd")
    ("core::convert" "convert" "AsMut" "AsRef")
    ("core::error" "error" "Error")
    ("core::fmt" "fmt" "Alignment" "Arguments" "Error" "Formatter" "Binary" "Debug" "Display"
     "LowerExp" "LowerHex" "Octal" "UpperExp" "UpperHex" "Write")
    ("core::fmt::builders" "fmt" "DebugList" "DebugMap" "DebugSet" "DebugStruct" "DebugTuple")
    ("core::hash" "hash" "BuildHasherDefault" "Hasher")
    ("core::io::cursor" "io" "Cursor")
    ("core::io::util" "io" "Chain" "Repeat" "Take")
    ("core::io::error" "io" "Error" "ErrorKind")
    ("core::io::util" "io" "Empty" "Sink")
    ("core::io::write" "io" "Write")
    ("core::iter::adapters::chain" "iter" "Chain")
    ("core::iter::adapters::cycle" "iter" "Cycle")
    ("core::iter::adapters::enumerate" "iter" "Enumerate")
    ("core::iter::adapters::filter_map" "iter" "FilterMap")
    ("core::iter::adapters::map" "iter" "Map")
    ("core::iter::adapters::map_while" "iter" "MapWhile")
    ("core::iter::adapters::peekable" "iter" "Peekable")
    ("core::iter::adapters::rev" "iter" "Rev")
    ("core::iter::adapters::scan" "iter" "Scan")
    ("core::iter::adapters::skip" "iter" "Skip")
    ("core::iter::adapters::step_by" "iter" "StepBy")
    ("core::iter::adapters::take" "iter" "Take")
    ("core::iter::adapters::zip" "iter" "Zip")
    ("core::iter::sources::from_fn" "iter" "FromFn")
    ("core::iter::sources::once_with" "iter" "OnceWith")
    ("core::iter::sources::repeat_with" "iter" "RepeatWith")
    ("core::iter::traits::double_ended" "iter" "DoubleEndedIterator")
    ("core::iter::traits::exact_size" "iter" "ExactSizeIterator")
    ("core::iter::traits::iterator" "iter" "Iterator")
    ("core::iter::traits::marker" "iter" "FusedIterator")
    ("core::marker" "marker" "PhantomData" "Send" "Sync" "Unpin" "PhantomPinned")
    ("core::mem" "mem" "Discriminant")
    ("core::net::ip_addr" "net" "IpAddr" "Ipv4Addr" "Ipv6Addr")
    ("core::net::parser" "net" "AddrParseError")
    ("core::net::socket_addr" "net" "SocketAddr" "SocketAddrV4" "SocketAddrV6")
    ("core::num" "num" "FpCategory")
    ("core::num::error" "num" "ParseIntError" "TryFromIntError")
    ("core::num::float_parse" "num" "ParseFloatError")
    ("core::num::nonzero" "num" "NonZero")
    ("core::ops::arith" "ops" "Add" "AddAssign" "Div" "DivAssign" "Mul" "MulAssign" "Neg" "Rem"
     "RemAssign" "Sub" "SubAssign")
    ("core::ops::bit" "ops" "BitAnd" "BitAndAssign" "BitOr" "BitOrAssign" "BitXor" "BitXorAssign"
     "Not" "Shl" "ShlAssign" "Shr" "ShrAssign")
    ("core::ops::control_flow" "ops" "ControlFlow")
    ("core::ops::function" "ops" "Fn" "FnMut" "FnOnce")
    ("core::ops::deref" "ops" "Deref" "DerefMut")
    ("core::ops::drop" "ops" "Drop")
    ("core::ops::index" "ops" "Index" "IndexMut")
    ("core::ops::range" "ops" "Bound" "Range" "RangeFrom" "RangeFull" "RangeInclusive" "RangeTo"
     "RangeToInclusive")
    ("core::option" "option" "Option")
    ("core::pin" "pin" "Pin")
    ("core::future::future" "future" "Future")
    ("core::future::into_future" "future" "IntoFuture")
    ("core::future::pending" "future" "Pending")
    ("core::future::poll_fn" "future" "PollFn")
    ("core::future::ready" "future" "Ready")
    ("core::task::poll" "task" "Poll")
    ("core::task::wake" "task" "Context" "Waker")
    ("core::result" "result" "Result")
    ("core::slice::index" "slice" "SliceIndex")
    ("core::slice::iter" "slice" "Iter")
    ("core::ffi::c_str" "ffi" "CStr" "FromBytesUntilNulError" "FromBytesWithNulError")
    ("alloc::ffi::c_str" "ffi" "CString" "IntoStringError" "NulError")
    ("core::str::error" "str" "ParseBoolError" "Utf8Error")
    ("core::str::iter" "str" "Chars")
    ("core::sync::atomic" "sync::atomic" "Ordering")
    ("core::time" "time" "Duration" "TryFromFloatSecsError")
    ("std::collections::hash::map" "collections::hash_map" "Entry" "HashMap" "OccupiedEntry"
     "VacantEntry")
    ("std::collections::hash::set" "collections::hash_set" "HashSet")
    ("std::env" "env" "VarError")
    ("std::ffi::os_str" "ffi" "OsStr" "OsString")
    ("std::fs" "fs" "DirEntry" "File" "FileType" "Metadata" "OpenOptions" "ReadDir")
    ("std::hash::random" "hash" "DefaultHasher" "RandomState")
    ("std::io::pipe" "io" "PipeReader" "PipeWriter")
    ("std::io::stdio" "io" "Stderr" "StderrLock" "Stdin" "StdinLock" "Stdout" "StdoutLock")
    ("std::net::socket_addr" "net" "ToSocketAddrs")
    ("std::net::tcp" "net" "TcpListener" "TcpStream")
    ("std::panic" "panic" "PanicHookInfo")
    ("std::path" "path" "Display" "Path" "PathBuf" "StripPrefixError")
    ("std::process" "process" "Child" "ChildStderr" "ChildStdin" "ChildStdout" "Command"
     "ExitCode" "ExitStatus" "Output" "Stdio")
    ("std::sync" "sync" "WaitTimeoutResult")
    ("std::sync::barrier" "sync" "Barrier" "BarrierWaitResult")
    ("std::sync::lazy_lock" "sync" "LazyLock")
    ("std::sync::mpsc" "sync::mpsc" "Receiver" "RecvError" "RecvTimeoutError" "SendError"
     "Sender" "SyncSender" "TryRecvError" "TrySendError")
    ("std::sync::once" "sync" "Once")
    ("std::sync::once_lock" "sync" "OnceLock")
    ("std::sync::poison" "sync" "PoisonError" "TryLockError")
    ("std::sync::poison::condvar" "sync" "Condvar")
    ("std::sync::poison::mutex" "sync" "Mutex" "MutexGuard")
    ("std::sync::poison::rwlock" "sync" "RwLock" "RwLockReadGuard" "RwLockWriteGuard")
    ("std::thread::builder" "thread" "Builder")
    ("std::thread::id" "thread" "ThreadId")
    ("std::thread::join_handle" "thread" "JoinHandle")
    ("std::thread::local" "thread" "LocalKey")
    ("std::thread::scoped" "thread" "Scope" "ScopedJoinHandle")
    ("std::thread::thread" "thread" "Thread")
    ("std::time" "time" "Instant" "SystemTime" "SystemTimeError"))
  "(MODULE KNOWN-AS NAME...): the types and the traits that Rust's library has
in KNOWN-AS, the module of `std` that a program knows them by, and writes in
MODULE. These are what rustc answers when it is asked for the `type_name` of
each: tests/type_names.rs asks for some of them.")

(defun written-in (path)
  "Where the library writes what a program finds at PATH, a string: for
`std::vec::Vec` it is `alloc::vec::Vec`."
  (let* ((end (search "::" path :from-end t))
         (known-as (subseq path (min end (length "std::")) end))
         (name (subseq path (+ end 2)))
         (row (find-if (lambda (row)
                         (and (string= (second row) known-as)
                              (member name (cddr row) :test #'string=)))
                       *written-in*)))
    (if row (format nil "~A::~A" (first row) name) path)))

(defun trait-in-full (trait)
  "TRAIT, as `dyn TRAIT` is written in full."
  (loop for path being the hash-keys of (crate-traits *std-crate*) using (hash-value known)
        when (eq known trait) return (written-in (format nil "std::~A" path))
        finally (return (or (car (get (trait-sym trait) 'called-in-full)) (trait-name trait)))))

(defvar *in-a-function* nil
  "Is the type that is being written what a function takes or gives? What is
lent there is lent for any lifetime, and that is written: `fn(&'_ str)`.")

(defun function-in-full (called ty)
  "TY, the type of a function, as `fn(u8) -> char`: with CALLED for the `fn`."
  (let ((*in-a-function* t))
    (format nil "~A(~{~A~^, ~})~@[ -> ~A~]" called (mapcar #'type-in-full (second ty))
            (and (not (eq (prune (third ty)) :unit)) (type-in-full (third ty))))))

(defun type-in-full (ty)
  "TY, as `std::any::type_name` gives it."
  (let ((ty (prune ty)))
    (labels ((with (name args lifetimes)
               (format nil "~A~@[<~{~A~^, ~}>~]" name
                       (append (loop repeat (or lifetimes 0) collect "'_")
                               (mapcar #'type-in-full args))))
             (library (&rest args)
               (let* ((kind (type-kind-name ty))
                      (path (gethash kind *kind-paths*)))
                 (with (if (and path (search "::" path)) (written-in path) (type-string ty))
                       args
                       (gethash kind *kind-lifetimes*)))))
      (cond
        ((atom ty)
         (cond ((assoc ty *atomic-types*)
                (format nil "core::sync::atomic::Atomic<~A>"
                        (type-in-full (cdr (assoc ty *atomic-types*)))))
               ((gethash (type-kind-name ty) *kind-paths*) (library))
               (t (type-string ty))))
        (t
         (case (car ty)
           (:ref (format nil "&~:[~;'_ ~]~:[~;mut ~]~A" *in-a-function* (second ty)
                         (type-in-full (third ty))))
           (:ptr (format nil "*~:[const~;mut~] ~A" (second ty) (type-in-full (third ty))))
           (:slice (format nil "[~A]" (type-in-full (second ty))))
           (:array (format nil "[~A; ~A]" (type-in-full (second ty)) (type-in-full (third ty))))
           (:tuple (format nil "(~{~A~^, ~}~:[~;,~])" (mapcar #'type-in-full (cdr ty))
                           (= (length ty) 2)))
           (:fn (function-in-full "fn" ty))
           (:box
            ;; (what is called or gone through, and is in a Box, is a trait object)
            (let* ((held (prune (second ty)))
                   (shown (case (type-head held)
                            (:fn (format nil "dyn ~A"
                                         (function-in-full (written-in "std::ops::Fn") held)))
                            (:iter (format nil "dyn ~A<Item = ~A>"
                                           (written-in "std::iter::Iterator")
                                           (type-in-full (second held))))
                            (t (type-in-full held)))))
              (format nil "~A<~A>" (written-in "std::boxed::Box") shown)))
           (:dyn (format nil "dyn ~{~A~^ + ~}"
                         (mapcar (lambda (sym) (trait-in-full (get sym 'trait))) (second ty))))
           (:adt (let ((name (get (second ty) 'called-in-full)))
                   (if name
                       (with (car name) (cddr ty) (cdr name))
                       (apply #'library (cddr ty)))))
           (:std (if (eq (second ty) 'atomic-ptr)
                     (format nil "core::sync::atomic::Atomic<~A>"
                             (type-in-full (list :ptr t (third ty))))
                     (apply #'library (arguments-shown ty))))
           ((:vec :option :result) (apply #'library (cdr ty)))
           (t (type-string ty))))))))

(defemit "std::any::type_name" ((of "T")) () (type-in-full of))
(defemit "std::any::type_name_of_val" ((of "T")) (value)
  `(progn ,value ,(type-in-full of)))
