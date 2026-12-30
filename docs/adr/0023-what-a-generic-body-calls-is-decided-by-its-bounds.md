# 0023. What a generic body calls is decided by its bounds

- Status: accepted
- Date: 2026-12-28
- Amends [0008](0008-generics-are-compiled-for-each-set-of-types.md): its
  second paragraph, and the consequences that follow from it.

## Context

0008 decided two things. Something generic is compiled once for each set of
types: that stands. And its body is checked for each set of types, not once
against its bounds, so that "a body can do what its bounds do not promise,
as long as every type it is used with can do it". That was accepted as a
leniency.

It is more than a leniency. What a call means is looked up again for each
concrete type, and there a method of the type's own comes before a
trait's. Seen on 28 December 2026:

- `fn measured<T: Area>(plot: &T) -> i32 { plot.area() }`, for a `Plot`
  that has an `area` of its own beside the trait's: -3 where rustc
  prints 9. The bound says which `area` is meant, and is not asked.
- `fn unused<T>(x: T) -> T { x.nowhere() }` in a program that never calls
  it: the program runs. rustc refuses it, E0599.

Inside a method that a trait provides there is a rule already that `Self`
is known by the trait alone. It goes by comparing types, so it is wrong
for another value that happens to have the type. And such methods are
tried with `Self` as a `dyn` of the trait, which is why a trait with one,
beside an `impl` for `&T`, is instantiated without end and refused
(`docs/known-gaps.md`).

## Decision

- **A generic body is checked when it is declared, as it is written.** A
  type parameter stands for itself there, and all that is known of it is
  its bounds. So does `Self` in a method that a trait provides.
- **What is called on such a value is decided there, and nowhere else:** a
  method, a function `T::new()`, a constant `T::N`, an operator. Each is
  the one of the bound's trait. An instance takes the decision and
  chooses the impl for its types from the table
  ([0021](0021-every-impl-is-in-one-table.md)).
- **A body that asks of a parameter what no bound promises is refused
  where it is written,** used or not, with rustc's error.
- **An instance is still compiled for each set of types,** and its body is
  given its types then, as today. The back end and the checks of
  ownership go on reading them from there.
- Left as they are: a parameter bounded by `Fn` or by `Iterator` is the
  closure or the iterator that it stands for, and `impl Trait` in a
  parameter is a trait object. The second is one Lisp function that Lisp
  can call with any such value; as a type parameter it would be none. Both
  are for the step that makes the library.

## Consequences

- `measured(&Plot(3))` is 9, and a type's own `len`, `new` or `default`
  no longer stands in for a trait's inside generic code. Nor does its own
  `clone`, `eq` or `cmp`, or the `read_to_string` of a reader of the
  program's.
- A mistake in a generic body is said at the body, whether or not
  something uses it, and no longer names the types it was being compiled
  for. What is wrong for one set of types alone still names them: a value
  that is moved twice, or what clrust cannot carry out for those types.
- A method that a trait provides is checked once, with `Self` unknown, and
  the refusal with `reached the recursion limit` goes.
- A method that a trait provides to the types that meet a `where` of its
  own, `where Self: Laden` or `where Self::Item: Display`, is made for
  those types and for no other. It
  was made for every impl, and a valid program was refused for the type
  that did not meet it. To call it on such a type is rustc's E0277.
- A number that nothing gave a type to, handed to `T::from` or converted
  with `.into()` where a `T` is wanted, is of the type that the bound
  names: `T::from(0.1)` under `T: From<f32>` is the `f32`'s
  0.10000000149011612 for an `f64`, as in Rust.
- The entry "What a generic body calls is settled by the type" leaves
  `docs/known-gaps.md`, but for what it says of an `impl Into<Label>` in a
  parameter, which is among what is left as it is.
- Unwelcome: a program that leaned on the leniency is refused. rustc
  refuses every such program.
- Unwelcome: every generic body is checked once more than before. The
  suite takes as long as it did, 55 seconds.
- Unwelcome: the checks of ownership are still each instance's. A generic
  function that moves a value twice and that nothing uses is accepted, and
  one that is used says so of the instance.
- Unwelcome: of a type of the library's over a parameter, a `Vec<T>` or an
  `Option<T>`, a method that is not there is said in clrust's own words
  and without rustc's number. The library has methods that are not carried
  out here, so it is not sure that rustc would refuse.
- Unwelcome: a mistake of the compiler's own in a body that nothing uses
  now stops the program, which ran before.
- Unwelcome, and the risk of this decision: the checker has to follow a
  body knowing only bounds, and whatever it cannot follow refuses a valid
  program that ran before. So the new check first ran beside the old one
  over the suite and the three corpora, deciding nothing. It would have
  refused 110 bodies of valid programs in the suite, 3 in Rust by Example,
  13 in TheAlgorithms/Rust and 6 in the crates: conversions, `Deref`,
  readers and writers, iterators and associated types that a bound
  promises. Each was dealt with before the check decided anything, and
  the counts were 0. Six programs of valid generic code written to try it
  further found two more, keys that a bound lends and indexing by a
  bound, which have tests now. The review of the whole change found nine
  more: what a trait asks of an associated type or of its own parameters,
  a `where` about a type with no parameter in it, an operator or a `Deref`
  that a bound promises of a reference, a `where` of a provided method
  about an associated type, a generic method of an impl that is not
  generic, which of two impls a bound's arguments mean, and what `.into()`
  makes under a bound. Each has a test now. There will be others.

## Alternatives weighed

**Keep 0008 and change the order of the lookup:** a trait's method before
the type's own, where the value "came from `T`". The instance does not
know which values came from `T`: it sees an `i32`. The rule for `Self`
guesses by comparing types, and is wrong in the way said above.

**Check once and compile from that alone,** with no second check: the
types are put into the checked tree for each instance. This is rustc's
way. The back end, the moves and the drops read concrete types from the
second check today; doing without it rewrites all three for no change in
what a program does.

See [generics are a function for each set of types](../reference/generics.md#the-body-is-checked-where-it-is-written).
