# The compiler guide

clrust as a Rust compiler and nothing more. If you have Rust source and want
to run it, test it or make an executable of it, this page is all you need:
nothing here asks you to read or write Lisp.

- [Running a program](#running-a-program)
- [When a program is refused](#when-a-program-is-refused)
- [When a program panics](#when-a-program-panics)
- [Integer overflow, and `--release`](#integer-overflow-and---release)
- [Tests](#tests)
- [Executables](#executables)
- [A program in several files](#a-program-in-several-files)
- [Trying a line](#trying-a-line)
- [Seeing what was made](#seeing-what-was-made)
- [What differs from rustc and cargo](#what-differs-from-rustc-and-cargo)
- [What Rust it takes](#what-rust-it-takes)

## Running a program

```sh
bin/clrust FILE.rs [ARGS...]        # compile FILE.rs and run its main
bin/clrust run FILE.rs [ARGS...]    # the same
```

There is no separate build step, and nothing is left on disk. The file is
compiled to machine code in memory, which takes a fraction of a second for a
program of a few hundred lines, and its `main` is called.

What comes after the file's name is the program's. A command that is given
a word or an option which it has no use for says so, and how it is called,
and its status is 1 (from `clrust test` 101, which is what Rust's own test
runner leaves with when it is given an option that it does not know):

```
$ bin/clrust build examples/hold.rs hold
error: build: `hold` is a word too many: it takes one file
usage: clrust build FILE.rs [-o OUT] [--compress]
$ bin/clrust expand examples/hold.rs --compress
error: `--compress` is for `clrust build` alone
usage: clrust build FILE.rs [-o OUT] [--compress]
```

`bin/clrust --frobnicate` and `bin/clrust frobnicate`, where there is no
such option and no such command, print everything that there is, and the
status is 2.

`examples/hold.rs` is a small program with everything this page needs: an
enum, a method, arguments, a panic and two tests.

```rust
use std::env;

#[derive(Debug)]
enum Lot {
    Grain { sacks: u32 },
    Timber { lengths: u32, feet: u32 },
    Ballast,
}

impl Lot {
    fn tons(&self) -> u32 {
        match self {
            Lot::Grain { sacks } => sacks / 16,
            Lot::Timber { lengths, feet } => lengths * feet / 45,
            Lot::Ballast => 12,
        }
    }
}

fn laden(hold: &[Lot]) -> u32 {
    hold.iter().map(Lot::tons).sum()
}

fn main() {
    let hold = [Lot::Grain { sacks: 400 }, Lot::Timber { lengths: 60, feet: 18 }, Lot::Ballast];
    let limit: u32 = match env::args().nth(1) {
        Some(word) => word.parse().expect("the limit is a number of tons"),
        None => 100,
    };
    let tons = laden(&hold);
    println!("{tons} tons aboard, of {limit} allowed");
    if tons > limit {
        panic!("overladen by {} tons", tons - limit);
    }
}
```

```
$ bin/clrust examples/hold.rs
61 tons aboard, of 100 allowed
```

What follows the file's name belongs to the program. `std::env::args()`
yields the file's name and then those, as it yields the executable's name
under rustc:

```
$ bin/clrust examples/hold.rs 70
61 tons aboard, of 70 allowed
```

Standard input, standard output and standard error are the program's own,
so it can stand in a pipe. Its exit status is what Rust's would be:

| Status | When |
| --- | --- |
| 0 | `main` returned |
| 1 | the program was refused, or its file is not there, or a command was given what it does not take, or `main` returned an `Err`, which is printed as `Error: ...` |
| 101 | the program panicked, or a test failed |
| 134 | the program called `std::process::abort()`, [ran out of stack](#how-deep-a-program-can-go), or panicked a second time while a panic was on its way out |
| what it asked for | `std::process::exit(n)`, or [an `ExitCode`](reference/processes.md) that `main` returned |
| 2 | clrust did not know the command, or the option that stood in its place |

A file that is not there is turned down in rustc's words, whichever command
was to read it:

```
$ bin/clrust nosuch.rs
error: couldn't find file `nosuch.rs`
```

Where a command is looked for, a word is a file's name if there is a file
of that name, or if it can be nothing else: it ends in `.rs`, or has a `/`
in it. Any other word that is no command is an unknown one, and clrust
prints how it is used.

## When a program is refused

clrust checks a program before any of it runs: its types, what is moved and
what is borrowed, what is mutable, which names can be seen from where, and
what a thread may be given. A program with a mistake is not run at all.

```rust
fn main() {
    let mut casks = vec![4, 9, 2];
    let fullest = casks.iter().max();
    casks.push(7);
    println!("{:?} of {}", fullest, casks.len());
}
```

```
$ bin/clrust spill.rs
error[E0502]: cannot borrow `casks` as mutable because it is also borrowed as immutable
  --> spill.rs:4:5
   |
 4 |     casks.push(7);
   |     ^ mutable borrow occurs here
   |
 3 |     let fullest = casks.iter().max();
   |                   - immutable borrow occurs here
   |
 5 |     println!("{:?} of {}", fullest, casks.len());
   |                            - immutable borrow later used here
```

That is rustc's error, down to the three places it points at. clrust's tests
hold it to rustc's number, line, column and first line for over three
thousand mistakes of these kinds:

| What is wrong | For example |
| --- | --- |
| a value is used after it was moved | E0382, E0505, E0507 |
| something is changed, moved or dropped while it is lent | E0499, E0502, E0506, E0597, E0515 |
| a closure or a thread is given what it may not have | E0373, E0277 |
| a type has not the trait that is asked of it, or the method, or the operator | E0277, E0599, E0369 |
| a `match` leaves a case out | E0004, E0005 |
| a name cannot be found, or may not be seen from here | E0425, E0433, E0603 |
| the program cannot be read | `expected expression, found` and its kin |

A type that is simply another than the one wanted is refused as well, but
in clrust's own words, without rustc's number:

```
error: mismatched types: expected `u32`, found `&str`
```

[Known gaps](known-gaps.md#errors-and-messages) says which errors have
rustc's number and which have not.

Three things differ from rustc in what is refused, and each is written up:

- **The borrow checker refuses only what it is sure of.** A valid program is
  never turned away, and an intricate invalid one can slip through.
  [What is lent is left alone](reference/borrows.md) says what is checked
  and what is left out, and [a value that was moved is
  gone](reference/moves.md) does the same for moves.
- **One mistake to a function.** rustc often reads on and reports several.
  clrust says the first thing that is wrong with the types or the names of
  each function, and every wrong move and borrow.
- **A few things are taken that rustc refuses.**
  [Known gaps](known-gaps.md#the-language) lists them.

## When a program panics

```
$ bin/clrust examples/hold.rs 50
61 tons aboard, of 50 allowed
thread 'main' panicked:
overladen by 11 tons
$ echo $?
101
```

The message is rustc's, word for word, on standard error, and the status is
101. Two things that rustc prints are not there: the `file:line:col` of the
panic, and the number after the thread's name. There is no backtrace to ask
for with `RUST_BACKTRACE`. To see where a panic came from, run the program
at [the `rust>` prompt](repl.md) instead: there a panic stops in the
debugger with the stack still standing.

A program can ask the same of its own functions. One that is
`#[track_caller]` is told where it was called from, and
`std::panic::Location::caller()` says so:

```rust
use std::panic::Location;

#[track_caller]
fn weigh(crates: u32) -> u32 {
    let place = Location::caller();
    println!("asked at line {}, column {}", place.line(), place.column());
    crates * 40
}

fn main() {
    let all = weigh(2) + weigh(3);
    println!("{all}");
}
```

```
asked at line 11, column 15
asked at line 11, column 26
200
```

A second panic, while the first is on its way out, ends the program as it
ends rustc's. With a `Flare` whose `drop` panics:

```
$ bin/clrust twice.rs
thread 'main' panicked:
aground
thread 'main' panicked:
the flare went out
thread 'main' panicked:
panic in a destructor during cleanup
thread caused non-unwinding panic. aborting.
$ echo $?
134
```

Those are rustc's lines, without the backtrace that it prints between them.
And should clrust itself go wrong while it compiles, it says `error:
internal compiler error`, names the function that it was compiling, and the
status is 101, as rustc's is.

## How deep a program can go

```rust
fn fathom(depth: u64) -> u64 {
    if depth == 0 { 0 } else { 1 + fathom(depth - 1) }
}

fn main() {
    println!("sounding");
    println!("{}", fathom(100_000_000));
}
```

```
$ bin/clrust deep.rs
sounding
INFO: Control stack guard page unprotected
Control stack guard page temporarily disabled: proceed with caution

thread 'main' has overflowed its stack
fatal runtime error: stack overflow, aborting
$ echo $?
134
```

The main thread has 8 MB of stack, and each thread that the program starts
has 2 MB: what rustc gives them. A program that runs out says what rustc's
says, after two lines that are SBCL's, and its status is 134, which is what
a shell shows for rustc's: that one is stopped by a signal, and this one
exits. An executable that `clrust build` made does the same. At the `rust>`
prompt the line is given up, and the session goes on.

How deep that is depends on what is called, as it does under rustc, and it
is not the same depth. `fathom` goes past 250,000 calls here, where what
rustc builds without `-O` stops short of that; a derived `==` over a chain
of boxes goes past 200,000 links here, and gives out before 80,000 there.
Built with `-O`, rustc's program does either a million deep.

`thread::Builder::stack_size` and the variable `RUST_MIN_STACK` are taken
and ignored. The sizes are those of `bin/clrust` and of the executables that
it builds: clrust that is loaded into a Lisp of your own has the stacks
which that Lisp was started with. And the heap has room for 8 GB, for
everything that the program and the compiler have between them: addresses that
are set aside, and memory only as it is used. An element of a `Vec` is a word
of 8 bytes, whatever it is, so that a `Vec<u8>` takes eight times what it
takes under rustc.

## Integer overflow, and `--release`

Integer arithmetic is checked, as in a debug build of Rust:

```rust
fn main() {
    let casks: Vec<u8> = vec![200, 100];
    let total = casks[0] + casks[1];
    println!("{total}");
}
```

```
$ bin/clrust wrap.rs
thread 'main' panicked:
attempt to add with overflow
$ bin/clrust --release wrap.rs
44
```

`--release` makes overflow wrap, as `rustc -O` does. A shift by more bits
than the type has goes round with it: a `u32` shifted by 33 is shifted by 1.
The methods that overflow as the operators do, `pow`, `abs`, `sum` and
`product`, wrap with them. What panics in either build of Rust panics in
either here: dividing by zero, and `i32::MIN / -1`.
To run a file that way, `--release` goes before the file's name, since what
comes after is the program's.
It is not an optimization level: the checks are cheap, and the code is
[about as fast](performance.md) either way.

## Tests

```
$ bin/clrust test examples/hold.rs

running 2 tests
test tests::an_empty_hold_carries_nothing ... ok
test tests::ballast_alone_is_twelve_tons ... ok

test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

`clrust test FILE.rs` compiles the file with its `#[test]` functions and
its `#[cfg(test)]` modules, runs the tests, and reports as `cargo test`
does, to the letter. Its status is 101 if a test failed.

```sh
bin/clrust test FILE.rs ballast            # the tests with "ballast" in their names
bin/clrust test FILE.rs tests::an_empty_hold_carries_nothing --exact
bin/clrust test FILE.rs --ignored          # only those marked #[ignore]
bin/clrust test FILE.rs --include-ignored  # those as well
```

`#[should_panic]`, with or without `expected = "..."`, and `#[ignore]` do
what they do in Rust, and a test may return a `Result`. Tests run one after
another, where Rust starts a thread for each, so `--test-threads` is taken
and ignored. There are no benchmarks and no tests in doc comments.
[A test is a function](reference/tests.md) has the rest.

## Executables

```
$ bin/clrust build examples/hold.rs -o build/hold
clrust: writing /path/to/clrust/build/hold
$ build/hold 70
61 tons aboard, of 70 allowed
```

```sh
bin/clrust build FILE.rs                  # the output is named after the file, here
bin/clrust build FILE.rs -o OUT
bin/clrust build --release FILE.rs -o OUT   # integer overflow wraps
bin/clrust build --compress FILE.rs -o OUT  # 13 MB, where it is 47 without
```

An executable needs nothing else on the machine it runs on: no SBCL, no
clrust. That is because it is a whole Lisp with the program in it, which is
why it is 47 MB however small the program. It starts in about 13 ms, or
about 40 ms compressed, and making one takes a quarter of a second.

clrust itself is not in it, nor what it knew of the program. A program that
asks for that as it runs, which only one that
[calls Lisp](lisp-interop.md#calling-lisp-from-rust) can, keeps it: `build` says
so, and the executable is 76 MB.

Since it contains SBCL, SBCL's `COPYING` applies to it and should go with
it: see [the licence](../README.md#licence).

## A program in several files

`mod name;` reads `name.rs` or `name/mod.rs` beside the file that says it,
as rustc does. [A module is a package](reference/modules.md) has what is
supported of paths, `pub` and `use`.

## A package of cargo's

A directory with a `Cargo.toml` is given as a file is:

```
$ bin/clrust run harbour
bowline: true
bowline: false
Knot { keeps: 80 } 800
```

`clrust test DIR` runs what `cargo test` would, and `--features` turns
features on. The crates that the package needs are looked for beside it, in
`vendor/`, and where cargo keeps what `cargo fetch` got: clrust fetches
nothing itself. They are compiled once, and
[kept](reference/crates.md#what-is-kept-between-runs) for the next time. A
[build script](reference/crates.md#build-scripts) is compiled and run, and a
crate that is partly C is refused.
[Crates](reference/crates.md) has the example, and the rest. A
[procedural macro](reference/procedural-macros.md) of a crate is compiled and
run while the program is compiled, as rustc does it, with all that you may do.

## Trying a line

```
$ bin/clrust eval '(1..=10).filter(|n| n % 3 == 0).sum::<u32>()'
18 : u32
```

`clrust eval` takes statements or an expression and prints the value with
its type. For more than a line, [the `rust>` prompt](repl.md) keeps what
you define from one line to the next.

## Seeing what was made

`clrust expand FILE.rs` prints the Lisp that a file compiles to, without
running it. This is `Lot::tons` from above:

```lisp
(declaim (ftype (function (lot) (unsigned-byte 32)) lot.tons))
(defun lot.tons (self)
  "fn Lot::tons(&self) -> u32"
  (declare (type lot self))
  (cond
   ((typep self 'lot-grain)
    (let ((sacks (lot-grain-sacks self)))
      (declare (type (unsigned-byte 32) sacks))
      (u32/ sacks 16)))
   ((typep self 'lot-timber)
    (let ((lengths (lot-timber-lengths self)) (feet (lot-timber-feet self)))
      (declare (type (unsigned-byte 32) lengths feet))
      (u32/ (u32* lengths feet) 45)))
   (t 12)))
```

You do not have to read it. But it is the whole of what clrust does: the
`match` became a `cond`, each number is declared to be the `u32` that Rust
said it was, and SBCL compiles that to machine code.

## What differs from rustc and cargo

- **Many crates cannot be used.** Those of a package are found and compiled,
  [as cargo would have them](reference/crates.md), but not one that is partly
  C, nor one that uses what clrust has not got. [Three crates](conformance.md#crates) that need no other are among
  what clrust is measured against.
- **The standard library is a subset.** The common methods of the common
  types are there. One that is missing is a compile error that names it:
  nothing is quietly different. [Known gaps](known-gaps.md#the-standard-library)
  lists what there is.
- **No tokio.** [`async`](reference/async.md) is there, and runs on any executor
  that is written in Rust and std alone. tokio is not, nor is what needs it.
- **A [raw pointer](reference/pointers.md) is a place and not an address**, and
  code that uses one to be quick is slower for it.
- **What something generic moves is checked when it is used**, for each set
  of types it is used with. What it asks of its type parameters is checked
  where it is written, against its bounds, as rustc checks it:
  [generics](reference/generics.md#the-body-is-checked-where-it-is-written).
- **The borrow checker refuses only what it is sure of**, as said above.
- **It is slower, and its executables are large.** About as fast as rustc
  without `-O`, about five times slower than with it, and 47 MB for
  `hello world`. [How fast it is](performance.md) has the numbers.
- **Compiling is quick**, since nothing is linked or written to disk.
  `examples/demo.rs`, 173 lines, is compiled and run in a twentieth of a
  second, and a program of 1,800 lines in a quarter of one.
- **One edition.** clrust reads Rust as the 2021 edition has it, and there
  is nothing to choose. It takes the 2024 edition's
  [`if let` with more conditions](reference/patterns.md#conditions-with-a-let-among-them)
  all the same. In a macro, `$p:pat` cannot be followed by `|`, which the
  2018 edition allows.
- **A panic says less**: its message, without the place.
- **Checked on two systems.** Everything here was built and tested with SBCL
  2.6.11 and rustc 1.100.1 on macOS/ARM64. The test suite passes on
  Linux/ARM64 as well (Debian 13). On x86-64 it was only run
  [under emulation](known-gaps.md#on-linux-and-with-an-older-sbcl), and never on
  such a machine.

[Known gaps](known-gaps.md) is the long list. What you get in return is
[what clrust adds to Rust](beyond-rust.md).

## What Rust it takes

Each of these has a page that says what is supported and what is not:

| | |
| --- | --- |
| traits, `impl`, `dyn`, operators | [Traits are generic functions](reference/traits.md) |
| type parameters, bounds, `where` | [Generics are a function for each set of types](reference/generics.md) |
| `mod`, `pub`, `use`, files | [A module is a package](reference/modules.md) |
| `match`, `if let`, patterns | [A `match` is a `cond`](reference/patterns.md) |
| `macro_rules!` | [A macro writes Rust as the program is read](reference/macros.md) |
| `#[test]`, `#[should_panic]`, `#[ignore]` | [A test is a function](reference/tests.md) |
| `#[cfg]`, `cfg!` | [`#[cfg]` is answered by Lisp](reference/cfg.md) |
| moves and `Copy` | [A value that was moved is gone](reference/moves.md) |
| references and lifetimes | [What is lent is left alone](reference/borrows.md) |
| `Drop`, `Rc`, `Weak` | [A value is dropped when its owner is done with it](reference/drop.md) |
| `RefCell`, `Cell` | [A RefCell counts its borrows](reference/refcell.md) |
| `HashMap`, `HashSet` | [A `HashMap` is a Lisp hash table](reference/hashmap.md) |
| `std::fs`, `std::io`, `std::path` | [Files and streams are Lisp streams](reference/files-and-streams.md) |
| `std::net` | [A TCP stream is an SBCL socket](reference/network.md) |
| `std::thread`, `std::sync` | [A thread is a Lisp thread](reference/threads.md) |
| `std::process` | [A `Command` is started by `run-program`](reference/processes.md) |

The pages are named for what each thing becomes, because that is what
explains how it behaves. None of them needs any Lisp to read for what it
says of Rust.

Three things are too small for a page of their own.

### Statics that lead to each other

A `static` may point at itself, or at one that points back, if it is a struct,
an array or a tuple. Each of them is there before any is filled.

```rust
struct Light {
    name: &'static str,
    next: &'static Light,
}

static SKERRY: Light = Light {
    name: "Skerry",
    next: &MOLE,
};
static MOLE: Light = Light {
    name: "Mole",
    next: &SKERRY,
};

fn main() {
    println!(
        "{} {}",
        SKERRY.next.name,
        std::ptr::eq(MOLE.next.next, &MOLE)
    );
}
```

```
Mole true
```

### Numbers that are not zero

`NonZero<u32>` and its other name, `NonZeroU32`, are a number that is known
not to be 0. Here one is that number and nothing more, so to Lisp it is an
integer.

```rust
use std::num::{NonZero, NonZeroU32};

fn share(cargo: u32, holds: NonZeroU32) -> u32 {
    cargo / holds
}

fn main() {
    let holds = NonZero::new(4u32);
    println!("{:?} {:?}", holds, holds.map(|n| share(100, n)));
    println!("{:?} {:?}", NonZeroU32::new(0), "0".parse::<NonZeroU32>());
}
```

```
Some(4) Some(25)
None Err(ParseIntError { kind: Zero })
```

### An array that is a part of a row

An array behind a reference, `&[u8; 4]` or `&mut [u8; 4]`, can be a part of a longer
row. It is what `try_into` makes of a slice, and what `first_chunk`, `last_chunk` and
their `_mut` forms give; and what `rest @ ..` names in the pattern of an array that is
lent is an array too. None of these is a copy, so what is written through one is
written in the row:

```rust
fn seal(frame: &mut [u8]) -> Option<()> {
    let (length, body) = frame.split_first_chunk_mut::<2>()?;
    *length = (body.len() as u16).to_be_bytes();
    let [sum, rest @ ..] = body.first_chunk_mut::<4>()?;
    *sum = rest.iter().sum();
    Some(())
}

fn main() {
    let mut frame = vec![0, 0, 0, 10, 20, 30, 40];
    println!("{:?}", seal(&mut frame));
    println!("{frame:?}");

    let length: &[u8; 2] = frame[..2].try_into().unwrap();
    println!("{}", u16::from_be_bytes(*length));
}
```

```
Some(())
[0, 5, 60, 10, 20, 30, 40]
5
```

`*length` is a copy, and a row of its own. [Decision
0045](adr/0045-an-array-behind-a-reference-may-be-a-part-of-a-row.md) has how it is done.

### C strings

`CString`, `CStr` and the literal `c"Wick"` are text for C: bytes, with a 0 to
end them. They are made, compared, shown and made into other text as in Rust.
There is no C here to be handed one, so they have no address.

```rust
use std::ffi::{CStr, CString};

fn main() -> Result<(), std::ffi::NulError> {
    let name = CString::new("Wick")?;
    println!(
        "{name:?} {:?} {}",
        name.as_bytes_with_nul(),
        name.to_str() == Ok("Wick")
    );
    println!("{:?}", CStr::from_bytes_until_nul(b"Leith\0Hull\0"));
    println!("{}", CString::new("a\0b").unwrap_err());
    Ok(())
}
```

```
"Wick" [87, 105, 99, 107, 0] true
Ok("Leith")
nul byte found in provided data at position: 1
```

---

[All the documentation](README.md)
