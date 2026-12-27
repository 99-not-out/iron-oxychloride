;;;; builtins-threads.lisp -- std::thread: what the compiler knows
;;;;
;;;; `JoinHandle<T>` is (:std join-handle T), and what a scope's `spawn` gives
;;;; (:std scoped-join-handle T): the same thing at run time. A Thread, its
;;;; ThreadId, a Builder and a Scope are opaque types. rt-threads.lisp does
;;;; the work.

(in-package :clrust)

(defun thread-function (segs targs)
  "The function of std::thread that the path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (module (and (> n 2) (nth (- n 3) segs)))
         (made (or (first targs) (fresh))))
    (flet ((fn (params ret emit &optional keeps) (make-bm nil params ret emit keeps)))
      (string-case head
        ("thread"
         (string-case last
           ;; (the closure is the thread's own: it is dropped there. And the
           ;; thread may outlive whoever started it: see GIVEN-TO-A-THREAD)
           ("spawn" (fn (list (list :fn nil made)) (list :std 'join-handle made)
                        (lambda (f) `(thread-spawn ,f))
                        :static))
           ("scope" (fn (list (list :fn (list (list :ref nil :thread-scope)) made)) made
                        (lambda (f) `(call-with-thread-scope ,f))))
           ("current" (fn nil :thread (lambda () '(current-thread))))
           ("yield_now" (fn nil :unit (lambda () '(thread-yield))))
           ("park" (fn nil :unit (lambda () '(thread-park))))
           ("park_timeout" (fn (list :duration) :unit (lambda (d) `(thread-park ,d))))
           ("panicking" (fn nil :bool (lambda () '(thread-panicking))))))
        ("panic"
         (string-case last
           ;; (the closure is the call's own, to drop: see CATCH-UNWIND)
           ("catch_unwind" (fn (list (list :fn nil made)) (list :result made :panic-payload)
                               (lambda (f) `(catch-unwind ,f))
                               :own))
           ;; who vouches for a closure is the closure still: nothing here
           ;; says that a closure is not safe to unwind past
           ("AssertUnwindSafe" (let ((closure (list :fn nil made)))
                                 (fn (list closure) closure (lambda (f) f) :own)))))
        ("Builder"
         (and (equal module "thread")
              (string-case last
                ("new" (fn nil :thread-builder (lambda () '(make-thread-builder)))))))))))

(defun thread-method (ty name)
  "The methods of a Thread, of a thread::Builder and of a thread::Scope."
  (ecase ty
    (:thread
     (string-case name
       ("id" (rt :ref nil :thread-id 'rust-thread-id))
       ("name" (builtin :ref nil (list :option (str-ref)) (thread)
                 `(option-of (rust-thread-name ,thread))))
       ("unpark" (rt :ref nil :unit 'thread-unpark))))
    (:thread-builder
     (string-case name
       ("name" (rt :value (list :string) :thread-builder 'thread-builder-named))
       ("stack_size" (builtin :value (list :usize) :thread-builder (builder size)
                       `(progn ,size ,builder)))
       ("spawn" (let ((made (fresh)))
                  (make-bm :value (list (list :fn nil made))
                           (io-result-type (list :std 'join-handle made))
                           (lambda (builder f) `(thread-builder-spawn ,builder ,f))
                           :static)))))
    (:thread-scope
     (string-case name
       ("spawn" (let ((made (fresh)))
                  (make-bm :ref (list (list :fn nil made))
                           (list :std 'scoped-join-handle made)
                           (lambda (scope f) `(scope-spawn ,scope ,f))
                           t)))))))

(defun join-handle-method (ty name)
  "The methods of a JoinHandle<T>, and of a ScopedJoinHandle<T>."
  (let ((made (third ty)))
    (string-case name
      ("join" (rt :value nil (list :result made :panic-payload) 'thread-join))
      ("is_finished" (rt :ref nil :bool 'thread-finished-p))
      ("thread" (builtin :ref nil (list :ref nil :thread) (handle) `(join-handle-thread ,handle))))))

;;; ------------------------------------------------------------------
;;; std::sync: Mutex, RwLock, Condvar, Barrier
;;;
;;; `Mutex<T>` is (:std mutex T), and its guard (:std mutex-guard T), which
;;; is used as a RefCell's `RefMut<T>` is: see *GUARD-KINDS*. `RwLock<T>` is
;;; (:std rw-lock T), with (:std rw-read-guard T) and (:std rw-write-guard T).
;;; A LockResult is a Result whose error is (:std poison-error G), with the
;;; guard in it. rt-sync.lisp does the work.

(defun lock-result-type (ty)
  "`LockResult<TY>`"
  (list :result ty (list :std 'poison-error ty)))

(defun try-lock-result-type (ty)
  "`TryLockResult<TY>`"
  (list :result ty (list :std 'try-lock-error ty)))

(defun lock-guard-type (kind inner)
  "The guard of the kind KIND to a value of the type INNER. Something in the
crate will be dropped now: see drops.lisp."
  (setf (crate-drops *crate*) t)
  (list :std kind inner))

(defun held-by-lock-method (ty name)
  "What a Mutex and an RwLock both do."
  (let ((inner (third ty)))
    (string-case name
      ("is_poisoned" (rt :ref nil :bool 'lock-poisoned-p))
      ("clear_poison" (builtin :ref nil :unit (cell) `(progn (lock-clear-poison ,cell) nil)))
      ("into_inner" (rt :value nil (lock-result-type inner) 'lock-into-inner))
      ("get_mut" (builtin :mut nil (lock-result-type (list :ref t inner)) (cell)
                   `(let ((cell ,cell))
                      (lock-result cell ,(if (container-type-p inner)
                                             '(ref-cell-value cell)
                                             '(locative (ref-cell-value cell))))))))))

(defun mutex-method (ty name)
  (let ((inner (third ty)))
    (string-case name
      ("lock" (rt :ref nil (lock-result-type (lock-guard-type 'mutex-guard inner)) 'mutex-lock))
      ("try_lock" (builtin :ref nil (try-lock-result-type (lock-guard-type 'mutex-guard inner)) (cell)
                    `(lock-try ,cell t)))
      (t (held-by-lock-method ty name)))))

(defun rw-lock-method (ty name)
  (let ((inner (third ty)))
    (string-case name
      ("read" (rt :ref nil (lock-result-type (lock-guard-type 'rw-read-guard inner)) 'rw-lock-read))
      ("write" (rt :ref nil (lock-result-type (lock-guard-type 'rw-write-guard inner)) 'mutex-lock))
      ("try_read" (builtin :ref nil (try-lock-result-type (lock-guard-type 'rw-read-guard inner)) (cell)
                    `(lock-try ,cell nil)))
      ("try_write" (builtin :ref nil (try-lock-result-type (lock-guard-type 'rw-write-guard inner)) (cell)
                     `(lock-try ,cell t)))
      (t (held-by-lock-method ty name)))))

(defun lock-error-method (ty name)
  "The methods of a `PoisonError<G>`: what it holds is the guard, or whatever
else the lock would have given. (A TryLockError has none.)"
  (let ((held (third ty)))
    (and (eq (second ty) 'poison-error)
         (string-case name
           ("into_inner" (rt :value nil held 'held-error-value))
           ("get_ref" (rt :ref nil (list :ref nil held) 'held-error-value))
           ("get_mut" (and (container-type-p held)
                           (rt :mut nil (list :ref t held) 'held-error-value)))))))

(defun channel-ends (sender inner)
  "The type of what `channel` and `sync_channel` give: a Sender of the kind
SENDER and the Receiver, of values of the type INNER. Both are dropped: see
drops.lisp."
  (setf (crate-drops *crate*) t)
  (list :tuple (list :std sender inner) (list :std 'receiver inner)))

(defun local-key-method (ty name)
  "The methods of a `LocalKey<T>`, which is what a `thread_local!` declares:
`with`, and what a Cell or a RefCell that it is the key to can be asked
without that."
  (let* ((inner (prune (third ty)))
         (kind (and (eq (type-head inner) :std) (second inner)))
         (held (and (member kind '(cell ref-cell)) (third inner))))
    (flet ((through (bm)
             ;; the method of the Cell or the RefCell, asked of this thread's own
             (and bm (make-bm :ref (bm-params bm) (bm-ret bm)
                              (lambda (key &rest args)
                                (apply (bm-emit bm) `(local-key-value ,key) args)))))
           (put ()
             ;; (it is put there without the value that would have been made first)
             (builtin :ref (list held) :unit (key value)
               `(local-key-set ,key ,value
                               ,@(and (needs-drop-p held) (list `',(drop-descriptor held)))))))
      (string-case name
        ("with" (let ((result (fresh)))
                  (builtin :ref (list (list :fn (list (list :ref nil inner)) result)) result (key f)
                    `(funcall ,f (local-key-value ,key)))))
        (t (case kind
             (cell (string-case name
                     ("set" (put))
                     (("get" "take" "replace") (through (cell-method inner name)))))
             (ref-cell
              (string-case name
                ("set" (put))
                (("take" "replace") (through (ref-cell-method inner name)))
                ("with_borrow"
                 (let ((result (fresh)))
                   (builtin :ref (list (list :fn (list (list :ref nil held)) result)) result (key f)
                     `(call-borrowing ,f (local-key-value ,key)))))
                ("with_borrow_mut"
                 (let ((result (fresh)))
                   (builtin :ref (list (list :fn (list (list :ref t held)) result)) result (key f)
                     `(call-borrowing-mut ,f (local-key-value ,key)
                                          ,(not (container-type-p held))))))))))))))

(defun sync-function (segs targs)
  "The associated function of Mutex, RwLock, Condvar or Barrier that the path
SEGS names, or the function of std::sync::mpsc."
  (let* ((n (length segs))
         (last (car (last segs)))
         (head (and (> n 1) (nth (- n 2) segs)))
         (inner (or (first targs) (fresh))))
    (flet ((fn (params ret emit) (make-bm nil params ret emit)))
      (string-case head
        ("mpsc"
         (string-case last
           ("channel" (fn nil (channel-ends 'sender inner) (lambda () '(channel-pair))))
           ("sync_channel" (fn (list :usize) (channel-ends 'sync-sender inner)
                               (lambda (bound) `(channel-pair ,bound))))))
        (("Sender" "SyncSender")
         (string-case last
           ("clone" (let ((ty (list :std (if (equal head "Sender") 'sender 'sync-sender) inner)))
                      (fn (list (list :ref nil ty)) ty (lambda (sender) `(sender-clone ,sender)))))))
        ("Mutex"
         (string-case last
           (("new" "from") (fn (list inner) (list :std 'mutex inner)
                               (lambda (value) `(make-lock-cell ,value))))))
        ("RwLock"
         (string-case last
           (("new" "from") (fn (list inner) (list :std 'rw-lock inner)
                               (lambda (value) `(make-lock-cell ,value))))))
        ("Condvar"
         (string-case last
           ("new" (fn nil :condvar (lambda () '(make-condvar))))))
        ("Barrier"
         (string-case last
           ("new" (fn (list :usize) :barrier (lambda (size) `(make-barrier ,size))))))))))

(defun sync-method (ty name)
  "The methods of a Condvar, of a Barrier, and of what waiting on one gives."
  (ecase ty
    (:condvar
     (let* ((inner (fresh))
            (guard (list :std 'mutex-guard inner)))
       (string-case name
         ("wait" (builtin :ref (list guard) (lock-result-type guard) (condvar guard)
                   `(values (condvar-wait ,condvar ,guard))))
         ("wait_timeout" (rt :ref (list guard :duration)
                             (lock-result-type (list :tuple guard :wait-timeout-result))
                             'condvar-wait-timeout))
         ("wait_while" (builtin :ref (list guard (list :fn (list (list :ref t inner)) :bool))
                           (lock-result-type guard)
                           (condvar guard condition)
                         `(condvar-wait-while ,condvar ,guard ,condition
                                              ,(not (container-type-p inner)))))
         ("notify_one" (builtin :ref nil :unit (condvar) `(condvar-notify ,condvar nil)))
         ("notify_all" (builtin :ref nil :unit (condvar) `(condvar-notify ,condvar t))))))
    (:wait-timeout-result
     (string-case name
       ("timed_out" (builtin :ref nil :bool (result) result))))
    (:barrier
     (string-case name
       ("wait" (rt :ref nil :barrier-wait-result 'barrier-wait))))
    (:barrier-wait-result
     (string-case name
       ("is_leader" (builtin :ref nil :bool (result) result))))))

;;; ------------------------------------------------------------------
;;; std::sync::mpsc. `Sender<T>` is (:std sender T), `SyncSender<T>` (:std
;;; sync-sender T) and `Receiver<T>` (:std receiver T). What `send` gives
;;; when it fails is (:std send-error T), and `try_send`, (:std try-send-error
;;; T): they are shown, and no more can be done with them here. TryRecvError
;;; and RecvTimeoutError are enums like any other (types.lisp).

(defun sender-method (ty name)
  (let ((inner (third ty)))
    (string-case name
      ("send" (rt :ref (list inner) (list :result :unit (list :std 'send-error inner)) 'channel-send))
      ("try_send" (and (eq (second ty) 'sync-sender)
                       (builtin :ref (list inner)
                           (list :result :unit (list :std 'try-send-error inner))
                           (sender value)
                         `(channel-send ,sender ,value nil))))
      ("clone" (rt :ref nil ty 'sender-clone)))))

(defun receiver-method (ty name)
  (let ((inner (third ty)))
    (string-case name
      ("recv" (rt :ref nil (list :result inner :recv-error) 'receiver-recv))
      ("try_recv" (rt :ref nil (list :result inner (list :adt 'try-recv-error)) 'receiver-try-recv))
      ("recv_timeout" (rt :ref (list :duration) (list :result inner (list :adt 'recv-timeout-error))
                          'receiver-recv-timeout))
      ("iter" (rt :ref nil (list :iter inner) 'receiver-iter))
      ("try_iter" (builtin :ref nil (list :iter inner) (receiver) `(receiver-iter ,receiver nil)))
      ("into_iter" (rt :value nil (list :iter inner) 'receiver-iter)))))

;;; ------------------------------------------------------------------
;;; std::sync::atomic. `AtomicUsize` is the keyword :atomic-usize, and so
;;; with the others: *ATOMIC-TYPES* (types.lisp) says what each holds. The
;;; Ordering that every operation is given is an enum like any other, which
;;; nothing here looks at.

(defun atomic-function (segs)
  "The associated function of an atomic type that the path SEGS names."
  (let* ((n (length segs))
         (last (car (last segs)))
         (ty (and (> n 1) (opaque-type-named (nth (- n 2) segs))))
         (inner (cdr (assoc ty *atomic-types*))))
    (when inner
      (string-case last
        ("new" (make-bm nil (list inner) ty (lambda (value) `(make-atomic ,value))))
        ("default" (make-bm nil nil ty
                            (lambda () `(make-atomic ,(if (eq inner :bool) nil 0)))))))))

(defun atomic-method (ty name)
  (let* ((inner (cdr (assoc ty *atomic-types*)))
         (order (list :adt 'atomic-ordering))
         (flag (eq inner :bool)))
    (labels ((kept (form)               ; within what the type holds: these go round
               (cond (flag form)
                     ((int-signed-p inner) `(wrap-signed ,(int-bits inner) ,form))
                     (t `(ldb (byte ,(int-bits inner) 0) ,form))))
             (fetch (new)               ; NEW makes a form of the forms for what is there and the argument
               (builtin :ref (list inner order) inner (atomic value order)
                 (declare (ignore order))
                 `(let ((value ,value))
                    (atomic-change (old ,atomic) ,(funcall new 'old 'value)))))
             (exchange ()
               (builtin :ref (list inner inner order order) (list :result inner inner)
                   (atomic current new success failure)
                 (declare (ignore success failure))
                 `(atomic-compare-exchange ,atomic ,current ,new))))
      (or (string-case name
            ("load" (builtin :ref (list order) inner (atomic order)
                      (declare (ignore order))
                      `(atomic-value ,atomic)))
            ("store" (builtin :ref (list inner order) :unit (atomic value order)
                       (declare (ignore order))
                       `(atomic-store ,atomic ,value)))
            ("swap" (builtin :ref (list inner order) inner (atomic value order)
                      (declare (ignore order))
                      `(atomic-swap ,atomic ,value)))
            (("compare_exchange" "compare_exchange_weak") (exchange))
            ("fetch_update"
             (builtin :ref (list order order (list :fn (list inner) (list :option inner)))
                 (list :result inner inner)
                 (atomic success failure change)
               (declare (ignore success failure))
               `(atomic-fetch-update ,atomic ,change)))
            ("into_inner" (rt :value nil inner 'atomic-value))
            ("get_mut" (builtin :mut nil (list :ref t inner) (atomic)
                         `(let ((atomic ,atomic)) (locative (atomic-value atomic))))))
          (if flag
              (string-case name
                ("fetch_and" (fetch (lambda (old value) `(and ,old ,value))))
                ("fetch_or" (fetch (lambda (old value) `(or ,old ,value))))
                ("fetch_xor" (fetch (lambda (old value) `(not (eq (not ,old) (not ,value))))))
                ("fetch_nand" (fetch (lambda (old value) `(not (and ,old ,value)))))
                ("fetch_not" (builtin :ref (list order) inner (atomic order)
                               (declare (ignore order))
                               `(atomic-change (old ,atomic) (not old)))))
              (string-case name
                ("fetch_add" (fetch (lambda (old value) (kept `(+ ,old ,value)))))
                ("fetch_sub" (fetch (lambda (old value) (kept `(- ,old ,value)))))
                ("fetch_max" (fetch (lambda (old value) `(max ,old ,value))))
                ("fetch_min" (fetch (lambda (old value) `(min ,old ,value))))
                ("fetch_and" (fetch (lambda (old value) (kept `(logand ,old ,value)))))
                ("fetch_or" (fetch (lambda (old value) (kept `(logior ,old ,value)))))
                ("fetch_xor" (fetch (lambda (old value) (kept `(logxor ,old ,value)))))
                ("fetch_nand" (fetch (lambda (old value) (kept `(lognand ,old ,value)))))))))))

;;; {:?} shows an atomic as what it holds.
(dolist (entry *atomic-types*)
  (let ((inner (cdr entry)))
    (setf (get (car entry) 'debug-writer)
          (lambda (atomic stream indent)
            (write-debug (atomic-value atomic) inner stream indent)))))
