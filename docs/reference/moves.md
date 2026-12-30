# A value that was moved is gone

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
- **What can be copied is what says so.** A struct or an enum is `Copy`
  where a `derive` or an `impl Copy` makes it one. For a generic type a
  `derive` asks it of every type argument, so a `Tag<Plain>` is moved where
  `Plain` is not `Copy`; an `impl<T> Copy for Slot<T> {}` that is written
  out asks what its own bounds ask, and here that is nothing. A
  `PhantomData<T>` can be copied whatever `T` is.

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
  while what it refers to is lent [is one](borrows.md).)
- **A value given twice to a variable that is not `mut`.** A variable that
  has its value from its `let` cannot be given another unless it is `let
  mut`, and that is refused. But one that was declared with none (`let n;`)
  can be given a value twice here, which rustc refuses (E0384).
- **Something generic that nothing uses.** What it moves is checked for
  each set of types it is used with, and the error says which. Its types
  are checked [where it is written](generics.md#the-body-is-checked-where-it-is-written).
- **A closure where the library wants something else.** A closure that gives
  away what it took, handed to `str::find` or `split` as the pattern, is
  refused by rustc for not being an `FnMut` (E0525), and not here.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
