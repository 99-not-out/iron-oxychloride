# 0035. A build script is run

- Status: accepted
- Date: 2027-01-01

## Context

[0029](0029-a-crate-is-compiled-once-into-a-package-of-its-own.md) refuses a
crate that has a build script. Of 415 crates in one developer's cargo registry
53 have one. 10 of them build or link C. Of the other 43, 22 ask which rustc
this is and 13 write a source file that the crate then includes.

`serde`, `serde_core`, `serde_json`, `thiserror`, `quote` and `proc-macro2` each
have one, so derive macros
([0034](0034-a-procedural-macro-is-compiled-and-called.md)) are of little use
without.

A build script is a Rust program. It is told things by environment variables,
and answers by lines that it prints.

## Decision

- **A build script is compiled as a program is, and run before its crate is
  compiled**, in the crate's directory, with the variables that cargo sets and
  the crates of `[build-dependencies]`.
- **It runs in a process of its own**, another `bin/clrust`, which is handed its
  orders as one form of Lisp. What a program may do to the process that it is
  in, leave it, change its directory or its environment, is then done to
  that one.
- **What it prints is obeyed**: `rustc-cfg`, `rustc-env`, `metadata`, `warning`
  and `error`. A crate whose script asks for a library to be linked is refused
  by name, as one that needs C. One that has `cc`, `cmake` or `bindgen` among
  its `[build-dependencies]` is refused before anything of it is run.
- **`OUT_DIR` is a directory under `target/clrust/`**, and `include!` reads
  what the script wrote there.
- **`RUSTC` is clrust**, as `bin/clrust-rustc`. It says that it is rustc
  1.100.1, the version that it is measured against, and answers whether a small
  program compiles, which is how some scripts find out what there is. Anything
  else asked of it fails, as it would of an older rustc. Asked so, it refuses
  `#![feature(..)]` (E0554), which elsewhere it passes over.
- **It runs with the rights of whoever compiles**, as under cargo.

## Consequences

- 43 of the 53 may be compiled, as far as the rest of them goes.
- A crate that asks whether something is there is told what clrust has, and
  falls back on what it has for an older rustc.
- `serde` 1.0.229 and `thiserror` 2.0.21 are compiled as they are published,
  with their derives. Programs that use them print what they print under cargo.
  The suite has neither, since they are others' code: it has packages of its
  own, which cargo is asked about.
- Unwelcome: a script that goes by the version alone is told that clrust has all
  that rustc 1.100 has, and turns on what clrust may lack.
- Unwelcome: a script is compiled and run again each time that its crate is
  compiled, which is each time that a program which needs it is run.
- Unwelcome: a crate that has `cc` among its `[build-dependencies]` and would
  have done without is refused with the others.

## Alternatives weighed

- **No script is run, and nothing is turned on.** That is right for most of
  the 22. But it is wrong without a word where it is wrong, and the 13 do not
  compile.
- **A list of what the scripts of known crates say.** Nothing would be run. But
  the list would be of crates by name and version.
- **Cargo runs it.** Cargo can say what a script said. But it has it compiled
  by rustc.
- **It runs in the compiler's own process.** A start of Lisp is saved, a tenth
  of a second. But `std::process::exit` in a script would end the compiler.
