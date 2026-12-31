;;;; builtins-net.lisp -- more of the standard library: std::net. It is
;;;; declared in src/library/std/net.rs, and rt-net.lisp is what the code
;;;; calls. Here is what a call becomes where that is not a call of one of the
;;;; runtime's.

(in-package :clrust.compiler)

(defemit ("std::net::Ipv4Addr::to_bits" "std::net::Ipv4Addr::from_bits"
          "std::net::Ipv6Addr::to_bits" "std::net::Ipv6Addr::from_bits")
    () (address)
  address)
(defemit "std::net::Ipv4Addr::BITS" () () 32)
(defemit "std::net::Ipv4Addr::LOCALHOST" () () #x7f000001)
(defemit "std::net::Ipv4Addr::UNSPECIFIED" () () 0)
(defemit "std::net::Ipv4Addr::BROADCAST" () () #xffffffff)
(defemit "std::net::Ipv6Addr::BITS" () () 128)
(defemit "std::net::Ipv6Addr::LOCALHOST" () () 1)
(defemit "std::net::Ipv6Addr::UNSPECIFIED" () () 0)

(defun ip-form (form ty)
  "The form of an IpAddr, of FORM, which is of one of the types that an IpAddr
is made From, or is one."
  (case (if (atom ty) ty (prune ty))
    (:ipv4-addr `(make-ip-addr-v4 ,form))
    (:ipv6-addr `(make-ip-addr-v6 ,form))
    (t form)))

(defun socket-addrs-form (form ty)
  "What `to_socket_addrs` of FORM is, which is of the type TY, one that the
library has an `impl ToSocketAddrs` for."
  (multiple-value-bind (form ty) (deref-all form ty)
    (flet ((one (form) `(ok (vec-iter (vector ,form)))))
      (case (if (atom ty) ty (car ty))
        ((:str :string) `(text-socket-addrs ,form))
        (:socket-addr-v4 (one `(make-socket-addr-v4 ,form)))
        (:socket-addr-v6 (one `(make-socket-addr-v6 ,form)))
        (:slice `(ok (vec-iter ,form)))
        (:tuple
         (let ((pair (gensym "PAIR")))
           (multiple-value-bind (host host-type) (deref-all `(svref ,pair 0) (second ty))
             `(let ((,pair ,form))
                ,(if (member host-type '(:str :string))
                     `(host-socket-addrs ,host (svref ,pair 1))
                     (one `(socket-addr-new ,(ip-form host host-type) (svref ,pair 1))))))))
        (t (one form))))))

(defemit "std::net::ToSocketAddrs::to_socket_addrs" ((type "Self")) (from)
  (socket-addrs-form from type))
