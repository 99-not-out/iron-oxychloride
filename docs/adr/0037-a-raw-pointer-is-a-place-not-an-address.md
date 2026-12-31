# 0037. A raw pointer is a place, not an address

- Status: accepted
- Date: 2026-12-31

## Context

`*const T`, `*mut T` and `NonNull<T>` are refused. Of 379 libraries in one
developer's cargo registry 169 use them, and so do 8 of 36 programs. `syn` is
one of the libraries, and most derive macros stand on it.

What they are used for is not the same in the two. Five of the eight programs
want to know whether two references are to one thing: they compare, order or
hash the pointers, and hardly look behind one. Libraries go through rows, link
nodes to one another, and look at bytes as wider numbers. 82 of the 169 have
nothing in them of C, SIMD, a union, or memory that they allocate themselves.

There are no addresses to give them. Lisp moves its objects, and a `Vec<u8>` is
here a row of slots, each with a number in it, and not bytes. But a `&mut` is
already something that says where a value is: to a struct it is the struct, and
to a number it is a pair of functions that read and write the place.

## Decision

- **A pointer is a small object that says where a value is**: what a reference
  to the same thing is, or a row and a position in it, or null. `as_ptr`, `add`, `offset_from` and `&v[i] as
  *const T` have to do with rows. A pointer that was cast to `*const ()` and
  back is the one that it was.
- **Every use is checked when it runs.** Null, a place outside the row, a step
  from what is in no row, and a value that is not what the pointer says it is:
  each is a panic that says which.
- **An address is a number that is given out when one is asked for**, `p as
  usize`, `{:p}`, a hash or an order. A thing keeps the one that it was given.
- **A row of numbers can be read and written as numbers of another size**, in
  the order of bytes that this machine has, and as structs, tuples and plain
  enums that are made of numbers. A struct can be read as another that holds
  the same, as `#[repr(transparent)]` promises, and is made anew for that; to
  change the one that was made is a panic, since the change would be lost.
  `transmute` does these, and what changes a lifetime only. What it cannot do
  is a panic when it runs, and no refusal: generic code may never get there.
- **What is taken out by `ptr::read` is a copy**, whose fields are the same.
  `ManuallyDrop` and `mem::forget` keep a value from being dropped, and
  `Box::from_raw` has it dropped again. `MaybeUninit<T>` is a place for a `T`.
- **`unsafe` is asked for where rustc asks for it** (E0133): to look behind a
  pointer, to call an `unsafe fn`, to use a `static mut`. The last two go
  unnoticed today. `unsafe impl Send` is taken.
- **Refused by name**: memory that a program allocates itself, `AtomicPtr`,
  unions, calls of C, SIMD.

## Consequences

- `HashSet<*const Node>`, lists linked both ways, and `syn` as it is published
  compile.
- No mistake with a pointer can damage memory. What is undefined in Rust is a
  panic here, or finds the value that was there before.
- A panic in `unsafe` code is a Lisp condition as any other is, with its
  restarts.
- Unwelcome: it is slow. A step of a pointer and a read take 5 ns, where an
  index takes 1.6. Crates that use pointers to be fast are slow here, `memchr`
  among them.
- Unwelcome: a shared reference to a number, or to an enum without fields, is
  the value itself, and has no place. `ptr::eq(a, b)` of two such parameters
  that are alike is a panic, since either answer could be wrong.
- Unwelcome: a `&str` that was cut from another is a copy, and not known to be a
  part of it. `part.as_ptr() as usize - whole.as_ptr() as usize` panics: only a
  whole `String` has an address to reckon with.

## Alternatives weighed

- **Memory of our own, with real addresses.** Bytes would be bytes, and unions
  and allocation would come with it. But a struct in it would be no Lisp
  object: the collector would not see what it refers to, and Lisp could not use
  it.
- **The real addresses of Lisp's objects, held still while they are used.** It
  would be fast. But a mistake would damage memory, which
  [0014](0014-keep-lisp-safety-and-live-redefinition.md) is there to prevent,
  and a row of numbers would still not be bytes.
- **Our own version of each crate that needs pointers**, `memchr` first. Those
  would be fast. But they would be special cases, one crate at a time.
- **A pointer to a struct that is the struct itself, with nothing around it.**
  It would save an object for each pointer. But a pointer that is held in a
  `Copy` value would be copied with what it is to, and nothing could tell a
  pointer from a struct when it is compared, hashed or shown.
- **A pointer in a local variable kept as two variables.** A step would then
  cost what one of an index does. It changes nothing that a program can see, and can
  be added when a real program is found to need it.
