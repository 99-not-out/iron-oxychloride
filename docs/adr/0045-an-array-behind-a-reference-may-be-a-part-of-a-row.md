# 0045. An array behind a reference may be a part of a row

- Status: accepted
- Date: 2027-01-02

## Context

An array is a simple vector of Lisp's, a slice is any vector, and a slice of a part of
something is a displaced one. So a slice cannot be taken for an array, unless it is
copied. That is done for `<[u8; 4]>::try_from(&bytes[..4])`, where Rust copies too, and
for `first_chunk`, where Rust does not.

What is to be written to cannot be a copy:

```rust
let four: &mut [u8; 4] = (&mut bytes[at..at + 4]).try_into().unwrap();
*four = length.to_be_bytes();
```

This is refused by name, as are `first_chunk_mut` and its kin, and a
`&[u8; 4]` by `try_into`. It is how ordinary Rust reads and writes numbers in bytes, and
it is the last thing between clrust and `itoa`, which most programs that write JSON have
among their crates.

## Decision

- **An array that is a value is a simple vector, as it was**: in a variable, in a field,
  in another array.
- **One behind a reference is any vector**, `&[T; N]` as `&mut [T; N]`: the array itself,
  or a part of a row, which is what a slice of that part is. It is known by its type
  which of the two rules is meant, and never asked of the value.
- **What is copied or moved out of a reference is a simple vector again**: `*four`,
  `mem::replace`, `mem::take`, `clone`. What is written whole through one, `*four = x`, is
  written into the row.
- **A slice that is tried as a reference to an array is that slice**, if it is as long.
  So are the pieces that `first_chunk`, `last_chunk`, `split_first_chunk`,
  `split_last_chunk` and `as_array` give, and their `_mut` forms, which are added. None
  is copied any more.
- **What `rest @ ..` names in the pattern of an array that is lent** is an array as
  well, a part of the one that is matched, where it was a slice.
- **A pointer to an element that is cast to one to an array of them** is a kind of
  pointer of its own ([0037](0037-a-raw-pointer-is-a-place-not-an-address.md)): it
  knows the row, where in it the array begins and how long that is. What it is to is that
  part of the row, which can be changed; it steps on by whole arrays; and cast back, it is
  to the element. What was behind such a pointer was made for the look, and could only
  be read.
- **`as_chunks_mut` and `as_rchunks_mut` stay out.** They give a slice of arrays, and an
  array in a row is a value there: `chunks[1] = [8, 9]` would put another array in the
  place of the part, and the bytes would not change. `chunks_exact_mut(2)` with a
  `try_into` of each does the same work.

Not chosen:

- **Only behind `&mut`, and a copy where that is lent on as a `&`.** It keeps reading as
  quick as it was. But each place where the one turns into the other has to be found, and
  one that is missed reads memory that is not the array's in a release build. What it
  would save is small, as below.
- **A copy that is written back when the borrow ends.** Where that is, is not known once
  the reference is in a struct or has been handed to a thread.
- **Every array any vector.** A `[f64; 3]` in a local variable would be slower for
  nothing.

## Consequences

Programs that do little else but index arrays behind references, built with
`--release`, in milliseconds:

| | before | now | rustc |
| --- | --- | --- | --- |
| a cipher's rounds, `&mut [u32; 16]` | 146 | 143 | 8 |
| matrices, `&[[f64; 4]; 4]` | 382 | 391 | 7 |
| a hash, `&[u8; 64]` and `&[u8; 256]` | 103 | 111 | 11 |
| queens, `&mut [bool; 24]` | 15 | 15 | 3 |

- The nine benchmarks are as they were.
- `itoa` works unchanged, and writes 60,000 numbers as it does under rustc.
- **How it is known that no place was missed**: on a copy of the compiler every
  reference to an array was made a part of a row, those that Rust makes unasked among
  them, where a place that still takes one for a simple vector is a type error. The
  suite passed but for what the prompt prints of the code, and 4,322 other programs did
  what they had done. In a first trial it had found six functions of the runtime that
  copy a thing, or write over it, without being told its type. They know such a part from
  a `Vec` by this, that it has no fill pointer. A change to how arrays are made or lent is
  to be tried in the same way.
- Unwelcome: Lisp may be handed a displaced array where it was handed a simple vector,
  by a function that returns a `&[T; N]`. `aref` reads either, and `svref` does not.
