# 0013. A thread is a Lisp thread

- Status: accepted
- Date: 2026-12-25

## Context

Rust's threads are the operating system's, and so are SBCL's. Rust also
decides before a program runs what may be handed to a thread: a value has to
be `Send`, what is shared has to be `Sync`, and what a spawned thread borrows
has to live as long as the program.

## Decision

`thread::spawn` starts a thread of the Lisp's own, under the name it was
given, and what the thread runs is the Lisp function that the closure is.
A `Mutex` is a `RefCell` with a lock, a channel is a queue behind a Lisp
mutex, and an atomic is a place that SBCL compares and swaps.

What Rust refuses to give a thread is refused here too, before the program
runs: an `Rc` moved into a thread, a `RefCell` shared between two, a borrow
of a local in a spawned closure. The rule of
[0009](0009-ownership-is-checked-within-a-function.md) holds: only what is
certain is refused.

A lock is poisoned when a Rust thread ends in a panic while holding it. A
panic that Lisp handles ends no thread, so it poisons nothing.

## Consequences

- Rust's threads are in `sb-thread:list-all-threads` under their names, and
  Lisp's tools work on them as on any thread.
- A program really runs on several cores, and a race that Rust's rules allow
  to be written, with atomics, is a real race here as well.
- A function that a running thread calls can be redefined, and the thread
  picks up the new one at its next call.
- `Send` and `Sync` in a bound are read and not checked, and a closure that
  reaches `spawn` through a parameter is not looked into.
- A panic in a thread prints what Rust prints, and `join` returns the `Err`.

See [a thread is a Lisp thread](../reference/threads.md).
