# A crate is compiled once, into a package of its own

A package of cargo's is named by its directory, the one with its
`Cargo.toml`, wherever a file of Rust is: `clrust run DIR`, and `test`,
`build`, `expand` and `repl` as well. Each crate that it needs is compiled
once, before what needs it, and is a Lisp package of its own
([0029](../adr/0029-a-crate-is-compiled-once-into-a-package-of-its-own.md)).

Say that `knots` is a library:

```toml
[package]
name = "knots"
version = "0.2.0"
edition = "2021"

[features]
default = ["names"]
names = []
```

```rust
//! How strong a rope is with a knot in it.

/// What a knot leaves of the rope's strength, in hundredths.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Knot {
    pub keeps: u32,
}

pub const BOWLINE: Knot = Knot { keeps: 65 };

impl Knot {
    pub fn holds(self, rope: u32) -> u32 {
        rope * self.keeps / 100
    }

    #[cfg(feature = "names")]
    pub fn name(self) -> &'static str {
        if self == BOWLINE {
            "bowline"
        } else {
            "knot"
        }
    }
}

/// The knot that is tied, whatever it is given.
#[macro_export]
macro_rules! tied {
    ($keeps:expr) => {
        $crate::Knot { keeps: $keeps }
    };
}
```

And `harbour`, in the directory beside it, a library and a program that use
it:

```toml
[package]
name = "harbour"
version = "0.1.0"
edition = "2021"

[dependencies]
knots = { path = "../knots" }
```

```rust
// src/lib.rs
use knots::Knot;

/// Can a rope of this strength moor a boat, tied so?
pub fn moors(rope: u32, knot: Knot, boat: u32) -> bool {
    knot.holds(rope) >= boat
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_rope_is_weaker_with_a_knot_in_it() {
        assert!(!super::moors(1000, knots::BOWLINE, 1000));
    }
}
```

```rust
// src/main.rs
use knots::{tied, BOWLINE};

fn main() {
    for boat in [600, 700] {
        let held = harbour::moors(1000, BOWLINE, boat);
        println!("{}: {held}", BOWLINE.name());
    }
    println!("{:?} {}", tied!(80), tied!(80).holds(1000));
}
```

```
$ bin/clrust run harbour
bowline: true
bowline: false
Knot { keeps: 80 } 800
```

A crate is called by the name that the manifest gives it, or by the one that
it is renamed to there, `rope = { package = "knots", .. }`, with a `_` for
each `-`. A path that begins with that name goes on in the crate's modules, and
what is not `pub` there is refused as it is between two modules. A macro that
is `#[macro_export]`ed is brought by a `use`, called by its path, or brought
with all the others by `#[macro_use] extern crate knots;`, and `$crate` in what
it writes is the crate that wrote it.

## Its tests

`clrust test DIR` does what `cargo test` does, but for what is in doc
comments: the tests in the library, those in each program, and then each
file of `tests/`, which is a crate that uses the library as any other does.

```
$ bin/clrust test harbour
     Running unittests src/lib.rs

running 1 test
test tests::a_rope_is_weaker_with_a_knot_in_it ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

     Running unittests src/main.rs

running 0 tests

test result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

     Running tests/mooring.rs

running 1 test
test a_boat_stays ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

`--lib` runs those of the library alone, and `--test mooring` those of that
one file. The run stops at the first of them that has a test which fails, as
cargo's does; `--no-fail-fast` goes on to the others.

## Where a crate is looked for

clrust fetches nothing. What a package depends on is looked for:

1. at its `path`, or at the one that a `[patch.crates-io]` gives for it;
2. in a `vendor/` directory of the package or of its workspace, as `cargo
   vendor` fills one; what is in one is not looked for anywhere else;
3. where cargo keeps what it has fetched, under `~/.cargo/registry` or
   `$CARGO_HOME`.

`Cargo.lock` says which version. Without one it is the newest that is there
and that fits what is asked for. A crate that is not there is named, with
what to do about it:

```
$ bin/clrust run wants
error: `tarred` "1.2" is not here: `cargo fetch` in `/home/ada/wants` gets it
```

## Features

`--features A,B`, `--no-default-features` and `--all-features` turn the
package's own features on and off, and go before the directory: what is
written after it is for the program. What each crate is given is worked out
by cargo's rules, those of its resolver 2: a crate that two others need has
the features that either asks for, and what only the tests need turns on
nothing in a program. `#[cfg(feature = "..")]` and `cfg!` [answer by
that](cfg.md), and a dependency that is for another system is not looked for.

```
$ bin/clrust run --features tall harbour
error: the package `harbour` does not have the feature `tall`
```

The suite asks cargo about each package that it has, and about the crates
and the features that are chosen the two have to agree.

## From Lisp

```lisp
(rust:load-crate "harbour/")                        ; => #<PACKAGE "RUST.HARBOUR">
(rust.harbour:moors 1000 rust.knots:+bowline+ 600)  ; => T
(rust.knots:knot.holds rust.knots:+bowline+ 1000)   ; => 650
```

`rust:load-crate` compiles the library of a package, and what it needs, and
returns its Lisp package. That one is `RUST.` and the crate's name; each
module is a package under it; and what is `pub` is exported. `:features`, a
list of names, and `:default-features nil` are what the options are at the
command line. Rust that is compiled into `RUST-USER` from then on, or into
what `:package` says, can name the crate: `harbour::moors(..)`. Two versions
of one crate can both be there, and the second to come has its version in
the name of its package.

[A Kafka client](../kafka.md) does this with a library of somebody else's, from
fetching it to a Lisp program that uses it.

## What is refused

- **A crate with a build script**, by name:

  ```
  $ bin/clrust run built
  error: `built` has a build script, which clrust does not run
  ```

  Most crates of [procedural macros](procedural-macros.md) come to need such a
  one, `serde` and its `#[derive(Serialize)]` among them. A macro crate that
  does not is compiled, and its macros are called.
- **A dependency from a git repository**: put it in a directory, and give its
  `path`.

A dependency is compiled each time that a program which needs it is run. An
executable that `clrust build DIR` makes has it in it.
[Known gaps](../known-gaps.md#crates) has the rest.
