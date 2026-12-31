# 0033. A trait object type has impls and functions of its own

- Status: accepted
- Date: 2026-12-31

## Context

`impl Display for dyn Shape`, `impl Describe for dyn Shape` and `impl dyn Shape
{ fn is_big(&self) -> bool }` are refused. They say something of every shape at
once, from what the trait gives. Of 412 libraries 21 do it, and 2 of the 110
everyday programs written for the review stop at nothing else.

An impl for `Box<dyn Shape>` works already. One for the object itself does not,
nor does `impl<T: Shape + ?Sized> Describe for T` reach it, which is the other
way to write the same. An object's methods are found through its traits only,
and the library prints, compares and hashes an object by what is in it, without
asking what type it was taken as.

## Decision

- **`dyn Shape` is a type like another in the table of impls**
  ([0021](0021-every-impl-is-in-one-table.md)). Its impls are looked for after
  what its traits promise, and an impl for every `T: Shape + ?Sized` is one of
  them.
- **Its functions are plain Lisp functions**, as those of an impl for `f64`
  are: `DYN<SHAPE>.DESCRIBE.TELL`, and `DYN<SHAPE>.IS-BIG`. Nothing is
  chosen when they are called: the type is known.
- **To print, compare or hash, an impl for the object's type comes first**, and
  what is in the object after it. Both can never be meant: where `Shape` is
  written `trait Shape: Display`, rustc refuses the impl (E0371), and so does
  clrust.

## Consequences

- The two everyday programs compile.
- `println!("{}", shape)` for a `&dyn Shape` calls one function, whatever the
  shape is.
- Unwelcome: `dyn Shape` and `dyn Shape + Send` are one type here, as they were.
  A program that has an impl for each is refused.
- Not in this: a map that is asked for a `&dyn Key` by an `impl Borrow<dyn Key>`
  of the program's. It needs `Borrow` to be carried out for a key first.

## Alternatives weighed

- **A method on `t` of a generic function**, which takes any object. It is what
  a provided method is already. But it would also take what is no `Shape`, and
  two traits could not both have a `dyn` with such an impl.
