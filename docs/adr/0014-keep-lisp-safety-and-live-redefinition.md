# 0014. Declare every number's type; keep Lisp's checks and live redefinition

- Status: accepted
- Date: 2026-12-27

## Context

The first measurement against rustc, over nine small programs, had clrust's
code at 13 times the run time of `rustc -O`. Two ways to speed it up were
proposed at once: turn off Lisp's safety checks, "fast but dangerous", and
make sure that types are declared everywhere. Both were measured before
anything was changed.

## Decision

**Declare the Rust type of every number**: a parameter, a result, a field, a
`let`, what a pattern or a closure takes, what a loop is handed. Rust knows
all of them, and SBCL compiles arithmetic on a number of known type to
machine instructions. This took release builds from 13.2 times the run time
of `rustc -O` to under five, and debug builds from 2.6 times that of rustc's
own to level with them.

**Keep Lisp's safety on**, at `(safety 1)`, in every build. Compiling
without it was tried: two of the nine programs ran an eighth faster and the
rest the same. That does not pay for a Lisp that can be crashed by passing a
string where a float was expected.

**Keep each function a function of its own.** Compiling a whole program as
one block let SBCL pass numbers between functions in registers, and in an
experiment brought one benchmark level with `rustc -O`. It also stops a
single function being redefined while the program runs, which is the thing
that [0001](0001-a-rust-function-is-a-lisp-function.md) was for. It was not
adopted.

`--release` therefore changes little: it leaves out Rust's overflow checks,
so that integers wrap, and asks SBCL for `(speed 2)`.

## Consequences

- Calling a Rust function from Lisp with the wrong type is a type error that
  can be handled, not a crash.
- A function can be redefined, traced and profiled at any time, in a debug
  build or a release one.
- A number that crosses from one function to another does so as a Lisp
  object: a float is allocated, and so is an integer too large for a fixnum.
- The code is about as fast as rustc's without optimization, and rustc's
  optimizer is some five times ahead.
- What is left is known, and written down with the timings: iterator chains
  are closures and not one loop, a `Vec` holds Lisp objects whatever its
  type, a call through `dyn` is a generic function's dispatch.

See [how fast it is](../performance.md).

## Alternatives weighed

- **`(safety 0)`**, measured as above: an eighth on two programs.
- **Block compilation**, measured as above. It may come back as something
  that `clrust build --release` alone does, since an executable is not
  redefined; that has not been decided.
- **Making one loop of an iterator chain**, as rustc does. It would be the
  largest gain and the largest piece of work, and has not been started.
