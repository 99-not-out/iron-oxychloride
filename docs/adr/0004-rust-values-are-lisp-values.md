# 0004. Rust values are Lisp values

- Status: accepted
- Date: 2026-12-23

## Context

If a Rust function is to be a Lisp function
([0001](0001-a-rust-function-is-a-lisp-function.md)), what it takes and
returns has to be something Lisp can make and read.

## Decision

Every Rust value is the nearest Lisp value, with no wrapper:

- an integer of any width is a Lisp integer, a float a double or single
  float, a `bool` is `t` or `nil`, a `char` a character;
- a `String` and a `&str` are strings;
- a `Vec`, a tuple, an array and a slice are vectors;
- a struct is a `defstruct`, and so is a variant of an enum that has fields;
  a variant without fields is a keyword;
- `None` is `:none` and `Some(v)` a small struct; `Ok` and `Err` likewise;
- a closure is a function, and a `&mut` to a variable is a locative: an
  object that reads and writes the variable.

[How Rust looks from Lisp](../lisp-interop.md#how-rust-looks-from-lisp) is
the whole table.

## Consequences

- Lisp passes `#(1 2 3)` where Rust wants a slice, and `#'1+` where it wants
  a closure. Nothing is converted at the border.
- A Lisp integer does not know that it is a `u8`. The width is in the code
  that handles it, not in the value, which is what decided
  [0008](0008-generics-are-compiled-for-each-set-of-types.md) and shaped
  [0007](0007-traits-are-generic-functions.md).
- A keyword does not know which enum it belongs to. An `impl Drop` for an
  enum that has a variant without fields is refused for that reason.
- A shared reference is the value it refers to, and so is a `&mut` to a
  struct or a `Vec`. Memory stays safe whatever the checks of
  [0009](0009-ownership-is-checked-within-a-function.md) let through: a
  reference that outlived its owner keeps the value alive.
