# 0019. A Lisp name comes from one table, and two Rust names never share one

- Status: accepted
- Date: 2026-12-28

## Context

A Rust name becomes a Lisp name by folding: `tide_table` is `TIDE-TABLE`,
and so is `TideTable`. That is what makes a Rust function an ordinary Lisp
function under the name a Lisp programmer expects
([0001](0001-a-rust-function-is-a-lisp-function.md)).

The folding is done in eight functions in six files (`lisp-name`,
`global-symbol`, `claim`, `type-key-name`, `instance-names`,
`instance-name`, `constructor-name` and `module-package-name`), and by
`defstruct` for a struct's accessors. Symbols are interned in ten files.
There is no one place that can say what the Lisp name of a Rust path is,
and the two steps that come next both need one: the library as a tree of
modules, and crates with names.

Two Rust names can come to one Lisp name. A field and a function do:
`Point.x` and `fn point_x` are both `POINT-X`. So do two types
(`HttpServer`, `HTTPServer`) and two constants (`Mb`, `MB`). Some of these
were silently made one; since the fixes of December 2026 every one is
refused, with ``both map to the Lisp name POINT-X; rename one of them``.
That is a valid Rust program refused for a reason that is not Rust's, and
the first of the three is ordinary code.

A function that is named after one of Common Lisp's, `fn gcd`, takes the
name over in its package and says so in a warning each time it is compiled:
also from `clrust run`, where rustc prints nothing and a script that reads
the output finds a line it did not expect.

## Decision

- **Each crate has one table, from what is named to its symbol, and one
  function fills it:** the only one that interns. What is named is an item,
  by its Rust path and its namespace, or something that is made for an item,
  by the item and the part: a struct's accessors, a constructor, a variant,
  a method of an impl, an instance of something generic.
- **The name is today's wherever it is free.** Nothing that the
  documentation gives changes.
- **Where it is taken, what the program wrote keeps it** and what was made
  for the program moves aside; of two that the program wrote, the first
  keeps it. The one that moves has the name with `~2` after it, a character
  that no folded Rust name has, and the compiler says so in a note that
  gives both Rust names. (The names that are made from two types of one
  name are told apart this way already.)
- **A name that is given stays given.** The rule above is about what is
  compiled together: a file, or a line at the prompt. A crate that is
  compiled into again has code that calls its things by the names they
  have, so what comes later moves aside, whichever of the two the program
  wrote. The constructor and the predicate that are made for people to
  call, `MAKE-POINT` and `POINT-P`, are the exception: nothing that is
  compiled calls them, and they give their names up whenever something else
  comes for them.
- **Compiled code takes every name from the table,** so it does not matter
  to it which of two won.
- **A compiled file keeps its names.** What `rust:rust` is compiled to
  defines each thing by the name that it had in the Lisp that compiled the
  file, and says so to the Lisp that loads it, which gives the thing that
  name. Where it cannot, because the thing has another name there already
  or the name is another thing's, the file is refused before anything of it
  is defined.
- **What has no Lisp function has no name in the table.** A struct with
  type parameters has no accessors, and a function with them is no one
  function: the names are those of what is made from them for each set of
  types.
- **The warning about a name of Common Lisp's is given where somebody is
  there to call the function:** at the prompt, in the editor and from
  `rust:rust`. `clrust run`, `test` and `build` do not print it. The note
  about a name that moved aside is given in the same places and for the same
  reason: it is about what to write in Lisp.

## Consequences

- No valid program is refused for its names: the refusals become notes.
  Two fields of one struct that differ by their case are two keywords of
  its constructor as well, `:depth` and `:depth~2`.
- From Lisp a name is still the one that folding gives, except where two
  meet, and there the note says which has it.
- The eight functions become callers of the one, and the question "what is
  this path called" has one answer for the steps that follow.
- Unwelcome: which of two names moves aside depends on what else the crate
  declares, and on what the Lisp compiled before: at the prompt, and
  equally in any Lisp that a file is compiled in after other work. Adding a
  function to a file can move a struct's accessors, with a note.
- Unwelcome: a compiled file from a Lisp where the names fell otherwise is
  refused by a Lisp that has those things already, and has to be compiled
  again there.
- Unwelcome: a program that is run from the command line and names one of
  its own things in a `lisp!` block is told nothing when that name is not
  the one that folding gives.

## Alternatives weighed

**Go on refusing.** Simple, and a name is always the one that folding
gives. But it refuses Rust that rustc compiles.

**Put the kind and the path in every name,** `FN.POINT-X`. Nothing would
ever meet. It gives up the first decision of the project, that a Rust
function is called from Lisp by the name one would guess.

**Keep the case,** `|point_x|` and `|Point|`. Nothing would meet but a
field and a function. Every Rust name written from Lisp would need bars.
