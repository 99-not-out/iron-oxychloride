# 0015. An executable is a saved image

- Status: accepted
- Date: 2026-12-23

## Context

A compiler is expected to make a program that runs by itself. clrust's
compiled code lives in a running Lisp and needs the runtime that is there.

## Decision

`clrust build FILE.rs` starts a fresh SBCL, loads clrust and compiles the
program into it, and saves the whole of that Lisp as an executable whose
entry point calls `main`. This is SBCL's `save-lisp-and-die`.

## Consequences

- The program needs nothing installed where it runs, and behaves there as it
  did under `clrust run`: the same output, the same exit status, 101 for a
  panic.
- Building takes a fifth of a second.
- The executable is a whole Lisp: 48 megabytes, or 13 with `--compress`,
  where rustc's is half a megabyte. It has 50 megabytes in use before the
  program has made anything of its own.
- It starts in about a hundredth of a second.
- It contains SBCL, so SBCL's licence goes with it:
  [0016](0016-public-domain-as-sbcl-is.md).
- An executable is for the machine and system it was built on.

See [executables](../compiler-guide.md#executables).
