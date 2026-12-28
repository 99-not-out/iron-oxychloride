# 0018. The runtime is a package and a system of its own, and what it exports is what compiled code may call

- Status: accepted
- Date: 2026-12-28

## Context

One package, `CLRUST` with the nickname `RUST`, holds three things: the
compiler, everything that compiled code calls while it runs, and the 55
names that a Lisp program uses to reach either.

The Lisp that the 315 programs of the tests and the examples compile to
uses 801 names of that package, 711 of them functions and macros. Twenty-five of the 801 are
exported. Nothing says which of the others are a promise to compiled code
and which are the compiler's own business, so nothing stops a change to the
compiler from breaking code that was compiled before it.

The two are not separable as they stand. Seventeen of the functions that
compiled code calls are defined in the compiler's files, and the runtime's
files call the compiler in a few places. So an executable carries the whole
compiler ([0015](0015-an-executable-is-a-saved-image.md)), and a fasl of
compiled Rust calls the compiler when it is loaded. In the review of December
2026 the runtime's files were tried by themselves: once 29 definitions had
been moved, 219 of 221 compiled test programs ran with no compiler there,
and the other two failed for reasons of the trial's own.

All 52 source files are in one directory, told apart by the start of their
names.

## Decision

- **`RUST` is a package of its own, the interface.** It owns the 55 names
  that Lisp programs use and nothing else. `rust:some` is `RUST:SOME`,
  whichever part defines it.
- **`CLRUST.RUNTIME` is what compiled code calls.** Every name that compiled
  code may use is exported from it, and its own helpers are not. It uses
  Common Lisp and SBCL, and nothing of the compiler. It is the ASDF system
  `clrust/runtime`, which loads by itself.
- **`CLRUST.COMPILER`, with the nickname `CLRUST`, is the rest:** the
  compiler, the prompt, the command line and the editor's entry points. It
  uses the runtime's package and exports the names of `RUST` again, so
  `clrust:eval` is still read, and so is `clrust::name` for anything that
  the compiler defines or that the runtime exports. A helper of the
  runtime's that it does not export is `clrust.runtime::name` now.
- The system `clrust` is both, as it is today. `RUST-USER` stays the crate of
  the prompt.
- **The directories follow the parts:** `src/runtime/`, and for the compiler
  `src/syntax/`, `src/check/`, `src/ownership/`, `src/library/`,
  `src/backend/` and `src/tools/`, which are the rows of the table in
  `AGENTS.md`.
- **Two checks join the suite.** The runtime loads by itself without a
  warning. And every name of the runtime in the Lisp that each test program
  compiles to is one that the runtime exports.

## Consequences

- The promise to compiled code is one list in one file, of about 800 names,
  and a change to the promise shows as a change to that file.
- No program prints anything else, and no name that the documentation gives
  changes. What does change is how an internal name is printed with its
  package: `CLRUST::VEC-PUSH` becomes `CLRUST.RUNTIME:VEC-PUSH`.
- Every source file moves once. `git log --follow` still finds its history;
  `clrust.asd` and the paths that the documentation gives are written again.
- The seventeen functions move into the runtime's files, and so do the
  definitions that the runtime took from the compiler's.
- A new function of the runtime has to be exported before compiled code can
  call it. The second check says so when that is forgotten.
- Made possible, and not done here: an executable or a fasl that carries the
  runtime and no compiler.

## Alternatives weighed

**One package, and a convention for the names** that compiled code may
call. Nothing checks a convention, and the runtime still could not be loaded
alone.

**A package for the prompt, the command line and the editor as well.** They
use the compiler's internals throughout. The package would be a list of
imports, and no boundary.

**A package for each part of the compiler.** The same: the checkers and the
back end call each other freely, and that is not a fault.

**Leaving the files where they are.** Cheaper by one large commit, but the
boundary that this decision draws would then show in `clrust.asd` alone.
