# Conformance

**Rust by Example: 207 of 253 programs run identically (82%).**

A program is a Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example) at commit `dcc14f9`; a block with no
`fn main` gets one, as rustdoc would give it. It counts when rustc (1.100.1) compiles it and it
then prints the same thing twice. It passes when clrust gives the same output and exit
status, and the same panic message if Rust panicked.

The book leaves a line that Rust rejects in many examples, for the reader to comment out.
Where rustc points at a line and the book has FIXME, TODO or Error beside it, the line is
commented out first; 14 programs count that way.

75 of the 253 print nothing. For those, passing only means that clrust accepts the program
and it ends quietly; 65 of them do.

16 of the 253 are the book's inline assembly, each inside `#[cfg(target_arch = "x86_64")]`.
This was measured on `aarch64-apple-darwin`, where rustc leaves that code out, and so does clrust:
all 16 pass by doing nothing. On x86-64 they would fail, because clrust has no `asm!`.

`conformance/run.py` measures all this and rewrites this page. `results.tsv` has the verdict
on each program, and `conformance/run.py trait/` runs part of the book and shows what went
wrong in each failure.

## What stops the rest

Each failing program is listed once, under the first thing clrust complains about in it.

| Programs | Stopped by |
|---:|---|
| 19 | Something missing from the standard library: `Command::new` (3), `Path::new` (3), `BufRead` (2), `File` (2), `mem::size_of_val` (2), `read_to_string` (2), `HashMap`, `HashSet`, `Path`, `Rc`, `std::mem::size_of_val` |
| 9 | Modules and other crates |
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
| attribute | 4 | 4 | 100% |
| cargo | 1 | 1 | 100% |
| conversion | 8 | 8 | 100% |
| crates | 1 | 1 | 100% |
| custom_types | 8 | 8 | 100% |
| error | 33 | 34 | 97% |
| expression | 3 | 3 | 100% |
| flow_control | 28 | 28 | 100% |
| fn | 19 | 19 | 100% |
| generics | 17 | 17 | 100% |
| hello | 10 | 11 | 91% |
| macros | 0 | 7 | 0% |
| meta | 2 | 3 | 67% |
| mod | 2 | 7 | 29% |
| primitives | 3 | 4 | 75% |
| scope | 19 | 20 | 95% |
| std | 5 | 13 | 38% |
| std_misc | 1 | 13 | 8% |
| testing | 7 | 8 | 88% |
| trait | 11 | 15 | 73% |
| types | 3 | 4 | 75% |
| unsafe | 16 | 19 | 84% |
| variable_bindings | 6 | 6 | 100% |

## History

A line is added when the score changes. A `+` after the commit means the compiler had
changes that were not yet committed.

| Date | clrust | Identical | Programs | | Note |
|---|---|---:|---:|---:|---|
| 2026-12-23 | `7dcd1a8` | 121 | 253 | 48% | First measurement |
| 2026-12-23 | `7dcd1a8+` | 150 | 253 | 59% | Traits; Box<dyn Error> and ? through From; type aliases with parameters; use Enum::* |
| 2026-12-23 | `909a885+` | 171 | 253 | 68% | Generics: a Lisp function, struct or impl for each set of types; trait methods with type parameters |
| 2026-12-23 | `d0f94cf+` | 207 | 253 | 82% | cfg, cfg! and cfg_attr answered for this machine; try!; Option insert, get_or_insert and transpose; methods of built-in types as functions; the iterators by name; mem::drop; to_int_unchecked; env::args |

## Left out

36 more code blocks have no one right answer:

- 30: rustc does not compile it
- 4: starts threads, so the order of what it prints is not fixed
- 1: is a library, with nothing to run
- 1: prints something different each time
