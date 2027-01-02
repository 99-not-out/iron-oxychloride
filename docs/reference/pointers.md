# A raw pointer is a place

`*const T`, `*mut T` and `NonNull<T>` are here, and so is what goes with them:
`unsafe`, `transmute`, `ManuallyDrop`, `MaybeUninit`, `Box::into_raw`. But Lisp
moves its objects about, and has no addresses to give out. So a pointer says
where a value is in another way: it is to an object, or to a place in a row, or
to nothing.

```rust
struct Stop { name: &'static str, next: *mut Stop }

fn main() {
    // a ring of three stops: each owns nothing, and knows the next
    let mut quay = Stop { name: "quay", next: std::ptr::null_mut() };
    let mut mill = Stop { name: "mill", next: &mut quay };
    let mut dyke = Stop { name: "dyke", next: &mut mill };
    quay.next = &mut dyke;

    let start: *const Stop = &quay;
    let mut at = start;
    loop {
        let stop = unsafe { &*at };
        println!("{}", stop.name);
        at = stop.next;
        if at == start { break; }
    }
}
```

```text
quay
dyke
mill
```

## Every use is checked

What Rust leaves undefined is a panic here, that says what was wrong. No
mistake with a pointer can damage memory:

```lisp
(rust:eval "
pub struct Buoy { pub depth: i32 }
pub fn beside(row: &[i32], n: usize) -> i32 { unsafe { *row.as_ptr().add(n) } }
pub fn nowhere() -> i32 { let p: *const i32 = std::ptr::null(); unsafe { *p } }
pub fn after(n: &i32) -> i32 { let p = n as *const i32; unsafe { *p.add(1) } }
pub fn mistaken(b: &Buoy) -> usize { unsafe { (*(b as *const Buoy as *const String)).len() } }
" :package :cl-user)

(defun said (function &rest arguments)
  (handler-case (apply function arguments)
    (rust:rust-panic (p) (rust:panic-message p))))

(said 'beside (vector 7 8 9) 2)   ; => 9
(said 'beside (vector 7 8 9) 3)
;; => "pointer out of bounds: it is to place 3 of a row that has 3, and cannot be read"
(said 'nowhere)
;; => "null pointer dereference: a null pointer cannot be read"
(said 'after 7)
;; => "a pointer was stepped that is to no row: it is to one value, and nothing is beside it"
(said 'mistaken (make-buoy :depth 4))
;; => "the pointer says that a `String` is there, and something else is"
```

