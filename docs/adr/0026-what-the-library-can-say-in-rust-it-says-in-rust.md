# 0026. What the library can say in Rust it says in Rust

- Status: accepted
- Date: 2026-12-30

## Context

Everything that the library does is Lisp: a function of the runtime's, or
a form that is made for the call. That is so even of a function that is
nothing but other functions of the library, `Result::or_else` or a
slice's `starts_with`. Each such needs a signature, a function that makes
its form, often a function of the runtime's and its export, and somebody
to think of what it drops, what it moves and what it lends. So they are
written when a program asks, and not before. Seen on 30 December 2026, of
28 lines of everyday Rust, 13 are refused for a method that is not there:
`or_else`, `is_none_or`, `take_if`, `partition_point`, `is_sorted`,
`starts_with` and `ends_with` of a slice, `cmp::max_by`,
`next_power_of_two`, `dedup_by_key`, `retain_mut`, `rsplitn`,
`split_inclusive` and `try_fold`.

A body in the library's text is not new. The methods that `PartialEq` and
`PartialOrd` provide have theirs there
([0022](0022-comparing-hashing-and-cloning-are-functions-of-the-type.md)),
and `Range` and `Reverse` are structs in it. And the compiler compiles
such code: for the review of December 2026 a miniature of the library was
written in Rust, an `Option` with its combinators, methods on slices with
their bounds, adaptors of iterators, a `Sum` of its own, and 12 of its 16
programs ran as under rustc.

What it costs was measured. Four combinators of `Option`, written in Rust
and called five million times each, take 82 to 86 ms where the ones that
are built in take 55 to 60: a call where there was a form in line. For
the review, a chain of three adaptors of iterators written in Rust took
647 ms for twenty million items where the built-in ones took 176 to 190.

## Decision

- **A function of the library may have a body,** in the library's text
  ([0025](0025-a-function-of-the-library-is-declared-in-rust.md)). It is
  then a function as a program's is: checked against its bounds once, when
  the compiler is built
  ([0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md));
  compiled for each set of types that a program uses it with
  ([0008](0008-generics-are-compiled-for-each-set-of-types.md)); named by
  the one table ([0019](0019-a-lisp-name-comes-from-one-table.md)), in the
  package of its module
  ([0024](0024-the-library-is-a-crate-with-rusts-modules.md)).
- **What is missing and needs nothing but the rest of the library is
  written so.** A combinator or an algorithm that is added comes in Rust,
  and needs no Lisp.
- **What is there and works stays as it is,** a form or a function of the
  runtime's. One that is found wrong where a body in Rust could not be,
  in what it drops or lends, gets a body and is not patched.
- **What the values are made of stays in Lisp:** numbers, strings,
  vectors and hash tables, iterators and their adaptors, files, threads
  and time.
- **The text is our own.** A body is written from what the function is
  documented to do and from what rustc's does when it is run. It is never
  copied or adapted from the source of Rust's library, which is not in
  the public domain.
- **The first of them are ten that are refused today:** `Result::or_else`,
  `Option::is_none_or`, `Option::take_if`, `partition_point`, `is_sorted`,
  `starts_with` and `ends_with` of a slice, `cmp::max_by`, `cmp::min_by`
  and `next_power_of_two`. Written in Rust as a program may write them,
  under other names, the ten give what Rust's own give, under rustc and
  here.

## Consequences

- Such a function is as right as a program's function is, by the same
  checks: its types, its bounds, what it moves, drops and lends, and where
  it panics. There is no second model of it to keep.
- To add one is to write Rust, and to ask rustc about its signature
  (0025).
- The library's own text is a test of the compiler, every time that the
  compiler is built.
- Lisp can call one that is not generic by its Rust name, in the package
  of its module, as it calls a program's.
- Unwelcome: a call where there was a form in line. For the smallest
  combinators that is half as long again, at four nanoseconds a call. It
  is why what is there stays, and why iterators stay in Lisp.
- Unwelcome: one Lisp function for each set of types that a program uses
  it with, compiled when the program is. Measured: a program that calls
  one for ten types takes 9 milliseconds longer to start than one that
  calls a method that is a form in line, so about one for each.
- Unwelcome: a mistake in a body stops the compiler from being built, and
  what is wrong is said in `build/image.log` and nowhere else.
- Unwelcome: the names of these show in what a program expands to and in
  a backtrace, `OPTION.TAKE-IF<I32>`, where a built-in method shows as its
  form.

## Alternatives weighed

- **Nothing in Rust.** Each of the thirteen is then a signature, a form
  and a list of names to remember, in Lisp, as the 760 are.
- **Most of the library in Rust, on a few functions of the runtime's.**
  The checks would be right for all of it at once. But the measurements
  say where it stops: the chain of iterators is three and a half times
  slower, and the methods of numbers and strings are made of what Lisp's
  values are. And every program would compile what it uses of it, for
  each set of types.
- **Declaring such a function inline to Lisp,** so that it is a form in
  line again. It would win back the four nanoseconds. But a function that
  is inline is in every caller, compiled again there, and it is exactly
  the smallest ones, used with the most types, that would be copied most.
  Not for now.
- **Moving what is there into Rust as well,** for one way of doing it.
  It would be slower where it is fastest today, and it would be a change
  to what works for the sake of the change.
