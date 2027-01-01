# A module is a package

A `mod` becomes a Lisp package, and what is `pub` in the module is what the
package exports.

```rust
mod quarry {
    pub const SEAMS: u32 = 3;

    pub struct Block {
        pub tonnes: u32,
        flaws: u8,
    }

    impl Block {
        pub fn cut(tonnes: u32) -> Block {
            Block { tonnes, flaws: 0 }
        }
    }

    pub fn haul(blocks: &[Block]) -> u32 {
        blocks.iter().map(|b| b.tonnes).sum::<u32>() + tare()
    }

    fn tare() -> u32 {
        2
    }

    pub mod yard {
        pub fn stacked() -> usize {
            super::SEAMS as usize * 4
        }
    }
}

use quarry::{haul, Block};

fn main() {
    let blocks = [Block::cut(5), Block::cut(7)];
    println!("{} tonnes, {} stacked", haul(&blocks), quarry::yard::stacked());
}
```

A `mod` is a Lisp package, named after the crate's package and the module's
path: `RUST-USER.QUARRY`, and `RUST-USER.QUARRY.YARD` for the module inside
it. In the crate's own packages each is known by its path alone, a nickname
that is local to them. (SBCL has room for 511 of these in a package. Of a crate
with more modules, those with the shortest paths are known so.) So Lisp writes one colon where Rust writes two:

```lisp
(rust:load "quarry.rs")
(quarry:haul (vector (quarry:block.cut 5) (quarry:block.cut 7)))   ; => 14
(quarry.yard:stacked)                                              ; => 12
quarry:+seams+                                                     ; => 3
(quarry::tare)                                                     ; => 2
```

`pub` is `export`. The package of a module exports the symbols of what is
`pub` in the module and no others: here `HAUL`, `+SEAMS+`, `BLOCK`,
`BLOCK-P`, `BLOCK.CUT`, and `BLOCK-TONNES`, the accessor of the one field that
is `pub`. `tare` is private, and Lisp reaches it as it reaches any symbol that
a package keeps to itself, with two colons. `make-block` is not exported
either, since Rust code outside the module could not write the struct out:
one of its fields is private. `pub(crate)`, `pub(super)` and `pub(in path)`
are for the crate, which Lisp code in another package is not, and export
nothing. What a `pub use` names is exported again by the module that says
so: the same symbol, from one more package. The crate's own package is left
alone, whatever is `pub` at the top of the program: that package is whoever's
it is.

Generated code is printed as it would be read in the crate's package,
by `clrust expand quarry.rs` and by `:expand quarry::haul`:

```lisp
(defun quarry:haul (blocks)
  "fn quarry::haul(blocks: &[Block]) -> u32"
  (declare (type vector blocks))
  (u32+
   (iter-sum (iter-map (vec-iter blocks) (lambda (b) (quarry:block-tonnes b))) 0 32 nil)
   (quarry::tare)))
```

Rust code is held to what rustc holds it to. A path means what it means where
it is written: `self::`, `super::` and `crate::` are where they say, and a
name is what the module declares or what a `use` brought in, by name, `as`
another name or with a `*`, in the module or in a block. A name that may not
be used from there is refused in rustc's words:

```
error[E0603]: function `tare` is private
  --> 1:9
   |
 1 | quarry::tare() + 1
   |         ^
```

So are a private field (E0616, and E0451 where a struct is written out or
taken apart), a private method or associated constant (E0624), a `use` that
names nothing (E0432), and a path that leads nowhere (E0433,
E0425 and their kin).

What a trait holds is as public as the trait is, and so is what the `impl`
of one holds: and an `impl` is nobody's to name. A `pub` on any of those is
refused (E0449), and the rest is read.

`mod rigging;` is a module in a file of its own: `rigging.rs` or
`rigging/mod.rs`, beside the file that says so. The modules that one of those
declares, and the ones declared in a `mod rigging { ... }` that is written
out, are looked for in the directory `rigging/`, as rustc looks. They are
found for whatever is given a file: `clrust run`, `test`, `build` and
`expand`, `rust:load` and `rust:test`, `:load` at the prompt, and the keys of
an Emacs buffer that has a file. What is wrong in the file of a module is
reported under that file's name. A file that is not there is E0583, one
that is there twice E0761, and one that is not UTF-8 is said to be that, at
the `mod` that asks for it. After any of the three, what the program names
in that module is said not to be found, where rustc says no more of it.

