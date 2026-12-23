# Conformance

**Rust by Example: 171 of 253 programs run identically (68%).**

A program is a Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example) at commit `dcc14f9`; a block with no
`fn main` gets one, as rustdoc would give it. It counts when rustc (1.100.1) compiles it and it
then prints the same thing twice. It passes when clrust gives the same output and exit
status, and the same panic message if Rust panicked.

The book leaves a line that Rust rejects in many examples, for the reader to comment out.
Where rustc points at a line and the book has FIXME, TODO or Error beside it, the line is
commented out first; 14 programs count that way.

75 of the 253 print nothing. For those, passing only means that clrust accepts the program
and it ends quietly; 43 of them do.

`conformance/run.py` measures all this and rewrites this page. `results.tsv` has the verdict
on each program, and `conformance/run.py trait/` runs part of the book and shows what went
wrong in each failure.

## What stops the rest

Each failing program is listed once, under the first thing clrust complains about in it.

| Programs | Stopped by |
|---:|---|
| 32 | Something missing from the standard library: `Path::new` (3), `cfg!` (3), `BufRead` (2), `Command::new` (2), `File` (2), `Result::is_ok` (2), `env::args` (2), `mem::drop` (2), `mem::size_of_val` (2), `read_to_string` (2), `HashMap`, `HashSet`, `IntoIter`, `Rc`, `get_or_insert_with`, `get_or_insert`, `std::mem::size_of_val`, `to_int_unchecked`, `transpose`, `try!` |
| 17 | An attribute on a block, `#[cfg(...)] { ... }` (the book guards its inline assembly this way) |
| 15 | Modules and other crates |
| 7 | `macro_rules!` |
| 4 | Unsafe Rust: raw pointers, unions, C functions |
| 2 | `Drop`: nothing here knows when a value goes out of scope |
| 1 | Panics where Rust does not: this iterator cannot be reversed (it is not double-ended) |
| 1 | expected `;`, found string "this is a byte string" |
| 1 | mismatched types: expected `Result<Vec<_>, _>`, found `Vec<Result<i32, ParseIntError>>` |
| 1 | prints something different |
| 1 | unknown format trait `width$` in `{:0>width$}` |

## By chapter

| Chapter | Identical | Programs | |
|---|---:|---:|---:|
| attribute | 3 | 4 | 75% |
| cargo | 0 | 1 | 0% |
| conversion | 8 | 8 | 100% |
| crates | 1 | 1 | 100% |
| custom_types | 8 | 8 | 100% |
| error | 25 | 34 | 74% |
| expression | 3 | 3 | 100% |
| flow_control | 28 | 28 | 100% |
| fn | 17 | 19 | 89% |
| generics | 17 | 17 | 100% |
| hello | 10 | 11 | 91% |
| macros | 0 | 7 | 0% |
| meta | 2 | 3 | 67% |
| mod | 2 | 7 | 29% |
| primitives | 3 | 4 | 75% |
| scope | 19 | 20 | 95% |
| std | 5 | 13 | 38% |
| std_misc | 0 | 13 | 0% |
| testing | 2 | 8 | 25% |
| trait | 10 | 15 | 67% |
| types | 2 | 4 | 50% |
| unsafe | 0 | 19 | 0% |
| variable_bindings | 6 | 6 | 100% |

## History

A line is added when the score changes. A `+` after the commit means the compiler had
changes that were not yet committed.

| Date | clrust | Identical | Programs | | Note |
|---|---|---:|---:|---:|---|
| 2026-12-23 | `7dcd1a8` | 121 | 253 | 48% | First measurement |
| 2026-12-23 | `7dcd1a8+` | 150 | 253 | 59% | Traits; Box<dyn Error> and ? through From; type aliases with parameters; use Enum::* |
| 2026-12-23 | `909a885+` | 171 | 253 | 68% | Generics: a Lisp function, struct or impl for each set of types; trait methods with type parameters |

## Left out

36 more code blocks have no one right answer:

- 30: rustc does not compile it
- 4: starts threads, so the order of what it prints is not fixed
- 1: is a library, with nothing to run
- 1: prints something different each time
