# clrust

Rust, compiled to Common Lisp.

Every Rust `fn` becomes an ordinary Lisp function in a running
[SBCL](https://www.sbcl.org/), compiled to machine code by SBCL's own
compiler. So Lisp calls Rust, Rust calls Lisp, and everything Lisp can do to
a function it can do to a Rust one: disassemble it, trace it, redefine it
while the program runs, and stop in the debugger when it panics.

```rust
fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }
```

compiles to

```lisp
(declaim
 (ftype (function ((unsigned-byte 32) (unsigned-byte 32)) (unsigned-byte 32)) add))
(defun add (a b)
  "fn add(a: u32, b: u32) -> u32"
  (declare (type (unsigned-byte 32) a b))
  (ldb (byte 32 0) (+ a b)))
```

clrust is a compiler for a large part of [Rust](https://www.rust-lang.org/),
written from scratch in Common Lisp. It checks types, moves and borrows before
anything runs: a use after a move or a change to what is lent is refused with
rustc's own error, at rustc's line and column. It is not rustc, and
[what is missing](docs/known-gaps.md) is written down.

## Quick start

You need SBCL (built and tested with 2.6.11, on macOS/ARM64 and on Linux).
Nothing else is required for the compiler: there are no Lisp library
dependencies.

```sh
bin/clrust                                        # the rust> prompt
bin/clrust examples/hold.rs                       # compile a file and run its main
bin/clrust test examples/hold.rs                  # run its #[test] functions, as cargo test would
bin/clrust build examples/hold.rs -o build/hold   # make a standalone executable
bin/clrust run path/to/package                    # a directory with a Cargo.toml, and the crates it needs
bin/clrust-emacs                                  # Emacs with SLIME, set up for the tour
```

The first `bin/clrust` builds the compiler into `build/clrust-image`, which
takes a few seconds and is redone whenever `src/` changes.

Then pick a way in:

- **You write Rust and want to run it.** The
  [compiler guide](docs/compiler-guide.md) treats clrust as a Rust compiler
  and nothing more: commands, errors, tests, executables.
- **You want to try things.** [The `rust>` prompt](docs/repl.md) takes items,
  statements and expressions, and keeps what you define.
- **You have ten minutes and an Emacs.** `bin/clrust-emacs` opens
  [the tour](docs/tour.md): eleven steps, from compiling a file to changing a
  function while it runs. It needs Emacs 29 or later and leaves your own
  configuration alone.
- **You write Lisp.** Load the system and call Rust:
  [Lisp and Rust together](docs/lisp-interop.md).

## What it adds to Rust

A Rust program that is compiled this way lives in a Lisp, and gets what a
Lisp program has. These are not in rustc:

- **A prompt.** Type a function and call it. Definitions stay, an expression
  is printed with its type, and `:expand` shows the Lisp it became.
- **A panic you can answer.** A panic is a Lisp condition, so it stops where
  it happened, with the stack still there, and offers restarts:

  ```
  rust> fn parse_port(s: &str) -> u16 { s.parse::<u16>().unwrap() }
  ; fn parse_port(s: &str) -> u16  =>  #'RUST-USER::PARSE-PORT
  rust> parse_port("http") + 8000
  debugger invoked on a RUST:RUST-PANIC in thread ...:
    thread 'main' panicked:
  called `Result::unwrap()` on an `Err` value: ParseIntError { kind: InvalidDigit }

  restarts (invokable by number or by possibly-abbreviated name):
    0: [USE-VALUE] Supply a value to use instead (in place of the Err).
    1: [ABORT    ] Return to the rust> prompt.
  0] 0
  Enter a Lisp form to evaluate and use: 80
  8080 : u16
  ```

  The `unwrap` returned 80 and the addition went on. An overflow offers to
  wrap, and an index out of range to take another index.
- **A program you can change while it runs.** Compile one function again and
  the running program calls the new one from its next call on. No restart,
  and what the program has in memory stays.
- **Everything is open to look at.** The Lisp that a function compiled to,
  its machine code, a trace of its calls, a profile of where the time goes:
  each is one command, on a function that is Rust.
- **Lisp on the other side.** Lisp calls a Rust function as any other, and
  Rust declares the Lisp functions it calls. A Lisp class can implement a Rust
  trait. A Lisp macro can write Rust, since Rust is s-expressions to the
  compiler.
- **Tests that are functions.** A `#[test]` can be called by its name, from
  the prompt or from Lisp, and `clrust test` reports as `cargo test` does.

[What clrust adds to Rust](docs/beyond-rust.md) shows each of them at work,
and says what is given up for them.

## What it compiles

Functions, closures, integers, floats, strings, structs, enums, traits,
generics, modules, `macro_rules!`, `match`, iterators, `println!`, panics,
`Vec`/`Option`/`Result`, the collections, `Rc`/`RefCell` and `Drop`, files and
`std::io`, other programs run with `Command`, and threads with what they
share.

| Rust | Here | |
| --- | --- | --- |
| a `fn` | a Lisp function, compiled to machine code, with its numbers declared to be of their Rust types | [how fast it is](docs/performance.md) |
| a trait | generic functions, so Lisp classes can implement Rust traits | [traits](docs/reference/traits.md) |
| type parameters | a Lisp function for each set of types it is used with, and one that Lisp calls with any | [generics](docs/reference/generics.md) |
| a `mod` | a package, which exports what is `pub`, in this file or in one of its own | [modules](docs/reference/modules.md) |
| a `match` | a `cond`, and whether it covers every case is checked as rustc checks it | [patterns](docs/reference/patterns.md) |
| a crate | a package of its own, compiled once, with the features that `Cargo.toml` asks for | [crates](docs/reference/crates.md) |
| `macro_rules!` | expanded as the program is read, and Lisp can ask what it wrote | [macros](docs/reference/macros.md) |
| a `build.rs` | a program that is run before its crate is compiled | [build scripts](docs/reference/crates.md#build-scripts) |
| a procedural macro | a Lisp function that the compiler calls | [procedural macros](docs/reference/procedural-macros.md) |
| a `#[test]` | a function that is run when it is asked for | [tests](docs/reference/tests.md) |
| `#[cfg]` | a question that Lisp answers | [cfg](docs/reference/cfg.md) |
| a use after a move | refused, in rustc's words | [moves](docs/reference/moves.md) |
| a change to what is lent | refused, where it is certain | [borrows](docs/reference/borrows.md) |
| `Drop`, `Rc` | a value is dropped when its owner is done with it, and Lisp can be an owner | [drop](docs/reference/drop.md) |
| `RefCell` | counts its borrows as the program runs | [RefCell](docs/reference/refcell.md) |
| `HashMap` | a Lisp hash table | [hash tables](docs/reference/hashmap.md) |
| `File`, `Read`, `Write` | Lisp streams, and a Lisp stream is something Rust can read and write | [files and streams](docs/reference/files-and-streams.md) |
| `TcpStream`, `TcpListener` | sockets of SBCL's, and a socket that Lisp made is one to Rust | [the network](docs/reference/network.md) |
| `thread::spawn`, `Arc`, `Mutex`, channels | Lisp threads, and what Rust will not let a thread have is refused here too | [threads](docs/reference/threads.md) |
| `Command` | started by `run-program`, with Lisp streams at the ends of its pipes | [processes](docs/reference/processes.md) |
| a panic | a Lisp condition, with restarts | [beyond Rust](docs/beyond-rust.md) |

## How much, and how fast

rustc decides what is right. Each of these sets what clrust does against
what rustc does with the same source:

- <!-- conformance -->Rust by Example: 255 of 257 programs run identically (99%)<!-- /conformance -->.
  These are the programs of the book
  [Rust by Example](https://doc.rust-lang.org/rust-by-example/): same output,
  same exit status, same panic message.
- <!-- algorithms -->TheAlgorithms/Rust: the tests of 310 of 310 files run identically (100%)<!-- /algorithms -->.
  [TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust) is a collection
  of algorithms by many hands, none of it written with clrust in mind.
- <!-- crates -->Crates: the unit tests of 3 of 3 crates run identically (231 of 231 tests)<!-- /crates -->.
  These are three crates of [crates.io](https://crates.io) that need no
  other crate, each as it was published: strsim, heck and version-compare.
  `serde` and `thiserror` compile as they are published as well, [with their
  derives](docs/reference/procedural-macros.md#the-crates-that-are-written-with-these).
- clrust's own tests are more than three hundred Rust programs, each run by
  both compilers, and more than a hundred and sixty that are full of mistakes, which
  clrust has to refuse with the errors that rustc gives, at the same lines
  and columns.

On nine small benchmarks the code runs about as fast as what rustc makes when
it is not asked to optimize, and about five times slower than `rustc -O`:
hardly slower at all where the work is floats in local variables, and eighteen
times where it is a chain of iterator adaptors. An executable is a whole Lisp
with the program in it: 47 MB (13 MB compressed), starting in about 13 ms.

[Conformance](docs/conformance.md) says how the scores are measured,
[how fast it is](docs/performance.md) has the timings and what costs the
time, and [known gaps](docs/known-gaps.md) lists what is not there.

## Documentation

| | |
| --- | --- |
| [The compiler guide](docs/compiler-guide.md) | clrust as a Rust compiler: running, testing and building programs, errors, what differs from rustc and cargo |
| [The `rust>` prompt](docs/repl.md) | the read-eval-print loop and its commands |
| [The tour](docs/tour.md) | eleven steps through the Emacs demo |
| [The Emacs mode](docs/emacs.md) | keys, commands, options, and using it from your own configuration |
| [What clrust adds to Rust](docs/beyond-rust.md) | the prompt, restarts, live redefinition, looking inside, and the rest of what a Lisp brings |
| [Lisp and Rust together](docs/lisp-interop.md) | calling Rust from Lisp and Lisp from Rust, and how each Rust thing looks from Lisp |
| [A Kafka client](docs/kafka.md) | somebody else's Rust library, compiled and then used from Rust and from Lisp |
| [Confluent's Kafka client](docs/confluent.md) | the largest program that clrust has compiled: 108,000 lines of `async` Rust |
| [Reference](docs/reference/README.md) | a page for each part of Rust: what it becomes, what Lisp sees of it, and what is left out |
| [Conformance](docs/conformance.md) | the three scores against other people's Rust, and how they are measured |
| [How fast it is](docs/performance.md) | benchmarks against rustc, and where the time goes |
| [Known gaps](docs/known-gaps.md) | what is missing, and where clrust takes what rustc refuses |
| [Contributing](docs/contributing.md) | how the compiler works, the layout of the source, the test suite |
| [Decisions](docs/adr/README.md) | the architecture decisions, and why each was made |
| [AGENTS.md](AGENTS.md) | the short guide for coding agents working in this repository |

## What it is built on

- [Rust](https://www.rust-lang.org/) is the language, and
  [rustc](https://github.com/rust-lang/rust) is the judge: what a Rust
  program in the tests is expected to print is what rustc's build of it
  printed (rustc 1.100.1).
- [Rust by Example](https://github.com/rust-lang/rust-by-example) and
  [TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust) are what the
  scores are measured against. Neither is in this repository: the scorers
  fetch them into `build/`.
- [SBCL](https://www.sbcl.org/), Steel Bank Common Lisp, is the Lisp. clrust
  writes Lisp and SBCL compiles it to machine code, runs it, debugs it and
  saves it as an executable.
- [SLIME](https://slime.common-lisp.dev/) and
  [rust-mode](https://github.com/rust-lang/rust-mode) are the Emacs side,
  installed by `bin/clrust-emacs` on its first run.

## Licence

clrust is released into the public domain under the
[Unlicense](https://unlicense.org/), with no warranty: see [COPYING](COPYING).

That follows SBCL, which it is built on. SBCL's `COPYING` says its changes
"have been released into the public domain in jurisdictions where this is
possible, or under the FreeBSD licence where not", with BSD-style and MIT
notices on a few subsystems that have to be kept; its
[history page](https://www.sbcl.org/history.html) tells how that came about.
None of SBCL's code is in this repository. A program made with `clrust build`
is a different matter: it is a saved SBCL image, so it contains SBCL, and
SBCL's `COPYING` applies to it. Keep that file with the program, since it
holds the notices SBCL asks to be retained (those of MIT, Symbolics, Xerox
and Gerd Moellmann).

Rust is licensed differently, under the MIT licence or Apache 2.0 at your
option, and nothing here conflicts with that, because none of Rust's code is
here either: clrust is written from scratch in Common Lisp. What it shares
with Rust is what it must in order to run the same programs: the names and
signatures of the parts of the standard library it supports, and the wording
of panics and error messages. The tests and examples were written for this
project. Rust by Example, which the conformance score is measured against, is
not included: `conformance/run.py` downloads it into `build/`, where it stays
under its own licence (also MIT or Apache 2.0). Nor is TheAlgorithms/Rust,
which `conformance/algorithms.py` downloads there in the same way, and which
is under the MIT licence. Nor are the three crates that
`conformance/crates.py` downloads there, each under its own: MIT, or MIT or
Apache 2.0.

clrust is an independent project, not affiliated with or endorsed by the Rust
Project or the Rust Foundation. "Rust" appears here only to name the language
it compiles.
