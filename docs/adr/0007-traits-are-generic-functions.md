# 0007. Traits are generic functions

- Status: accepted
- Date: 2026-12-23

## Context

A trait's method is chosen by the type of the value it is called on. The
Common Lisp Object System does the same with generic functions and methods,
and a Rust struct is already a Lisp struct, which has a class
([0004](0004-rust-values-are-lisp-values.md)).

## Decision

A trait becomes a `defgeneric` for each of its methods, and an `impl` for a
struct becomes a `defmethod` on the struct's class. A method that the trait
provides is a method on `t`.

An `impl` for anything else, a number or an enum, becomes plain functions:
`impl Solid for f64` is `F64.SOLID.VOLUME`. CLOS cannot tell an `i32` from a
`u8`, since both are integers, nor one enum's `:EMPTY` from another's, since
both are keywords. The compiler picks the function when it compiles the
call. Where such a value is a `dyn Trait`, it travels in a box that names
its Rust type.

## Consequences

- A Lisp class can implement a Rust trait with `defmethod`, and a Rust
  function that takes a `&dyn Solid` takes an instance of it. A default
  method is there for Lisp's classes as well.
- An `:around` method on a Rust struct's class changes what Rust's own
  callers get. It does not reach the impls for types that are not structs.
- A value that does not implement the trait gets CLOS's "no applicable
  method" error, not a Rust one.
- A call through `dyn` costs a generic function's dispatch, which shows in
  [the timings](../performance.md).

See [traits are generic functions](../reference/traits.md).
