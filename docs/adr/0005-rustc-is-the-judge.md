# 0005. rustc is the judge, and the tests are our own

- Status: accepted
- Date: 2026-12-23

## Context

A compiler for an existing language is right when it does what the
language's own compiler does. Rust has no standard to read that is finer
than rustc itself. And the code that would make the most convenient tests,
Rust's documentation and other people's programs, is under licences of its
own, where clrust is in the public domain
([0016](0016-public-domain-as-sbcl-is.md)).

## Decision

**rustc decides.** A Rust program in the tests is compiled by rustc and by
clrust, and the two have to agree on standard output, exit status and panic
message. The expected output is written by a script from what rustc's build
printed, never by hand. For a program that rustc refuses, clrust has to
refuse it with the same errors: rustc's number, line, column and first line.

**The tests are written for this project.** Nothing is copied or adapted
from Rust's documentation, Rust by Example or TheAlgorithms/Rust into
`tests/`, `examples/` or the documentation.

**What is measured against is fetched, not kept.** The two conformance
scorers download their bodies of code into `build/`, at a pinned commit.

**What counts in a score is rustc's to say as well.** A program counts when
rustc compiles it and it then does the same thing every time. One that
prints the same lines in another order each time still counts, and passes
when clrust prints those lines in any order. One that cannot be repeated,
because it prints an address or a time, is left out. (The rule about order
was added on 2026-12-25, when the score first met programs that start
threads.)

## Consequences

- There is always a way to settle what is right, and it is a command.
- Working on the compiler needs rustc, of a known version.
- What was learnt from a failing program of a corpus has to be tested again
  with a program of our own, which is more work than copying it.
- Where rustc changes what it prints, the expected files change with it.

See [conformance](../conformance.md) and
[the test suite](../contributing.md#the-test-suite).
