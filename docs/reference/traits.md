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

An object that does not implement the trait gets CLOS's own error, "There is
no applicable method for the generic function", when Rust calls the method.

The standard library's traits that a program can implement are `Display`,
`Debug`, `Clone`, `Default`, `PartialEq`, `PartialOrd`, `Ord`, the operators
(`Add` to `Shr`, `Neg`, `Not`, `AddAssign` and the rest, `Index`,
`IndexMut`), `From`, `Into`, `TryFrom`, `FromStr`, `Iterator`, `FromIterator`
and `Error`.
With `Error` come `Box<dyn Error>`, `?` converting an error through `From`,
and `source()`. Printed with `~A`, a boxed error is its message.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
