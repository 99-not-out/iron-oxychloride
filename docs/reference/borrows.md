# What is lent is left alone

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
  names, or the rest that it names with `rest @ ..`. Two elements that are
  named by index cannot, as in Rust. To give a variable another value, or a
  field of one, ends the loans that went through what it referred to: after
  `walker.at = &mut other;` what was lent through `*walker.at` is no longer
  in the way.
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
  as it is there at all. The library's functions are read in the same way:
  each is declared with the signature that it has in Rust,
  `pub fn first(&self) -> Option<&T>` or `pub fn push(&mut self, value: T)`,
  and the one says that what comes back is lent by the `Vec`, and the other
  that the `Vec` has the value in it from then on. A guard is lent by its
  lock, a `Drain` by what it drains, and what `.into()` makes holds whatever
  the impl of `From` for the two types says.
- **A `&mut` that is passed on** is lent anew wherever a reference is asked
  for by name, and wherever a method is called on it, as `rows.into_iter()` is
  on a `rows: &mut Vec<u32>`; and it is back when what it was passed to is
  done with it. Anywhere else it is given away, and to do that while what it
  refers to is lent is E0505. `v.push(v.len())` is no mistake: the `Vec` is
  not lent to `push` until what `push` is called with has been worked out.
- **Closures** (E0373, E0500, E0501, E0524). A closure borrows what its body
  uses, as much of it as Rust says and in the way that asks for most, for as
  long as the closure may be called. One that is handed back, as it is or
  inside something else, may not have borrowed what the function owns. Where
  its body hands on a `text: &str` to what wants a `&str`, it is what `text`
  refers to that is lent, and not `text`: `|| width(text)` can be handed back
  without a `move`.
- **Patterns.** `ref` and `ref mut`, and a pattern that is matched against
  what a reference refers to, borrow the part that they name.

The error is rustc's here too: its number, its first line, the line and
column. The lines under it are in rustc's words as well: where the first loan
was made, where it is used later, where the value goes, which use in a
closure's body made the closure ask for what it did. `tests/refuse/` has over
50 programs of this kind with more than 600 mistakes in them, and
`tests/borrows_allowed.rs` is the other half: 1,800 lines that a careless
borrow checker would turn away and Rust does not.

What a reference is while the program runs is in
[Lisp and Rust together](../lisp-interop.md#how-rust-looks-from-lisp). A
`&mut` to an element or a field is to the one that was there when it was
made: after `let slot = &mut row[i];`, another `i` changes nothing of where
`*slot += 40` writes.

A program that rustc compiles must never be refused. So wherever what a value
holds cannot be told for certain it is taken to hold nothing, and these are
left out:

- **Lifetimes inside a body.** A signature is read for what it promises, and
  the body is not held to it: that a function hands back something lent for
  less long than it said (E0621, "lifetime may not live long enough") is not
  seen, nor that something is asked to be `'static` and is not, except by
  [`thread::spawn`](threads.md).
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
- **What is put in by way of something else.**
  What `push` or `insert` puts in a collection is in it from then on, and so
  is what is given to a field or to an element of an array, and what
  `cell.set(..)` puts in a `Cell`. What goes in through the guard of a
  `RefCell` or a lock, `list.borrow_mut().push(..)`, through the entry of a
  map, `map.entry(1).or_insert(..)`, down a channel, or in a `Vec` by index,
  `list[0] = ..`, is not followed.
- **A value in no variable that a function was lent**, the program's own or
  the library's, where what the function hands back is used later (E0716):
  `let kept = pick(&String::from("rye"));`,
  `let last = name.max(&String::from("rye"));`.
- **The order that values are dropped in.** That a value with a `drop` of
  its own outlives what it borrowed by a line, or that a value in no variable
  lasts to the end of a block's last expression, is not seen.
- **`?`**: nothing is looked at on the way out of the function that it is.
- **At the prompt**, the functions that are defined are gone over and the
  lines that are typed are not: what a variable of the prompt was lent would
  have to be kept from one line to the next.
- rustc's further advice ("consider cloning", "consider using a `let`
  binding") is not given.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
