# Conformance

**Rust by Example: 255 of 257 programs run identically (99%).**

A program is a Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example) at commit `dcc14f9`; a block with no
`fn main` gets one, as rustdoc would give it. It counts when rustc (1.100.1) compiles it and it
then prints the same thing each of 8 times, or the same things in another order. Every other
time it is run from a copy under another name, somewhere else, so a program that prints where
it is itself does not count. It passes when clrust gives the same output and exit status, and
the same panic message if Rust panicked.

The book leaves a line that Rust rejects in many examples, for the reader to comment out.
Where rustc points at a line and the book has FIXME, TODO or Error beside it, the line is
commented out first; 14 programs count that way.

75 of the 257 print nothing. For those, passing only means that clrust accepts the program
and it ends quietly; 75 of them do.

5 of the 257 do not print in one order: 4 start threads and 1 printed in another order from one
of rustc's runs to the next. The order is then no part of the answer: the same lines in any
order pass. Where rustc's runs differed inside a line as well, or the program starts threads,
the items of a list, a set or a map that is printed on a line may come in any order too. All of
them pass.

16 of the 257 are the book's inline assembly, each inside `#[cfg(target_arch = "x86_64")]`.
This was measured on `aarch64-apple-darwin`, where rustc leaves that code out, and so does clrust:
all 16 pass by doing nothing. On x86-64 they would fail, because clrust has no `asm!`.

`conformance/run.py` measures all this and rewrites this page. `results.tsv` has the verdict
on each program, and `conformance/run.py trait/` runs part of the book and shows what went
wrong in each failure.

## What stops the rest

Each failing program is listed once, under the first thing clrust complains about in it.

| Programs | Stopped by |
|---:|---|
| 2 | Unsafe Rust: unions, C functions |

## By chapter

| Chapter | Identical | Programs | |
|---|---:|---:|---:|
| attribute | 4 | 4 | 100% |
| cargo | 1 | 1 | 100% |
| conversion | 8 | 8 | 100% |
| crates | 1 | 1 | 100% |
| custom_types | 8 | 8 | 100% |
| error | 34 | 34 | 100% |
| expression | 3 | 3 | 100% |
| flow_control | 28 | 28 | 100% |
| fn | 19 | 19 | 100% |
| generics | 17 | 17 | 100% |
| hello | 11 | 11 | 100% |
| macros | 7 | 7 | 100% |
| meta | 3 | 3 | 100% |
| mod | 7 | 7 | 100% |
| primitives | 4 | 4 | 100% |
| scope | 20 | 20 | 100% |
| std | 15 | 15 | 100% |
| std_misc | 14 | 15 | 93% |
| testing | 8 | 8 | 100% |
| trait | 15 | 15 | 100% |
| types | 4 | 4 | 100% |
| unsafe | 18 | 19 | 95% |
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
| 2026-12-24 | `d72788b+` | 221 | 253 | 87% | Files, paths, readers and writers as Lisp streams; io::Error; stdin; byte strings; size_of_val |
| 2026-12-24 | `ebbae61+` | 227 | 253 | 90% | HashMap and HashSet as Lisp hash tables; Rc, Weak, RefCell and Cell; impl Drop, with values dropped where their owners are done with them |
| 2026-12-24 | `c4d5f6e+` | 228 | 253 | 90% | env::var, Duration and Instant, the iterators of std::iter, char ranges, try_from between integers, a width or precision from an argument; arguments and assignments worked out in rustc's order |
| 2026-12-25 | `313adf3` | 229 | 258 | 89% | A program that does not print in one order counts, and is compared in any order: one that goes over a HashMap, and four that start threads, which are not there yet |
| 2026-12-25 | `313adf3+` | 233 | 258 | 90% | Threads as Lisp threads: spawn, scope and join, Arc, Mutex, RwLock, Condvar, Barrier, channels and atomics; what a thread may not be given is refused as rustc refuses it |
| 2026-12-25 | `4d6d522+` | 237 | 257 | 92% | std::process: Command, Stdio and Child, with pipes that are Lisp streams; iterators taken from the back; OnceLock, LazyLock and thread_local!. A program that prints where it is itself no longer counts |
| 2026-12-26 | `4d6d522+` | 246 | 257 | 96% | Modules, each a Lisp package: mod, use, pub and its kinds, a module in a file of its own; privacy and unresolved names refused as rustc refuses them; #[test] functions, and clrust test to run them |
| 2026-12-26 | `a6c2ebe+` | 253 | 257 | 98% | macro_rules!: every kind of fragment, repetitions inside repetitions, names kept apart as rustc keeps them; macros that write items, statements, types and patterns; #[macro_export] and crate::name!, the library's macros by their paths; what is wrong with a macro or a call of one refused in rustc's words |
| 2026-12-31 | `d361ef9+` | 255 | 257 | 99% | raw pointers, each a place and not an address; transmute; what a struct of numbers is as bytes |

## Left out

32 more code blocks have no one right answer:

- 30: rustc does not compile it
- 1: is a library, with nothing to run
- 1: prints something different each time
