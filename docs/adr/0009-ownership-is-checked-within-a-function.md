# 0009. Ownership is checked within a function, and only what is certain is refused

- Status: accepted
- Date: 2026-12-25

## Context

For its first days clrust compiled Rust without checking ownership: a value
could be used after it was moved, and two mutable borrows could stand side
by side. Nothing crashed, since Lisp's memory is safe without it. But
refusing such programs before they run is the thing Rust is known for, and a
Rust compiler that takes them teaches the wrong language.

A borrow checker is also the largest single piece of rustc's front end.

## Decision

Check ownership in two steps, each inside one function at a time:

1. **Moves.** A use after a move, a partial move, a move in a loop or a
   branch, an `FnOnce` called twice, a use before a value is given. The
   rules are local and can be decided, so here clrust matches rustc.
2. **Borrows.** Two mutable borrows, a change to what is lent, a reference
   to a local that is returned or outlives it. Here clrust refuses **only
   when it is sure**. A valid program is never turned away, and an
   intricate invalid one can slip through.

What a signature says of lifetimes is read, so that a call knows what the
value it gets back may hold. Lifetimes are not inferred through generics
and traits.

A `RefCell` counts its borrows as the program runs, with real guards, and
panics with rustc's message when the rules are broken.

## Consequences

- The famous errors are there, with rustc's numbers, at rustc's lines and
  columns: E0382, E0499, E0502, E0505, E0506, E0597, E0515 and their kin.
- What is let through is written down:
  [moves](../reference/moves.md) and [borrows](../reference/borrows.md) each
  end with a list.
- Nothing at run time depends on the checks. A program that slipped through
  still runs safely: a reference that outlived its variable keeps the value
  alive.
- Every false refusal is a bug, and they are found by running programs that
  rustc accepts. A large part of the test suite is such programs.
- A borrow of a `RefCell` is a real object, where before it was free.

## Alternatives weighed

- **Moves only.** Cheaper, and exact. But it leaves out the errors that
  people mean when they speak of the borrow checker.
- **A full borrow checker**, with lifetimes inferred through generics and
  traits. It would dwarf the rest of the compiler, and was ruled out.
