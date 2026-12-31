# 0032. A trait object does what a bound promises

- Status: accepted
- Date: 2026-12-31

## Context

`Box<dyn Handler<Event>>`, `&mut dyn Source<Item = u8>` and `-> impl
Parser<char>` are refused: a trait object here is a list of traits, and has
nowhere to say what they are given. Of 412 libraries in one developer's cargo
registry 36 write such a type for a trait that is no closure, iterator or
future, and so do 6 of 36 programs. It is what stops `similar`.

Two things are missing. The type does not hold `Event`. And there is nothing to
call: a trait becomes generic functions
([0007](0007-traits-are-generic-functions.md)) unless it has type parameters,
since Lisp chooses a method by the class of a value, and `Handler<Event>` and
`Handler<u8>` may both be implemented for one struct.

The compiler already knows what such a type can do. `T: Handler<Event>` in a
generic body promises an impl, with its arguments, its associated types and
those of the traits above it, and
[0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md) checks the
body against that. A `dyn Handler<Event>` can do the same things.

## Decision

- **The type holds what its traits are given**, as a struct's type holds its
  arguments: `dyn Handler<Event>` and `dyn Handler<u8>` are two types.
  Defaults are filled in, `trait Handler<E = Event>`, and an associated type
  may be one of a trait above.
- **What can be done with an object is what the bound promises.** The second
  way of working out an object's methods goes, and there is one for both.
- **A trait with type parameters gets generic functions for each set of
  arguments that an object names**: `HANDLER<EVENT>.HANDLE`. A trait that has
  associated types only keeps those that it has, `SOURCE.PULL`.
- **A type gets its method where a value of it is made an object.** The method
  calls the function that the impl is compiled to. A call whose type is known
  goes to that function, as now, and costs nothing more.
- **That holds for the library's traits.** What the method does is a call,
  written by the compiler in Rust and compiled as a program's is, so `&impl
  Index<usize, Output = u8>` works over a `Vec`, which has no function to call.
- **`impl Trait` in what a function returns stays an object when it runs.** A
  provided method that takes type parameters, the `map` of a parser, is
  compiled for the `impl` type itself. Where the type behind it has written
  such a method again, that is refused, since the wrong one would be called.
- **`dyn` is refused where rustc refuses it**: a trait that no object can be
  made of (E0038), an associated type not said (E0191), an argument left out
  (E0107), the wrong associated type (E0271). The first three go unnoticed
  today.

## Consequences

- Event handlers, plug-ins and parsers made of parsers compile as they are
  usually written, closures as handlers among them.
- A Lisp class can be a `dyn Handler<Event>`: `(defmethod handler<event>.handle
  ((self my-handler) e) ...)`.
- A function can be compiled again at the prompt and return another type
  behind the same `impl Parser<char>`, and its callers go on.
- Such a call takes 4.0 ns, where a call through an object of a trait without
  parameters takes 3.4 and a plain function 2.2.
- A program that made an object of a trait with an associated constant ran
  here and not under rustc. It is refused now.
- Unwelcome: three things that rustc takes are still refused, each by name.
  `-> impl Source` that does not say its `Item`; a method with type parameters
  that the trait does not provide, called on an `impl Trait`; and a function
  without `self`, `S::made()`, where `S` is one.

## Alternatives weighed

- **`impl Trait` as the type that the body gives, which is what rustc does.**
  The three refusals would go, and the calls would be direct. But a function
  would have to be checked before whatever calls it, and one compiled again
  with another type behind it would leave its callers stale, which
  [0014](0014-keep-lisp-safety-and-live-redefinition.md) is there to prevent.
- **Generic functions for every trait with parameters, whether or not an object
  is made.** One rule instead of two. But every call of `Weigh<u8>` would cost
  half as much again for the sake of the few that go through an object.
- **One generic function for all sets of arguments, told which it is by one
  argument more.** Fewer functions. But a Lisp class could not implement it by
  an ordinary `defmethod`, and nothing would show it in a backtrace.
