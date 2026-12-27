# 0016. Public domain, as SBCL is

- Status: accepted
- Date: 2026-12-23

## Context

The project needed a licence, and the request was for one in keeping with
SBCL's, which clrust is built on, and with Rust's, whose language it
compiles. SBCL is in the public domain for the most part, with BSD-style and
MIT notices on a few subsystems. Rust is under the MIT licence or Apache
2.0.

## Decision

clrust is released into the public domain under the Unlicense, with no
warranty.

That holds because nothing of anyone else's is in the repository. None of
SBCL's code is here, and none of Rust's: the compiler is written from
scratch. What it shares with Rust is what it must in order to run the same
programs, the names and signatures of the standard library and the wording
of panics and errors.

## Consequences

- Anyone can do anything with clrust.
- Nothing under another licence can be added to the repository. That is why
  the tests and examples are written for this project, and why the bodies of
  code that the scores are measured against are downloaded into `build/` and
  never kept: [0005](0005-rustc-is-the-judge.md).
- A program made with `clrust build` is a different matter. It is a saved
  SBCL image ([0015](0015-an-executable-is-a-saved-image.md)), so it
  contains SBCL, and SBCL's `COPYING` has to be kept with it.
- clrust is not affiliated with the Rust Project or the Rust Foundation, and
  says so.

See [the licence](../../README.md#licence).
