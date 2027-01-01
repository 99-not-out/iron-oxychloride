# Reference

A page for each part of Rust that needed more than a line to explain. Each
says what the thing becomes when it is compiled, what Lisp sees of it, and
what is left out. They are named for what the thing becomes, because that is
what explains how it behaves.

## The language

| | |
| --- | --- |
| [Traits are generic functions](traits.md) | traits, `impl`, `dyn`, operators; a Lisp class that implements a Rust trait |
| [Generics are a function for each set of types](generics.md) | type parameters, bounds, and what Lisp calls each instance |
| [A module is a package](modules.md) | `mod`, `pub`, `use`, a program in several files |
| [A crate is compiled once, into a package of its own](crates.md) | `Cargo.toml`, the crates that a package needs, their features and build scripts, the tests in `tests/` |
| [`#[cfg]` is answered by Lisp](cfg.md) | `#[cfg]`, `cfg!`, and the list they are asked of |
| [An `async fn` is a function that stops where it waits](async.md) | `async`, `.await`, `std::future`, `std::task`, `Pin`, and what there is to run a future with |
| [A `match` is a `cond`](patterns.md) | patterns: what one can be, what is checked of them, what a `match` compiles to |
| [A macro writes Rust as the program is read](macros.md) | `macro_rules!`: what is matched, what is written, what is refused |
| [A procedural macro is a function that the compiler calls](procedural-macros.md) | `#[derive(..)]`s and attributes of a crate's, what they are given, and what it means to run them |
| [The syntax tree](syntax-tree.md) | every kind of node that `rust:parse` returns and a macro written in Lisp is handed, with its fields |
| [A test is a function, run when it is asked for](tests.md) | `#[test]`, `#[should_panic]`, `#[ignore]`, and the report |

## Ownership

| | |
| --- | --- |
| [A value that was moved is gone](moves.md) | what is refused as a use after a move, and what is let through |
| [What is lent is left alone](borrows.md) | what is refused of borrows, within a function, and what is left out |
| [A value is dropped when its owner is done with it](drop.md) | `Drop`, `Rc`, `Weak`, the order of drops, and Lisp as an owner |
| [A RefCell counts its borrows](refcell.md) | `RefCell`, `Cell`, and the guards that hold a borrow |
| [A raw pointer is a place](pointers.md) | `*const T`, `NonNull`, `unsafe`, `transmute`, `ManuallyDrop`, and what is checked of them |

## The library

| | |
| --- | --- |
| [A `HashMap` is a Lisp hash table](hashmap.md) | `HashMap`, `HashSet`, and what counts as the same key |
| [Files and streams are Lisp streams](files-and-streams.md) | `std::fs`, `std::io`, `std::path` |
| [A TCP stream is an SBCL socket](network.md) | `std::net` |
| [A thread is a Lisp thread](threads.md) | `std::thread`, `Arc`, `Mutex`, channels, atomics, and what a thread may not be given |
| [A `Command` is started by `run-program`](processes.md) | `std::process` |

What these pages leave unsaid, because it is about no one part, is in
[known gaps](../known-gaps.md). How every Rust thing looks from Lisp, in one
table, is in [Lisp and Rust together](../lisp-interop.md#how-rust-looks-from-lisp).

---

[All the documentation](../README.md)
