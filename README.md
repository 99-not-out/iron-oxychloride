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
strings, structs, enums, traits, generics, modules, `macro_rules!`, `match`,
`Vec`/`Option`/`Result`,
`HashMap`/`HashSet` and the other collections, `Rc`/`RefCell` and `Drop`,
iterators, `println!`,
panics, files, paths, readers and writers, other programs run with `Command`,
and threads with what they share: `Arc`, `Mutex`, channels, atomics, and
what is made once (`OnceLock`, `LazyLock`) or once a thread
(`thread_local!`). A trait
becomes generic functions, so
[Lisp classes can implement Rust traits](#traits-are-generic-functions).
Something with type parameters becomes
[a Lisp function for each set of types](#generics-are-a-function-for-each-set-of-types)
it is used with. A Rust `File` is
[a Lisp stream, and a Lisp stream is something Rust can read and write](#files-and-streams-are-lisp-streams).
A `HashMap` is [a Lisp hash table](#a-hashmap-is-a-lisp-hash-table). A value is
[dropped when its owner is done with it](#a-value-is-dropped-when-its-owner-is-done-with-it),
and Lisp can be an owner. A value that is used after it was moved is
[refused, in rustc's words](#a-value-that-was-moved-is-gone), and so is one
that is changed, moved or dropped
[while it is lent](#what-is-lent-is-left-alone). A `RefCell`
[counts its borrows](#a-refcell-counts-its-borrows) as the program runs. A
thread is [a Lisp thread](#a-thread-is-a-lisp-thread), and what Rust will not
let a thread have, it is not given here either. Another program is
[started by `run-program`](#a-command-is-started-by-run-program), and the
ends of its pipes are Lisp streams. A `mod` is
[a package](#a-module-is-a-package), which exports what is `pub`, in this
file or in one of its own. A `macro_rules!` macro
[writes Rust as the program is read](#a-macro-writes-rust-as-the-program-is-read),
and Lisp can ask what it wrote. A `#[test]` is
[a function that is run when it is asked for](#a-test-is-a-function-run-when-it-is-asked-for),
and reported as `cargo test` reports it. How fast the result runs, beside
rustc's own, [is measured](#how-fast-it-is); and so is
[how much of other people's Rust it runs](#conformance).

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

8. **Use something generic.** `examples/ring.rs` has a ring buffer,
   `Ring<T>`, and a function `tally<T>`. Compile it with `C-c C-k`. Each is
   now a Lisp struct or function for every type that `main` uses it with:

   ```lisp
   (apropos "TALLY<")                            ; TALLY<I32> and TALLY<STRING>
   (tally<i32> (vector 3 1 3) 3)                 ; => 2
   (rust:eval "tally(&['a', 'b', 'a'], &'a')")   ; => 2, and now there is a TALLY<CHAR>
   ```

   With the cursor in `tally`, `C-c RET` shows all of them and `C-c C-t`
   traces all of them. In `Ring::push`, `C-c C-y` asks which `Ring` you mean.

9. **Start threads.** `examples/crew.rs` unloads a ship with three cranes, each
   a thread. Compile it with `C-c C-k` and run it with `C-c C-r`: what the
   threads print arrives in the REPL, and so does the panic of the one that
   drops its load, which stops nothing else. A Rust thread is a Lisp thread:

   ```lisp
   (defvar *watch* (watch.keep "night watch"))   ; a thread that waits to be told
   ;; M-x slime-list-threads shows it, by the name Rust gave it
   (watch.report *watch* "a light to the north")
   (watch.stand-down *watch*)                    ; => 1, and the thread is done
   ```

10. **Call Lisp from Rust.** `examples/interop.rs` declares Lisp functions in
    an `extern "Lisp"` block and calls them, bignums included.

11. **Ship a binary.** `bin/clrust build examples/demo.rs -o demo` writes a
    standalone executable: about 48 MB, starting in under 20 ms. With
    `--compress` it is 13 MB and starts in about 40 ms.

### Keys in a Rust buffer

| Key | Does |
| --- | --- |
| `C-c C-c` (also `C-M-x`) | compile the item around the cursor |
| `C-c C-k` | compile the whole buffer |
| `C-c C-r` | call `main` |
| `C-c M-t` | compile the buffer with its tests, and run them |
| `C-c C-e` | evaluate Rust: the region, or an expression you type |
| `C-c RET` | show the Lisp that the item compiles to |
| `C-c M-m` | show the Rust that the macro call around the cursor writes; with `C-u`, all the way |
| `C-c M-d` | disassemble the function around the cursor |
| `C-c C-t` | trace or untrace it |
| `C-c C-y` | start a call to it in the Lisp REPL |
| `C-c C-z` | go to the Lisp REPL |

Inside `impl Solid for Sphere`, "the function around the cursor" is that
impl's method: `C-c RET` shows its `defmethod`, and `C-c M-d` its machine code.
Inside something generic it is every Lisp function made from it so far: they
are shown, traced and disassembled together, and `C-c C-y` asks which one to
call when there are several.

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
variables stay; an expression is printed with its type. The lines add up to
one function body, so what one line moves out of a variable is
[gone for the next](#a-value-that-was-moved-is-gone).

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

`:help` lists the commands: `:expand`, `:macroexpand-1`, `:macroexpand`,
`:type`, `:dis`, `:ast`, `:time`, `:trace`, `:load`, `:test`, `:env`,
`:checks on|off`, and `:lisp <form>` (or `,<form>`) to evaluate Lisp. The ones that take a name take a path as well:
`:expand Solid::volume` is the generic function, and
`:expand <Sphere as Solid>::volume` is one method of it. The name of
something with type parameters means every function made from it:
`:expand tally`, `:trace Ring::push`,
`:dis <Ring<T> as Average>::average`. One of them is `tally::<i32>`, as Rust
writes it, or `tally<i32>`, as Lisp does.

Other commands: `clrust run FILE.rs ARGS...`, `clrust repl FILE.rs ...`,
`clrust test FILE.rs NAME...`
([run its tests](#a-test-is-a-function-run-when-it-is-asked-for)),
`clrust expand FILE.rs` (print the generated Lisp), `clrust eval 'RUST'`, and
`clrust build`. What follows the file in `clrust run FILE.rs ...`, or in
`clrust FILE.rs ...`, belongs to the program: `std::env::args()` yields the
file's name and then those. `--release` makes integer overflow wrap instead
of panicking, as `rustc -O` does, and a shift by more bits than the type has
goes round with it: a `u32` shifted by 33 is shifted by 1. To run a file that
way, put it before the file's name. A program that panics exits with status
101, as in Rust.

## From Lisp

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
what the compiler has to know to make more.

A panic signals `rust:rust-panic` (read its text with `rust:panic-message`):

```lisp
(handler-bind ((rust:rust-panic (lambda (c) (use-value 80))))
  (+ 8000 (parse-port "http")))    ; => 8080
```

A macro that is written in Lisp receives its arguments as syntax trees and
returns one. (Rust's own, `macro_rules!`, are
[expanded as the program is read](#a-macro-writes-rust-as-the-program-is-read).)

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
| `mod quarry`, and `pub fn haul` in it | the package `RUST-USER.QUARRY`, which exports `HAUL`: `(quarry:haul ...)`; see [below](#a-module-is-a-package) |
| `#[test] fn holds_water` | function `HOLDS-WATER`, where tests are compiled, and one of what `(rust:run-tests)` runs; see [below](#a-test-is-a-function-run-when-it-is-asked-for) |
| `fn tally<T>`, `struct Ring<T>` | one for each set of types in use: `TALLY<I32>`, `(make-ring<f64> ...)`; see [below](#generics-are-a-function-for-each-set-of-types) |
| `fn half` that `fn port` declares in its body | function `HALF#PORT`: what a block declares is named after what it is declared in. A `const LIMIT` in the method `boil` of `Kettle` is `+LIMIT#KETTLE.BOIL+` |
| integers, `bool`, `char`, `f64` | integers, `t`/`nil`, characters, double floats |
| `String`, `&str` | strings |
| `Vec<T>`, tuples, arrays, slices | vectors: `(total #(1 2 3))` |
| `Option<T>` | `:none` or `(rust:some v)` |
| `Result<T, E>` | `(rust:ok v)` or `(rust:err e)` |
| `HashMap<K, V>`, `HashSet<T>` | hash tables: `gethash`, `maphash`, `(rust:make-hash-map)`, `(rust:make-hash-set)`; see [below](#a-hashmap-is-a-lisp-hash-table) |
| `BTreeMap<K, V>`, `BTreeSet<T>` | a row kept in the order of its keys: `(rust:make-btree-map)`, `(rust:sorted-get key map)` and `setf` of it, `rust:sorted-remove`, `rust:sorted-count`, `(rust:do-sorted (key value map) ...)`. A set is one with no values: `(rust:make-btree-set)` |
| `VecDeque<T>`, `LinkedList<T>`, `BinaryHeap<T>` | vectors, as a `Vec` is: a queue from its front, a heap with the greatest first. A list or a vector that Lisp hands back for one is made into one |
| `Range<T>`, `RangeInclusive<T>`, `Reverse<T>` | structs of the library's, one for each `T` in use, as a generic struct of yours is, in the package `CLRUST-STD`: `(clrust-std::make-range<usize> :start 2 :end 9)`, `clrust-std::range<usize>-start`. A range prints as `#<2..9>` |
| `Rc<T>` | a cell with the value and the count of its owners: `(rust:make-rc v)`, `rust:rc-value`, `rust:rc-strong-count`. Every clone is that same cell |
| `RefCell<T>`, `Cell<T>` | a box: `(rust:make-ref-cell v)`, `rust:ref-cell-value`. A `RefCell` also knows who has borrowed it; see [below](#a-refcell-counts-its-borrows) |
| `Ref<T>`, `RefMut<T>` | a guard: the borrow lasts until Rust drops it, or Lisp does with `(rust:drop-value guard)` |
| `LazyLock<T>`, `LazyCell<T>` | `(rust:lazy-value x)` is what it holds, which is made first if nothing has looked yet |
| `OnceLock<T>`, `OnceCell<T>` | a box, as a `RefCell` is: `rust:ref-cell-value` reads it and fills it, and is `clrust::%unset` while it is empty |
| what `thread_local!` declares | a key: `(rust:local-key-value *hails*)` is the calling thread's own |
| `impl Drop`, and the end of a scope | `(rust:drop-value x)`, when Lisp is done with what Rust gave it; see [below](#a-value-is-dropped-when-its-owner-is-done-with-it) |
| closures, `impl Fn`, `Box<dyn Fn>` | functions; pass `#'1+` where Rust wants an `impl Fn(i32) -> i32` |
| `&mut i32` | a locative: `(bump (rust:locative x))` |
| `std::cmp::Ordering` | `:less`, `:equal`, `:greater` |
| `Duration`, `Instant`, `SystemTime` | integers, counting nanoseconds: `(lingered 1500000000)`. A `SystemTime` counts them from `UNIX_EPOCH`, which is 0 |
| `File`, `io::stdout()`, `impl Read`, `&mut dyn Write` | Lisp streams; see [below](#files-and-streams-are-lisp-streams) |
| `&Path`, `PathBuf` | a path object, `#<Path "a/b.txt">`; a Lisp pathname or string is taken as one |
| `Command`, `Child`, `ChildStdin`, `ChildStdout` | a program to start, one that was started, and the ends of its pipes, which are Lisp streams; see [below](#a-command-is-started-by-run-program) |
| `#[cfg(unix)]`, `cfg!(...)` | asked of the list `rust:*cfg*` when the Rust is compiled; see [below](#cfg-is-answered-by-lisp) |
| `std::env::args()` | the strings in `rust:*args*`; while that is `nil`, the command line of the Lisp process |
| `std::env::var`, `set_var`, `remove_var` | the environment of the Lisp process, which `sb-ext:posix-getenv` reads too |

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
`IndexMut`), `From`, `Into`, `TryFrom`, `FromStr`, `Iterator`, `FromIterator`
and `Error`.
With `Error` come `Box<dyn Error>`, `?` converting an error through `From`,
and `source()`. Printed with `~A`, a boxed error is its message.

### Generics are a function for each set of types

Two things are called generic here. A Lisp *generic function* picks a method
by the class of its argument when it is called: that is what a trait's method
becomes, above. A Rust function with type parameters is something else, one
function for each set of types it is used with, each compiled for its types.
That is how rustc does it, too.

```rust
fn tally<T: PartialEq>(items: &[T], wanted: &T) -> usize {
    let mut count = 0;
    for item in items {
        if item == wanted {
            count += 1;
        }
    }
    count
}
```

compiles to nothing, until something uses it. Called with `i32`s in one place
and with `String`s in another, it compiles to

```lisp
(defun tally<i32> (items wanted)
  "fn tally::<i32>(items: &[i32], wanted: &i32) -> usize"
  (declare (type vector items)
           (type (signed-byte 32) wanted))
  (let ((count 0))
    (declare (type (unsigned-byte 64) count))
    (loop for item of-type (signed-byte 32) across items
          do (when (= item wanted) (setq count (usize+ count 1))))
    count))
(defun tally<string> (items wanted)
  "fn tally::<String>(items: &[String], wanted: &String) -> usize"
  (declare (type vector items)
           (type string wanted))
  (let ((count 0))
    (declare (type (unsigned-byte 64) count))
    (loop for item across items
          do (when (string= item wanted) (setq count (usize+ count 1))))
    count))
```

where `==` is `=` in one and `string=` in the other, and each number is
declared to be of the type that Rust gave it, which is
[what makes them fast](#how-fast-it-is). A struct or an enum with
type parameters is likewise a Lisp struct for each set of them, and an
`impl<T>` is an impl for each type it is used for. `examples/ring.rs` has one
of each.

| Rust | Lisp |
| --- | --- |
| `fn tally<T>`, used with `i32` | function `TALLY<I32>`; a `fn pair_up<A, B>` is `PAIR-UP<I32*STRING>` |
| `struct Ring<T>`, used with `f64` | struct `RING<F64>`: `(make-ring<f64> ...)`, `ring<f64>-slots`, `ring<f64>-p` |
| `enum Slot<T>`, used with `u8` | type `SLOT<U8>`; the variant `Full` is the struct `SLOT<U8>-FULL` |
| `impl<T> Ring<T> { fn push }` | function `RING<F64>.PUSH` |
| a method with type parameters of its own, `fn map<U>` | function `RING<STRING>.MAP<USIZE>` |
| `impl<T: Into<f64>> Average for Ring<T>` | an impl for each `Ring` it is used for: a method of `AVERAGE.AVERAGE` on the class `RING<F64>`, another on `RING<U8>` |
| `impl<T: Display> Loud for T` | an impl for each type it is used for: `I32.LOUD.LOUD`, a method of `LOUD.LOUD` on a struct's class |
| a trait's method with type parameters, `fn accept<T>(&mut self, item: T)` | functions `LINES.SINK.ACCEPT<I32>`, one for each impl and type. It is no generic function, so it cannot be called on a `dyn Sink`, which Rust does not allow either |
| `F: Fn(i32) -> i32`, `I: Iterator<Item = u32>` | not a type parameter at all. To Lisp every closure is a function and every iterator an iterator, so `fn twice<F: Fn(i32) -> i32>` is the one function `TWICE` |

What follows from this:

- **Nothing is made until Rust uses it.** There is no `TALLY<CHAR>` until some
  Rust code uses `tally` with a `char`. Lisp cannot make one by calling it, but
  it can ask: `(rust:eval "tally::<char>")` names the function in Rust, which
  makes it, and returns it. `:env` at the prompt lists what has been made.
- **Each is a type of its own.** A `Ring<u8>` is not a `Ring<f64>` to Lisp
  either: `(ring<f64>.push (ring<u8>.new 2) 1d0)` is a type error.
- **Redefining remakes.** Compile `tally` again and every function made from
  it is compiled again, so its callers get the new definition, as they do
  with any other function.
- **Bounds are checked where it is used**, as in Rust. The `average` of a
  `Ring<String>` is a compile error at the call, because a `String` is not
  `Into<f64>`. The body is another matter: see
  [what is missing](#what-is-missing).

### A module is a package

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
that is local to them. So Lisp writes one colon where Rust writes two:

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
names nothing in the crate (E0432), and a path that leads nowhere (E0433,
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
reported under that file's name. A file that is not there is E0583, and one
that is there twice E0761.

A `mod` can be typed at the prompt, whose lines are written in the crate
itself. The commands that take a name take a path through modules, and look
past what is private: `:expand quarry::tare` shows a function that
`quarry::tare()`, typed as Rust, may not call. In Emacs, "the function around
the cursor" may be one in a module, and `C-c C-c` inside a `mod` compiles the
whole module.

### `#[cfg]` is answered by Lisp

```rust
#[cfg(feature = "metric")]
fn unit() -> &'static str { "m" }

#[cfg(not(feature = "metric"))]
fn unit() -> &'static str { "ft" }

fn sounding(depth: u32) -> String {
    format!("{} {}, {}", depth, unit(), if cfg!(unix) { "on Unix" } else { "elsewhere" })
}
```

`#[cfg(...)]`, `#[cfg_attr(...)]` and `cfg!(...)` are answered while the Rust
is being compiled, from the list `rust:*cfg*`:

```lisp
rust:*cfg*
;; => ("unix" ("target_family" . "unix") ("target_os" . "macos")
;;     ("target_arch" . "aarch64") ("target_vendor" . "apple") ("target_env" . "")
;;     ("target_pointer_width" . "64") ("target_endian" . "little")
;;     ("panic" . "unwind"))

(rust:load "units.rs")
(sounding 12)                          ; => "12 ft, on Unix"

(let ((rust:*cfg* (cons '("feature" . "metric") rust:*cfg*)))
  (rust:load "units.rs"))
(sounding 12)                          ; => "12 m, on Unix"
```

A string in the list is a name that is set, `unix`; a pair is a name with a
value, `target_os = "macos"`. The list starts out describing the machine this
Lisp runs on, worked out from `*features*`; the tests compare it with what
`rustc --print cfg` says. Nothing else is set: `test` is not, so a
`#[cfg(test)]` module is left out, as it is by rustc outside `cargo test`
([`clrust test` sets it](#a-test-is-a-function-run-when-it-is-asked-for)), and
no `feature` is until you add one. `debug_assertions` is the one name that is
not in the list. It is `rust:*overflow-checks*`, so `--release` turns it off,
as `rustc -O` does.

`rust:load`, `rust:eval` and the prompt ask the list when they are called.
`rust:rust` is a macro, so it asks when its form is compiled: bind
`rust:*cfg*` around `compile-file`, not around the form.

An item, a member or a statement that a `#[cfg]` leaves out is skipped by its
brackets, without being parsed. It only has to be Rust as far as its tokens
go, so a file can carry a module, a `union`, or inline assembly for another
machine, as long as the condition on it does not hold here. A field, a
variant or a match arm that is left out is parsed before it is dropped, so it
has to be Rust that clrust knows: a field of type `*mut u8` is still an error.

### A macro writes Rust as the program is read

```rust
struct Light {
    name: &'static str,
    flashes: u32,
    period: u32,
}

macro_rules! lights {
    ($($name:ident: $flashes:literal every $period:literal s),+ $(,)?) => {
        [$(Light { name: stringify!($name), flashes: $flashes, period: $period }),+]
    };
}

macro_rules! longest {
    ($only:expr) => { $only };
    ($first:expr, $($rest:expr),+) => {{
        let rest = longest!($($rest),+);
        if $first > rest { $first } else { rest }
    }};
}

fn main() {
    let chart = lights![skerry: 3 every 15 s, bar: 1 every 5 s, mole: 2 every 10 s];
    for light in &chart {
        println!("{}: Fl({}) {}s", light.name, light.flashes, light.period);
    }
    let rest = 4;
    println!("{} {}", longest!(chart[0].period, chart[1].period, chart[2].period), rest);
}
```

A `macro_rules!` macro is expanded by the parser. A call is matched against
the rules of its macro, the first rule that fits writes tokens, and those are
read where the call stood: as an expression, as statements, as items, as a
type, as a pattern, or as what an `impl` or a trait holds, whichever was
being read there. Nothing of a macro is left in the Lisp that comes out.

The rules are rustc's. A rule can ask for every kind of fragment (`block`,
`expr`, `ident`, `item`, `lifetime`, `literal`, `meta`, `pat`, `pat_param`,
`path`, `stmt`, `tt`, `ty`, `vis`), repeated with `*`, `+` or `?`, one
repetition inside another, with a separator or without. What may follow a
fragment is checked when the macro is defined. An expression that was matched
stays one expression wherever it is written, so `$n * 6` given `4 + 1` is
five times six. A macro can call itself, 128 deep unless the crate says
otherwise with `#![recursion_limit = "..."]`; it can define another macro;
and it can hand what it matched to a third, which then gets one whole
expression or type and not the tokens it was written with. Names are kept
apart as rustc keeps them: a variable or a label that a macro writes is the
macro's own, so the `rest` of `longest!` is not the `rest` of `main`, and the
program above prints `15 4` on its last line.

A call that fits no rule, or fits in two ways, a repetition whose variables
do not line up, a macro that never stops calling itself: each is refused in
rustc's words, at the place rustc points at. Of a call that fits in two ways
rustc names the fragments it could not choose between, each of them once,
and counts what else there was to choose: clrust names and counts the same.

```
rust> longest!(15; 5)
error: no rules expected `;`
  --> 1:12
   |
 1 | longest!(15; 5)
   |            ^
```

A macro whose own rules are wrong is refused where it is defined, and all
that is wrong with it is said at once, as rustc says it: a fragment with no
kind, or with a kind that there is none of; a repetition with no `*`, `+` or
`?` after it; a fragment that cannot be told from what follows it; one name
for two fragments; a repetition that can match nothing. After some of these
rustc still makes what it can of the macro, and goes on to look at its
calls. After the rest it makes nothing of the macro, and a call of it says
no more. clrust does the same with each.

A `$name` in what a rule writes that its pattern has no fragment by is
written as it stands, a `$` and a word, and what is said of that is said when
the macro is called. So what is wrong in what a macro wrote is one mistake
for each call of the macro, as it is for rustc, and each says which call it
was:

```
rust> macro_rules! tripled { ($n:expr) => { $n * $thre }; }
; macro_rules! tripled
rust> tripled!(4)
error: cannot find macro parameter `$thre` in this scope
  --> 1:44
   |
 1 | macro_rules! tripled { ($n:expr) => { $n * $thre }; }
   |                                            ^
   |
 1 | tripled!(4)
   | - in this macro invocation
```

Where the call was itself written by a macro, the call of that one is shown
after it, and so on out to the program's own text: each of them if there are
no more than three, and otherwise the first and the last, with how many are
between. A macro that calls itself does so at one place, and that is shown
once. The same goes for what is found later in what a macro wrote: a name
that nothing is known by, types that do not fit, a value that was moved, a
borrow that is in the way. Only what goes wrong as the macro writes, a
repetition whose variables do not line up, is said of the macro itself, and
once.

What a macro matched and wrote is the caller's still, and what is wrong with
it is said where the caller wrote it: but not always. A word matched as
`$name:ident`, or a lifetime, is there because the `$name` is, so what cannot
be read of it is said of the `$name`, which calls it `identifier` or
`lifetime` as rustc does; the name that nothing is known by is still the
caller's. A token tree (`tt`) is left where it is the first time that a
`$name` writes it. The second time, written by a macro that the first macro
handed it to, or by a macro that calls itself, rustc has it stand where
that `$name` is from then on, for everything: there the parser says what it
cannot read, and there a name that nothing is known by, types that do not
fit and a move are found. It is the caller's token for all that and no
macro's, so no call is shown, and what cannot be read there in two calls, or
a name there that nothing is known by, is one mistake. Only `$($name)*` and
`$($name)+`, with nothing else in the brackets, hand a run of tokens on
untouched. clrust keeps the same books.

The name of a macro and its `!` are to be followed by brackets, wherever a
call can stand, and where they are not rustc's words for it are said of what
stands there: `expected one of` the three brackets. A macro is given no
types, as a function can be (`generic arguments in macro path`), and none is
defined among what an `impl` or a trait holds. `macro_rules` and a word,
where an item or a statement was to begin, are a definition that lacks its
`!`, and are told so.

Where an item was to begin and a name stands there, with no `fn`, `struct`
or `enum` before it, rustc looks at what follows the name to see what was
meant, and so does clrust. A name with `(`, `{` or `<` after it is an item
whose first word was left out. Parentheses and a body are a function, or a
method if `self` comes first in them; braces with a `name:` in them are a
struct, with anything else an enum, and with nothing it could be either.
Any other name can only begin the path of a macro that is called, and what
is said of it is that a `!` or a `::` was expected. A `pub` and one bare name
are no item at all: `visibility` that `is not followed by an item`.

```
rust> mod yard { crane() {} }
error: missing `fn` for function definition
  --> 1:12
   |
 1 | mod yard { crane() {} }
   |            ^
rust> mod yard { pub derrick { reach: u32 } }
error: missing `struct` for struct definition
  --> 1:12
   |
 1 | mod yard { pub derrick { reach: u32 } }
   |            ^
```

It is the same in a module, in an `impl` and in a trait, in what a macro
matched as an `item`, and in what a macro wrote. There two things more can
be said. What a macro wrote may stop where more was to come, and rustc's
word for that is an expansion that `ends with an incomplete expression`. And
what a macro wrote after its items that begins no item is left unread, with
the first token of it named:

```
rust> macro_rules! laid { ($($keel:tt)*) => { $($keel)* }; }
; macro_rules! laid
rust> mod slip { laid!(crane); }
error: macro expansion ends with an incomplete expression: expected one of `!` or `::`
  --> 1:23
   |
 1 | mod slip { laid!(crane); }
   |                       ^
rust> mod slip { laid!(fn launch() {} 7); }
error: macro expansion ignores `7` and any tokens following
  --> 1:33
   |
 1 | mod slip { laid!(fn launch() {} 7); }
   |                                 ^
```

A path that a macro matched as `$way:path` is the path of a macro too, where
an item was to begin, and it is all of the path: so only the `!` can come
next, and that is what is said of whatever does. Types in such a path are
said first (`unexpected generic arguments in path`), and the reading goes
on.

Where a statement begins, `$way!(...)` calls the macro that such a path
names, whatever comes after the call: a method, an operator, the end of the
block. Anywhere else in an expression the path is whole, as an expression
that was matched is, and a `!` after it calls nothing: rustc has it so, and
clrust with it. A name that was matched as `$way:ident` is the name of a
macro wherever a call can stand.

A macro takes no `pub`: not where it is called (`can't qualify macro
invocation with` it), and not where it is defined (`can't qualify
macro_rules invocation`). rustc says so and reads on, and so does clrust.
The call is made and the macro is defined all the same, and what was said of
the `pub` is said with whatever else is wrong, also where the reading stops
at something later.

Where statements are, the call of a macro is no item, and nor is anything
but an item: so a `pub` there with no item after it is a visibility that `is
not followed by an item`. rustc says that and reads on from there, for an
expression. So the call of a macro is made, a `let` is told that it is no
expression and is read all the same, and its variable is there for what
comes after. Only a bare `pub` in front of a name that has `(`, `{` or `<`
after it is an item whose first word was left out, as it is among items.

```
rust> mod slip { pub laid!(fn launch() -> u32 { 7 }); }
error: can't qualify macro invocation with `pub`
  --> 1:12
   |
 1 | mod slip { pub laid!(fn launch() -> u32 { 7 }); }
   |            ^
rust> fn rigged() -> u32 { pub(crate) let spars = 3; spars }
error: visibility `pub(crate)` is not followed by an item
  --> 1:22
   |
 1 | fn rigged() -> u32 { pub(crate) let spars = 3; spars }
   |                      ^

error: expected expression, found `let` statement
  --> 1:33
   |
 1 | fn rigged() -> u32 { pub(crate) let spars = 3; spars }
   |                                 ^
```

A macro that takes a `$reach:vis` may be given nothing for it, and then
what it writes as `$reach` is not there: among items an item comes next, or
the end of what was written, and where statements are an item or an
expression. But what a macro matched as an `item` is no item after a
`$reach`, whatever that matched: rustc has read who may name an item by
then, and wants the item written out. Among items it is left unread, and
where statements are it is no expression.

A macro is known from the line that defines it to the end of the block or
the module it is defined in, and so in every module that is declared below
that line, whichever file the module is in. `#[macro_use]` on a `mod` leaves
the module's macros to what comes after it. `#[macro_export]` makes a macro
the crate's: `crate::name!` calls it from anywhere, from above its definition
and from another file, and `$crate` in what a macro writes is the crate. An
exported macro that a `#[cfg]` leaves out is not there. One that another
macro wrote is called by its bare name: rustc will not have it called by the
crate's path, and says so, and so does clrust.

`println!`, `format!`, `vec!`, `assert!`, `matches!` and the others of the
standard library's that are known here are not written in Rust: the compiler
knows what each means. They can be called by the library's path as well,
`std::println!` or `::core::assert!`, which is how a careful macro calls
them: that is the library's own, whatever the program has defined by the
same name. `line!`, `column!`, `file!` and `module_path!` say where the call
is written, and in what a macro wrote that is where the macro was called.
`stringify!` and `concat!` make their strings as rustc makes them, and
`compile_error!` is an error that says what it was given. Where it stands
among the items of a module it leaves that module's names in doubt, as it
does for rustc: an item in its place might have been what a name means, so
nothing is said of a name there that cannot be found.

Lisp can ask what a macro writes, with its own two names for the question:

```lisp
(rust:rust "macro_rules! fathoms { ($n:expr) => { $n * 6 }; }
            macro_rules! sounding { ($n:expr) => { fathoms!($n + 1) }; }")

(rust:macroexpand-1 "sounding!(4)")    ; => "fathoms!(4 + 1)", T
(rust:macroexpand "sounding!(4)")      ; => "(4 + 1) * 6", T
(rust:macroexpand-1 "4 + 1")           ; => "4 + 1", NIL
(rust:eval "sounding!(4)")             ; => 30
```

`rust:macroexpand-1` is one step, and `rust:macroexpand` goes on for as long
as what was written is itself one call of a macro, as Lisp's do. The second
value says whether there was a macro to call. What comes back is Rust: the
macro's tokens, laid out by a printer of clrust's own, with parentheses
around a matched expression where it would read otherwise without them. For
a macro that was written in Lisp with `rust:define-rust-macro` it is the
syntax tree that the macro returned. A `macro_rules!` macro is found before
one of those by the same name, and before the compiler's own.

At the prompt a `macro_rules!` stays, as any definition does, and `:env`
lists it. `:macroexpand-1 sounding!(4)` and `:macroexpand sounding!(4)`
print what the two functions return. In Emacs `C-c M-m` shows what the call
around the cursor writes, in a buffer of its own, and `C-u C-c M-m` goes all
the way. Nothing has to be compiled first: the buffer is read as it stands,
its modules' files with it, and the macros that count are those known where
the call is written.

### A test is a function, run when it is asked for

```rust
fn knots(metres_per_second: f64) -> f64 {
    metres_per_second * 3600.0 / 1852.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_metre_a_second_is_nearly_two_knots() {
        assert!((knots(1.0) - 1.94).abs() < 0.01);
    }

    #[test]
    fn five_metres_a_second_is_ten_knots() {
        println!("reading the log");
        assert_eq!(knots(5.0) as u32, 10);
    }

    #[test]
    #[should_panic(expected = "too fast")]
    fn nothing_does_a_thousand() {
        assert!(knots(600.0) < 1000.0, "too fast for the log line");
    }

    #[test]
    #[ignore = "needs a calm day"]
    fn the_log_line_agrees() {
        unimplemented!()
    }

    #[test]
    fn slack_water_is_still() -> Result<(), String> {
        if knots(0.0) == 0.0 { Ok(()) } else { Err("drifting".to_string()) }
    }
}
```

```
$ bin/clrust test log.rs

running 5 tests
test tests::a_metre_a_second_is_nearly_two_knots ... ok
test tests::five_metres_a_second_is_ten_knots ... FAILED
test tests::nothing_does_a_thousand - should panic ... ok
test tests::slack_water_is_still ... ok
test tests::the_log_line_agrees ... ignored, needs a calm day

failures:

---- tests::five_metres_a_second_is_ten_knots stdout ----
reading the log

thread 'tests::five_metres_a_second_is_ten_knots' panicked:
assertion `left == right` failed
  left: 9
 right: 10


failures:
    tests::five_metres_a_second_is_ten_knots

test result: FAILED. 3 passed; 1 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

That is what the program that `rustc --test` builds prints, but for where the
panic was; and it exits with 101 as that does, or with 0 when nothing failed.
`clrust test log.rs still thousand` runs the tests that have one of those
words in their names, and the rest are counted as filtered out. `--exact`
takes the words for whole names, `--ignored` runs the ignored tests alone,
and `--include-ignored` runs them with the others.

`clrust test` compiles the file with `test` added to
[`rust:*cfg*`](#cfg-is-answered-by-lisp), which is what brings a
`#[cfg(test)]` module in, and a `#[test]` function is compiled only then. It
is an ordinary function. Compiling it also notes it among the tests of its
crate, and `main` is not called. From Lisp:

```lisp
(rust:test "log.rs")                             ; prints that report
;; => NIL, 3, 1, 1, 0     not all passed: 3 did, 1 failed, 1 was ignored, none were left out
(rust:run-tests :filters '("still" "thousand"))  ; the tests that are compiled already
;; => T, 2, 0, 0, 3
(tests::a-metre-a-second-is-nearly-two-knots)    ; => NIL: it returned, which is passing
(tests::five-metres-a-second-is-ten-knots)       ; a panic, and so the debugger
```

`rust:run-tests` runs the tests of a crate one after another, in the thread
that called it, and keeps back what each prints unless it fails. `:package`
says which crate, `:exact`, `:ignored` and `:include-ignored` are the
command's options, and `:stream` is where the report goes.

A piece that is compiled by itself is compiled with its tests. A `#[test] fn`
typed at the prompt is defined and noted, and `:test` runs what there is:
`:test still` those with `still` in their names, and `:test log.rs` compiles
a file as `clrust test` does and runs the tests in it. In Emacs `C-c C-c` on
a test compiles it, and `C-c M-t` compiles the buffer with its tests, runs
them, and shows the report in a buffer of its own. `clrust run`, `rust:load`
and `C-c C-k` leave the tests out, as `cargo build` does.

What rustc refuses of a test is refused here in the same words: a `#[test]`
on anything but a function that is no member of an impl or a trait; a test
that takes arguments, or has type parameters; one that is to panic and
returns something; and one that returns anything but `()` or a `Result` of
that (E0277). A `#[test]` inside a function is warned of and never run.

### Files and streams are Lisp streams

```rust
use std::fs::File;
use std::io::{self, BufRead, Write};
use std::path::Path;

fn number_lines(input: impl BufRead, out: &mut dyn Write) -> io::Result<usize> {
    let mut count = 0;
    for line in input.lines() {
        count += 1;
        writeln!(out, "{:>3}  {}", count, line?)?;
    }
    Ok(count)
}

fn open_log(path: &Path) -> io::Result<File> {
    let mut log = File::create(path)?;
    writeln!(log, "log opened")?;
    Ok(log)
}
```

Nothing in between wraps anything. A `File` is the SBCL stream on its
descriptor, `io::stdout()` is `*standard-output*`, and where Rust takes
something to read from or write to, any Lisp stream will do:

```lisp
(with-input-from-string (in (format nil "brig~%yawl~%"))
  (number-lines in *standard-output*))
;;   1  brig
;;   2  yawl
;; => #S(CLRUST:OK :VALUE 2)

(let ((log (rust:ok-value (open-log #p"ship.log"))))   ; a pathname is a &Path
  (format log "written by Lisp~%")                     ; to the File that Rust opened
  (close log))

(with-open-file (in "ship.log")                        ; Rust reads what Lisp opened
  (number-lines in (make-broadcast-stream)))           ; => #S(CLRUST:OK :VALUE 2)

(open-log "/no/such/dir/ship.log")                     ; a failure is returned, not signalled
;; => #S(CLRUST:ERR :VALUE #<io::Error Os { code: 2, kind: NotFound,
;;                                       message: "No such file or directory" }>)
(princ (rust:err-value *))
;; No such file or directory (os error 2)
```

| Rust | Lisp |
| --- | --- |
| `File` | the SBCL `fd-stream` on its descriptor: `read-line`, `format` and `close` work on it |
| `io::stdin()`, `io::stdout()`, `io::stderr()`, and what `println!` and `eprintln!` print to | `*standard-input*`, `*standard-output*`, `*error-output*`: bind them, and Rust is redirected |
| `impl Read`, `impl BufRead`, `impl Write`, `&mut dyn Write`, `Box<dyn Read>` | any Lisp stream, of bytes or of characters. A stream of characters is read as the UTF-8 of its text, and is written the text that the bytes are |
| `BufReader<R>`, `BufWriter<W>` | the reader or the writer itself. Only around a struct of the program's own does a `BufReader` hold bytes back, and is a `BUFFERED` |
| `Cursor<T>`, and a `&[u8]` that is read from | a `BYTE-READER`: the bytes, and how far into them reading has got |
| `&Path`, `PathBuf`, `&OsStr` | `#<Path "a/b.txt">`; a Lisp pathname or string is taken as one |
| `io::Error` | a struct that `princ` prints as `{}` does and `prin1` as `{:?}`; its `kind()` is a keyword, `:not-found` |
| `io::Result<T>` | `(rust:ok v)` or `(rust:err e)` |
| a struct with `impl Read` or `impl Write` | the struct. What the trait provides (`read_to_string`, `lines`, `write_all`) calls its `read` or `write` |

What follows from this:

- **Output is not buffered.** What Rust has written to a `File` is in the
  file, so Lisp and Rust can take turns on one stream, and nothing is lost if
  it is never closed.
- **A `File` is closed when the garbage collector finds it**, or when Lisp
  calls `close`: it is not closed at the end of its scope, as
  [a value with a `Drop` is](#a-value-is-dropped-when-its-owner-is-done-with-it).
  Should the system run out of descriptors, the collector is run and the file
  opened again.
- **A reader of the program's own is called as rustc's library calls it.**
  `bytes()` asks its `read` for one byte at a time; `read_to_end` for as much
  as the vector has room for, or for 32 bytes when it has none; a `BufReader`
  around it for 8192 at a time, stepping aside for a read that is larger. A
  `read` that fails with `ErrorKind::Interrupted` is tried again. So a reader
  that counts its calls counts what it would under rustc 1.100 when it is
  read into a `Vec` or a `String` that is empty, which is the usual case. Into
  one that holds something already, how much it is offered at a time follows
  the room that one has to spare, and a Lisp vector need not have what Rust's
  would: built a `push` at a time it mostly does, built with `push_str`,
  `extend`, `collect` or `format!` it mostly does not. What is read is the
  same either way. (Room for no more than 4 bytes in a `Vec`, or 16 in a
  `String`, is taken as none, `with_capacity` or not.) Writers are another
  matter: see [what is missing](#what-is-missing).

### A `HashMap` is a Lisp hash table

```rust
use std::collections::{HashMap, HashSet};

fn stow(hold: &mut HashMap<String, u32>, cargo: &str, tons: u32) -> u32 {
    let aboard = hold.entry(cargo.to_string()).or_insert(0);
    *aboard += tons;
    *aboard
}

fn heaviest(hold: &HashMap<String, u32>) -> Option<&String> {
    hold.iter().max_by_key(|(_, tons)| **tons).map(|(cargo, _)| cargo)
}

fn ports(calls: &[(&str, &str)]) -> HashSet<String> {
    calls.iter().map(|(_, port)| port.to_string()).collect()
}
```

```lisp
(let ((hold (rust:make-hash-map)))          ; or a table that Rust made
  (stow hold "coal" 40)                     ; => 40
  (stow hold "coal" 15)                     ; => 55
  (setf (gethash "salt" hold) 7)            ; Lisp puts one in
  (heaviest hold))                          ; => #S(CLRUST:SOME :VALUE "coal")

(let ((seen (ports (vector (vector "brig" "Leith") (vector "yawl" "Hull")
                           (vector "ketch" "Leith")))))
  (list (hash-table-count seen) (gethash "Hull" seen)))   ; => (2 "Hull")
```

A `HashMap` is a hash table whose test is Rust's `==`. A `String` key is found
by any string with the same characters, and a key that is a struct by a struct
whose fields are equal. `gethash`, `remhash`, `maphash` and
`hash-table-count` work on it. Where the keys are strings, numbers or
characters, an `equal` hash table that Lisp has already will do in its place.
A `HashSet` is a table that holds each element under itself.

What follows from this:

- **Entries come out in the order they went in**, until one is removed.
  rustc's order is a different one each time a program runs. A program must
  not count on either, and the tests sort before they print.
- **A set is known by how it was made**, not by what is in it:
  `(rust:make-hash-set)`, where a map is `(rust:make-hash-map)`. That is how
  the two are told apart when one is cloned or dropped, since a map may hold
  a value under itself too.
- **`#[derive(Hash)]` hashes every field**, as a derived `==` compares every
  field. An `impl Hash` written by hand is refused: `Hasher`, `DefaultHasher`
  and `BuildHasher` are not there.

### A value is dropped when its owner is done with it

Lisp frees a value some time after the last reference to it has gone. Rust
promises more than that: `Rc::strong_count` goes down, and `Drop::drop` runs,
at the moment an owner goes out of scope. So for the types where the
difference can be seen (an `Rc`, a `Weak`, a `Ref` or a `RefMut`, a type with
an `impl Drop`, and whatever holds one of those) the Lisp that clrust writes
keeps track of who owns what:

```rust
fn relight(old: Lamp, name: &str) -> Lamp {
    let new = light(name);
    println!("{} for {}", new.name, old.name);
    new
}
```

compiles, where `Lamp` has an `impl Drop`, to

```lisp
(defun relight (old name)
  "fn relight(old: Lamp, name: &str) -> Lamp"
  (declare (type lamp old)
           (type string name))
  (let ((old old))
    (unwind-protect
        (let ((new (light name)))
          (unwind-protect
              (progn
               (format t "~A for ~A~%" (lamp-name new) (lamp-name old))
               (shiftf new '%moved))
            (drop-value new)))
      (drop-value old))))
```

- **A variable drops what it holds when its scope is left**, however it is
  left: at the end, by a `return`, a `?` or a `break`, by a panic, or by a
  Lisp `throw` or restart that unwinds through it.
- **A move leaves a mark.** Whether a variable still holds its value when
  its scope is left can hang on the way the code took to get there. Here the
  place that a value is moved out of is left holding the symbol `%MOVED`,
  which nothing is done to: what is left to drop is found out as the program
  runs. (What may be *used* is settled before it runs:
  [a value that was moved is gone](#a-value-that-was-moved-is-gone).)
- **A value that no variable was given is dropped when its statement is
  over**, as the lamp in `glance(&light("mast"))` is. Sooner, where Rust says
  so: one made in the condition of an `if` or a `while`, in a match guard or
  on either side of `&&` or `||` is dropped as soon as that has its answer,
  and one made in the last line of the body of an `if`, of a loop or of a
  match arm goes with the body. And later, where Rust says that:
  `let mast = &light("mast");` keeps the lamp until the end of the block. So
  does a `&` in a tuple, an array, a struct or a `Some` that the `let` is
  given, or at the end of a block or of an arm of an `if` or a `match` there.
- **Assignment drops what was there**, once the new value is made. And what
  the library throws away, it drops: what `truncate`, `clear` and `retain`
  remove, the value an `insert` puts another in place of, the loser of a
  `max`.
- **A value is dropped by its type**, not by what is found in it. A
  `(&Lamp, Rc<Log>)` owns its second part and has only borrowed the first,
  and the two are just the elements of a Lisp vector. A struct knows which
  of its fields are its own, and a `Box<dyn Trait>` what it was made from.
  Clones and copies go by the type in the same way: the clone of a
  `Vec<&Lamp>` refers to the same lamps.
- **What is lent is not dropped by the one it was lent to**, even where the
  type no longer says that it was lent. `shown(&lit)` for a `job: impl Fn()`
  and `drain(&mut tap)` for a `from: impl Read` hand over a Lisp function and
  a struct, as `shown(lit)` and `drain(tap)` do: so the borrowed one goes
  there as something that calls it, or reads from it, and owns nothing.
- **A closure owns what it takes by value.** It takes places, as rustc has
  since the 2021 edition: `move || boat.chart.len()` takes `boat.chart`, and
  leaves the rest of `boat` where it is. What it owns is dropped when the
  closure is; an `FnOnce` is used up by being called; and a clone of a
  closure has clones of what it owns.
- **At the prompt, a line is a statement.** What it made and gave to no
  variable is dropped when the line is done: if that is the line's value,
  once it has been shown.
- **A program that has none of these types pays nothing.** For a crate with
  no `Rc`, no `impl Drop` and no `RefCell` that is borrowed, the Lisp is what
  it would be without any of this.

Lisp is an owner too:

```rust
use std::cell::RefCell;
use std::rc::Rc;

struct Lamp { name: String }

impl Drop for Lamp {
    fn drop(&mut self) { println!("the {} lamp goes out", self.name); }
}

fn light(name: &str) -> Lamp { Lamp { name: name.to_string() } }
fn glance(lamp: &Lamp) -> usize { lamp.name.len() }
fn snuff(_lamp: Lamp) {}

type Journal = Rc<RefCell<Vec<String>>>;

fn journal() -> Journal { Rc::new(RefCell::new(Vec::new())) }
fn second_hand(journal: &Journal) -> Journal { Rc::clone(journal) }
fn enter(journal: &Journal, line: &str) { journal.borrow_mut().push(line.to_string()); }
```

```lisp
(let ((lamp (light "stern")))      ; Rust gave it to Lisp
  (glance lamp)                    ; => 5. It was lent, and is still Lisp's
  (snuff lamp))                    ; given back by value: the stern lamp goes out

(let* ((mine (journal)) (yours (second-hand mine)))
  (enter yours "under way")
  (list (eq mine yours)                            ; one cell, however many own it
        (rust:rc-strong-count mine)
        (rust:ref-cell-value (rust:rc-value mine))
        (progn (rust:drop-value yours)             ; Lisp is done with one share
               (rust:rc-strong-count mine))))
;; => (T 2 #("under way") 1)
```

What a Rust function returns is Lisp's. Until Lisp calls `rust:drop-value` on
it, or passes it by value to a Rust function, its count stays up and its
`Drop` does not run; nothing else goes wrong, for the memory is the
collector's as it always was. `rust:drop-value` has no type to go by, so it
takes all it finds in a vector, an `Option` or a table to be that value's
own. A struct still knows its own fields. `(rust:make-rc v)` and
`(rust:make-ref-cell v)` make what Rust expects to be given.

### A RefCell counts its borrows

`borrow()` gives out a `Ref` and `borrow_mut()` a `RefMut`, and the `RefCell`
counts the ones that are alive: any number of readers, or one writer. One too
many is a panic, in Rust's words:

```rust
use std::cell::RefCell;

struct Tally { marks: RefCell<Vec<u32>> }

fn tally() -> Tally { Tally { marks: RefCell::new(vec![3]) } }
fn mark(tally: &Tally, n: u32) { tally.marks.borrow_mut().push(n); }
fn settled(tally: &Tally) -> bool { tally.marks.try_borrow_mut().is_ok() }

fn doubled(tally: &Tally) {
    for n in tally.marks.borrow().iter() {
        mark(tally, n * 2);         // the `for` is still reading the marks
    }
}
```

```lisp
(let ((tally (tally)))
  (mark tally 4)
  (list (handler-case (doubled tally)
          (rust:rust-panic (p) (rust:panic-message p)))
        (settled tally)                       ; the panic gave the borrow back
        (rust:ref-cell-value (tally-marks tally))))
;; => ("RefCell already borrowed" T #(3 4))
```

A `Ref` or a `RefMut` is a value, and the borrow ends where Rust drops that
value: at the end of its variable's scope, at `drop(page)`, when what holds it
is dropped, or, for one that no variable was given, at the end of the
statement, the condition or the body it was made in
([above](#a-value-is-dropped-when-its-owner-is-done-with-it)). So `mark` has
given the marks back by the time it returns. And Rust's well-known surprises
are here as well: `while let Some(n) = queue.borrow_mut().pop() { ... }` has
the queue borrowed all through the body.

- **`try_borrow()` and `try_borrow_mut()`** give a `Result` in place of the
  panic. `replace`, `take` and `swap` panic while anything has borrowed the
  cell, and `clone`, `==` and `<` while something may change it. `{:?}` of a
  cell that something may change says `<borrowed>` where its value would be.
- **A panic gives back what it unwinds through**, as any other way out of a
  scope does. This panic offers no restart to carry on with: there is no
  borrow to carry on with.
- **A guard that Rust returns to Lisp is a borrow**, from a function or from
  `rust:eval`, until Lisp passes it back by value or calls `rust:drop-value`
  on it. `rust:ref-cell-value` is Lisp's own way in, and asks nobody.
- **At the prompt**, a guard that is given to a variable is a borrow until
  `drop(page)`. One that a line only made on its way, or as its value, is
  dropped with the line; and so is the one that `let peek = &ledger.borrow();`
  refers to, for a line is all the block there is.
- **Not there:** `Ref::map`, `Ref::clone`, `RefMut::map` and `replace_with`.

### A value that was moved is gone

The refusal that Rust is known for is clrust's as well:

```rust
fn main() {
    let stern = String::from("stern");
    let lit = stern;
    println!("{} and {}", stern, lit);
}
```

```
error[E0382]: borrow of moved value: `stern`
  --> 4:27
   |
 4 |     println!("{} and {}", stern, lit);
   |                           ^ value borrowed here after move
   |
 3 |     let lit = stern;
   |               - value moved here
   = note: move occurs because `stern` has type `String`, which does not implement the `Copy` trait
```

Nothing here needs that to run the program: the string is still where it was.
But a program that Rust refuses is not Rust. So the body of every function is
gone over once its types are known, along every way through it, and what
rustc refuses on these grounds is refused:

- **A value used after it was moved** (E0382): a variable, or a part of one.
  `lamp.wicks` can go and leave `lamp.name` where it is, and then `lamp` as a
  whole is "partially moved". What is moved on one way through an `if` or a
  `match` is gone after it; what is moved in a loop is gone on the next turn.
  Giving the variable a new value brings it back.
- **The ways through a condition.** The right side of an `&&` is come to only
  where the left side held, and that of an `||` only where it did not: so
  what the right side gives away, or sets, is gone or set on the ways that
  lead on from it and on no others. An arm of a `match` that asks something
  (`Some(n) if n > limit`) is only lent what its pattern binds until the
  answer is yes: to give it away in the asking is E0507, and where the answer
  is no the next arm finds the value whole.
- **A variable that was given no value** (E0381), or was given one on some
  of the ways only.
- **A value moved out of where it has to stay** (E0507, E0508, E0509): from
  behind a reference, out of a `Vec` or a slice by index, out of an `Rc`, out
  of a value whose type has a `drop` that will want the whole of it.
- **Closures.** A closure takes what it uses, and a `move` closure takes it
  for good. One that gives away what it took is used up by being called, and
  so is anything that is declared to be an `FnOnce`. Where a closure is
  written for an `Fn` or an `FnMut`, which may be called again, it may not
  give away what it took at all. A closure can be copied if all that it took
  can be, and if it writes to nothing outside itself.

The error is rustc's: its number, its first line to the word, at the line and
column where rustc reports it. Where a value is used several times after one
move rustc reports one of the uses, and not always the first in the text;
clrust reports that one. Where parts of a value have gone and it is then used
whole, rustc holds one of the parts against that, and which one decides
whether a later use of a part is a mistake of its own to report: clrust keeps
the order that rustc comes to the parts in, and reports what rustc does.
`tests/refuse/` holds programs that rustc refuses,
with what rustc says of each mistake in them, and clrust has to say the same.
The lines under an error, where the value went and why that emptied the
place, are in rustc's words too, though rustc says more.

At the prompt, what one line moved is gone for the lines after it, and `:env`
says so. A variable that is only looked at stays where it is:

```
rust> let cargo = String::from("tea");
rust> cargo
"tea" : String
rust> let hold = cargo;
rust> cargo.len()
error[E0382]: borrow of moved value: `cargo`
  --> 1:1
   |
 1 | cargo.len()
   | ^ value borrowed here after move
   = note: value moved by an earlier line
   = note: move occurs because `cargo` has type `String`, which does not implement the `Copy` trait
rust> :env
let cargo: String  (moved)
let hold: String
```

Only what is certain is refused, which leaves these out:

- **A `&mut` that is given away.** `let second = first;` moves a `&mut` for
  good, and a later use of `first` is not a mistake here. (To give it away
  while what it refers to is lent [is one](#what-is-lent-is-left-alone).)
- **A value given twice to a variable that is not `mut`.** A variable that
  has its value from its `let` cannot be given another unless it is `let
  mut`, and that is refused. But one that was declared with none (`let n;`)
  can be given a value twice here, which rustc refuses (E0384).
- **Something generic that nothing uses.** It is checked for each set of
  types it is used with, like everything else about it; the error says which.
- **A closure where the library wants something else.** A closure that gives
  away what it took, handed to `str::find` or `split` as the pattern, is
  refused by rustc for not being an `FnMut` (E0525), and not here.

### What is lent is left alone

A reference is a loan, and for as long as it may still be used the value is
not all its owner's:

```rust
struct Chart {
    soundings: Vec<u32>,
}

fn main() {
    let mut chart = Chart { soundings: vec![4, 7, 5] };
    let deepest = chart.soundings.iter().max();
    chart.soundings.sort();
    println!("{:?}", deepest);
}
```

```
error[E0502]: cannot borrow `chart.soundings` as mutable because it is also borrowed as immutable
  --> 8:5
   |
 8 |     chart.soundings.sort();
   |     ^ mutable borrow occurs here
   |
 7 |     let deepest = chart.soundings.iter().max();
   |                   - immutable borrow occurs here
   |
 9 |     println!("{:?}", deepest);
   |                      - immutable borrow later used here
```

Nothing here needs this either: `deepest` would have gone on pointing at a
number. But it is what Rust promises before a program runs. So the body of
every function is gone over once more, for what is lent and until when: a
loan lasts until whatever holds it is used for the last time, and no longer.
What rustc refuses on these grounds is refused:

- **A place that is used while it is lent** (E0499, E0502, E0503, E0505,
  E0506): read, or lent again, while it is lent to be written to; written to,
  moved, or lent to be written to, while it is lent at all. One field can be
  lent while another is written to, and so can one part of a tuple, what
  another variant of an enum holds, and an element that a slice pattern
  names. Two elements that are named by index cannot, as in Rust.
- **A value that goes while it is lent** (E0597, E0716): a variable whose
  block is left, by whatever way out, or a value in no variable when its
  statement ends, as in `let crumb: &str = String::from("rye").as_str();`.
- **Something of the function's own that it hands back** (E0515): a
  reference to one of its variables, or a value that holds one.
- **What a call hands back** holds what the signature says it can. `fn
  filed<'s, 'n>(shelf: &'s [String], note: &'n str) -> &'s str` says the
  shelf and not the note; where no lifetime is written Rust's rules say which
  was meant, and where they say nothing one has to be written (E0106). What a
  `&mut Vec<&'a str>` refers to may be given what another argument was lent
  for `'a`, and what a `&'a mut Vec<&'a str>` refers to is lent for as long
  as it is there at all. For the standard library there are lists: `first`,
  `get`, `iter`, `as_str`, `trim`, `split` and their like hand back a view of
  what they were lent; `push`, `insert` and `extend` put what they are given
  in the collection; `unwrap`, `pop`, `next` and `collect` hand on what was
  in it.
- **A `&mut` that is passed on** is lent anew wherever a reference is asked
  for by name, and is back when the one it was passed to is done with it.
  Anywhere else it is given away, and to do that while what it refers to is
  lent is E0505. `v.push(v.len())` is no mistake: the `Vec` is not lent to
  `push` until what `push` is called with has been worked out.
- **Closures** (E0373, E0500, E0501, E0524). A closure borrows what its body
  uses, as much of it as Rust says and in the way that asks for most, for as
  long as the closure may be called. One that is handed back, as it is or
  inside something else, may not have borrowed what the function owns.
- **Patterns.** `ref` and `ref mut`, and a pattern that is matched against
  what a reference refers to, borrow the part that they name.

The error is rustc's here too: its number, its first line, the line and
column. The lines under it are in rustc's words as well: where the first loan
was made, where it is used later, where the value goes, which use in a
closure's body made the closure ask for what it did. `tests/refuse/` has 19
programs of this kind with close to 400 mistakes in them, and
`tests/borrows_allowed.rs` is the other half: 1,800 lines that a careless
borrow checker would turn away and Rust does not.

A program that rustc compiles must never be refused. So wherever what a value
holds cannot be told for certain it is taken to hold nothing, and these are
left out:

- **Lifetimes inside a body.** A signature is read for what it promises, and
  the body is not held to it: that a function hands back something lent for
  less long than it said (E0621, "lifetime may not live long enough") is not
  seen, nor that something is asked to be `'static` and is not, except by
  [`thread::spawn`](#a-thread-is-a-lisp-thread).
- **A value with two lifetimes or more in it, taken apart.** A pair of two
  references is known to hold what both were lent; `let (a, b) = pair;`
  forgets it, since which part went where is not kept.
- **What a pattern takes by value.** A `match`, an `if let` or a `let` that
  moves or copies the parts of a variable out of it is not seen to use the
  variable: that the variable is lent meanwhile (E0505, E0503) goes
  unnoticed. And a variable that the body of a closure does nothing with but
  take it apart is not among what the closure takes.
- **What a closure hands back** when it is called holds nothing, and so
  neither do the things that `.map(|entry| &entry.name)` gives. Calling a
  closure that writes to what it took is not taken as borrowing the closure,
  and a closure that is called in the body of another is not seen to be
  taken by it.
- **What is put behind a `Cell` or a `RefCell`, or in a `Vec` by index.**
  What `push` or `insert` puts in a collection is in it from then on, and so
  is what is given to a field or to an element of an array; what
  `cell.set(..)`, `list.borrow_mut().push(..)` or `list[0] = ..` puts in is
  not followed.
- **The order that values are dropped in.** That a value with a `drop` of
  its own outlives what it borrowed by a line, or that a value in no variable
  lasts to the end of a block's last expression, is not seen.
- **`?`**: nothing is looked at on the way out of the function that it is.
- **At the prompt**, the functions that are defined are gone over and the
  lines that are typed are not: what a variable of the prompt was lent would
  have to be kept from one line to the next.
- rustc's further advice ("consider cloning", "consider using a `let`
  binding") is not given.

### A thread is a Lisp thread

`thread::spawn` starts a thread of the Lisp's own, under the name it was
given, and what the thread runs is the Lisp function that the closure is:

```rust
use std::sync::mpsc::{self, Sender};
use std::thread::{self, JoinHandle};

struct Watch {
    calls: Sender<String>,
    keeper: JoinHandle<usize>,
}

impl Watch {
    fn keep(name: &str) -> Watch {
        let (calls, heard) = mpsc::channel::<String>();
        let keeper = thread::Builder::new()
            .name(name.to_string())
            .spawn(move || heard.iter().count())
            .unwrap();
        Watch { calls, keeper }
    }

    fn report(&self, sighting: &str) {
        self.calls.send(sighting.to_string()).unwrap();
    }

    fn stand_down(self) -> usize {
        drop(self.calls);
        self.keeper.join().unwrap()
    }
}
```

```lisp
(defvar *watch* (watch.keep "night watch"))
(mapcar #'sb-thread:thread-name (sb-thread:list-all-threads))
;; => ("night watch" "main thread")
(watch.report *watch* "a light to the north")
(watch.stand-down *watch*)                    ; => 1
```

That is from `examples/crew.rs`, which has the rest as well: cranes that
unload one hold between them, behind an `Arc<Mutex<..>>`, and report down a
channel; two threads that only borrow what they search, in a `thread::scope`;
and a thread that panics.

- **`std::thread`**: `spawn`, `scope`, `Builder`, `current`, `park`,
  `park_timeout`, `yield_now`, `sleep` and `panicking`; a `JoinHandle` and a
  `ScopedJoinHandle` with `join`, `is_finished` and `thread`; a `Thread` with
  `id`, `name` and `unpark`.
- **`std::sync`**: `Arc` and its `Weak`, with what `Rc` has; `Mutex` and
  `RwLock`, with `try_lock` and its kin, `into_inner` and `get_mut`; `Condvar`
  (`wait`, `wait_while`, `wait_timeout`, `notify_one`, `notify_all`);
  `Barrier`; `mpsc::channel` and `sync_channel`, with `send`, `try_send`,
  `recv`, `try_recv`, `recv_timeout`, `iter` and `try_iter`; and `AtomicBool`
  and the atomic integers, with `load`, `store`, `swap`, `compare_exchange`,
  `fetch_update`, `fetch_add` and the other `fetch_`s.
- **What is made once**: `OnceLock` and `LazyLock`, which every thread may
  share; `OnceCell` and `LazyCell` from `std::cell`, which one thread keeps;
  and `Once`. A `OnceLock` has `get`, `get_mut`, `set`, `get_or_init`, `take`
  and `into_inner`. A `LazyLock` is looked through, as an `Rc` is:
  `RIGS.len()`, `*LIMIT + 1`, `&RIGS` where a `&HashMap` is wanted, and
  `LazyLock::force`. Whichever thread looks first runs the closure, and the
  others wait for it; a closure that panicked leaves the `LazyLock` poisoned
  for whoever looks next. `{:?}` shows one without looking: `LazyLock(<uninit>)`.
- **`thread_local!`**: each thread has its own of what it declares, made the
  first time the thread asks. There is `with`; for a `Cell`, `get`, `set`,
  `take` and `replace`; and for a `RefCell`, `set`, `take`, `replace`,
  `with_borrow` and `with_borrow_mut`. A thread drops its own as it ends,
  last made first, before whoever joins it goes on. The thread that runs
  `main` drops them when `main` is over, and at `process::exit`, as rustc's
  program does on macOS, where this was measured.
- **A panic ends the thread it is in, and no other.** It is reported where
  the program's errors go, as rustc's program reports it; whoever joins the
  thread gets an `Err`; and a `Mutex` or an `RwLock` that the thread had
  locked to write is poisoned, as Rust has it (`is_poisoned`, `clear_poison`,
  and the guard inside the `PoisonError`). An error of Lisp's in a thread
  that Rust started is taken the same way. No debugger opens: SLIME's is for
  the thread that you asked something of.
- **The main thread is a thread in this as well.** When a program's `main`
  panics, or a line at the `rust>` prompt does, the panic is reported, and
  then what was held is dropped by a thread for which `thread::panicking()`
  is true: a lock that it had is left poisoned.
- **What one `println!` prints comes out whole.** From when a program starts
  its second thread, its standard output and standard error take a line at a
  time from each thread. A line that a thread has not finished (`print!`) is
  handed over as far as it has got before the thread does anything that
  another could tell by: starts a thread or waits for one, asks for a lock or
  gives it back, sends or receives, writes to an atomic, parks, sleeps. So
  the two come out in the order that Rust's one buffer would give them. A
  thread prints where the thread that started it was printing: in the REPL,
  when that was the REPL.
- **A thread does not wait for a lock that it has.** One that locks a `Mutex`
  which it holds already panics, and so does one that asks for an `RwLock`
  which it holds to write. Rust promises only that such a thread will not
  return: there it may wait for ever. One that holds an `RwLock` to read, and
  asks to write to it, waits for ever here as well.
- **An atomic does everything in one order.** `Relaxed`, `Acquire`,
  `Release`, `AcqRel` and `SeqCst` are all accepted, and all are `SeqCst`.
  `compare_exchange_weak` does not fail by chance.

From Lisp:

- **A Rust function can be called from any Lisp thread**, by as many at once
  as there are. A `static` is a global variable of the Lisp's, and the same
  one for them all.
- **A Lisp thread that Rust did not start is a thread to Rust all the same.**
  `thread::current()` gives it its Lisp name and a `ThreadId` of its own, and
  it can park. The thread that the Lisp started in is `main`; so is the one
  that runs a program's `main`, whichever it is.
- **A Lisp function is something a thread can run**: `fn ashore(errand: fn()
  -> i64) -> JoinHandle<i64> { thread::spawn(errand) }` takes `(lambda () 42)`.
  It runs with the `*standard-output*`, `*error-output*`, `*standard-input*`,
  `*package*` and `rust:*args*` of the thread that started it, where a thread
  that Lisp makes has the global ones.
- **A Lisp thread has its own of a `thread_local!`** as well, for as long as
  it lives: `(rust:local-key-value *hails*)` is the calling thread's.
  Nothing drops those. And a `static` that is a `LazyLock` is made by
  whoever looks first, which may be Lisp: `(rust:lazy-value *rigs*)`.
- **An `Arc` is an `Rc`** whose counts are kept in step: `rust:rc-value` and
  `rust:rc-strong-count` work on it. A `Mutex` or an `RwLock` is a `RefCell`
  with a lock: `rust:ref-cell-value` reads what it holds, and asks nobody.
- **A guard that Rust returns to Lisp holds the lock** until Lisp passes it
  back by value or calls `rust:drop-value` on it, as
  [a `Ref` holds a borrow](#a-refcell-counts-its-borrows). A `JoinHandle`
  that Lisp drops leaves its thread to finish by itself.
- **A panic that Lisp handles is Lisp's.** When a Rust function that Lisp
  called panics, and Lisp deals with that, by `handler-case` or by leaving
  the debugger, what the function held is dropped on the way out and its
  locks are free again. They are not poisoned: no thread of Rust's ended.

What Rust refuses to give a thread, before the program runs, is refused here:

```rust
use std::thread;

fn main() {
    let mut sightings = 0;
    let lookout = thread::spawn(|| sightings += 1);
    lookout.join().unwrap();
    println!("{sightings}");
}
```

```
error[E0373]: closure may outlive the current function, but it borrows `sightings`, which is owned by the current function
  --> 5:33
   |
 5 |     let lookout = thread::spawn(|| sightings += 1);
   |                                 ^ may outlive borrowed value `sightings`
   |                   - function requires argument type to outlive `'static`
   |                                    - `sightings` is borrowed here
   = help: to force the closure to take ownership of `sightings` (and any other referenced variables), use the `move` keyword

error[E0502]: cannot borrow `sightings` as immutable because it is also borrowed as mutable
  --> 7:16
   |
 7 |     println!("{sightings}");
   |                ^ immutable borrow occurs here
   |
 5 |     let lookout = thread::spawn(|| sightings += 1);
   |                   - argument requires that `sightings` is borrowed for `'static`
   |                                 - mutable borrow occurs here
   |                                    - first borrow occurs due to use of `sightings` in closure
```

Nothing here needs this either: the count would have been kept alive, and
written to by one thread. It is what Rust promises, and so:

- **A thread may outlive whoever started it** (E0373, E0597). What
  `thread::spawn` or a `Builder` is given cannot borrow a variable of the
  function, nor hold a reference to one, and from then on the variable counts
  as lent for good. That holds through a closure that the thread is started
  in, too. What a scope's `spawn` is given may borrow: the scope waits.
- **What a thread is given has to be safe to give it** (E0277): `Send`, to
  be moved there, and `Sync`, to be borrowed from there. An `Rc`, its `Weak`,
  a `Ref`, a `RefMut` and the guard of a lock are not `Send`. A `Cell`, a
  `RefCell`, an `Rc` and a `Receiver` are not `Sync`. A struct, an enum, a
  tuple, a `Vec`, an `Arc` and a `Mutex` are what their parts make them: an
  `Arc<Mutex<T>>` can go where an `Rc<Mutex<T>>` and an `Arc<RefCell<T>>`
  cannot. This is asked of what the closure takes, which is no more than the
  fields it names; of what the thread hands back; and of every `static`,
  which is all the threads' to borrow.
- **What was moved into a thread is gone** (E0382), as
  [any value that was moved](#a-value-that-was-moved-is-gone) is: what a
  `move` closure took, what was sent down a channel, a `JoinHandle` that was
  joined.

`tests/refuse/` has five programs of this kind, with 91 mistakes between
them. As with [what is lent](#what-is-lent-is-left-alone), a program that
rustc compiles must never be refused, so these are left out:

- **A closure that gets to `spawn` some other way** than by being written
  there, or in the `let` of the variable that is handed over: through a
  parameter, say, or out of a `Vec`. Nothing is asked of it.
- **What the closure only takes apart**, in a `match`, an `if let` or a `let`
  with a pattern, and names nowhere else: that is
  [not among what it takes](#what-is-lent-is-left-alone), so nothing is asked
  of that either.
- **`Send` and `Sync` in a bound** are read and not checked: `fn carry<T:
  Send>(load: T)` takes an `Rc`. A type parameter and a trait object are
  taken to be both. `unsafe impl Send for` is refused, since nothing here
  could make use of the promise.
- **A reference that the function was handed**, and that it moves into a
  thread which may outlive whoever lent it (E0521).

- **A reference that the closure given to `with` hands back**, as in
  `LABEL.with(|label| label)`: rustc refuses it, since the reference could
  outlive the thread whose value it points at.

And these are not there: `available_parallelism`, `Builder::spawn_scoped`,
`AtomicPtr`, `Condvar::wait_timeout_while`, `LocalKey::try_with`,
`Once::call_once_force`, and an `Arc<dyn Trait>` or an `Arc<str>`. Where a
`LazyCell` is shared between threads, the error names `LazyCell<T>`, and
rustc's a type inside it. A
`SendError`, a `TrySendError`, a `PoisonError` and a `TryLockError` can be
shown, unwrapped and matched as `Err(_)`, and a `PoisonError` gives up its
guard; but a pattern cannot take one apart, as in `Err(SendError(back))`.

### A `Command` is started by `run-program`

```rust
use std::io::Write;
use std::process::{Command, Stdio};

fn sorted(names: &[&str]) -> String {
    let mut sort = Command::new("sort")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .expect("there is no `sort` to run");
    let mut unsorted = sort.stdin.take().unwrap();
    for name in names {
        writeln!(unsorted, "{name}").unwrap();
    }
    drop(unsorted); // the end of the pipe is shut: `sort` has it all
    let out = sort.wait_with_output().unwrap();
    String::from_utf8(out.stdout).unwrap()
}
```

```lisp
(sorted #("ketch" "brig" "yawl"))
;; => "brig
;; ketch
;; yawl
;; "
```

`std::process` has `Command` (`new`, `arg`, `args`, `env`, `envs`,
`env_remove`, `env_clear`, `current_dir`, `stdin`, `stdout`, `stderr`,
`spawn`, `output`, `status`, `get_program`); `Stdio` (`piped`, `null`,
`inherit`, and `from` a `File` or the end of another program's pipe, which is
how a pipeline is made); `Child` (`wait`, `try_wait`, `kill`, `id`,
`wait_with_output`, and its `stdin`, `stdout` and `stderr`); `ExitStatus`
(`success`, `code`); `Output`; `process::id` and `process::exit`.

- **The program is started by `sb-ext:run-program`**, and it is the Lisp
  that waits for it. One that is not there, or that may not be run, is the
  `Err` that Rust gives (`NotFound`, `PermissionDenied`), and nothing is
  started.
- **The end of a pipe is a Lisp stream**, as [a `File`
  is](#files-and-streams-are-lisp-streams): `write!` writes to a
  `ChildStdin`, a `BufReader` reads the lines of a `ChildStdout`, and so does
  `read-line`. What is written is in the pipe at once. Unlike a `File`, the
  end of a pipe is shut when its owner is done with it, since that is what
  tells the program at the other end that there is no more to come.
- **What the program prints goes where this program's output goes**, unless
  the `Command` says otherwise. Where `*standard-output*` is on a descriptor,
  a terminal or a file, the program is given the descriptor. Where it is not,
  in SLIME or inside `with-output-to-string`, what the program prints is
  copied there while the program is waited for. Standard input is shared
  only where it is on a descriptor: otherwise the program has nothing to
  read.
- **A program that is started has SIGPIPE as a Rust program's has**: `yes |
  head -n 3` ends without a word. A Lisp process ignores SIGPIPE, and what a
  process ignores, the programs it starts ignore too. So from its first
  `Command` on, the Lisp catches SIGPIPE instead, and does nothing about it:
  to the Lisp that is what ignoring was, and the programs it starts do not
  inherit it.

These are left out: `Command::get_args`, `get_envs` and `get_current_dir`;
`process::abort`, `ExitCode` and `Termination`; and what
`std::os::unix::process` adds (`exec`, `uid`, `ExitStatus::signal`). The
program is looked for along the `PATH` of this process, even when the
`Command` gives it another. `{:#?}` shows a `Command` on one line. And a
`Child` can be written as a struct literal, which rustc refuses because one
of its fields is private.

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

## How fast it is

The Lisp compiler is at its best with numbers whose types it knows, and Rust
knows the type of every number. So the Lisp that clrust writes says what each
of them is: a parameter, a result, a field, a `let`, what a pattern or a
closure takes, what a loop is handed.

```rust
fn mean(depths: &[f64]) -> f64 {
    let mut sum = 0.0;
    let mut casts = 0;
    for depth in depths {
        sum += depth;
        casts += 1;
    }
    sum / casts as f64
}
```

compiles to

```lisp
(defun mean (depths)
  "fn mean(depths: &[f64]) -> f64"
  (declare (type vector depths))
  (with-rust-floats
    (let* ((sum 0.0d0) (casts 0))
      (declare (type double-float sum)
               (type (signed-byte 32) casts))
      (loop for depth of-type double-float across depths
            do (setq sum (+ sum depth)) (setq casts (i32+ casts 1)))
      (/ sum (float casts 0.0d0)))))
```

The loop in it allocates nothing. `sum` is a float in a register, and adding
to it is one instruction of the machine's, as `(disassemble 'mean)` shows.
(`with-rust-floats` lets a float overflow, or be divided by zero, as Rust's
are: the answer is an infinity or a NaN, where Lisp would signal an error.)

`bench/` has nine small programs, each a different kind of work, and
`bench/run.py` times them as rustc builds them and as clrust does:

```sh
bench/run.py               # build and time all nine
bench/run.py mix sieve     # only those
bench/run.py tides.rs      # a program of your own, if both compilers take it
```

Each program is built four ways: by `rustc -O` and by
`clrust build --release`, where integer overflow wraps, and by `rustc` and by
`clrust build`, where it panics. The four have to print the same, or the
program is not timed. These are seconds, the least of five runs, on one
machine (ARM64 macOS, rustc 1.100.1, SBCL 2.6.11), and how many times
rustc's time clrust's is:

| | `rustc -O` | `clrust build --release` | | `rustc` | `clrust build` | |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `mandel`: floats in local variables | 0.298 | 0.317 | 1.1 | 0.615 | 0.318 | 0.5 |
| `trees`: boxes made, walked and thrown away | 0.236 | 0.270 | 1.1 | 0.437 | 0.302 | 0.7 |
| `mix`: 64-bit integers that wrap, shift and rotate | 0.151 | 0.475 | 3.1 | 0.599 | 0.500 | 0.8 |
| `sieve`: a `Vec<bool>`, indexed | 0.040 | 0.221 | 5.6 | 0.204 | 0.235 | 1.2 |
| `sorting`: `sort` and `binary_search` over a `Vec<u64>` | 0.092 | 0.535 | 5.8 | 1.365 | 0.537 | 0.4 |
| `words`: strings counted in a `HashMap` | 0.140 | 0.874 | 6.3 | 0.842 | 0.918 | 1.1 |
| `shapes`: calls through `dyn` | 0.121 | 0.808 | 6.7 | 0.256 | 0.837 | 3.3 |
| `orbits`: floats in a `Vec` of structs | 0.188 | 2.713 | 14.4 | 2.624 | 2.723 | 1.0 |
| `chains`: iterator adaptors and closures | 0.113 | 2.338 | 20.7 | 1.358 | 2.454 | 1.8 |
| geometric mean | | | 4.9 | | | 1.0 |

A time of clrust's is good to about a tenth, and not only because a machine
has other things to do: the same compiled code runs that much faster or
slower with where it comes to lie in the executable. `chains` was built
eight times with nothing changed but how many functions that are never
called stood at the end of the file, and its `clrust build --release` took
from 2.18 to 2.36 seconds.

So clrust's code runs about as fast as what rustc makes when it is not asked
to optimize, and rustc's optimizer is some five times ahead: hardly at all
where the work is floats in local variables or allocation, and most where
rustc makes one loop out of many small pieces. What costs the time, where it
is lost:

- **An iterator is a closure that is called for each item**, and an adaptor
  is another closure around it. `zip` and `enumerate` make a tuple for each
  item as well. rustc compiles a whole chain into one loop (`chains`).
- **`bodies[i].x` is looked up each time it is written.** The index is
  checked and the struct fetched for each, where rustc keeps what it has
  already found (`orbits`).
- **A `Vec` holds Lisp objects, whatever its type.** An item of a `Vec<bool>`
  is a word, not a byte (`sieve`), and a float that is stored in a `Vec<f64>`
  is allocated.
- **What goes from one function to another goes as a Lisp object.** An `f64`
  that a function returns is allocated, and so is a `u64` that is too big for
  a fixnum. Inside a function they are in registers (`mix`, `shapes`).
- **A call through `dyn` is a call of a generic function**, which finds its
  method by the class of the value (`shapes`).
- **A `&mut` to a variable is an object** that is made for the purpose, with
  two closures in it (`words`).

`--release` changes little here: it leaves out the overflow checks, and those
are cheap. Lisp's own checks stay in either way, so `(mean "fathom")` is a
type error, and the Lisp goes on. Compiling without them was tried: two of
the nine programs ran an eighth faster and the rest the same.

An executable is a whole Lisp with the program in it: 48 megabytes, or 13
with `--compress`. Running, it has 50 megabytes in use before the program has
made anything of its own, and 110 by the time Lisp first collects what the
program threw away, where rustc's has under two. Building one takes a fifth
of a second.

## What is missing

Rust's guarantees stop at what this version implements:

- **Something generic is checked when it is used.** rustc checks the body of
  a generic function once, against its bounds. clrust checks it for each set
  of types it is used with, as a C++ compiler does a template. So a generic
  function that nothing uses is parsed and no more, and a body can do what
  its bounds do not promise, as long as every type it is used with can do it.
  An error in a body names the types it was being compiled for. Bounds are
  checked at each use, with two gaps: every struct and enum counts as `Debug`,
  `Clone` and `PartialEq` (see `#[derive]` below), and a bound written on a
  struct itself, `struct Wrapper<T: Display>`, is not checked.
- **Generics stop short of** const generics (`const N: usize`, and so a
  number in angle brackets where a method is called, `as_chunks::<64>()`),
  generic associated types, an associated constant that depends on a type
  parameter,
  and `dyn Trait<T>` for a trait with type parameters. Lifetime parameters
  are parsed and ignored, and so is `for<'a>` in a bound.
- **Traits stop short, too.** A trait of yours can be implemented for `&T`,
  and so can an operator of the library's: `impl Add for &Grid` is what
  `&a + &b` calls, and `Grid + Grid` is then another impl's. No other trait of
  the library's can be, and none can for `&mut T`, for a `dyn` type or for a
  closure; nor can a method of an impl for a reference take `&mut self`. An
  `impl` for `Box<T>` is never the one
  called: a `Box` is the value that it holds, and what `T` implements is what
  is found. A trait object is a `&dyn Trait`, a
  `Box<dyn Trait>` or an `impl Trait`: there is no `Rc<dyn Trait>`.
  `Iterator` can be implemented by structs only, and `IntoIterator` not at
  all: what `for` goes through is the library's, or an `Iterator` of yours.
  A trait's method is not a value: write `|s| s.volume()`, not
  `Solid::volume`. (A method of a built-in type is one under the type's name,
  `Result::is_ok` or `str::trim`. Under a trait's it can be called,
  `ToString::to_string(&n)` or `Iterator::sum(it)`, but not handed on:
  write `|n| n.to_string()`, and `|x| x.into()` for `Into::into`.)
  `f.debug_struct()` and the other `Formatter`
  builders are not there; `write!` is. The body of a method that a trait
  provides is checked as something generic is: for each type whose `impl`
  leaves the method as it is, and not at all in a trait that nothing
  implements.
- `#[derive]`: `PartialOrd`, `Ord`, `Default` and `Copy` do what they say.
  `{:?}`, `.clone()` and `==` work on every struct and enum, whether or not
  it derives `Debug`, `Clone` and `PartialEq`.
- **A few things are taken that rustc refuses.** What `collect()` makes, if
  nothing ever says, is a `Vec`: `let v = (1..3).collect();` compiles. A
  number that nothing gave a type to is turned `into()` whatever is wanted of
  it. `a.eq(b)` looks through any number of `&`s on `b`. A trait that asks
  arithmetic of its implementors, `trait Element: Add<Output = Self>`, is met
  by `bool`. `catch_unwind` takes any closure, whether or not it is
  `UnwindSafe`: `AssertUnwindSafe(f)` is `f`. (What a panic was raised with
  comes back as the `Box<dyn Any + Send>` that it is in Rust, but cannot be
  downcast.) And a function can have the name of something that a `use`
  brings in beside it: the name is then the function's.
- **The borrow checker refuses only what it is sure of.**
  [Moves are checked](#a-value-that-was-moved-is-gone), and so is mutability
  (`let` versus `let mut`, `&` versus `&mut`), and so is
  [what is lent](#what-is-lent-is-left-alone): that section says what is
  left out. Nothing at run time depends on any of it: a reference that
  outlived its variable would keep the value alive. Only
  [a `RefCell` counts its borrows](#a-refcell-counts-its-borrows) as the
  program runs.
- **Dropping stops short of iterators.** An iterator that owns what it gives
  out (`v.into_iter()`, `drain(..)`) and is left before its end does not drop
  the rest, though a `for` over a `Vec` does. An adaptor that throws items
  away (`filter`, `skip`, `step_by`, `count`, `last`, `nth`) does not drop
  them, nor does `into_keys` drop the values. A closure that owns something
  and is handed to a lazy adaptor such as `map` is never dropped.
- **And of a few other things.** An `impl Drop` for an enum that has a
  variant without fields is refused: such a variant is a Lisp keyword, which
  does not know what enum it belongs to. A closure that moves a field out
  from behind a `Box` takes the whole `Box`, and `let _ = x;` in a `move`
  closure still takes `x`. An `FnOnce` that is called as anything but a
  variable or a field, the result of another call for one, is dropped at the
  end of its statement or with its owner. A clone or a copy of a closure that
  owns nothing shares the variables it took by value with the original, which
  shows only if it changes them. A `map.entry(key)` that is never used does
  not drop its key. Variables of the `rust>` prompt are never dropped. And
  what was compiled before a crate had its first `Rc`, `impl Drop` or borrow
  of a `RefCell`, at the prompt or by an earlier `rust:rust`, drops nothing
  until it is compiled again. `mem::forget` and `ManuallyDrop` are not there.
- **[Macros](#a-macro-writes-rust-as-the-program-is-read) are called by
  name.** A macro is not an item here: a `use` of one is refused, and so is a
  path to one through a module, `util::helper!`. The paths that there are
  are `crate::name!`, for a macro that is exported, and the library's
  `std::name!`. The standard library's `env!`, `option_env!`, `include!`,
  `include_str!`, `include_bytes!` and `format_args!` are refused by name,
  and those that are known are read only where an expression is: `concat!` is
  no pattern here. There are no procedural macros: `#[derive]` knows the
  traits said above, and a macro that needs more than `macro_rules!` can be
  [written in Lisp](#from-lisp). What a macro matches as a fragment has to be
  Rust that clrust reads, so syntax that is missing here is missing in a
  call's arguments too, unless it is only passed on as `tt`. Where a call is
  wrong rustc sometimes reads on and says more, or says it of another token:
  clrust says the first thing that is wrong, in rustc's words where it has
  them. Where rustc lists what could have come at a place, `expected one of`
  and six tokens, clrust names one. Where what a macro wrote stops short,
  rustc says that the expansion `ends with an incomplete expression`: clrust
  says so where an expression or the path of a macro was cut short, and
  elsewhere says what it expected and that the expansion ended. Of a name
  where an item was to begin clrust has rustc's words. Of some other words
  there, `unsafe` or `default` before a name, a keyword in the wrong case,
  rustc has more to say than clrust's `expected an item`, and a macro that
  is called there by a longer path is refused as such a path is anywhere:
  so is one whose name a macro matched with types, or as a longer path.
  Among items, after a visibility that no item follows, rustc goes on to say
  that what comes next is no item, or is left unread: clrust says the
  visibility. What rustc says as it reads what a rule might match as an
  `item`, of a `pub` on a macro in it, is said by clrust only where that
  rule is the one that fits. Where statements are, a call in braces after a
  `pub` is an expression to rustc, and here the statement that it would be
  without the `pub`; and attributes in front of a `$reach:vis` that matched
  nothing are an item's here, where rustc takes an expression too. A
  pattern in which a repetition of nothing can be gone round without end
  keeps rustc matching until it is stopped: clrust refuses the call. `vec!`,
  `assert_eq!`, `dbg!` and `matches!` are `macro_rules!` macros in rustc's
  library, which say `no rules expected` of what they cannot take: here they
  say that an expression was expected. `$$` and `${...}` in what a rule
  writes, which rustc keeps for later, are tokens like any others here. What
  is wrong with the types of what a macro wrote is pointed at where rustc
  points, unless the macro is in another file or an earlier line of the
  prompt: then it is pointed at the call, or at the caller's token where
  rustc would point at a `$name` in the other file. Types that do not fit,
  or a move, at a token that two functions handed on to the same `$name` are
  one mistake here: rustc says it of each function, where it has anything
  more to show of each. An exported macro that another macro writes, or that
  is in the file of a `mod name;` which a macro writes, is known only below
  the call that writes it. The standard library's own macros count nothing
  towards the depth that
  `#![recursion_limit]` limits. A macro that is defined at the prompt sees
  the prompt's variables as they are when it is called. `rust:macroexpand`
  leaves the calls inside what it shows as they are, as Lisp's does, and the
  printer does not break a long line.
- **The other collections are simple inside.** A `VecDeque` and a
  `LinkedList` are vectors, as a `Vec` is: what is put at the front, or taken
  from it, moves everything behind it along by a place. A `BTreeMap` and a
  `BTreeSet` are a row kept in order: a key is found by halving the row, and
  one that goes in or comes out moves what is on the shorter side of it. So
  the answers are Rust's, and the order of everything that can be seen, but
  a queue of a million, or a map filled a key at a time in no order, costs
  more here than there. A `BinaryHeap` is a heap in a vector, as Rust's is.
  None of them asks that its keys have an `Ord`: a `BTreeMap<f64, u8>` and
  a `BinaryHeap<f64>` are accepted here. `map[key]` takes the key with or
  without its `&`, `BTreeMap::range` takes a range that is written out and
  no other, and `BinaryHeap::peek_mut` is not there.
- **No `async`**, and of `unsafe` Rust no raw pointers (so no `NonNull`), no
  unions and no functions of C's. A `use` of the standard library's brings in the
  functions, constants and types that are known here, under other names if it
  says so (`use std::fmt::Result as Written;`); one that names something
  there that is not known is accepted and ignored, where rustc would say that
  it names nothing.
- **[Modules](#a-module-is-a-package) stop at the crate, and at the function.**
  There is one crate: no `extern crate`, and a `use` of another crate's is an
  unresolved import. What a block declares, a function or a constant, a
  struct or a trait, is known in that block alone, as in Rust; Lisp knows it
  by its name and what it is declared in, `HALF#PORT`. A module is the one
  thing that a function declares which is kept in the module around the
  function: two functions that each declare a `mod` of one name are refused
  here unless the two are declared alike, where rustc tells them apart. A
  trait's methods can be called wherever a value has them, without the `use`
  of the trait that rustc asks for; so two traits that are declared in two
  blocks, and give one type a method of one name, are
  `multiple applicable items` here. A function that is typed at the `rust>`
  prompt can declare items in its body; a block that is typed there by
  itself, or in a `let`, cannot. `#[path]` is refused. The file of a module,
  opened in Emacs, is compiled as a program of its own: `C-c C-c` on the
  `mod name;` line of the file that declares it compiles it as the module
  that it is, from what is on disk. A `pub use ... as` another name, and a
  `pub use` of a module, give Lisp no new symbol and no new package: Rust
  code can use the new path, and Lisp uses the old one. `lisp!` and the
  names of an `extern "Lisp"` block are read in the crate's package, whatever
  module they are written in.
- **[Tests](#a-test-is-a-function-run-when-it-is-asked-for) are run one after
  another**, in the thread that asked for them, where Rust starts a thread
  for each: `--test-threads` is taken and ignored, and no other option of
  Rust's test runner is known but `--exact`, `--ignored` and
  `--include-ignored`; one that is not known ends the run with 101, as it
  does Rust's. There are no benchmarks and no tests in doc comments.
  A `#[should_panic]` or an `#[ignore]` that is written wrongly is not said
  to be. The report does not say where a panic was.
- The standard library is a subset: the common methods of integers, floats,
  `char`, `str`/`String`, slices/`Vec`, `Option`, `Result`, `Ordering`,
  iterators, `HashMap`, `HashSet`, `BTreeMap`, `BTreeSet`, `VecDeque`,
  `LinkedList`, `BinaryHeap`, `Reverse`, `Range`, `RangeInclusive`, `Rc`,
  `Weak`, `RefCell`, `Cell`, `PhantomData`, `Duration`, `Instant` and
  `SystemTime`; `swap`, `replace`, `take`, `drop`, `size_of`,
  `size_of_val` and `align_of` from `std::mem`; `black_box` and `spin_loop`
  from `std::hint`; `once`, `empty`, `repeat`, `repeat_n`,
  `repeat_with`, `from_fn`, `successors` and `zip` from `std::iter`;
  `catch_unwind` and `AssertUnwindSafe` from `std::panic`; `std::fs`,
  `std::path` and the readers and writers of `std::io`; `args`, `var`,
  `set_var`, `remove_var`, `current_dir` and `temp_dir` from `std::env`;
  [the threads, locks, channels and atomics](#a-thread-is-a-lisp-thread) of
  `std::thread` and `std::sync`; and
  [`std::process`](#a-command-is-started-by-run-program). A missing one is a
  compile error naming the method. `std::num::Wrapping` is not there: the
  numbers have `wrapping_add` and its kin.
- **A range is a value where it is kept, and only an iterator where it is
  gone through.** `let beds = 2..6;` is a `Range`, as it is in Rust: a
  struct with its `start` and `end`, that can be kept in a field or a `Vec`,
  compared, shown with `{:?}`, asked `contains`, `len` and `is_empty`, given
  as an index or to `drain`, and gone through, since it is an iterator
  besides. So is `1..=4`, a `RangeInclusive`. A range that is written where
  it is gone through (`for i in 0..n`, `(0..n).map(..)`, `zip(0..n)`, what a
  function hands back as an `impl Iterator`) is never made into a struct:
  it is counted through as it stands. What is left out: `a..`, `..b`, `..=b`
  and `..` are written where an index or a method wants them, `row[2..]` or
  `drain(..)`, and `a..` is an iterator, but they are not values with fields,
  and `RangeFrom`, `RangeTo`, `RangeToInclusive` and `RangeFull` are not
  types that can be named. And `len()` is there for a range of any integers,
  where rustc has it for the smaller ones alone.
- **Whether an iterator has a back, and knows its length, is found out as the
  program runs.** A range, the iterators of a `Vec`, `chars()`,
  `char_indices()`, `split()` and its kin, `lines()`, and what `map`,
  `filter`, `rev`, `enumerate`, `zip`, `chain`, `take`, `skip` and `step_by`
  make of those can be taken from the back: `rev()`, `next_back()`,
  `nth_back()`, `rfind()`, `rfold()`, `rposition()`. `len()` is there where
  the count is certain. Asked of an iterator that has no back (`from_fn`,
  `take_while`, a `HashMap`'s, one of the program's own) or does not know its
  length (a `filter`), these are a panic when the program runs, where rustc
  refuses to compile it. And `text.split(' ').enumerate().rev()`, which rustc
  refuses because a `Split` does not know its length, runs here.
- **The environment stops short of** `env::vars` and `env::var_os`. The
  `OsString` in a `VarError::NotUnicode`
  is the text that the bytes decode to, with U+FFFD where they are not UTF-8:
  an `OsString` is text here.
- `{:x?}`, `{:X?}` and `{:p}` are not there. Which characters `{:?}` shows by
  number, as it does `'\u{a0}'`, is asked of SBCL's Unicode tables. Those of
  SBCL 2.6.11 and rustc 1.100 give the same answer for every character; a
  character that is new to one of two other versions may be shown differently.
- **Files and streams stop short of** `Seek` (so of `seek`, `rewind` and
  `SeekFrom`), `try_clone`, `set_current_dir`, `LineWriter`, `Read::take` and
  `chain`, `io::sink` and `io::empty`, and a file's permissions and times. A
  program cannot implement `BufRead`: it implements `Read`, and wraps the
  reader in a `BufReader`. `Read` and `Write` can be implemented for structs
  only. A `File` cannot be put in another's place through a reference:
  `*file = File::open(..)?`, where `file` is a `&mut File`, is an error when
  it runs. `write!` gives a writer of your own its text in one piece, where
  Rust gives it part by part.
- **Nothing is held back in a buffer**, since a `BufWriter` is not flushed
  when it goes out of scope. It passes every write straight on, and a
  `BufReader` around a file, a Lisp stream or bytes reads nothing ahead:
  `{:?}` shows its buffer as `0/8192`, and `buffer()` and `capacity()` are
  not there.
  `BufWriter::into_inner` has nothing left to write, and gives a
  `Result<W, io::Error>`. A writer of the program's own gets the same bytes
  as under rustc, in other portions: `write!` hands it the whole text in one
  `write_all`, where rustc's makes a call for each piece of the format.
- `String::from_utf8_lossy` gives a `String`, not a `Cow<str>`.
- What the system's error numbers mean as `io::ErrorKind`s is checked against
  rustc on macOS, number by number. The table for Linux is written from the
  kernel's numbering, and has not been run.
- From Lisp, a `File` opened for both reading and writing has a trap that is
  SBCL's (2.6.11): straight after a read, the first `write-char`, `terpri` or
  `write-byte` on such an unbuffered stream is lost. `write-string` and
  `write-sequence` are not affected, and they are what Rust's own writes use.
- **`#[cfg]` is honoured where it is usually written:** on an item, a member
  of an impl or a trait, a field, a variant, a match arm, a field of a struct
  literal, and a statement or block. On a parameter, a type parameter, an
  element of an array or an argument of a call it is a syntax error.
  `#![cfg(...)]` at the top of a file is ignored. `rust:*cfg*` has the names
  listed [above](#cfg-is-answered-by-lisp) and no others: not
  `target_feature`, nor `target_has_atomic`.
- `f.to_int_unchecked()` on a number that does not fit is undefined in Rust.
  Here it gives what rustc's code gives on the same kind of machine. On ARM64
  the conformance run compares that with rustc. For x86-64 it is written from
  the definition of the instruction, and has not been run.
- A panic message has neither a `file:line:col` nor the number that rustc
  puts after the thread's name. The message text matches rustc's.
- **Where a program cannot be read, one mistake is said.** rustc often reads
  on past a mistake in a program's text and says the next one too. clrust
  stops at the first that is in the program's own text, and says it with
  what it had found wrong with macros and their calls before that, and with
  what it had said of a `pub` that stands where none is taken. Once a
  function has been read, the first thing that is wrong with its types or its
  names is said, for each function. What is moved or borrowed wrongly is all
  said. Where a file ends too soon clrust points at its end, and rustc at
  its last token. Brackets that do not match are a `mismatched closing
  delimiter` to rustc, which looks at them before anything else: here the
  bracket is one more token that was not expected.
- Redefining a struct with a different shape leaves old instances obsolete
  (the compiler warns), and its trait methods have to be compiled again, as
  its own methods do.
- An `:around` method on a struct's class does not reach the impls for
  types that are not structs: those are plain functions.
- A Rust function whose name is also a Common Lisp function, such as
  `fn describe`, takes over that name in the crate's package; the compiler
  warns, and `cl:describe` still reaches the original. In the package of a
  module it does the same, and nothing is said: Lisp is not read there.

Everything Lisp does to Rust values is unchecked: Lisp can put a string in a
`Vec<i32>`, and Rust will find out when it uses the element.

## Tests

```sh
tests/run.sh           # 338 checks
tests/run.sh --rustc   # first regenerate the expected output with rustc
tests/emacs.sh         # 63 checks through a real SLIME session, in batch
```

`tests/*.rs`, `tests/files/*.rs`, `examples/demo.rs`, `examples/solids.rs`,
`examples/ring.rs` and `examples/crew.rs` are valid Rust. Each is compiled by
rustc and by clrust, and the two must agree on standard output, exit status
and panic message. (A program in `tests/files/` has modules in files of
their own, in the directories beside it.) A `tests/NAME.args` holds the
arguments a program is run with, one to a line, and a `tests/NAME.stdin` what
it reads from standard input. Each
program runs in an empty directory of its own, so the files it makes are its
alone. The expected output was recorded on macOS: where it shows the system's
error numbers, another system's differ. The programs that start threads are
written so that what they print does not depend on which thread gets there
first.

Nothing is waited for without end: a program has two minutes, and so has the
transcript of the prompt; the checks that load a whole Lisp have five times
that. What is not over by then is stopped, with all that it started, and has
failed. `CLRUST_TEST_SECONDS=30 tests/run.sh` gives a program half a minute,
and `0` as long as it takes. (This needs perl. Where there is none, nothing
is timed.)

`tests/refuse/*.rs` are not valid Rust: each is full of mistakes that rustc
refuses, a function to a mistake. Its `.expected` file has what rustc says of
them, a line for each error: the error's number, the line and column it
points at, and its first line. clrust has to refuse the program with the same
list, twice: asked to expand it, when it reads the file as the prompt reads
its lines, and asked to run it. `--rustc` asks rustc for the list again. A
`.said` file beside it
has every word that clrust prints: the lines under each error are clrust's
own.

`tests/unit/*.rs` are programs with tests in them. `rustc --test` builds
each, and its `.expected` file has what that program says of its tests, once
for each line of a `.args` file: the names to look for, `--ignored` and the
like. `clrust test` has to say the same, and exit with the same status. Two
things are left out of the comparison: how long the tests took, and where a
panic was. `tests/unit/refuse/*.rs` are programs whose tests rustc will not
build, which `clrust test` has to refuse with the same errors.

`tests/interop.lisp`
covers what rustc cannot: calls in both directions, restarts, macros
written in Lisp and what Rust's own write, as Lisp and the editor ask for it,
redefinition, traits as generic functions, generics as Lisp sees them,
files, streams and hash tables shared between Lisp and Rust, what Lisp owns
and drops, durations and the environment, threads that Lisp starts and
threads that Rust starts, what is made once and what each thread has of its
own, where a child process's output goes, the packages of a program's
modules and what they export, a program in several files, tests run from
Lisp, the types that the generated Lisp declares its numbers to be, loops
that have to allocate nothing, the arithmetic of each integer type at its
edges, and what `rust:*cfg*` and `rust:*args*` decide.
`tests/repl.in` is a transcript of the prompt. `tests/compiled.lisp` is Rust
inside a Lisp file, which is compiled to a fasl in one Lisp and loaded into
another. `examples/crew.rs` is built into a standalone executable as well,
which has to print what it prints when it is run from its source, threads
and all. `conformance/test_run.py` checks the first scorer below: how it tells
that a program prints in no one order, and how it compares what such a program
printed. `conformance/test_algorithms.py` checks the second: which files it
takes, and how it sets what two test runners said against each other. Both
are run where there is a python3.

## Conformance

<!-- conformance -->Rust by Example: 253 of 257 programs run identically (98%)<!-- /conformance -->.

```sh
conformance/run.py          # score the whole book, rewrite conformance/README.md
conformance/run.py trait/   # run one part of it and show what went wrong
conformance/test_run.py     # check the scorer itself
```

Every Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example)
that rustc compiles into a repeatable program is run through clrust as well,
and passes if the output, exit status and panic message are the same.

Repeatable is what rustc shows it to be: each program is run eight times,
every other time from a copy of it that has another name and is somewhere
else. So a program that prints an address, a time, or where it is itself, is
not repeatable, and is left out. One
that prints the same things in another order each time counts as well, since
that order is no part of its answer: a program that goes over a `HashMap`
prints what is in it as it comes, and one that starts threads prints as they
get to it. Such a program passes when clrust prints the same lines in any
order. Where rustc's own runs differ inside a line too, in the order of the
items of a list, a set or a map, those may come in any order as well. A
program that starts threads is taken to be of this kind whatever its eight
runs did, since all of them alike would only be luck. The book has four,
and they pass.

[conformance/README.md](conformance/README.md) has the score by chapter, what
stops each failing program, and the history of the score. It also says how
many of the programs print nothing. Away from x86-64, as here, those include
the book's 16 programs of inline assembly: rustc leaves that code out, and so
does clrust. The line above is rewritten by the script. It needs rustc, git
and python3, and fetches the book into `build/` on its first run.

<!-- algorithms -->TheAlgorithms/Rust: the tests of 305 of 310 files run identically (98%)<!-- /algorithms -->.

```sh
conformance/algorithms.py            # run every file's tests, rewrite conformance/algorithms.md
conformance/algorithms.py sorting/   # run part of it and show what went wrong
conformance/test_algorithms.py       # check the scorer itself
```

Rust by Example is written to teach, a feature at a time.
[TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust) is not: it is a
collection of algorithms by many hands, each in a file of its own with its
unit tests in the same file, and none of it was written with clrust in mind.
A file counts when rustc compiles a copy of it on its own, with no crate but
the standard library; it has tests; and they report the same thing three
times running. That leaves out the files that need another file of the
repository, or another crate. A file passes when `clrust test` reports the
same of it: the same tests, each coming out as it did, the same words from
each one that fails, and the same exit status. The 310 files that count have
2197 tests between them.

[conformance/algorithms.md](conformance/algorithms.md) has the score by
directory, what stops each failing file, and the history of the score. It
began at 217: `BTreeMap`, `VecDeque` and the other collections, ranges that
are values, items that a block declares, and impls for references each came
of reading what stopped a file. What stops the last five is under
[What is missing](#what-is-missing): const generics, raw pointers and
`Wrapping`. The script needs rustc, git and python3, and fetches the
repository into `build/` on its first run.

## Layout

```
bin/clrust, bin/clrust-emacs    entry points
bench/                          nine programs to time, and run.py, which times them as rustc builds them and as clrust does
conformance/                    the scores: against Rust by Example, and against the tests of TheAlgorithms/Rust
src/lexer, parser, parse-expr   Rust source to s-expressions
src/macros, macroexpand         macro_rules!: matching a call, writing its tokens; and showing them as Rust
src/cfg                         what #[cfg] asks: rust:*cfg*, from Lisp's *features*
src/types, typeck, check-*      type inference and checking
src/modules                     what a path names from where it is written, who may name it, and the package of each module
src/traits                      traits, impls, trait objects, conversions
src/generics                    type parameters: a function, struct or impl for each set of types
src/builtins, builtins-*        the standard library's methods; files and std::io; HashMap; the other collections; ranges; Rc and RefCell; std::time; threads and std::sync; OnceLock and LazyLock; std::process
src/moves                       a value used after it was moved: what rustc refuses as E0382 and its kin
src/lifetimes                   what a signature says of lifetimes: what the value handed back can hold
src/borrows                     what is lent, and until when: what rustc refuses as E0502, E0597 and their kin; and what a thread may be given
src/drops                       when a value is dropped, and what a closure takes
src/codegen, gen-*              s-expressions to Lisp
src/runtime, rt-*               what compiled code calls at run time
src/driver, repl, cli, emacs    loading (and the files of modules), the prompt, the command line, SLIME's entry points
emacs/clrust.el, emacs/init.el  the minor mode, and the demo configuration
examples/                       demo.rs, live.rs, interop.rs, macros.lisp, solids.rs + solids.lisp, ring.rs, crew.rs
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
under its own licence (also MIT or Apache 2.0). Nor is TheAlgorithms/Rust,
which `conformance/algorithms.py` downloads there in the same way, and which
is under the MIT licence.

clrust is an independent project, not affiliated with or endorsed by the Rust
Project or the Rust Foundation. "Rust" appears here only to name the language
it compiles.