Such a panic is a condition like any other, and has [the same
restarts](../lisp-interop.md#a-panic-is-a-condition). There is one mistake that
goes unnoticed: a pointer to a value that was dropped still finds it, since
nothing is freed that something refers to.

## `unsafe` is asked for

To look behind a pointer, to call an `unsafe fn`, to use a `static mut`, and to
write an impl of an `unsafe trait` all want the word, where rustc wants it:

```rust
fn main() {
    let depth = 7;
    let p = &depth as *const i32;
    println!("{}", *p);
}
```

```text
error[E0133]: dereference of raw pointer is unsafe and requires unsafe function or block
  --> depth.rs:4:20
```

An `unsafe` that nothing needs is only a warning in rustc, and nothing is said
of it here. `unsafe impl Send for Handle {}` is taken at its word, and so is
the one for `Sync`: [what a thread may not be given](threads.md) is then not
looked for inside a `Handle`.

## Rows

A pointer from `as_ptr`, or from `&row[i]`, is a row and a place in it. It is
stepped with `add`, `sub` and `offset`, held against another with `==`, `<` and
`offset_from`, and may be one past the end as long as nobody looks there. A row
of numbers can be read and written as numbers of another size, in the order of
bytes that this machine has:

```rust
fn total(row: &[u32]) -> u32 {
    let mut at = row.as_ptr();
    let end = unsafe { at.add(row.len()) };
    let mut sum = 0;
    while at != end {
        sum += unsafe { *at };
        at = unsafe { at.add(1) };
    }
    sum
}

fn main() {
    let row = [3, 40, 500];
    println!("{}", total(&row));

    let mut word = [0u8; 4];
    unsafe { word.as_mut_ptr().cast::<u32>().write_unaligned(0x0A0B_0C0D) };
    println!("{:?}", word);

    let speed = 1.5f32;
    println!("{:#x}", unsafe { *(&speed as *const f32).cast::<u32>() });
}
```

```text
543
[13, 12, 11, 10]
0x3fc00000
```

A pointer to an item can be cast to one to an array of them. That is to as many as
the array has, from there on, and is stepped by whole arrays:

```rust
fn main() {
    let mut row = [1, 2, 3, 4, 5, 6];
    let pairs = row.as_mut_ptr().cast::<[i32; 2]>();
    unsafe {
        (*pairs.add(1)).swap(0, 1);
        *pairs.add(2) = [50, 60];
    }
    println!("{row:?}");
}
```

```text
[1, 2, 4, 3, 50, 60]
```

It works, and it is not fast. A step and a read take 5 ns here, where an index
takes 1.6: each step makes a new pointer. Code that uses pointers to be quick
is slower for them.

## Two that are to one thing

`==`, `ptr::eq`, a `HashSet<*const Node>` and `{:p}` ask which thing it is, and
not what is in it. A pointer that was cast to `*const ()` and back is the one
that it was. An address is a number that is given out when one is asked for,
with `p as usize`, `{:p}`, a hash or an order; a thing keeps the one that it
got, and it leads nowhere: a number that is cast to a pointer is to nothing.

A `&` to a number, a `bool`, a `char` or a variant without fields is the value
itself, and nobody can say where that was. So `ptr::eq(a, b)` of two such
parameters is false where the two differ, and a panic where they are alike,
since either answer could be wrong. A pointer that is made where the variable
is, `&n as *const i32`, knows its place.

## Who owns it

`Box::into_raw` lets go of a value, and `Box::from_raw` takes it back, to be
[dropped](drop.md) when that box is. `Rc`, `Arc` and their counts have the
same. A `ManuallyDrop` is never dropped by itself:

```rust
use std::mem::ManuallyDrop;

struct Lamp(&'static str);
impl Drop for Lamp { fn drop(&mut self) { println!("{} is out", self.0); } }

fn main() {
    let raw = Box::into_raw(Box::new(Lamp("port")));    // nobody owns it now
    unsafe { (*raw).0 = "starboard" };
    drop(unsafe { Box::from_raw(raw) });                // and here somebody does

    let kept = ManuallyDrop::new(Lamp("stern"));
    println!("{} burns on", kept.0);
}
```

```text
starboard is out
stern burns on
```

A `MaybeUninit<T>` is a place for a `T`. `assume_init` of one that was never
given a value is a panic. `ptr::read` gives a copy with the same fields.

## One type seen as another

`transmute`, and a pointer that is cast to one of another type, go by what the
two types hold:

- **The same thing**, as `#[repr(transparent)]` promises, or with another
  lifetime: it is that value.
- **As many bytes**: numbers, arrays, structs, tuples and enums without fields
  that are made of nothing else are taken apart into bytes, and put together
  again. A struct is laid out in the order it was declared under `#[repr(C)]`,
  and with its widest fields first otherwise. A byte that is no `bool`, and a
  number that is no variant, are a panic.
- **Anything else** is a panic where it is run: a struct with a `String` in it
  has no bytes here. Two sizes that differ are refused, E0512, as in rustc.

What was made for the look is not what is there. So to change a struct through
a pointer that sees it as another type is a panic, where a change would be
lost. Written over whole, `*p = value`, it is put back as what it was.

A struct of one number that is marked `#[repr(transparent)]` is that number while
the program runs ([decision
0044](../adr/0044-a-transparent-struct-of-a-number-is-that-number.md)). So a row of
the one is a row of the other, and can be changed as either:

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
#[repr(transparent)]
struct Id(u32);

fn as_ids(numbers: &mut [u32]) -> &mut [Id] {
    unsafe { std::slice::from_raw_parts_mut(numbers.as_mut_ptr().cast::<Id>(), numbers.len()) }
}

fn main() {
    let mut numbers = vec![3, 1, 2];
    let ids = as_ids(&mut numbers);
    ids.sort();
    ids[0].0 += 40;
    println!("{ids:?}");
    println!("{numbers:?}");
}
```

```text
[Id(41), Id(2), Id(3)]
[41, 2, 3]
```

Without the mark an `Id` is a struct, and `as_ids` is a panic.

A struct that ends in a slice or in a `str` is made of one, by a reference or in
a `Box`, and holds the very row that it was made of:

```rust
#[repr(transparent)]
struct Cargo([u8]);

impl Cargo {
    fn seen(bytes: &[u8]) -> &Cargo {
        unsafe { &*(bytes as *const [u8] as *const Cargo) }
    }
    fn boxed(bytes: Box<[u8]>) -> Box<Cargo> {
        unsafe { Box::from_raw(Box::into_raw(bytes) as *mut Cargo) }
    }
    fn weight(&self) -> u32 {
        self.0.iter().map(|&each| each as u32).sum()
    }
}

fn main() {
    println!("{}", Cargo::seen(&[4, 5]).weight());
    let mut hold = Cargo::boxed(vec![1, 2, 3].into());
    hold.0[0] = 40;
    println!("{} in {}", hold.weight(), hold.0.len());
}
```

```
9
45 in 3
```

## What Lisp sees

A pointer is an object that Lisp can keep and hand back. It is printed with
what it is to: `#<pointer to #<Buoy { depth: 6 }>>`.

## What is left out

- **Memory that a program allocates itself** (`std::alloc`), unions, calls of
  C and SIMD are refused by name.
- **Where a part of a text begins** cannot be told. A `&str` that was cut from
  another is a copy of it here, so `part.as_ptr() as usize - whole.as_ptr() as
  usize` is a panic, and so is any other way to ask: `==` where the two begin
  alike, `<`, `offset_from`, `as_ptr_range().contains(..)`. The address of a
  `String` is given out, and that of any other text only to be shown, with
  `{:p}`. What `as_bytes` gives is a row of its own each time. `==` and `<` know
  that they cannot tell, but its address as a number is no text's: go by the
  parts of one `as_bytes()`, which are all in that row.
- **What `as_ptr` of a text gives** is its bytes as they are then. Something
  that is pushed to the `String` later is not seen through it.
- **A pointer to the first field is not one to the struct**, as `#[repr(C)]`
  would have it: `node as *mut Node as *mut Header` is a panic when it is
  looked behind.
- **A pointer that was made from a reference** is to the object that was there.
  If the variable is then given another whole value, the pointer still has the
  old one. One that was made from the variable itself sees the new one.
- **`transmute` of a `Vec<A>` to a `Vec<B>`** is a panic where an `A` and a `B` are
  not one thing while the program runs: `Vec::from_raw_parts` does it. So is that of a number to a function.
- **An `unsafe fn` is taken where a `fn()` is wanted**, which rustc refuses
  (E0308).
- `String::as_mut_vec`, `str::as_bytes_mut`, `offset_of!` and `align_to` are
  not there.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
