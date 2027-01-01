# 0034. A procedural macro is compiled, and called by the compiler

- Status: accepted
- Date: 2026-12-31

## Context

`#[derive(Serialize)]` is refused: clrust knows the library's nine derives and
no other. Of 36 programs from crates.io, 23 use one that is not the library's,
and most of those are of `serde`, `clap` or `thiserror`.

To rustc such a derive is a function from tokens to tokens, in a crate of its
own that it compiles first and then calls. Of 415 crates in one developer's
cargo registry 33 are of that kind: 18 have derives, 17 attributes and 10
macros that are called by name. 26 of them stand on `syn`, a parser of Rust.

`syn`, `quote`, `proc-macro2`, `serde_derive` and `thiserror-impl` were put
through clrust to see what stops them. All five compile, once some thirty
things have been written around in a copy. Each of those is small, and is an
ordinary gap that a program of a few lines shows. The largest is that `syn`
keeps its place among the tokens by raw pointers. `clap_derive`, which wants
more of `syn`, was not tried.

## Decision

- **A procedural macro's crate is compiled as any crate is**
  ([0029](0029-a-crate-is-compiled-once-into-a-package-of-its-own.md)), and its
  macros are then Lisp functions, which the compiler calls where it meets
  `#[derive(Name)]`, `#[name(..)]` or `name!(..)`. No derive of anybody's is
  written into clrust.
- **`proc_macro` is a crate of the library's**, written in Rust and ours:
  `TokenStream`, `TokenTree`, `Group`, `Ident`, `Punct`, `Literal`, `Span`. What
  the macro is given is what the lexer read, and what it gives back is parsed
  as what a `macro_rules!` writes is. It is compiled when a macro crate first
  asks for it, which takes a tenth of a second: in the image it would be a part
  of every executable.
- **A `Span` is a place in the source.** A mistake in what a derive wrote is
  reported at the field or the derive that it came from, and so is the
  `compile_error!` by which such crates say what is wrong.
- **Names are kept apart as those of a `macro_rules!` are.** A variable with the
  span `Span::mixed_site()` is the macro's own, by the same mark that a token
  has which a `macro_rules!` wrote. `Span::def_site` is for a nightly compiler
  alone, and is not there.
- **A macro that panics is an error of the program**, in rustc's words, at the
  place where it was called.
- **It runs inside the compiler, with the rights of whoever compiles**, as it
  does under rustc. The documentation says so, `expand` included.
- **An impl inside `const _: () = { .. }` counts as one outside it.** Nearly
  every derive writes its impls there.

## Consequences

- Attributes and macros called by name come with the derives.
- Lisp sees a derived impl as it sees any other: `expand` prints it, and the
  functions in it can be called, traced and defined again.
- The suite tests it with macro crates of its own, written on `proc_macro`
  alone, and rustc is the judge as everywhere.
- Raw pointers have to come first, those into a slice at least. Without them
  `syn` compiles only with a file of it changed.
- With `syn`, `quote` and `proc-macro2` compiled by clrust, `thiserror-impl`
  2.0.21 and `serde_derive` 1.0.229 write impls with which a test program
  prints what it prints under cargo. The suite has neither: they are others'
  code.
- Unwelcome: `proc-macro2`, `quote`, `thiserror` and `serde` have a build
  script, and clrust runs none. The above was tried with copies that do without.
  So a published derive is mostly still out of reach, until that is decided.
- Unwelcome: compiling `serde_derive` and what it stands on takes most of ten
  seconds, each time that a program which uses it is run.
- Unwelcome: a crate that both a macro and the program need is compiled once,
  with the features that either asks for. cargo makes it twice.

## Alternatives weighed

- **The derives of `serde`, `clap` and `thiserror` written in Lisp.** They would
  be there sooner and take no time. But each is a special case that has to
  follow another project's private names from version to version, and the 30
  other macro crates would get nothing.
- **What rustc makes of the macro.** It would work now, for every macro. But
  clrust would need rustc to compile Rust.
- **Our own parser in place of `syn`.** It would be faster. But the crates that
  stand on `syn` use its several hundred types by name, and clrust would have to
  have them all.
