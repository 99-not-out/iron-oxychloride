# Lisp and Rust together

A Rust function that clrust compiled is a Lisp function, and a Rust value is
a Lisp value: an integer is an integer, a `String` is a string, a `Vec` is a
vector, a struct is a struct. So nothing stands between the two languages.
There is no foreign-function interface, no copying at the border, and no
stub to write. Lisp calls Rust as it calls anything else, and Rust calls
Lisp by declaring what it expects back.

This page is for someone who writes Lisp. It has how to compile Rust from
Lisp, how to call it, how each Rust thing looks from the Lisp side, how Rust
calls back, and what Rust can no longer promise once Lisp has a hand in it.

- [Compiling Rust from Lisp](#compiling-rust-from-lisp)
- [Calling Rust from Lisp](#calling-rust-from-lisp)
- [What is generic](#what-is-generic)
- [How Rust looks from Lisp](#how-rust-looks-from-lisp)
- [Calling Lisp from Rust](#calling-lisp-from-rust)
- [A panic is a condition](#a-panic-is-a-condition)
- [Macros written in Lisp](#macros-written-in-lisp)
- [What Rust cannot promise here](#what-rust-cannot-promise-here)
- [More, by subject](#more-by-subject)

## Compiling Rust from Lisp

clrust is an ASDF system with no dependencies. It needs SBCL and no other
Lisp will do, since the code it writes leans on SBCL's own machinery.

```lisp
(asdf:load-asd "/path/to/clrust/clrust.asd")
(asdf:load-system :clrust)
(in-package :rust-user)

(rust:rust "fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }")
(add 1 2)                          ; => 3
(rust:eval "add(1, 2) * 10")       ; => 30
(rust:load "examples/demo.rs")     ; rust:run also calls main
(rust:test "tests/unit/tides.rs")  ; compile it with its #[test] functions, and run those
(rust:expand "fn id(x: u8) -> u8 { x }")
(rust:macroexpand-1 "knots!(24, 3)")      ; the Rust that a macro_rules! macro writes
(rust:parse "fn id(x: u8) -> u8 { x }")   ; the syntax tree that Lisp's macros work on
(rust:repl)
(rust:build "examples/demo.rs" "demo")     ; in a fresh SBCL; this one carries on
```

`rust:rust` is a macro, so a Lisp file containing it can be compiled with
`compile-file` and its fasl loaded into a fresh image. The fasl carries the
functions and structs made for the types its generic code is used with, and
what the compiler has to know to make more: among that, the Lisp name of
each thing where the file was compiled, which is its name where the file is
loaded.

| | |
| --- | --- |
| `(rust:rust "source")` | a macro: compile the items in the string when the Lisp around it is compiled or loaded |
| `(rust:eval "source" &key package)` | compile and run statements or an expression: the value, and its Rust type as a string |
| `(rust:load file &key package)` | compile a `.rs` file: the names it defined |
| `(rust:run file &key package)` | the same, and call its `main` |
| `(rust:test file &key package filters exact ignored include-ignored stream)` | compile a file with its `#[test]` functions and run them; `rust:run-tests` runs those that are compiled already |
| `(rust:call "path" args...)`, `(rust:value form)`, `(rust:do-each (var form) ...)` | call what a path of Rust's names, have what is in an `Ok` or a `Some`, and go through what a Rust `for` would: see [what is generic](#what-is-generic) |
| `(rust:expand "source" &key package stream)` | print the Lisp that the source compiles to |
| `(rust:load-crate "DIR" &key features default-features package)` | compile the library of a package with a `Cargo.toml`, and [the crates that it needs](reference/crates.md#from-lisp): its Lisp package |
| `(rust:parse "source")` | the syntax tree, as the s-expressions that macros work on |
| `(rust:macroexpand-1 "call")`, `rust:macroexpand` | the Rust that a `macro_rules!` macro writes for a call |
| `(rust:repl)` | the `rust>` prompt, in this Lisp |
| `(rust:build file output &key release compress)` | a [standalone executable](compiler-guide.md#executables), made by a fresh SBCL |

The Rust lands in a package: `RUST-USER` unless `:package` says otherwise, or
`rust:*crate-package*` is bound to another. Two programs in two packages do
not see each other's names, and a `mod` of a program is a package of its
own, [named after the crate's](reference/modules.md). Three more variables
steer the compiler: `rust:*overflow-checks*` (true: integer overflow panics,
as in a debug build of Rust), `rust:*cfg*` ([what `#[cfg]` is
asked of](reference/cfg.md)) and `rust:*args*` (what `std::env::args()`
yields).

From Emacs none of this has to be typed: [the Emacs mode](emacs.md) compiles
the function around the cursor into the Lisp that SLIME is connected to.

## Calling Rust from Lisp

```lisp
(rust:rust "
fn fathoms(feet: u32) -> u32 { feet / 6 }

#[derive(Debug, Clone, PartialEq)]
struct Buoy { name: String, depth: u32 }

impl Buoy {
    fn new(name: &str, depth: u32) -> Buoy { Buoy { name: name.to_string(), depth } }
    fn deeper_than(&self, other: &Buoy) -> bool { self.depth > other.depth }
}

enum Signal { Flag(String), Lamp { flashes: u8 }, Silence }

fn read_signal(signal: &Signal) -> String {
    match signal {
        Signal::Flag(name) => format!(\"flag {name}\"),
        Signal::Lamp { flashes } => format!(\"{flashes} flashes\"),
        Signal::Silence => String::from(\"nothing\"),
    }
}

fn shallowest(soundings: &[u32]) -> Option<u32> { soundings.iter().copied().min() }

fn sound(text: &str) -> Result<u32, String> {
    text.trim().parse::<u32>().map_err(|e| format!(\"{text:?}: {e}\"))
}

fn each_fathom(soundings: &[u32], tell: impl Fn(u32)) {
    for feet in soundings { tell(fathoms(*feet)); }
}

fn raise(depth: &mut u32, by: u32) { *depth += by; }
")
```

A function is called by its name, with `_` turned into `-`. Its signature is
its documentation:

```lisp
(fathoms 40)                          ; => 6
(documentation 'fathoms 'function)    ; => "fn fathoms(feet: u32) -> u32"
```

A struct is a `defstruct`, and a method is a function named after its type:

```lisp
(buoy.new "north" 42)                 ; => #<Buoy { name: "north", depth: 42 }>
(make-buoy :name "south" :depth 9)    ; => #<Buoy { name: "south", depth: 9 }>
(buoy-depth (make-buoy :name "south" :depth 9))                               ; => 9
(buoy.deeper-than (buoy.new "north" 42) (make-buoy :name "south" :depth 9))   ; => T
```

A variant of an enum that has fields is a struct, made by naming its fields
or, where they have no names, in their order. A variant with none is a
keyword:

```lisp
(read-signal (make-signal-lamp :flashes 3))        ; => "3 flashes"
(read-signal (make-signal-flag "blue peter"))      ; => "flag blue peter"
(read-signal :silence)                             ; => "nothing"
```

An `Option` is `:none` or a `rust:some`, and a `Result` is a `rust:ok` or a
`rust:err`:

```lisp
(shallowest #(18 42 30))                    ; => #S(RUST:SOME :VALUE 18)
(rust:some-value (shallowest #(18 42 30)))  ; => 18
(shallowest #())                            ; => :NONE
(sound " 42 ")                              ; => #S(RUST:OK :VALUE 42)
(rust:err-value (sound "deep"))             ; => "\"deep\": invalid digit found in string"
```

A closure is a function, so any Lisp function will do where Rust takes an
`impl Fn`. A `&mut` to a variable of Lisp's is a locative, which Rust reads
and writes through:

```lisp
(let ((seen '()))
  (each-fathom #(6 12 600) (lambda (f) (push f seen)))
  (nreverse seen))                                      ; => (1 2 100)

(let ((depth 10))
  (raise (rust:locative depth) 5)
  depth)                                                ; => 15
```

What Lisp hands over is checked against the types that the function
declares, by SBCL, at the call. A wrong value is an ordinary type error, and
the Lisp goes on:

```lisp
(fathoms "forty")
;; Value of "forty" in (FATHOMS "forty") is "forty", not a (UNSIGNED-BYTE 32).
(fathoms -1)
;; Value of -1 in (FATHOMS -1) is -1, not a (UNSIGNED-BYTE 32).
(shallowest '(18 42 30))
;; Value of '(18 42 30) in (SHALLOWEST '(18 42 30)) is (18 42 30), not a VECTOR.
```

That check goes as deep as the declared type and no deeper. A vector is a
vector: Lisp can pass `#("a" "b")` where Rust wants a `&[u32]`, and Rust
finds out when it uses an element.

## What is generic

Rust settles every type when it compiles: a generic function becomes one
function for each set of types that it is called with. Lisp settles a type when
it calls. So Lisp has one more function for each generic one, under its plain
name, that no Rust ever calls. It looks at what it is given, has the compiler
make the function for those types if there is none yet, and calls that.

```lisp
(rust:rust "
use std::fmt;

pub trait Tonnage {
    fn tons(&self) -> f64;
}

impl Tonnage for f64 {
    fn tons(&self) -> f64 { *self }
}

pub struct Lot<T> { pub mark: String, pub goods: T }

impl<T> Lot<T> {
    pub fn new(mark: &str, goods: T) -> Lot<T> { Lot { mark: mark.to_string(), goods } }
}

impl<T: Tonnage> Tonnage for Lot<T> {
    fn tons(&self) -> f64 { self.goods.tons() }
}

pub fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize {
    items.iter().filter(|item| *item == wanted).count()
}

pub fn reading<T: std::str::FromStr>(text: &str) -> Option<T> { text.trim().parse().ok() }

pub enum Refusal { Full, Overdue(u32) }

impl fmt::Display for Refusal {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Refusal::Full => write!(f, \"the hold is full\"),
            Refusal::Overdue(days) => write!(f, \"{days} days late\"),
        }
    }
}

#[derive(Default)]
pub struct Hold { loaded: Vec<f64> }

impl Hold {
    pub fn load<T: Tonnage>(&mut self, lot: &Lot<T>) -> Result<usize, Refusal> {
        if self.loaded.len() == 2 { return Err(Refusal::Full); }
        self.loaded.push(lot.tons());
        Ok(self.loaded.len())
    }
}

impl<'a> IntoIterator for &'a Hold {
    type Item = &'a f64;
    type IntoIter = std::slice::Iter<'a, f64>;
    fn into_iter(self) -> Self::IntoIter { self.loaded.iter() }
}

pub fn hold() -> Hold { Hold::default() }
")

(tally #("salt" "coal" "salt") "salt")       ; => 2
(tally #(7 40 7 7) 7)                        ; => 3
(lot.new "A1" 2.5d0)                         ; => #<Lot { mark: "A1", goods: 2.5 }>
(tonnage.tons (lot.new "A1" 2.5d0))          ; => 2.5d0
(documentation 'tally 'function)
;; => "fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize"
```

None of the Rust calls any of these. There is a `TALLY<&STR>` and a
`TALLY<I32>` now, as if it had.

**The types are read off the arguments**, and only where the signature leaves
them open:

| what is given | is taken for |
| --- | --- |
| a struct, or a variant with fields | its own type, parameters and all |
| a string | a `&str` |
| an integer | an `i32`, as Rust takes a number that nothing else settles |
| a double float, a single float, a character, `t` or `nil` | an `f64`, an `f32`, a `char`, a `bool` |
| a vector that Lisp made for elements of one type, `(unsigned-byte 8)` or `double-float` | elements of that type: `u8`, `f64` |
| any other vector | what its first element is taken for |
| a hash table or a `BTreeMap`, or a set | one of what its first entry is taken for |

What is surely of its type goes before what is only taken for something: with a
`Lot<i64>` and a 7 for one `T`, that is `i64`. Nothing else is looked at, so a
vector of a number and a string passes for numbers, and Rust finds out when it
uses an element.

**Rust still checks.** What the bounds do not allow is refused when the call is
made, with rustc's error, as a condition of the type `rust:rust-compile-error`.
`(tonnage.tons (lot.new "A2" "wool"))`:

```
error[E0277]: the trait bound `&str: Tonnage` is not satisfied
  --> 1:1
   |
 1 | Tonnage::tons
   | ^ the trait `Tonnage` is not implemented for `&str`
   = note: required for `Lot<&str>` to implement `Tonnage`
```

**What no argument says is said in Rust.** `(reading "12")` could be a number of
any kind, and is refused; `rust:call` takes a path, with the types in it:

```
error[E0282]: type annotations needed: no argument of `reading` says what `T` is
  --> 1:1
   |
 1 | reading(text)
   | ^
   = help: say the types in Rust, as in `(rust:call "reading::<..>" ..)`
```

```lisp
(rust:call "reading::<u8>" "12")                       ; => #S(RUST:SOME :VALUE 12)
(rust:call "reading::<f64>" "12")                      ; => #S(RUST:SOME :VALUE 12.0d0)
(rust:call "tally::<i64>" #(5000000000) 5000000000)    ; => 1
(rust:call "std::cmp::max" 3 9)                        ; => 9
```

That is also how a number is an `i64`, where the plain name says that
`5000000000 is no i32`. Any path of a function will do, one of the standard
library's too. It is looked up in the crate of `rust:*crate-package*`, as
`rust:eval` looks up everything.

### What is in a Result

`rust:value` is what is in an `Ok` or a `Some`. An `Err` is an error of Lisp's
instead, a `rust:returned-error`, which says what the `Display` of the error
says:

```lisp
(defvar *hold* (hold))
(hold.load *hold* (lot.new "A1" 2.5d0))                ; => #S(RUST:OK :VALUE 1)
(rust:value (hold.load *hold* (lot.new "A3" 4d0)))     ; => 2
(hold.load *hold* (lot.new "A4" 1d0))                  ; => #S(RUST:ERR :VALUE :FULL)
(rust:value (hold.load *hold* (lot.new "A4" 1d0)))     ; an error: the hold is full

(handler-case (rust:value (hold.load *hold* (lot.new "A4" 1d0)))
  (rust:returned-error (e) (rust:returned-error-value e)))    ; => :FULL
```

It is a macro that is given the call, and not a function that is given the
result. `:FULL` is a keyword, and does not know which enum it is a variant of;
the function that gave it does.

### What `for` goes through

`rust:do-each` goes through whatever a Rust `for` loop would: a vector, a map, an
iterator, or a struct that somebody wrote an `Iterator` or an `IntoIterator`
for. It is otherwise `dolist`:

```lisp
(let ((sum 0))
  (rust:do-each (tons *hold* sum)
    (incf sum tons)))                                  ; => 6.5d0
```

### What it costs

The first call for a set of types compiles, which takes a few milliseconds.
After that a call reads the types off its arguments and finds the function, a
fifth of a microsecond where the function itself takes half of that. Lisp that
calls in a tight loop can name the function that it means, `(tally<i32> ...)`.
An error in the types comes when the call is made and not before. Each set of
types is a function that stays in memory. What Rust says of borrowing is not
looked at, as in [any call from Lisp](#what-rust-cannot-promise-here).
[Decision 0040](adr/0040-lisp-calls-generic-rust-by-its-plain-name.md) has why
it is done like this.

## How Rust looks from Lisp

| Rust | Lisp |
| --- | --- |
| `fn my_func` | function `MY-FUNC` in the crate's package (`RUST-USER` by default) |
| `struct Point { x, y }` | `defstruct`: `(make-point :x 1 :y 2)`, `point-x`, `point-p` |
| `#[derive(Clone, Copy)] struct Point` | `copy-point` as well, which copies what is in it that Rust copies too |
| `#[repr(transparent)] struct Id(u32)` | the number: `(make-id 5)` is 5; see [below](#a-struct-that-is-a-number) |
| `impl Point { fn new }` | function `POINT.NEW` |
| `enum Shape { Circle { radius }, Empty }` | struct `SHAPE-CIRCLE` with `make-shape-circle`; the unit variant is the keyword `:EMPTY` |
| `const MAX`, `static COUNTER` | `+MAX+`, `*COUNTER*` |
| `mod quarry`, and `pub fn haul` in it | the package `RUST-USER.QUARRY`, which exports `HAUL`: `(quarry:haul ...)`; see [modules](reference/modules.md) |
| `#[test] fn holds_water` | function `HOLDS-WATER`, where tests are compiled, and one of what `(rust:run-tests)` runs; see [tests](reference/tests.md) |
| `fn tally<T>`, `struct Ring<T>` | one for each set of types in use: `TALLY<I32>`, `(make-ring<f64> ...)`; see [generics](reference/generics.md). And the function `TALLY`, [whatever the types](#what-is-generic) |
| `fn half` that `fn port` declares in its body | function `HALF#PORT`: what a block declares is named after what it is declared in. A `const LIMIT` in the method `boil` of `Kettle` is `+LIMIT#KETTLE.BOIL+` |
| integers, `bool`, `char`, `f64`, `f32` | integers, `t`/`nil`, characters, double floats, single floats |
| `String`, `&str` | strings |
| `Vec<T>`, tuples, arrays, slices | vectors: `(total #(1 2 3))`. What a function gives back as a slice, or as a reference to an array, may be a part of another vector: `aref` reads it, and `svref` does not |
| `Option<T>` | `:none` or `(rust:some v)` |
| `Result<T, E>` | `(rust:ok v)` or `(rust:err e)` |
| `HashMap<K, V>`, `HashSet<T>` | hash tables: `gethash`, `maphash`, `(rust:make-hash-map)`, `(rust:make-hash-set)`; see [hash tables](reference/hashmap.md) |
| `BTreeMap<K, V>`, `BTreeSet<T>` | a row kept in the order of its keys: `(rust:make-btree-map)`, `(rust:sorted-get key map)` and `setf` of it, `rust:sorted-remove`, `rust:sorted-count`, `(rust:do-sorted (key value map) ...)`. A set is one with no values: `(rust:make-btree-set)` |
| `VecDeque<T>`, `LinkedList<T>`, `BinaryHeap<T>` | vectors, as a `Vec` is: a queue from its front, a heap with the greatest first. A list or a vector that Lisp hands back for one is made into one |
| `Range<T>`, `RangeInclusive<T>`, `Reverse<T>` | structs of the library's, one for each `T` in use, as a generic struct of yours is, in the package of the module that has it, `RUST.STD.OPS` for `std::ops`: `(rust.std.ops:make-range<usize> :start 2 :end 9)`, `rust.std.ops:range<usize>-start`. A range prints as `#<2..9>` |
| `Cow<T>` | a struct that says whether what it holds is borrowed: `(clrust.runtime:cow-value name)` is that, and `(clrust.runtime:make-cow-owned "kelp")` makes one. A string that Lisp hands over is not taken for a `Cow<str>` |
| `Rc<T>` | a cell with the value and the count of its owners: `(rust:make-rc v)`, `rust:rc-value`, `rust:rc-strong-count`. Every clone is that same cell |
| `RefCell<T>`, `Cell<T>` | a box: `(rust:make-ref-cell v)`, `rust:ref-cell-value`. A `RefCell` also knows who has borrowed it; see [`RefCell`](reference/refcell.md) |
| `Ref<T>`, `RefMut<T>` | a guard: the borrow lasts until Rust drops it, or Lisp does with `(rust:drop-value guard)` |
| `LazyLock<T>`, `LazyCell<T>` | `(rust:lazy-value x)` is what it holds, which is made first if nothing has looked yet |
| `OnceLock<T>`, `OnceCell<T>` | a box, as a `RefCell` is: `rust:ref-cell-value` reads it and fills it, and is `clrust::%unset` while it is empty |
| what `thread_local!` declares | a key: `(rust:local-key-value *hails*)` is the calling thread's own |
| `impl Drop`, and the end of a scope | `(rust:drop-value x)`, when Lisp is done with what Rust gave it; see [drops](reference/drop.md) |
| closures, `impl Fn`, `Box<dyn Fn>` | functions; pass `#'1+` where Rust wants an `impl Fn(i32) -> i32` |
| `&mut i32`, and a `&mut` to anything else that is put another in the place of, and not changed where it is: an enum, an `Option`, an `Rc`, a `Box<dyn Trait>` | a locative: `(bump (rust:locative x))`. A `&mut Vec<u32>` or a `&mut` to a struct is the vector or the struct |
| `std::cmp::Ordering` | `:less`, `:equal`, `:greater` |
| `std::process::ExitCode` | the number |
| `Duration`, `Instant`, `SystemTime` | integers, counting nanoseconds: `(lingered 1500000000)`. A `SystemTime` counts them from `UNIX_EPOCH`, which is 0 |
| `File`, `io::stdout()`, `impl Read`, `&mut dyn Write` | Lisp streams; see [files and streams](reference/files-and-streams.md) |
| `TcpStream`, `TcpListener` | sockets of `sb-bsd-sockets`; see [the network](reference/network.md) |
| `&Path`, `PathBuf` | a path object, `#<Path "a/b.txt">`; a Lisp pathname or string is taken as one |
| `Command`, `Child`, `ChildStdin`, `ChildStdout` | a program to start, one that was started, and the ends of its pipes, which are Lisp streams; see [processes](reference/processes.md) |
| `#[cfg(unix)]`, `cfg!(...)` | asked of the list `rust:*cfg*` when the Rust is compiled; see [`#[cfg]`](reference/cfg.md) |
| `std::env::args()` | the strings in `rust:*args*`; while that is `nil`, the command line of the Lisp process |
| `std::env::var`, `set_var`, `remove_var` | the environment of the Lisp process, which `sb-ext:posix-getenv` reads too |

Rust functions declare their parameter types, so a Lisp caller that passes
the wrong thing gets SBCL's type error at the call.

### A struct that is a number

A struct of one number that is marked `#[repr(transparent)]` is that number when
the program runs. An integer, a float, a `bool`, a `char` and a `NonZero` are
numbers here, and a `PhantomData` beside one does not count:

```lisp
(rust:rust "
#[derive(Debug, Clone, Copy, PartialEq)] #[repr(transparent)]
struct Fathoms(u32);
#[derive(Debug, Clone, Copy, PartialEq)]
struct Sounding { at: (i32, i32), depth: Fathoms }

fn deeper(by: Fathoms) -> Fathoms { Fathoms(by.0 + 1) }
fn sink(s: &mut Sounding) { s.depth.0 += 10; }
fn told(depth: Fathoms) -> String { format!(\"{depth:?}\") }
")

(deeper (make-fathoms 4))          ; => 5
(told 4)                           ; => "Fathoms(4)"
(let* ((first (make-sounding :at #(1 2) :depth 4))
       (second (copy-sounding first)))
  (sink second)
  (list first second))
;; => (#<Sounding { at: (1, 2), depth: Fathoms(4) }>
;;     #<Sounding { at: (1, 2), depth: Fathoms(14) }>)
```

`make-fathoms` and `fathoms-0` are there and hand over what they are given, and
`(setf (fathoms-0 place) 6)` sets the place. There is no `fathoms-p` and no class: 5
may be a `Fathoms`, or a `u32`. Rust knows which, since it knows the types, and
Lisp has to. A `&mut Fathoms` is a locative, as a `&mut u32` is. One that has an
`impl Drop` is a struct after all, for a number cannot be dropped.
[Decision 0044](adr/0044-a-transparent-struct-of-a-number-is-that-number.md) has
why.

A Lisp symbol has one case, so two Rust names can come to one Lisp name:
`tide_table` and `tideTable` are both `TIDE-TABLE`, and so are a field and a
function, `Berth.x` and `fn berth_x`. They are two things to Rust, and they
stay two here. One has the name, the other has it with `~2` after it, and a
note says which:

```lisp
(rust:rust "
struct Berth { x: i32 }

fn berth_x(b: &Berth) -> i32 {
    b.x * 10
}
")
```

```
note: `berth_x` and `Berth.x` would both be BERTH-X in Lisp; `berth_x` is, and `Berth.x` is BERTH-X~2
  --> 2:1
```

```lisp
(berth-x (make-berth :x 4))        ; => 40
(berth-x~2 (make-berth :x 4))      ; => 4
```

What the program wrote has the plain name, and what was made for it moves
aside: a function comes before the accessor of a field, and a type before
the struct that is made for a variant of an enum. Of two that the program
wrote, two types or two constants or two functions, the first has it. Rust
is compiled to call each by the name that it has, so it makes no difference
to a program which that is.

A name that is given stays given for as long as the Lisp runs. At the
prompt, a function that comes later for the name of an accessor is the one
that moves aside, since what is compiled already calls the accessor by that
name. The constructor and the predicate are the exception. Nothing that is
compiled calls `make-berth` or `berth-p`, so a `fn make_berth` has the name
whenever it comes, and the constructor is `make-berth~2` from the next time
the struct is compiled.

Two fields of one struct that differ only by their case have an accessor
each in the same way, and a keyword each in the constructor: `:fathoms` and
`:fathoms~2`. A struct with type parameters has no accessors itself. Each
struct that is made from it has its own, `hatch<u8>-cover`, so a
`fn hatch_cover` beside a `struct Hatch<T>` is `hatch-cover` and nothing is
said.

These notes are for whoever calls from Lisp, and so is the warning that a
function took over a name of Common Lisp's. They are given at the prompt, in
Emacs, by `rust:rust`, `rust:eval` and `rust:load`, and by `clrust eval`.
`clrust run`, `clrust test` and `clrust build` say nothing, as rustc says
nothing, and neither do `rust:expand` and `clrust expand`, which show the
Lisp with the names as they are.
[Decision 0019](adr/0019-a-lisp-name-comes-from-one-table.md) has why.

The ordered collections are clrust's own, so they have functions of their
own. A `BTreeMap` that Lisp made is one that Rust can fill and read:

```lisp
(rust:rust "
use std::collections::BTreeMap;

fn stow(hold: &mut BTreeMap<String, u32>, cargo: &str, tons: u32) {
    *hold.entry(cargo.to_string()).or_insert(0) += tons;
}

fn manifest(hold: &BTreeMap<String, u32>) -> Vec<String> {
    hold.iter().map(|(cargo, tons)| format!(\"{cargo}: {tons}\")).collect()
}
")

(defvar *hold* (rust:make-btree-map))
(stow *hold* "salt" 7)
(stow *hold* "coal" 40)
(stow *hold* "coal" 15)
(setf (rust:sorted-get "tea" *hold*) 3)   ; Lisp puts one in as well
(manifest *hold*)                         ; => #("coal: 55" "salt: 7" "tea: 3")
(rust:sorted-get "coal" *hold*)           ; => 55, T
(rust:sorted-remove "salt" *hold*)
(let ((all '()))
  (rust:do-sorted (cargo tons *hold*) (push (cons cargo tons) all))
  (nreverse all))                         ; => (("coal" . 55) ("tea" . 3))
```

## Calling Lisp from Rust

```rust
extern "Lisp" {
    fn shout(s: &str) -> String;                 // (shout s), in the crate's package
    #[link_name = "cl:gcd"]
    fn gcd(a: u64, b: u64) -> u64;
}

fn main() {
    println!("{} {}", shout("hello"), gcd(12, 18));
    let n: u64 = lisp!("(* 6 7)");               // any Lisp form, inline
}
```

The declared types are checked when a value comes back from Lisp.

A name in an `extern "Lisp"` block is a Lisp function of that name in the
crate's package, with `_` turned into `-`. `#[link_name]` names any other,
with its package. `lisp!` takes a string, which is read as a Lisp form in
the crate's package when the Rust is compiled.

What Rust sends is whatever the Rust value is: see
[the table](#how-rust-looks-from-lisp). What comes back is checked against
the type that Rust was promised, and a wrong value is a panic that offers to
take another:

```lisp
(defun hail (ship) (length ship))        ; a number, where a String was promised

(rust:rust "
extern \"Lisp\" { fn hail(ship: &str) -> String; }

fn greet(ships: &[&str]) -> Vec<String> {
    ships.iter().map(|ship| hail(ship)).collect()
}
")

(greet #("Ariel"))
;; panics: Lisp returned 5, but Rust was promised `String`

(handler-bind ((rust:rust-panic
                 (lambda (p) (declare (ignore p)) (use-value "Ahoy, whoever you are!"))))
  (greet #("Ariel")))
;; => #("Ahoy, whoever you are!")
```

`hail` can be redefined at any time, as any Lisp function can: Rust calls
whatever the name means when the call is made. And Lisp's numbers do not
overflow, so a Rust function can hand a hard sum to Lisp and get a `String`
back: `examples/interop.rs` prints thirty factorial that way.

All of Lisp is in [an executable](compiler-guide.md#executables) as well, and
the compiler is not, unless the program names something of it:

```rust
extern "Lisp" {
    #[link_name = "rust:eval"]
    fn eval(source: &str) -> i64;
}

fn main() {
    for sum in std::env::args().skip(1) {
        println!("{sum} = {}", eval(&sum));
    }
}
```

```
$ bin/clrust build reckon.rs -o reckon
clrust: writing /path/to/reckon, with the compiler in it: the program names rust:eval
$ ./reckon "6 * 7" "(1..=20).product::<i64>()"
6 * 7 = 42
(1..=20).product::<i64>() = 2432902008176640000
```

Any name of the package `RUST` counts, in an `extern "Lisp"` or a `lisp!`. One
that is put together while the program runs is not seen, and is an undefined
function in the executable.

## A panic is a condition

A panic signals `rust:rust-panic` (read its text with `rust:panic-message`):

```lisp
(rust:rust "fn parse_port(s: &str) -> u16 { s.parse::<u16>().unwrap() }")

(handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c)) (use-value 80))))
  (+ 8000 (parse-port "http")))    ; => 8080
```

`rust:rust-panic` is an `error`, so `handler-case` and `ignore-errors` catch
it as they catch any other, and with no handler it lands in the debugger.
A handler that returns a value this way does not unwind anything: the Rust
that panicked carries on with the value it was given. What a panic offers
depends on what went wrong:

| Restart | Offered by | Does |
| --- | --- | --- |
| `use-value` | `unwrap` and `expect`, an index out of range, an overflow, a division by zero, a value from Lisp of the wrong type, `panic!` itself | the expression that panicked returns the value it is given |
| `rust:wrap` | integer overflow | the arithmetic wraps round, as a release build's would |
| `rust:use-index` | an index out of range | the same vector is indexed again, at the index it is given |
| `continue` | `panic!`, and a failed `assert!` | the panic is ignored and the function carries on |
| `abort` | the `rust>` prompt | back to the prompt |

```lisp
(rust:rust "
fn laden(tons: u8, more: u8) -> u8 { tons + more }
fn berth(quay: &[u32], at: usize) -> u32 { quay[at] }
")

(handler-bind ((rust:rust-panic (lambda (p) (declare (ignore p)) (invoke-restart 'rust:wrap))))
  (laden 200 100))                      ; => 44

(handler-bind ((rust:rust-panic (lambda (p) (declare (ignore p)) (invoke-restart 'rust:use-index 0))))
  (berth #(7 9 11) 5))                  ; => 7

(handler-case (berth #(7 9 11) 5)
  (rust:rust-panic (p) (rust:panic-message p)))
;; => "index out of bounds: the len is 3 but the index is 5"
```

A value that a restart is given has to be of the type that Rust expects
there. One that is not is a `type-error`, and no panic, so the handler that
answered the panic is not asked again:

```lisp
(handler-case
    (handler-bind ((rust:rust-panic (lambda (c) (declare (ignore c)) (use-value "eighty"))))
      (+ 8000 (parse-port "http")))
  (type-error (e) (list (type-error-datum e) (type-error-expected-type e))))
;; => ("eighty" (UNSIGNED-BYTE 16))
```

Where the value was for an `unwrap` or an `expect`, a division by zero, an
index or what Lisp returned, the type error offers `use-value` in its turn,
as Lisp's own `check-type` offers `store-value`: a handler of type errors,
or a person at the debugger, can give a better one.

A panic in a thread that Rust started ends that thread, as it does in Rust,
and is what `join` hands back. One that Lisp handles, in a thread of
Lisp's, poisons no lock: no Rust thread ended.
[What clrust adds to Rust](beyond-rust.md#a-panic-you-can-answer) has the
same from the debugger's side.

Rust can be compiled from any Lisp thread. One thread at a time compiles
into a crate's package, and another that asks meanwhile waits its turn.

## Macros written in Lisp

A macro that is written in Lisp receives its arguments as syntax trees and
returns one. (Rust's own, `macro_rules!`, are
[expanded as the program is read](reference/macros.md).)

```lisp
(rust:define-rust-macro square (x) `(:binary :mul ,x ,x))
(rust:eval "square!(7) + 1")       ; => 50
```

`rust:parse` shows the tree that such a macro is handed and has to return:

```lisp
(rust:parse "feet / 6")
;; => ((:BINARY :DIV (:PATH ("feet") NIL) (:LIT-INT 6 NIL)))
```

[The syntax tree](reference/syntax-tree.md) has every kind of node, with its
fields. What a macro returns is checked against it before it is used, and a
tree that does not fit is refused where the macro was called, with the node
that is wrong and how:

```lisp
(rust:define-rust-macro half (x) `(:binary :div ,x))
(rust:eval "half!(6)")
```

```
error: macro `half!` returned what is no syntax tree: (:BINARY :DIV (:LIT-INT 6 NIL)) has 2 fields, where a :BINARY has 3: OP, LHS and RHS
  --> 1:1
   |
 1 | half!(6)
   | ^
```

A node has all of its fields, as `rust:parse` shows it: one that is cut
short where its last fields would be `NIL` is refused too. An item that a
macro is handed has more in it than `rust:parse` shows. The compiler has
placed it in its module by then, and has written in it where it is:
[the page](reference/syntax-tree.md#items) says what. A macro hands such an
item back as it found it.

So a Lisp macro can do what a [procedural
macro](reference/procedural-macros.md) does in Rust, with the whole of Lisp to
do it in and no crate to make first. `examples/macros.lisp` has
both kinds there are: `square!` and `unless!`, which are handed trees and
hand one back, and a `defmacro` that writes the text of a Rust function for
each line of a table of units.

## What Rust cannot promise here

Rust's guarantees are about Rust code. They stop at the border with Lisp,
which means that every call into Lisp, and every call from it, is `unsafe`
in the sense that Rust gives the word:

- **Lisp can keep what Rust gave away.** A value that Rust moved or dropped
  is still an object while Lisp refers to it. Nothing crashes, since the
  garbage collector keeps it alive. But Rust takes it to be gone: its `Drop`
  has run, and Rust sees nothing of what Lisp does to it afterwards.
- **Lisp can change what Rust lent.** The borrow checker looks at Rust code
  alone. A Lisp function that is handed a `&Vec<u32>` can push to it.
- **Lisp can put the wrong thing inside.** A parameter is checked at the
  call and a field when its struct is made, each as far as its Lisp type
  goes. What is inside a vector or a hash table is not: `(total (vector 1 2
  "three"))` is a type error only when Rust comes to add the third.
- **Lisp is an owner when it wants to be.** What Rust handed to Lisp is not
  dropped by Rust. Where it matters, for an `Rc`, a type with an `impl Drop`
  or the guard of a `RefCell`, which holds its borrow for as long as it
  lives, Lisp says when it is done: `(rust:drop-value x)`. See
  [when a value is dropped](reference/drop.md).
- **Redefinition is Lisp's.** A function can be compiled again while its
  callers run, which Rust has no notion of. A struct that is compiled again
  with another shape leaves its old instances obsolete, and the compiler
  warns.

None of this is a memory error of the kind that `unsafe` Rust can make, nor
is [a mistake with a raw pointer](reference/pointers.md) here: the Lisp
underneath checks types and bounds, and frees nothing that is still referred
to. What is lost is Rust's promise that such mistakes cannot be
written. [Known gaps](known-gaps.md#from-lisp) has the rest of what Lisp
should know.

## More, by subject

| | |
| --- | --- |
| [Traits are generic functions](reference/traits.md) | a Lisp class implements a Rust trait with `defmethod`, and an `:around` method changes what Rust's own callers get |
| [Generics are a function for each set of types](reference/generics.md) | `TALLY<I32>` and `TALLY<STRING>`, and `TALLY`, which makes one more |
| [A module is a package](reference/modules.md) | `(quarry:haul ...)`, and what `pub` exports |
| [`#[cfg]` is answered by Lisp](reference/cfg.md) | `rust:*cfg*`, bound around a compilation |
| [A macro writes Rust as the program is read](reference/macros.md) | `rust:macroexpand-1` on a `macro_rules!` call |
| [A test is a function](reference/tests.md) | `(rust:run-tests)`, and what it returns |
| [Files and streams are Lisp streams](reference/files-and-streams.md) | any Lisp stream as a Rust reader or writer, and a Rust `File` as a Lisp stream |
| [A Kafka client](kafka.md) | a Rust library that somebody else wrote, used from a Lisp program |
| [A TCP stream is an SBCL socket](reference/network.md) | a socket that Lisp made as a `TcpStream`, and the other way round |
| [A `HashMap` is a Lisp hash table](reference/hashmap.md) | `gethash` on a map that Rust filled |
| [A value is dropped when its owner is done with it](reference/drop.md) | Lisp as an owner |
| [A RefCell counts its borrows](reference/refcell.md) | guards, from Lisp |
| [A thread is a Lisp thread](reference/threads.md) | Rust functions on Lisp's threads, and Rust's threads among Lisp's |
| [A `Command` is started by `run-program`](reference/processes.md) | a child's pipes as Lisp streams |

---

[All the documentation](README.md)
