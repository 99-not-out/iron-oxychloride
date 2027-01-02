;;;; builtins-threads.lisp -- std::thread: what the compiler knows
;;;;
;;;; `JoinHandle<T>` is (:std join-handle T), and what a scope's `spawn` gives
;;;; (:std scoped-join-handle T): the same thing at run time. A Thread, its
;;;; ThreadId, a Builder and a Scope are opaque types. rt-threads.lisp does
;;;; the work.

(in-package :clrust.compiler)

;;; Their functions are declared in src/library/std/thread.rs, panic.rs,
;;; sync.rs, sync/mpsc.rs and sync/atomic.rs. Here is what a call of one
;;; becomes, where that is not a call of the function of the runtime's that the
;;; declaration names. How long a thread keeps the closure that it is given is
;;; in the signature: `F: 'static`, or `F: 'scope` (LIBRARY-SIGNATURE).

(defemit "std::thread::Thread::name" () (thread) `(option-of (rust-thread-name ,thread)))
(defemit "std::thread::Builder::stack_size" () (builder size) `(progn ,size ,builder))
;; who vouches for a closure is the closure still: nothing here says that a
;; closure is not safe to unwind past

;;; What a `thread_local!` declares is a `LocalKey<T>`: `with`, and what a
;;; Cell or a RefCell that it is the key to can be asked without that.

(defun of-this-thread (key) `(local-key-value ,key))

(defemit "std::thread::LocalKey::with" () (key f) `(funcall ,f ,(of-this-thread key)))
(defemit "std::thread::LocalKey::try_with" () (key f) `(local-key-try ,f ,key))
(defemit "std::thread::LocalKey::with_borrow" () (key f)
  `(call-borrowing ,f ,(of-this-thread key)))
(defemit "std::thread::LocalKey::with_borrow_mut" ((held "T")) (key f)
  `(call-borrowing-mut ,f ,(of-this-thread key) ,(lent-in-place-p held)))
;; (it is put there without the value that would have been made first)
(defemit "std::thread::LocalKey::set" ((held "T")) (key value)
  `(local-key-set ,key ,value ,@(told-how-to-drop held)))
(defemit "std::thread::LocalKey::get" ((held "T")) (key)
  (cell-get-form (of-this-thread key) held))
