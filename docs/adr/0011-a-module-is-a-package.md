# 0011. A module is a package

- Status: accepted
- Date: 2026-12-26

## Context

Until modules were supported, everything a program defined went into one
Lisp package. Rust's `mod` gives names a place and decides who may see them,
which is what a Lisp package does for symbols.

## Decision

A `mod` is a package named after the crate's package and the module's path:
`mod quarry` in the crate `RUST-USER` is `RUST-USER.QUARRY`, and in the
crate's own packages it is known by its path alone. What is `pub` is
exported. So Lisp writes `(quarry:haul ...)`, one colon where Rust writes
two, and reaches what is private as it reaches any symbol that a package
keeps to itself, with two colons.

Whether Rust code may name something is still checked by the compiler, by
Rust's own rules of privacy. A package has two levels and Rust has more:
`pub(crate)`, `pub(super)` and `pub(in path)` export nothing.

What a block declares, a `fn` inside a `fn`, is named after what it is
declared in: `HALF#PORT`.

## Consequences

- Two modules can each have a function of the same name, as in Rust.
- Lisp finds a program's public names by the usual means: `apropos`,
  completion, `describe`.
- There is one crate. A `use` of another crate is an unresolved import.
- What a `pub use` names is exported again by the module that says so: the
  same symbol, from one more package.
- A function that is named after one of Common Lisp's, `fn describe`, takes
  that name over in its package. `cl:describe` still reaches the original.

See [a module is a package](../reference/modules.md).
