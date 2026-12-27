# 0002. SBCL, and nothing else

- Status: accepted
- Date: 2026-12-23

## Context

A compiler needs a lexer, a parser and a type checker, and Common Lisp has
libraries for the first two. It also has several implementations, which
differ in what they offer beyond the standard.

## Decision

clrust runs on SBCL only and uses no library: no Quicklisp, nothing to
install but SBCL. The lexer, the parser and the type checker are written by
hand.

The generated code and the runtime use SBCL's own machinery where the
standard has none: arithmetic that wraps at a number of bits and compiles to
machine instructions, threads and locks, `save-lisp-and-die`, `run-program`,
streams on file descriptors.

## Consequences

- Someone who has SBCL has everything: `bin/clrust` builds the compiler from
  its sources in a few seconds.
- clrust does not run on another Lisp, and would not without a port of the
  runtime.
- It is tied to how SBCL behaves from one release to the next. It is built
  and tested with 2.6.11.
- The scripts around it hold to the same rule: python3's standard library
  and no more.
