# 0022. Comparing, hashing and cloning are functions of the type

- Status: accepted
- Date: 2026-12-28

## Context

`==`, `<`, `cmp`, `sort`, `max`, what the ordered collections and the hash
maps do, and `clone` are four functions of the runtime for every type:
`rust-equal`, `rust-compare`, `rust-hash` and `clone-value`. Each looks at
the Lisp value to find out what it has been given.

A value does not always know. A struct does, and an impl that the program
wrote is found on its class. A variant without fields is a keyword
([0004](0004-rust-values-are-lisp-values.md)), and a keyword does not know
its enum. Seen on 28 December 2026:

- `enum Tide { Low, High }` and `enum Alarm { High, Low }`, both derived:
  a sorted `Vec<Tide>` is `[High, Low]`, in the order of the other enum.
- An `impl Ord` that a program writes for an enum is not what `sort` or
  `max` call: `[First, Middle, Morning]` where rustc has
  `[Morning, Middle, First]`.
- An `impl Hash` written by hand is refused, as the reference says.

The review of 27 December showed the first of these reaching across
crates: loading a second crate changed what a function of the first
returned.

The compiler knows the type at every one of these places, since each
instance is compiled for its types
([0008](0008-generics-are-compiled-for-each-set-of-types.md)). And going by
the value is slow: the review of 27 December measured a million `==` on a
struct of two fields at 162 ms, against 6 ms for comparing the fields.

## Decision

- **`PartialEq`, `PartialOrd`, `Ord`, `Hash` and `Clone` of a type are Lisp
  functions made for that type.** For a struct or an enum it is what the
  program wrote in its impl, or what a derive writes, field by field, each
  field through the function of its own type: `POINT.PARTIAL-EQ.EQ`,
  `POINT.ORD.CMP`, `POINT.HASH.HASH`, `POINT.CLONE.CLONE`. For a type of the
  library's it is what the runtime has: the function that goes by the
  value where nothing of a program's is inside (a `Vec<u8>`), and one that
  is handed the function of what it holds where something is (a
  `Vec<Point>`).
- **The compiler calls the function of the type that it knows** where it
  compiles `==`, `<`, `.cmp()`, `.clone()`, `.hash()` or `assert_eq!`.
- **A function of the library that compares, hashes or copies what it
  holds is handed the function:** `sort`, `contains`, `dedup`, `max`,
  `binary_search`. A `HashMap` and a `HashSet` are made with the `==` and
  the `hash` of their keys, and a `BTreeMap` and a `BTreeSet` with the
  order, and keep them. A `BinaryHeap` is handed its order by each call
  that needs it.
- **`Hash` is a trait like the others,** with `Hasher`: an `impl Hash` of
  the program's is its type's function. `DefaultHasher` is the one hasher,
  and it is rustc's: what each type feeds it was read off rustc, so
  `finish` gives the number that rustc gives.
- **The four functions that look at the value stay,** for Lisp to call and
  for a collection that Lisp made. In the runtime's own functions the new
  argument may be left out, and is then one of the four: what Lisp code
  calls today it can call tomorrow. Each of the four asks a struct for the
  function of its type.
- **Printing is left as it is.** `{}` and `{:?}` go by a type that the
  compiler hands the writer already. Whether a type can be printed is the
  table's answer ([0021](0021-every-impl-is-in-one-table.md)).

