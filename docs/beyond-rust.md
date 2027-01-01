# What clrust adds to Rust

A Rust program that clrust compiled does not run on its own. It runs inside
a Lisp: SBCL, with its compiler, its debugger and its garbage collector
still there. That costs speed and size, which [the end of this
page](#what-it-costs) puts numbers on. What it buys is everything that a
running Lisp can do to the code in it, and Rust has none of these:

- [A prompt](#a-prompt)
- [A panic you can answer](#a-panic-you-can-answer)
- [A program you can change while it runs](#a-program-you-can-change-while-it-runs)
- [Everything is open to look at](#everything-is-open-to-look-at)
- [Lisp on the other side](#lisp-on-the-other-side)
- [Rust that Lisp writes](#rust-that-lisp-writes)
- [Traits that Lisp implements](#traits-that-lisp-implements)
- [Tests that are functions](#tests-that-are-functions)
- [Smaller things](#smaller-things)
- [What it costs](#what-it-costs)

Most of them can be reached three ways: at [the `rust>` prompt](repl.md),
from [Emacs](emacs.md), and from [Lisp](lisp-interop.md). The examples here
use whichever shows the thing best.

## A prompt

```
$ bin/clrust
rust> fn fathoms(feet: u32) -> u32 { feet / 6 }
; fn fathoms(feet: u32) -> u32  =>  #'RUST-USER::FATHOMS
rust> fathoms(40)
6 : u32
rust> let soundings = vec![18u32, 42, 30];
rust> soundings.iter().map(|feet| fathoms(*feet)).collect::<Vec<_>>()
[3, 7, 5] : Vec<u32>
```

Each line is type-checked, borrow-checked and compiled to machine code
before it runs, as it would be in a file. Nothing is interpreted. What a
line defines is there for the next, and a function that is entered again
replaces the old one. [The `rust>` prompt](repl.md) has the commands.

## A panic you can answer

In Rust a panic unwinds. By the time anything can look at it, the stack that
led to it is gone, and the choice is between catching it far away and letting
the program die.

Here a panic is a Lisp condition. It is signalled where it happens, before
anything is unwound, and whoever handles it, a person at the debugger or a
handler in a program, gets to choose among *restarts*: ways to go on that the
code which panicked offers.

```
rust> fn parse_port(s: &str) -> u16 { s.parse::<u16>().unwrap() }
; fn parse_port(s: &str) -> u16  =>  #'RUST-USER::PARSE-PORT
rust> fn dial(s: &str) -> u16 { parse_port(s) + 8000 }
; fn dial(s: &str) -> u16  =>  #'RUST-USER::DIAL
rust> dial("http")

debugger invoked on a RUST:RUST-PANIC in thread ...:
  thread 'main' panicked:
called `Result::unwrap()` on an `Err` value: ParseIntError { kind: InvalidDigit }

restarts (invokable by number or by possibly-abbreviated name):
  0: [USE-VALUE] Supply a value to use instead (in place of the Err).
  1: [ABORT    ] Return to the rust> prompt.

0] backtrace 3
0: (CLRUST.RUNTIME::RECOVERABLE-PANIC "called `Result::unwrap()` on an `Err` value: ..." (UNSIGNED-BYTE 16) "in place of the Err")
1: (PARSE-PORT "http")
2: (DIAL "http")

0] 0

Enter a Lisp form to evaluate and use: 80
8080 : u16
```

The stack was still there to look at, with the arguments of each Rust
function on it. Restart 0 made the `unwrap` return 80, `parse_port` returned
it, and `dial` added its 8000 as if nothing had gone wrong.

| The panic | Offers |
| --- | --- |
| `unwrap()` or `expect()` on a `None` or an `Err` | `USE-VALUE`: a value to use in its place |
| an integer overflows | `WRAP`: wrap round, as a release build would; `USE-VALUE` |
| a division by zero | `USE-VALUE`: what the division is to give |
| an index is out of range | `USE-INDEX`: index again with another; `USE-VALUE`: a value for the element |
| `panic!` | `CONTINUE`: ignore it and carry on; `USE-VALUE` |
| an `assert!` fails | `CONTINUE`: ignore it and carry on |
| Lisp returned what Rust was not promised | `USE-VALUE`: a value of the right type |
| any of them, at the prompt | `ABORT`: back to the prompt |

A value that is supplied has to be of the type that Rust expects there. One
that is not is an error of its own, a Lisp `TYPE-ERROR`, and not the panic
over again. Where the value was for an `unwrap` or an `expect`, a division
by zero, an index or what Lisp returned, that error offers `USE-VALUE` in
its turn, so a person at the debugger has another try. A handler in a
program is asked once: its wrong answer goes on as a type error, to whoever
handles those.

A program can do what the person did. From Lisp, a handler chooses the
restart, and the Rust code carries on from where it stopped:

```lisp
(rust:rust "fn draught(text: &str) -> u32 { text.trim().parse::<u32>().unwrap() }")

(handler-bind ((rust:rust-panic (lambda (p) (declare (ignore p)) (use-value 12))))
  (+ 100 (draught "deep")))
;; => 112
```

So the policy for a failure can be decided far from where it happens, as
with `catch_unwind`, but without losing the work in between. Nothing of this
changes what a program does when nobody handles the panic: `bin/clrust
FILE.rs` prints the message and exits with 101, as Rust does, and a panic in
a thread ends that thread. [A panic is a
condition](lisp-interop.md#a-panic-is-a-condition) has the Lisp side.

## A program you can change while it runs

A Rust function is a Lisp function, and a Lisp function can be replaced at
any time. A call from one function to another goes through the name, so the
next call finds the new one.

```lisp
(rust:rust "
use std::thread;
use std::time::Duration;

fn mood() -> &'static str { \"fine\" }

fn watch(turns: u32) {
    for turn in 1..=turns {
        println!(\"turn {}: everything is {}\", turn, mood());
        thread::sleep(Duration::from_millis(200));
    }
}")

(let ((out *standard-output*))
  (let ((watcher (sb-thread:make-thread
                  (lambda () (let ((*standard-output* out)) (watch 5))))))
    (sleep 0.5)
    (rust:rust "fn mood() -> &'static str { \"on fire\" }")   ; while watch is running
    (sb-thread:join-thread watcher)))
```

```
turn 1: everything is fine
turn 2: everything is fine
turn 3: everything is fine
turn 4: everything is on fire
turn 5: everything is on fire
```

`watch` was not stopped, restarted or compiled again. Its loop went on, with
its variables as they were, and from the fourth turn it called another
`mood`. The new `mood` was type-checked before it took the old one's place,
as any Rust is.

In Emacs this is one key: change a function, press `C-c C-c` on it, and the
running program has it. Step 5 of [the tour](tour.md) does that with
`examples/live.rs`. At the prompt, enter the function again.

What is redefined is the function, and it may come back with another
signature. The compiler then says which functions were compiled to call it
the old way, and each of those panics, in so many words, until it is
compiled again:

```
rust> fn reach() -> i32 { 30 }
; fn reach() -> i32  =>  #'RUST-USER::REACH
rust> fn doubled() -> i32 { reach() * 2 }
; fn doubled() -> i32  =>  #'RUST-USER::DOUBLED
rust> fn reach() -> String { String::from("thirty") }
warning: the signature of `reach` changed:
    was fn reach() -> i32
    now fn reach() -> String
  what was compiled to call it the old way has to be compiled again
  --> 1:1
warning: `doubled` calls `reach` as it was: it has to be compiled again, and panics until it is
; fn reach() -> String  =>  #'RUST-USER::REACH
rust> doubled()
thread 'main' panicked:
`fn doubled() -> i32` was compiled to call `fn reach() -> i32`, which is `fn reach() -> String` now: it has to be compiled again
rust> fn doubled() -> usize { reach().len() * 2 }
warning: the signature of `doubled` changed:
    was fn doubled() -> i32
    now fn doubled() -> usize
  what was compiled to call it the old way has to be compiled again
  --> 1:1
; fn doubled() -> usize  =>  #'RUST-USER::DOUBLED
rust> doubled()
12 : usize
```

What is compiled together is put in place together: a file or a line in
which one definition is refused changes nothing, and what was there before
is still there. A struct that is compiled again with other fields leaves the
values that were made before as they are, which is to say obsolete, and the
compiler warns. [Known gaps](known-gaps.md#from-lisp) has what this does not
reach. And since every call goes through a name,
no Rust function is inlined into another: that is part of what the speed
costs, and [a decision that was weighed](adr/0014-keep-lisp-safety-and-live-redefinition.md).

## Everything is open to look at

Each of these is one command, on a function that was written in Rust.

**The Lisp it became.** `:expand` at the prompt, `clrust expand FILE.rs`,
`C-c RET` in Emacs:

```
rust> :expand fathoms
(declaim (ftype (function ((unsigned-byte 32)) (unsigned-byte 32)) fathoms))
(defun fathoms (feet)
  "fn fathoms(feet: u32) -> u32"
  (declare (type (unsigned-byte 32) feet))
  (u32/ feet 6))
```

**Its machine code.** `:dis`, `(disassemble 'fathoms)`, `C-c M-d`. The
division is one instruction:

```
; CDC:       62FC4193         ASR NL2, NL3, #1
; CE0:       C00080D2         MOVZ NL0, #6
; CE4:       4108C09A         UDIV NL1, NL2, NL0
; CE8:       2AF87FD3         LSL R0, NL1, #1
```

**Its calls.** `:trace`, `(trace fathoms)`, `C-c C-t`, with what went in and
what came out:

```
rust> :trace fathoms
tracing fathoms
rust> fathoms(12) + fathoms(24)

  0: (RUST-USER::FATHOMS 12)
  0: FATHOMS returned 2
  0: (RUST-USER::FATHOMS 24)
  0: FATHOMS returned 4
6 : u32
```

**What it cost.** `:time` gives the time and the bytes allocated. This
filter and count allocated nothing:

```
rust> :time (1..=2_000_000u64).filter(|n| n % 7 == 0).count()

Evaluation took:
  0.008 seconds of real time
  ...
  0 bytes consed

285714 : usize
```

**Where the time goes.** SBCL's statistical profiler samples a running
program and names what it finds, and what it finds are Rust functions:

```lisp
(rust:rust "
fn swell(t: f64) -> f64 {
    (t * 0.001).sin() * 3.0 + (t * 0.0007).cos() * 1.5 + 40.0
}

fn crest(waves: &[f64]) -> f64 {
    let mut highest = waves[0];
    for wave in waves {
        if *wave > highest { highest = *wave; }
    }
    highest
}

fn watch(casts: u32) -> f64 {
    let mut waves = Vec::new();
    for cast in 1..=casts {
        waves.push(swell(cast as f64));
    }
    waves.sort_by(|a, b| a.partial_cmp(b).unwrap());
    crest(&waves)
}")

(require :sb-sprof)
(sb-sprof:with-profiling (:max-samples 40000 :report :flat :mode :cpu)
  (watch 3000000))
```

```
           Self        Total        Cumul
  Nr  Count     %  Count     %  Count     %    Calls  Function
------------------------------------------------------------------------
   1     41  38.3     90  84.1     41  38.3        -  (LAMBDA (A B) :IN WATCH)
   2     21  19.6     21  19.6     62  57.9        -  foreign function __pthread_sigmask
   3     11  10.3     30  28.0     73  68.2        -  RUST:SOME
   4      7   6.5     17  15.9     80  74.8        -  CLRUST.RUNTIME:PARTIAL-ORDERING
   ...
```

Two fifths of the samples are in the closure that `sort_by` was given, and
more than a quarter in making the `Some` that `partial_cmp` returns for each
pair.
Nobody had to build the program another way to find that out.

**What a value is.** A struct is a Lisp struct, so `describe` and SLIME's
inspector show its fields, and a function carries its signature as its
documentation:

```lisp
(describe (make-buoy :name "north" :depth 42))
;; #<Buoy { name: "north", depth: 42 }>
;;   [structure-object]
;;
;; Slots with :INSTANCE allocation:
;;   BUOY-NAME                      = "north"
;;   BUOY-DEPTH                     = 42

(documentation 'fathoms 'function)
;; => "fn fathoms(feet: u32) -> u32"
```

**Its threads.** A thread that Rust spawned is a Lisp thread under the name
Rust gave it, so `M-x slime-list-threads` lists it, and it can be looked
into as any other. See [a thread is a Lisp thread](reference/threads.md).

## Lisp on the other side

There is nothing between the two languages. A Rust function is called from
Lisp as any function is, with Lisp's own values, and Rust calls a Lisp
function by declaring it:

```rust
extern "Lisp" {
    #[link_name = "cl:isqrt"]
    fn whole_root(n: u64) -> u64;
}

fn side_of(area: u64) -> u64 { whole_root(area) }
```

That puts the whole of Common Lisp within a line of Rust: integers of any
size, `format`, a condition system, a library ecosystem of its own.

Lisp does not have to say a type, either. A generic function of Rust's has one
name in Lisp, and a call of it is compiled for what it is given, then and
there: `(tally #("salt" "coal") "salt")`. So a Rust library that somebody else
wrote [is a Lisp library](kafka.md), with no Rust in between that settles the
types. Rust's bounds are asked about at the call.

[Lisp and Rust together](lisp-interop.md) is the guide, with how each Rust
thing looks from Lisp.

## Rust that Lisp writes

To the compiler, Rust source is a tree of s-expressions. A macro that is
written in Lisp is handed such trees and returns one, so it can do what a
[procedural macro](reference/procedural-macros.md) does, with no crate to make
and the whole language to do it in:

```lisp
(rust:define-rust-macro square (x) `(:binary :mul ,x ,x))
(rust:eval "square!(7) + 1")       ; => 50
```

Every kind of node that such a tree is made of is in
[the syntax tree](reference/syntax-tree.md), and a macro that returns one
that does not fit is told which node is wrong, and how.

And Lisp can write Rust as text. A `defmacro` that expands into `rust:rust`
with a string it put together defines Rust functions from a table, a file
or anything else that Lisp can read. `examples/macros.lisp` does both.
Rust's own `macro_rules!` is there as well, and is
[expanded as the program is read](reference/macros.md).

## Traits that Lisp implements

A trait becomes generic functions of the Common Lisp Object System, and each
`impl` a method. So a Lisp class can implement a Rust trait with `defmethod`,
and a Rust function that takes a `&dyn Solid` takes an instance of it; so does
one that takes a [`&mut dyn Listener<Knock>`](reference/traits.md#objects-of-a-trait-that-is-given-types). An
`:around` method on a Rust struct's class changes what Rust's own callers
get. [Traits are generic functions](reference/traits.md) shows it, and
`examples/solids.lisp` is the demonstration.

## Tests that are functions

A `#[test]` is a function that is compiled when tests are asked for. So one
test can be called by its name or traced, a failed assertion in a test that
is called that way stops in the debugger, and the tests of a whole file are
one function call:

```lisp
(rust:test "examples/hold.rs")
;; prints what `cargo test` would, and returns
;; => T, 2, 0, 0, 0      all passed: 2 did, none failed, were ignored or left out
```

`clrust test` and `:test` report as `cargo test` does.
[A test is a function](reference/tests.md) has the rest.

## Smaller things

- **Something generic is made when it is asked for.** `tally::<char>` does
  not exist until some Rust uses it, and then it does: a line at the prompt
  can ask for a type that the program never did. See
  [generics](reference/generics.md).
- **`#[cfg]` is a question that Lisp answers.** The list `rust:*cfg*` can be
  bound around a compilation, so the same source is compiled with a feature
  and then without it, in one Lisp. See [cfg](reference/cfg.md).
- **A stream is a stream.** A Rust `File` is a Lisp stream, and a Lisp stream
  is something Rust can write to: hand a string stream to a function that
  takes an `impl Write` and read what it wrote. See
  [files and streams](reference/files-and-streams.md).
- **Overflow checks are a switch**, not a build: `:checks off` at the prompt,
  `rust:*overflow-checks*` from Lisp, for what is compiled next.
- **Rust goes into a fasl.** `rust:rust` is a macro, so a Lisp file with
  Rust in it is compiled by `compile-file` and loaded as any other.
- **A wrong value is an error, not a crash.** What Lisp hands to Rust is
  checked against the declared types, and the Lisp goes on.

## What it costs

- **Speed.** About as fast as rustc without `-O`, and about five times slower
  than with it. Floats in local variables are nearly as fast, and a chain of
  iterator adaptors is eighteen times slower.
  [How fast it is](performance.md) has the timings and the reasons.
- **Size.** An executable is a whole Lisp with the program in it: 70 MB, or
  16 compressed, and 80 MB of memory before the program has made anything.
- **A garbage collector.** `Drop` runs when Rust says it does, since clrust
  tracks owners for the types where that can be seen. Memory is freed when
  the collector gets to it.
- **Part of Rust.** No `async`, no build scripts and so few of the crates
  of crates.io, a subset of the standard library,
  and a borrow checker that refuses only what it is sure of.
  [Known gaps](known-gaps.md) is the list.
- **Rust's guarantees end where Lisp begins.** Everything above that lets
  Lisp reach into a Rust program also lets it break what Rust promised:
  [what Rust cannot promise here](lisp-interop.md#what-rust-cannot-promise-here).

---

[All the documentation](README.md)
