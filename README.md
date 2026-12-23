# clrust

Rust, compiled to Common Lisp.

Every Rust `fn` becomes an ordinary Lisp function in a running SBCL, compiled
to machine code by SBCL's own compiler. So Lisp calls Rust, Rust calls Lisp,
and everything Lisp can do to a function it can do to a Rust one: disassemble
it, trace it, redefine it while the program runs, and stop in the debugger
when it panics.

```rust
fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }
```

compiles to

```lisp
(defun add (a b)
  "fn add(a: u32, b: u32) -> u32"
  (declare (type (unsigned-byte 32) a b))
  (ldb (byte 32 0) (+ a b)))
```

This is a first version. It covers functions, closures, integers, floats,
strings, structs, enums, traits, `match`, `Vec`/`Option`/`Result`, iterators,
`println!`, and panics. A trait becomes generic functions, so
[Lisp classes can implement Rust traits](#traits-are-generic-functions). It
has no generics and no borrow checker; see [what is missing](#what-is-missing).

## Quick start

You need SBCL (built and tested with 2.6.11 on macOS/ARM64). Nothing else is
required for the compiler: there are no Lisp library dependencies.

```sh
bin/clrust                     # the rust> prompt
bin/clrust examples/demo.rs    # compile a file and run its main
bin/clrust-emacs               # Emacs with SLIME, set up for the demo below
```

The first `bin/clrust` builds the compiler into `build/clrust-image`, which
takes a second or two and is redone whenever `src/` changes.

`bin/clrust-emacs` needs Emacs 29 or later. It is a self-contained Emacs
configuration (`emacs/init.el`, started with `--init-directory`), so your own
`~/.emacs.d` is neither read nor written. Its first run installs SLIME and
rust-mode from GNU ELPA and NonGNU ELPA into `emacs/elpa`, which needs the
network once.

## The demo

Run `bin/clrust-emacs`. It opens `examples/demo.rs` on the left and a Lisp
REPL, in the package `RUST-USER`, on the right.

1. **Compile.** `C-c C-k` compiles the file; `C-c C-r` calls `main`, and its
   output appears in the REPL. `C-c C-c` compiles only the item under the
   cursor.

2. **Call Rust from Lisp.** `C-c C-z` goes to the REPL:

   ```lisp
   (add 4294967295 2)                                   ; => 1
   (mapcar #'fib '(10 20 30))
   (point.manhattan (make-point :x 1 :y 2) (make-point :x 4 :y 6))   ; => 7
   (area (make-shape-circle :center (make-point :x 0 :y 0) :radius 2d0))
   (describe 'add)
   ```

3. **Look inside.** With the cursor in a function, `C-c RET` shows the Lisp it
   compiled to, `C-c M-d` shows its machine code, and `C-c C-t` traces it (run
   `(fib 5)` afterwards to see the calls).

4. **Panic into the debugger.** A panic is a Lisp condition:

   ```lisp
   (total-ports "8080" "http")
   ```

   The SLIME debugger opens with Rust's message (`` called `Result::unwrap()`
   on an `Err` value: ParseIntError { kind: InvalidDigit } ``), the Rust
   functions on the stack, and a `USE-VALUE` restart. Press `0`, type `80`,
   and the call finishes with `8160`. Overflow panics offer `WRAP`, and
   out-of-range indexing offers `USE-INDEX`.

5. **Redefine a function while it runs.** Open `examples/live.rs`, compile it
   with `C-c C-k`, and run `(main)` in the REPL. It prints a line every
   second. While it runs, change the string that `mood` returns and press
   `C-c C-c`: the next line uses the new definition.

6. **Write Rust macros in Lisp.** Rust source is s-expressions to the
   compiler, so `defmacro` is the proc-macro system. Open
   `examples/macros.lisp`, compile it with `C-c C-k`, and run `(tour)`.

7. **Implement a Rust trait in Lisp.** `examples/solids.rs` has a trait
   `Solid` and some types that implement it. Open `examples/solids.lisp`,
   compile it with `C-c C-k`, and run `(solid-tour)`: a Lisp class and Lisp's
   lists implement `Solid` too, Rust functions take them as `&dyn Solid`, and
   an `:around` method changes what Rust's own callers get.

8. **Call Lisp from Rust.** `examples/interop.rs` declares Lisp functions in
   an `extern "Lisp"` block and calls them, bignums included.

9. **Ship a binary.** `bin/clrust build examples/demo.rs -o demo` writes a
   standalone executable: about 42 MB, starting in under 20 ms. With
   `--compress` it is 12 MB and starts in about 40 ms.

### Keys in a Rust buffer

| Key | Does |
| --- | --- |
| `C-c C-c` (also `C-M-x`) | compile the item around the cursor |
| `C-c C-k` | compile the whole buffer |
| `C-c C-r` | call `main` |
| `C-c C-e` | evaluate Rust: the region, or an expression you type |
| `C-c RET` | show the Lisp that the item compiles to |
| `C-c M-d` | disassemble the function around the cursor |
| `C-c C-t` | trace or untrace it |
| `C-c C-y` | start a call to it in the Lisp REPL |
| `C-c C-z` | go to the Lisp REPL |

Inside `impl Solid for Sphere`, "the function around the cursor" is that
impl's method: `C-c RET` shows its `defmethod`, and `C-c M-d` its machine code.

Compile errors are shown in rustc's style and move the cursor to the error.
`M-x clrust-repl` starts the `rust>` prompt inside the Lisp REPL.

To use this from your own Emacs configuration instead, install `slime` and
`rust-mode`, then:

```elisp
(load "/path/to/clrust/emacs/clrust.el")
(add-hook 'rust-mode-hook #'clrust-mode)
;; M-x clrust-slime starts SBCL with the compiler loaded and connects
```

## The `rust>` prompt

`bin/clrust` reads items, statements and expressions. Definitions and `let`
variables stay; an expression is printed with its type.

```
rust> fn parse_port(s: &str) -> u16 { s.parse::<u16>().unwrap() }
; fn parse_port(s: &str) -> u16  =>  #'RUST-USER::PARSE-PORT
rust> parse_port("http") + 8000
debugger invoked on a CLRUST:RUST-PANIC in thread ...:
  thread 'main' panicked:
called `Result::unwrap()` on an `Err` value: ParseIntError { kind: InvalidDigit }

restarts (invokable by number or by possibly-abbreviated name):
  0: [USE-VALUE] Supply a value to use instead (in place of the Err).
  1: [ABORT    ] Return to the rust> prompt.
0] 0
Enter a Lisp form to evaluate and use: 80
8080 : u16
```

`:help` lists the commands: `:expand`, `:type`, `:dis`, `:ast`, `:time`,
`:trace`, `:load`, `:env`, `:checks on|off`, and `:lisp <form>` (or
`,<form>`) to evaluate Lisp. The ones that take a name take a path as well:
`:expand Solid::volume` is the generic function, and
`:expand <Sphere as Solid>::volume` is one method of it.

Other commands: `clrust run FILE.rs`, `clrust repl FILE.rs ...`,
`clrust expand FILE.rs` (print the generated Lisp), `clrust eval 'RUST'`, and
`clrust build`. `--release` makes integer overflow wrap instead of panicking,
as `rustc -O` does. A program that panics exits with status 101, as in Rust.

## From Lisp

```lisp
(asdf:load-asd "/path/to/clrust/clrust.asd")
(asdf:load-system :clrust)
(in-package :rust-user)

(rust:rust "fn add(a: u32, b: u32) -> u32 { a.wrapping_add(b) }")
(add 1 2)                          ; => 3
(rust:eval "add(1, 2) * 10")       ; => 30
(rust:load "examples/demo.rs")     ; rust:run also calls main
(rust:expand "fn id(x: u8) -> u8 { x }")
(rust:parse "fn id(x: u8) -> u8 { x }")   ; the syntax tree macros work on
(rust:repl)
(rust:build "examples/demo.rs" "demo")     ; in a fresh SBCL; this one carries on
```

`rust:rust` is a macro, so a Lisp file containing it can be compiled with
`compile-file` and its fasl loaded into a fresh image.

A panic signals `rust:rust-panic` (read its text with `rust:panic-message`):

```lisp
(handler-bind ((rust:rust-panic (lambda (c) (use-value 80))))
  (+ 8000 (parse-port "http")))    ; => 8080
```

A macro receives its arguments as syntax trees and returns one:

```lisp
(rust:define-rust-macro square (x) `(:binary :mul ,x ,x))
(rust:eval "square!(7) + 1")       ; => 50
```

### How Rust looks from Lisp

| Rust | Lisp |
| --- | --- |
| `fn my_func` | function `MY-FUNC` in the crate's package (`RUST-USER` by default) |
| `struct Point { x, y }` | `defstruct`: `(make-point :x 1 :y 2)`, `point-x`, `point-p` |
| `impl Point { fn new }` | function `POINT.NEW` |
| `enum Shape { Circle { radius }, Empty }` | struct `SHAPE-CIRCLE` with `make-shape-circle`; the unit variant is the keyword `:EMPTY` |
| `const MAX`, `static COUNTER` | `+MAX+`, `*COUNTER*` |
| integers, `bool`, `char`, `f64` | integers, `t`/`nil`, characters, double floats |
| `String`, `&str` | strings |
| `Vec<T>`, tuples, arrays, slices | vectors: `(total #(1 2 3))` |
| `Option<T>` | `:none` or `(rust:some v)` |
| `Result<T, E>` | `(rust:ok v)` or `(rust:err e)` |
| closures, `impl Fn`, `Box<dyn Fn>` | functions; pass `#'1+` where Rust wants an `impl Fn(i32) -> i32` |
| `&mut i32` | a locative: `(bump (rust:locative x))` |
| `std::cmp::Ordering` | `:less`, `:equal`, `:greater` |

Rust functions declare their parameter types, so a Lisp caller that passes
the wrong thing gets SBCL's type error at the call.

### Traits are generic functions

```rust
trait Solid {
    fn volume(&self) -> f64;
    fn name(&self) -> String;
    fn describe(&self) -> String {                    // a default method
        format!("{} of volume {:.2}", self.name(), self.volume())
    }
}

struct Sphere { radius: f64 }

impl Solid for Sphere {
    fn volume(&self) -> f64 { 4.19 * self.radius * self.radius * self.radius }
    fn name(&self) -> String { String::from("sphere") }
}

fn label(solid: &dyn Solid) -> String { format!("[{}]", solid.describe()) }
```

compiles to (leaving out `solid.name`, which looks the same)

```lisp
(defgeneric solid.volume (self)
  (:documentation "fn Solid::volume(&self) -> f64")
  ...)
(defmethod solid.volume ((self sphere))
  "fn <Sphere as Solid>::volume(&self) -> f64"
  (with-rust-floats
    (* (* (* 4.19d0 (sphere-radius self)) (sphere-radius self)) (sphere-radius self))))
(defmethod solid.describe (self)                      ; the default: a method on T
  "fn Solid::describe(&self) -> String"
  (with-rust-floats
    (fmt "~A of volume ~A" (solid.name self)
         (format-float (solid.volume self) :precision 2))))
(defun label (solid)
  "fn label(solid: &dyn Solid) -> String"
  (fmt "[~A]" (solid.describe solid)))
```

So a Rust trait is open to Lisp in ways it is not open to Rust:

```lisp
;; A Lisp class implements the trait. There is no impl block, only methods,
;; and `describe` comes from Rust's default.
(defclass cylinder ()
  ((radius :initarg :radius) (height :initarg :height)))

(defmethod solid.volume ((c cylinder))
  (with-slots (radius height) c (* pi radius radius height)))
(defmethod solid.name ((c cylinder)) "cylinder")

(label (make-instance 'cylinder :radius 1d0 :height 2d0))
;; => "[cylinder of volume 6.28]"

;; Method combination wraps an impl that Rust wrote, for Rust's callers too.
(defmethod solid.volume :around ((s sphere)) (* 2 (call-next-method)))
(label (make-sphere :radius 1d0))        ; => "[sphere of volume 8.38]"
```

| Rust | Lisp |
| --- | --- |
| `trait Solid { fn volume(&self) -> f64; }` | generic function `SOLID.VOLUME`; its docstring is the trait's signature |
| `impl Solid for Sphere`, a struct | methods on the class `SPHERE` |
| a default method | a method on `t`, so Lisp's classes get it as well |
| `impl Solid for f64`, or for an enum | functions `F64.SOLID.VOLUME`, ...: Lisp's classes cannot tell an `i32` from a `u8`, or one enum's `:EMPTY` from another's |
| `&dyn Solid`, `Box<dyn Solid>` | a struct is passed as it is; any other value travels in a `DYN-BOX` that names its Rust type, and prints as `#<dyn 0.5>` |
| a function with no `self`, `Solid::unit()` | function `SPHERE.SOLID.UNIT` |
| `const SIDES: u32` in a trait | `+SPHERE.SOLID.SIDES+` |
| `impl fmt::Display for Money` | function `MONEY.DISPLAY.FMT`, and what `princ` and `~A` print for a `Money` |
| `impl Add for Money` | function `MONEY.ADD.ADD`, which `a + b` calls |
| `impl From<i64> for Money` | function `MONEY.FROM<I64>.FROM`, which `Money::from(3)` and `3.into()` call |

An object that does not implement the trait gets CLOS's own error, "There is
no applicable method for the generic function", when Rust calls the method.

The standard library's traits that a program can implement are `Display`,
`Debug`, `Clone`, `Default`, `PartialEq`, `PartialOrd`, `Ord`, the operators
(`Add` to `Shr`, `Neg`, `Not`, `AddAssign` and the rest, `Index`,
`IndexMut`), `From`, `Into`, `TryFrom`, `FromStr`, `Iterator` and `Error`.
With `Error` come `Box<dyn Error>`, `?` converting an error through `From`,
and `source()`. Printed with `~A`, a boxed error is its message.

## From Rust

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

## What is missing

Rust's guarantees stop at what this version implements:

- **No generics**: no `fn largest<T: PartialOrd>`, no `struct Wrapper<T>`,
  no `impl<T> Trait for T`. What there is instead: the built-in `Vec`,
  `Option`, `Result` and `Box`, `impl Trait` and `dyn Trait` parameters, and
  type aliases with parameters (`type Result<T> = ...`). Lifetime parameters
  are parsed and ignored.
- **Traits stop short of that.** A trait cannot be implemented for `&T`, for
  a `dyn` type or for a closure. `Drop` is refused, because nothing here knows
  when a value goes out of scope. `Iterator` can be implemented by structs
  only. A trait's method is not a value: write `|s| s.volume()`, not
  `Solid::volume`. `f.debug_struct()` and the other `Formatter` builders are
  not there; `write!` is.
- `#[derive]`: `PartialOrd`, `Ord`, `Default` and `Copy` do what they say.
  `{:?}`, `.clone()` and `==` work on every struct and enum, whether or not
  it derives `Debug`, `Clone` and `PartialEq`.
- **No borrow checker and no move checking.** Using a value after moving it
  compiles and runs. Mutability is checked (`let` versus `let mut`, `&`
  versus `&mut`).
- **No modules, no `macro_rules!`, no `HashMap`** or other collections, no
  file or stdin I/O, no threads, no `async`. A `use` brings the variants of
  an enum into scope (`use Shape::*;`); any other `use` is accepted and
  ignored, since nothing lives in a module.
- The standard library is a subset: the common methods of integers, floats,
  `char`, `str`/`String`, slices/`Vec`, `Option`, `Result`, `Ordering` and
  iterators. A missing one is a compile error naming the method.
- A panic message has no `file:line:col`. The message text matches rustc's.
- Redefining a struct with a different shape leaves old instances obsolete
  (the compiler warns), and its trait methods have to be compiled again, as
  its own methods do.
- An `:around` method on a struct's class does not reach the impls for
  types that are not structs: those are plain functions.
- A Rust function whose name is also a Common Lisp function, such as
  `fn describe`, takes over that name in the crate's package; the compiler
  warns, and `cl:describe` still reaches the original.

Everything Lisp does to Rust values is unchecked: Lisp can put a string in a
`Vec<i32>`, and Rust will find out when it uses the element.

## Tests

```sh
tests/run.sh           # 29 checks
tests/run.sh --rustc   # first regenerate the expected output with rustc
tests/emacs.sh         # 29 checks through a real SLIME session, in batch
```

`tests/*.rs`, `examples/demo.rs` and `examples/solids.rs` are valid Rust.
Each is compiled by rustc and by clrust, and the two must agree on standard
output, exit status and panic message. `tests/interop.lisp` covers what rustc
cannot: calls in both directions, restarts, macros, redefinition, and traits
as generic functions. `tests/repl.in` is a transcript of the prompt.

## Conformance

<!-- conformance -->Rust by Example: 150 of 253 programs run identically (59%)<!-- /conformance -->.

```sh
conformance/run.py          # score the whole book, rewrite conformance/README.md
conformance/run.py trait/   # run one part of it and show what went wrong
```

Every Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example)
that rustc compiles into a repeatable program is run through clrust as well,
and passes if the output, exit status and panic message are the same.
[conformance/README.md](conformance/README.md) has the score by chapter, what
stops each failing program, and the history of the score. The line above is
rewritten by the script. It needs rustc, git and python3, and fetches the
book into `build/` on its first run.

