# Contributing

How the compiler works, where things are, how it is tested, and the rules
that keep it honest.

- [Getting set up](#getting-set-up)
- [How it works](#how-it-works)
- [Layout](#layout)
- [The test suite](#the-test-suite)
- [Making a change](#making-a-change)
- [Recipes](#recipes)
- [The rules](#the-rules)

The reasons behind the design are in [the decisions](adr/README.md), one
page each. Read those before proposing to change something that looks odd:
most of the odd things were weighed.

## Getting set up

| Needed for | |
| --- | --- |
| everything | SBCL (2.6.11 is what it is built and tested with) |
| writing a test's expected output, the scores, the benchmarks | rustc (1.100.1) |
| the scorers and their tests, the check of the documentation's links | python3 |
| the time limits of the test suite | perl |
| the Emacs side | Emacs 29 or later; `rlwrap` gives the prompt a history |

There is nothing to install and nothing to build by hand. `bin/clrust`
builds the compiler into `build/clrust-image` when there is none, and again
whenever a file under `src/` or `clrust.asd` is newer than the image. That
takes a few seconds, and what SBCL said meanwhile is in `build/image.log`:
there must be no warning in it.

```sh
bin/clrust eval '()'                      # build the image if it is stale
grep -a -c WARNING build/image.log        # 0
```

`build/` holds everything that is made or fetched: the image, the two
bodies of code that the scores are measured against, the benchmarks'
executables. It is ignored by git and can be deleted.

The compiler can also be worked on from inside a Lisp, which is the pleasant
way. `M-x clrust-slime` (see [the Emacs mode](emacs.md)) gives a Lisp with
clrust loaded from its sources: change a function of the compiler, compile
it with `C-c C-c`, and the next Rust that is compiled goes through it.

## How it works

clrust reads Rust and writes Lisp. SBCL does the rest: it compiles the Lisp
to machine code, and it is the run-time system. So the compiler is a front
end, a set of checks, and a code generator that aims at a language with a
compiler of its own.

```
Rust source
   |  lexer                     tokens
   |  parser, parse-expr        the tree; #[cfg] is answered here (cfg), and
   |                            macro_rules! is expanded here (macros), and the
   |                            macros that are functions are called (proc-macros)
   v
a tree of s-expressions         (:binary :div (:path ("feet") nil) (:lit-int 6 nil))
   |  declare-items             what there is: types, traits, impls, modules
   |  check-item-as-written     what is generic, by its bounds: what its body
   |                            calls is decided, and what no bound promises
   |                            is refused (typeck, generics)
   |  check-item, check-fn      for each function: types are inferred and checked
   |                            (typeck, check-expr, check-control), then moves
   |                            (moves), then borrows (lifetimes, borrows)
   |  check-pending             the instances of generic things that were asked
   |                            for on the way (generics)
   v
the tree, with a type on every node
   |  generate-items            Lisp forms (codegen, gen-*); where a value is
   |                            dropped is worked out here (drops)
   v
Lisp: defun, defstruct, defgeneric, defmethod
   |  install-definitions       each form is evaluated, and SBCL compiles it
   v
machine code in a running Lisp, which calls the runtime (runtime, rt-*)
```

All of it is driven from `src/tools/driver.lisp`: `process` is what the prompt,
`rust:eval` and `rust:load` come down to, and `compile-parsed` is the list
above as code. A few things are worth knowing before reading any one part:

- **A crate is a package and some tables.** The Rust that is compiled into
  one Lisp package is one program: its types, traits and functions are
  recorded against that package, and what is compiled later sees what was
  compiled earlier. That is what lets a single function be compiled again.
  The library is a crate, and so is [each crate that a package
  needs](reference/crates.md), which knows the crates that it depends on by
  the names that its manifest gives them
  ([0029](adr/0029-a-crate-is-compiled-once-into-a-package-of-its-own.md)).
- **A failed compilation changes nothing.** Everything that a compilation
  records goes through an undo log, and an error restores the tables to what
  they were. A program that is refused leaves the crate as it found it.
- **The tree is plain lists.** `(rust:parse "feet / 6")`, or `:ast` at the
  prompt, shows the tree for any source. Types and other findings are kept
  beside the nodes, not in them.
- **Every kind of node is declared**, once, in `src/syntax/nodes.lisp`: its
  fields in their order, and what each holds.
  [The syntax tree](reference/syntax-tree.md) is made from those
  declarations. `defcheck` and `defgen`, which the checker and the back end
  are written with, take a node apart with the fields of its declaration, or
  the compiler is not built; `with-fields` takes one apart by the names of
  its fields. A new kind of node, or a new field, starts there. So does
  anything new that the compiler writes in an item after it is read:
  `defplaced` declares what `place-item` adds, and an item that holds more
  fails the suite.
- **Types are inferred by unification.** A type that is not known yet is a
  variable, `fresh` makes one, `unify` says that two are the same and
  `prune` follows what is known so far.
- **The standard library is a crate, declared in Rust.** Its text is
  `src/library/std.rs` and a file for each module under `src/library/std/`,
  and what reads a program reads it when the compiler is built. So a path
  such as `std::collections::HashMap` is resolved as a path of a program's
  is, and a call of a function of the library's is checked against its
  signature as a call of a program's own is: its types, its bounds, and what
  it lends. What such a function has not is a body. What a call of it
  becomes is said beside it, `#[lisp = "vec-push"]`, or by a `defemit` in
  `src/library/builtins*.lisp`; a few have a body, in Rust, and are compiled
  as a generic function of a program's is. An impl of `From` or of `FromStr`
  names in the same way the function that carries it out. Decisions
  [0024](adr/0024-the-library-is-a-crate-with-rusts-modules.md),
  [0025](adr/0025-a-function-of-the-library-is-declared-in-rust.md) and
  [0026](adr/0026-what-the-library-can-say-in-rust-it-says-in-rust.md) say
  why.
- **Generic code is compiled per use.** `check-pending` and the code
  generator make a function, a struct or an impl for each set of types that
  something asks for, and the name says which: `TALLY<I32>`.
- **And it is checked where it is written first**, once, with each type
  parameter standing for itself and known by its bounds alone
  ([decision 0023](adr/0023-what-a-generic-body-calls-is-decided-by-its-bounds.md)).
  That check is made on a copy of the body, which is thrown away: what
  stays of it is a decision on each call that hangs on a bound, which trait
  the call is of (`decide`), and every instance takes it (`decided-method`).
  A check that is to behave differently there asks `*as-written*`.
- **What is found out about a node is kept beside the tree**, in tables
  that are keyed on the node. Each use of something generic is checked on a
  copy of its tree, and the copy has to know what the reader knew of the
  original: so such a table is made with `define-node-table`, which puts it
  in the register of tables that a copy is carried into. One that is made
  with a plain `defvar` is empty for every copy.
- **The generated Lisp is ordinary Lisp.** `bin/clrust expand FILE.rs` prints
  it, `:expand` at the prompt prints what one item became, and binding
  `rust:*debug-codegen*` to true prints every form as it is installed, and
  lets SBCL's warnings about it through.
- **SBCL compiles under a fixed policy**: `(debug 2) (safety 1) (speed 1)`,
  or `(debug 0) (safety 1) (speed 2)` when overflow checks are off. Safety
  stays on [by decision](adr/0014-keep-lisp-safety-and-live-redefinition.md).
  One thing that `(debug 2)` brings is turned off: SBCL would keep every
  variable that is used once, and the generated code is full of them. A
  function that is one long run of indexed assignments then took a minute to
  compile, or ran the compiler out of memory. So a variable that is used
  once, or that nothing after the place where the program stopped still
  needs, may not show among a frame's variables in the debugger; the
  arguments do, and so do the variables that are still in use.

## Layout

```
bin/clrust, bin/clrust-emacs    entry points
bin/clrust-rustc                clrust for a build script that asks for rustc
bench/                          nine programs to time, and run.py, which times them as rustc builds them and as clrust does
conformance/                    the scores: against Rust by Example, the tests of TheAlgorithms/Rust, and those of three crates
src/runtime/                    what compiled code calls at run time, and nothing of the compiler:
  package                         the packages RUST and CLRUST.RUNTIME, and the crate of the prompt
  runtime, rt-*                   panics, numbers, strings and vectors; then a file for each part of std
  rt-async                        what cuts the body of an `async` block where it waits, and the future that it is then
  rt-main                         what a program starts and ends with: calling main, the exit status, the sizes of the stacks
src/package.lisp                the compiler's package, CLRUST.COMPILER
src/syntax/                     Rust source to s-expressions:
  nodes                           the kinds of node that the tree has, each declared once with its fields
  lexer, parser, parse-expr       the tree
  macros                          macro_rules!: matching a call, writing its tokens
  proc-macros                     procedural macros: calling one, its tokens there and back, and what src/library/proc_macro.rs asks of the compiler
  cfg                             what #[cfg] asks: rust:*cfg*, from Lisp's *features*
src/check/                      type inference and checking:
  types, typeck, check-*          the types, and the checker
  names                           what a thing of Rust is called in Lisp: the one table of a crate's names
  modules                         what a path names from where it is written, who may name it, and the package of each module
  traits                          traits, impls, trait objects, conversions
  generics                        type parameters: a function, struct or impl for each set of types
  unsafety                        what only unsafe code may do: what rustc refuses as E0133
src/library/                    the standard library:
  std.rs, std/                    what it has, declared in Rust, a file for each module: traits, types, impls, functions
  proc_macro.rs                   the crate proc_macro, which is compiled when a macro crate first asks for it
  functions                       where a function of the library's is kept, and what a call of it becomes: defemit
  type-names                      std::any::type_name: where Rust's library has each type
  layouts                         std::mem::size_of: how large rustc would make a value of each type
  builtins, builtins-*            the calls that are more than a call of one function: files and std::io; HashMap; the other collections; ranges; Rc and RefCell; std::time; threads and std::sync; OnceLock and LazyLock; std::process; std::ptr and what goes with it
  declare                         reads std.rs, when the compiler is built, and says what is wrong in it
src/ownership/                  what is refused, and where a value is dropped:
  moves                           a value used after it was moved: what rustc refuses as E0382 and its kin
  lifetimes                       what a signature says of lifetimes: what the value handed back can hold
  borrows                         what is lent, and until when: what rustc refuses as E0502, E0597 and their kin; and what a thread may be given
  drops                           when a value is dropped, and what a closure takes
src/backend/                    s-expressions to Lisp:
  codegen, gen-*                  the forms for expressions, items and traits
  gen-compare, gen-clone, gen-hash  what `==`, the order, `clone` and `hash` are for a type, and what a derive of them writes
  gen-pointers                    what a raw pointer is made of, and how a value of one type is seen as one of another
src/tools/                      what a person or a program starts the compiler with:
  driver                          loading, and the files of modules
  late                            what Lisp calls generic Rust by: types read off values, rust:call, rust:value, rust:do-each
  toml, cargo, crates             a package's Cargo.toml: reading it, choosing crates, versions and features, compiling each in its order
  build-scripts                   a crate's build.rs: running it, obeying what it prints, and answering it as rustc would
  kept                            the crates of a package, once compiled: saving them, and going on from there
  executables                     clrust build: taking the compiler out of the Lisp that compiled the program, and saving that
  macroexpand                     what a macro call writes, shown as Rust
  repl, cli, emacs                the prompt, the command line, SLIME's entry points
emacs/clrust.el, emacs/init.el  the minor mode, and the demo configuration
examples/                       demo.rs, live.rs, interop.rs, macros.lisp, solids.rs + solids.lisp, ring.rs, crew.rs, hold.rs;
                                kafka/ and confluent/, which are for docs/kafka.md and docs/confluent.md
```

and around those:

```
tests/                          the test suite: see below
docs/                           the guides; docs/reference, a page for each part of Rust;
                                docs/adr, the decisions
AGENTS.md                       the short guide for coding agents
COPYING                         the Unlicense
build/                          everything made or fetched; not in git
```

`clrust.asd` has two systems. `clrust/runtime` is `src/runtime/`, which
loads by itself. `clrust` is the compiler, which needs the runtime: its files
are listed in the order they are loaded, which is the pipeline's order, and
the command line is last.

### Three packages

| | |
| --- | --- |
| `RUST` | the interface: the 61 names that a Lisp program uses, `rust:eval`, `rust:some`, `rust:*cfg*`. Nothing else is in it |
| `CLRUST.RUNTIME` | what compiled Rust calls while it runs. What it exports is what compiled code may use: about 1,200 names, in one list in `src/runtime/package.lisp` |
| `CLRUST.COMPILER`, also called `CLRUST` | everything else: the compiler, the prompt, the command line, the editor's entry points |

The compiler's package uses the other two, so `clrust::name` reaches the
compiler's own names and everything that the runtime exports. A name of the
runtime's that is not exported is written `clrust.runtime::name`.
[The decision](adr/0018-the-runtime-is-a-package-and-a-system-of-its-own.md)
says why the line is drawn there, and two checks of the suite hold it:
compiled code uses nothing of the runtime's that is not exported and nothing
at all of the compiler's, and the runtime loads with no compiler there.

## The test suite

```sh
tests/run.sh             # 899 checks
tests/run.sh NAME        # one Rust program, by its name
tests/run.sh --rustc     # first write the expected output again, with rustc
tests/run.sh --rustc NAME
tests/emacs.sh           # 63 checks through a real SLIME session, in batch
```

The idea of all of it: **rustc says what is right.** A Rust program in the
tests is valid Rust, or a Rust program that rustc refuses, and what clrust
has to do with it is what rustc did. Nobody writes an expected output by
hand.

`tests/*.rs`, `tests/files/*.rs`, `examples/demo.rs`, `examples/solids.rs`,
`examples/ring.rs`, `examples/crew.rs` and `examples/hold.rs` are valid Rust.
Each is compiled by
rustc and by clrust, and the two must agree on standard output, exit status
and panic message. (A program in `tests/files/` has modules in files of
their own, in the directories beside it.) A `tests/NAME.args` holds the
arguments a program is run with, one to a line, and a `tests/NAME.stdin` what
it reads from standard input. Each
program runs in an empty directory of its own, so the files it makes are its
alone. The expected output was recorded on macOS. Where rustc's program prints
something else on Linux, as the number of an error or the last digit of a sine,
that is in `tests/NAME.linux.expected`, which `tests/run.sh --rustc NAME` writes
when it is run there. (The digits are those of Debian 13's C library.)
The programs that start threads are
written so that what they print does not depend on which thread gets there
first. (To write the expected output of `sys_stack_overflow` and
`sys_thread_overflow` again is to run rustc's programs out of stack, and
macOS files a crash report for each.) `tests/syn_text_crlf.rs` and
`tests/files/syn_ledger/mod.rs` begin with a byte-order mark and end their
lines with CR LF, which is what they are there to test: `.gitattributes`
tells git to leave them so, and an editor has to be told the same.

Nothing is waited for without end: a program has two minutes, and so has the
transcript of the prompt; the checks that load a whole Lisp have five times
that. What is not over by then is stopped, with all that it started, and has
failed. `CLRUST_TEST_SECONDS=30 tests/run.sh` gives a program half a minute,
and `0` as long as it takes. (This needs perl. Where there is none, nothing
is timed.)

`tests/refuse/*.rs` are not valid Rust: each is full of mistakes that rustc
refuses, a function to a mistake. Its `.expected` file has what rustc says of
them, a line for each error: the error's number, the line and column it
points at, and its first line. clrust has to refuse the program with the same
list, twice: asked to expand it, when it reads the file as the prompt reads
its lines, and asked to run it. `--rustc` asks rustc for the list again. A
`.said` file beside it
has every word that clrust prints: the lines under each error are clrust's
own.

`tests/unit/*.rs` are programs with tests in them. `rustc --test` builds
each, and its `.expected` file has what that program says of its tests, once
for each line of a `.args` file: the names to look for, `--ignored` and the
like. `clrust test` has to say the same, and exit with the same status. Two
things are left out of the comparison: how long the tests took, and where a
panic was. `tests/unit/refuse/*.rs` are programs whose tests rustc will not
build, which `clrust test` has to refuse with the same errors.

`tests/crates/NAME/` holds packages of cargo's, and `tests/crates/NAME.in`
what is asked of them, a line for each time: to run one, to test one, with
which features, or which crates one needs. `--rustc` asks cargo, offline.
`tests/crates.lisp` asks clrust what `cargo tree` says. The packages in
`tests/crates/turned-away/` are refused, by lines of `tests/cli.in`.

`tests/kept.sh` runs one of those packages, `mooring`, again and again, and
looks at [what is kept](reference/crates.md#what-is-kept-between-runs) of
it: whether its crates are compiled again when something has changed that
matters to them, and only then. One of them has a build script that writes a
line to a file each time that it is run. `tests/kept_by_path.sh` does the same
with the crate that `mooring` has by its path, whose build script it makes take
as long as is needed for an image to be made.

`tests/interop.lisp`
covers what rustc cannot: calls in both directions, restarts, macros
written in Lisp and what Rust's own write, as Lisp and the editor ask for it,
redefinition, traits as generic functions, generics as Lisp sees them,
files, streams and hash tables shared between Lisp and Rust, what Lisp owns
and drops, durations and the environment, threads that Lisp starts and
threads that Rust starts, what is made once and what each thread has of its
own, where a child process's output goes, the packages of a program's
modules and what they export, a program in several files, tests run from
Lisp, the types that the generated Lisp declares its numbers to be, loops
that have to allocate nothing, the arithmetic of each integer type at its
edges, and what `rust:*cfg*` and `rust:*args*` decide.
`tests/repl.in` is a transcript of the prompt. `tests/cli.in` has command
lines that clrust has something of its own to say about: a file that is not
there, a directory, a word that is no command, and a program in a directory
whose name, `[aft]`, Lisp would read as a pattern. `tests/compiled.lisp` is Rust
inside a Lisp file, which is compiled to a fasl in one Lisp and loaded into
another, where what it defines has to have the names that it had in the
first. `tests/contract.lisp` compiles the programs of `tests/`,
`tests/files/`, `tests/unit/` and `examples/` to their Lisp, those of
`tests/unit/` a second time with their tests, and looks at the names in it:
one of the runtime's has to be one that the runtime exports, and one of the
compiler's has to name nothing there, since it can only be a variable that
the compiler wrote. Lisp that is written only where something was defined
before, which no program compiled once shows, it looks at case by case.
`tests/runtime-alone.lisp` then loads the runtime into a Lisp with no
compiler, which has to go without a warning, and looks there for every name
that the first check found. `tests/nodes.lisp` parses the programs of
`tests/`, `tests/unit/`, `examples/` and `bench/`, and those of the two
`refuse/` directories that the parser takes, and goes through each tree:
each node has to be of a kind that `src/syntax/nodes.lisp` declares, with
the fields that it is declared with, and each kind that is declared has to
be made by one of the programs. Then it compiles those that are to compile,
and those of `tests/files/`, and goes through each tree again as the
compiler leaves it. It checks as well what is said of a tree that is wrong,
and that [the page of the tree](reference/syntax-tree.md) is what the
declarations give.

`tests/impls.lisp` holds [the table of impls](reference/traits.md#one-table-of-impls)
to rustc's. `tests/impls.expected` has what rustc says of 78,765 pairs of a
type and a bound of the library's, 267 types by 295 bounds: for each bound
the types that meet it, and for 575 of the pairs that do not hold, the
number and the first line of rustc's error. `python3 tests/impls.py` writes
that file, by giving rustc one program that asks every pair, and is run when
a type or a bound is added to its lists. The check asks the compiler each
pair as a program asks it, `fn need<T: ?Sized + BOUND>() {}` called with
the type, and the two have to agree: four pairs differ and are listed in
the check with the reason, as are two that are said in other words, and one
that is listed and differs no longer fails it. `CLRUST_IMPLS=all` prints
every pair that differs, and not the first forty. Then it writes, for each
of 3,468 impls of the 56 traits that a program uses by writing something (an
operator, a conversion, an index, a `{}`), the function that uses it, which
has to compile: eleven that do not are listed with the reason. It moves a
value of each of the 168 types that are not `Copy` twice, which has to be
E0382, but for the three kinds of `&mut` that are listed. And before all
that it looks at what reading `src/library/std.rs` has left in the compiler,
since each start of the compiler would carry it: inference
variables, the trees of impls that nothing is made from, and room in the
parser's tables. [Known gaps](known-gaps.md) has what the four lists hold.

`tests/std_paths.lisp` holds the library's paths to rustc's. Of everything
that the library's text declares, and of what it only knows by name, it asks
the compiler whether a `use` of it names anything, through each of `std`,
`core` and `alloc`; whether the name alone does, as what the prelude has
does; and how many types a type or a trait takes. `tests/std_paths.expected`
has rustc's answers to those 4,572 questions, and `python3 tests/std_paths.py`
writes it. The two have to agree but for 31, which are listed in the check
with the reason.

`tests/std_sigs.lisp` holds its signatures to rustc's. It makes of each
function that the library declares a line of Rust, which compiles only if
Rust's library has that function, at that path, taking and giving those
types under those bounds:

```rust
fn q<T>() where T: Default {
    let _: fn(Option<T>) -> T = <Option<T>>::unwrap_or_default;
}
```

and of each bound the same line without it, which rustc has to refuse. That
is 2,976 functions and 692 bounds, with 135 constants besides;
`tests/std_sigs.expected` has what rustc said, which
`python3 tests/std_sigs.py` writes, and five that differ are listed with
the reason. It finds a declaration that takes what Rust's does not. One that
takes less than Rust's it does not find.

`tests/executables.sh` builds 21 of the programs into executables, one or two
for each part of the runtime, and each has to do what it does when it is run from
its source. [There is no compiler in an executable](compiler-guide.md#executables),
so what the runtime still asks of it is missed there and nowhere else. Four more
programs, which are in the script, look for the compiler, and the two that name
it have to find it. `tests/executables.sh all` builds all 623 programs, which takes four
minutes. `conformance/test_run.py` checks the first of
[the three scorers](conformance.md): how it tells that a program prints in no
one order, and how it compares what such a program printed.
`conformance/test_algorithms.py` checks the second: which files it
takes, and how it sets what two test runners said against each other.
`conformance/test_crates.py` checks the third: which file of a crate it will
unpack, and what it reads in a manifest. All three are run where there is a
python3.

`tests/terminal.py` gives two programs that start others a terminal of their
own, which nothing else in the suite has. What shares a terminal with the
program that started it has to be able to read from it, and a program that a
shell has in the background is not to be stopped for starting one.

`tests/docs.py` follows every link between the pages of the documentation,
and to a heading where a link names one, and `tests/test_docs.py` checks
that script. A page that is moved or a heading that is reworded fails the
suite until what points at it is put right.

## Making a change

Test first, and rustc's answer before clrust's.

1. **Write the Rust that should work**, as a new program in `tests/`, or as
   a function added to one that is about the same subject. Make it print what
   shows the behaviour. Its name must not be that of any other program in
   `tests/`, `tests/files/`, `tests/refuse/` or `tests/unit/`.
2. **Ask rustc**: `tests/run.sh --rustc NAME` compiles it with rustc, runs
   it, and writes `tests/NAME.expected` (and `tests/NAME.panic`, if it
   panicked). If rustc will not compile the program, the program is wrong.
3. **Watch it fail** under clrust, for the reason you expect:
   `tests/run.sh NAME`.
4. **Change the compiler** until it passes.
5. **Run all of it**: `tests/run.sh`, and `tests/emacs.sh` if the change
   could reach the editor. Check that `build/image.log` has no warning.
6. **Say it in the documentation**: the page of the
   [reference](reference/README.md) that covers the subject, and
   [known gaps](known-gaps.md) if something was left out, or was there and
   is now closed.

For something that rustc refuses, the test is a program in `tests/refuse/`,
with a function for each mistake. `tests/run.sh --rustc NAME` writes its
`.expected` from what rustc said: the number of each error, the line and
column, and its first line. clrust has to give the same list.

For what rustc knows nothing of, the calls between Lisp and Rust, restarts,
redefinition, what Lisp sees of a value, the test is a `check` in
`tests/interop.lisp`. A Rust function in that file that is compiled without
`:package` lands in the test's own package, so do not give one the name of
a Common Lisp function.

## Recipes

**A method of the standard library that is missing.** Declare it in the
file of its module under `src/library/std/`, in the `impl` of its type, with
the signature that it has in Rust. What a call of it becomes is said in one
of three ways. Where it is a call of one function of the runtime, with the
same arguments, the declaration names that function:

```rust
#[lisp = "str-trim"]
pub fn trim(&self) -> &str;
```

Where it is more than that, or hangs on the types, the declaration stands
alone, and a form is made for it in `src/library/builtins*.lisp`, under its
path. `(elt "T")` asks which type the call has for `T`; `v` is the form of the
receiver:

```lisp
(defemit "std::vec::Vec::clear" ((elt "T")) (v)
  (dropping-call elt 'vec-clear 'vec-clear-dropping v))
```

And where Rust says it as well as Lisp would, it has a body:

```rust
pub fn is_none_or<F: FnOnce(T) -> bool>(self, passes: F) -> bool {
    match self {
        None => true,
        Some(held) => passes(held),
    }
}
```

The body is written in our own words, as everything here is, and not taken
from Rust's library. A declaration with none of the three stops the build,
and `build/image.log` says which. Nothing is to be said of what the method
lends or of what it asks of its types, since the signature says it.

If the name stands in an `unsupported!` of the file, take it out there. Then
`python3 tests/std_sigs.py` asks rustc whether it has that function, and for a
new path, a type or a function of a module, `python3 tests/std_paths.py` asks
about that. Both are quick, and rewrite only their own `.expected`. A
function of the runtime that is new has to be added to the exports of
`CLRUST.RUNTIME` as well, in `src/runtime/package.lisp`: until it is, the
compiler's `str-trim` is another symbol, and the suite says so. Check the
result against rustc at the edges: an empty string, a character that is not
ASCII, an index at the end.

**An impl of the library's that is missing.** It is a line of the same
files, `impl<T: Clone> Clone for Vec<T> {}`. With no functions in it, it says
that what the trait's methods do for the type is built in; one that is generic
may have them, in Rust, as `impl<T> Future for Ready<T>` has in
`src/library/std/future.rs`.
`python3 tests/impls.py` asks rustc about it, once its type and its trait are
in the lists of that script.

**A panic.** Its message has to be rustc's, word for word, since the tests
compare them. Signal it with one of the functions in `src/runtime/runtime.lisp` that
offer restarts, so that it can be answered:
[a panic is a condition](lisp-interop.md#a-panic-is-a-condition).

**An error.** `rust-error` takes the node that is wrong and the message.
Where rustc has a number for the mistake, give it rustc's number and first
line, and point at the line and column that rustc points at: a test in
`tests/refuse/` holds it to that.

**A score that went down.** `conformance/run.py PART`,
`conformance/algorithms.py PART` or `conformance/crates.py NAME` shows why
each failing program of a part fails, and rewrites nothing. See
[conformance](conformance.md).

**Something slow.** `bench/run.py` times nine programs against rustc, and
SBCL's profiler names the Rust functions that the time goes to:
[how fast it is](performance.md) and
[where the time goes](beyond-rust.md#everything-is-open-to-look-at).

## The rules

- **rustc is right.** Where clrust does something else, either clrust is
  wrong or the difference is written down in [known gaps](known-gaps.md).
  The checks of moves and borrows must never refuse a program that rustc
  compiles: where they cannot be sure, they let it through.
- **Tests and examples are written for this project.** clrust is in the
  public domain. Rust's documentation, Rust by Example, TheAlgorithms/Rust
  and the crates of crates.io are not, so nothing of theirs is copied or
  adapted into `tests/`, `examples/` or the documentation, however small. What is learnt from one
  of their programs is tested with a program of our own.
- **Nothing is vendored.** The scorers fetch what they measure against into
  `build/`, and it stays there.
- **No dependencies.** The compiler needs SBCL and nothing else: no
  Quicklisp, no library. The modules that come with SBCL are SBCL, and
  `sb-posix` and `sb-bsd-sockets` are used. The scripts need python3's standard
  library and no more.
- **A check that passes has been seen to fail.** A new test is run before
  the change that it is for, and fails for the right reason.
- **A number in the documentation is one that was measured.** The scores in
  the README are rewritten by the scorers. The counts of checks on this page
  and the timings in [how fast it is](performance.md) are put in by hand,
  from a run.
- **A decision is written down.** A change to something that
  [a decision](adr/README.md) settled comes with a new decision that says
  what changed and why, and the old one is marked as superseded.

A commit says in its title what the compiler does now that it did not,
as a sentence. Its message lists what was added and what was fixed, each
checked against rustc, says what was left out, and ends with the scores as
they stand.

---

[All the documentation](README.md)
