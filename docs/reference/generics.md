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
- **Bounds are checked where it is used**, as in Rust. The `average` of a
  `Ring<String>` is a compile error at the call, because a `String` is not
  `Into<f64>`. The body is another matter: see
  [what is missing](../known-gaps.md).

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
