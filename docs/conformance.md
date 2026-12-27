# Conformance

How much of other people's Rust runs under clrust as it does under rustc.

Two scores are kept, each against a body of Rust that was not written with
clrust in mind. rustc decides everything: which programs count, and what the
right answer is. Neither body of code is in this repository. Each scorer
fetches its own into `build/`, at a commit that the script pins, and nothing
of it is kept anywhere else.

| | What counts | The report |
| --- | --- | --- |
| [Rust by Example](https://github.com/rust-lang/rust-by-example), the book | a program: the same output, exit status and panic message | [conformance/README.md](../conformance/README.md) |
| [TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust), a collection of algorithms | the unit tests of a file: the same tests, each coming out as it did, the same words from each that fails | [conformance/algorithms.md](../conformance/algorithms.md) |

The line that opens each part below is rewritten by its scorer, and so is the
same line in the [README](../README.md).

## Rust by Example

<!-- conformance -->Rust by Example: 253 of 257 programs run identically (98%)<!-- /conformance -->.

```sh
conformance/run.py          # score the whole book, rewrite conformance/README.md
conformance/run.py trait/   # run one part of it and show what went wrong
conformance/test_run.py     # check the scorer itself
```

Every Rust code block of [Rust by Example](https://github.com/rust-lang/rust-by-example)
that rustc compiles into a repeatable program is run through clrust as well,
and passes if the output, exit status and panic message are the same.

Repeatable is what rustc shows it to be: each program is run eight times,
every other time from a copy of it that has another name and is somewhere
else. So a program that prints an address, a time, or where it is itself, is
not repeatable, and is left out. One
that prints the same things in another order each time counts as well, since
that order is no part of its answer: a program that goes over a `HashMap`
prints what is in it as it comes, and one that starts threads prints as they
get to it. Such a program passes when clrust prints the same lines in any
order. Where rustc's own runs differ inside a line too, in the order of the
items of a list, a set or a map, those may come in any order as well. A
program that starts threads is taken to be of this kind whatever its eight
runs did, since all of them alike would only be luck. The book has four,
and they pass.

[conformance/README.md](../conformance/README.md) has the score by chapter, what
stops each failing program, and the history of the score. It also says how
many of the programs print nothing. Away from x86-64, as here, those include
the book's 16 programs of inline assembly: rustc leaves that code out, and so
does clrust. The script needs rustc, git
and python3, and fetches the book into `build/` on its first run.

## TheAlgorithms/Rust

<!-- algorithms -->TheAlgorithms/Rust: the tests of 305 of 310 files run identically (98%)<!-- /algorithms -->.

```sh
conformance/algorithms.py            # run every file's tests, rewrite conformance/algorithms.md
conformance/algorithms.py sorting/   # run part of it and show what went wrong
conformance/test_algorithms.py       # check the scorer itself
```

Rust by Example is written to teach, a feature at a time.
[TheAlgorithms/Rust](https://github.com/TheAlgorithms/Rust) is not: it is a
collection of algorithms by many hands, each in a file of its own with its
unit tests in the same file, and none of it was written with clrust in mind.
A file counts when rustc compiles a copy of it on its own, with no crate but
the standard library; it has tests; and they report the same thing three
times running. That leaves out the files that need another file of the
repository, or another crate. A file passes when `clrust test` reports the
same of it: the same tests, each coming out as it did, the same words from
each one that fails, and the same exit status. The 310 files that count have
2197 tests between them.

[conformance/algorithms.md](../conformance/algorithms.md) has the score by
directory, what stops each failing file, and the history of the score. It
began at 217: `BTreeMap`, `VecDeque` and the other collections, ranges that
are values, items that a block declares, and impls for references each came
of reading what stopped a file. What stops the last five is under
[known gaps](known-gaps.md): const generics, raw pointers and
`Wrapping`. The script needs rustc, git and python3, and fetches the
repository into `build/` on its first run.

## What the scores do not say

A score says that programs which rustc compiles run the same here. It says
nothing of programs that rustc refuses, and a compiler that took everything
would score as well. That half is checked by clrust's own tests instead:
`tests/refuse/` has nearly a hundred programs, each full of mistakes, and
clrust has to refuse every one with the errors that rustc gives, at the same
lines and columns. [Contributing](contributing.md#the-test-suite) says how
those are kept.

Nor does a score say how fast a program ran: see
[how fast it is](performance.md). And a program that passes may still lean
on something that clrust does differently where it cannot be seen:
[known gaps](known-gaps.md) lists those.

## Working on a score

Run a part of a corpus by naming it. That shows why each failing program
fails, and rewrites nothing:

```sh
conformance/run.py trait/            # the programs whose path contains "trait/"
conformance/algorithms.py sorting/   # the files whose path contains "sorting/"
```

With no argument a scorer runs everything and rewrites its report, its
results (`results.tsv`, `algorithms.tsv`), the two marked lines, and, when
the score has changed, a line of its history. `--note TEXT` labels that
line. `conformance/run.py '#'` and `conformance/algorithms.py ''` run
everything and rewrite nothing.

What was learnt from a failing program goes into clrust as a test of its
own, written for the purpose. A program of either corpus is never copied
into `tests/` or `examples/`, in whole or in part: clrust is in the public
domain, and they are not.

---

[All the documentation](README.md)