A `#[path]` on the `mod` says which file it is, from where the file is that
says so, and the modules of that one are looked for beside it. And a file can
be taken in as it stands: `include!` reads Rust from it, items where an item
can be and an expression where one can, and `include_str!` and
`include_bytes!` are what it has in it. Each is found from the file that the
call is written in.

```rust
// the file that the module is in, where it is not rigging.rs
#[path = "parts/mast.rs"]
mod rigging;

// what a file has, as it stands: items here, and an expression below
include!("parts/sizes.rs");

const LICENCE: &str = include_str!("parts/licence.txt");

fn main() {
    let sails: [(&str, u32); 2] = include!("parts/sails.in");
    for (name, area) in sails {
        println!("{name}: {} sq ft", rigging::cut(area) + HEM);
    }
    println!("{} ({} bytes)", LICENCE.trim(), include_bytes!("parts/licence.txt").len());
}
```

With `parts/mast.rs`, `parts/sizes.rs`, `parts/licence.txt` and
`parts/sails.in` beside it, of which the last is `[("jib", 12), ("main",
30)]`:

```
jib: 112 sq ft
main: 274 sq ft
Free to all. (13 bytes)
```

A program that is a file is one crate, and the library's three are there with
it, `std`, `core` and `alloc`. Any other is there for a package that has a
`Cargo.toml`: [Crates](crates.md) is about those. The library's three have the
modules that they have in Rust, and each has what it has there:
`core::cmp::max` is `std::cmp::max` and `alloc::vec::Vec` is `std::vec::Vec`,
and there is no `core::vec`. A path may start at `std` or `core`, and at
`alloc` once `extern crate alloc;` has said that it is there; `alloc::format!`
is `format!`. `extern crate core as base;` gives the crate one more name, as a
`use` would, for its macros too, and `extern crate self as harbour;` is a name
for the program's own. `#![no_std]` is read and ignored. So a library that is
written to do without `std` is compiled as it stands:

```rust
#![no_std]
extern crate alloc;

use alloc::{format, string::String, vec::Vec};
use core::cmp::max;

/// The heaviest of the stones, and what to chalk on it.
pub fn heaviest(stones: &[u32]) -> String {
    let most = stones.iter().fold(0, |most, &stone| max(most, stone));
    format!("{most} lb")
}

pub fn stowed(stones: &[u32]) -> Vec<u32> {
    let mut low = alloc::vec::Vec::from(stones);
    low.sort_unstable_by(|a, b| b.cmp(a));
    low
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_heaviest_is_chalked() {
        assert_eq!(heaviest(&[56, 112, 28]), "112 lb");
    }

    #[test]
    fn the_heaviest_goes_lowest() {
        assert_eq!(stowed(&[56, 112, 28]), alloc::vec![112, 56, 28]);
    }
}
```

```
$ bin/clrust test ballast.rs

running 2 tests
test tests::the_heaviest_goes_lowest ... ok
test tests::the_heaviest_is_chalked ... ok

test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

A path into the library is held to what Rust's library has there. One that
leads to nothing is refused as rustc refuses it. And one that leads to
something which clrust has not got is refused where that is used, in clrust's
own words, since Rust has nothing against it:

```rust
use core::collections::HashMap;
use std::io::Readers;
use std::num::IntErrorKind;

fn main() {
    let why: IntErrorKind = IntErrorKind::Empty;
    println!("{why:?}");
}
```

```
error[E0432]: unresolved import `core::collections`
  --> crates.rs:1:11
   |
 1 | use core::collections::HashMap;
   |           ^

error[E0432]: unresolved import `std::io::Readers`
  --> crates.rs:2:5
   |
 2 | use std::io::Readers;
   |     ^

error: the standard library's `std::num::IntErrorKind` is not supported
  --> crates.rs:6:14
   |
 6 |     let why: IntErrorKind = IntErrorKind::Empty;
   |              ^

error: the standard library's `std::num::IntErrorKind` is not supported
  --> crates.rs:6:29
   |
 6 |     let why: IntErrorKind = IntErrorKind::Empty;
   |                             ^
```

A crate that is not there is said to be that, as rustc says it:

```
error[E0463]: can't find crate for `rigging`
  --> missing.rs:1:1
   |
 1 | extern crate rigging;
   | ^ can't find crate
```

A `mod` can be typed at the prompt, whose lines are written in the crate
itself. The commands that take a name take a path through modules, and look
past what is private: `:expand quarry::tare` shows a function that
`quarry::tare()`, typed as Rust, may not call. In Emacs, "the function around
the cursor" may be one in a module, and `C-c C-c` inside a `mod` compiles the
whole module.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
