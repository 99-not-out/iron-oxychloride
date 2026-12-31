# 0028. A const parameter is a type parameter that stands for a value

- Status: accepted
- Date: 2026-12-31

## Context

`struct Ring<T, const N: usize>` is refused: "const generics are not
supported yet". Of the 374 libraries in one developer's cargo registry, 89
use them, 82 with a `usize` and 12 with a `bool`. They stop 7 of the 14
everyday programs that are still refused, of the 110 written for the review.

The library has them already. `impl<T: Clone, const N: usize> Clone for
[T; N]` is in its text, where an `N` is a type parameter like any other, and
what it comes to is a number. An array's type holds its length as a number,
so `[u8; 3]` against `[T; N]` settles both. Tried on a program's own items,
in memory only: an impl for `[T; N]` works as it is, and two arrays of
different lengths under one `N` are refused. What fails is a number where the
compiler looks for a type: in a name, in the arguments of a struct.

Two rules of Rust's keep this small. A length or an argument may be `N`, or
an expression without a parameter in it, and never `N + 1`. And only the
integers, `bool` and `char` can be the type of a const parameter.

## Decision

- **A const parameter is an entry among the type parameters**, marked with
  the type of its values. It is inferred, defaulted, matched against an impl
  and written out for each set of arguments by the code that does so for a
  type: [0008](0008-generics-are-compiled-for-each-set-of-types.md) and
  [0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md) hold for
  it as they are.
- **A value among the types is the value itself**: a Lisp integer, a Lisp
  character, `:true` or `:false`. None of them is a type, so none can be
  taken for one, and two are the same if they are `eql`.
- **Each set of values is an instance of its own.** `Ring<u8, 16>` is the
  struct `RING<U8*16>` to Lisp, and `total::<3>` the function `TOTAL<3>`.
- **In a body, `N` is a constant of its type.** The check of the body as it is
  written knows its type and no value. In an instance it is the number itself,
  so SBCL sees `(dotimes (i 16))` and an array of 16.
- **An argument is worked out when the type is read**: a literal, a constant,
  another parameter, or an expression in braces. What can be worked out is
  what can be for a length today, with comparisons, `!`, `&&` and `||` added
  for `bool`, and calls of the library's functions on such values,
  `2_u64.pow(63)`: the compiler has those already, and runs them.
- **The refusals are rustc's**: a type where a value is wanted and the reverse
  (E0747), a value of the wrong type (E0308), one that nothing says (E0284),
  arithmetic on a parameter, a parameter in a pattern (E0158), and a `f32` or
  a `&str` as the type of one.

## Consequences

- Matrices with their sizes in their types, buffers of a fixed capacity, and
  traits for arrays of any length compile.
- A size that is wrong is refused when the program is compiled.
- Lisp can ask for one more, as for any generic: `(rust:eval "total::<9>")`.
- Unwelcome: a program that uses thirty sizes compiles thirty functions, as
  rustc does. SBCL is slower at it.
- Unwelcome: a `const fn` that is called in a length or an argument is still
  refused, `[u8; size()]`, and so are the few functions of the library's that
  are written in Rust here, `100_usize.div_ceil(8)`. Seven of the 374 libraries do it. It needs the
  compiler to run a program's function while it reads the program's types,
  which is a decision of its own.

## Alternatives weighed

- **A length kept at run time**, one Lisp function for all sizes. Less to
  compile. But `[[0; W]; H]` needs `W` where there is no array to ask, two
  impls can differ by the value alone, `impl Door<true>` and `impl
  Door<false>`, and every use would be slower for it.
- **A list of const parameters beside the list of type parameters.** Nothing
  could mistake one for the other. But every place that goes through the
  parameters would go through two lists, and Rust lets them be mixed.
- **A wrapper, `(:const 3)`, for a value among the types.** It would be a
  type like the rest to every function that takes one apart. But an array's
  type has held a bare number since the beginning, all of the compiler reads
  it, and there would be two forms of one length.
