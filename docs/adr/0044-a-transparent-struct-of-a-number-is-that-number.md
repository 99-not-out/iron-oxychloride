# 0044. A transparent struct of a number is that number

- Status: accepted
- Date: 2027-01-02

## Context

A struct is a `defstruct` ([0004](0004-rust-values-are-lisp-values.md)), so a
`struct StateId(u32)` is an object with a number in it, and a `Vec` of a million
of them is a million objects. Under `#[repr(transparent)]` Rust promises that such a
struct is laid out as what is in it, and a program that writes that leans on it: it
takes a `&mut [u32]` for a `&mut [StateId]` and changes what is there. Here that is
a panic, since what was made for the look is not what is there
([0037](0037-a-raw-pointer-is-a-place-not-an-address.md)). `regex-automata` fills
the table of its fastest engine in this way. Of 905 libraries in one developer's
cargo registry, 71 have such a struct of a number.

## Decision

- **Which**: a struct that is marked `#[repr(transparent)]`, and whose one field that
  is no `PhantomData` is an integer, a float, a `bool`, a `char`, a `NonZero`, or
  another such struct. For a generic one this is decided for each set of types. One
  that implements `Drop` stays a struct: a number cannot say that it is to be dropped.
- **It is that number when the program runs**, in a variable, a field, a `Vec` and a
  map. A copy of it is nothing to make, and a `&mut` to it is a locative, as one to
  any number is.
- **What type it is, the compiler knows and the value does not**, as with an `f64` or
  an enum: an impl for it is plain functions
  ([0007](0007-traits-are-generic-functions.md)), a `dyn Trait` of it is in a box that
  names its type, and `{:?}` goes by the type.
- **A row of the one is a row of the other.** A `&mut [u32]` that is taken for a
  `&mut [StateId]` is the same row, and what is changed in it is changed.
- **Lisp keeps the constructor and the accessor**: `(make-state-id 5)` is 5, and
  `(state-id-0 x)` is `x`, which `setf` can set. There is no `state-id-p` and no
  class to write a method on.
- **A struct that is not marked stays as it is.**

## Consequences

A table of 200 states, 51,200 entries, walked by four million bytes; and a `Vec` of
a million, in milliseconds. The second column is the same program with a plain `u32`:

| | a struct | the number | rustc |
| --- | --- | --- | --- |
| walk the table | 95 | 38 | 11 |
| fill the `Vec` | 16 | 7 | 1 |
| sort it | 300 | 110 | 11 |
| look through it | 103 | 23 | 0.2 |

The first column is with copies that are made by a function of the type, as they are
from now on for every struct and enum that Rust copies. When they were made by
looking at the value, the walk took 754. What a derive writes of such a struct, its
`==`, its order and its `hash`, is what is done for the number.

- `regex-automata` builds the tables of its fastest engine, which was a panic.
- Unwelcome: to mark a struct changes what Lisp sees of it. A `defmethod` on its class
  has nothing to hold on to any more.
- Unwelcome: a generic function that Lisp calls by its plain name takes such a value
  for an `i32`, as it does any integer
  ([0040](0040-lisp-calls-generic-rust-by-its-plain-name.md)). The type has to be said.
- Unwelcome: what a number cannot do, such a struct cannot either. An
  `Rc<RefCell<StateId>>` is no `Rc<RefCell<dyn Trait>>`, for the cell would have to
  say what is in it.
- An `impl Drop` has to be compiled with the struct, and is refused later: what
  was compiled before it would drop none.

## Alternatives weighed

- **Every struct of one number, marked or not.** It would be faster in more places:
  the busiest type of `regex-automata`'s usual engine is not marked. But a
  `struct Metres(f64)` would be a bare double in Lisp, with no class and no name, and
  nobody would have asked for it. Marking is asking.
- **A row that knows that it is seen as structs**, and makes one for each look and
  takes it apart for each change. Only the panic would go. Every index into any row
  would have to ask what kind of row it is.
- **Every transparent struct, whatever is in it.** One that ends in a slice or a `str`
  holds the very row already. For a `String` or a `Vec` it would save one step, and
  cost the class.
