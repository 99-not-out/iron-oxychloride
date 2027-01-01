# 0042. What a package has by its path is kept too

- Status: accepted
- Date: 2027-01-01

## Context

The crates that a package needs from cargo's registry are compiled once, and the
image is saved ([0036](0036-what-a-package-needs-is-compiled-once-and-kept.md)).
Those that it has by their path are compiled at every run. That was right for the
few lines that such a crate had in what was tried until then.

Most larger projects are workspaces, of crates that have each other by path. And
Confluent's Kafka client, which is given by its path, takes three and a half
minutes of each run of a program of a hundred lines, with nothing changed.

## Decision

- **There is a second image, of the crates given by path as well.** It is made
  from the first, and is beside it in `target/clrust/kept/`. The package itself is
  compiled each time, as before.
- **It is saved only where that pays**: when compiling those crates took more than
  three seconds. Somebody who edits a small crate and runs the program again
  should not have 72 MB written each time.
- **Nobody waits for it.** When the crates are compiled, the process forks. The
  child saves itself and ends, and the program is compiled and run meanwhile. A
  run that starts before the image is there does without it.
- **It is of the files that were read**, each with its size and its date: the
  modules, the `Cargo.toml`, what `include!` and its like name, and what a build
  script says to look at, or all files of the package where it says nothing, which
  is cargo's rule. Where one of them is another, the crates given by path are
  compiled again, from the first image on. A date is in whole seconds, so nothing
  is kept of a file that was written in the second that it was read in.
- **Warnings are kept with it, and said again**, as cargo does.
- **What nobody asks for again is let go of before either image is saved**: the
  text of the files, which was for quoting a line in an error; the bodies of
  functions that are neither generic nor provided by a trait; where each part of
  those was written; and the Lisp form that SBCL keeps of each function.
- **Two such images are kept of a package**, where of the first kind there are four.

## Consequences

- The client's example starts in a tenth of a second with all of the client there,
  where that takes three and a half minutes to compile. What is left is the
  program's own.
- The fork was tried with an image of 1 GB, which is what the client is before
  anything is let go of. The program went on after 0.12 s, and the child was done
  after 6. macOS looked at the new image for 4.6 s when it was first started.
- Of that 1 GB, 122 MB are texts, 95 MB SBCL's forms, 59 MB bodies that nobody
  compiles again, and the places of their parts come on top. I expect some 600 MB
  to be left.
- A change to one of those crates compiles all of them again, as now.
- Unwelcome: an edit that keeps both the size and the second of a file is not
  seen. cargo has the same hole, with a finer clock.
- Unwelcome: the client as the package itself, for its own tests, is compiled each
  time. Only what a package needs is kept.

## Alternatives weighed

- **Going on from the last image, and compiling only the crates that changed.** An
  Emacs session does that within one Lisp, so it would work. But each round leaves
  something of the one before, and a mistake would show only after some edits. It
  can be added when a workspace asks for it.
- **The digest of each file in the place of its date.** SBCL has `sb-md5`. The
  client is 28 MB in 1,300 files, which would be read at every start. To ask for the
  dates of all of them takes 5 ms.
- **Always saving it, and waiting**, as is done for the first image. It makes the
  common case, a small crate that is being edited, slower than it is now.
