# AGENTS.md

A guide for coding agents working in this repository. People should start
with the [README](README.md) and [docs/contributing.md](docs/contributing.md),
which this page condenses.

## What this is

clrust compiles Rust to Common Lisp. Each Rust `fn` becomes an ordinary Lisp
function, which SBCL compiles to machine code. The compiler is written in
Common Lisp, runs on SBCL only, and has no dependencies. `src/` is about
79,000 lines, 9,000 of them the standard library's declarations, in Rust.

rustc is the judge of everything. A Rust program in the tests is run by
rustc and by clrust, and the two have to agree.

## Commands

```sh
bin/clrust FILE.rs [ARGS...]      # compile and run
bin/clrust test FILE.rs           # run its #[test] functions
bin/clrust expand FILE.rs         # print the Lisp it compiles to
bin/clrust eval 'RUST'            # one expression or some statements
bin/clrust test DIR               # a package of cargo's, given as a file is; run, build and expand too

tests/run.sh                      # the whole suite: 948 checks, some two minutes
tests/run.sh NAME                 # one Rust program of the suite, or the packages of tests/crates/NAME
tests/run.sh --rustc NAME         # write NAME's expected output again, from rustc
sbcl --noinform --non-interactive --load tests/interop.lisp    # the Lisp-side checks alone
sbcl --noinform --non-interactive --load tests/impls.lisp      # the library's impls against rustc's, alone
python3 tests/impls.py            # write tests/impls.expected again, from rustc
python3 tests/std_sigs.py         # the same for tests/std_sigs.expected: the library's signatures
python3 tests/std_paths.py        # the same for tests/std_paths.expected: the library's paths
python3 tests/docs.py             # every link between the pages
tests/kept.sh                     # what is kept of the crates that a package needs, alone
tests/kept_by_path.sh             # the same of those that it has by their path
tests/executables.sh [all|NAME]   # programs built into executables and run: some, all or one
python3 tests/terminal.py         # programs that start others at a terminal, alone
tests/emacs.sh                    # the Emacs side; only on a machine doing nothing else
```

`bin/clrust` rebuilds the compiler image by itself when `src/` has changed.
After a build, `grep -a -c WARNING build/image.log` must print 0.

## Where things are

| | |
| --- | --- |
| `src/syntax/`: `nodes`, `lexer`, `parser`, `parse-expr`, `macros`, `proc-macros`, `cfg` | Rust source to a tree of s-expressions; `nodes` declares every kind of node that the tree has; `macro_rules!`, the macros that are functions of a crate, and `#[cfg]` are dealt with here |
| `src/check/`: `types`, `names`, `typeck`, `check-*`, `traits`, `generics`, `objects`, `modules`, `unsafety` | type inference and checking; `names` is what each thing of Rust is called in Lisp; `unsafety` is what only `unsafe` code may do |
| `src/ownership/`: `moves`, `lifetimes`, `borrows`, `drops` | ownership: what is refused, and where a value is dropped |
| `src/backend/`: `codegen`, `gen-*` | the tree to Lisp forms |
| `src/library/`: `std.rs`, `std/`, `proc_macro.rs`, `functions`, `builtins*.lisp`, `layouts`, `type-names`, `declare` | the standard library: its modules, types, traits, impls and functions, declared in Rust and read when the compiler is built; and what a call of a function becomes, where its declaration does not say so |
| `src/runtime/`: `runtime`, `rt-*` | what compiled code calls when it runs, and what a program starts and ends with (`rt-main`); it needs nothing of the compiler |
| `src/tools/`: `driver`, `late`, `toml`, `cargo`, `build-scripts`, `kept`, `crates`, `executables`, `repl`, `cli`, `emacs`, `macroexpand` | loading, what Lisp calls generic Rust by, `Cargo.toml`, the crates that a package needs, their build scripts and what is kept of them, `clrust build`, which takes the compiler out, the prompt, the command line, the editor's entry points |
| `src/runtime/package.lisp`, `src/package.lisp` | the three packages: `RUST`, the 61 names that a Lisp program uses; `CLRUST.RUNTIME`, whose exports are what compiled code may use; `CLRUST.COMPILER`, also called `CLRUST`, the rest |
| `tests/` | `*.rs` valid programs; `refuse/` programs that rustc refuses; `unit/` programs with tests; `crates/` packages of cargo's; `interop.lisp`; `repl.in`; `cli.in` |
| `conformance/`, `bench/` | the three scorers and their reports; the benchmarks |
| `docs/` | the guides, `docs/reference/` by subject, `docs/adr/` the decisions |
| `build/` | everything made or fetched; not in git |

