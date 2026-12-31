# TheAlgorithms/Rust

**TheAlgorithms/Rust: the tests of 309 of 310 files run identically (99%).**

[TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust) at commit `976f1cd` is a collection of algorithms by many hands: each
in a file of its own, with its unit tests in the same file. A file counts when rustc (1.100.1)
compiles a copy of it on its own, in a directory with nothing else in it; it has tests; and
they report the same thing each of 3 times. That leaves out the files that need another file
of the repository or another crate. A file passes when `clrust test` reports the same of it:
the same tests, each coming out as it did, the same words from each one that fails, and the
same exit status. Where a panic was, and how long the tests took, are no part of a report.

The 310 files have 2197 tests between them.

`conformance/algorithms.py` measures all this and rewrites this page. `algorithms.tsv` has the
verdict on each file, and `conformance/algorithms.py sorting/` runs part of the repository and
shows what went wrong in each failure.

## What stops the rest

Each failing file is listed once: under the first thing clrust complains about in it, or
under what became of its tests.

| Files | Stopped by |
|---:|---|
| 1 | the standard library's `std::num::Wrapping` is not supported |

## By directory

| Directory | Identical | Files | |
|---|---:|---:|---:|
| backtracking | 10 | 10 | 100% |
| big_integer | 1 | 1 | 100% |
| bit_manipulation | 16 | 16 | 100% |
| ciphers | 24 | 25 | 96% |
| compression | 6 | 6 | 100% |
| conversions | 24 | 24 | 100% |
| data_structures | 17 | 17 | 100% |
| dynamic_programming | 25 | 25 | 100% |
| financial | 10 | 10 | 100% |
| general | 8 | 8 | 100% |
| geometry | 1 | 1 | 100% |
| graph | 20 | 20 | 100% |
| greedy | 4 | 4 | 100% |
| hashing | 5 | 5 | 100% |
| machine_learning | 17 | 17 | 100% |
| math | 70 | 70 | 100% |
| navigation | 3 | 3 | 100% |
| number_theory | 3 | 3 | 100% |
| searching | 14 | 14 | 100% |
| signal_analysis | 1 | 1 | 100% |
| sorting | 7 | 7 | 100% |
| string | 23 | 23 | 100% |

## History

A line is added when the score changes. A `+` after the commit means the compiler had
changes that were not yet committed.

| Date | clrust | Identical | Files | | Note |
|---|---|---:|---:|---:|---|
| 2026-12-27 | `80a93cf` | 217 | 310 | 70% | First measurement |
| 2026-12-27 | `80a93cf+` | 305 | 310 | 98% | The other collections, ranges that are values, what a block declares, impls for references, and the library's smaller corners |
| 2026-12-31 | `512c80d+` | 306 | 310 | 99% | More of the standard library, and a length in angle brackets: `as_chunks::<64>()` |
| 2026-12-31 | `3e75eb3+` | 307 | 310 | 99% | const generics; lengths made with calls of the library |
| 2026-12-31 | `d361ef9+` | 309 | 310 | 99% | raw pointers, each a place and not an address; transmute; what a struct of numbers is as bytes |

## Left out

111 more files do not count:

- 108: rustc does not compile it on its own
- 3: has no tests