## Layout

```
bin/clrust, bin/clrust-emacs    entry points
conformance/                    the score against Rust by Example
src/lexer, parser, parse-expr   Rust source to s-expressions
src/types, typeck, check-*      type inference and checking
src/traits                      traits, impls, trait objects, conversions
src/builtins                    the standard library's methods
src/codegen, gen-*              s-expressions to Lisp
src/runtime, rt-*               what compiled code calls at run time
src/driver, repl, cli, emacs    loading, the prompt, the command line, SLIME's entry points
emacs/clrust.el, emacs/init.el  the minor mode, and the demo configuration
examples/                       demo.rs, live.rs, interop.rs, macros.lisp, solids.rs + solids.lisp
```

## Licence

clrust is released into the public domain under the
[Unlicense](https://unlicense.org/), with no warranty: see [COPYING](COPYING).

That follows SBCL, which it is built on. SBCL's `COPYING` says its changes
"have been released into the public domain in jurisdictions where this is
possible, or under the FreeBSD licence where not", with BSD-style and MIT
notices on a few subsystems that have to be kept; its
[history page](https://www.sbcl.org/history.html) tells how that came about.
None of SBCL's code is in this repository. A program made with `clrust build`
is a different matter: it is a saved SBCL image, so it contains SBCL, and
SBCL's `COPYING` applies to it. Keep that file with the program, since it
holds the notices SBCL asks to be retained (those of MIT, Symbolics, Xerox
and Gerd Moellmann).

Rust is licensed differently, under the MIT licence or Apache 2.0 at your
option, and nothing here conflicts with that, because none of Rust's code is
here either: clrust is written from scratch in Common Lisp. What it shares
with Rust is what it must in order to run the same programs: the names and
signatures of the parts of the standard library it supports, and the wording
of panics and error messages. The tests and examples were written for this
project. Rust by Example, which the conformance score is measured against, is
not included: `conformance/run.py` downloads it into `build/`, where it stays
under its own licence (also MIT or Apache 2.0).

clrust is an independent project, not affiliated with or endorsed by the Rust
Project or the Rust Foundation. "Rust" appears here only to name the language
it compiles.