(defemit "std::thread::LocalKey::replace" ((key-type "Self")) (key value)
  (if (std-kind-p (third key-type) 'cell)
      (cell-replace-form (of-this-thread key) value)
      `(ref-cell-replace ,(of-this-thread key) ,value)))
(defemit "std::thread::LocalKey::take" ((key-type "Self") (held "T")) (key)
  (if (std-kind-p (third key-type) 'cell)
      (cell-replace-form (of-this-thread key) (default-form held))
      `(ref-cell-replace ,(of-this-thread key) ,(default-form held))))

;;; ------------------------------------------------------------------
;;; std::sync: Mutex, RwLock, Condvar, Barrier
;;;
;;; `Mutex<T>` is (:std mutex T), and its guard (:std mutex-guard T), which
;;; is used as a RefCell's `RefMut<T>` is: see *GUARD-KINDS*. `RwLock<T>` is
;;; (:std rw-lock T), with (:std rw-read-guard T) and (:std rw-write-guard T).
;;; A LockResult is a Result whose error is (:std poison-error G), with the
;;; guard in it. rt-sync.lisp does the work.

(defemit "std::sync::Mutex::clear_poison" () (cell) `(progn (lock-clear-poison ,cell) nil))
(defemit "std::sync::Mutex::get_mut" ((inner "T")) (cell)
  `(let ((cell ,cell))
     (lock-result cell ,(if (lent-in-place-p inner)
                            '(locative (ref-cell-value cell))
                            '(ref-cell-value cell)))))
(same-emitter "std::sync::Mutex::clear_poison" "std::sync::RwLock::clear_poison")
(same-emitter "std::sync::Mutex::get_mut" "std::sync::RwLock::get_mut")

(defemit ("std::sync::Mutex::try_lock" "std::sync::RwLock::try_write") () (cell)
  `(lock-try ,cell t))
(defemit "std::sync::RwLock::try_read" () (cell) `(lock-try ,cell nil))

(defemit "std::sync::PoisonError::get_mut" ((held "T")) (error)
  (if (lent-in-place-p held)
      `(let ((error ,error)) (locative (held-error-value error)))
      `(held-error-value ,error)))

(defemit "std::sync::Condvar::wait" () (condvar guard) `(values (condvar-wait ,condvar ,guard)))
(defemit "std::sync::Condvar::wait_while" ((inner "T")) (condvar guard condition)
  `(condvar-wait-while ,condvar ,guard ,condition ,(lent-in-place-p inner)))
(defemit "std::sync::Condvar::notify_one" () (condvar) `(condvar-notify ,condvar nil))
(defemit "std::sync::Condvar::notify_all" () (condvar) `(condvar-notify ,condvar t))
(defemit ("std::sync::WaitTimeoutResult::timed_out" "std::sync::BarrierWaitResult::is_leader")
    () (result)
  result)

;;; ------------------------------------------------------------------
;;; std::sync::mpsc. `Sender<T>` is (:std sender T), `SyncSender<T>` (:std
;;; sync-sender T) and `Receiver<T>` (:std receiver T). What `send` gives
;;; when it fails is (:std send-error T), and `try_send`, (:std try-send-error
;;; T): they are shown, and no more can be done with them here. TryRecvError
;;; and RecvTimeoutError are enums like any other (types.lisp).

(defemit "std::sync::mpsc::SyncSender::try_send" () (sender value)
  `(channel-send ,sender ,value nil))
(defemit "std::sync::mpsc::Receiver::try_iter" () (receiver) `(receiver-iter ,receiver nil))

;;; ------------------------------------------------------------------
;;; std::sync::atomic. `AtomicUsize` is the keyword :atomic-usize, and so
;;; with the others: *ATOMIC-TYPES* (types.lisp) says what each holds. The
;;; Ordering that every operation is given is an enum like any other, and
;;; the operation is handed it: rt-sync.lisp says what each one asks for.

(defun atomic-inner (atomic)
  "What the atomic type ATOMIC holds."
  (cdr (assoc atomic *atomic-types*)))

(defmacro defatomic (name (&rest variables) &body body)
  "What a call becomes of the method NAME of every atomic number: what is
there changes to what the form that BODY makes gives, from the forms for what
is there and for the argument, which VARIABLES name. That goes round within
what the type holds."
  `(defemit ,(format nil "{atomic}::~A" name) ((type "Self")) (atomic value order)
     (let ((inner (atomic-inner type)))
       (flet ((new ,variables ,@body))
         `(let* ((atomic ,atomic) (given ,value))
            (atomic-change (old atomic ,order)
                           ,(let ((form (new 'old 'given)))
                              (cond ((int-signed-p inner)
                                     `(wrap-signed ,(int-bits inner) ,form))
                                    (t `(ldb (byte ,(int-bits inner) 0) ,form))))))))))

(defatomic "fetch_add" (old value) `(+ ,old ,value))
(defatomic "fetch_sub" (old value) `(- ,old ,value))
(defatomic "fetch_and" (old value) `(logand ,old ,value))
(defatomic "fetch_or" (old value) `(logior ,old ,value))
(defatomic "fetch_xor" (old value) `(logxor ,old ,value))
(defatomic "fetch_nand" (old value) `(lognand ,old ,value))

(defun atomic-changed (atomic value order new)
  "What is there in ATOMIC changes to what NEW gives, a form."
  `(let* ((atomic ,atomic) (given ,value))
     (atomic-change (old atomic ,order) ,new)))

(defemit "{atomic}::fetch_max" () (atomic value order)
  (atomic-changed atomic value order '(max old given)))
(defemit "{atomic}::fetch_min" () (atomic value order)
  (atomic-changed atomic value order '(min old given)))

(defmacro defflag (name form)
  "The same of the method NAME of an AtomicBool: FORM is what is there after."
  `(defemit ,(format nil "std::sync::atomic::AtomicBool::~A" name) () (atomic value order)
     (atomic-changed atomic value order ',form)))

(defflag "fetch_and" (and old given))
(defflag "fetch_or" (or old given))
(defflag "fetch_xor" (not (eq (not old) (not given))))
(defflag "fetch_nand" (not (and old given)))
(defemit "std::sync::atomic::ATOMIC_BOOL_INIT" () () '(make-atomic nil))
(defemit ("std::sync::atomic::ATOMIC_ISIZE_INIT" "std::sync::atomic::ATOMIC_USIZE_INIT") () ()
  '(make-atomic 0))
(defemit "std::sync::ONCE_INIT" () () '(make-once))
(defemit "std::sync::atomic::AtomicBool::fetch_not" () (atomic order)
  `(atomic-change (old ,atomic ,order) (not old)))

(defemit ("{atomic}::get_mut" "std::sync::atomic::AtomicBool::get_mut"
          "std::sync::atomic::AtomicPtr::get_mut")
    () (atomic)
  `(let ((atomic ,atomic)) (locative (atomic-value atomic))))

;;; {:?} shows an atomic as what it holds.
(dolist (entry *atomic-types*)
  (let ((inner (cdr entry)))
    (setf (get (car entry) 'debug-writer)
          (lambda (atomic stream indent)
            (write-debug (atomic-value atomic) inner stream indent)))))
