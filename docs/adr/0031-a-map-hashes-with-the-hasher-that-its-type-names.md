# 0031. A map hashes with the hasher that its type names

- Status: accepted
- Date: 2026-12-31

## Context

`DefaultHasher` is the one hasher. `impl Hasher` is refused, `HashMap` has two
parameters, and `BuildHasher`, `RandomState` and `with_hasher` are not there.
22 of 407 crates write a hasher, `adler2` and `similar` among them: `adler2`
is what `miniz_oxide` stands on.

Much of it is in place. A map is made with the `==` and the `hash` of its
keys, and keeps them
([0022](0022-comparing-hashing-and-cloning-are-functions-of-the-type.md)). A
`hash` is compiled for each hasher it is used with, and says so in its name,
`CALL-SIGN.HASH.HASH<DEFAULT-HASHER>`. What a type feeds a hasher is rustc's.

## Decision

- **`Hasher` is a trait that a program can implement**, with `finish` and
  `write`. Each `write_u8` and so on that it leaves out goes to its `write`,
  as in Rust.
- **`HashMap<K, V, S = RandomState>` and `HashSet<T, S = RandomState>`.** The
  third parameter is part of the type, and a map keeps the hash function that
  its `S` makes: build a hasher, feed it the key, ask for the number.
- **`BuildHasher`, `BuildHasherDefault`, `RandomState`, `with_hasher`,
  `with_capacity_and_hasher`, `hasher` and `hash_one`** are declared as the
  rest of the library is.
- **`DefaultHasher` keeps its direct way**: a map that names no hasher is made
  and searched by the code that does it today, and is no slower.

## Consequences

- Crates that bring a faster hasher work, though they are no faster here.
- Unwelcome: `RandomState` is the same in every run, where Rust's differs.
- Unwelcome: a map gives its entries in the order they were put in, whatever
  the hasher. With a fixed hasher Rust's order is fixed too, and is another.
  A program that prints it differs, and that goes into the known gaps.

## Alternatives weighed

- **Taking the third parameter and hashing with `DefaultHasher` anyway.** Most
  programs could not tell. But a hasher that treats two keys alike, or counts
  what it is fed, is a program that would do something else.