[Deriving and writing the standard traits](../reference/traits.md#comparing-hashing-and-cloning)
shows the functions, [HashMap and HashSet](../reference/hashmap.md#hashing)
the hasher, and [known gaps](../known-gaps.md#generics-and-traits) where
this stops.

## Consequences

- The three programs above print what rustc prints, and
  `Some(a) == Some(b)`, `contains` and `dedup` use an `impl PartialEq` of
  the program's. The entry "Comparing looks at the value" leaves
  `docs/known-gaps.md`.
- One enum's order no longer depends on what other enums there are, in
  this crate or another.
- A comparison of two types goes by the impl that the table has for the
  pair. A program's `impl PartialEq<Feet> for u32` is what `3 == Feet(3)`
  calls, and what a `Vec<u32>` and a `Vec<Feet>` are compared by. `ne`,
  `lt`, `le`, `gt` and `ge` are methods that the two traits provide,
  written in the library's own Rust: an impl may write one again, and the
  operator then calls it.
- Comparing is typed code, with no table looked up for each value. With
  `--release`, a million `==` on a struct of two fields take 4 ms where
  they took 104; sorting 200,000 of them 59 ms where it took 457; cloning
  a Vec of a thousand structs two thousand times 127 ms where it took 392;
  and 2,400,000 inserts and lookups in a `HashMap` keyed by such a struct
  0.39 s where they took 1.37.
- A program can print a hash, or share work out by one, and get rustc's
  number: for the integers, `bool`, `char`, text, tuples, arrays, slices,
  `Vec`, `VecDeque`, `LinkedList`, `Option`, `Result`, `Box`, `Rc`, `Arc`,
  references, `BTreeMap`, `BTreeSet`, `Ordering`, `Duration`, paths,
  `OsStr`, the ranges that are values, and every struct and enum, derived
  or by hand.
- A map is asked for a key by what the key lends, and finds it: one with
  keys `Rc<Plot>` by a `&Plot`, which was not found before.
- There are more Lisp functions: one for each of these traits and each
  type that uses it.
- Unwelcome: from Lisp, `rust-equal` on two plain variants of an enum that
  has its own `PartialEq` still compares the keywords, since the keyword is
  all that it is given.
- Unwelcome: a map that Lisp made and handed to Rust hashes by value, and
  one that Rust made hashes by type. Each agrees with itself.
- Unwelcome: a map keeps the functions that it was made with. At the
  prompt, one that was made before its key type's `cmp` or `hash` was
  written again goes on by the old one.
- Unwelcome: a `BinaryHeap` is a Lisp vector
  ([0004](0004-rust-values-are-lisp-values.md)), which has nowhere to keep
  an order. Compiled code hands the order to each function of the runtime
  that pushes or pops, and Lisp that calls one of those itself, and not
  through Rust, has to as well.
- Unwelcome: where the library puts values in order it asks `Ord::cmp`,
  and rustc's library asks `lt` or `partial_cmp` in some of those places.
  A type whose two orders disagree, which Rust calls a mistake, can be
  sorted the other way round.
- Unwelcome: inside a `Vec`, an array, a slice or a tuple the comparing
  asks `eq` of what is held, and rustc's library asks `ne` in some of those
  places. A type whose `ne` is not the opposite of its `eq`, which Rust
  calls a mistake, compares differently there.
- Unwelcome: the `eq` and `ne` of a type of the library's, called as
  methods, still go by a list of pairs that the compiler keeps, and not by
  the table. The two differ for a pair that only one of them has.
- Unwelcome: there is one hasher. An `impl Hasher` of the program's is
  refused, and `BuildHasher`, `RandomState` and `HashMap::with_hasher` are
  not there. That is what lets `hash<H: Hasher>` be one function of the
  type; a second hasher is for the step that makes the library.
- Unwelcome: what a type of the library's feeds a hasher is written down
  twice, by the compiler for a type that it knows and by the runtime for
  the type that a trait object holds. One test hashes every kind both
  ways against rustc's numbers.
- How a type of the library's is cloned stays a description that the
  runtime reads, with the struct's function named in it. Every place that
  clones goes through that description already.

## Alternatives weighed

**Let a plain variant know its enum:** a symbol of the enum's own, or a
struct, in place of the keyword. One function for all types would then
order enums rightly. It changes what Lisp code writes for a variant today,
`:low`, and what 0004 decided; it stays slow; and an `impl Hash` by hand,
`Ok` against `Err` and a float that is not a number would each still need
their own answer.

**Generic functions of CLOS,** `(defgeneric rust-eq (a b))`. A struct's
class can have a method. A keyword and an integer cannot be told from
another enum's or another width's, which is why
[0007](0007-traits-are-generic-functions.md) has plain functions for them.

**Any hasher, with `hash` made for each.** A program's own `impl Hasher`
would work as a type parameter does. A map would still hash with the one
hasher unless it took a `BuildHasher` as well, which every method of every
map would then carry; and a hasher of the program's own without that is of
little use.