[docs/contributing.md](docs/contributing.md#how-it-works) has the pipeline
in order, and [docs/adr/](docs/adr/README.md) has why it is built this way.
Read the decision that covers a part before redesigning it.

## Making a change

1. Write the Rust that should work as a test: a new program in `tests/`, or
   in `tests/refuse/` if it is something rustc refuses, or a `check` in
   `tests/interop.lisp` if rustc knows nothing of it.
2. `tests/run.sh --rustc NAME` writes the expected output from rustc. Never
   write or edit a `.expected` file by hand. It is from macOS; where rustc's
   program prints something else on Linux, the same command writes
   `NAME.linux.expected` there.
3. `tests/run.sh NAME` has to fail, for the reason you expect.
4. Change `src/` until it passes.
5. Run `tests/run.sh` in full, and check the image log for warnings.
6. Update the page of `docs/reference/` that covers the subject, and
   `docs/known-gaps.md` if a gap was opened or closed.

## Rules

- **rustc is right.** What a program prints, its panics included, is rustc's,
  word for word. An error that rustc numbers has rustc's number, line and
  column; `tests/refuse/` compares its first line as well. Beyond that, what
  the compiler says need only be close to what rustc says: do not spend effort
  on its labels, its notes or how it spells a type. A difference in what a
  program does is written in `docs/known-gaps.md`.
- **Never refuse what rustc compiles** in the checks of moves and borrows.
  Where a check cannot be sure, it lets the program through. Do not make a
  test pass by loosening a check for everything else.
- **Everything in `tests/`, `examples/` and the documentation is original.**
  The project is in the public domain and Rust's documentation, Rust by
  Example, TheAlgorithms/Rust and the crates of crates.io are not. Never
  copy or adapt their code, not even a short example. What is under `build/` is there to be measured
  against and read, and for nothing else.
- **No dependencies**: no Quicklisp, no Lisp library, nothing outside
  python3's standard library in the scripts. SBCL's own modules are no
  dependency: what SBCL has is used before anything is written, and
  [decision 0039](docs/adr/0039-what-sbcl-has-is-used.md) says what was
  looked at.
- **Do not commit or push unless asked**, and work on a branch.

## Things that go wrong

- **`tests/run.sh --rustc` with no name rewrites every expected file.** Give
  it a name unless that is what you mean.
- **A scorer with no argument rewrites tracked files**: `README.md`,
  `docs/conformance.md`, its report and its `.tsv` files. To look into a
  failure, give it a part to run: `conformance/run.py trait/`,
  `conformance/algorithms.py sorting/`, `conformance/crates.py heck`.
  `conformance/run.py '#'`, `conformance/algorithms.py ''` and
  `conformance/crates.py ''` run everything and write nothing.
- **Do not edit `src/` or `tests/` while the suite or a scorer is running**:
  the next `bin/clrust` that it starts rebuilds the image under it.
- **Do not start several `bin/clrust` at once straight after editing
  `src/`**: each would try to build the image. Run one first.
- **A source file that was changed and put back can leave a stale compiled
  file**, since file times are compared to the second. If a result makes no
  sense after an edit was undone, `touch src/runtime/package.lisp` and build
  again.
- **Try a deliberately broken compiler on a copy** of the repository, never
  in the working tree: mutation testing, or seeing what a check catches.
- **Names of test programs are shared** by `tests/`, `tests/files/`,
  `tests/refuse/`, `tests/unit/` and `tests/crates/`: a new one must be new in
  all five.
- **In `tests/interop.lisp`, a Rust function without `:package` lands in the
  test's own package**, which uses `CL`. A function named after one of
  Common Lisp's takes that name over.
- **Inside `src/`, `eval`, `load`, `some`, `macroexpand` and `macroexpand-1`
  are clrust's own.** Both packages take them from `RUST`: write `cl:eval`
  for Lisp's.
- **A function of the runtime that compiled code is to call has to be
  exported** from `CLRUST.RUNTIME`, in `src/runtime/package.lisp`. The
  compiler's package uses the runtime's, so a name that is not exported there
  is a new symbol of the compiler's, and the call is to nothing. The suite
  says so (`tests/contract.lisp`), and also when compiled code names
  something that the compiler defines: a variable in a template of the
  compiler that has the name of one of its functions counts, and is to be
  called something else.
- **Nothing in `src/runtime/` may call the compiler.** The runtime is loaded
  by itself in the suite (`tests/runtime-alone.lisp`), and a function that is
  not there is a warning, which fails it.
- **What a macro of the runtime writes may be cut** (`src/runtime/rt-async.lisp`):
  in an `async` block its expansion is taken apart where there is an `.await` in
  it. A form of Lisp's that cannot be, as a `catch` or the binding of a special
  variable around a wait, is an error when the block is compiled. So what such a
  macro is given has to be worked out before it binds anything.
- **The `rust>` prompt checks each line when it is entered**, so a test of
  the prompt cannot lean on a later line to settle a type.
- **A table that is keyed on a node of the syntax tree is made with
  `define-node-table`** (`src/syntax/parser.lisp`). Generic code is checked on
  copies of its tree, and a table made with a plain `defvar` knows nothing
  of a copy.
- **A kind of node, and each of its fields, is declared in
  `src/syntax/nodes.lisp`.** A node that the parser makes and no declaration
  covers fails the suite (`tests/nodes.lisp`), and so does a kind that is
  declared and that no test program makes. What the compiler writes in an
  item after it is read is declared there as well (`defplaced`), and a
  macro written in Lisp is handed items with that in them. A `defcheck` or
  `defgen` whose fields are not those of the declaration stops the build.
  After a declaration has changed, `docs/reference/syntax-tree.md` is
  written again:
  `CLRUST_NODES_PAGE=write sbcl --noinform --non-interactive --load tests/nodes.lisp`.
- **`src/library/std.rs` and the files under `src/library/std/` are read
  when the compiler is built.** A mistake in them stops the build, and what is
  wrong is said in `build/image.log` and nowhere else
  (`grep -a -A1 '^error' build/image.log`).
- **A function of the library is declared there with Rust's signature**, and
  says what a call of it becomes: `#[lisp = "vec-push"]`, a `defemit` in
  `src/library/builtins*.lisp`, or a body in Rust. rustc is asked about each
  signature (`tests/std_sigs.lisp`) and each path (`tests/std_paths.lisp`):
  after a declaration was added or changed, run the script that writes the
  `.expected`. What Rust's library has and clrust has not is listed by name
  in an `unsupported!` of its module, and comes out of it when it is made.
- **An impl of the library's is declared there too, and says by having no
  functions that what it does is built in.** One that is generic may have them,
  in Rust, as `impl<T> Future for Ready<T>` has. One
  of `From` or `FromStr` may name the function of the runtime that does what it
  says, `#[lisp = "ipv4-from-octets"] impl From<[u8; 4]> for Ipv4Addr {}`. It
  is one that Rust's library has, written out in our own words from what rustc
  answers: the suite asks the compiler over 120,000 pairs of a type and a bound
  (`tests/impls.lisp`) and compares with rustc's answers in
  `tests/impls.expected`, which `python3 tests/impls.py` writes. A pair that
  has to differ is listed in the check with the reason, and in
  `docs/known-gaps.md`. The check also fails if declaring the library
  leaves something in the compiler that only the reading needed, since
  every start of it would carry it.
- **There is no compiler in an executable** (`src/tools/executables.lisp`). What
  the runtime asks of the compiler through a symbol's properties, a special
  variable or a record of a type is gone there, and only a program that was
  built shows it: after a change to what the two share, run
  `tests/executables.sh all` (four minutes, for the system looks at each new
  executable before its first start).
- **`tests/syn_text_crlf.rs` and `tests/files/syn_ledger/mod.rs` begin with
  a byte-order mark and end their lines with CR LF on purpose.** Do not
  write them again with a tool that tidies either. So does
  `tests/files/charts/legend.txt` hold a CR LF.

## The documentation

| | |
| --- | --- |
| [README.md](README.md) | the summary; its two score lines are rewritten by the scorers |
| [docs/compiler-guide.md](docs/compiler-guide.md) | clrust as a Rust compiler |
| [docs/repl.md](docs/repl.md), [docs/emacs.md](docs/emacs.md), [docs/tour.md](docs/tour.md) | the prompt, the editor, the demo |
| [docs/beyond-rust.md](docs/beyond-rust.md), [docs/lisp-interop.md](docs/lisp-interop.md) | what Lisp brings, and the two languages together |
| [docs/reference/](docs/reference/README.md) | a page for each part of Rust |
| [docs/known-gaps.md](docs/known-gaps.md) | what is missing or different |
| [docs/conformance.md](docs/conformance.md), [docs/performance.md](docs/performance.md) | the scores, the timings |
| [docs/contributing.md](docs/contributing.md), [docs/adr/](docs/adr/README.md) | how it works, and why |

Every example in the documentation was run before it was written down, and
its output pasted from the run. Keep it so: an example that was not run does
not go in. `tests/docs.py` checks the links, and is part of the suite.
