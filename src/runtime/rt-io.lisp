;;;; rt-io.lisp -- std::io and std::fs at run time
;;;;
;;;; A File is a Lisp stream: an fd-stream on the descriptor that open(2)
;;;; gave, which takes characters and bytes alike. io::stdin() is whatever
;;;; *STANDARD-INPUT* is, io::stdout() *STANDARD-OUTPUT*. So Lisp can hand
;;;; Rust any stream of its own to read or write, and can FORMAT to a File
;;;; that Rust opened.
;;;;
;;;; Rust reads and writes bytes, and text is those bytes taken as UTF-8.
;;;; That is done here rather than left to the stream, so that a line that is
;;;; not UTF-8 is an error, and is still read past, as in Rust. A Lisp stream
;;;; that only gives characters (a string stream, or SLIME's) has them turned
;;;; into bytes on the way.
;;;;
;;;; A File is never buffered on the way out: what is written is written. It
;;;; is shut when its owner is done with it, as a Rust value is dropped: see
;;;; SHUT-FILE. One that nobody was seen to drop -- Lisp was given it, or an
;;;; iterator over its lines took it and was left unfinished -- is shut by
;;;; the garbage collector, some time after the program lets go of it.
;;;;
;;;; Every function that Rust code calls returns an io::Result. Inside, a
;;;; failure is the condition IO-FAILURE; IO-RESULT turns it into an Err.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; io::ErrorKind, and what the system's error numbers are taken to mean

(defparameter *error-kinds*
  '((:not-found "NotFound" "entity not found")
    (:permission-denied "PermissionDenied" "permission denied")
    (:connection-refused "ConnectionRefused" "connection refused")
    (:connection-reset "ConnectionReset" "connection reset")
    (:host-unreachable "HostUnreachable" "host unreachable")
    (:network-unreachable "NetworkUnreachable" "network unreachable")
    (:connection-aborted "ConnectionAborted" "connection aborted")
    (:not-connected "NotConnected" "not connected")
    (:addr-in-use "AddrInUse" "address in use")
    (:addr-not-available "AddrNotAvailable" "address not available")
    (:network-down "NetworkDown" "network down")
    (:broken-pipe "BrokenPipe" "broken pipe")
    (:already-exists "AlreadyExists" "entity already exists")
    (:would-block "WouldBlock" "operation would block")
    (:not-a-directory "NotADirectory" "not a directory")
    (:is-a-directory "IsADirectory" "is a directory")
    (:directory-not-empty "DirectoryNotEmpty" "directory not empty")
    (:read-only-filesystem "ReadOnlyFilesystem" "read-only filesystem or storage medium")
    (:filesystem-loop "FilesystemLoop" "filesystem loop or indirection limit (e.g. symlink loop)")
    (:stale-network-file-handle "StaleNetworkFileHandle" "stale network file handle")
    (:invalid-input "InvalidInput" "invalid input parameter")
    (:invalid-data "InvalidData" "invalid data")
    (:timed-out "TimedOut" "timed out")
    (:write-zero "WriteZero" "write zero")
    (:storage-full "StorageFull" "no storage space")
    (:not-seekable "NotSeekable" "seek on unseekable file")
    (:quota-exceeded "QuotaExceeded" "quota exceeded")
    (:file-too-large "FileTooLarge" "file too large")
    (:resource-busy "ResourceBusy" "resource busy")
    (:executable-file-busy "ExecutableFileBusy" "executable file busy")
    (:deadlock "Deadlock" "deadlock")
    (:crosses-devices "CrossesDevices" "cross-device link or rename")
    (:too-many-links "TooManyLinks" "too many links")
    (:invalid-filename "InvalidFilename" "invalid filename")
    (:argument-list-too-long "ArgumentListTooLong" "argument list too long")
    (:interrupted "Interrupted" "operation interrupted")
    (:unsupported "Unsupported" "unsupported")
    (:unexpected-eof "UnexpectedEof" "unexpected end of file")
    (:out-of-memory "OutOfMemory" "out of memory")
    (:in-progress "InProgress" "in progress")
    (:too-many-open-files "TooManyOpenFiles" "too many open files")
    (:input-output-error "InputOutputError" "input/output error")
    (:other "Other" "other error")
    (:uncategorized "Uncategorized" "uncategorized error"))
  "The variants of io::ErrorKind, in Rust's order: keyword, name, and what
`{}` prints for it. types.lisp makes the enum of them.")

(defun errno-named (name)
  "The number that this system has for the error NAME, or NIL: every system
numbers them its own way, and sb-posix was built knowing how this one does."
  (let ((symbol (find-symbol name :sb-posix)))
    (cond ((and symbol (boundp symbol)) (symbol-value symbol))
          ;; (the one that sb-posix lacks; Linux has it under another name)
          #+darwin ((string= name "ENOTSUP") 45))))

(defparameter *errno-kinds*
  (loop for (kind . names) in
        '((:permission-denied "EPERM" "EACCES") (:not-found "ENOENT") (:interrupted "EINTR")
          (:input-output-error "EIO") (:argument-list-too-long "E2BIG") (:deadlock "EDEADLK")
          (:out-of-memory "ENOMEM") (:resource-busy "EBUSY") (:already-exists "EEXIST")
          (:crosses-devices "EXDEV") (:not-a-directory "ENOTDIR") (:is-a-directory "EISDIR")
          (:invalid-input "EINVAL") (:too-many-open-files "ENFILE" "EMFILE")
          (:executable-file-busy "ETXTBSY") (:file-too-large "EFBIG") (:storage-full "ENOSPC")
          (:not-seekable "ESPIPE") (:read-only-filesystem "EROFS") (:too-many-links "EMLINK")
          (:broken-pipe "EPIPE") (:would-block "EAGAIN" "EWOULDBLOCK")
          (:in-progress "EINPROGRESS") (:addr-in-use "EADDRINUSE")
          (:addr-not-available "EADDRNOTAVAIL") (:network-down "ENETDOWN")
          (:network-unreachable "ENETUNREACH") (:connection-aborted "ECONNABORTED")
          (:connection-reset "ECONNRESET") (:not-connected "ENOTCONN") (:timed-out "ETIMEDOUT")
          (:connection-refused "ECONNREFUSED") (:filesystem-loop "ELOOP")
          (:invalid-filename "ENAMETOOLONG") (:host-unreachable "EHOSTUNREACH")
          (:directory-not-empty "ENOTEMPTY") (:quota-exceeded "EDQUOT")
          (:stale-network-file-handle "ESTALE") (:unsupported "ENOSYS" "EOPNOTSUPP" "ENOTSUP"))
        nconc (loop for name in names
                    for number = (errno-named name)
                    when number collect (cons number kind)))
  "Error number -> ErrorKind, as rustc's own programs report it on macOS. Any
other number is :UNCATEGORIZED.")

(deftype error-kind () `(member ,@(mapcar #'first *error-kinds*)))

(defun error-kind-name (kind) (second (assoc kind *error-kinds*)))
(defun error-kind-text (kind) (third (assoc kind *error-kinds*)))

(defun error-kind-display (kind formatter)
  "`impl Display for ErrorKind`: found through the registry, as one of yours is."
  (write-string (error-kind-text kind) (formatter-stream formatter))
  (ok nil))

(setf (getf (get 'error-kind 'rust-impls) :display) 'error-kind-display)

;;; ------------------------------------------------------------------
;;; io::Error

(defstruct (io-error (:constructor make-io-error (repr kind &optional code payload)) (:copier nil))
  repr                                  ; :os, from the system; :kind, a kind and no more;
                                        ; :message, one of the library's own; :custom, made
                                        ; by the program with Error::new
  kind                                  ; a keyword of *ERROR-KINDS*
  code                                  ; :os -- the error number
  payload)                              ; :message -- the text; :custom -- a string, or the
                                        ; error it was made from, as a `dyn Error`

(defun os-error (code)
  "The io::Error for the system's error number CODE."
  (make-io-error :os (or (cdr (assoc code *errno-kinds*)) :uncategorized) code))

(defun library-error (kind message)
  "An io::Error such as the standard library makes for itself."
  (make-io-error :message kind nil message))

(defun io-error-custom (kind payload)
  "io::Error::new(kind, payload)"
  (make-io-error :custom kind nil (if (stringp payload) (own-text payload) payload)))

(defun io-error-of-kind (kind) (make-io-error :kind kind))

(defun io-error-of-reserve (e)
  "`impl From<TryReserveError> for io::Error`: that there is no room is all it says."
  (declare (ignore e))
  (io-error-of-kind :out-of-memory))

(defun io-error-inner (e)
  "get_ref, get_mut and into_inner of the io::Error E: what the program made it
of, as a `dyn Error`. A text that it was made of is one as well."
  (let ((payload (io-error-payload e)))
    (cond ((not (eq (io-error-repr e) :custom)) :none)
          ((stringp payload) (some (make-dyn-box :string payload t)))
          (t (some payload)))))

(defun io-error-downcast (e type)
  "io::Error::downcast: what E was made of, if that is of TYPE; or E."
  (let ((found (if (eq (io-error-repr e) :custom)
                   (dyn-downcast-box (io-error-payload e) type)
                   nil)))
    (if (ok-p found) found (err e))))

(defun io-error-raw-os-error (e)
  (if (eq (io-error-repr e) :os) (some (io-error-code e)) :none))

(defun io-error-text (e)
  "What `{}` prints for the io::Error E."
  (ecase (io-error-repr e)
    (:os (format nil "~A (os error ~D)" (sb-int:strerror (io-error-code e)) (io-error-code e)))
    (:kind (error-kind-text (io-error-kind e)))
    (:message (io-error-payload e))
    (:custom (let ((payload (io-error-payload e)))
               (if (stringp payload) payload (display-string payload '(:dyn nil nil)))))))

(defun write-io-error (e stream indent)
  "What `{:?}` prints for the io::Error E."
  (flet ((plain (text)
           (lambda (stream indent) (declare (ignore indent)) (write-string text stream)))
         (quoted (text)
           (lambda (stream indent) (declare (ignore indent)) (write-quoted text stream))))
    (let ((kind (cons "kind" (plain (error-kind-name (io-error-kind e)))))
          (payload (io-error-payload e)))
      (ecase (io-error-repr e)
        (:os (write-items stream indent "Os" "}"
                          (list (cons "code" (plain (format nil "~D" (io-error-code e))))
                                kind
                                (cons "message" (quoted (sb-int:strerror (io-error-code e)))))
                          :braces t))
        (:kind (write-items stream indent "Kind(" ")" (list (cons nil (cdr kind)))))
        (:message (write-items stream indent "Error" "}"
                               (list kind (cons "message" (quoted payload)))
                               :braces t))
        (:custom (write-items stream indent "Custom" "}"
                              (list kind
                                    (cons "error"
                                          (if (stringp payload)
                                              (quoted payload)
                                              (lambda (stream indent)
                                                (write-debug payload '(:dyn nil nil) stream indent)))))
                              :braces t))))))

(defmethod print-object ((e io-error) stream)
  (if (or *print-escape* *print-readably*)
      (print-unreadable-object (e stream)
        (write-string "io::Error " stream)
        (write-io-error e stream nil))
      (write-string (io-error-text e) stream)))

(setf (get :io-error 'debug-writer) 'write-io-error
      (get :io-error 'display-text) 'io-error-text)

;;; ------------------------------------------------------------------
;;; Failing

(define-condition io-failure (error)
  ((error :initarg :error :reader io-failure-error))
  (:report (lambda (condition stream)
             (write-string (io-error-text (io-failure-error condition)) stream)))
  (:documentation "Something of std::io or std::fs could not be done: ERROR is the io::Error."))

(defun io-fail (error) (error 'io-failure :error error))
(defun os-fail (&optional (code (sb-alien:get-errno))) (io-fail (os-error code)))

(defun stream-io-error (condition)
  "The io::Error for what a Lisp stream signalled."
  (typecase condition
    (end-of-file (library-error :unexpected-eof "failed to fill whole buffer"))
    (sb-int:stream-decoding-error
     (library-error :invalid-data "stream did not contain valid UTF-8"))
    ;; (Rust's writers take bytes, and know no such failure: in Lisp's words, then)
    (sb-int:stream-encoding-error (io-error-custom :invalid-data (princ-to-string condition)))
    (sb-int:closed-stream-error (os-error sb-unix:ebadf))
    (t (let ((code (sb-alien:get-errno)) (text (princ-to-string condition)))
         ;; the stream gives the system's message, and not its number
         (if (and (plusp code) (search (sb-int:strerror code) text))
             (os-error code)
             (io-error-custom :other text))))))

(defmacro io-result (&body body)
  "The value of BODY as an io::Result: Ok of it, or Err of what went wrong."
  `(handler-case (ok (progn ,@body))
     (io-failure (failure) (err (io-failure-error failure)))
     (stream-error (condition) (err (stream-io-error condition)))))

;;; ------------------------------------------------------------------
;;; Bytes and text. A Rust [u8] is a Lisp vector of small integers; the
;;; system wants them packed, as OCTETS.

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defun octets-of (bytes &optional (start 0) (end (length bytes)))
  "The Rust bytes BYTES, from START to END, as OCTETS of their own."
  (let ((octets (make-array (- end start) :element-type '(unsigned-byte 8))))
    (sb-kernel:with-array-data ((data bytes) (from start) (to end))
      (if (simple-vector-p data)
          ;; (REPLACE asks of each element what kind of array it goes into)
          (loop for i of-type (mod #.array-dimension-limit) from from below to
                for at of-type (mod #.array-dimension-limit) from 0
                do (setf (aref octets at) (the (unsigned-byte 8) (svref data i))))
          (replace octets data :start2 from :end2 to)))
    octets))

(defun utf8-octets (string)
  (sb-ext:string-to-octets string :external-format :utf-8))

(defun utf8-length (string)
  (loop for c across string sum (char-width c)))

(defun utf8-decode (octets)
  "The text that OCTETS are in UTF-8; or what UTF8-EXAMINE says of them, where
they are not. SBCL and Rust have one mind about what is UTF-8, but SBCL does
not say how far it was right."
  (or (and (typep octets '(simple-array (unsigned-byte 8) (*)))
           (handler-case (sb-ext:octets-to-string octets :external-format :utf-8)
             (sb-int:character-decoding-error () nil)))
      (utf8-examine octets)))

(defun utf8-examine (octets &optional (start 0) (end (length octets)))
  "The text that OCTETS, from START to END, are in UTF-8. Where they are not
UTF-8, as Rust judges it: (values nil where length), LENGTH being how many
bytes are wrong there, or NIL if the text simply stops in the middle of a
character."
  (let ((out (make-string (- end start))) (n 0) (i start))
    (flet ((bad (length) (return-from utf8-examine (values nil i length))))
      (loop while (< i end)
            do (let ((lead (aref octets i)))
                 (if (< lead #x80)
                     (setf (char out n) (code-char lead)
                           n (1+ n)
                           i (1+ i))
                     ;; how many bytes follow, and what the first of them may
                     ;; be: no overlong forms, no surrogates, nothing past U+10FFFF
                     (multiple-value-bind (more low high)
                         (cond ((<= #xC2 lead #xDF) (values 1 #x80 #xBF))
                               ((= lead #xE0) (values 2 #xA0 #xBF))
                               ((= lead #xED) (values 2 #x80 #x9F))
                               ((<= #xE1 lead #xEF) (values 2 #x80 #xBF))
                               ((= lead #xF0) (values 3 #x90 #xBF))
                               ((<= #xF1 lead #xF3) (values 3 #x80 #xBF))
                               ((= lead #xF4) (values 3 #x80 #x8F))
                               (t (bad 1)))
                       (let ((code (logand lead (ash #xFF (- (+ more 2))))))
                         (loop for k from 1 to more
                               do (when (>= (+ i k) end) (bad nil))
                                  (let ((byte (aref octets (+ i k))))
                                    (unless (<= (if (= k 1) low #x80) byte (if (= k 1) high #xBF))
                                      (bad k))
                                    (setf code (logior (ash code 6) (logand byte #x3F)))))
                         (setf (char out n) (code-char code)
                               n (1+ n)
                               i (+ i more 1)))))))
      (values (if (= n (length out)) out (subseq out 0 n)) end nil))))

(defun utf8-text (octets)
  "The text that OCTETS are, which read_to_string and read_line insist on."
  (or (utf8-decode octets)
      (io-fail (library-error :invalid-data "stream did not contain valid UTF-8"))))

(defun utf8-lossy (octets &optional keep-tail)
  "The text of OCTETS, with U+FFFD for whatever in them is not UTF-8. With
KEEP-TAIL, a character that the end cuts short is not text yet: its bytes
are the second value."
  (let ((start 0) (end (length octets)) (pieces '()))
    (loop
      (multiple-value-bind (text where length) (utf8-examine octets start end)
        (when text
          (push text pieces)
          (return))
        (push (utf8-examine octets start where) pieces)
        (cond (length
               (push (string (code-char #xFFFD)) pieces)
               (setf start (+ where length)))
              (keep-tail
               (return-from utf8-lossy
                 (values (apply #'concatenate 'string (nreverse pieces)) (subseq octets where))))
              (t (push (string (code-char #xFFFD)) pieces)
                 (return)))))
    (values (apply #'concatenate 'string (nreverse pieces)) nil)))

;;; String::from_utf8 and str::from_utf8. A FromUtf8Error is a Utf8Error that
;;; has kept the bytes.

(defstruct (utf8-error (:constructor make-utf8-error (valid-up-to error-len &optional bytes))
                       (:copier nil))
  valid-up-to                           ; how many bytes are good text
  error-len                             ; how many after them are wrong; NIL if they just stop
  bytes)

(defun string-from-utf8 (vec)
  "String::from_utf8: VEC, a Vec<u8>, as the String it is in UTF-8."
  (multiple-value-bind (text where length) (utf8-decode (octets-of vec))
    (if text
        (ok (to-string text))
        (err (make-utf8-error where length vec)))))

(defun str-from-utf8 (bytes)
  (multiple-value-bind (text where length) (utf8-decode (octets-of bytes))
    (if text
        (ok text)
        (err (make-utf8-error where length)))))

(defun string-from-utf8-lossy (bytes)
  "String::from_utf8_lossy => a Cow: lent where all of BYTES is text."
  (let* ((octets (octets-of bytes))
         (text (utf8-decode octets)))
    (if text
        (make-cow-borrowed text)
        (make-cow-owned (to-string (utf8-lossy octets))))))

(defun utf8-error-text (e)
  (if (utf8-error-error-len e)
      (format nil "invalid utf-8 sequence of ~D bytes from index ~D"
              (utf8-error-error-len e) (utf8-error-valid-up-to e))
      (format nil "incomplete utf-8 byte sequence from index ~D" (utf8-error-valid-up-to e))))

(defun write-utf8-error (e stream indent)
  (write-items stream indent "Utf8Error" "}"
               (list (cons "valid_up_to" (lambda (stream indent)
                                           (declare (ignore indent))
                                           (format stream "~D" (utf8-error-valid-up-to e))))
                     (cons "error_len" (lambda (stream indent)
                                         (write-debug (option-of (utf8-error-error-len e))
                                                      '(:option :usize) stream indent))))
               :braces t))

(setf (get :utf8-error 'display-text) 'utf8-error-text
      (get :from-utf8-error 'display-text) 'utf8-error-text
      (get :utf8-error 'debug-writer) 'write-utf8-error
      (get :from-utf8-error 'debug-writer)
      (lambda (e stream indent)
        (write-items stream indent "FromUtf8Error" "}"
                     (list (cons "bytes" (lambda (stream indent)
                                           (write-debug (utf8-error-bytes e) '(:vec :u8)
                                                        stream indent)))
                           (cons "error" (lambda (stream indent)
                                           (write-utf8-error e stream indent))))
                     :braces t)))

;;; ------------------------------------------------------------------
;;; The system's calls. sb-unix has most, and sb-posix the rest.

(defun native-path (path)
  "The text of PATH -- a Path, a str, a Lisp pathname -- as the system takes it.
One that is not all Unicode is no file's name here: macOS says so of each, and
of Linux, where one can be, docs/known-gaps.md does."
  (let ((text (os-text path)))
    (when (find (code-char 0) text)
      (io-fail (library-error :invalid-input "file name contained an unexpected NUL byte")))
    (when (strange-text-p text)
      (io-fail (os-error sb-posix:eilseq)))
    (coerce text 'simple-string)))

(defmacro posix-call (form)
  "The value of FORM, which calls a function of sb-posix's."
  `(handler-case ,form
     (sb-posix:syscall-error (failure) (os-fail (sb-posix:syscall-errno failure)))))

(defmacro unix-call ((function &rest arguments))
  "Call FUNCTION of sb-unix, which returns NIL and an error number when it fails."
  (let ((values (gensym "VALUES")))
    `(let ((,values (multiple-value-list (,function ,@arguments))))
       (unless (first ,values) (os-fail (second ,values)))
       (values-list ,values))))

(defun collect-lost-files ()
  "Close the Files that the program has let go of: the garbage collector
finds them, and their finalizers close them."
  (sb-ext:gc :full t)
  (sb-impl::run-pending-finalizers))

(defun open-fd (path flags &optional (mode #o666))
  "open(2): a file descriptor for PATH."
  (let ((text (native-path path)) (collected nil))
    (loop
      (multiple-value-bind (fd errno) (sb-unix:unix-open text flags mode)
        (cond (fd (return fd))
              ((= errno sb-unix:eintr))
              ((and (member errno (list sb-posix:emfile sb-posix:enfile)) (not collected))
               ;; too many open: some of them may only be waiting to be collected
               (setf collected t)
               (collect-lost-files))
              (t (os-fail errno)))))))

(defmacro with-fd ((fd path flags &optional (mode #o666)) &body body)
  `(let ((,fd (open-fd ,path ,flags ,mode)))
     (unwind-protect (progn ,@body)
       (sb-unix:unix-close ,fd))))

(defun joined-octets (chunks)
  "The vectors of bytes CHUNKS, end to end, as OCTETS."
  (let ((all (make-array (reduce #'+ chunks :key #'length) :element-type '(unsigned-byte 8)))
        (at 0))
    (dolist (chunk chunks all)
      (replace all chunk :start1 at)
      (incf at (length chunk)))))

(defun read-fd (fd)
  "All that the descriptor FD has left to read, as OCTETS."
  (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8)))
        (chunks '()))
    (loop
      (multiple-value-bind (n errno)
          (sb-sys:with-pinned-objects (buffer)
            (sb-unix:unix-read fd (sb-sys:vector-sap buffer) (length buffer)))
        (cond ((null n) (unless (= errno sb-unix:eintr) (os-fail errno)))
              ((zerop n) (return))
              (t (push (subseq buffer 0 n) chunks)))))
    (joined-octets (nreverse chunks))))

(defun write-fd (fd octets)
  "Write all of OCTETS to the descriptor FD."
  (let ((at 0) (end (length octets)))
    (loop while (< at end)
          do (multiple-value-bind (n errno) (sb-unix:unix-write fd octets at (- end at))
               (cond ((null n) (unless (= errno sb-unix:eintr) (os-fail errno)))
                     ((zerop n) (io-fail (library-error :write-zero "failed to write whole buffer")))
                     (t (incf at n)))))))

;;; ------------------------------------------------------------------
;;; fs::Metadata and fs::FileType. A FileType is the bits of the mode that
;;; say what kind of thing a file is, which makes it Copy.

(defstruct (fs-meta (:constructor make-fs-meta (dev ino mode nlink uid gid rdev size
                                                accessed modified changed blksize blocks created))
                    (:copier nil))
  dev ino mode nlink uid gid rdev size
  accessed modified changed             ; each a SystemTime: see rt-time.lisp
  blksize blocks
  created)                              ; a SystemTime, or NIL where the system does not say

;;; SBCL's `stat` gives the times in whole seconds, and Rust's are to the
;;; nanosecond: what was written just now would be older than a clock that was
;;; read before it. So where the layout of the system's own record is known, the
;;; system is asked; anywhere else it is SBCL.

#+(and darwin 64-bit)
(progn
  (defconstant +stat-size+ 144)
  (defun read-stat (sap)
    "The Metadata in a `struct stat` of macOS's that is at SAP."
    (flet ((u16 (at) (sb-sys:sap-ref-16 sap at))
           (u32 (at) (sb-sys:sap-ref-32 sap at))
           (s32 (at) (sb-sys:signed-sap-ref-32 sap at))
           ;; (signed here, as that of /dev is, and a u64 to Rust)
           (device (at) (ldb (byte 64 0) (sb-sys:signed-sap-ref-32 sap at)))
           (s64 (at) (sb-sys:signed-sap-ref-64 sap at))
           (moment (at) (+ (* 1000000000 (sb-sys:signed-sap-ref-64 sap at))
                           (sb-sys:signed-sap-ref-64 sap (+ at 8)))))
      (make-fs-meta (device 0) (sb-sys:sap-ref-64 sap 8) (u16 4) (u16 6) (u32 16) (u32 20) (device 24)
                    (s64 96) (moment 32) (moment 48) (moment 64) (s32 112) (s64 104) (moment 80)))))

;; (`stat` is laid out another way for each processor there; `statx` is not, and it is the
;; one that knows when a file was made)
#+linux
(progn
  (defconstant +statx-size+ 256)
  (defun read-statx (sap)
    "The Metadata in a `struct statx` of Linux's that is at SAP."
    (flet ((u16 (at) (sb-sys:sap-ref-16 sap at))
           (u32 (at) (sb-sys:sap-ref-32 sap at))
           (u64 (at) (sb-sys:sap-ref-64 sap at))
           ;; (the two halves of its number, put together as the C library has them)
           (device (at) (let ((major (sb-sys:sap-ref-32 sap at)) (minor (sb-sys:sap-ref-32 sap (+ at 4))))
                          (logior (ash (ldb (byte 20 12) major) 44) (ash (ldb (byte 12 0) major) 8)
                                  (ash (ldb (byte 24 8) minor) 20) (ldb (byte 8 0) minor))))
           (moment (at) (+ (* 1000000000 (sb-sys:signed-sap-ref-64 sap at))
                           (sb-sys:sap-ref-32 sap (+ at 8)))))
      (make-fs-meta (device 136) (u64 32) (u16 28) (u32 16) (u32 20) (u32 24) (device 128)
                    (u64 40) (moment 64) (moment 112) (moment 96) (u32 4) (u64 48)
                    ;; (which of the facts there are)
                    (and (logtest #x800 (u32 0)) (moment 80))))))

(defun stat-meta (how subject)
  "The Metadata that the system has of SUBJECT. HOW is :STAT, or :LSTAT where a
link is not followed, of a path; or :FSTAT, of a descriptor."
  #+(and darwin 64-bit)
  (let ((buffer (make-array +stat-size+ :element-type '(unsigned-byte 8))))
    (sb-sys:with-pinned-objects (buffer)
      (let ((sap (sb-sys:vector-sap buffer)))
        (macrolet ((ask (name type)
                     `(sb-alien:alien-funcall
                       (sb-alien:extern-alien ,name (function sb-alien:int ,type
                                                              sb-sys:system-area-pointer))
                       subject sap)))
          (when (minusp (ecase how
                          (:stat (ask "stat" sb-alien:c-string))
                          (:lstat (ask "lstat" sb-alien:c-string))
                          (:fstat (ask "fstat" sb-alien:int))))
            (os-fail (sb-alien:get-errno))))
        (read-stat sap))))
  #+linux
  (let ((buffer (make-array +statx-size+ :element-type '(unsigned-byte 8))))
    (sb-sys:with-pinned-objects (buffer)
      (let ((sap (sb-sys:vector-sap buffer)))
        (flet ((ask (directory path flags)
                 (sb-alien:alien-funcall
                  (sb-alien:extern-alien "statx" (function sb-alien:int sb-alien:int sb-alien:c-string
                                                           sb-alien:int sb-alien:unsigned-int
                                                           sb-sys:system-area-pointer))
                  directory path flags #xfff sap)))
          ;; (-100 is for a path from the current directory. The flags are not to follow a
          ;; link, and to take the descriptor itself where the path is empty)
          (when (minusp (ecase how
                          (:stat (ask -100 subject 0))
                          (:lstat (ask -100 subject #x100))
                          (:fstat (ask subject "" #x1000))))
            (os-fail (sb-alien:get-errno))))
        (read-statx sap))))
  #-(or (and darwin 64-bit) linux)
  (multiple-value-bind (ok dev ino mode nlink uid gid rdev size atime mtime ctime blksize blocks)
      (funcall (ecase how
                 (:stat #'sb-unix:unix-stat)
                 (:lstat #'sb-unix:unix-lstat)
                 (:fstat #'sb-unix:unix-fstat))
               subject)
    (unless ok (os-fail dev))           ; the second value is then the error number
    (flet ((moment (seconds) (* 1000000000 seconds)))
      (make-fs-meta dev ino mode nlink uid gid rdev size
                    (moment atime) (moment mtime) (moment ctime) blksize blocks nil))))

(defun fs-meta-when (meta which)
  "Metadata::modified and the like: the time that WHICH reads of META, as an
io::Result."
  (let ((time (funcall (the function which) meta)))
    (if time
        (ok time)
        (err (io-error-custom :unsupported
                              #+linux "creation time is not available for the filesystem"
                              #-linux "creation time is not available on this platform currently")))))

(defun seconds-of (time) (values (floor time 1000000000)))
(defun nanos-of (time) (nth-value 1 (floor time 1000000000)))

(defun path-meta (path &optional follow)
  "Metadata for PATH; of what a symbolic link leads to, with FOLLOW."
  (stat-meta (if follow :stat :lstat) (native-path path)))

(defun fs-meta-file-type (meta) (logand (fs-meta-mode meta) sb-unix:s-ifmt))
(defun file-type-file-p (type) (= type sb-unix:s-ifreg))
(defun file-type-dir-p (type) (= type sb-unix:s-ifdir))
(defun file-type-symlink-p (type) (= type sb-unix:s-iflnk))

(defun file-type-of-p (type kind)
  "Is TYPE the FileType of a KIND, which Rust has for Unix alone?"
  (= type (ecase kind
            (:fifo sb-posix:s-ififo)
            (:socket sb-posix:s-ifsock)
            (:char-device sb-posix:s-ifchr)
            (:block-device sb-posix:s-ifblk))))

(defun path-type-p (path test &optional (follow t))
  "Path::is_file and the like: false when nothing can be found out."
  (handler-case (funcall test (fs-meta-file-type (path-meta path follow)))
    (io-failure () nil)))

(defun path-exists-p (path)
  (handler-case (progn (path-meta path t) t)
    (io-failure () nil)))

(defun write-file-type (type stream indent)
  (flet ((flag (label value)
           (cons label (lambda (stream indent)
                         (declare (ignore indent))
                         (write-string (if value "true" "false") stream)))))
    (write-items stream indent "FileType" "}"
                 (list (flag "is_file" (file-type-file-p type))
                       (flag "is_dir" (file-type-dir-p type))
                       (flag "is_symlink" (file-type-symlink-p type)))
                 :braces t :more t)))

(setf (get :file-type 'debug-writer) 'write-file-type)
(setf (get :metadata 'debug-writer)
      (lambda (meta stream indent)
        (declare (ignore indent))
        ;; (Rust goes on to the permissions and the times)
        (write-string "Metadata { file_type: " stream)
        (write-file-type (fs-meta-file-type meta) stream nil)
        (format stream ", len: ~D, .. }" (fs-meta-size meta))))

;;; ------------------------------------------------------------------
;;; Files

(defstruct (file-info (:constructor make-file-info (path access regular)) (:copier nil))
  path                                  ; as it was opened
  access                                ; 0, 1 or 2: read, write, or both
  regular                               ; true of a file on disk: not of a pipe, nor a terminal
  shared)                               ; true if another File has what it is open on too

(sb-ext:defglobal *files-shared* nil
  "Has any File been made a second one of, by TRY-CLONE or by its descriptor?")

(defvar *files* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "What is known of each File that Rust opened: stream -> FILE-INFO.")

(defun open-file (path flags)
  "A File on PATH, opened as FLAGS say."
  (let ((text (native-path path)))
    (file-on-fd (open-fd text flags) text (logand flags 3))))

(defun file-on-fd (fd path access)
  "A File that owns the descriptor FD. PATH is the text of what it was opened
by, or NIL if that was not here."
  (let ((stream (sb-sys:make-fd-stream fd :input t :output t :element-type :default
                                          :buffering :none :external-format :utf-8
                                          :auto-close t :name (format nil "file ~A" (or path fd)))))
    (setf (gethash stream *files*)
          (make-file-info path access
                          (file-type-file-p
                           (fs-meta-file-type (stat-meta :fstat fd)))))
    stream))

(defun opened-file-p (stream)
  "Is STREAM a File that Rust opened, and has not shut?"
  (and (gethash stream *files*) t))

(defun shut-file (file)
  "The owner of FILE, which Rust opened, is done with it: the system has its
descriptor back there and then, and whoever reads the other end of a pipe
is told of the end. A File that was shut already is left alone."
  (when (gethash file *files*)
    (remhash file *files*)
    (ignore-errors (close file)))
  nil)

(defun file-open (path) (io-result (open-file path sb-unix:o_rdonly)))

(defun file-create (path)
  (io-result (open-file path (logior sb-unix:o_wronly sb-unix:o_creat sb-unix:o_trunc))))

(defun file-create-new (path)
  (io-result (open-file path (logior sb-unix:o_rdwr sb-unix:o_creat sb-unix:o_excl))))

(defun file-fd (file)
  "The descriptor of FILE, for the calls that take one."
  (if (typep file 'sb-sys:fd-stream)
      (sb-sys:fd-stream-fd file)
      (io-fail (io-error-custom :unsupported
                                (format nil "~S is a Lisp stream with no file descriptor" file)))))

(defun file-metadata (file) (io-result (stat-meta :fstat (file-fd file))))

(defun file-set-len (file size)
  (io-result (posix-call (sb-posix:ftruncate (file-fd file) size))
             nil))

(defun file-sync (file)
  (io-result (finish-output file)
             (posix-call (sb-posix:fsync (file-fd file)))
             nil))

(setf (get :file 'debug-writer)
      (lambda (file stream indent)
        (let ((info (gethash file *files*)))
          (flet ((item (label text)
                   (cons label (lambda (stream indent)
                                 (declare (ignore indent))
                                 (write-string text stream)))))
            (if (and info (typep file 'sb-sys:fd-stream))
                (let ((access (file-info-access info))
                      (path (file-info-path info)))
                  (write-items stream indent "File" "}"
                               (append
                                (list (item "fd" (format nil "~D" (sb-sys:fd-stream-fd file))))
                                (and path
                                     (list (cons "path"
                                                 (lambda (stream indent)
                                                   (declare (ignore indent))
                                                   (write-quoted (or (sb-unix:unix-realpath path) path)
                                                                 stream)))))
                                (list (item "read" (if (= access 1) "false" "true"))
                                      (item "write" (if (= access 0) "false" "true"))))
                               :braces t))
                (format stream "File { stream: ~S }" (princ-to-string file)))))))

;;; fs::OpenOptions

(defstruct (open-options (:constructor make-open-options ()) (:copier nil))
  read write append truncate create create-new)

(defun open-options-flags (options)
  "What open(2) is to be told for OPTIONS, by Rust's rules for which of them
go together."
  (let ((read (open-options-read options)) (write (open-options-write options))
        (append (open-options-append options)) (truncate (open-options-truncate options))
        (create (open-options-create options)) (create-new (open-options-create-new options)))
    (flet ((senseless (message) (io-fail (io-error-custom :invalid-input message))))
      (let ((making (or truncate create create-new)))
        (logior
         ;; how the file will be used
         (cond (append (logior sb-unix:o_append (if read sb-unix:o_rdwr sb-unix:o_wronly)))
               ((and read write) sb-unix:o_rdwr)
               (write sb-unix:o_wronly)
               (read sb-unix:o_rdonly)
               (making (senseless "creating or truncating a file requires write or append access"))
               (t (senseless "must specify at least one of read, write, or append access")))
         ;; and whether it is made, or emptied, first
         (progn
           (cond (append
                  (when (and truncate (not create-new))
                    (senseless "append and truncate cannot both be enabled")))
                 ((and making (not write))
                  (senseless "creating or truncating a file requires write or append access")))
           (cond (create-new (logior sb-unix:o_creat sb-unix:o_excl))
                 ((and create truncate) (logior sb-unix:o_creat sb-unix:o_trunc))
                 (create sb-unix:o_creat)
                 (truncate sb-unix:o_trunc)
                 (t 0))))))))

(defun open-options-open (options path)
  (io-result (open-file path (open-options-flags options))))

(setf (get :open-options 'debug-writer)
      (lambda (options stream indent)
        (declare (ignore indent))
        (format stream "OpenOptions(OpenOptions { read: ~:[false~;true~], write: ~:[false~;true~], ~
                        append: ~:[false~;true~], truncate: ~:[false~;true~], ~
                        create: ~:[false~;true~], create_new: ~:[false~;true~], ~
                        custom_flags: 0, mode: 0o000666 })"
                (open-options-read options) (open-options-write options)
                (open-options-append options) (open-options-truncate options)
                (open-options-create options) (open-options-create-new options))))

;;; ------------------------------------------------------------------
;;; Lisp streams as Rust sees them: where bytes come from and go to

(defun settled-stream (stream input)
  "The stream that STREAM comes down to, for reading if INPUT and else for
writing: what *STANDARD-INPUT* is a synonym for, say."
  (loop
    (typecase stream
      (synonym-stream (setf stream (symbol-value (synonym-stream-symbol stream))))
      (two-way-stream (setf stream (if input
                                       (two-way-stream-input-stream stream)
                                       (two-way-stream-output-stream stream))))
      (t (return stream)))))

(defun stream-flavor (stream)
  "What the settled Lisp stream STREAM deals in: :BOTH, :CHARS or :BYTES."
  (cond ((and (typep stream 'sb-sys:fd-stream) (sb-impl::fd-stream-bivalent-p stream)) :both)
        ;; (what the threads of a program all print to: see rt-output.lisp)
        ((typep stream 'shared-output)
         (stream-flavor (settled-stream (shared-output-target stream) nil)))
        ((subtypep (stream-element-type stream) 'character) :chars)
        (t :bytes)))

(defvar *unread-octets* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "For a Lisp stream of characters that is read as bytes: the bytes of a
character taken from it that have not been asked for yet.")

(defvar *undecoded-octets* (make-hash-table :test 'eq :weakness :key :synchronized t)
  "For a Lisp stream of characters that is written to in bytes: the start of
a character whose other bytes have not come yet.")

(defmacro reading-past-bad-text (&body body)
  "Run BODY, which reads characters from a Lisp stream. Where the stream
finds bytes that are no character, have it go on past them, and fail after."
  (let ((bad (gensym "BAD")))
    `(let ((,bad nil))
       (multiple-value-prog1
           (handler-bind ((sb-int:stream-decoding-error
                            (lambda (condition)
                              (let ((restart (find "ATTEMPT-RESYNC" (compute-restarts condition)
                                                   :key (lambda (r) (string (restart-name r)))
                                                   :test #'string=)))
                                (when restart
                                  (setf ,bad t)
                                  (invoke-restart restart))))))
             ,@body)
         (when ,bad
           (io-fail (library-error :invalid-data "stream did not contain valid UTF-8")))))))

(defun char-stream-octet (stream under)
  "The next byte of STREAM, which gives characters; UNDER is what it settles to."
  (let ((unread (gethash under *unread-octets*)))
    (cond (unread
           (if (rest unread)
               (setf (gethash under *unread-octets*) (rest unread))
               (remhash under *unread-octets*))
           (first unread))
          (t (let ((c (read-char stream nil nil)))
               (cond ((null c) nil)
                     ((< (char-code c) #x80) (char-code c))
                     (t (let ((octets (coerce (utf8-octets (string c)) 'list)))
                          (setf (gethash under *unread-octets*) (rest octets))
                          (first octets)))))))))

;;; ------------------------------------------------------------------
;;; Readers: a Lisp stream, or bytes in memory with a place kept in them

(defstruct (byte-reader (:constructor make-byte-reader (data &optional text)) (:copier nil))
  data                                  ; the bytes: a vector
  (pos 0)                               ; how far into them reading, or writing, has got
  text                                  ; of a Cursor made around a String or a str: that
  (bare t))                             ; a `&[u8]` and no more: not a Cursor, nor in a BufReader

;;; io::empty(), a reader that is at its end: and as a writer it keeps
;;; nothing, as io::sink() does, which is :SINK.
(defstruct (nothing-to-read (:include byte-reader (data #()))
                            (:constructor make-nothing-to-read ()) (:copier nil)))

(defun slice-reading (place function)
  "Call FUNCTION with a reader of the bytes that PLACE, a locative, holds;
then leave PLACE holding those that were not read."
  (let* ((bytes (loc-value place))
         (reader (make-byte-reader bytes)))
    (multiple-value-prog1 (funcall function reader)
      (setf (loc-value place) (slice bytes (min (byte-reader-pos reader) (length bytes)) nil)))))

;;; A `dyn Read` is the reader itself, and a `Box<dyn Read>` owns it: the box
;;; is dropped, and so is the reader. `Box::new(&mut tap)` is a `Box<dyn Read>`
;;; as well, and has only borrowed the tap, which is its owner's to drop still.
;;; So a reader or a writer that is lent where one is wanted to keep goes
;;; there as this: something that reads and writes as it does, and that
;;; nothing happens to when it is dropped. See LEND, below.

(defstruct (lent (:constructor make-lent (object)) (:copier nil))
  object)

(defun call-with-reader (reader function)
  "Call FUNCTION with what READER is read through. That is READER itself,
unless it is a `&mut &[u8]`: Rust reads from a `&[u8]` by moving it along,
so what the locative refers to is afterwards the bytes not yet read. A reader
that was lent is read as the one it stands for is."
  (cond ((loc-p reader) (slice-reading reader function))
        ((lent-p reader) (funcall function (lent-object reader)))
        ;; (each call of Stdin's locks it)
        ((eq reader **stdin**)
         (sb-thread:with-recursive-lock ((standard-lock-mutex **stdin-lock**))
           (funcall function reader)))
        ((and *files-shared* (streamp reader)
              (let ((info (gethash reader *files*))) (and info (file-info-shared info))))
         (unwind-protect (funcall function reader)
           (give-back-read-ahead reader)))
        (t (funcall function reader))))

(defun give-back-read-ahead (stream)
  "Lisp reads ahead of what a File was asked for. Where somebody else reads on
from the same place in the file, as Rust's `try_clone` has it, that place has
to be where the File that Rust sees is."
  (let ((place (file-position stream)))
    (when place (file-position stream place))))

(defmacro with-reader ((reader) &body body)
  "Run BODY with READER, a variable, bound to what its value is read through."
  `(call-with-reader ,reader (lambda (,reader) ,@body)))

;;; ------------------------------------------------------------------
;;; What is open, by its number

;;; A descriptor is the number that the system has for what is open. Whoever
;;; owns one in Rust, an OwnedFd, is a File here; what a BorrowedFd is of is
;;; what it was borrowed from.

(defun raw-fd (object)
  "AsRawFd::as_raw_fd: the number of what OBJECT reads from or writes to."
  (loop
    (typecase object
      (lent (setf object (lent-object object)))
      (integer (return object))
      (sb-bsd-sockets:socket (return (sb-bsd-sockets:socket-file-descriptor object)))
      (t (cond ((or (eq object **stdin**) (eq object *standard-input*)) (return 0))
               ((or (eq object **stdout**) (eq object *standard-output*)) (return 1))
               ((or (eq object **stderr**) (eq object *error-output*)) (return 2))
               ((standard-guard-p object)
                (setf object (symbol-value (synonym-stream-symbol object))))
               (t (return (file-fd object))))))))

(defun file-from-fd (fd)
  "FromRawFd::from_raw_fd: a File that owns the descriptor FD from now on."
  (let ((flags (handler-case (sb-posix:fcntl fd sb-posix:f-getfl)
                 (sb-posix:syscall-error () sb-unix:o_rdwr))))
    (file-on-fd fd nil (logand flags 3))))

(defun file-into-fd (file)
  "IntoRawFd::into_raw_fd: the descriptor of FILE, which is nobody's to shut
from now on but that of whoever asked."
  (let ((fd (raw-fd file)))
    (when (streamp file)
      (if (gethash file *files*)        ; (or it is an end of a child's pipe)
          (give-back-read-ahead file))
      (remhash file *files*)
      (sb-ext:cancel-finalization file))
    fd))

(defun file-from-pipe (pipe)
  "From<ChildStdin> for OwnedFd: a File on the descriptor of PIPE, an end of a
pipe to another program."
  (file-from-fd (file-into-fd pipe)))

(defun fd-duplicate (object)
  "try_clone: a File with a descriptor of its own, of what OBJECT is open on."
  (io-result
    (let* ((object (if (lent-p object) (lent-object object) object))
           (info (and (streamp object) (gethash object *files*)))
           (fd (unix-call (sb-unix:unix-dup (raw-fd object))))
           (copy (if info
                     (file-on-fd fd (file-info-path info) (file-info-access info))
                     (file-from-fd fd))))
      (when (and info (file-info-regular info))
        (give-back-read-ahead object)
        (setf *files-shared* t
              (file-info-shared info) t
              (file-info-shared (gethash copy *files*)) t))
      copy)))

(defun open-pipe ()
  "std::io::pipe: the two ends of a pipe, each of them a File."
  (io-result
    (multiple-value-bind (from to) (sb-unix:unix-pipe)
      (unless from (os-fail to))
      (vector (file-on-fd from nil sb-unix:o_rdonly) (file-on-fd to nil sb-unix:o_wronly)))))

(defun terminal-p (object)
  "IsTerminal::is_terminal"
  (let ((fd (ignore-errors (raw-fd object))))
    (and fd (plusp (sb-unix:unix-isatty fd)))))

(defun fd-writer (name)
  "How an OwnedFd or a BorrowedFd prints."
  (lambda (object stream indent)
    (write-items stream indent name "}"
                 (list (cons "fd" (lambda (stream indent)
                                    (declare (ignore indent))
                                    (format stream "~D" (raw-fd object)))))
                 :braces t)))

(setf (get :owned-fd 'debug-writer) (fd-writer "OwnedFd")
      (get :borrowed-fd 'debug-writer) (fd-writer "BorrowedFd"))

(loop for (type . name) in '((:pipe-reader . "PipeReader") (:pipe-writer . "PipeWriter"))
      do (let ((opening (format nil "~A(" name)))
           (setf (get type 'debug-writer)
                 (lambda (object stream indent)
                   (flet ((descriptor (stream indent)
                            (write-debug object :owned-fd stream indent)))
                     (write-items stream indent opening ")"
                                  (list (cons nil (lambda (stream indent)
                                                    (write-items stream indent "FileDesc(" ")"
                                                                 (list (cons nil #'descriptor))))))))))))

;;; A struct or an enum of the program's own with an `impl Read`, a `BufRead`, a
;;; `Write` or a `Seek` is read from and written to by calling what it
;;; implements: REGISTER-IMPL noted that, by the name of each function, as
;;; :IO-READ-EXACT. What those traits provide, and it has not written itself,
;;; is done here in terms of the rest, as the standard library does it.

(defun own-io (object key)
  "OBJECT's own function for KEY, :io-read or :io-write-all say, if it is a
struct or an enum of the program's that implements the trait; or a socket,
which rt-net.lisp reads from and writes to as such a struct does. A reader that
is only lent has what it stands for has."
  (cond ((and (lent-p object) (not (member key '(:io-read :io-write :io-flush))))
         (let ((own (own-io (lent-object object) key)))
           (and own (lambda (lent &rest arguments) (apply own (lent-object lent) arguments)))))
        ((typep object 'structure-object) (and (not (streamp object)) (own-function object key)))
        ((typep object 'sb-bsd-sockets:socket) (case key (:io-read 'tcp-read) (:io-write 'tcp-write)))))

(defmacro or-its-own ((key object &rest arguments) &body body)
  "What OBJECT, a variable, answers by its own function for KEY, with ARGUMENTS
after it; and what BODY does, where it has none."
  (let ((own (gensym "OWN")))
    `(let ((,own (own-io ,object ,key)))
       (if ,own (funcall ,own ,object ,@arguments) (progn ,@body)))))

(defun io-answer (result)
  "What is in RESULT, an io::Result, if it is an Ok: an Err is an IO-FAILURE."
  (if (ok-p result) (ok-value result) (io-fail (err-value result))))

(defun own-reader (reader)
  (or (own-io reader :io-read)
      (error "~S is nothing that Rust can read from." reader)))

(defun own-read (reader buffer)
  "Have READER, a reader of the program's own, fill BUFFER, a Rust [u8], by
its `read`. => how many bytes it gave; if it gave an Err, that is an IO-FAILURE"
  (io-answer (funcall (own-reader reader) reader buffer)))

(defmacro retrying (&body body)
  "The value of BODY, which is run again for as long as it fails with
ErrorKind::Interrupted. The standard library does that wherever it calls a
`read` or a `write` on its own account."
  (let ((failure (gensym "FAILURE")))
    `(loop
       (handler-case (return (progn ,@body))
         (io-failure (,failure)
           (unless (eq (io-error-kind (io-failure-error ,failure)) :interrupted)
             (error ,failure)))))))

;;; A BufReader around a Lisp stream, or around bytes in memory, is that
;;; stream or those bytes: they are read through a byte at a time where need
;;; be, and nothing can tell. A reader of the program's own can tell how it
;;; is called, so around one of those a BufReader is this, which asks it for
;;; a buffer's worth at a time, exactly as Rust's does.

(defstruct (buffered (:constructor make-buffered (inner capacity)) (:copier nil))
  inner                                 ; the program's reader
  capacity
  (buffer nil)                          ; a Rust [u8] of CAPACITY bytes, once one is needed
  (pos 0)                               ; BUFFER from POS up to FILLED has been read from
  (filled 0))                           ; INNER, and not yet from this

(defun buffer-reader (capacity reader)
  "BufReader::with_capacity"
  (cond ((own-io reader :io-read) (make-buffered reader capacity))
        (t (when (byte-reader-p reader) (setf (byte-reader-bare reader) nil))
           reader)))

;;; What `io::repeat(byte)` gives: to OWN-IO a reader of the program's own, whose
;;; `read` fills what it is given.

(defstruct (repeating (:constructor make-repeating (byte)) (:copier nil))
  byte)

(setf (get 'repeating 'rust-impls)
      (list :io-read (lambda (repeating buffer)
                       (fill buffer (repeating-byte repeating))
                       (ok (length buffer)))))

;;; What `reader.take(limit)` gives: so many bytes of READER, and then its end.

(defstruct (limited (:constructor make-limited (inner limit &optional (length limit)))
                    (:copier nil))
  inner                                 ; what is read, which may be lent
  limit                                 ; how many bytes of it are still to be had,
  length)                               ; and how many were when that was last said

(defun reader-inner (reader)
  "What the BufReader READER was made around: a DYN-BOX, if that is an enum."
  (if (buffered-p reader) (buffered-inner reader) reader))

(defun lend (object)
  "OBJECT, a reader or a writer, as a trait object that has only borrowed
it. A struct of the program's own, a BufReader or a Take of one, a File that
Rust opened, a socket, the end of a pipe to another program and the lock of a
standard stream have something done to them when they are dropped: anything else is lent as it is."
  (if (or (typep object 'rust-object) (buffered-p object) (limited-p object)
          (typep object 'sb-bsd-sockets:socket) (standard-guard-p object)
          (and (typep object 'sb-sys:fd-stream)
               (or (opened-file-p object) (child-pipe-p object))))
      (make-lent object)
      object))

;; What is asked of a LENT, it passes on: to OWN-IO it is a reader and a
;; writer of the program's own, whose `read`, `write` and `flush` are these.
(setf (get 'lent 'rust-impls)
      (list :io-read (lambda (lent buffer) (io-read (lent-object lent) buffer))
            :io-write (lambda (lent bytes) (io-write (lent-object lent) bytes))
            :io-flush (lambda (lent) (io-flush (lent-object lent)))))

;; And to OWN-IO a LIMITED is a reader of the program's own as well, whose `read`
;; asks what it was taken from for no more than there may still be.
(setf (get 'limited 'rust-impls)
      (list :io-read (lambda (limited buffer) (limited-read limited buffer))))

(defun limited-read (limited buffer)
  "Read::read of a LIMITED. What it is taken from is not asked once the limit is
come to."
  (let ((limit (limited-limit limited)))
    (if (zerop limit)
        (ok 0)
        (let ((answer (io-read (limited-inner limited)
                               (if (< limit (length buffer)) (slice buffer 0 limit) buffer))))
          (when (ok-p answer)
            (when (> (ok-value answer) limit) (panic "number of read bytes exceeds limit"))
            (decf (limited-limit limited) (ok-value answer)))
          answer))))

(defun limited-set-limit (limited limit)
  "Take::set_limit"
  (setf (limited-limit limited) limit
        (limited-length limited) limit)
  nil)

(defun limited-from (limited)
  "What LIMITED was taken from. A `&[u8]` is by now what is left of it."
  (let ((inner (limited-inner limited)))
    (if (and (byte-reader-p inner) (byte-reader-bare inner))
        (let ((data (byte-reader-data inner)))
          (slice data (min (byte-reader-pos inner) (length data)) nil))
        inner)))

(defun buffered-held (reader)
  "How many bytes READER, a BUFFERED, holds that have not been read from it."
  (- (buffered-filled reader) (buffered-pos reader)))

(defun buffered-fill (reader)
  "BufRead::fill_buf: if READER holds nothing, its reader is asked to fill
its buffer. => how many bytes it holds then, which is 0 at the end"
  (when (zerop (buffered-held reader))
    (let ((buffer (or (buffered-buffer reader)
                      (setf (buffered-buffer reader)
                            (make-array (buffered-capacity reader) :initial-element 0)))))
      (setf (buffered-pos reader) 0
            (buffered-filled reader) 0)
      (setf (buffered-filled reader) (own-read (buffered-inner reader) buffer))))
  (buffered-held reader))

(defun buffered-take (reader buffer start)
  "Move bytes that READER holds into BUFFER, from START on. => how many"
  (let* ((pos (buffered-pos reader))
         (count (min (buffered-held reader) (- (length buffer) start))))
    (when (plusp count)
      (replace buffer (buffered-buffer reader) :start1 start :start2 pos :end2 (+ pos count))
      (setf (buffered-pos reader) (+ pos count)))
    count))

(defun buffered-read (reader buffer)
  "Read::read of a BUFFERED. When it holds nothing, a read that would take a
whole buffer's worth anyway goes straight to its reader."
  (cond ((and (zerop (buffered-held reader))
              (>= (length buffer) (buffered-capacity reader)))
         (setf (buffered-pos reader) 0
               (buffered-filled reader) 0)
         (own-read (buffered-inner reader) buffer))
        (t (buffered-fill reader)
           (buffered-take reader buffer 0))))

(defun grown-capacity (length capacity more)
  "The capacity of a Vec of CAPACITY that holds LENGTH, once room has been
made in it for MORE: doubled, or as much as it takes, and never less than 8."
  (if (< (- capacity length) more)
      (max (* 2 capacity) (+ length more) 8)
      capacity))

(defun own-read-to-end (reader length capacity)
  "All that READER, a reader of the program's own, has left. It is asked as
the standard library asks when it reads to the end onto a vector that holds
LENGTH bytes and has room for CAPACITY: for a taste of 32 bytes if the vector
has less room than that, and then for as much as the vector has room for, as
it grows. A reader that logs its calls shows the same log as under rustc.
=> the bytes; and, if the reader failed, its io::Error as a second value"
  (let ((out (make-octet-buffer))
        (start capacity)
        (cleared length)                ; how far the room is known to be zeroed, which
        (most 8192))                    ; Rust keeps track of, and sizes its requests by
    (flet ((ask (room)
             (let* ((buffer (make-array room :initial-element 0))
                    (count (retrying (own-read reader buffer))))
               (loop for i below count do (vector-push-extend (aref buffer i) out))
               count)))
      (handler-case
          (block reading
            (flet ((taste ()
                     (let ((count (ask 32)))
                       (setf capacity (grown-capacity length capacity count))
                       (incf length count)
                       (when (zerop count) (return-from reading)))))
              (when (< (- capacity length) 32) (taste))
              (loop
                (cond ((and (< (- capacity length) 32) (= capacity start))
                       ;; it may have been a vector of just the right size
                       (taste)
                       (setf cleared length))
                      (t
                       (when (< (- capacity length) 32)
                         (setf capacity (grown-capacity length capacity 32)
                               cleared length))
                       (let* ((room (if (> cleared (+ length 32))
                                        (- cleared length)
                                        (min most (- capacity length))))
                              (count (ask room)))
                         (setf cleared (+ length room))
                         (incf length count)
                         (when (zerop count) (return-from reading))
                         (when (= count most) (setf most (* 2 most)))))))))
        (io-failure (failure)
          (return-from own-read-to-end (values (coerce out 'octets) (io-failure-error failure)))))
      (coerce out 'octets))))

(defun rest-of-own (reader length capacity)
  "OWN-READ-TO-END, for a caller that has Rust call `read_to_end`: READER may
have one of its own."
  (let ((own (own-io reader :io-read-to-end)))
    (if own
        (let* ((vec (make-vec 0)) (answer (funcall own reader vec)))
          (values (octets-of vec) (and (err-p answer) (err-value answer))))
        (own-read-to-end reader length capacity))))

(defun vec-room (vec)
  "(values length capacity) of VEC, a Vec<u8>, as Rust would have them. A
vector here is made with room for a few elements even when Rust's has none:
one no larger than that is taken to be full."
  (let ((length (length vec)) (size (array-dimension vec 0)))
    (values length (if (<= size 4) length size))))

(defun string-room (string)
  "(values length capacity) of STRING, a String, in bytes: see VEC-ROOM."
  (let ((length (utf8-length string)) (size (array-dimension string 0)))
    (values length (+ length (if (<= size 16) 0 (- size (length string)))))))

(defun own-write-all (writer bytes)
  "Write::write_all for a writer of the program's own: its `write`, until it
has taken everything, each time with what it has not taken yet; or its own
`write_all`, if it has one."
  ;; Rust code is handed a [u8] as it knows one: a vector of anything
  (when (typep bytes 'octets) (setf bytes (coerce bytes 'simple-vector)))
  (if (own-io writer :io-write-all)
      (io-answer (funcall (own-io writer :io-write-all) writer bytes))
      (write-until-taken writer bytes)))

(defun write-until-taken (writer bytes)
  (let ((write (or (own-io writer :io-write)
                   (error "~S is nothing that Rust can write to." writer)))
        (start 0)
        (end (length bytes)))
    (loop while (< start end)
          do (let ((result (funcall write writer (if (zerop start) bytes (slice bytes start nil)))))
               (cond ((err-p result)
                      (unless (eq (io-error-kind (err-value result)) :interrupted)
                        (io-fail (err-value result))))
                     ((zerop (ok-value result))
                      (io-fail (library-error :write-zero "failed to write whole buffer")))
                     (t (incf start (ok-value result))))))))

(defun octet-source (reader)
  "A function that gives the bytes of READER one at a time, and NIL at its end."
  (typecase reader
    (byte-reader
     (lambda ()
       (let ((data (byte-reader-data reader)) (pos (byte-reader-pos reader)))
         (and (< pos (length data))
              (progn (setf (byte-reader-pos reader) (1+ pos))
                     (aref data pos))))))
    (stream
     (let ((under (settled-stream reader t)))
       (cond ((eq (stream-flavor under) :chars) (lambda () (char-stream-octet reader under)))
             ;; (one that SBCL has no buffer of bytes for: see LENT-BY-STREAM)
             ((gethash under *unread-octets*)
              (lambda ()
                (if (gethash under *unread-octets*)
                    (char-stream-octet reader under)
                    (read-byte reader nil nil))))
             (t (lambda () (read-byte reader nil nil))))))
    (buffered
     (lambda ()
       (and (plusp (retrying (buffered-fill reader)))
            (let ((pos (buffered-pos reader)))
              (setf (buffered-pos reader) (1+ pos))
              (aref (buffered-buffer reader) pos)))))
    (limited
     (let* ((inner (limited-inner reader))
            (next (cond ((loc-p inner)
                         (lambda ()
                           (slice-reading inner (lambda (bytes) (funcall (octet-source bytes))))))
                        (t (octet-source (if (lent-p inner) (lent-object inner) inner))))))
       (lambda ()
         (and (plusp (limited-limit reader))
              (let ((byte (funcall next)))
                (when byte (decf (limited-limit reader)))
                byte)))))
    (t
     ;; a reader of the program's own, with no BufReader around it: one byte
     ;; is asked for at a time, as Read::bytes does
     (let ((one (make-array 1 :initial-element 0)))
       (lambda ()
         (and (plusp (retrying (own-read reader one)))
              (aref one 0)))))))

(defun make-octet-buffer ()
  (make-array 120 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0))

(defun read-until (reader delimiter)
  "The bytes of READER up to and including the byte DELIMITER, or up to its
end: OCTETS, or NIL when there is nothing left. Should a reader of the
program's own fail part of the way, what it gave before that is still
returned, and the io::Error is the second value."
  (let ((out (make-octet-buffer)) (failure nil))
    (handler-case
        (if (lends-bytes-p reader)
            (take-until reader delimiter (lambda (byte) (vector-push-extend byte out)))
            (loop with next = (octet-source reader)
                  for byte = (funcall next)
                  while byte
                  do (vector-push-extend byte out)
                  until (= byte delimiter)))
      (io-failure (condition) (setf failure (io-failure-error condition))))
    (values (and (plusp (length out)) (coerce out 'octets)) failure)))

;;; BufRead: what a reader lends of the bytes that it holds, and how many of
;;; them were then taken. One of the program's own that has these is asked for
;;; lines and the like by them, as the standard library asks.

(defun lends-bytes-p (reader)
  "Has READER, or what it was taken from, a `fill_buf` of the program's own?"
  (if (limited-p reader)
      (lends-bytes-p (limited-inner reader))
      (and (own-io reader :io-fill-buf) t)))

(defun take-until (reader delimiter function)
  "Call FUNCTION with each byte that READER lends, up to and with the first
DELIMITER, or to its end; and say how many were taken each time. => how many
there were"
  (let ((taken 0))
    (loop
      (let* ((bytes (retrying (lent-bytes reader)))
             (end (position delimiter bytes))
             (count (if end (1+ end) (length bytes))))
        (dotimes (i count) (funcall function (aref bytes i)))
        (take-bytes reader count)
        (incf taken count)
        (when (or end (zerop count)) (return taken))))))

(defun lent-bytes (reader)
  "BufRead::fill_buf: a row of the bytes that READER has at hand. It is asked
for more if it has none, and the row is empty at its end only."
  (flet ((left-in (bytes from) (slice bytes (min from (length bytes)) nil)))
    (cond ((own-io reader :io-fill-buf)
           (io-answer (funcall (own-io reader :io-fill-buf) reader)))
          (t (typecase reader
               (lent (lent-bytes (lent-object reader)))
               (byte-reader (left-in (byte-reader-data reader) (byte-reader-pos reader)))
               (buffered (buffered-fill reader)
                         (slice (buffered-buffer reader) (buffered-pos reader) (buffered-filled reader)))
               (limited (let ((limit (limited-limit reader)))
                          (if (zerop limit)
                              (vector)
                              (let ((bytes (lent-bytes (limited-inner reader))))
                                (if (> (length bytes) limit) (slice bytes 0 limit) bytes)))))
               (stream (lent-by-stream (settled-stream reader t)))
               ;; (the place of a `&[u8]`)
               (t (loc-value reader)))))))

(defun take-bytes (reader count)
  "BufRead::consume: COUNT of the bytes that READER lent have been read."
  (cond ((own-io reader :io-consume) (funcall (own-io reader :io-consume) reader count))
        (t (typecase reader
             (lent (take-bytes (lent-object reader) count))
             (byte-reader (incf (byte-reader-pos reader) count))
             (buffered (setf (buffered-pos reader)
                             (min (+ (buffered-pos reader) count) (buffered-filled reader))))
             (limited (let ((count (min count (limited-limit reader))))
                        (decf (limited-limit reader) count)
                        (take-bytes (limited-inner reader) count)))
             (stream (taken-from-stream (settled-stream reader t) count))
             (t (setf (loc-value reader) (slice (loc-value reader) count nil))))))
  nil)

;;; A Lisp stream has a buffer of its own, and SBCL's for a file, a pipe or a
;;; terminal is one of bytes: what it has read of those and not handed on is
;;; looked at where it is. Of any other stream the bytes that were looked at
;;; are kept with those of *UNREAD-OCTETS*.

(defconstant +most-lent+ 8192 "How many bytes a BufReader of Rust's holds.")

(defun own-buffer-p (stream)
  (and (typep stream 'sb-sys:fd-stream) (not (eq (stream-flavor stream) :chars))))

(defun lent-by-stream (stream)
  "The bytes that STREAM, a settled one, has at hand, as LENT-BYTES has them."
  (if (own-buffer-p stream)
      ;; (a byte is read, which fills the buffer if it has to be, and put back)
      (if (read-byte stream nil nil)
          (let* ((buffer (sb-impl::fd-stream-ibuf stream))
                 (start (decf (sb-impl::buffer-head buffer)))
                 (bytes (make-array (min +most-lent+ (- (sb-impl::buffer-tail buffer) start)))))
            (dotimes (i (length bytes) bytes)
              (setf (aref bytes i) (sb-sys:sap-ref-8 (sb-impl::buffer-sap buffer) (+ start i)))))
          (vector))
      (let ((held (or (gethash stream *unread-octets*)
                      (loop with next = (octet-source stream)
                            repeat +most-lent+
                            for byte = (funcall next)
                            while byte collect byte
                            until (= byte 10)))))
        (when held (setf (gethash stream *unread-octets*) held))
        (coerce held 'simple-vector))))

(defun taken-from-stream (stream count)
  "COUNT of the bytes that STREAM, a settled one, was seen to have are read."
  (if (own-buffer-p stream)
      (when (plusp count) (incf (sb-impl::buffer-head (sb-impl::fd-stream-ibuf stream)) count))
      (let ((left (nthcdr count (gethash stream *unread-octets*))))
        (if left
            (setf (gethash stream *unread-octets*) left)
            (remhash stream *unread-octets*)))))

(defun read-rest (reader &optional (length 0) (capacity 0))
  "All that is left of READER, as OCTETS. Should a reader of the program's
own fail part of the way, what it gave before that is still returned, and the
io::Error is the second value. LENGTH and CAPACITY are those of the vector
that the bytes are for, which decide how such a reader is asked for them."
  (flet ((drain ()
           (let ((out (make-octet-buffer)) (next (octet-source reader)))
             (loop for byte = (funcall next)
                   while byte
                   do (vector-push-extend byte out))
             (coerce out 'octets))))
    (typecase reader
      (byte-reader
       (let ((data (byte-reader-data reader)))
         (prog1 (octets-of data (min (byte-reader-pos reader) (length data)))
           (setf (byte-reader-pos reader) (max (byte-reader-pos reader) (length data))))))
      (stream
       (if (or (eq (stream-flavor (settled-stream reader t)) :chars)
               (gethash (settled-stream reader t) *unread-octets*))
           (drain)
           ;; in pieces, each as large as the stream will fill
           (let ((buffer (make-array 65536 :element-type '(unsigned-byte 8)))
                 (chunks '()))
             (loop for n = (read-sequence buffer reader)
                   while (plusp n)
                   do (push (subseq buffer 0 n) chunks)
                   while (= n (length buffer)))
             (joined-octets (nreverse chunks)))))
      (buffered
       ;; what it holds, and then the rest of its reader
       (let* ((held (octets-of (or (buffered-buffer reader) #())
                               (buffered-pos reader) (buffered-filled reader)))
              (capacity (grown-capacity length capacity (length held))))
         (setf (buffered-pos reader) 0
               (buffered-filled reader) 0)
         (multiple-value-bind (more failure)
             (rest-of-own (buffered-inner reader) (+ length (length held)) capacity)
           (values (concatenate 'octets held more) failure))))
      (t (own-read-to-end reader length capacity)))))

(defun read-line-text (reader)
  "The next line of READER, with its newline if it has one: (values text
bytes). NIL at the end. Where a reader of the program's own failed in the
middle of the line, the third value is its io::Error, and the text is as much
of the line as came before, if that much is text at all."
  (let ((under (and (streamp reader) (settled-stream reader t))))
    (if (and under
             (eq (stream-flavor under) :chars)
             (null (gethash under *unread-octets*)))
        ;; characters are what this stream has: take the line as it comes
        (multiple-value-bind (line unfinished) (reading-past-bad-text (read-line reader nil nil))
          (and line
               (let ((text (if unfinished line (concatenate 'string line (string #\Newline)))))
                 (values text (utf8-length text)))))
        (multiple-value-bind (octets failure) (read-until reader 10)
          (cond (failure (values (and octets (utf8-decode octets)) (length octets) failure))
                (octets (values (utf8-text octets) (length octets))))))))

(defun ready-p (reader)
  "Is there more to read from READER without waiting for it?"
  (etypecase reader
    (byte-reader t)
    (stream (or (gethash (settled-stream reader t) *unread-octets*) (listen reader)))))

(defun io-read (reader buffer)
  "Read::read: fill BUFFER, a `&mut [u8]`, with what there is. => Ok(how many)"
  (cond ((own-io reader :io-read)
         (funcall (own-io reader :io-read) reader buffer)) ; its own answer, Ok or Err
        ((buffered-p reader) (io-result (buffered-read reader buffer)))
        (t (read-some reader buffer))))

(defun read-some (reader buffer)
  (io-result (with-reader (reader) (fill-from reader buffer))))

(defun fill-from (reader buffer)
  "Put into BUFFER what READER -- a Lisp stream, or bytes in memory -- has
to give at once. => how many bytes, which is 0 only at the end"
  (let* ((size (length buffer))
         (info (and (streamp reader) (gethash (settled-stream reader t) *files*))))
    (if (and info (file-info-regular info))
        ;; a file on disk has all of it there to hand over, and does at once
        ;; (the way below would give the same bytes, eight times as slowly)
        (let* ((octets (make-array size :element-type '(unsigned-byte 8)))
               (count (read-sequence octets reader)))
          (replace buffer octets :end2 count)
          count)
        ;; anything else: wait for one byte, then take what has arrived with it
        (let ((count 0) (next (octet-source reader)))
          (loop while (and (< count size) (or (zerop count) (ready-p reader)))
                do (let ((byte (funcall next)))
                     (unless byte (return))
                     (setf (aref buffer count) byte)
                     (incf count)))
          count))))

(defun io-read-exact (reader buffer)
  "Read::read_exact: fill BUFFER, or fail."
  (or-its-own (:io-read-exact reader buffer) (fill-exactly reader buffer)))

(defun fill-exactly (reader buffer)
  (flet ((short () (io-fail (library-error :unexpected-eof "failed to fill whole buffer"))))
    (io-result
      (with-reader (reader)
        (let ((size (length buffer))
              (read (cond ((own-io reader :io-read) #'own-read)
                          ((buffered-p reader) #'buffered-read))))
          (cond ((null read)
                 (let ((next (octet-source reader)))
                   (dotimes (i size) (setf (aref buffer i) (or (funcall next) (short))))))
                ((and (buffered-p reader) (<= size (buffered-held reader)))
                 (buffered-take reader buffer 0))
                (t
                 ;; as the standard library does it: `read`, each time with
                 ;; what is still to fill
                 (let ((filled 0))
                   (loop while (< filled size)
                         do (let ((count (retrying
                                           (funcall read reader (if (zerop filled)
                                                                    buffer
                                                                    (slice buffer filled nil))))))
                              (when (zerop count) (short))
                              (incf filled count))))))
          nil)))))

(defun io-read-to-end (reader vec)
  "Read::read_to_end: the rest of READER onto the end of VEC, a Vec<u8>."
  (or-its-own (:io-read-to-end reader vec)
    (io-result
      (multiple-value-bind (octets failure)
          (multiple-value-bind (length capacity) (vec-room vec)
            (with-reader (reader) (read-rest reader length capacity)))
        (loop for byte across octets do (vector-push-extend byte vec))
        (when failure (io-fail failure))
        (length octets)))))

(defun io-read-to-string (reader string)
  "Read::read_to_string: the rest of READER onto the end of STRING, if it is
UTF-8; STRING is left as it was if not."
  (or-its-own (:io-read-to-string reader string) (read-text-onto reader string)))

(defun read-text-onto (reader string)
  (io-result
    ;; (a BufReader reads onto a String that is not empty by way of a vector
    ;; of its own, and adds nothing unless all went well)
    (let ((aside (and (buffered-p (if (lent-p reader) (lent-object reader) reader))
                      (plusp (length string)))))
      (multiple-value-bind (octets failure)
          (multiple-value-bind (length capacity) (if aside (values 0 0) (string-room string))
            (with-reader (reader) (read-rest reader length capacity)))
        (let ((text (utf8-decode octets)))
          (when (and failure aside) (io-fail failure))
          (cond (text (push-str string text))
                ((null failure) (utf8-text octets))) ; which fails: this is not text
          (when failure (io-fail failure))
          (length octets))))))

(defun io-read-all-text (reader)
  "io::read_to_string: all that is left of READER, as a String."
  (io-result
    (if (own-io reader :io-read-to-string)
        (let ((text (new-string)))
          (io-answer (io-read-to-string reader text))
          text)
        (multiple-value-bind (octets failure) (with-reader (reader) (read-rest reader 0 0))
          (when failure (io-fail failure))
          (to-string (utf8-text octets))))))

(defun io-read-line (reader string)
  "BufRead::read_line: the next line, newline and all, onto the end of
STRING. => Ok(how many bytes), which is 0 at the end."
  (or-its-own (:io-read-line reader string)
    (io-result
      (multiple-value-bind (text bytes failure) (with-reader (reader) (read-line-text reader))
        (when text (push-str string text))
        (when failure (io-fail failure))
        (if text bytes 0)))))

(defun io-read-until (reader delimiter vec)
  "BufRead::read_until"
  (or-its-own (:io-read-until reader delimiter vec)
    (io-result
      (multiple-value-bind (octets failure) (with-reader (reader) (read-until reader delimiter))
        ;; (NIL at the end: nothing is added, and the answer is 0)
        (loop for byte across (or octets #()) do (vector-push-extend byte vec))
        (when failure (io-fail failure))
        (length octets)))))

(defun io-skip-until (reader delimiter)
  "BufRead::skip_until: READ-UNTIL, of which only how much it was is kept."
  (or-its-own (:io-skip-until reader delimiter)
    (io-result (take-until reader delimiter #'identity))))

(defun io-fill-buf (reader) (io-result (lent-bytes reader)))

(defun io-consume (reader count) (take-bytes reader count))

(defun io-read-vectored (reader rows)
  "Read::read_vectored: into each of ROWS, rows of bytes, in its turn. A reader
of the program's own is asked to fill the first that is not empty, and no
more, as the standard library does; and so is a socket, which might wait."
  (or-its-own (:io-read-vectored reader rows)
    (if (or (own-io reader :io-read) (buffered-p reader))
        (io-read reader (or (find-if #'plusp rows :key #'length) (vector)))
        (each-row rows (lambda (row) (io-read reader row))))))

(defun each-row (rows function)
  "Call FUNCTION with each of ROWS, until it has an Err or does less than all of
one. => Ok(how much it did), or the Err where that was the first thing"
  (let ((done 0))
    (loop for row across rows
          for answer = (funcall function row)
          do (when (err-p answer) (return (if (zerop done) answer (ok done))))
             (incf done (ok-value answer))
             (when (< (ok-value answer) (length row)) (return (ok done)))
          finally (return (ok done)))))

(defun reading-iter (reader how next)
  "An iterator over what READER is read as. NEXT gives each item, and '%DONE
at the end. The iterator took READER whole, and HOW is how that is dropped
\(see DROP-AS): NIL of a reader that was only lent, which is asked again each
time. One that is the iterator's own is dropped as soon as the end is come
to, so that a File is shut there, and the iterator stays at its end. Rust
drops the reader with the iterator: one that is let go of before its end
leaves a File to the garbage collector."
  (let ((over nil))
    (make-iter
     (lambda ()
       (if over
           '%done
           (let ((item (funcall next)))
             (when (and how (eq item '%done))
               (setf over t)
               (drop-as reader how))
             item))))))

(defun io-lines (reader &optional how)
  "BufRead::lines: each line as an io::Result<String>, its line ending off.
HOW: see READING-ITER."
  (reading-iter
   reader how
   (lambda ()
     (let ((line (io-result
                   (if (own-io reader :io-read-line)
                       (let ((text (new-string)))
                         (and (plusp (io-answer (io-read-line reader text))) text))
                       (multiple-value-bind (text bytes failure)
                           (with-reader (reader) (read-line-text reader))
                         (declare (ignore bytes))
                         (when failure (io-fail failure))
                         text)))))
       (cond ((err-p line) line)
             ((null (ok-value line)) '%done)
             (t (let* ((text (ok-value line)) (end (length text)))
                  (when (and (plusp end) (char= (char text (1- end)) #\Newline))
                    (decf end)
                    (when (and (plusp end) (char= (char text (1- end)) #\Return))
                      (decf end)))
                  (ok (to-string (subseq text 0 end))))))))))

(defun io-split (reader delimiter &optional how)
  "BufRead::split: the bytes between one DELIMITER and the next, each time
as an io::Result<Vec<u8>>. HOW: see READING-ITER."
  (reading-iter
   reader how
   (lambda ()
     (let ((piece (io-result
                    (if (own-io reader :io-read-until)
                        (let ((vec (make-vec 0)))
                          (and (plusp (io-answer (io-read-until reader delimiter vec))) vec))
                        (multiple-value-bind (octets failure)
                            (with-reader (reader) (read-until reader delimiter))
                          (when failure (io-fail failure))
                          octets)))))
       (cond ((err-p piece) piece)
             ((null (ok-value piece)) '%done)
             (t (let* ((octets (ok-value piece)) (end (length octets)))
                  (when (and (plusp end) (= (aref octets (1- end)) delimiter)) (decf end))
                  (ok (vec-from (subseq octets 0 end))))))))))

(defun io-bytes (reader &optional how)
  "Read::bytes: each byte as an io::Result<u8>. HOW: see READING-ITER."
  (reading-iter
   reader how
   (lambda ()
     (let ((byte (io-result (with-reader (reader) (funcall (octet-source reader))))))
       (cond ((err-p byte) byte)
             ((null (ok-value byte)) '%done)
             (t byte))))))

;;; io::Cursor

(defun make-cursor (inner)
  "Cursor::new: a reader of the bytes of INNER, which may be text."
  (let ((cursor (if (stringp inner)
                    (make-byte-reader (str-bytes inner) inner)
                    (make-byte-reader inner))))
    (setf (byte-reader-bare cursor) nil)
    cursor))

(defun cursor-inner (cursor)
  "What CURSOR was made around."
  (or (byte-reader-text cursor) (byte-reader-data cursor)))

;;; ------------------------------------------------------------------
;;; Writers: a Lisp stream, a Vec<u8>, a place that holds a `&mut [u8]`, or a
;;; Cursor around one of the last two

(defun write-what-fits (writer bytes)
  "Write of BYTES, a Rust [u8], what there is room for, where WRITER has only
so much of it: a `&mut [u8]`, which is written to by moving it along, so that
the locative to it holds what is left afterwards; or a Cursor around one. =>
how many bytes that was. NIL of any other writer, and then nothing has been
written: it takes whatever it is given."
  (when (or (eq writer :sink) (nothing-to-read-p writer))
    (return-from write-what-fits (length bytes)))
  (let* ((place (loc-p writer))
         (room (cond (place (loc-value writer))
                     ((byte-reader-p writer) (byte-reader-data writer)))))
    (when (and (vectorp room) (or place (not (array-has-fill-pointer-p room))))
      (let* ((from (if place 0 (min (byte-reader-pos writer) (length room))))
             (count (min (length bytes) (- (length room) from))))
        (replace room bytes :start1 from :end2 count)
        (if place
            (setf (loc-value writer) (slice room count nil))
            (incf (byte-reader-pos writer) count))
        count))))

(defun write-octets (writer bytes)
  "Write BYTES, a Rust [u8], to WRITER."
  ;; (an object of a trait of the program's that has Write above it)
  (when (and (dyn-box-p writer) (not (own-io writer :io-write)))
    (setf writer (dyn-box-value writer)))
  (let ((count (write-what-fits writer bytes)))
    (when count
      (when (< count (length bytes))
        (io-fail (library-error :write-zero "failed to write whole buffer")))
      (return-from write-octets nil)))
  (typecase writer
    (stream
     (let ((under (settled-stream writer nil)))
       (cond ((eq (stream-flavor under) :chars)
              ;; a stream of characters gets the text that the bytes are
              (let* ((held (gethash under *undecoded-octets*))
                     (octets (if held
                                 (concatenate 'octets held (octets-of bytes))
                                 (octets-of bytes))))
                (multiple-value-bind (text tail) (utf8-lossy octets t)
                  (cond (tail (setf (gethash under *undecoded-octets*) tail))
                        (held (remhash under *undecoded-octets*)))
                  (write-string text writer))))
             ;; (a File that has been read from is put back by SBCL to
             ;; where the program has got to, before it is written to)
             (t (write-sequence (octets-of bytes) writer)))))
    (byte-reader
     ;; a Cursor around a Vec<u8>: over what is there, and on past its end
     (let ((data (byte-reader-data writer)) (pos (byte-reader-pos writer)))
       (loop while (< (length data) pos) do (vector-push-extend 0 data))
       (loop for byte across bytes
             for i from pos
             do (if (< i (length data))
                    (setf (aref data i) byte)
                    (vector-push-extend byte data)))
       (setf (byte-reader-pos writer) (+ pos (length bytes)))))
    (vector (loop for byte across bytes do (vector-push-extend byte writer)))
    (t (own-write-all writer bytes)))
  nil)

(defun write-text (writer string)
  "Write STRING to WRITER, as the bytes it is in UTF-8."
  (if (streamp writer)
      (let ((under (settled-stream writer nil)))
        (case (stream-flavor under)
          (:bytes (write-sequence (utf8-octets string) writer))
          (t (write-string string writer))))
      (write-octets writer (str-bytes string)))
  nil)

(defun row-advance (place count)
  "IoSlice::advance: the row at PLACE begins COUNT bytes further on."
  (let ((row (loc-value place)))
    (when (> count (length row)) (panic "advancing IoSlice beyond its length"))
    (setf (loc-value place) (slice row count nil))
    nil))

(defun io-write (writer bytes)
  "Write::write => Ok(how many bytes were taken): all of them, but for a
writer of the program's own and where there is only so much room."
  (if (own-io writer :io-write)
      (funcall (own-io writer :io-write) writer bytes)
      (io-result (or (write-what-fits writer bytes)
                     (progn (write-octets writer bytes) (length bytes))))))

(defun io-write-all (writer bytes) (io-result (write-octets writer bytes)))

(defun io-flush (writer)
  (if (own-io writer :io-flush)
      (funcall (own-io writer :io-flush) writer)
      (io-result (when (streamp writer) (finish-output writer)) nil)))

(defun io-write-fmt (writer control &rest arguments)
  "write!(writer, ...) for a writer of std::io. => Ok(())"
  (let ((text (apply #'format nil control arguments)))
    (or-its-own (:io-write-fmt writer (to-string text))
      (io-result (write-text writer text)))))

(defun io-write-arguments (writer text)
  "Write::write_fmt of TEXT, which is what `format_args!` made."
  (or-its-own (:io-write-fmt writer text) (io-result (write-text writer text))))

(defun io-write-vectored (writer rows)
  "Write::write_vectored: each of ROWS, rows of bytes, in its turn. A writer of
the program's own that has only a `write` is given the first that is not empty,
and no more, as the standard library does."
  (or-its-own (:io-write-vectored writer rows)
    (cond ((lent-p writer) (io-write-vectored (lent-object writer) rows))
          ((and (own-io writer :io-write) (not (typep writer 'sb-bsd-sockets:socket)))
           (io-write writer (or (find-if #'plusp rows :key #'length) (vector))))
          (t (each-row rows (lambda (row) (io-write writer row)))))))

;;; ------------------------------------------------------------------
;;; Seek: another place in a file, or in bytes in memory

;;; A SeekFrom is an enum of Rust's, and its variants are these whatever makes
;;; one (`#[records]`, in src/library/std/io.rs).

(defstruct (seek-record (:conc-name seek-) (:constructor nil) (:copier nil))
  value)
(defstruct (seek-start (:include seek-record) (:constructor make-seek-start (value))
                       (:conc-name seek-) (:copier nil)))
(defstruct (seek-end (:include seek-record) (:constructor make-seek-end (value))
                     (:conc-name seek-) (:copier nil)))
(defstruct (seek-current (:include seek-record) (:constructor make-seek-current (value))
                         (:conc-name seek-) (:copier nil)))
(dolist (record '(seek-start seek-end seek-current))
  (setf (get record 'runtime-record) t))

(defun io-seek (object to)
  "Seek::seek: OBJECT goes to the place that TO, a SeekFrom, says. => Ok(that
place, counted from the start)"
  (or-its-own (:io-seek object to)
    (typecase object
      (lent (io-seek (lent-object object) to))
      (buffered (seek-past-buffer object to))
      (t (io-result
           (etypecase object
             (nothing-to-read 0)
             (byte-reader (seek-in-bytes object to))
             (limited (seek-in-limit object to))
             (stream (seek-in-file (settled-stream object t) to))))))))

(defun place-sought (to current end)
  "The place that TO, a SeekFrom, says, from that which is the CURRENT one and
the END: functions, of which the one that is wanted is called."
  (+ (seek-value to)
     (etypecase to
       (seek-start 0)
       (seek-current (funcall current))
       (seek-end (funcall end)))))

(defun seek-in-bytes (cursor to)
  (let ((place (place-sought to (lambda () (byte-reader-pos cursor))
                             (lambda () (length (byte-reader-data cursor))))))
    (unless (<= 0 place (1- (expt 2 64)))
      (io-fail (library-error :invalid-input "invalid seek to a negative or overflowing position")))
    (setf (byte-reader-pos cursor) place)))

(defun seek-in-file (stream to)
  "The same, of STREAM, a File. What was written is then in the file."
  (let ((place (place-sought to (lambda () (place-in-file stream))
                             (lambda ()
                               (let ((at (place-in-file stream)))
                                 (file-position stream :end)
                                 (prog1 (place-in-file stream) (file-position stream at)))))))
    (when (minusp place) (io-fail (os-error 22)))       ; EINVAL
    (or (file-position stream place) (io-fail (os-error 29))) ; ESPIPE
    place))

(defun place-in-file (stream)
  (or (file-position stream) (io-fail (os-error 29))))

(defun seek-past-buffer (reader to)
  "The same, of READER, a BUFFERED: what it holds is let go, and was read from
its reader already."
  (let ((answer (io-seek (buffered-inner reader)
                         (if (seek-current-p to)
                             (make-seek-current (- (seek-value to) (buffered-held reader)))
                             to))))
    (when (ok-p answer) (setf (buffered-pos reader) 0 (buffered-filled reader) 0))
    answer))

(defun seek-in-limit (limited to)
  "The same, of LIMITED, whose places are counted from where it was taken."
  (let* ((length (limited-length limited))
         (at (- length (limited-limit limited)))
         (place (place-sought to (lambda () at) (lambda () length))))
    (unless (<= 0 place length) (io-fail (io-error-of-kind :invalid-input)))
    (unless (= place at)
      (io-answer (io-seek-relative (limited-inner limited) (- place at)))
      (setf (limited-limit limited) (- length place)))
    place))

(defun io-rewind (object)
  "Seek::rewind"
  (or-its-own (:io-rewind object)
    (io-result (io-answer (io-seek object (make-seek-start 0))) nil)))

(defun io-stream-position (object)
  "Seek::stream_position"
  (or-its-own (:io-stream-position object)
    (if (buffered-p object)
        (io-result (- (io-answer (io-stream-position (buffered-inner object)))
                      (buffered-held object)))
        (io-seek object (make-seek-current 0)))))

(defun io-seek-relative (object by)
  "Seek::seek_relative: within what a BUFFERED holds, nothing is let go."
  (or-its-own (:io-seek-relative object by)
    (let ((place (and (buffered-p object) (+ (buffered-pos object) by))))
      (io-result
        (if (and place (<= 0 place (buffered-filled object)))
            (setf (buffered-pos object) place)
            (io-answer (io-seek object (make-seek-current by))))
        nil))))

(defun read-chunk (reader size)
  "Up to SIZE bytes of READER, as soon as it has any: a vector of them, which
is empty at the end."
  (cond ((or (buffered-p reader) (own-io reader :io-read))
         (let* ((buffer (make-array size :initial-element 0))
                (count (retrying (if (buffered-p reader)
                                     (buffered-read reader buffer)
                                     (own-read reader buffer)))))
           (if (= count size) buffer (subseq buffer 0 count))))
        (t (let* ((buffer (make-array size :element-type '(unsigned-byte 8)))
                  (count (fill-from reader buffer)))
             (if (= count size) buffer (subseq buffer 0 count))))))

(defun io-copy (reader writer)
  "io::copy: all that is left of READER into WRITER, by the way the standard
library takes for each kind of reader and of writer, which a reader or a
writer of the program's own can see. => Ok(how many bytes)"
  (io-result
    (with-reader (reader)
      (let ((copied 0))
        (flet ((pass-on (bytes)
                 (write-octets writer bytes)
                 (incf copied (length bytes))))
          (cond ((and (byte-reader-p reader) (byte-reader-bare reader))
                 ;; a `&[u8]`: all of it at once
                 (pass-on (read-rest reader)))
                ((and (buffered-p reader)
                      (>= (buffered-capacity reader) 8192)
                      (>= (buffered-capacity reader) (writer-room writer)))
                 ;; a BufReader: its buffer, each time it has been filled
                 (loop while (plusp (retrying (buffered-fill reader)))
                       do (pass-on (subseq (buffered-buffer reader)
                                           (buffered-pos reader) (buffered-filled reader)))
                          (setf (buffered-pos reader) 0
                                (buffered-filled reader) 0)))
                ((rust-vec-p writer)
                 ;; into a Vec<u8>: read to the end onto it
                 (multiple-value-bind (octets failure)
                     (multiple-value-bind (length capacity) (vec-room writer)
                       (if (own-io reader :io-read-to-end)
                           (rest-of-own reader length capacity)
                           (read-rest reader length capacity)))
                   (pass-on octets)
                   (when failure (io-fail failure))))
                (t
                 ;; anything else: 8192 bytes at a time, each lot written
                 ;; before the next is read
                 (loop for chunk = (read-chunk reader 8192)
                       while (plusp (length chunk))
                       do (pass-on chunk)))))
        copied))))

(defun rust-vec-p (object)
  "Is OBJECT a Vec<u8>, as a writer is one?"
  (and (vectorp object) (not (stringp object))))

(defun writer-room (writer)
  "How much WRITER could take with no more ado, as io::copy weighs it: the
spare room of a Vec<u8>, and of anything else here nothing."
  (if (rust-vec-p writer)
      (multiple-value-bind (length capacity) (vec-room writer) (- capacity length))
      0))

;;; ------------------------------------------------------------------
;;; std::fs

(defun fs-read (path)
  (io-result (with-fd (fd path sb-unix:o_rdonly) (vec-from (read-fd fd)))))

(defun fs-read-to-string (path)
  (io-result (with-fd (fd path sb-unix:o_rdonly) (to-string (utf8-text (read-fd fd))))))

(defun bytes-like-octets (contents)
  "What fs::write takes for contents: text, or bytes."
  (if (stringp contents) (utf8-octets contents) (octets-of contents)))

(defun fs-write (path contents)
  (io-result
    (with-fd (fd path (logior sb-unix:o_wronly sb-unix:o_creat sb-unix:o_trunc))
      (write-fd fd (bytes-like-octets contents))
      nil)))

(defun fs-copy (from to)
  "fs::copy: the contents of FROM, and its permissions. => Ok(how many bytes)"
  (io-result
    (with-fd (in from sb-unix:o_rdonly)
      (let ((meta (stat-meta :fstat in)))
        (unless (file-type-file-p (fs-meta-file-type meta))
          (io-fail (library-error :invalid-input
                                  "the source path is neither a regular file nor a symlink to a regular file")))
        (let ((octets (read-fd in))
              (mode (logand (fs-meta-mode meta) #o777)))
          (with-fd (out to (logior sb-unix:o_wronly sb-unix:o_creat sb-unix:o_trunc) mode)
            (write-fd out octets)
            (posix-call (sb-posix:fchmod out mode)))
          (length octets))))))

(defun make-dir (path)
  (unix-call (sb-unix:unix-mkdir (native-path path) #o777))
  nil)

(defun fs-create-dir (path) (io-result (make-dir path)))

(defun fs-create-dir-all (path)
  "fs::create_dir_all: PATH and whatever of its parents is missing. It is no
error for them to be there already."
  (io-result
    (labels ((there-p (path) (path-type-p path #'file-type-dir-p))
             (make (path)
               (unless (zerop (length (os-text path)))
                 (handler-case (make-dir path)
                   (io-failure (failure)
                     (let ((e (io-failure-error failure)))
                       (cond ((eq (io-error-kind e) :not-found)
                              (let ((parent (fs-path-parent path)))
                                (if (some-p parent)
                                    (make (some-value parent))
                                    (io-fail (library-error :uncategorized
                                                            "failed to create whole tree"))))
                              (handler-case (make-dir path)
                                (io-failure (failure)
                                  (unless (there-p path) (error failure)))))
                             ((there-p path))
                             (t (error failure)))))))))
      (make path)
      nil)))

(defun fs-remove-file (path)
  (io-result (unix-call (sb-unix:unix-unlink (native-path path))) nil))

(defun remove-dir (path)
  (posix-call (sb-posix:rmdir (native-path path)))
  nil)

(defun fs-remove-dir (path) (io-result (remove-dir path)))

(defun fs-rename (from to)
  (io-result (unix-call (sb-unix:unix-rename (native-path from) (native-path to))) nil))

(defun directory-names (path)
  "The names in the directory PATH, in the order the system gives them."
  (let ((dir (posix-call (sb-posix:opendir (native-path path)))))
    (unwind-protect
         (loop for entry = (posix-call (sb-posix:readdir dir))
               until (sb-alien:null-alien entry)
               for name = (sb-posix:dirent-name entry)
               unless (member name '("." "..") :test #'string=)
                 collect name)
      (sb-posix:closedir dir))))

(defstruct (dir-entry (:constructor make-dir-entry (dir name)) (:copier nil))
  dir                                   ; the text of the directory's path, as it was asked for
  name)

(defun dir-entry-path (entry)
  (fs-path-join (dir-entry-dir entry) (dir-entry-name entry)))

(defun dir-entry-ino (entry)
  "DirEntryExt::ino. Rust has it from the directory: where the entry is gone by
now, it is of what was there."
  (handler-case (fs-meta-ino (path-meta (dir-entry-path entry)))
    (io-failure () 0)))

(defun fs-read-dir (path)
  "fs::read_dir: an iterator over what is in the directory, each entry as an
io::Result<DirEntry>."
  (io-result
    (let ((dir (own-text path)))
      (list-iter (mapcar (lambda (name) (ok (make-dir-entry dir name)))
                         (directory-names path))))))

(setf (get :dir-entry 'debug-writer)
      (lambda (entry stream indent)
        (declare (ignore indent))
        (write-string "DirEntry(" stream)
        (write-quoted (os-text (dir-entry-path entry)) stream)
        (write-string ")" stream)))

(defun fs-remove-dir-all (path)
  "fs::remove_dir_all: the directory and everything in it. A symbolic link
is taken away, not followed."
  (io-result
    (labels ((sweep (path)
               (cond ((file-type-dir-p (fs-meta-file-type (path-meta path)))
                      (dolist (name (directory-names path))
                        (sweep (joined-text (os-text path) name)))
                      (remove-dir path))
                     (t (unix-call (sb-unix:unix-unlink (native-path path)))))))
      (sweep path)
      nil)))

(defun fs-file-type (path)
  "What kind of thing PATH is; a symbolic link is one, wherever it leads."
  (io-result (fs-meta-file-type (path-meta path))))

(defun fs-metadata (path) (io-result (path-meta path t)))
(defun fs-symlink-metadata (path) (io-result (path-meta path)))

(defun fs-exists (path)
  "fs::exists => Ok(true) or Ok(false), or Err when there is no telling."
  (io-result
    (handler-case (progn (path-meta path t) t)
      (io-failure (failure)
        (if (eq (io-error-kind (io-failure-error failure)) :not-found)
            nil
            (error failure))))))

(defun fs-canonicalize (path)
  (io-result (make-fs-path (unix-call (sb-unix:unix-realpath (native-path path))))))

(defun fs-read-link (path)
  (io-result (make-fs-path (unix-call (sb-unix:unix-readlink (native-path path))))))

(defun fs-symlink (original link)
  "std::os::unix::fs::symlink"
  (io-result
    (posix-call (sb-posix:symlink (native-path original) (native-path link)))
    nil))

(defun fs-hard-link (original link)
  (io-result
    (posix-call (sb-posix:link (native-path original) (native-path link)))
    nil))

(defun current-exe ()
  "std::env::current_exe: the program itself; of one that is run by clrust
and was not made into an executable, that is SBCL."
  (io-result (make-fs-path (namestring (truename (or sb-ext:*runtime-pathname* (first *args*)))))))

(defun current-dir ()
  "std::env::current_dir"
  (io-result (make-fs-path (sb-unix:posix-getcwd))))

(defun fs-path-absolute (path)
  "std::path::absolute: PATH from the root, and nothing looked up but where the
program is. What stands for nothing in it goes, `.` and the second `/` of two,
and a `..` stays, since what is before it may be a link. POSIX leaves it to the
system what two at the start mean, and no more than two; and a `/` at the end
says that it is a directory."
  (io-result
    (let* ((text (os-text path)) (n (length text)))
      (when (zerop n)
        (io-fail (library-error :invalid-input "cannot make an empty path absolute")))
      (let* ((from-root (char= (char text 0) #\/))
             (slashes (or (position #\/ text :test #'char/=) n))
             (names (loop for (kind start end) in (fs-path-parts text)
                          unless (member kind '(:root :cur)) collect (subseq text start end)))
             (whole (cond ((not from-root) (sb-unix:posix-getcwd))
                          ((= slashes 2) "//")
                          (t "/"))))
        (dolist (name names) (setf whole (joined-text whole name)))
        (when (and names (char= (char text (1- n)) #\/))
          (setf whole (concatenate 'string whole "/")))
        (make-fs-path (coerce whole 'simple-string))))))

(defun split-paths (text)
  "env::split_paths: each of the paths in TEXT that has a `:` between them."
  (let ((text (os-text text)) (start 0))
    (list-iter (loop for end = (position #\: text :start start)
                     collect (make-fs-path (subseq text start end))
                     while end
                     do (setf start (1+ end))))))

(defun join-paths (paths)
  "env::join_paths: the text that SPLIT-PATHS takes PATHS from. An Err if there
is a `:` in one of them."
  (let ((texts '()))
    (do-iter (path paths) (push (os-text path) texts))
    (if (cl:some (lambda (text) (find #\: text)) texts)
        (err :join-paths-error)
        (ok (to-string (format nil "~{~A~^:~}" (nreverse texts)))))))

(defun home-dir ()
  "std::env::home_dir: what HOME says, or else what the system has of whoever
runs this."
  (let ((home (or (sb-ext:posix-getenv "HOME")
                  (ignore-errors
                   (sb-posix:passwd-dir (sb-posix:getpwuid (sb-posix:getuid)))))))
    (if home (some (make-fs-path home)) :none)))

(defun set-current-dir (path)
  "std::env::set_current_dir. (Lisp has a directory of its own that a file is
looked for from.)"
  (io-result
    (posix-call (sb-posix:chdir (native-path path)))
    (setf *default-pathname-defaults* #p"")
    nil))

;;; std::env's variables. VarError says why one could not be read: it is
;;; :NOT-PRESENT, or a NotUnicode around what the variable held instead of
;;; text, an OsString.

(defstruct (var-error-not-unicode (:include rust-object) (:conc-name nil)
                                  (:constructor %make-var-error-not-unicode (var-error-not-unicode-0))
                                  (:predicate nil) (:copier nil))
  (var-error-not-unicode-0 (missing-field) :type string))

(deftype var-error () '(or (member :not-present) var-error-not-unicode))

(defun var-error-display (e formatter)
  "`impl Display for VarError`: found through the registry, as one of yours is."
  (let ((stream (formatter-stream formatter)))
    (cond ((eq e :not-present) (write-string "environment variable not found" stream))
          (t (write-string "environment variable was not valid unicode: " stream)
             (write-quoted (var-error-not-unicode-0 e) stream))))
  (ok nil))

(setf (getf (get 'var-error 'rust-impls) :display) 'var-error-display
      ;; (and where PRINC looks, which is under the name of what it is given)
      (getf (get 'var-error-not-unicode 'rust-impls) :display) 'var-error-display)

(defvar *more-environment* '()
  "What is in the environment besides, for what runs now: ((NAME . VALUE) ...).
It comes before what the process has. A procedural macro is told so which
package it is called in.")

(defun env-octets (name)
  "The bytes that the environment has for the variable NAME, or NIL. (One with
a NUL in it, or that is not all Unicode, is the name of none here.)"
  (when (or (find (code-char 0) name) (strange-text-p name))
    (return-from env-octets nil))
  (let ((more (assoc name *more-environment* :test #'string=)))
    (when more
      (return-from env-octets (sb-ext:string-to-octets (cdr more) :external-format :utf-8))))
  (let ((found (sb-alien:alien-funcall
                (sb-alien:extern-alien "getenv" (function sb-sys:system-area-pointer
                                                          (sb-alien:c-string :external-format :utf-8)))
                (coerce name 'simple-string))))
    (unless (zerop (sb-sys:sap-int found))
      (let* ((size (loop for i from 0 until (zerop (sb-sys:sap-ref-8 found i)) finally (return i)))
             (octets (make-array size :element-type '(unsigned-byte 8))))
        (dotimes (i size octets)
          (setf (aref octets i) (sb-sys:sap-ref-8 found i)))))))

(defun env-var (name)
  "std::env::var: what the variable NAME is set to, as a Result<String,
VarError>. A name with a NUL in it is the name of no variable."
  (let ((octets (env-octets (os-text name))))
    (cond ((null octets) (err :not-present))
          ((utf8-decode octets) (ok (to-string (utf8-decode octets))))
          (t (err (%make-var-error-not-unicode (os-from-bytes octets)))))))

(defun env-var-os (name)
  "std::env::var_os: an Option of what the variable NAME is set to."
  (let ((octets (env-octets (os-text name))))
    (if octets (some (os-from-bytes octets)) :none)))

(defun env-vars ()
  "std::env::vars: the name of each variable that there is, with what it is set to."
  (append
   (loop for (name . value) in *more-environment*
         collect (vector (to-string name) (to-string value)))
   (loop for entry in (sb-ext:posix-environ)
         for cut = (position #\= entry :start (min 1 (length entry)))
         for name = (and cut (subseq entry 0 cut))
         when (and cut (not (assoc name *more-environment* :test #'string=)))
           collect (vector (to-string name) (to-string (subseq entry (1+ cut)))))))

(defun env-set-var (name value)
  "std::env::set_var, which panics where the system will not have it."
  (handler-case
      (posix-call (sb-posix:setenv (native-path name) (native-path value) 1))
    (io-failure (failure)
      (panic "failed to set environment variable `~A` to `~A`: ~A"
             (debug-string (os-text name) :str) (debug-string (os-text value) :str)
             (io-error-text (io-failure-error failure)))))
  nil)

(defun env-remove-var (name)
  "std::env::remove_var: no failure if there was no such variable."
  (handler-case
      (posix-call (sb-posix:unsetenv (native-path name)))
    (io-failure (failure)
      (panic "failed to remove environment variable `~A`: ~A"
             (debug-string (os-text name) :str)
             (io-error-text (io-failure-error failure)))))
  nil)

#+darwin
(defun darwin-temp-dir ()
  "The user's own directory for temporary files, as confstr(3) reports it, or NIL."
  (sb-alien:with-alien ((buffer (array sb-alien:char 1024)))
    (let ((size (sb-alien:alien-funcall
                 (sb-alien:extern-alien "confstr" (function sb-alien:unsigned-long sb-alien:int
                                                            (* sb-alien:char) sb-alien:unsigned-long))
                 65537                  ; _CS_DARWIN_USER_TEMP_DIR
                 (sb-alien:cast buffer (* sb-alien:char)) 1024)))
      (and (<= 1 size 1024)
           (sb-alien:cast buffer sb-alien:c-string)))))

(defun temp-dir ()
  "std::env::temp_dir: what TMPDIR says, even if that is nothing. Without
one it is the user's own temporary directory where the system keeps such a
thing, which macOS does, and /tmp."
  (make-fs-path (or (sb-ext:posix-getenv "TMPDIR")
                    #+darwin (darwin-temp-dir)
                    "/tmp")))

;;; ------------------------------------------------------------------
;;; {:?} for the rest

(loop for (type . text) in '((:empty . "Empty") (:sink . "Sink") (:repeat . "Repeat { .. }")
                             (:stdin . "Stdin { .. }") (:stdout . "Stdout { .. }")
                             (:stderr . "Stderr { .. }") (:stdin-lock . "StdinLock { .. }")
                             (:stdout-lock . "StdoutLock { .. }")
                             (:stderr-lock . "StderrLock { .. }"))
      do (let ((text text))
           (setf (get type 'debug-writer)
                 (lambda (value stream indent)
                   (declare (ignore value indent))
                   (write-string text stream)))))

(defun bare-bytes-p (value type)
  "Is VALUE, which a BufReader of something of the type TYPE is, bytes in
memory with nothing around them: a `&[u8]`, and not a Cursor?"
  (loop while (member (and (consp type) (car type)) '(:ref :box))
        do (setf type (car (last type))))
  (and (byte-reader-p value)
       (not (eq (and (consp type) (car type)) :std))))

(defun write-wrapped (inner type stream indent)
  "INNER, what a reader or a writer of the library's was made around, as `{:?}`
shows it: a value of TYPE, which if it is an enum is in a DYN-BOX."
  (write-debug (if (eq (and (consp type) (first type)) :dyn) inner (dyn-value inner))
               type stream indent))

(defun write-wrapper (name label)
  "How a BufReader or a BufWriter prints: around what it wraps."
  (lambda (value type stream indent)
    (write-items stream indent name "}"
                 (list (cons label (lambda (stream indent)
                                     (if (bare-bytes-p value (third type))
                                         (write-debug (byte-reader-data value) '(:slice :u8)
                                                      stream indent)
                                         (write-wrapped (reader-inner value) (third type)
                                                        stream indent))))
                       (cons "buffer" (lambda (stream indent)
                                        (declare (ignore indent))
                                        ;; (only around a reader of the program's own is
                                        ;; anything held back: see BUFFERED)
                                        (if (buffered-p value)
                                            (format stream "~D/~D" (buffered-held value)
                                                    (buffered-capacity value))
                                            (write-string "0/8192" stream)))))
                 :braces t)))

;; (a row that is one of several to be written, or read into, shows as the row)
(dolist (type '(:io-slice :io-slice-mut))
  (setf (get type 'debug-writer)
        (lambda (row stream indent) (write-debug row '(:slice :u8) stream indent))))

(defun write-limited (limited type stream indent)
  "How a Take prints."
  (flet ((shown (number)
           (lambda (stream indent) (declare (ignore indent)) (format stream "~D" number))))
    (write-items stream indent "Take" "}"
                 (list (cons "inner" (lambda (stream indent)
                                       (write-wrapped (limited-from limited) (third type)
                                                      stream indent)))
                       (cons "len" (shown (limited-length limited)))
                       (cons "limit" (shown (limited-limit limited))))
                 :braces t)))

(setf (get 'take 'debug-writer) #'write-limited
      (get 'buf-reader 'debug-writer) (write-wrapper "BufReader" "reader")
      (get 'buf-writer 'debug-writer) (write-wrapper "BufWriter" "writer")
      (get 'cursor 'debug-writer)
      (lambda (cursor type stream indent)
        (write-items stream indent "Cursor" "}"
                     (list (cons "inner" (lambda (stream indent)
                                           (write-debug (cursor-inner cursor) (third type)
                                                        stream indent)))
                           (cons "pos" (lambda (stream indent)
                                         (declare (ignore indent))
                                         (format stream "~D" (byte-reader-pos cursor)))))
                     :braces t)))
