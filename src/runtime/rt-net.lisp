;;;; rt-net.lisp -- std::net: addresses, and connections over TCP
;;;;
;;;; A TcpStream and a TcpListener are sockets of SBCL's own module for them,
;;;; sb-bsd-sockets (docs/adr/0038): what that has is what is called, and a
;;;; socket goes from Rust to Lisp and back as it is. It is read from and
;;;; written to as a reader and a writer of the program's own are, by one
;;;; `read` or `write` at a time with nothing held back (OWN-IO, in
;;;; rt-io.lisp).
;;;;
;;;; An address is a number: an Ipv4Addr of 32 bits, an Ipv6Addr of 128. A
;;;; SocketAddrV4 is one with the 16 bits of its port after it, and a
;;;; SocketAddrV6 has its flow information and its scope after that, of 32
;;;; bits each. So two are equal, and in order, as the numbers are. An IpAddr
;;;; and a SocketAddr are enums, whose variants hold one of these.

(in-package :clrust.runtime)

;;; ------------------------------------------------------------------
;;; The enums, which types.lisp declares as Rust sees them

(macrolet ((define (name accessor constructor type)
             `(defstruct (,name (:include rust-object) (:conc-name nil)
                                (:constructor ,constructor (,accessor))
                                (:predicate nil) (:copier nil))
                (,accessor (missing-field) :type ,type))))
  (define ip-addr-v4 ip-addr-v4-0 make-ip-addr-v4 (unsigned-byte 32))
  (define ip-addr-v6 ip-addr-v6-0 make-ip-addr-v6 (unsigned-byte 128))
  (define socket-addr-v4 socket-addr-v4-0 make-socket-addr-v4 (unsigned-byte 48))
  (define socket-addr-v6 socket-addr-v6-0 make-socket-addr-v6 (unsigned-byte 208)))

(deftype ip-addr () '(or ip-addr-v4 ip-addr-v6))
(deftype socket-addr () '(or socket-addr-v4 socket-addr-v6))

;;; ------------------------------------------------------------------
;;; The numbers, and the parts of them

(defun number-of-parts (parts bits)
  "The number whose digits are PARTS, a vector, each of so many BITS, the
highest first."
  (reduce (lambda (number part) (logior (ash number bits) part)) parts :initial-value 0))

(defun parts-of-number (number count bits)
  "The other way: the COUNT digits of NUMBER, a Rust array."
  (let ((parts (make-array count)))
    (loop for i downfrom (1- count) to 0
          for rest = number then (ash rest (- bits))
          do (setf (aref parts i) (ldb (byte bits 0) rest)))
    parts))

(defun ipv4-from-octets (octets) (number-of-parts octets 8))
(defun ipv4-octets (ip) (parts-of-number ip 4 8))
(defun ipv6-from-octets (octets) (number-of-parts octets 8))
(defun ipv6-octets (ip) (parts-of-number ip 16 8))
(defun ipv6-from-segments (segments) (number-of-parts segments 16))
(defun ipv6-segments (ip) (parts-of-number ip 8 16))

(defun ip-from-octets (octets)
  "IpAddr::from, of four octets or of sixteen."
  (if (= (length octets) 4)
      (make-ip-addr-v4 (ipv4-from-octets octets))
      (make-ip-addr-v6 (ipv6-from-octets octets))))

(defun ip-from-segments (segments) (make-ip-addr-v6 (ipv6-from-segments segments)))

(defun socket-v4-new (ip port) (logior (ash ip 16) port))
(defun socket-v4-ip (address) (ash address -16))
(defun socket-v4-port (address) (ldb (byte 16 0) address))

(defun socket-v6-new (ip port flow-info scope-id)
  (logior (ash ip 80) (ash port 64) (ash flow-info 32) scope-id))
(defun socket-v6-ip (address) (ash address -80))
(defun socket-v6-port (address) (ldb (byte 16 64) address))
(defun socket-v6-flow-info (address) (ldb (byte 32 32) address))
(defun socket-v6-scope-id (address) (ldb (byte 32 0) address))

(defun socket-addr-new (ip port)
  "SocketAddr::new, of an IpAddr"
  (etypecase ip
    (ip-addr-v4 (make-socket-addr-v4 (socket-v4-new (ip-addr-v4-0 ip) port)))
    (ip-addr-v6 (make-socket-addr-v6 (socket-v6-new (ip-addr-v6-0 ip) port 0 0)))))

;;; ------------------------------------------------------------------
;;; Addresses as text

(defun ipv4-text (ip) (format nil "~{~D~^.~}" (coerce (ipv4-octets ip) 'list)))

(defun longest-zeros (segments)
  "Where the longest run of noughts in SEGMENTS begins and ends, the first of
those that are as long. A single nought is no run: NIL."
  (let ((best-start nil) (best-end 0) (i 0) (n (length segments)))
    (loop while (< i n)
          do (let ((end (or (position 0 segments :start i :test-not #'eql) n)))
               (when (and (> (- end i) 1)
                          (or (null best-start) (> (- end i) (- best-end best-start))))
                 (setf best-start i best-end end))
               (setf i (1+ end))))
    (and best-start (values best-start best-end))))

(defun ipv6-text (ip)
  "IP as rustc writes it: its segments in hexadecimal, with `::` for the
longest run of noughts; and an IPv4 address in it as that, after `::ffff:`."
  (if (= (ash ip -32) #xffff)
      (format nil "::ffff:~A" (ipv4-text (ldb (byte 32 0) ip)))
      (let ((segments (ipv6-segments ip)))
        (flet ((written (start end)
                 (format nil "~(~{~X~^:~}~)" (coerce (subseq segments start end) 'list))))
          (multiple-value-bind (start end) (longest-zeros segments)
            (if start
                (format nil "~A::~A" (written 0 start) (written end 8))
                (written 0 8)))))))

(defun socket-v4-text (address)
  (format nil "~A:~D" (ipv4-text (socket-v4-ip address)) (socket-v4-port address)))

(defun socket-v6-text (address)
  (let ((scope (socket-v6-scope-id address)))
    (format nil "[~A~:[%~D~;~*~]]:~D" (ipv6-text (socket-v6-ip address))
            (zerop scope) scope (socket-v6-port address))))

(defun ip-addr-text (ip)
  (etypecase ip
    (ip-addr-v4 (ipv4-text (ip-addr-v4-0 ip)))
    (ip-addr-v6 (ipv6-text (ip-addr-v6-0 ip)))))

(defun socket-addr-text (address)
  (etypecase address
    (socket-addr-v4 (socket-v4-text (socket-addr-v4-0 address)))
    (socket-addr-v6 (socket-v6-text (socket-addr-v6-0 address)))))

;; {} and {:?} print the same, and take a width.
(loop for (type text) in '((:ipv4-addr ipv4-text) (:ipv6-addr ipv6-text)
                           (:socket-addr-v4 socket-v4-text) (:socket-addr-v6 socket-v6-text))
      do (let ((text text))
           (setf (get type 'display-text) text
                 (get type 'debug-writer) (lambda (address stream indent)
                                            (declare (ignore indent))
                                            (write-string (debug-padded (funcall text address))
                                                          stream)))))

(defun ip-addr-show (ip formatter) (fmt-pad formatter (ip-addr-text ip)))
(defun socket-addr-show (address formatter) (fmt-pad formatter (socket-addr-text address)))

;;; ------------------------------------------------------------------
;;; What the `hash` of an address feeds: the number whose bytes are, in the
;;; order that this machine has them in memory, those of the address

(defun hash-address (address type state)
  (flet ((feed-ip (ip size type)
           (hasher-feed-as state (loop for i below size
                                       sum (ash (ldb (byte 8 (* 8 i)) ip) (* 8 (- size i 1))))
                           type)))
    (ecase type
      (:ipv4-addr (feed-ip address 4 :u32))
      (:ipv6-addr (feed-ip address 16 :u128))
      (:socket-addr-v4 (feed-ip (socket-v4-ip address) 4 :u32)
       (hasher-feed-as state (socket-v4-port address) :u16))
      (:socket-addr-v6 (feed-ip (socket-v6-ip address) 16 :u128)
       (hasher-feed-as state (socket-v6-port address) :u16)
       (hasher-feed-as state (socket-v6-flow-info address) :u32)
       (hasher-feed-as state (socket-v6-scope-id address) :u32))))
  nil)

(defun hash-either-address (address state)
  "The `hash` of an IpAddr and of a SocketAddr: which variant, and what it holds."
  (flet ((feed (index held type)
           (hasher-feed-as state index :isize)
           (hash-address held type state)))
    (etypecase address
      (ip-addr-v4 (feed 0 (ip-addr-v4-0 address) :ipv4-addr))
      (ip-addr-v6 (feed 1 (ip-addr-v6-0 address) :ipv6-addr))
      (socket-addr-v4 (feed 0 (socket-addr-v4-0 address) :socket-addr-v4))
      (socket-addr-v6 (feed 1 (socket-addr-v6-0 address) :socket-addr-v6)))))

;; (under the name of the enum, where the compiler looks, and of each variant,
;; which is what a value says of itself)
(loop for (show . names) in '((ip-addr-show ip-addr ip-addr-v4 ip-addr-v6)
                              (socket-addr-show socket-addr socket-addr-v4 socket-addr-v6))
      do (dolist (name names)
           (setf (getf (get name 'rust-impls) :display) show
                 (getf (get name 'rust-impls) :debug) show
                 (getf (get name 'rust-impls) :hash) 'hash-either-address)))

;;; ------------------------------------------------------------------
;;; Addresses read from text
;;;
;;; Each READ- function reads what it is named after from TEXT at the place
;;; AT, and gives it and the place after it; or NIL, where it is not there.

(defun read-digits (text at &key (radix 10) most limit (noughts t))
  "A number in RADIX of at most MOST digits that is not over LIMIT. Without
NOUGHTS it has none before its first digit."
  (let ((end (or (position-if-not (lambda (c) (and (char< c (code-char 128)) (digit-char-p c radix)))
                                  text :start (min at (length text)))
                 (length text))))
    (when (and (> end at)
               (or (null most) (<= (- end at) most))
               (or noughts (= (- end at) 1) (char/= (char text at) #\0)))
      (let ((number (parse-integer text :start at :end end :radix radix)))
        (and (<= number limit) (values number end))))))

(defun read-mark (text at mark)
  "The place after MARK, a character, if it is there."
  (and at (< at (length text)) (char= (char text at) mark) (1+ at)))

(defun read-ipv4 (text at)
  (let ((octets '()))
    (dotimes (i 4 (values (ipv4-from-octets (reverse octets)) at))
      (when (plusp i)
        (setf at (or (read-mark text at #\.) (return nil))))
      (multiple-value-bind (octet end) (read-digits text at :most 3 :limit 255 :noughts nil)
        (unless octet (return nil))
        (push octet octets)
        (setf at end)))))

(defun read-segments (text at most)
  "At most MOST segments of an IPv6 address, with colons between them; the
last two may be written as an IPv4 address. => a list, the place after them,
and whether they end so"
  (let ((segments '()))
    (loop for count from 0 below most
          for start = (if (zerop count) at (read-mark text at #\:))
          while start
          do (when (< count (1- most))
               (multiple-value-bind (ip end) (read-ipv4 text start)
                 (when ip
                   (return-from read-segments
                     (values (append (reverse segments)
                                     (list (ldb (byte 16 16) ip) (ldb (byte 16 0) ip)))
                             end t)))))
             (multiple-value-bind (segment end) (read-digits text start :radix 16 :most 4 :limit #xffff)
               (unless segment (return))
               (push segment segments)
               (setf at end)))
    (values (reverse segments) at nil)))

(defun read-ipv6 (text at)
  (multiple-value-bind (head at dotted) (read-segments text at 8)
    (if (= (length head) 8)
        (values (ipv6-from-segments head) at)
        ;; `::` stands for one nought or more
        (let ((gap (and (not dotted) (read-mark text (read-mark text at #\:) #\:))))
          (when gap
            (multiple-value-bind (tail end) (read-segments text gap (- 7 (length head)))
              (let ((noughts (make-list (- 8 (length head) (length tail)) :initial-element 0)))
                (values (ipv6-from-segments (append head noughts tail)) end))))))))

(defun read-port (text at)
  (let ((at (read-mark text at #\:)))
    (and at (read-digits text at :limit #xffff))))

(defun read-socket-v4 (text at)
  (multiple-value-bind (ip at) (read-ipv4 text at)
    (when ip
      (multiple-value-bind (port at) (read-port text at)
        (and port (values (socket-v4-new ip port) at))))))

(defun read-socket-v6 (text at)
  (let ((at (read-mark text at #\[)) (scope 0))
    (when at
      (multiple-value-bind (ip at) (read-ipv6 text at)
        (when ip
          (let ((percent (read-mark text at #\%)))
            (when percent
              (multiple-value-setq (scope at) (read-digits text percent :limit #xffffffff))
              (unless scope (return-from read-socket-v6 nil))))
          (let ((at (read-mark text at #\])))
            (when at
              (multiple-value-bind (port at) (read-port text at)
                (and port (values (socket-v6-new ip port 0 scope) at))))))))))

(defun read-whole (reader text)
  "What READER, one of these, reads from TEXT, if that is all there is."
  (multiple-value-bind (value end) (funcall reader text 0)
    (and value (= end (length text)) value)))

(defun ip-of-text (text)
  "The IpAddr that TEXT is, or NIL."
  (let ((v4 (read-whole #'read-ipv4 text)))
    (if v4
        (make-ip-addr-v4 v4)
        (let ((v6 (read-whole #'read-ipv6 text))) (and v6 (make-ip-addr-v6 v6))))))

(defun socket-addr-of-text (text)
  "The SocketAddr that TEXT is, or NIL."
  (let ((v4 (read-whole #'read-socket-v4 text)))
    (if v4
        (make-socket-addr-v4 v4)
        (let ((v6 (read-whole #'read-socket-v6 text))) (and v6 (make-socket-addr-v6 v6))))))

;;; `text.parse::<Ipv4Addr>()` and the like. An AddrParseError is a keyword
;;; that says what the text is not.

(defun address-result (address kind) (if address (ok address) (err kind)))
(defun ipv4-from-str (text) (address-result (read-whole #'read-ipv4 text) :ipv4))
(defun ipv6-from-str (text) (address-result (read-whole #'read-ipv6 text) :ipv6))
(defun ip-from-str (text) (address-result (ip-of-text text) :ip))
(defun socket-v4-from-str (text) (address-result (read-whole #'read-socket-v4 text) :socket-v4))
(defun socket-v6-from-str (text) (address-result (read-whole #'read-socket-v6 text) :socket-v6))
(defun socket-addr-from-str (text) (address-result (socket-addr-of-text text) :socket))

(defparameter *address-kinds*
  '((:ip "Ip" "IP address") (:ipv4 "Ipv4" "IPv4 address") (:ipv6 "Ipv6" "IPv6 address")
    (:socket "Socket" "socket address") (:socket-v4 "SocketV4" "IPv4 socket address")
    (:socket-v6 "SocketV6" "IPv6 socket address"))
  "What an AddrParseError says that a text is not: as {:?} has it, and as {} does.")

(setf (get :addr-parse-error 'display-text)
      (lambda (kind) (format nil "invalid ~A syntax" (third (assoc kind *address-kinds*))))
      (get :addr-parse-error 'debug-writer)
      (lambda (kind stream indent)
        (write-items stream indent "AddrParseError(" ")"
                     (list (cons nil (lambda (stream indent)
                                       (declare (ignore indent))
                                       (write-string (debug-padded (second (assoc kind *address-kinds*)))
                                                     stream)))))))

;;; ------------------------------------------------------------------
;;; What sb-bsd-sockets signals, as an io::Error

(defmacro socket-result (&body body)
  "IO-RESULT, of BODY, which calls what SBCL has for sockets."
  `(io-result
     (handler-case (progn ,@body)
       (sb-bsd-sockets:socket-error (failure)
         (io-fail (os-error (sb-bsd-sockets::socket-error-errno failure)))))))

(defun lookup-failure (failure)
  "The io::Error for FAILURE, of SBCL's to find the addresses of a name."
  (let ((code (slot-value failure 'sb-bsd-sockets::errno)))
    (io-error-custom :uncategorized
                     (format nil "failed to lookup address information: ~A"
                             (sb-alien:alien-funcall
                              (sb-alien:extern-alien "gai_strerror" (function sb-alien:c-string sb-alien:int))
                              code)))))

;;; ------------------------------------------------------------------
;;; ToSocketAddrs: what may stand where an address is wanted

(defun host-addrs (host port)
  "The SocketAddrs of HOST, text, with PORT: of the one address that it is,
or of each that the system has for it as a name, those of IPv4 first."
  (let ((ip (ip-of-text host)))
    (if ip
        (list (socket-addr-new ip port))
        (handler-case
            (loop for entry in (multiple-value-list (sb-bsd-sockets:get-host-by-name host))
                  when entry
                    append (loop for octets in (remove-duplicates (sb-bsd-sockets:host-ent-addresses entry)
                                                                  :test #'equalp)
                                 collect (socket-addr-new (ip-from-octets octets) port)))
          (sb-bsd-sockets:name-service-error (failure) (io-fail (lookup-failure failure)))))))

(defun addrs-iter (addrs) (vec-iter (coerce addrs 'vector)))

(defun host-socket-addrs (host port)
  "`to_socket_addrs` of (HOST, PORT), a pair with text in it"
  (io-result (addrs-iter (host-addrs host port))))

(defun text-socket-addrs (text)
  "`to_socket_addrs` of TEXT: an address and a port, or a name and a port"
  (io-result
    (let ((address (socket-addr-of-text text)))
      (addrs-iter
       (if address
           (list address)
           (let* ((colon (or (position #\: text :from-end t)
                             (io-fail (library-error :invalid-input "invalid socket address"))))
                  (port (parse-int (subseq text (1+ colon)) 16 nil)))
             (host-addrs (subseq text 0 colon)
                         (if (ok-p port)
                             (ok-value port)
                             (io-fail (library-error :invalid-input "invalid port value"))))))))))

;;; ------------------------------------------------------------------
;;; Sockets

(defun socket-end (address)
  "The host and the port of ADDRESS, a SocketAddr, as sb-bsd-sockets has
them. (It has no place for a scope or for flow information.)"
  (etypecase address
    (socket-addr-v4 (let ((v4 (socket-addr-v4-0 address)))
                      (values (octets-of (ipv4-octets (socket-v4-ip v4))) (socket-v4-port v4))))
    (socket-addr-v6 (let ((v6 (socket-addr-v6-0 address)))
                      (values (octets-of (ipv6-octets (socket-v6-ip v6))) (socket-v6-port v6))))))

(defun addr-of-end (host port)
  "The other way: the SocketAddr of HOST and PORT."
  (if (vectorp port)
      (io-fail (io-error-custom :invalid-input "invalid argument"))
      (socket-addr-new (ip-from-octets host) port)))

(defun call-with-new-socket (address function)
  "Call FUNCTION with a socket for what is at ADDRESS, and with the host and
the port of that. => the socket, which is shut if FUNCTION fails"
  (let ((socket (make-instance (etypecase address
                                 (socket-addr-v4 'sb-bsd-sockets:inet-socket)
                                 (socket-addr-v6 'sb-bsd-sockets:inet6-socket))
                               :type :stream :protocol :tcp))
        (done nil))
    (unwind-protect (multiple-value-bind (host port) (socket-end address)
                      (funcall function socket host port)
                      (setf done t)
                      socket)
      (unless done (shut-socket socket)))))

(defun first-that-works (addrs open)
  "What OPEN gives for the first of ADDRS that it does not fail for."
  (let ((failure (library-error :invalid-input "could not resolve to any addresses")))
    (loop for address across addrs
          do (let ((result (funcall open address)))
               (if (ok-p result)
                   (return-from first-that-works result)
                   (setf failure (err-value result)))))
    (err failure)))

(defun shut-socket (socket)
  "The owner of SOCKET is done with it: whoever is at the other end is told."
  (ignore-errors (sb-bsd-sockets:socket-close socket))
  nil)

(defun some-time (duration)
  "DURATION, which has to be some time."
  (if (zerop duration)
      (io-fail (library-error :invalid-input "cannot set a 0 duration timeout"))
      duration))

(defun connect-socket (socket host port duration)
  "Connect SOCKET, within DURATION if that is not NIL."
  (when duration (setf (sb-bsd-sockets:non-blocking-mode socket) t))
  (handler-case (sb-bsd-sockets:socket-connect socket host port)
    (sb-bsd-sockets:socket-error (failure)
      ;; (a signal, such as the one before a collection, leaves it under way too)
      (unless (member (sb-bsd-sockets::socket-error-errno failure)
                      (list sockint::einprogress sockint::eintr))
        (error failure))
      (unless (sb-sys:wait-until-fd-usable (sb-bsd-sockets:socket-file-descriptor socket) :output
                                           (and duration (/ duration +nanos-per-sec+)) nil)
        (io-fail (library-error :timed-out "connection timed out")))
      (let ((code (sb-bsd-sockets:sockopt-error socket)))
        (unless (zerop code) (io-fail (os-error code))))))
  (when duration (setf (sb-bsd-sockets:non-blocking-mode socket) nil)))

(defun tcp-connect-to (address duration)
  (yield-output)
  (socket-result
    (call-with-new-socket address (lambda (socket host port)
                                    (connect-socket socket host port duration)))))

(defun tcp-connect (addrs)
  "TcpStream::connect, to the first of ADDRS that takes it"
  (first-that-works addrs (lambda (address) (tcp-connect-to address nil))))

(defun tcp-connect-timeout (address duration)
  "TcpStream::connect_timeout"
  (if (zerop duration)
      (io-result (some-time duration))
      (tcp-connect-to address duration)))

(defun tcp-bind (addrs)
  "TcpListener::bind, to the first of ADDRS that is free"
  (first-that-works addrs
                    (lambda (address)
                      (socket-result
                        (call-with-new-socket
                         address (lambda (socket host port)
                                   (setf (sb-bsd-sockets:sockopt-reuse-address socket) t)
                                   (sb-bsd-sockets:socket-bind socket host port)
                                   (sb-bsd-sockets:socket-listen socket 128)))))))

(defmacro when-ready (&body body)
  "The values of BODY, which calls one of sb-bsd-sockets that gives NIL when
the system would have it wait, or a signal came. After a signal, which is
SBCL's own here, it is called again."
  (let ((values (gensym "VALUES")))
    `(loop
       (let ((,values (multiple-value-list (progn ,@body))))
         (when (first ,values) (return (values-list ,values)))
         (let ((code (sb-alien:get-errno)))
           (unless (= code sockint::eintr) (io-fail (os-error code))))))))

(defun tcp-accept (listener)
  "TcpListener::accept => the stream, and who is at the other end"
  (yield-output)
  (socket-result
    (multiple-value-bind (socket host port)
        (when-ready (sb-bsd-sockets:socket-accept listener))
      (vector socket (addr-of-end host port)))))

(defun tcp-incoming (listener)
  "TcpListener::incoming: each that connects, for as long as anyone asks"
  (make-iter (lambda ()
               (let ((accepted (tcp-accept listener)))
                 (if (ok-p accepted) (ok (svref (ok-value accepted) 0)) accepted)))))

(defun tcp-local-addr (socket)
  (socket-result (multiple-value-call #'addr-of-end (sb-bsd-sockets:socket-name socket))))

(defun tcp-peer-addr (socket)
  (socket-result (multiple-value-call #'addr-of-end (sb-bsd-sockets:socket-peername socket))))

(defun tcp-shutdown (socket how)
  (socket-result
    (sb-bsd-sockets:socket-shutdown socket :direction (ecase how
                                                        (:read :input)
                                                        (:write :output)
                                                        (:both :io)))
    nil))

(defun tcp-try-clone (socket)
  "A socket of its own for what SOCKET is an end of: with another descriptor,
so that each is shut by itself"
  (socket-result
    (multiple-value-bind (descriptor code)
        (sb-unix:unix-dup (sb-bsd-sockets:socket-file-descriptor socket))
      (unless descriptor (io-fail (os-error code)))
      (make-instance (class-of socket) :type :stream :protocol :tcp :descriptor descriptor))))

;;; Reading and writing

(defconstant +largest-read+ 65536 "How many bytes a read of a socket asks for at the most.")
(defconstant +largest-write+ 1048576 "How many a write hands over at the most.")

(defun receive (socket buffer peek)
  "Fill BUFFER, a Rust [u8], with what there is, and wait for that to be
something. => how many bytes; none, when the other end has said all"
  (yield-output)
  (let ((size (min (length buffer) +largest-read+)))
    (if (zerop size)
        0
        (let* ((octets (make-array size :element-type '(unsigned-byte 8)))
               (count (nth-value 1 (when-ready (sb-bsd-sockets:socket-receive socket octets nil
                                                                              :peek peek)))))
          (replace buffer octets :end2 count)
          count))))

(defun tcp-peek (socket buffer) (socket-result (receive socket buffer t)))
(defun tcp-read (socket buffer) (socket-result (receive socket buffer nil)))

(defun tcp-write (socket bytes)
  (socket-result
    (let ((octets (octets-of bytes 0 (min (length bytes) +largest-write+))))
      (if (zerop (length octets))
          0
          (when-ready (sb-bsd-sockets:socket-send socket octets nil))))))

;;; What can be set of one. sb-bsd-sockets has most of it. For what it has
;;; not, a time to wait and IP_TTL, the system is asked here, with a vector of
;;; the numbers that it takes.

(defconstant +ip-ttl+ #+linux 2 #-linux 4)

(defun set-socket-option (socket level option numbers size)
  "Give the system NUMBERS, a vector of SIZE bytes, for OPTION of SOCKET."
  (sb-sys:with-pinned-objects (numbers)
    (when (minusp (sockint::setsockopt (sb-bsd-sockets:socket-file-descriptor socket) level option
                                       (sb-sys:vector-sap numbers) size))
      (io-fail (os-error (sb-alien:get-errno))))))

(defun socket-option (socket level option numbers size)
  "NUMBERS, a vector of SIZE bytes, with what the system has for OPTION of SOCKET."
  (let ((room (make-array 1 :element-type '(unsigned-byte 32) :initial-element size)))
    (sb-sys:with-pinned-objects (numbers room)
      (when (minusp (sockint::getsockopt (sb-bsd-sockets:socket-file-descriptor socket) level option
                                         (sb-sys:vector-sap numbers) (sb-sys:vector-sap room)))
        (io-fail (os-error (sb-alien:get-errno))))))
  numbers)

(defun time-numbers (secs micros)
  (make-array 2 :element-type '(signed-byte 64) :initial-contents (list secs micros)))

(defun tcp-set-timeout (socket option duration)
  "Wait no longer than DURATION, an Option, for what OPTION says."
  (socket-result
    (set-socket-option
     socket sockint::sol-socket option
     (if (eq duration :none)
         (time-numbers 0 0)
         (multiple-value-bind (secs nanos) (floor (some-time (some-value duration)) +nanos-per-sec+)
           (let ((micros (floor nanos 1000)))
             ;; (nought is for ever: what is less than the system counts is
             ;; as little as it does)
             (time-numbers (min secs most-positive-fixnum)
                           (if (and (zerop secs) (zerop micros)) 1 micros)))))
     16)
    nil))

(defun tcp-timeout (socket option)
  (socket-result
    (let* ((time (socket-option socket sockint::sol-socket option (time-numbers 0 0) 16))
           (nanos (+ (* (aref time 0) +nanos-per-sec+) (* 1000 (aref time 1)))))
      (if (zerop nanos) :none (some nanos)))))

(defun tcp-set-read-timeout (socket duration) (tcp-set-timeout socket sockint::so-rcvtimeo duration))
(defun tcp-set-write-timeout (socket duration) (tcp-set-timeout socket sockint::so-sndtimeo duration))
(defun tcp-read-timeout (socket) (tcp-timeout socket sockint::so-rcvtimeo))
(defun tcp-write-timeout (socket) (tcp-timeout socket sockint::so-sndtimeo))

(defun tcp-set-ttl (socket ttl)
  (socket-result
    (set-socket-option socket 0 +ip-ttl+
                       (make-array 1 :element-type '(unsigned-byte 32) :initial-element ttl) 4)
    nil))

(defun tcp-ttl (socket)
  (socket-result
    (aref (socket-option socket 0 +ip-ttl+ (make-array 1 :element-type '(unsigned-byte 32)) 4) 0)))

(defun tcp-set-nodelay (socket on)
  (socket-result (setf (sb-bsd-sockets:sockopt-tcp-nodelay socket) on) nil))
(defun tcp-nodelay (socket)
  (socket-result (and (sb-bsd-sockets:sockopt-tcp-nodelay socket) t)))
(defun tcp-set-nonblocking (socket on)
  (socket-result (setf (sb-bsd-sockets:non-blocking-mode socket) on) nil))
(defun tcp-take-error (socket)
  (socket-result
    (let ((code (sb-bsd-sockets:sockopt-error socket)))
      (if (zerop code) :none (some (os-error code))))))

;;; How one prints

(defun write-socket-debug (name parts socket stream indent)
  "SOCKET under NAME, with its descriptor after PARTS: a list of what each is
called and of the function that gives it, which is left out where that fails."
  (flet ((item (label text)
           (cons label (lambda (stream indent)
                         (declare (ignore indent))
                         (write-string (debug-padded text) stream)))))
    (write-items stream indent name "}"
                 (append (loop for (label function) in parts
                               for address = (funcall function socket)
                               when (ok-p address)
                                 collect (item label (socket-addr-text (ok-value address))))
                         (list (item "fd" (format nil "~D" (sb-bsd-sockets:socket-file-descriptor socket)))))
                 :braces t)))

(setf (get :tcp-stream 'debug-writer)
      (lambda (socket stream indent)
        (write-socket-debug "TcpStream" '(("addr" tcp-local-addr) ("peer" tcp-peer-addr))
                            socket stream indent))
      (get :tcp-listener 'debug-writer)
      (lambda (socket stream indent)
        (write-socket-debug "TcpListener" '(("addr" tcp-local-addr)) socket stream indent)))
