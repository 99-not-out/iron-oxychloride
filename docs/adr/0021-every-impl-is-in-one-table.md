# 0021. Every impl is in one table, the library's among them

- Status: accepted. The last point of the decision, that iterators stay
  outside the table, is replaced for structs, impls and traits by
  [0027](0027-a-type-over-an-iterator-is-made-for-that-iterator.md).
- Date: 2026-12-28

## Context

An `impl` that a program writes is an entry in a table of its trait, and
choosing among the entries is general: by unifying, with the bounds, for
any type.

The library's 48 traits are declared in Rust text, which the parser reads
as it reads a program. Which of the library's types implement them is
declared nowhere. It is answered by code, a question at a time: four
functions (`builtin-implements-p`, `builtin-bound-p`,
`builtin-associated-type`, `find-conversion`) and six lists of trait names
(`*decidable-traits*`, `*unmodelled-bounds*`, `*iterator-bounds*`,
`*marker-traits*`, `*method-traits*`, `*prelude-traits*`). `x.into()` and
`T::from(x)` are two of these, and do not agree.

A `#[derive]` makes no impl either. `Debug`, `Clone`, `PartialEq`, `Eq` and
`Hash` hold of every type, derived or not.

Where no code can answer, a bound is taken to be met: of the library's
traits only five are decided. Seen on 28 December 2026, each a program of
a few lines:

- `impl<R: Read> Berth for R` beside `impl Berth for Tug`: `Tug.length()`
  is the first one's, and prints 0 where rustc prints 3.
- A `HashMap<f64, u8>` is made and filled. rustc refuses it: an `f64` is
  no `Hash`.
- `#[derive(Nonsense)]` is accepted.

And a bound that is not met is found inside the function, where its body
is compiled for the type, and not at the call, where rustc says it.

## Decision

- **One table holds every impl:** what the program writes, what a derive
  writes, and what the library has for its own types.
- **The library's impls are declared in the Rust text that declares its
  traits,** which moves from a string in the compiler to a file of its own,
  `src/library/std.rs`: `impl Add for i32 { type Output = i32; }`,
  `impl<T: Clone> Clone for Vec<T> {}`,
  `impl<T: Display + ?Sized> ToString for T {}`. The families, a trait for
  each kind of number, are written with `macro_rules!`. A method that such
  an impl leaves out is built in: the back end emits for it what it emits
  today.
- **A derive writes the impl that rustc's writes,** with its bounds:
  `#[derive(Clone)]` on `struct Pair<T>` is `impl<T: Clone> Clone for
  Pair<T>`. A derive of what cannot be derived is refused in rustc's words.
- **Whether a type implements a trait has one answer, the table's:** for a
  bound, for an associated type (`T::Output`), for `<T as Trait>::f`, for
  `.into()` and `T::from`, and for finding a method. No trait is taken to
  be met. Where the table has no impl the trait is not implemented, and the
  program is refused with rustc's error at rustc's place.
- **The table is held to rustc.** For every pair of a trait and a type of
  the library, what rustc says is written down by a script, as the
  expected outputs are, and the suite compares the table with it.
- `Send`, `Sync`, `Unpin` and `Sized` stay as they are: read and ignored.
- **Iterators and closures stay outside the table.** A parameter that is
  bounded by `Iterator`, `IntoIterator` or one of the `Fn` traits is no
  type parameter
  ([0008](0008-generics-are-compiled-for-each-set-of-types.md)): it stands
  for the iterator or the closure, and Lisp has one kind of each where Rust
  has a type for every adaptor and every closure. Those traits are not
  asked of the table, and every iterator is taken to be `Clone` and
  `Debug`.

[Traits are generic functions](../reference/traits.md#one-table-of-impls)
shows the table at work, and
[known gaps](../known-gaps.md#generics-and-traits) says where it stops.

## Consequences

- Whether a type implements a trait is asked in one place. Three of the
  four functions are gone, and three of the six lists. `find-conversion`
  stays, as how a conversion is carried out and no longer as whether there
  is one: which number is made `From` which is the table's answer as well. `*iterator-bounds*` and `*marker-traits*` stay as the names of
  the traits that are outside the table, and `*prelude-traits*` as the
  names that need no `use`.
- A blanket impl applies where its bound is met and nowhere else: the
  first program above prints 3.
- Programs that rustc refuses and that ran here are refused: a map keyed
  by a float, a bound that nothing meets, a derive that there is not.
- A method of the library's can be called by the path that names its
  trait, `<u64 as From<u32>>::from(7)`: the impl is there to be found.
- A program's impl of `AsRef`, `Deref`, `Sum` or `Extend` can be written
  and is found by a bound. `sum()`, `product()`, `extend` and `collect`
  call a program's impl as they call the library's. A `*`, and the search
  for a method, do not go through a program's `Deref`: that is left for
  the library (the step after this one).
- Unwelcome: an impl of the library's that is missing from the text now
  refuses a valid program, where the bound was waved through before and
  the program ran. The comparison with rustc is what finds these: 59,568
  pairs, of 219 types and 272 bounds. Five of them differ, and are listed
  in the check with the reason. The three scores did not go down.
- Unwelcome: fourteen impls are declared that nothing carries out. A bound
  that names one is met, and the program that uses it is refused in
  clrust's words. The check lists those as well.
- Unwelcome: what a method of the library's asks of its types, that the
  key of a `HashMap` is `Eq + Hash`, is still said in Lisp beside the
  method's signature, and not in the Rust text. It moves with the
  library's methods (the step after this one).
- Unwelcome: the compiler reads 1,200 lines of declarations each time it
  is built, which make 4,091 impls. Building it takes 5.0 seconds where it
  took 4.5. Its image is 53.9 MB where it was 48.8, and every executable
  is the image: `hello world` is 54 MB where it was 49, and has 65 MB of
  memory where it had 60. What the reading leaves behind and no program
  has a use for is let go of when the compiler is built, and a check of
  the suite holds that to nothing.

## Alternatives weighed

**Decide more traits in code,** a name at a time added to
`*decidable-traits*`. It is the least work for any one trait. Each trait
stays on two paths, the program's and the library's, and each new one is
again a choice among ten places.

**The library's impls as a Lisp list,** `(("Add" :i32) ...)`. Short for
the plain ones. Bounds, associated types and type parameters would need a
second notation for what Rust's own syntax says already, and the parser
is there.

**Coherence, the orphan rule and object safety** (E0119, E0117, E0038)
are not decided here. They refuse programs that rustc refuses, and
nothing that is valid waits on them.
