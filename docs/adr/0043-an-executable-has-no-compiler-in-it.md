# 0043. An executable has no compiler in it

- Status: accepted
- Date: 2027-01-01

## Context

An executable is the image that compiled the program
([0015](0015-an-executable-is-a-saved-image.md)), so the compiler is in it, and all
that the compiler knows: the syntax trees, signatures and impls of every crate.
That makes 76 MB of `println!("hello")`, and 799 MB of a program that uses
Confluent's Kafka client, whose code is 50. Nothing that runs asks for any of it.
Since [0018](0018-the-runtime-is-a-package-and-a-system-of-its-own.md) the runtime
needs nothing of the compiler, and the suite holds it to that. That decision named
this as what it makes possible.

## Decision

- **`clrust build` takes the compiler out before it saves.** Every function,
  variable and type of `CLRUST.COMPILER` goes, and then the package. What only
  they held, SBCL's collector finds.
- **Three things of the runtime's hold on to what the compiler knows, and are
  emptied**: the record of each type keeps what is needed to show, compare and drop
  a value, and loses its methods and constants; the names by which Lisp calls
  generic Rust ([0040](0040-lisp-calls-generic-rust-by-its-plain-name.md)) lose what
  they would compile, and stay only where they are a trait's own functions, which
  the program calls; and nothing writes the name of a type for an error of the
  runtime's own.
- **What a program starts and ends with moves into the runtime**: calling `main`,
  the exit status, the sizes of the stacks. It is in the driver now.
- **A program that asks for the compiler keeps it.** `lisp!` and `extern "Lisp"`
  can name anything of Lisp's. Where such a name is one of the package `RUST` or of
  the compiler's, the executable is made as it is now. One that is made up while
  the program runs is not seen, and is an undefined function then.
- **The suite says when something is missing.** Its programs are each built and
  run once as executables before this is merged, and a dozen of them, one for each
  part of the runtime, every time.

## Consequences

Measured with a trial on a copy, which did all of this but the check for programs
that ask for the compiler:

| | now | then |
| --- | --- | --- |
| `println!("hello")` | 76 MB | 47 MB |
| the example over kafka-rust | 88 MB | 49 MB |
| the example over Confluent's client | 799 MB | 147 MB |

- SBCL itself with the runtime is 45 MB of each. That is the floor.
- A program is as fast as before: 50,000 records there and back in 3.6 s, and in
  3.7 with the compiler in it. "hello" has 56 MB in use where it had 91.
- A program with traits, threads, drops, panics, `Any` and `{:#?}` printed what
  rustc's did. The trial also showed what goes wrong if this is done carelessly: a
  name too many was taken out, and the program stopped at its first call.
- Unwelcome: an executable cannot be looked into with the compiler's own tools. It
  could not be before either, for want of a way in.

## Alternatives weighed

- **Loading the program into an SBCL that has the runtime alone.** Nothing would
  have to be let go of. But all that is compiled would have to be written to a file
  first and read back, which is the compiled file for each crate that 0036 put off.
- **Taking SBCL's compiler out as well.** SBCL compiles the dispatch of a generic
  function when it is first called, and traits are generic functions
  ([0007](0007-traits-are-generic-functions.md)).
- **`--compress` alone.** It is there, and makes 16 MB of 76. It costs 30 ms at each
  start for a small program, and more for a large one. The two go together.
