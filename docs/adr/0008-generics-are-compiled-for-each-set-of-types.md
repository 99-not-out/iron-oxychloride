# 0008. Generics are compiled for each set of types

- Status: accepted. The second paragraph of the decision, and the last two
  consequences, are replaced by
  [0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md): a body
  is checked where it is written, against its bounds.
- Date: 2026-12-23

## Context

A function with type parameters has to become something Lisp can call.
Lisp values carry their own types, so one compiled function could serve
every type argument, which is how a dynamic language would do it.

## Decision

Something generic is compiled once for each set of types it is used with, as
rustc does it: `tally::<i32>` is the Lisp function `TALLY<I32>`, and a
`Ring<f64>` is the struct `RING<F64>`. An instance is made when something
first asks for it, and that can be a line at the prompt long after the
program was compiled.

The body of a generic function is checked for each set of types it is used
with, not once against its bounds. Bounds are still checked at each use.

## Consequences

- Each instance is compiled for its types, with its numbers declared, which
  is what [0014](0014-keep-lisp-safety-and-live-redefinition.md) later
  needed.
- Lisp sees every instance as a function of its own, and can ask for one
  more.
- A generic function that nothing uses is parsed and no more. A body can do
  what its bounds do not promise, as long as every type it is used with can
  do it: this is a known difference from rustc, and it was accepted when the
  design was put forward.
- An error in a body names the types it was being compiled for.

## Alternatives weighed

**One compiled function for all types.** It would be less code and nothing
to instantiate. It fails on integers: a Lisp integer does not know that it
is a `u8`, so `a + b` cannot know where to wrap or when to panic without
being told the type.

See [generics are a function for each set of types](../reference/generics.md).
