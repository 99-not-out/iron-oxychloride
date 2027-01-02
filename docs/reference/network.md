# A TCP stream is an SBCL socket

A `TcpStream` and a `TcpListener` are sockets of `sb-bsd-sockets`, the module
that comes with SBCL, and a socket that Lisp made is a `TcpStream` to Rust.
[Decision 0038](../adr/0038-a-tcp-stream-is-an-sbcl-socket.md) says why.

```rust
use std::io::{self, BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::thread;

fn answer(mut caller: TcpStream) -> io::Result<usize> {
    let mut asked = 0;
    for line in BufReader::new(caller.try_clone()?).lines() {
        asked += 1;
        writeln!(caller, "{}: {}", asked, line?.to_uppercase())?;
    }
    Ok(asked)
}

fn ask(at: &str, what: &[&str]) -> io::Result<Vec<String>> {
    let mut line = TcpStream::connect(at)?;
    for question in what {
        writeln!(line, "{}", question)?;
    }
    line.shutdown(std::net::Shutdown::Write)?;
    BufReader::new(line).lines().collect()
}

fn main() -> io::Result<()> {
    let harbour = TcpListener::bind("127.0.0.1:0")?;
    let at = harbour.local_addr()?.to_string();
    let keeper = thread::spawn(move || answer(harbour.accept()?.0));
    println!("{:?}", ask(&at, &["any berth?", "how deep?"])?);
    println!("{} asked", keeper.join().unwrap()?);
    println!("{}", ask("127.0.0.1:1", &[]).unwrap_err());
    println!("{}", ask("the harbour", &[]).unwrap_err());
    Ok(())
}
```

```
["1: ANY BERTH?", "2: HOW DEEP?"]
2 asked
Connection refused (os error 61)
invalid socket address
```

With `fn open_harbour() -> io::Result<TcpListener> {
TcpListener::bind("127.0.0.1:0") }` beside these, Lisp can open the listener
through Rust, call it with a socket of its own, and hand Rust what it accepted:

```lisp
(defvar *harbour* (rust:ok-value (open-harbour)))
*harbour*
;; => #<SB-BSD-SOCKETS:INET-SOCKET 127.0.0.1:51865, fd: 5 {80080EF213}>
(defvar *port* (nth-value 1 (sb-bsd-sockets:socket-name *harbour*)))

(defvar *caller* (make-instance 'sb-bsd-sockets:inet-socket :type :stream :protocol :tcp))
(sb-bsd-sockets:socket-connect *caller* #(127 0 0 1) *port*)
(sb-thread:make-thread
 (lambda () (answer (sb-bsd-sockets:socket-accept *harbour*))))   ; Rust answers it

(defvar *line* (sb-bsd-sockets:socket-make-stream *caller* :input t :output t :buffering :line))
(format *line* "any berth?~%")
(read-line *line*)
;; => "1: ANY BERTH?"

(ask "127.0.0.1:1" #())                ; a failure is returned, not signalled
;; => #S(RUST:ERR
;;       :VALUE #<io::Error Os { code: 61, kind: ConnectionRefused, message: "Connection refused" }>)
```

| Rust | Lisp |
| --- | --- |
| `TcpStream`, `TcpListener` | an `sb-bsd-sockets:inet-socket`, or an `inet6-socket` |
| `IpAddr`, `SocketAddr` | structs, as [any enum](../lisp-interop.md#how-rust-looks-from-lisp) is; `princ` prints one as `{}` does |
| `Ipv4Addr`, `Ipv6Addr`, `SocketAddrV4`, `SocketAddrV6` | an integer: an `Ipv4Addr` is its `to_bits()` |
| `Shutdown` | an enum like any other |

What follows from this:

- **Each `read` and `write` is one call of the system's.** A `TcpStream` holds
  nothing back and reads nothing ahead, so a `try_clone()` and a `peek` find
  what they find under rustc. A `BufReader` around one does hold bytes, 8192 at
  a time.
- **Lisp's `read-line` and `format` need a stream**, which
  `socket-make-stream` makes. Such a stream reads ahead: what it has taken, a
  Rust `read` of the socket does not see. Use one or the other.
- **It is closed when its owner is done with it**, as [a `File`
  is](files-and-streams.md), whichever language made it.
- **A time limit that runs out is `WouldBlock`**, and a `connect_timeout` that
  does is `TimedOut`, as under rustc on macOS and on Linux.
- **A thread that waits for the network holds up no other**, and the garbage
  collector does not wait for it.

[A Kafka client](../kafka.md), somebody else's, runs on this.

## What is left out

- `UdpSocket`, and sockets that are files (`std::os::unix::net`). A program that
  uses one is refused by name.
- `&`, `|` and `!` of addresses: `Ipv4Addr::from_bits(ip.to_bits() & mask)`.
- The scope and the flow label of a `SocketAddrV6` are kept, compared and shown,
  and the system is not told of them: a `fe80::` address that needs its scope
  cannot be connected to.
- A `BufWriter` [holds nothing
  back](../known-gaps.md#files-streams-and-the-environment), and so sends each
  small write by itself. Where a message is written in pieces and then
  answered, write it to a `Vec` first and send that, or call
  `set_nodelay(true)`.
- Of a name that has both, the IPv4 addresses are tried before the IPv6 ones.
  rustc takes them in the order that the system gives, which can be another.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
