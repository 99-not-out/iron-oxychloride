# 0006. A panic is a condition, with restarts

- Status: accepted
- Date: 2026-12-23

## Context

Rust has `panic!`, which unwinds the stack. Lisp has conditions, which are
signalled before anything is unwound, and restarts, which let whoever
handles a condition choose how to go on.

## Decision

A panic signals the condition `rust:rust-panic`, an `error`. The code that
panics offers restarts that make sense for it: a value to use in place of a
failed `unwrap`, wrapping for an overflow, another index for one that is out
of range, carrying on after a `panic!` or a failed assertion.

Unhandled, a panic does what it does in Rust: the program prints the message
and exits with 101, and a thread that panics ends.

## Consequences

- A panic can be answered where it happened, with the stack still there, by
  a person at the debugger or by a handler in Lisp:
  [a panic you can answer](../beyond-rust.md#a-panic-you-can-answer).
- The message has to be rustc's, word for word, since the tests compare it.
  It has no `file:line:col`, which rustc's has.
- A value that a restart supplies is checked against the type that Rust
  expects. One of the wrong type is a Lisp `type-error`, with a restart of
  its own, and not the panic over again: a handler that answers a panic is
  asked once.
- Rust code can be made to carry on after a panic that Rust would treat as
  final. That is a power of the Lisp side, and not one that Rust's rules know
  of.
