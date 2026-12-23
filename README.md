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
strings, structs, enums, `match`, `Vec`/`Option`/`Result`, iterators,
`println!`, and panics. It has no traits, no generics, and no borrow checker;
see [what is missing](#what-is-missing).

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

7. **Call Lisp from Rust.** `examples/interop.rs` declares Lisp functions in
   an `extern "Lisp"` block and calls them, bignums included.

8. **Ship a binary.** `bin/clrust build examples/demo.rs -o demo` writes a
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
`,<form>`) to evaluate Lisp.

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

- **No traits**, so no `impl Display for`, no operator overloading, no
  `dyn Trait` other than `dyn Fn`. `#[derive(...)]` is accepted, but only
  `Copy` changes anything: `{:?}`, `.clone()` and `==` work on every struct
  and enum, derived or not.
- **No generics**, apart from the built-in `Vec`, `Option`, `Result`, `Box`
  and `impl Fn`. Lifetime parameters are parsed and ignored.
- **No borrow checker and no move checking.** Using a value after moving it
  compiles and runs. Mutability is checked (`let` versus `let mut`, `&`
  versus `&mut`).
- **No modules, no `macro_rules!`, no `HashMap`** or other collections, no
  file or stdin I/O, no threads, no `async`. `use` declarations are accepted
  and ignored.
- The standard library is a subset: the common methods of integers, floats,
  `char`, `str`/`String`, slices/`Vec`, `Option`, `Result`, `Ordering` and
  iterators. A missing one is a compile error naming the method.
- A panic message has no `file:line:col`. The message text matches rustc's.
- Redefining a struct with a different shape leaves old instances obsolete
  (the compiler warns).
- A Rust function whose name is also a Common Lisp function, such as
  `fn describe`, takes over that name in the crate's package; the compiler
  warns, and `cl:describe` still reaches the original.

Everything Lisp does to Rust values is unchecked: Lisp can put a string in a
`Vec<i32>`, and Rust will find out when it uses the element.

## Tests

```sh
tests/run.sh           # 25 checks
tests/run.sh --rustc   # first regenerate the expected output with rustc
tests/emacs.sh         # 21 checks through a real SLIME session, in batch
```

`tests/*.rs` and `examples/demo.rs` are valid Rust. Each is compiled by
rustc and by clrust, and the two must agree on standard output, exit status
and panic message. `tests/interop.lisp` covers what rustc cannot: calls in
both directions, restarts, macros and redefinition. `tests/repl.in` is a
transcript of the prompt.

## Layout

```
bin/clrust, bin/clrust-emacs    entry points
src/lexer, parser, parse-expr   Rust source to s-expressions
src/types, typeck, check-*      type inference and checking
src/builtins                    the standard library's methods
src/codegen, gen-*              s-expressions to Lisp
src/runtime, rt-*               what compiled code calls at run time
src/driver, repl, cli, emacs    loading, the prompt, the command line, SLIME's entry points
emacs/clrust.el, emacs/init.el  the minor mode, and the demo configuration
examples/                       demo.rs, live.rs, interop.rs, macros.lisp
```
