# 0036. What a package needs is compiled once, and kept

- Status: accepted
- Date: 2027-01-01

## Context

Each run of a package compiles again every crate that it needs, and runs their
build scripts again. For a program with `#[derive(Serialize, Deserialize)]` that
is 16 of 17 seconds, and for one with `#[derive(Error)]` 8 of 8.

clrust is itself a saved image of a running Lisp, of 75 MB, that starts in
20 ms.

## Decision

- **When the crates that a package needs have been compiled, the image is
  saved**, in `target/clrust/kept/`. The next `run`, `test`, `build`, `expand` or
  `repl` goes on from there.
- **It is of the crates that do not change**: those from cargo's registry or
  `vendor/`, unless one of them needs a crate that is given by its path. Such a
  crate, and the package itself, are compiled each time, as before.
- **Beside it is written what it is of**: which clrust, which versions, which
  features, whether for `--release`, and what the crates and their build scripts
  asked of the environment. Where any of that is another, so is the image. This
  is what cargo looks at, and like cargo clrust does not see that a file in
  `vendor/` was edited.
- **Four images of a package are kept, and the oldest goes.** To run it and to
  test it may need different crates, and each may be for `--release`. Those that
  another clrust made go at once, and `cargo clean` deletes them all.
- **Another clrust compiles and saves**, since a Lisp that saves itself ends.
  The one that was asked waits for it, and then becomes what was saved, with
  `execv`: the same process, which has read nothing and printed nothing yet.
- **An executable carries no macro crate**, and nothing that only reading the
  source needed. `clrust build` lets go of those before it saves the program.

## Consequences

- The program with `serde` takes 1.5 s where it took 17, all of it its own, and
  the one with `thiserror` 0.3 where it took 8. A package with three crates of a
  few lines takes 0.12 s where it took 0.3.
- Their executables are of 178 and 124 MB, where they were of 322 and 178.
- Unwelcome: the first run takes longer, by 1 to 3 seconds. About half of that is
  macOS, which looks at a new executable when it is first started.
- Unwelcome: 72 MB for each image, 241 with `serde` in it.
- Unwelcome: a Lisp that is already running cannot take in an image. It knows
  what it has compiled itself, so from Lisp and in Emacs the crates are compiled
  once in each session.
- What the build script of a crate that is given by its path needs is compiled
  each time, as the script is.

## Alternatives weighed

- **A compiled file for each crate, as rustc has.** Packages could share them,
  and a running Lisp could load them. But all that the compiler knows of a
  crate, its types, traits, macros and generic bodies, would have to be written
  out and read back, and each table that was forgotten would be a mistake that
  shows only on the second run. It can still be done later.
- **A process that keeps the macros and is asked for each.** Then Emacs would
  have it as well. But the other crates would still be compiled each time.
- **One image for a package**, as this was first written down. Where the tests
  need a crate that the program does not, going from `run` to `test` and back
  would have compiled everything at each turn.
