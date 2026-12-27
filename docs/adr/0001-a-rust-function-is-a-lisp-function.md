# 0001. A Rust function is a Lisp function

- Status: accepted
- Date: 2026-12-23

## Context

The project began as an idea for a Rust compiler whose output is Common
Lisp. The question was what a compiled Rust function should be: something
that a Lisp program runs, or something that a Lisp program has.

## Decision

Each Rust `fn` becomes an ordinary Lisp function: a `defun` in a package,
which SBCL compiles to machine code as it compiles any other. There is no
interpreter, no separate run time for Rust, and no calling convention of
Rust's own.

## Consequences

- Calls between Lisp and Rust cost nothing and need no glue: each is a
  function call.
- Everything that Lisp can do to a function it can do to a Rust one:
  disassemble it, trace it, profile it, redefine it while the program runs.
  This is where [what clrust adds to Rust](../beyond-rust.md) comes from.
- Rust's guarantees stop at the border. Lisp can hold on to a value that Rust
  takes to be moved or dropped, so every call into Lisp is `unsafe` in
  spirit. This was known from the start and is
  [written down](../lisp-interop.md#what-rust-cannot-promise-here).
- The speed is that of SBCL's compiler, not LLVM's: see
  [how fast it is](../performance.md).
