# 0030. A step through a program's `Deref` is a call that the compiler writes

- Status: accepted
- Date: 2026-12-31

## Context

A program may write `impl Deref`, and `x.deref()` calls it. Nothing else does.
`*x`, `x.len()` for the `len` of what `x` points at, `x.field`, `x[0]`, and
`&x` where a `&str` is wanted are all refused. Of eleven small programs that
use one, none compiles. 110 of 407 crates have such an impl, `textwrap` and
two of the seven programs of the review that still fail among them.

For the library's own pointers (`Rc`, `Box`, the guards of a `RefCell`, `Cow`)
the compiler goes through without a call: it knows what is inside. For a
program's type there is a function to call, and which one, `deref` or
`deref_mut`, depends on what is done with the result.

## Decision

- **The checker writes the call into the tree**: where a `*`, a method, a
  field, an index or a wanted reference goes through a type with an `impl
  Deref`, `x` becomes `*Deref::deref(&x)`, as if the program said so. What
  follows (moves, borrows, drops, the Lisp) sees a call like any other.
- **`deref_mut` is chosen when the use is known**, once the types of the body
  are: the place is assigned to, borrowed `&mut`, or lent to a method that
  takes `&mut self`. That is when rustc chooses, too.
- **The order of the looking is rustc's**: what the type has of its own comes
  before what it points at, one step at a time, through as many as there are.
- **The library's pointers stay as they are**, with no call.
- **The refusals are rustc's**: moving out of `*x` (E0507), changing through a
  type with no `DerefMut` (E0596), a `*` of what has no `Deref` (E0614), and a
  chain that never ends (E0055).

## Consequences

- Newtypes over a `String` or a `Vec`, guards of a program's own, and the
  statics of `lazy_static` work as they do in Rust.
- The generated Lisp shows the call, and Lisp can trace it.
- Unwelcome: a `deref_mut` to a number makes a small object for each call,
  since a `&mut i32` is a pair of functions here
  ([0004](0004-rust-values-are-lisp-values.md)).

## Alternatives weighed

- **A note on the node, carried out when Lisp is written**, as for an `Rc`.
  Less to change in the checker. But the borrow checker would not see the
  borrow that the call makes, and would let through what rustc refuses.
- **Always calling `deref_mut` where there is one.** Simpler, and wrong for a
  type that counts or prints in it.
