# The `rust>` prompt

A read-eval-print loop for Rust. Type a function and call it; type an
expression and see its value and its type. What you define stays defined,
and each thing you define is compiled to machine code as you enter it.

```sh
bin/clrust                      # the prompt
bin/clrust repl FILE.rs ...     # load some files first
```

Where `rlwrap` is installed the prompt has line editing and a history, kept
in `build/history`. `:quit` or the end of input leaves.

- [A session](#a-session)
- [What a line may be](#what-a-line-may-be)
- [Commands](#commands)
- [When a line panics](#when-a-line-panics)
- [Tests and macros](#tests-and-macros)
- [Lisp, from the prompt](#lisp-from-the-prompt)
- [Other ways to the prompt](#other-ways-to-the-prompt)
- [What the prompt does not do](#what-the-prompt-does-not-do)

## A session

```
$ bin/clrust
clrust -- Rust on SBCL 2.6.11.  :help for help, :quit to leave.
rust> let knots = 6.5;
rust> knots * 1.852
12.038 : f64
rust> fn fathoms(feet: u32) -> u32 { feet / 6 }
; fn fathoms(feet: u32) -> u32  =>  #'RUST-USER::FATHOMS
rust> fathoms(40)
6 : u32
rust> let soundings = vec![18u32, 42, 30];
rust> soundings.iter().map(|feet| fathoms(*feet)).collect::<Vec<_>>()
[3, 7, 5] : Vec<u32>
rust> fn deepest(soundings: &[u32]) -> u32 {
  ...     let mut most = 0;
  ...     for feet in soundings {
  ...         if *feet > most { most = *feet; }
  ...     }
  ...     most
  ... }
; fn deepest(soundings: &[u32]) -> u32  =>  #'RUST-USER::DEEPEST
rust> deepest(&soundings)
42 : u32
```

A definition answers with what it became: `fathoms` is now the Lisp function
`RUST-USER::FATHOMS`, compiled and ready. An expression answers with its
value, printed as `{:?}` prints it, and its type. A statement answers with
nothing. Input that is not finished yet gets the `...` prompt until it is.

## What a line may be

`bin/clrust` reads items, statements and expressions. Definitions and `let`
variables stay; an expression is printed with its type. The lines add up to
one function body, so what one line moves out of a variable is
[gone for the next](reference/moves.md).

```
rust> #[derive(Debug)] struct Buoy { name: String, depth: u32 }
; struct Buoy  =>  RUST-USER::BUOY
rust> let marker = Buoy { name: String::from("north"), depth: 42 };
rust> marker
Buoy { name: "north", depth: 42 } : Buoy
rust> let moved = marker;
rust> marker.depth
error[E0382]: borrow of moved value: `marker`
  --> 1:1
   |
 1 | marker.depth
   | ^ value borrowed here after move
   = note: value moved by an earlier line
   = note: move occurs because `marker` has type `Buoy`, which does not implement the `Copy` trait
```

Anything can be defined again. A function that is entered a second time
replaces the first, and what calls it calls the new one from then on. A
`let` of a name that is in use shadows it, as it would in a function.

One thing is unlike a file. Each line is checked when it is entered, so a
number that nothing on its own line gives a type to is an `i32` by the time
the next line is read:

```
rust> let later = vec![18, 42, 30];
rust> later.iter().map(|feet| fathoms(*feet)).collect::<Vec<_>>()
error: mismatched types: expected `u32`, found `i32`
  --> 1:33
   |
 1 | later.iter().map(|feet| fathoms(*feet)).collect::<Vec<_>>()
   |                                 ^
```

In a file both compilers would have looked ahead and made it a `Vec<u32>`.
At the prompt, say so on the line: `vec![18u32, 42, 30]`, or
`let later: Vec<u32> = ...`.

## Commands

A line that begins with a colon is a command to the prompt. This is what
`:help` prints:

```
Type Rust: items (fn, struct, enum, impl, const...), statements, expressions.
Definitions stay defined; `let` variables stay around; a final expression is
printed with its type. Everything you define is an ordinary Lisp function.

  :help               this text
  :quit               leave (so does end-of-input)
  :expand <rust>      show the Lisp that Rust code compiles to; with the name
                      of something already defined, show what it became
  :type <expr>        the type of an expression, without running it
  :dis <name>         disassemble a function (it is native code already)
  :ast <rust>         the syntax tree, as the s-expression macros work on
  :macroexpand-1 <call>
                      what a macro writes for a call of it, as Rust
  :macroexpand <call> the same, and again while that is one macro call itself
  :time <expr>        run an expression and report time and allocation
  :trace <name>       trace calls to a function;  :untrace [<name>]  stops
  :load <file>        compile and load a .rs file
  :test [<file>] [<name>...]
                      run the #[test] functions: of a .rs file, which is
                      compiled with them first, or else those defined so
                      far; with names, the ones that have one in theirs
  :env                what is defined
  :checks on|off      integer overflow checks (on: panic; off: wrap, like --release)
  :lisp <form>        evaluate a Lisp form in this crate's package
  ,<form>             the same
```

What a function became, and what it costs:

```
rust> :type soundings.iter().max()
Option<&u32>
rust> :type fathoms
fn(u32) -> u32
rust> :expand fathoms
(declaim (ftype (function ((unsigned-byte 32)) (unsigned-byte 32)) fathoms))
(defun fathoms (feet)
  "fn fathoms(feet: u32) -> u32"
  (declare (type (unsigned-byte 32) feet))
  (u32/ feet 6))
rust> :dis fathoms
; disassembly for RUST-USER::FATHOMS
; Size: 44 bytes. Origin: #x8005EC0CD4                        ; RUST-USER::FATHOMS
; CD4:       AA0A40F9         LDR R0, [THREAD, #16]           ; binding-stack-pointer
; CD8:       AA0B00F9         STR R0, [CFP, #16]
; CDC:       62FC4193         ASR NL2, NL3, #1
; CE0:       C00080D2         MOVZ NL0, #6
; CE4:       4108C09A         UDIV NL1, NL2, NL0
; CE8:       2AF87FD3         LSL R0, NL1, #1
; CEC:       FB031DAA         MOV CSP, CFP
; CF0:       5F0300F1         CMP NULL, #0
; CF4:       BD7B40A9         LDP CFP, LR, [CFP]
; CF8:       C0035FD6         RET
; CFC:       E00120D4         BRK #15                         ; Invalid argument count trap
rust> :time (1..=2_000_000u64).filter(|n| n % 7 == 0).count()

Evaluation took:
  0.008 seconds of real time
  0.008233 seconds of total run time (0.008170 user, 0.000063 system)
  100.00% CPU
  8,232,079 processor cycles
  0 bytes consed

285714 : usize
```

What it is doing, and what there is:

```
rust> :trace fathoms
tracing fathoms
rust> fathoms(12) + fathoms(24)

  0: (RUST-USER::FATHOMS 12)
  0: FATHOMS returned 2
  0: (RUST-USER::FATHOMS 24)
  0: FATHOMS returned 4
6 : u32
rust> :untrace fathoms
rust> :env
struct Buoy  =>  BUOY
fn deepest(soundings: &[u32]) -> u32  =>  #'DEEPEST
fn fathoms(feet: u32) -> u32  =>  #'FATHOMS
let knots: f64
let marker: Buoy  (moved)
let moved: Buoy
let soundings: Vec<u32>
```

A command that takes a name takes a path as well:
`:expand Solid::volume` is the generic function, and
`:expand <Sphere as Solid>::volume` is one method of it. The name of
something with type parameters means every function made from it:
`:expand tally`, `:trace Ring::push`,
`:dis <Ring<T> as Average>::average`. One of them is `tally::<i32>`, as Rust
writes it, or `tally<i32>`, as Lisp does.

`:checks` turns the overflow checks off and on, for what is compiled
afterwards:

```
rust> :checks off
integer overflow wraps silently in code compiled from now on
rust> 250u8 + 10
4 : u8
rust> :checks on
integer overflow panics in code compiled from now on
```

## When a line panics

At a keyboard, a panic stops in the debugger, where it happened, with
everything still in place. The debugger lists what can be done about it:

```
rust> fn parse_port(s: &str) -> u16 { s.parse::<u16>().unwrap() }
; fn parse_port(s: &str) -> u16  =>  #'RUST-USER::PARSE-PORT
rust> parse_port("http") + 8000
debugger invoked on a RUST:RUST-PANIC in thread ...:
  thread 'main' panicked:
called `Result::unwrap()` on an `Err` value: ParseIntError { kind: InvalidDigit }

restarts (invokable by number or by possibly-abbreviated name):
  0: [USE-VALUE] Supply a value to use instead (in place of the Err).
  1: [ABORT    ] Return to the rust> prompt.
0] 0
Enter a Lisp form to evaluate and use: 80
8080 : u16
```

Restart 0 was chosen, the `unwrap` returned 80, and the line finished as if
nothing had gone wrong. (SBCL prints a little more than is shown: the thread,
and the frame that the debugger stopped in. `backtrace` there shows the Rust
functions on the stack, by their names.) An overflow has more to offer:

```
rust> 250u8 + 10
...
restarts (invokable by number or by possibly-abbreviated name):
  0: [WRAP     ] Wrap around, as a release build would (giving 4).
  1: [USE-VALUE] Supply a value to use instead.
  2: [ABORT    ] Return to the rust> prompt.
```

[A panic you can answer](beyond-rust.md#a-panic-you-can-answer) says which
panic offers what.

Where the input is not a terminal, as when a file of lines is piped in, there
is nobody to ask: the panic is printed as Rust prints it and the next line
is read.

```
$ echo 'let d = 0; 10 / d' | bin/clrust repl
rust> thread 'main' panicked:
attempt to divide by zero
rust>
```

## Tests and macros

A `#[test]` that is entered at the prompt is a function like any other, and
`:test` runs those there are, reporting as `cargo test` does:

```
rust> macro_rules! leagues { ($miles:expr) => { $miles / 3 }; }
; macro_rules! leagues
rust> leagues!(27 + 3)
10 : i32
rust> :macroexpand-1 leagues!(27 + 3)
(27 + 3) / 3
rust> #[test] fn six_feet_to_the_fathom() { assert_eq!(fathoms(6), 1); }
; fn six_feet_to_the_fathom()  =>  #'RUST-USER::SIX-FEET-TO-THE-FATHOM
rust> #[test] fn a_league_is_three_miles() { assert_eq!(leagues!(9), 2); }
; fn a_league_is_three_miles()  =>  #'RUST-USER::A-LEAGUE-IS-THREE-MILES
rust> :test

running 2 tests
test a_league_is_three_miles ... FAILED
test six_feet_to_the_fathom ... ok

failures:

---- a_league_is_three_miles stdout ----

thread 'a_league_is_three_miles' panicked:
assertion `left == right` failed
  left: 3
 right: 2


failures:
    a_league_is_three_miles

test result: FAILED. 1 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

rust> :test fathom

running 1 test
test six_feet_to_the_fathom ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 1 filtered out; finished in 0.00s
```

`:test FILE.rs` compiles a file with its tests and runs those instead.
[A test is a function](reference/tests.md) and
[a macro writes Rust as the program is read](reference/macros.md) have the
rest of each.

## Lisp, from the prompt

`:lisp`, or a comma, evaluates a Lisp form in the package that the Rust is
compiled into. A Rust function is a Lisp function there, so Lisp can be
used to look at it, or to call it in ways that Rust would not:

```
rust> :lisp (mapcar #'fathoms '(6 12 600))
(1 2 100)
rust> ,(documentation 'fathoms 'function)
"fn fathoms(feet: u32) -> u32"
rust> :ast feet / 6
(:binary :div (:path ("feet") nil) (:lit-int 6 nil))
```

`:ast` shows the syntax tree that the compiler works on, which is also what
[a macro written in Lisp](lisp-interop.md#macros-written-in-lisp) is handed.
[The syntax tree](reference/syntax-tree.md) has every kind of node that
there is.

## Other ways to the prompt

- `bin/clrust repl FILE.rs ...` loads files first, and `:load FILE.rs` loads
  one later. Their functions are there to call: `main()` runs a program.
- `bin/clrust eval 'RUST'` evaluates one piece of Rust and exits.
- `(rust:repl)` starts the prompt in a Lisp that has clrust loaded.
- `M-x clrust-repl` starts it inside the Lisp REPL of [Emacs](emacs.md),
  where a panic lands in SLIME's debugger instead.

`bin/clrust --release` starts a prompt whose code wraps on overflow from the
first line, as `:checks off` would.

## What the prompt does not do

- **A variable of the prompt is never dropped**, since the function that the
  lines add up to never ends. Its `Drop` runs when you say `drop(x)`, and
  not when the session is over. What a block of one line declares is
  dropped at the end of that block, as anywhere.
- **A function can declare items in its body; a bare block cannot.** In a
  block that is typed by itself, or in a `let`, a `fn`, a `struct` or a
  `const` that the block declares is not found.
- **A macro that is defined at the prompt sees the prompt's variables as they
  are when it is called.**
- **Errors point into the line**, numbered from 1, since there is no file:
  `--> 1:33`.
- **A line stands alone when its types are worked out**, as shown above.

[Known gaps](known-gaps.md) has the rest of what differs from rustc.

---

[All the documentation](README.md)
