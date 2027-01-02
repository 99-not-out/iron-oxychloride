# Traits are generic functions

A trait becomes a generic function of the Common Lisp Object System for each
of its methods, and an `impl` for a struct becomes methods on the struct's
class. So a Lisp class can implement a Rust trait, and Rust takes an
instance of it wherever it takes a `&dyn`.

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
| `impl IntoIterator for Convoy`, and for `&Convoy` | functions `CONVOY.INTO-ITERATOR.INTO-ITER` and `&CONVOY.INTO-ITERATOR.INTO-ITER`, which a `for` loop calls |

An object of Lisp's that does not implement the trait gets CLOS's own error,
"There is no applicable method for the generic function", when Rust or Lisp
calls the method. A value of Rust's is another matter. `SOLID.VOLUME` has the
methods that some Rust needed, and where Lisp calls it with an `f64`, or with a
struct whose `impl<T> Solid for Crate<T>` nobody has used yet, the compiler is
asked for the function: see
[what is generic](../lisp-interop.md#what-is-generic).

## One table of impls

Whether a type implements a trait has one answer, and one table gives it.
The table holds the impls that a program writes, those that a `#[derive]`
writes, and those that the library has for its own types. The library's are
declared in Rust, in `src/library/std.rs` and the files under
`src/library/std/`, as a program would write them:

```rust
impl<T: Clone> Clone for Vec<T> {}
impl<T: ?Sized + Display> ToString for T {}
impl<K: Eq + Hash, V> Extend<(K, V)> for HashMap<K, V> {}
```

Such an impl has no functions in it: what `clone` does to a `Vec` is the
compiler's to write. What it says is that there is an impl, and for which
types. A `#[derive(Clone)]` on a `struct Pair<T>` says the same of a `Pair`,
with the bound that rustc's derive gives it, `impl<T: Clone> Clone for
Pair<T>`. `Debug`, `Clone`, `Copy`, `PartialEq`, `Eq`, `PartialOrd`, `Ord`,
`Hash` and `Default` are derived, and a type that derives none of them has
none of them: of a `Skiff` that is to be cloned, clrust says what rustc
says, ``no method named `clone` found for struct `Skiff` in the current
scope`` (E0599).

A bound, an associated type such as `T::Output`, a conversion, an operator,
`{}` and `{:?}`, and the search for a method all ask this table. Where it has
no impl, the program is refused with rustc's error, at rustc's place:

```rust
fn deepest<T: Ord>(soundings: &[T]) -> Option<&T> {
    soundings.iter().max()
}

fn main() {
    println!("{:?}", deepest(&[4, 9, 2]));
    println!("{:?}", deepest(&[4.5, 9.0]));
}
```

```
$ bin/clrust deepest.rs
error[E0277]: the trait bound `{float}: Ord` is not satisfied
  --> deepest.rs:7:30
   |
 7 |     println!("{:?}", deepest(&[4.5, 9.0]));
   |                              ^ the trait `Ord` is not implemented for `{float}`
```

[A check of the suite](../contributing.md#the-test-suite) asks the compiler
about every pair of a type and a bound of the library's that rustc was asked
about, some 120,000 of them, and the two have to agree, but for the few
that the check lists, each with its reason. [Known gaps](../known-gaps.md#generics-and-traits) says
what is outside the table: closures, much of what is asked of an iterator,
`Sized`, and `Send` and `Sync`.

## Comparing, hashing and cloning

`PartialEq`, `PartialOrd`, `Ord`, `Hash` and `Clone` of a type are each a
Lisp function that is made for the type: the one that the program wrote in
its impl, or the one that a `#[derive]` writes, field by field.

```rust
use std::cmp::Ordering;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Tide { Low, High }

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Alarm { High, Low }

// The watches of a night: the latest comes first in the log.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Watch { First, Middle, Morning }

impl PartialOrd for Watch {
    fn partial_cmp(&self, other: &Watch) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Watch {
    fn cmp(&self, other: &Watch) -> Ordering {
        (*other as u8).cmp(&(*self as u8))
    }
}

#[derive(Debug, Clone, PartialEq, PartialOrd)]
struct Sounding {
    fathoms: f32,
    at: Tide,
}

fn main() {
    let mut tides = vec![Tide::High, Tide::Low];
    let mut alarms = vec![Alarm::Low, Alarm::High];
    tides.sort();
    alarms.sort();
    println!("{:?} {:?}", tides, alarms);

    let mut log = vec![Watch::First, Watch::Morning, Watch::Middle];
    log.sort();
    println!("{:?} {:?}", log, log.iter().max());

    let ebb = Sounding { fathoms: 4.5, at: Tide::Low };
    let flood = Sounding { fathoms: 4.5, at: Tide::High };
    println!("{} {:?} {}", ebb == flood, ebb.partial_cmp(&flood), Some(&ebb) < Some(&flood));
    println!("{}", vec![ebb.clone()].contains(&ebb));
}
```

```
[Low, High] [High, Low]
[Morning, Middle, First] Some(First)
false Some(Less) true
true
```

A `Low` is the keyword `:LOW` in both enums, and a keyword cannot say which
enum it is of. The compiler can, at each place: `tides.sort()` is handed
`TIDE.ORD.CMP` and `alarms.sort()` is handed `ALARM.ORD.CMP`, and
`log.iter().max()` the `cmp` that the program wrote. What the derives of
`Sounding` write, as `clrust expand` shows them, asks each field by the
function of the field's type:

```lisp
(defun sounding.partial-eq.eq (a b)
  (declare (ignorable a b))
  (with-rust-floats
    (and (= (sounding-fathoms a) (sounding-fathoms b))
         (eq (sounding-at a) (sounding-at b)))))
(defun sounding.partial-ord.partial-cmp (a b)
  (declare (ignorable a b))
  (option-of
   (ordering-chain (float-ordering (sounding-fathoms a) (sounding-fathoms b))
                   (tide.ord.cmp (sounding-at a) (sounding-at b)))))
(defun sounding.clone.clone (self)
  (declare (ignorable self))
  (%make-sounding (sounding-fathoms self) (sounding-at self)))
```

| Rust | Lisp |
| --- | --- |
| `PartialEq` of `Sounding`, derived or by hand | function `SOUNDING.PARTIAL-EQ.EQ`, which `a == b` and `a != b` call |
| `PartialOrd`, `Ord` | `SOUNDING.PARTIAL-ORD.PARTIAL-CMP`, `WATCH.ORD.CMP`, which give an `Option<Ordering>` and an `Ordering`; `<` and the other three call the first |
| `Hash` | `BERTH.HASH.HASH`, of a value and the hasher that it feeds; see [hashing](hashmap.md#hashing) |
| `Clone` | `SOUNDING.CLONE.CLONE` |
| `Some(a) == Some(b)`, `(a, 1) < (b, 1)`, two `Vec<Sounding>` | put together where they are compared, out of the function of what is inside |
| `sort`, `dedup`, `contains`, `binary_search`, `max`, `min` | functions of the library's, handed the function of the type |
| a `HashMap`, a `HashSet`, a `BTreeMap`, a `BTreeSet` | made with the functions of the type of their keys, which they keep |

A type that has nothing of a program's in it, a `Vec<u8>` or an
`Option<(String, u32)>`, is compared, ordered and cloned by functions of the
runtime that look at the value, and a map finds such keys by the value:
nothing of what is inside could have said otherwise. Those functions are
also what Lisp has, which knows no types;
[known gaps](../known-gaps.md#from-lisp) says where they and the functions
of a type part.

A comparison goes by the impl that the table has for the two types, and they
need not be one type. A program may write one for a type of the library's,
with a type of its own on the right, and what a `Vec`, an array or a slice
holds is compared by it as well, as in Rust's library. An impl may also write
again the `ne` that `PartialEq` provides, or the `lt`, `le`, `gt` and `ge` of
`PartialOrd`, and the operator calls what it wrote:

```rust
use std::cmp::Ordering;

#[derive(Debug, Clone, Copy)]
struct Feet(u32);

impl PartialEq<Feet> for u32 {
    fn eq(&self, other: &Feet) -> bool {
        *self == other.0
    }
}

impl PartialOrd<Feet> for u32 {
    fn partial_cmp(&self, other: &Feet) -> Option<Ordering> {
        self.partial_cmp(&other.0)
    }
}

impl PartialEq for Feet {
    fn eq(&self, other: &Feet) -> bool {
        self.0 == other.0
    }

    fn ne(&self, other: &Feet) -> bool {
        println!("  (ne of {} and {})", self.0, other.0);
        self.0 != other.0
    }
}

fn main() {
    let marks = vec![3u32, 6];
    println!("{} {}", 3 == Feet(3), 7 < Feet(6));
    println!("{}", marks == vec![Feet(3), Feet(6)]);
    println!("{}", Feet(1) != Feet(2));
}
```

```
true false
true
  (ne of 1 and 2)
true
```

Two rows of things that have no impl between them are not compared. Of
`short == long`, a `Vec<u8>` and a `Vec<i64>`, clrust says what rustc says,
at the operator:

```
error[E0277]: can't compare `u8` with `i64`
  --> unlike.rs:4:26
   |
 4 |     println!("{}", short == long);
   |                          ^ no implementation for `u8 == i64`
   = note: required for `Vec<u8>` to implement `PartialEq<Vec<i64>>`
```

[Known gaps](../known-gaps.md#generics-and-traits) says where comparing
parts from rustc's: which method is asked of what a row holds.

## What a program can implement

The standard library's traits that a program can implement are `Display`,
`Debug`, `Clone`, `Copy`, `Default`, `PartialEq`, `Eq`, `PartialOrd`, `Ord`,
`Hash`, the operators (`Add` to `Shr`, `Neg`, `Not`, `AddAssign` and the rest,
`Index`, `IndexMut`), `From`, `Into`, `TryFrom`, `FromStr`, `ToString`,
`AsRef`, `AsMut`, `Borrow`, `BorrowMut`, `ToOwned`, `Deref`, `DerefMut`,
`Iterator`, `DoubleEndedIterator`, `ExactSizeIterator`, `IntoIterator`,
`FromIterator`, `Extend`, `Sum`, `Product`, `Error`, `RangeBounds`,
`fmt::Write`, the `Read`, `BufRead`, `Write` and `Seek` of `std::io`, `Drop`,
and the traits behind `{:x}`, `{:X}`, `{:b}`, `{:o}`, `{:e}` and `{:E}`. An impl of the
program's is found wherever the library's own would be: by a bound, and by
what the library calls it for, so that `.sum()` makes a `Load` where there is
an `impl Sum for Load`, and `.extend(..)` and `.collect()` go to the program's
`Extend` and `FromIterator`, and [through a `Deref`](#a-deref-of-the-programs)
whatever the type has not itself. With
`Error` come `Box<dyn Error>`, `?` converting an error through `From`, and
`source()`, and [asking an error what it
is](files-and-streams.md#what-an-error-was-made-of). Printed with `~A`, a boxed
error is its message.

A closure is made into a trait object wherever one is asked for: a `Box<dyn
Fn(u8) -> u8>`, a `&dyn Fn(u8) -> u8`, a `&mut dyn FnMut()`, an `Rc<dyn Fn(u8)
-> u8>` and a `Box<dyn FnOnce() -> String>` are each the Lisp function that
the closure is. One that is in a `Box` or behind a reference is a closure
again where a function takes an `impl Fn(u8) -> u8`. A `&mut Box<dyn Solid>`
is a place that holds one, so that `*solid = Box::new(Cube { side: 2.0 });`
puts another there.

A trait of the program's can be implemented for a `&T`, for a `&mut T` and for
closures, `impl<F: FnMut(u32) -> u32> Hand for F`, as well as for a type by its
name. And what an `Rc`, an `Arc` or a `Weak` counts can be a trait object:

```rust
use std::cell::RefCell;
use std::rc::Rc;

trait Hand {
    fn haul(&mut self, fathoms: u32) -> u32;
}

struct Winch {
    out: u32,
}

impl Hand for Winch {
    fn haul(&mut self, fathoms: u32) -> u32 {
        self.out = self.out.saturating_sub(fathoms);
        self.out
    }
}

// whatever is called with a number and gives one is a hand
impl<F: FnMut(u32) -> u32> Hand for F {
    fn haul(&mut self, fathoms: u32) -> u32 {
        self(fathoms)
    }
}

fn twice(mut hand: impl Hand, fathoms: u32) -> u32 {
    hand.haul(fathoms);
    hand.haul(fathoms)
}

trait Lamp {
    fn colour(&self) -> String;
}

impl Lamp for char {
    fn colour(&self) -> String {
        format!("{self} light")
    }
}

fn main() {
    let shared: Rc<RefCell<dyn Hand>> = Rc::new(RefCell::new(Winch { out: 30 }));
    let same = Rc::clone(&shared);
    same.borrow_mut().haul(12);
    println!("{} {}", shared.borrow_mut().haul(3), Rc::strong_count(&shared));

    let mut total = 0;
    println!("{}", twice(|fathoms| { total += fathoms; total }, 5));

    let lamps: Vec<Rc<dyn Lamp>> = vec![Rc::new('G'), Rc::new('R')];
    println!("{} {}", lamps[0].colour(), Rc::clone(&lamps[1]).colour());
}
```

```
15 2
10
G light R light
```

An `Rc<dyn Hand>` is another owner of the same cell, so the count is one count
however an owner sees what is in it. What is there is seen as the trait object
that it would be in a `Box`: a struct is one as it stands, and a number or a
`char` is put in an object that knows its type.

Of the library's own traits, the operators, the comparisons, `Default` and
`IntoIterator` can be implemented for a `&T` of the program's. And a trait with no functions
in it, which only says something of a type, can be implemented for the type of
one of the library's iterators:

```rust
/// Nothing is left to do when one of these is thrown away.
trait Trivial {}

impl<T> Trivial for std::slice::Iter<'_, T> {}
impl Trivial for u32 {}

fn kept<T: Trivial>(thing: T) -> std::mem::ManuallyDrop<T> {
    std::mem::ManuallyDrop::new(thing)
}

fn main() {
    println!("{} {:?}", *kept(7), kept([1, 2].iter()).next());
}
```

```
7 Some(1)
```

Every iterator of the library's is [of one type
here](generics.md#over-any-iterator), so all of them are `Trivial` then, where
rustc holds to the one that was named.

A `fmt` of the program's is handed a `Formatter` that has what Rust's has: the
width, the precision and the flags that were asked for, `pad` and
`pad_integral`, and the builders that lay out a struct, a tuple, a list, a set
or a map for `{:?}` and `{:#?}`. One `fmt` can hand its formatter to another,
and then what was asked of the first is asked of the second:

```rust
use std::fmt::{self, Write};

struct Signal {
    hoist: u16,
    flags: Vec<char>,
}

impl fmt::Debug for Signal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Signal").field("flags", &self.flags.len()).finish_non_exhaustive()
    }
}

impl fmt::Display for Signal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        for flag in &self.flags {
            f.write_char(*flag)?;
        }
        if f.alternate() { write!(f, " at {}", self.hoist) } else { Ok(()) }
    }
}

impl fmt::LowerHex for Signal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::LowerHex::fmt(&self.hoist, f)
    }
}

fn main() {
    let signal = Signal { hoist: 171, flags: vec!['N', 'C'] };
    println!("{signal} {signal:#} {signal:?} {signal:#06x}");
    println!("{signal:#?}");
}
```

```
NC NC at 171 Signal { flags: 2, .. } 0x00ab
Signal {
    flags: 2,
    ..
}
```

## Objects of a trait that is given types

The type of a trait object holds what its trait is given: the type arguments
of a `dyn Listener<Knock>`, and the associated types of a `dyn Source<Item =
u8>`. What can be done with such an object is what a bound by the same words
promises, so it has the methods of the traits above it as well, with their
types filled in.

```rust
use std::fmt;

#[derive(Debug)]
enum Knock {
    Front,
    Back(u8),
}

trait Listener<E> {
    fn hear(&mut self, event: &E) -> bool;
}

struct Porch {
    heard: u32,
}

impl Listener<Knock> for Porch {
    fn hear(&mut self, _: &Knock) -> bool {
        self.heard += 1;
        self.heard < 3
    }
}

// whatever is called with an event is a listener
impl<E, F: FnMut(&E) -> bool> Listener<E> for F {
    fn hear(&mut self, event: &E) -> bool {
        self(event)
    }
}

// the type of the object has functions of its own, and impls
impl dyn Listener<Knock> {
    fn hear_all(&mut self, events: &[Knock]) -> usize {
        events.iter().filter(|event| self.hear(event)).count()
    }
}

impl fmt::Display for dyn Listener<Knock> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("someone at home")
    }
}

fn tell(all: &mut [Box<dyn Listener<Knock>>], event: Knock) -> usize {
    all.iter_mut()
        .filter_map(|one| one.hear(&event).then_some(()))
        .count()
}

fn main() {
    let mut all: Vec<Box<dyn Listener<Knock>>> = vec![
        Box::new(Porch { heard: 0 }),
        Box::new(|knock: &Knock| matches!(knock, Knock::Back(times) if *times > 1)),
    ];
    println!(
        "{} {}",
        tell(&mut all, Knock::Front),
        tell(&mut all, Knock::Back(2))
    );
    let times = all[0].hear_all(&[Knock::Front, Knock::Front]);
    println!("{} heard {}", all[0], times);
}
```

```
1 2
someone at home heard 0
```

Lisp chooses a method by the class of a value, and `Porch` could be a listener
to other things too. So a trait with type parameters is a generic function for
each set of types that an object names, `LISTENER<KNOCK>.HEAR`. A trait that
has associated types only keeps its one, `SOURCE.PULL`. A Lisp class joins by
a method on it, and is then a `dyn Listener<Knock>`:

```lisp
(defclass dog () ((barks :initform 0 :accessor barks)))
(defmethod listener<knock>.hear ((self dog) event)
  (format t "woof at ~A~%" event)
  (< (incf (barks self)) 3))

(let ((dog (make-instance 'dog)))
  (tell (vector dog dog) :front))
;; woof at FRONT
;; woof at FRONT
;; => 2
```

A struct of the program's gets its method where some Rust makes one an object,
and it calls the function that the impl is compiled to,
`PORCH.LISTENER<KNOCK>.HEAR`. That is the function to call from Lisp with a
`Porch` that no Rust has made an object of.

### An object that is an iterator

An object of a trait that has `Iterator` above it is an iterator too, and can
be asked for the next, adapted and gone through. One of a trait above which
there is `fmt::Write` or `io::Write` can be written to, by `write!` as well:

```rust
trait Queue: Iterator<Item = String> {
    fn left(&self) -> usize;
}

struct Tugs(Vec<&'static str>);

impl Iterator for Tugs {
    type Item = String;
    fn next(&mut self) -> Option<String> {
        self.0.pop().map(String::from)
    }
}

impl Queue for Tugs {
    fn left(&self) -> usize {
        self.0.len()
    }
}

fn main() {
    let mut queue: Box<dyn Queue> = Box::new(Tugs(vec!["Ada", "Bee", "Cob"]));
    println!("{:?}, and {} more", queue.next(), queue.left());
    for (place, tug) in queue.enumerate() {
        println!("{place} {tug}");
    }
}
```

```
Some("Cob"), and 2 more
0 Bee
1 Ada
```

### What an object's type implements

`dyn Listener<Knock>` is a type, and can have impls as another has: functions
of its own, as `hear_all` above, and traits. They are plain functions,
`DYN<LISTENER<KNOCK>>.HEAR-ALL` and `DYN<LISTENER<KNOCK>>.DISPLAY.FMT`. An impl
for the object's type comes before what is in the object: `{}` prints
`someone at home`, whatever the listener is. What the trait asks of whatever
implements it, `trait Shape: Display`, the object has already, and an impl of
that is rustc's E0371.

### What `impl Trait` gives back

A function that returns an `impl Reader<u32>` returns a value of one type that
its callers are not told. Here it is a trait object while it runs, and has all
that the trait has, methods that take type parameters or a `Self` among them:

```rust
trait Reader<T> {
    fn read(&self, text: &str) -> Option<T>;

    fn map<U>(self, make: impl Fn(T) -> U) -> impl Reader<U>
    where
        Self: Sized,
    {
        move |text: &str| self.read(text).map(&make)
    }
}

impl<T, F: Fn(&str) -> Option<T>> Reader<T> for F {
    fn read(&self, text: &str) -> Option<T> {
        self(text)
    }
}

fn number() -> impl Reader<u32> {
    |text: &str| text.trim().parse().ok()
}

fn main() {
    let price = number()
        .map(|n| n * 120)
        .map(|pence| format!("{}.{:02}", pence / 100, pence % 100));
    println!("{:?} {:?}", price.read(" 7 "), price.read("seven"));
}
```

```
Some("8.40") None
```

So a function can be compiled again at the prompt with another type behind the
same `impl Reader<u32>`, and its callers go on.
[The gaps](../known-gaps.md) say what is not there: what only the hidden type
knows, such as a constant of it.

## A Deref of the program's

A type that has an `impl Deref` lends what it is made of. A `*`, a method, a
field, an index and a `&` that is wanted of something else all go through it,
as they go through a `Box` or an `Rc`:

```rust
use std::cell::Cell;
use std::ops::{Deref, DerefMut};

struct Manifest {
    lines: Vec<String>,
    read: Cell<u32>,
    changed: u32,
}

impl Deref for Manifest {
    type Target = Vec<String>;
    fn deref(&self) -> &Vec<String> {
        self.read.set(self.read.get() + 1);
        &self.lines
    }
}

impl DerefMut for Manifest {
    fn deref_mut(&mut self) -> &mut Vec<String> {
        self.changed += 1;
        &mut self.lines
    }
}

fn longest(lines: &[String]) -> usize {
    lines.iter().map(|line| line.len()).max().unwrap_or(0)
}

fn main() {
    let mut manifest = Manifest {
        lines: vec![],
        read: Cell::new(0),
        changed: 0,
    };
    manifest.push(String::from("tea, 40 chests"));
    manifest.push(String::from("rope"));
    manifest[1].push_str(", 9 coils");
    println!("{} {} {}", manifest.len(), manifest[1], longest(&manifest));
    println!("read {}, changed {}", manifest.read.get(), manifest.changed);
}
```

```
2 rope, 9 coils 14
read 3, changed 3
```

The compiler writes the calls of `deref` into the program, and everything
after that sees a call like any other. So `main` is, in Lisp:

```lisp
(vec-push (manifest.deref-mut.deref-mut manifest) (to-string "tea, 40 chests"))
(vec-push (manifest.deref-mut.deref-mut manifest) (to-string "rope"))
(push-str (vref (manifest.deref-mut.deref-mut manifest) 1) ", 9 coils")
(format t "~D ~A ~D~%" (length (manifest.deref.deref manifest))
        (vref (manifest.deref.deref manifest) 1)
        (longest (manifest.deref.deref manifest)))
```

It is `deref_mut` where the place is changed, borrowed with `&mut`, or lent
to a method that takes `&mut self`, as rustc has it, and what the call lends
is borrowed from the whole of the value. What the type has of its own is found
before what is behind it. [0030](../adr/0030-a-step-through-a-deref-is-a-call-that-the-compiler-writes.md)
has the reasons.

## Which method a call means

Of `value.method()`, Rust looks first for a method that takes the value as it
is, then for one that takes a `&` to it, then for one that takes a `&mut`; and
if there is none, it goes through one reference, box or `Deref` and looks
again. At each step a method of the type's own comes before a trait's. clrust
looks in the same order, whether a method and a type are the program's or the
library's:

```rust
struct Sack {
    stone: u32,
}

impl Sack {
    fn weigh(&self) -> String {
        format!("{} stone, and here is your sack", self.stone)
    }
}

trait Tip {
    fn weigh(self) -> String;
}

impl Tip for Sack {
    fn weigh(self) -> String {
        format!("{} stone, and the sack is empty", self.stone)
    }
}

trait Chalked {
    fn chalked(&self) -> String;
}

impl Chalked for String {
    fn chalked(&self) -> String {
        format!("~{self}~")
    }
}

impl<T: Chalked> Chalked for Vec<T> {
    fn chalked(&self) -> String {
        self.iter().map(|each| each.chalked()).collect()
    }
}

fn main() {
    let sack = Sack { stone: 12 };
    println!("{}", (&sack).weigh());
    println!("{}", sack.weigh());
    println!("{}", vec![String::from("oats"), String::from("rye")].chalked());
}
```

```
$ bin/clrust sack.rs
12 stone, and here is your sack
12 stone, and the sack is empty
~oats~~rye~
```

`sack.weigh()` is the trait's, which takes the sack as it is, and not the one
that is the sack's own and takes a reference.

Two traits may give one type a method of the same name. The one that is meant
is the one that is in scope: that the module declares, or that a `use` has
brought in, `as _` included. Of a type parameter it is the one that its bounds
name, whatever else is in scope:

```rust
trait Weighed {
    fn load(&self) -> u32;
}

mod customs {
    // for all that is weighed, under a name that is taken already
    pub trait Taxed {
        fn load(&self) -> u32;
    }
    impl<T: super::Weighed> Taxed for T {
        fn load(&self) -> u32 {
            super::Weighed::load(self) * 2
        }
    }
}

struct Crate(u32);

impl Weighed for Crate {
    fn load(&self) -> u32 {
        self.0
    }
}

fn duty(cargo: &Crate) -> u32 {
    customs::Taxed::load(cargo)
}

mod office {
    use super::{customs::Taxed, Crate, Weighed as _};

    // both traits are in scope here, and the bound says which is meant
    pub fn total<T: Taxed>(cargo: &[T]) -> u32 {
        cargo.iter().map(|each| each.load()).sum()
    }
    pub fn stamped() -> u32 {
        total(&[Crate(1), Crate(2)])
    }
}

fn main() {
    let cargo = Crate(40);
    println!("{} {} {}", cargo.load(), duty(&cargo), office::stamped());
}
```

```
40 80 6
```

Where two that are in scope fit, and no bound decides, it is rustc's `multiple
applicable items in scope` (E0034). A method of a trait that is not in scope
is called all the same where there is no other: rustc asks for the `use`
(E0599).

## Called on a pointer

A method can ask for the pointer that its value is in, `self: Box<Self>`,
`self: Rc<Self>`, `self: &Arc<Self>`. It is then a method of what is in one,
and of nothing else: `parcel.run()`, of a `Parcel` that is in no box, is
rustc's E0599.

```rust
use std::sync::Arc;

trait Errand {
    fn run(self: Box<Self>) -> u32;
    fn hand_on(self: Arc<Self>) -> usize;
}

struct Parcel {
    weight: u32,
}

impl Errand for Parcel {
    fn run(self: Box<Self>) -> u32 {
        self.weight
    }
    fn hand_on(self: Arc<Self>) -> usize {
        Arc::strong_count(&self)
    }
}

fn main() {
    let errand: Box<dyn Errand> = Box::new(Parcel { weight: 4 });
    println!("{}", errand.run());
    let shared: Arc<dyn Errand> = Arc::new(Parcel { weight: 5 });
    println!("{}", Arc::clone(&shared).hand_on());
}
```

```
4
2
```

The Lisp function of such a method is given the pointer. A `Box` is what is in
it, so there `run` is called as any method of an object is; an `Arc` is a cell,
and `errand.hand-on` looks into that for the type whose function it is to call.
A `self: Pin<&mut Self>` is the `&mut Self` that is in it: a
[`Pin`](async.md) is nothing of its own.

## A method that a trait provides

The body of a method that a trait provides is checked where the trait is
declared, with `Self` known by the trait and by nothing else, as
[something generic is](generics.md#the-body-is-checked-where-it-is-written).
What it calls on `self` is the trait's, or that of a trait above it, whatever
a type that implements the trait has of the same name. And a trait that
nothing implements is checked all the same.

Such a method may ask more of `Self` than the trait does, in a `where` of its
own. It is there for the types that meet that:

```rust
trait Laden {
    fn load(&self) -> u32;
}

trait Berth {
    fn length(&self) -> u32;

    fn strained(&self) -> u32
    where
        Self: Laden,
    {
        self.length() + self.load()
    }
}

struct Quay(u32);
struct Slipway(u32);

impl Berth for Quay {
    fn length(&self) -> u32 { self.0 }
}

impl Laden for Quay {
    fn load(&self) -> u32 { 500 }
}

impl Berth for Slipway {
    fn length(&self) -> u32 { self.0 }
}

fn main() {
    println!("{} {}", Quay(40).strained(), Slipway(9).length());
}
```

```
540 9
```

The generic function `BERTH.STRAINED` has a method on the class `QUAY` and
none on `SLIPWAY`: nothing is made for a type that does not meet the `where`.
To call it there is rustc's error, as with
`println!("{}", Slipway(9).strained());` for a last line:

```
error[E0277]: the trait bound `Slipway: Laden` is not satisfied
  --> berth2.rs:33:31
    |
 33 |     println!("{}", Slipway(9).strained());
    |                               ^ the trait `Laden` is not implemented for `Slipway`
```

A method that a trait provides is one Lisp function for all the types that
do not write their own, wherever that can be. One that has to know which type
`Self` is, since it calls `Self::new()`, makes a `Vec<Self>` or asks for
`type_name::<Self>()`, is made for each.

The `where` may ask of a part of `Self` as well, of an associated type:
under `where Self::Item: Display` the method is there for the types whose
`Item` is shown, and to call it on another is the same error, of the `Item`.

## An associated type with parameters

An associated type can take lifetimes, so that what a method gives back is lent
by the value it was called on, and types. Each impl says what it is for all of
them:

```rust
trait Store {
    type Item<'a>
    where
        Self: 'a;
    type Of<T>;

    fn first(&self) -> Option<Self::Item<'_>>;
    fn of<T>(value: T) -> Self::Of<T>;
}

struct Hold {
    cargo: Vec<String>,
}

impl Store for Hold {
    type Item<'a> = &'a str;
    type Of<T> = Vec<T>;

    fn first(&self) -> Option<&str> {
        self.cargo.first().map(String::as_str)
    }

    fn of<T>(value: T) -> Vec<T> {
        vec![value]
    }
}

fn opened<S: Store>(store: &S) -> usize
where
    for<'a> S::Item<'a>: AsRef<str>,
{
    store.first().map_or(0, |item| item.as_ref().len())
}

fn main() {
    let hold = Hold { cargo: vec!["tea".to_string(), "slate".to_string()] };
    println!("{:?} {}", hold.first(), opened(&hold));
    let mut depths: <Hold as Store>::Of<u32> = Hold::of(4);
    depths.push(7);
    println!("{depths:?} {:?}", Hold::of('q'));
}
```

```
Some("tea") 3
[4, 7] ['q']
```

A lifetime says nothing to Lisp, and a type that is asked for, `<Hold as
Store>::Of<u32>`, is worked out where it is written. So nothing of this is left
in what the Rust is compiled to: `Hold::of` is a function for each type that it
is called with, as [any generic function](generics.md) is. What is lent is
[checked](borrows.md) where the type is known.

## By a path

A method is a function, and can be named as one: by the path of its trait,
`Rig::sails(&sloop)`; by the path of the type, `Sloop::sails(&sloop)`,
whether the type has the method of its own or through a trait; and by both,
`<Sloop as Rig>::sails(&sloop)`. What it is called on is handed over as the
method takes it, with its `&` where the method takes `&self`. A function
that is named and not called is a value, to hand to whatever takes a
function.

```rust
use std::fmt;

trait Rig {
    fn sails(&self) -> u32;
    fn fresh() -> Self;
}

#[derive(Clone, Debug, PartialEq)]
struct Sloop {
    masts: u32,
}

impl Rig for Sloop {
    fn sails(&self) -> u32 {
        self.masts * 2
    }
    fn fresh() -> Sloop {
        Sloop { masts: 1 }
    }
}

impl fmt::Display for Sloop {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "sloop of {}", self.masts)
    }
}

fn main() {
    let fleet = vec![Sloop { masts: 1 }, Sloop { masts: 3 }];

    // called by the trait's path, by the type's, and by both
    println!("{} {}", Rig::sails(&fleet[0]), Sloop::sails(&fleet[1]));
    println!("{}", <Sloop as Rig>::sails(&fleet[1]) + <u32 as From<u8>>::from(7));

    // and handed on, to be called by whatever takes it
    let sails: Vec<u32> = fleet.iter().map(Rig::sails).collect();
    let names: Vec<String> = fleet.iter().map(ToString::to_string).collect();
    let copies: Vec<Sloop> = fleet.iter().map(Clone::clone).collect();
    let spare = fleet.get(2).cloned().unwrap_or_else(Rig::fresh);
    let wide: Vec<u64> = sails.iter().copied().map(u64::from).collect();
    println!("{sails:?} {names:?} {} {spare} {wide:?}", copies == fleet);
}
```

```
$ bin/clrust rig.rs
2 6
13
[2, 6] ["sloop of 1", "sloop of 3"] true sloop of 1 [2, 6]
```

A function that is handed on is the closure that calls it:
`fleet.iter().map(Rig::sails)` compiles to

```lisp
(iter-map (vec-iter fleet) (lambda (arg#0) (rig.sails arg#0)))
```

which is what `.map(|ship| ship.sails())` compiles to, but for the name of the
variable. Kept in a variable, `let sails = Rig::sails;`, it is the function of
whichever type it is called with further on.

By the trait's path alone, which type is meant may be said later than the
call: by the field that a value goes to, or by what a closure is called with.

```rust
trait Parse: Sized {
    fn parse(text: &str) -> Result<Self, String>;
    fn shown(&self) -> String;
}

impl Parse for u32 {
    fn parse(text: &str) -> Result<u32, String> {
        text.parse().map_err(|_| format!("{text} is no number"))
    }
    fn shown(&self) -> String {
        format!("no. {self}")
    }
}

impl Parse for String {
    fn parse(text: &str) -> Result<String, String> {
        Ok(text.to_string())
    }
    fn shown(&self) -> String {
        format!("'{self}'")
    }
}

struct Buoy {
    name: String,
    number: u32,
}

fn buoy(text: &str) -> Result<Buoy, String> {
    let (first, second) = text.split_once(' ').ok_or("one word")?;
    let number = Parse::parse(first)?;
    let name = Parse::parse(second)?;
    Ok(Buoy { name, number })
}

fn main() {
    let label = |part| Parse::shown(&part);
    match buoy("7 Wick") {
        Ok(Buoy { name, number }) => println!("{} {}", label(name), number.shown()),
        Err(why) => println!("{why}"),
    }
    println!("{:?}", buoy("Wick 7").err());
}
```

```
'Wick' no. 7
Some("Wick is no number")
```

Where nothing says it, that is refused: `cannot call associated function on
trait without specifying the corresponding impl type` (E0790). A path may also
go through a type that a trait associates: `Self::Unit::default()` and
`T::Item::parse(text)` are the functions of whatever type that is.

Which impl a path means is asked of the table above, so one that there is no
impl for is refused as rustc refuses it: `Clone::clone(&x)` of a type that is
not `Clone` is E0277, and `Sloop::missing(&sloop)` is ``no associated function
or constant named `missing` found for struct `Sloop` in the current scope``
(E0599).

## `IntoIterator`

`IntoIterator` is what a `for` loop asks of a value. Implemented for a type
of the program's, the loop takes the value; implemented for a reference to
the type, the loop borrows it. What `into_iter` makes is one of the
library's iterators or an `Iterator` of the program's.

```rust
struct Convoy {
    ships: Vec<String>,
}

impl<'a> IntoIterator for &'a Convoy {
    type Item = &'a String;
    type IntoIter = std::slice::Iter<'a, String>;

    fn into_iter(self) -> Self::IntoIter {
        self.ships.iter()
    }
}

impl IntoIterator for Convoy {
    type Item = String;
    type IntoIter = std::vec::IntoIter<String>;

    fn into_iter(self) -> Self::IntoIter {
        self.ships.into_iter()
    }
}

fn longest<'a, C>(names: &'a C) -> usize
where
    &'a C: IntoIterator<Item = &'a String>,
{
    names.into_iter().map(|name| name.len()).max().unwrap_or(0)
}

fn main() {
    let convoy = Convoy { ships: vec!["Ardent".to_string(), "Brisk".to_string()] };
    for ship in &convoy {
        println!("{ship}");
    }
    println!("{}", longest(&convoy));
    for ship in convoy {
        println!("{}", ship.to_uppercase());
    }
}
```

```
$ bin/clrust convoy.rs
Ardent
Brisk
6
ARDENT
BRISK
```

`longest` asks nothing of `C` itself. Its bound is on `&'a C`, a reference to
whatever can be gone through for `&String`s, and a `&Vec<String>` would do as
well as a `&Convoy`.

## `ToOwned` and `Borrow`

`ToOwned` and `Borrow` are the two halves of one thing: what a borrowed value
is when it is owned, and what an owned value lends. `T::Owned` is `String`
for a `str`, `Vec<T>` for a `[T]`, and the type itself for anything else
that can be cloned. `x.borrow()` lends what a bound says, `K: Borrow<str>`,
or failing that what the type that is wanted says: a `String` lends a `str`,
a `Vec<T>` or an array a `[T]`, a `Box<T>` or an `Rc<T>` a `T`, and anything
lends itself.

```rust
use std::borrow::Borrow;

/// How many of the names are the one that is wanted, whatever holds them.
fn tally<K: Borrow<str>>(names: &[K], wanted: &str) -> usize {
    names.iter().filter(|name| (*name).borrow() == wanted).count()
}

fn copied<T: ToOwned + ?Sized>(what: &T) -> (T::Owned, T::Owned) {
    (what.to_owned(), what.to_owned())
}

fn main() {
    println!("{}", tally(&["bosun", "cook", "bosun"], "bosun"));
    println!("{}", tally(&[String::from("cook")], "cook"));
    let (first, mut second) = copied("reef");
    second.push_str(" knot");
    println!("{first}, {second}");
    let (ones, twos): (Vec<u8>, Vec<u8>) = copied(&[1, 2][..]);
    println!("{ones:?} {twos:?}");
}
```

```
$ bin/clrust lent.rs
2
1
reef, reef knot
[1, 2] [1, 2]
```

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
