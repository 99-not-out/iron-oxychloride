# A RefCell counts its borrows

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
([when a value is dropped](drop.md)). So `mark` has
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

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
