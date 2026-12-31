# 0038. A TCP stream is an SBCL socket

- Status: accepted
- Date: 2026-12-31

## Context

`std::net` is not there. In one developer's cargo registry 28 libraries use its
addresses, 20 a `TcpStream`, 16 a `TcpListener` and 8 a `UdpSocket`. A client
of Kafka, `kafka-rust`, compiles but for this and a few crates that it needs. It
connects to a host by name, reads and writes with a time limit, and shuts the
connection down.

Common Lisp has no networking. SBCL comes with `sb-bsd-sockets`, a module that
is loaded when it is asked for, as ASDF is, which builds clrust. It has sockets,
addresses, the look-up of names, and most options.

A `File` here is an SBCL stream, so that Lisp's `read-line` works on it. A
connection could be one too. But such a stream reads ahead. When one byte of
three has been read, the stream has the other two, and a `try_clone()` of it
finds nothing where under rustc it finds two.

## Decision

- **A `TcpStream` and a `TcpListener` are sockets of `sb-bsd-sockets`.** A `read`
  is one `socket-receive`, a `write` is one `socket-send`, and nothing is held
  back. A clone is a socket on a descriptor of its own.
- **Only what the module lacks is a call of the system's**: the time limits, and
  the few options that it has no name for, with the numbers that it has for
  each system where it has them. A read that runs out of time is the
  `WouldBlock` that rustc's is.
- **Lisp and Rust share them.** Lisp can use a `TcpStream` with every function of
  the module, `socket-make-stream` among them, and can hand a socket that it
  connected itself to a Rust function that takes a `TcpStream`.
- **It is closed when its owner is done with it**, as a `File` is, and by the
  garbage collector if it was handed to Lisp and forgotten.
- **An address is what it is in Rust**: `IpAddr` and `SocketAddr` are enums that
  a program can match on. They are in `core::net` too. What connects or binds
  takes whatever is `ToSocketAddrs`, and tries each address of a name in turn.
- **What goes wrong is said in rustc's words**: `invalid socket address`,
  `cannot set a 0 duration timeout`, and the system's own for the rest.
- **The tests talk to themselves**, on 127.0.0.1, and rustc is asked what they
  print. None needs another machine, or a server that is not its own.
- **First**: `TcpStream`, `TcpListener`, `Incoming`, `Shutdown`, the addresses.
  **Refused by name**: `UdpSocket`, and sockets that are files (`UnixStream`).

## Consequences

- `kafka-rust` can talk to a broker in plain text, once the crates that it needs
  have stand-ins or compile. TLS stays out of reach: `rustls` is C and assembly.
- Most of what differs between macOS and Linux is SBCL's to know, and not ours.
- A thread that waits for the network stops nobody. In a trial the collector ran
  20 times while one waited, and another thread interrupted it.
- Unwelcome: a message of 64 bytes sent and received costs 9 µs through the
  module, where the system's own calls take 6.6.
- Unwelcome: the runtime needs the module, which adds 3 MB to an executable. An
  SBCL that was installed without its modules cannot build clrust, but it could
  not before either.
- Unwelcome: the module gives a name's IPv4 addresses and its IPv6 ones apart.
  Which of the two rustc tries first is the system's choice, and may differ.
- Unwelcome: `format` does not write to a `TcpStream` until Lisp has made a
  stream of it, and that stream reads ahead: what it has taken, Rust does not see.

## Alternatives weighed

- **The system's functions, called by the runtime itself.** It would be a little
  faster and need no module. But the numbers of each system would be ours to
  keep, and a socket of Lisp's would be nothing that Rust knows.
- **An SBCL stream, as a `File` is.** Lisp could `format` to it at once. But a
  clone, `peek` and two separate time limits would need SBCL's internals.
- **`TcpStream` alone, without the listener.** It is all that Kafka's client
  needs. But then nothing could be tested without a server from outside, and
  rustc could not be the judge.
