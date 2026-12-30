# 0024. The library is a crate with Rust's modules, and a path is resolved in it

- Status: accepted
- Date: 2026-12-30

## Context

The library's 61 traits and the 4,091 impls of its types are declared in
Rust, in one file, `src/library/std.rs`
([0021](0021-every-impl-is-in-one-table.md)). The file has no modules, and
nothing else of the library has a place either. A type is known by its
name alone: 38 generic types in one list, 61 plain ones in another, and
153 names in a third, which is a guess at what Rust's library calls
something. A function is found by the last word of its path and the one
before it, `mem` and `swap`. Whether a path begins with `std`, `core` or
`alloc` is asked in thirteen places of the compiler, each for itself, and
what stands between that word and the last two is not looked at.

Seen on 30 December 2026: of twenty programs that name the library by a
path, eight that rustc refuses run.

- `use std::wrong::HashMap;` and `use std::fs::HashMap;` (rustc: E0432).
- `std::collections::Vec::new()`, `std::collections::Duration::from_secs(3)`
  and `wrong::mem::swap(&mut a, &mut b)` (E0433).
- `HashMap::new()` and `Duration::from_secs(3)` with no `use` at all
  (E0433): a name of the library's is in scope whether or not Rust's
  prelude has it.
- `alloc::string::String::from("b")` with no `extern crate alloc;` (E0433).

On the Lisp side the library has one package, `CLRUST-STD`, of 77 names,
none exported: its traits, and the structs that are declared in Rust. A
program's module is a package
([0011](0011-a-module-is-a-package.md)), there is one crate, and what
compiled code calls is the runtime's
([0018](0018-the-runtime-is-a-package-and-a-system-of-its-own.md)).

## Decision

- **The library is a crate, `std`, and is written as one.**
  `src/library/std.rs` is its root and declares its modules,
  `pub mod collections;`, each a file under `src/library/std/`. It is read
  when the compiler is built, by what reads the modules of a program.
- **Each thing of the library is declared in the module where Rust has
  it:** a type, a trait, an impl, and a function or a constant
  ([0025](0025-a-function-of-the-library-is-declared-in-rust.md)). Where
  Rust has it at a second path, a `pub use` says so:
  `std::collections::HashMap` is `std::collections::hash_map::HashMap`.
- **A type whose values are Lisp's own is declared by its name and its
  parameters,** `pub struct HashMap<K, V>;`, and Lisp says what it is: a
  `Vec` is a vector and a `HashMap` a hash table
  ([0004](0004-rust-values-are-lisp-values.md)). One that is an ordinary
  struct or enum is declared in full, as `Range` and `Reverse` are today.
- **The prelude is declared as well.** `std::prelude::v1` is a module of
  `pub use`s, and what a program may name without a `use` is what that
  module has, and no more.
- **`core` and `alloc` are the same crate by another name,** for the
  modules that Rust's `core` and `alloc` have, which the declaration of
  each module says. `alloc` wants its `extern crate alloc;`.
- **A path is resolved against this tree by the code that resolves a path
  in the program's own modules,** and by no other. A path that Rust's
  library has not is refused in rustc's words, with rustc's number and
  place.
- **On the Lisp side the crate is the package `RUST.STD` and each module a
  package under it,** by the rule for a program's modules: `std::ops` is
  `RUST.STD.OPS`. In it is what the library's Rust declares that has a
  Lisp name of its own: the traits, the structs that are declared in
  full, and the functions that are written in Rust
  ([0026](0026-what-the-library-can-say-in-rust-it-says-in-rust.md)).
  What is `pub` is exported.
- **The runtime stays what it is,** one package of what compiled code
  calls. `vec-push` is not `Vec::push`: it is what a call of `Vec::push`
  is made of.
- Macros stay where they are: `println!` and `vec!` are the parser's
  ([0012](0012-macro-rules-is-expanded-by-the-parser.md)).

## Consequences

- The eight programs above are refused as rustc refuses them.
- There is one answer to where a thing of the library is, and rustc is
  asked about it: the check of 0025 writes each declaration by its full
  path.
- The thirteen places that know the words `std`, `core` and `alloc`
  become one.
- A second crate has a place to go. What a crate of somebody else's needs
  besides is decided when there is one.
- Lisp finds what the library has that is Lisp's to call by the usual
  means, a package at a time.
- Unwelcome: a line that ran stops running. At the prompt,
  `HashMap::new()` wants its `use` first, as it does in a file.
- Unwelcome: `core` is told from `std` by the module and not by the
  thing. Where Rust's `core` has a module with less in it than `std`'s
  has, a path through `core` to what only `std` has is taken.
- Unwelcome: the Lisp names of the library's structs move with their
  modules. `clrust-std::make-range<usize>` is
  `rust.std.ops:make-range<usize>`, and
  [the two languages together](../lisp-interop.md) says so.
- Unwelcome: the library's text is in some fifty files where it was in
  one, and every image carries what it declares. Measured when all of it
  had moved: the compiler builds in 5.2 seconds where it took 5.1, and
  an executable is 61 MB where it was 55.
- Unwelcome: each `use` of a program's is looked up in the tree. A program
  of forty `use`s and one small function is turned into Lisp in 0.88
  milliseconds where it took 0.68.

## Alternatives weighed

- **A table of paths in Lisp,** name to module, and no modules in the Rust
  text. Less to write. But it is a second place that says where a thing
  is, beside the text that declares the thing; and rustc could not be
  asked about it by the check that asks about the rest.
- **Leaving the leniency in, as a kindness.** rustc is the judge
  ([0005](0005-rustc-is-the-judge.md)), and a program that runs here and
  not there is a difference, however kind.
- **Bare packages, `STD.COLLECTIONS`.** Shorter. But the names of Rust's
  crates are the kind of names that Lisp's libraries take for their
  packages (`log` and `regex` are two that both have), and a crate of
  somebody else's would land on one. Under `RUST.` it cannot. This is a
  matter of taste more than of engineering, and it is the one thing here
  that is.
- **A Lisp function for every function of the library, by its Rust
  name:** `rust.std.collections:hash-map.get`. It would make the library
  look in Lisp as it looks in Rust. But of some 760 functions, about 310
  are no function: each is a form that is made for the call, and some
  ninety of those are made from the types of the call (an order, a drop
  or a width that is handed in), so there is no one thing to name and
  the list would have holes. The rest would each have a second name that
  nothing compiled uses, to be kept right beside the first. And Lisp has
  no need of them: a Rust value is a Lisp value, with Lisp's own
  functions.
- **Splitting the runtime by family,** `CLRUST.RUNTIME.VEC`. Its 831 names
  say their family already (`vec-`, `iter-`, `hash-`, `str-`), as Lisp's
  names do, and nothing clashes.
