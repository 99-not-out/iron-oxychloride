# 0012. `macro_rules!` is expanded by the parser

- Status: accepted
- Date: 2026-12-26

## Context

Lisp has macros, and clrust already let a Lisp macro write Rust
([0003](0003-the-syntax-tree-is-s-expressions.md)). Rust's own macros,
`macro_rules!`, work differently: on tokens, by rules of their own about
what a fragment may match and what may follow it, with hygiene for names.
A Rust compiler written in Lisp that could not run Rust's macros would have
been an embarrassment.

## Decision

`macro_rules!` is implemented as Rust defines it, in the parser, on token
trees. A call is matched against the rules by a matcher that follows every
possibility at once, as rustc's does, and what the rule writes is parsed in
the place of the call. Nothing of a macro is left in the Lisp that comes
out.

It is not translated into a Lisp `defmacro`.

## Consequences

- Rust's rules hold: the kinds of fragment, repetitions inside repetitions,
  what may follow what, a recursion limit, names that do not capture.
- Mistakes are refused in rustc's words, at rustc's places, and the tests
  hold it to that.
- Lisp can ask what a macro wrote: `rust:macroexpand-1` and `:macroexpand-1`
  give it as Rust.
- The parser has to be able to parse any fragment on demand, and a macro can
  only match Rust that clrust reads.
- A macro is not an item: it is called by its name, and cannot be brought in
  by a `use`.

## Alternatives weighed

**Turning each `macro_rules!` into a `defmacro`.** Lisp's macro works on
trees that have already been read, and Rust's on tokens that have not: what
`$x:expr` may match, and where a macro may be called, cannot be said in
terms of a tree that is already there.

See [a macro writes Rust as the program is read](../reference/macros.md).
