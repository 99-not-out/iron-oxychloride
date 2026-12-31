# 0029. A crate is compiled once, into a package of its own

- Status: accepted
- Date: 2026-12-31

## Context

A program is one crate, with the library's `std`, `core` and `alloc`. A `use`
of any other crate is refused (E0432, E0463), and there is no Cargo: features
are turned on by binding a Lisp variable.

Of the 407 crates that one developer's cargo has fetched, the newest version
of each, 137 need no other crate. 80 more need only crates that have neither
a build script nor a procedural macro. The rest need one of those, or are one.

Four crates were compiled with what they depend on folded in as a module, by
hand, to see what else they want. `markdown` compiled as it is. `miniz_oxide`
compiled once five things were taken out of it. `textwrap`, without the
segmenter that it asks for by default, wants three at least, and `similar`
seven. Most of them are small. None of their tests has been run.

The library is a crate of its own already
([0024](0024-the-library-is-a-crate-with-rusts-modules.md)): a package, a tree
of modules, tables of its own. Every generic function, constant and impl
records the crate it was written in, and is compiled there. What is not
general is how a path says that it has left the program: it can only have
gone to `std`.

## Decision

- **A crate is compiled by itself, once, into a package of its own**:
  `RUST.MINIZ-OXIDE`, as the library is `RUST.STD`, with a package under it
  for each module. A second version of one crate has its version in the name.
  A program stays where it is, in `RUST-USER`.
- **A crate knows its dependencies by name**, those that its manifest gives
  it, and a path that begins with one goes on in that crate's modules, by the
  code that walks every other path. What a path comes to says which crate it
  is in. `std` becomes one case of that.
- **`Cargo.toml` says what a crate is**: its name, edition and library, its
  features, and its dependencies, by path or by version, optional or renamed,
  for this machine. Features are resolved by Cargo's rules (its resolver 2).
  The reader of TOML is ours.
- **clrust fetches nothing.** A dependency is found by its `path`, in a
  `vendor/` directory, or where cargo keeps what it has fetched. `Cargo.lock`
  says which version, and without one it is the newest that is there and
  fits. What is not there is named, with the advice to run `cargo fetch`.
- **The commands take a directory as they take a file**: `clrust run DIR`,
  `test`, `build` and `expand`. `clrust test DIR` runs the library's tests and
  then each file of `tests/`, which is a crate that uses it. Lisp says
  `(rust:load-crate "DIR")`, and may then call what is `pub`.
- **`#[macro_export]` works across crates**, by path or by `#[macro_use]`,
  and `$crate` in such a macro is the crate that wrote it.
- **A crate with a build script, or that is a procedural macro, is refused by
  name.** The macros are the last step of the present plan.
- **Cargo is the judge of the resolving**, as rustc is of the rest: the suite
  compares the crates and features chosen with what `cargo metadata` says.

## Consequences

- Lisp gets crates: `(rust.miniz-oxide.deflate:compress-to-vec data 6)`.
- The tests that a crate keeps in `tests/` can be run as they are. fend-core
  has 1,134 of its 1,178 there, run until now from a rearranged copy.
- Unwelcome: a dependency is compiled each time a program is run. An
  executable has it in it. Keeping compiled crates between runs is a decision
  of its own, for when it is seen to matter.
- Unwelcome: every crate is read as Rust 2021, but for `$x:pat`, which is read
  as the crate's edition has it. 43 of 577 manifests are of 2015.
- Unwelcome: without cargo, crates have to be put in `vendor/` by hand.

## Alternatives weighed

- **A dependency as a module of the program.** It is how the four were tried,
  and the least to build. But `crate::` and `$crate` have to be told apart all
  the same, each program would compile its own copy, and Lisp would see
  `RUST-USER.MINIZ-OXIDE`, a different one for each program.
- **Asking `cargo metadata`** for the crates and the features. Exact, and no
  TOML to read. But a compiler of Rust would then need Rust installed.
- **Fetching from crates.io.** It needs TLS, checksums and archives in Lisp,
  or `curl` and `tar`, and it runs what a stranger wrote with less thought
  than `cargo fetch` does. It can be added without changing the rest.
- **Leaving a build script out** and going on. Many only ask which rustc this
  is. But others write source, and a crate would then fail far from the cause.
