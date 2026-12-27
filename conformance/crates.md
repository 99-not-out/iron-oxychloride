# Crates

**Crates: the unit tests of 3 of 3 crates run identically (231 of 231 tests).**

Each of these is a crate that people use, as [crates.io](https://crates.io) has it: the
version named, whole and unchanged. A crate counts when its manifest asks for no other crate
and has no build script, so that rustc (1.100.1) alone makes the tests of its library, and when
those report the same thing each of 3 times. A crate passes when `clrust test` reports the
same of its library: the same tests, each coming out as it did, the same words from each one
that fails, and the same exit status. Where a panic was, and how long the tests took, are no
part of a report.

`conformance/crates.py` measures all this and rewrites this page. `crates.tsv` has the verdict
on each crate, and `conformance/crates.py heck` runs one of them and shows what went wrong if
it fails. A crate is pinned in the scorer by the checksum of its file, and no other file is
unpacked.

| Crate | Version | Tests | Identical | What stops it | Not run |
|---|---|---:|---:|---|---|
| [strsim](https://crates.io/crates/strsim) | 0.11.1 | 88 | 88 | | 1 file in `tests/` |
| [heck](https://crates.io/crates/heck) | 0.5.0 | 111 | 111 | | |
| [version-compare](https://crates.io/crates/version-compare) | 0.2.2 | 32 | 32 | | |

## Not run

Two kinds of test are left out of all this, and of the score:

- the files in a crate's `tests/` directory. Each is a program that uses the crate as another
  crate would, and clrust compiles one crate at a time.
- the examples in a crate's documentation, which rustdoc makes tests of.
