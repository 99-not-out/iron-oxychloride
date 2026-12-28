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

An object that does not implement the trait gets CLOS's own error, "There is
no applicable method for the generic function", when Rust calls the method.

The standard library's traits that a program can implement are `Display`,
`Debug`, `Clone`, `Default`, `PartialEq`, `PartialOrd`, `Ord`, the operators
(`Add` to `Shr`, `Neg`, `Not`, `AddAssign` and the rest, `Index`,
`IndexMut`), `From`, `Into`, `TryFrom`, `FromStr`, `Iterator`, `IntoIterator`,
`FromIterator`, `ToOwned`, `Borrow` and `Error`.
With `Error` come `Box<dyn Error>`, `?` converting an error through `From`,
and `source()`. Printed with `~A`, a boxed error is its message.

A closure is made into a trait object wherever one is asked for: a
`Box<dyn Fn(u8) -> u8>`, a `&dyn Fn(u8) -> u8`, a `&mut dyn FnMut()`, an
`Rc<dyn Fn(u8) -> u8>` and a `Box<dyn FnOnce() -> String>` are each the Lisp
function that the closure is. A `&mut Box<dyn Solid>` is a place that holds
one, so that `*solid = Box::new(Cube { side: 2.0 });` puts another there.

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
