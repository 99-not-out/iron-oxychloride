# A value is dropped when its owner is done with it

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
  [a value that was moved is gone](moves.md).)
- **A value that no variable was given is dropped when its statement is
  over**, as the lamp in `glance(&light("mast"))` is. Sooner, where Rust says
  so: one made in the condition of an `if` or a `while`, in a match guard or
  on either side of `&&` or `||` is dropped as soon as that has its answer,
  and one made in the last line of the body of an `if`, of a loop or of a
  match arm goes with the body. And later, where Rust says that:
  `let mast = &light("mast");` keeps the lamp until the end of the block. So
  does a `&` in a tuple, an array, a struct or a `Some` that the `let` is
  given, or at the end of a block or of an arm of an `if` or a `match` there.
- **What was being put together is dropped where that is given up.** In
  `Ok((light(first)?, light(second)?))`, when the second `?` leaves the
  function, the first lamp has been made, and goes out there. So it is with
  the arguments of a call and the parts of a tuple, an array, a struct or a
  `vec!`, when a later part leaves by `?`, `return`, `break`, `continue` or
  a panic: what was made last is dropped first.
- **A `for` owns what it goes through by value**, a `Vec` or any other
  collection, and drops what a `break` leaves where the loop ends.
- **A place that is named and nothing more**, `two.1;`, is moved out of and
  dropped there.
- **Assignment drops what was there**, once the new value is made. And what
  the library throws away, it drops: what `truncate`, `clear` and `retain`
  remove, the value an `insert` puts another in place of, the loser of a
  `max`.
- **A value is dropped by its type**, not by what is found in it. A
  `(&Lamp, Rc<Log>)` owns its second part and has only borrowed the first,
  and the two are just the elements of a Lisp vector. A struct knows which
  of its fields are its own, and a `Box<dyn Trait>` what it was made from:
  a `Relay` that implements `Signal` and owns a `Box<dyn Signal>`, which may
  be another `Relay`, is dropped all the way down.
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

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
