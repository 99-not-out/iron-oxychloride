# The documentation

Start with the [README](../README.md) for what clrust is and how to run it.

## Using it

| | |
| --- | --- |
| [The compiler guide](compiler-guide.md) | clrust as a Rust compiler and nothing more: running, testing and building programs, what an error looks like, what differs from rustc and cargo |
| [The `rust>` prompt](repl.md) | the read-eval-print loop: what a line may be, the commands, what happens when a line panics |
| [The tour](tour.md) | eleven steps through the demo in Emacs |
| [The Emacs mode](emacs.md) | keys, commands and options, and using the mode from your own configuration |

## What is different about it

| | |
| --- | --- |
| [What clrust adds to Rust](beyond-rust.md) | a prompt, panics that can be answered, a program that can be changed while it runs, everything open to look at, and what all that costs |
| [Lisp and Rust together](lisp-interop.md) | compiling Rust from Lisp, calling each from the other, how each Rust thing looks from Lisp, and what Rust can no longer promise |
| [A Kafka client](kafka.md) | somebody else's Rust library, used from a Rust program and from a Lisp one |
| [Confluent's Kafka client](confluent.md) | the largest program that clrust has compiled, 108,000 lines of `async` Rust, and what stands in for tokio |
| [Reference](reference/README.md) | a page for each part of Rust: what it becomes, what Lisp sees of it, what is left out |

## How good it is

| | |
| --- | --- |
| [Conformance](conformance.md) | the three scores against other people's Rust, and how they are measured |
| [How fast it is](performance.md) | nine benchmarks against rustc, and where the time goes |
| [Known gaps](known-gaps.md) | what is missing, what is done differently, what is taken that rustc refuses |

## Working on it

| | |
| --- | --- |
| [Contributing](contributing.md) | how the compiler works, the layout of the source, the test suite, the rules |
| [Decisions](adr/README.md) | the architecture decisions: what was chosen, what else was weighed, and why |
| [AGENTS.md](../AGENTS.md) | the short guide for coding agents |

The scorers write two reports of their own, which are not pages of this
directory: [conformance/README.md](../conformance/README.md) for Rust by
Example and [conformance/algorithms.md](../conformance/algorithms.md) for
TheAlgorithms/Rust.
