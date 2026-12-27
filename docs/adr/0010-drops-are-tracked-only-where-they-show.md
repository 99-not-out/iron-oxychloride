# 0010. Drops are tracked only where they show

- Status: accepted
- Date: 2026-12-24

## Context

Rust frees a value at a known point: when its owner goes out of scope. Lisp
frees a value some time after the last reference to it is gone. For memory
alone nobody can tell the difference. For some types they can: an `Rc`'s
count, a `RefCell`'s borrow, a type with an `impl Drop` that prints or
unlocks.

## Decision

The generated code drops a value where Rust would, for the types where that
can be seen: `Rc` and `Weak`, the guards `Ref` and `RefMut`, a type with an
`impl Drop`, and whatever holds one of those. The compiler works out the
owner of each such value and writes the drop at the end of its scope, at an
assignment over it, and where a temporary dies.

Every other value is left to the garbage collector. So is memory, always.

## Consequences

- A program that has none of these types pays nothing: no code is written
  for drops that could not be seen.
- `Drop` runs in Rust's order for the values that have one.
- A `File` is closed when the collector finds it, or when Lisp calls
  `close`, and not at the end of its scope.
- Lisp can be an owner: what Rust returned to Lisp is Lisp's until Lisp says
  `(rust:drop-value x)` or hands it back by value.
- Some drops are missed, in iterators above all, and they are listed in
  [known gaps](../known-gaps.md#moves-borrows-and-drops).

See [a value is dropped when its owner is done with it](../reference/drop.md).
