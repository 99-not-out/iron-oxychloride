# 0027. A type over an iterator is made for that iterator, and a function is not

- Status: accepted. It replaces the last point of the decision of
  [0021](0021-every-impl-is-in-one-table.md).
- Date: 2026-12-31

## Context

[0008](0008-generics-are-compiled-for-each-set-of-types.md) and
[0021](0021-every-impl-is-in-one-table.md) kept iterators apart. Lisp has one
kind of iterator where Rust has a type for every adaptor, so a parameter with
the bound `I: Iterator` was no type parameter: it stood for the iterator. For
a function that is right, and cheap: one Lisp function takes them all.

For a struct it is not enough. `struct Pairs<I: Iterator>` can be over the
library's iterator, over a `Range`, which is a struct of its own, or over
another `Pairs`. `impl<I: Iterator> Tally for I` is for each of them. And
`held: Option<I::Item>` needs to know what the one at hand yields. The 110
programs of everyday Rust that were written for the review of December 2026,
without looking at what clrust takes, were refused for this in three ways.

## Decision

- **On a struct, an enum, an impl or a trait, `I: Iterator` is a bound like
  any other.** The table of impls answers it: for the program's own iterators
  from their impls, for a range from the library's, and for the one type
  that all the library's other iterators have, `Iter` of what it yields.
  `I::Item` follows from the impl.
- **On a function the parameter still stands for the iterator.** One Lisp
  function serves every caller, as before.
- **`DoubleEndedIterator` and `ExactSizeIterator` are traits that a program
  implements.** Of the library's iterators, whether one has a back is still
  found out as the program runs.
- **Closures stay outside the table.** Nothing was refused for want of it.

## Consequences

- An adaptor written as Rust programs write them compiles.
- `Pairs<I>` over two adaptors that yield the same type is one Lisp struct
  where rustc makes two. Nothing in a program can tell.
- Unwelcome: a function that takes an `I: Iterator` and returns a
  `Pairs<I>` returns a `Pairs` of the one iterator type, and not of the
  type that was handed in. Where the caller has written that other type out,
  the two do not agree.
- Unwelcome: a function bounded by `DoubleEndedIterator` takes an iterator of
  the program's that is not one, and panics when it is asked for the back.
  rustc refuses it.

## Alternatives weighed

- **A type for every adaptor, as in Rust.** Everything above would follow,
  `{:?}` of an iterator in a variable as well. But each chain in a program
  would be types and functions of its own to compile, where a chain is now
  some calls of the runtime. That was measured for
  [0026](0026-what-the-library-can-say-in-rust-it-says-in-rust.md): it is
  three and a half times slower.
- **A function made for each iterator too.** It would close both unwelcome
  points. Every function that takes an iterator would be compiled again for
  each kind it is given, for the sake of two cases that none of the
  programs measured against depends on.
