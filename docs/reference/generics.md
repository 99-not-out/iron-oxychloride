# Generics are a function for each set of types

Two things are called generic here. A Lisp *generic function* picks a method
by the class of its argument when it is called: that is what a trait's method
becomes ([traits are generic functions](traits.md)). A Rust function with
type parameters is something else, one function for each set of types it is
used with, each compiled for its types. That is how rustc does it, too.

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
[what makes them fast](../performance.md). A struct or an enum with
type parameters is likewise a Lisp struct for each set of them, and an
`impl<T>` is an impl for each type it is used for. `examples/ring.rs` has one
of each.

| Rust | Lisp |
| --- | --- |
| `fn tally<T>`, used with `i32` | function `TALLY<I32>`; a `fn pair_up<A, B>` is `PAIR-UP<I32*STRING>` |
| `fn tally<T>`, called from Lisp | function `TALLY`, which calls the one for the types that it is given; so `RING.PUSH`, and `SINK.ACCEPT` |
| `struct Ring<T>`, used with `f64` | struct `RING<F64>`: `(make-ring<f64> ...)`, `ring<f64>-slots`, `ring<f64>-p` |
| `enum Slot<T>`, used with `u8` | type `SLOT<U8>`; the variant `Full` is the struct `SLOT<U8>-FULL` |
| `impl<T> Ring<T> { fn push }` | function `RING<F64>.PUSH` |
| a method with type parameters of its own, `fn map<U>` | function `RING<STRING>.MAP<USIZE>` |
| `impl<T: Into<f64>> Average for Ring<T>` | an impl for each `Ring` it is used for: a method of `AVERAGE.AVERAGE` on the class `RING<F64>`, another on `RING<U8>` |
| `impl<T: Display> Loud for T` | an impl for each type it is used for: `I32.LOUD.LOUD`, a method of `LOUD.LOUD` on a struct's class |
| a trait's method with type parameters, `fn accept<T>(&mut self, item: T)` | functions `LINES.SINK.ACCEPT<I32>`, one for each impl and type. It is no generic function, so it cannot be called on a `dyn Sink`, which Rust does not allow either |
| `struct Pairs<I: Iterator>`, used with `1..6` | struct `PAIRS<RANGE<I32>>`; with any iterator of the library's, by what it yields: `PAIRS<ITER<CHAR>>` |
| `struct Coil<T, const TURNS: usize>`, used with `char` and `3` | struct `COIL<CHAR*3>`; a `Hatch<true>` is `HATCH<TRUE>`: [values among the types](#values-among-the-types) |
| `rows: &[impl Display]`, or `at: impl ToSocketAddrs`, whose trait has an associated type that is not said | a type parameter that has no name, as in Rust: `SHOWN<I32>`. Not so the `impl Fn` and the `impl Iterator` of the next line |
| `out: impl Write`, whose trait leaves nothing open | no type parameter: one function, `REPORT`, that Lisp can hand anything of the trait |
| `F: Fn(i32) -> i32`, or `I: Iterator<Item = u32>` of a function | not a type parameter at all. To Lisp every closure is a function and every iterator an iterator, so `fn twice<F: Fn(i32) -> i32>` is the one function `TWICE` |

What follows from this:

- **Nothing is made until something uses it.** There is no `TALLY<CHAR>` until
  some Rust code uses `tally` with a `char`, or Lisp calls `TALLY` with one:
  `(tally #(#\a #\b) #\b)`. [What is generic](../lisp-interop.md#what-is-generic)
  has how the types are read off what Lisp hands over. `(rust:eval
  "tally::<char>")` names the function in Rust, which makes it as well, and
  returns it. `:env` at the prompt lists what has been made.
- **Each is a type of its own.** A `Ring<u8>` is not a `Ring<f64>` to Lisp
  either: `(ring<f64>.push (ring<u8>.new 2) 1d0)` is a type error.
- **Two types of one name do not share a name here.** What is made for a
  type is named by the type's short name, whatever module it is in:
  `TAG<BATCH>`. Where a second type of that name comes along, `loom::Batch`,
  the first keeps the short name and the second is written with its module,
  `TAG<LOOM.BATCH>`. A type of the library's that comes second to its name
  is written with `STD.`, and one of the crate's own root with `CRATE.`.
  Where there is nothing else to tell two apart by, the second has a number:
  `TAG<&I32~2>`.
- **Redefining remakes.** Compile `tally` again and every function made from
  it is compiled again, so its callers get the new definition, as they do
  with any other function.
- **Bounds are checked where it is used**, as in Rust, against
  [the one table of impls](traits.md#one-table-of-impls) that the library's
  are in as well. A `String` is not `Into<f64>`, so the `average` of a
  `Ring<String>`, in `examples/ring.rs`, is rustc's error at the call:

  ```
  error[E0599]: the method `average` exists for struct `Ring<String>`, but its trait bounds were not satisfied
    --> ring.rs:128:26
       |
   128 |     println!("{}", words.average());
       |                          ^ method cannot be called on `Ring<String>` due to unsatisfied trait bounds
       = note: the following trait bounds were not satisfied:
               `String: Into<f64>`
               which is required by `Ring<String>: Average`
  ```

## Values among the types

A const parameter, `const TURNS: usize`, stands for a value, and is a type
parameter in all else: what is made is made for each value it is used with.

```rust
#[derive(Debug, Clone, PartialEq)]
struct Coil<T, const TURNS: usize> {
    line: [T; TURNS],
    at: usize,
}

impl<T: Copy, const TURNS: usize> Coil<T, TURNS> {
    const LAST: usize = TURNS - 1;

    fn of(x: T) -> Self {
        Coil { line: [x; TURNS], at: 0 }
    }

    fn lay(&mut self, x: T) {
        self.line[self.at] = x;
        self.at = if self.at == Self::LAST { 0 } else { self.at + 1 };
    }
}

struct Hatch<const OPEN: bool>;

impl Hatch<false> {
    fn lift(self) -> Hatch<true> {
        Hatch
    }
}

impl<const OPEN: bool> Hatch<OPEN> {
    fn is_open(&self) -> bool {
        OPEN
    }
}

fn weight<const N: usize>(each: [u32; N]) -> u32 {
    each.iter().sum::<u32>() + N as u32
}

fn main() {
    let mut coil = Coil::<_, 3>::of('.');
    for c in "rope".chars() {
        coil.lay(c);
    }
    println!("{:?}", coil);
    println!("{} {}", Coil::<u8, 16>::LAST, Hatch::<false>.lift().is_open());
    println!("{} {}", weight([5, 6]), weight::<{ 2 + 1 }>([1, 1, 1]));
}
```

```
Coil { line: ['e', 'o', 'p'], at: 1 }
15 true
13 6
```

To Lisp these are the structs `COIL<CHAR*3>`, `HATCH<FALSE>` and
`HATCH<TRUE>`, the functions `WEIGHT<2>` and `WEIGHT<3>`, and the constants
`+COIL<CHAR*3>.LAST+` and `+COIL<U8*16>.LAST+`: a constant of a generic impl
is one for each set of types that it is asked of. A `Hatch<true>` has no
`lift`. In what is made, the parameter is the value itself, so `Coil::of` for
three turns of `char` is

```lisp
(defun coil<char*3>.of (x)
  "fn Coil<char, 3>::of(x: char) -> Coil<char, 3>"
  (declare (type character x))
  (%make-coil<char*3> (array-repeat x 3) 0))
```

Lisp asks for one more as it does for a type: `(rust:eval "weight::<9>")`.

The value is an integer, a `bool` or a `char`, as in Rust. It is found from
the arguments where they say it, may have a default, `struct Rack<const N:
usize = 4>`, and may be left open with `_`. Written out it is a literal, a
constant, or an expression in braces of what can be
[worked out while the types are read](../known-gaps.md#generics-and-traits).
Two sizes that ought to be one are found when the program is compiled:

```rust
struct Grid<const W: usize, const H: usize>([[i32; W]; H]);

impl<const W: usize, const H: usize> Grid<W, H> {
    fn beside<const X: usize>(&self, other: &Grid<X, H>) -> usize {
        W + other.0[0].len()
    }
}

fn main() {
    let wide = Grid([[0; 4]; 2]);
    let tall = Grid([[0; 2]; 3]);
    println!("{}", wide.beside(&wide));
    println!("{}", wide.beside(&tall));
}
```

```
error: mismatched types: expected `&Grid<2, 2>`, found `&Grid<2, 3>`
  --> grid.rs:13:32
    |
 13 |     println!("{}", wide.beside(&tall));
    |                                ^
```

As in Rust, a length may be `N` and may not be `N + 1`: `generic parameters
may not be used in const operations`.
[Why it is built this way](../adr/0028-a-const-parameter-is-a-type-parameter-that-stands-for-a-value.md)
is written down.

## Over any iterator

Every iterator of the library's is of one type here, `Iter` of what it yields,
where Rust has a type for each adaptor. So a function that takes an
`I: Iterator` is one function, whatever it is handed. A struct, an impl or a
trait that has such a parameter is made for each type it is used with, as with
any other parameter, and may name what the iterator yields:

```rust
struct Pairs<I: Iterator> {
    from: I,
    held: Option<I::Item>,
}

impl<I: Iterator> Pairs<I> {
    fn of(from: I) -> Pairs<I> {
        Pairs { from, held: None }
    }
}

impl<I: Iterator> Iterator for Pairs<I> {
    type Item = (I::Item, I::Item);

    fn next(&mut self) -> Option<Self::Item> {
        self.held = self.from.next();
        Some((self.held.take()?, self.from.next()?))
    }
}

fn longest<I: Iterator<Item = u32>>(depths: I) -> u32 {
    depths.max().unwrap_or(0)
}

fn main() {
    println!("{:?}", Pairs::of(1..6).collect::<Vec<_>>());
    println!("{:?}", Pairs::of("tide".chars()).collect::<Vec<_>>());
    println!("{:?}", Pairs::of(Pairs::of(0u8..8)).next());
    println!("{} {}", longest(2..9), longest([4, 7, 1].into_iter()));
}
```

```
[(1, 2), (3, 4)]
[('t', 'i'), ('d', 'e')]
Some(((0, 1), (2, 3)))
8 7
```

To Lisp these are the structs `PAIRS<RANGE<I32>>`, `PAIRS<ITER<CHAR>>` and
`PAIRS<PAIRS<RANGE<U8>>>`, and the one function `LONGEST`.
[Why the two differ](../adr/0027-a-type-over-an-iterator-is-made-for-that-iterator.md)
is written down.

What is asked of the items may stand where the trait is named, as a bound or as
an `impl` of its own:

```rust
use std::fmt::Display;

fn listed(items: impl IntoIterator<Item: Display>) -> String {
    items.into_iter().map(|item| format!("[{item}]")).collect()
}

fn doubled(upto: u32) -> impl Iterator<Item = impl Display> {
    (1..=upto).map(|n| n * 2)
}

fn main() {
    println!("{} {}", listed(["fore", "aft"]), listed(doubled(3)));
}
```

```
[fore][aft] [2][4][6]
```

A `&mut` to an iterator is an iterator, as in Rust: what is handed one takes from
the front, and leaves the rest to whoever lent it.

```rust
fn first_word(letters: impl Iterator<Item = char>) -> String {
    letters.take_while(|c| *c != ' ').collect()
}

fn main() {
    let mut letters = "fair winds ahead".chars();
    println!("{}", first_word(&mut letters));
    println!("{}", first_word(&mut letters));
    println!("{}", letters.as_str());
}
```

```
fair
winds
ahead
```

To Lisp the `&mut letters` is `letters`: an iterator keeps its place itself.

## The body is checked where it is written

A generic body is checked twice. Where it is declared, it is checked as it is
written: a type parameter stands for itself, and all that is known of it is
its bounds. And each function that is made from it is checked again, with its
types, which is where the Lisp above gets its declarations from.

The first check decides what the body calls. A bound says which trait a
method is of, and that is the one that every instance calls, whatever the
type it is made for has of the same name:

```rust
trait Area {
    fn area(&self) -> i32;
}

struct Plot(i32);

impl Plot {
    fn area(&self) -> i32 {
        -self.0
    }
}

impl Area for Plot {
    fn area(&self) -> i32 {
        self.0 * self.0
    }
}

fn measured<T: Area>(plot: &T) -> i32 {
    plot.area()
}

fn main() {
    let plot = Plot(3);
    println!("{} {}", plot.area(), measured(&plot));
}
```

```
-3 9
```

`plot.area()` in `main` is of a `Plot`, whose own `area` comes first. In
`measured` it is of a `T`, and all that a `T` has is what `Area` gives it. So
it is with a function `T::new()`, a constant `T::LIMIT` and an operator; and a
number that is handed to `T::from`, or converted with `.into()` where a `T`
is wanted, is of the type that the bound names, a `u8` under `T: From<u8>`.

A bound may stand wherever Rust has one, and the first check knows what each
promises: on an associated type where the trait declares it, on a parameter
of a trait, and in a `where`, about a type that has no parameter in it or
about a reference to one. The clauses of a `where` may come in any order.

```rust
use std::fmt::Debug;
use std::ops::Add;

trait Shelf {
    type Item: Debug;
    fn first(&self) -> Self::Item;
}

struct Spices(Vec<&'static str>);

impl Shelf for Spices {
    type Item = &'static str;
    fn first(&self) -> &'static str {
        self.0[0]
    }
}

fn labelled<S: Shelf>(shelf: &S) -> String {
    format!("{:?}", shelf.first())
}

fn widened<T>(small: T) -> u64
where
    u64: From<T>,
{
    u64::from(small) + 1
}

fn doubled<'a, T>(x: &'a T) -> T
where
    &'a T: Add<&'a T, Output = T>,
{
    x + x
}

fn main() {
    println!("{}", labelled(&Spices(vec!["mace", "clove"])));
    println!("{} {}", widened(7u8), widened(true));
    println!("{} {}", doubled(&21), doubled(&1.25));
}
```

```
"mace"
8 2
42 2.5
```

Every `S::Item` is `Debug` because `Shelf` says so of its `Item`, and an impl
is held to it: `type Item = Sealed;`, for a `Sealed` that is not `Debug`, is
refused where it is written.

```
error[E0277]: `Sealed` doesn't implement `Debug`
  --> shelf2.rs:13:17
    |
 13 |     type Item = Sealed;
    |                 ^ the trait `Debug` is not implemented for `Sealed`
```

In `widened`, `u64: From<T>` is asked of what is handed over, and says in the
body what `u64::from` takes. In `doubled`, `x + x` is the `Add` of two
references, which is what the `where` promises and no more. Where a type has
several impls of one trait, the arguments of the bound say which is meant: a
`T: Into<u64>` is turned `into()` a `u64` and nothing else.

A method may ask more of its type's parameters than its impl does, in a
`where` of its own. Called on a type that has not got it, that is a bound
which is not met (E0277); a bound of the impl that is not met leaves the
method not there for the type (E0599), as rustc has both.

```rust
use std::fmt::Display;

struct Opaque;

struct Crate<T>(T);

impl<T> Crate<T> {
    fn listed(&self) -> String
    where
        T: Display,
    {
        format!("[{}]", self.0)
    }
}

fn main() {
    println!("{}", Crate(3).listed());
    println!("{}", Crate(Opaque).listed());
}
```

```
error[E0277]: `Opaque` doesn't implement `std::fmt::Display`
  --> crate.rs:18:34
    |
 18 |     println!("{}", Crate(Opaque).listed());
    |                                  ^ the trait `std::fmt::Display` is not implemented for `Opaque`
```

And the first check refuses what no bound promises, where it is written and
whether or not anything calls it, as rustc does:

```rust
fn longest<T>(a: T, b: T) -> T {
    if a.len() > b.len() { a } else { b }
}

fn main() {
    println!("nothing calls it");
}
```

```
error[E0599]: no method named `len` found for type parameter `T` in the current scope
  --> longest.rs:2:10
   |
 2 |     if a.len() > b.len() { a } else { b }
   |          ^ method not found in `T`

error[E0599]: no method named `len` found for type parameter `T` in the current scope
  --> longest.rs:2:20
   |
 2 |     if a.len() > b.len() { a } else { b }
   |                    ^ method not found in `T`
```

What is left to the second check is what is so for one set of types and not
for another. Whether a value may be used after it was handed over is one: an
`i32` may, a `String` may not, and the error says which function it was
found in.

```rust
fn twice<T>(x: T) -> (T, T) {
    (x, x)
}

fn main() {
    println!("{:?}", twice(3));
    println!("{:?}", twice(String::from("a")));
}
```

```
error[E0382]: use of moved value: `x`
  (in `twice::<String>`: something generic is compiled for each set of types it is used with; this one is used at twice.rs:7:27)
  --> twice.rs:2:9
   |
 2 |     (x, x)
   |         ^ value used here after move
   |      - value moved here
   = note: move occurs because `x` has type `String`, which does not implement the `Copy` trait
```

rustc refuses `twice` where it is written, since a `T` is not known to be
`Copy`. Here the program runs if the second line of `main` is taken out, and
prints `(3, 3)`: that is [a known gap](../known-gaps.md#generics-and-traits).
[Why it is built this way](../adr/0023-what-a-generic-body-calls-is-decided-by-its-bounds.md)
has the rest.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
