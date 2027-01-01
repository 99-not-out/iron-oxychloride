# 0040. Lisp calls generic Rust by its plain name

- Status: accepted
- Date: 2026-12-31

## Context

A generic function of Rust's is compiled for each set of types that some Rust
uses ([decision 0008](0008-generics-are-compiled-for-each-set-of-types.md)).
Lisp has `TALLY<I32>` if Rust used `tally` with an `i32`, and nothing called
`TALLY`. So a Lisp program that uses a Rust library needs some Rust of its own
that uses each function with the types wanted: `wharf`, in `examples/kafka`,
is there for little else.

Lisp can do without that. The compiler is in the image, and in every
executable. `(rust:eval "tally::<char>")` already makes a function when it is
asked. What is missing is that a call does the asking.

## Decision

**Each generic function and method has a Lisp function under its plain name**,
`TALLY`, `RECORD.FROM-KEY-VALUE`, `PRODUCER.SEND`, which its package exports
where it is `pub`. A call of it looks at the arguments, has the compiler make
the function for their types if there is none yet, keeps it, and calls it. This
is for Lisp alone: Rust's own calls stay as they are, bound when they are
compiled, and so does a Lisp call of `TALLY<I32>`.

A trait's method has a plain name already, that of a generic function of
Lisp's. Where that has no method for a value of Rust's, the same is done. CLOS
asks `no-applicable-method`, so the methods that the function has are still what
implements the trait, and nothing is slower for a value that it has one for.

**The types are read off the arguments, and only where the signature leaves
them open.**

| the value | is taken for |
| --- | --- |
| a struct, or a variant with fields | its own type, parameters and all |
| a string | `&str` |
| an integer | `i32`, as Rust takes a number that nothing else settles; one that does not fit is an error that says so |
| a double, a single, a character, `t` and `nil` | `f64`, `f32`, `char`, `bool` |
| a vector of `(unsigned-byte 8)`, and of the other types that Lisp has arrays of | `u8`, and so on, for its elements |
| any other vector, a map or a set | what its first element, or its first entry, is |

**What no value says is said in Rust**, with a turbofish:
`(rust:call "quay::parsed::<u8>" "12")`. That is also how an `i64` is asked
for, or the element of an empty vector. Any path of a function will do. The
standard library's own generic functions have no plain names, and are called
like this: `(rust:call "std::cmp::max" 3 9)`.

**Rust still checks.** A set of types that the bounds do not allow is refused
at the call: the error is the one that rustc numbers, as a Lisp condition.

**Two things more, for the rest of what `wharf` does:**

- `(rust:value (producer.send producer record))` is what is in an `Ok` or a
  `Some`. For an `Err` it signals a condition that says what the error's
  `Display` says, and for a `None` one that says that. It is a macro, since the type of the error is known from the
  function that is called, and not from the value: `Error::NoHostReachable` is
  a keyword.
- `(rust:do-each (set sets) ...)` goes through whatever Rust's `for` would,
  an iterator that a crate wrote for itself included.

## What was tried

A throwaway of 70 lines, over `rust:eval`, sent messages to a Kafka broker and
read them back from Lisp, by kafka-rust and with nothing of `wharf`'s. A key of
the type `i32` was refused: ``E0277, the trait bound `i32: AsBytes` is not
satisfied``. The first call for a set of types took 2.4 ms; one after that 0.46
µs, where the function called straight took 0.06.

## Consequences

- As it was built, the first call for a set of types takes one to five
  milliseconds, and one after that 0.2 µs, half of it the function's own. What
  Rust compiles to has not changed, and neither has how fast it is.
- An error in the types comes when the call is made, and not before.
- A plain name is a name like any other. The accessor of a field that would have
  had it moves aside ([decision 0019](0019-a-lisp-name-comes-from-one-table.md)).
- The types hang on the values. A function that is called with `#(1 2)` and with
  `#(1.5d0)` is two functions, and each stays in memory.
- `T` as an `i32` is a guess that can be wrong: a trait that a crate has for
  `i64` only is refused, and has to be asked for by name.
- Rust's rules about borrowing are not looked at, as in any call from Lisp now.
- Lisp that calls in a tight loop should name the function that it means,
  `TALLY<I32>`.
- `wharf` shrinks to what makes a producer and a consumer in one call.

## Not chosen

- **Compiling each generic function once for any type**, with a trait's methods
  looked up at run time. It would be a second way of compiling everything, with
  its own mistakes, to save 2.4 ms.
- **Trying integer types until one meets the bounds.** What a call means would
  change when a crate gains an impl.
- **A list of types to compile in advance**, in `load-crate`. It is what the
  shim is, written elsewhere.
