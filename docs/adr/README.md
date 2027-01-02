# Decisions

The architecture decisions that shaped clrust: what was chosen, what else was
weighed where anything was, and why. Each is short, and each links to the
page that shows the result.

A decision is not changed after it is accepted. When one is overturned, a new
one says what changed and why, and the old one's status says which replaced
it.

| | Decision | Date |
| --- | --- | --- |
| [0001](0001-a-rust-function-is-a-lisp-function.md) | A Rust function is a Lisp function | 2026-12-23 |
| [0002](0002-sbcl-and-nothing-else.md) | SBCL, and nothing else | 2026-12-23 |
| [0003](0003-the-syntax-tree-is-s-expressions.md) | The syntax tree is s-expressions | 2026-12-23 |
| [0004](0004-rust-values-are-lisp-values.md) | Rust values are Lisp values | 2026-12-23 |
| [0005](0005-rustc-is-the-judge.md) | rustc is the judge, and the tests are our own | 2026-12-23 |
| [0006](0006-a-panic-is-a-condition.md) | A panic is a condition, with restarts | 2026-12-23 |
| [0007](0007-traits-are-generic-functions.md) | Traits are generic functions | 2026-12-23 |
| [0008](0008-generics-are-compiled-for-each-set-of-types.md) | Generics are compiled for each set of types | 2026-12-23 |
| [0009](0009-ownership-is-checked-within-a-function.md) | Ownership is checked within a function, and only what is certain is refused | 2026-12-25 |
| [0010](0010-drops-are-tracked-only-where-they-show.md) | Drops are tracked only where they show | 2026-12-24 |
| [0011](0011-a-module-is-a-package.md) | A module is a package | 2026-12-26 |
| [0012](0012-macro-rules-is-expanded-by-the-parser.md) | `macro_rules!` is expanded by the parser | 2026-12-26 |
| [0013](0013-a-thread-is-a-lisp-thread.md) | A thread is a Lisp thread | 2026-12-25 |
| [0014](0014-keep-lisp-safety-and-live-redefinition.md) | Declare every number's type; keep Lisp's checks and live redefinition | 2026-12-27 |
| [0015](0015-an-executable-is-a-saved-image.md) | An executable is a saved image | 2026-12-23 |
| [0016](0016-public-domain-as-sbcl-is.md) | Public domain, as SBCL is | 2026-12-23 |
| [0017](0017-emacs-through-slime.md) | Emacs through SLIME, in a configuration of its own | 2026-12-23 |
| [0018](0018-the-runtime-is-a-package-and-a-system-of-its-own.md) | The runtime is a package and a system of its own, and what it exports is what compiled code may call | 2026-12-28 |
| [0019](0019-a-lisp-name-comes-from-one-table.md) | A Lisp name comes from one table, and two Rust names never share one | 2026-12-28 |
| [0020](0020-the-kinds-of-node-are-declared.md) | The kinds of node in the syntax tree are declared, and every tree is checked against them | 2026-12-28 |
| [0021](0021-every-impl-is-in-one-table.md) | Every impl is in one table, the library's among them | 2026-12-28 |
| [0022](0022-comparing-hashing-and-cloning-are-functions-of-the-type.md) | Comparing, hashing and cloning are functions of the type | 2026-12-28 |
| [0023](0023-what-a-generic-body-calls-is-decided-by-its-bounds.md) | What a generic body calls is decided by its bounds | 2026-12-28 |
| [0024](0024-the-library-is-a-crate-with-rusts-modules.md) | The library is a crate with Rust's modules, and a path is resolved in it | 2026-12-30 |
| [0025](0025-a-function-of-the-library-is-declared-in-rust.md) | A function of the library is declared in Rust, and rustc is asked about each | 2026-12-30 |
| [0026](0026-what-the-library-can-say-in-rust-it-says-in-rust.md) | What the library can say in Rust it says in Rust | 2026-12-30 |
| [0027](0027-a-type-over-an-iterator-is-made-for-that-iterator.md) | A type over an iterator is made for that iterator, and a function is not | 2026-12-31 |
| [0028](0028-a-const-parameter-is-a-type-parameter-that-stands-for-a-value.md) | A const parameter is a type parameter that stands for a value | 2026-12-31 |
| [0029](0029-a-crate-is-compiled-once-into-a-package-of-its-own.md) | A crate is compiled once, into a package of its own | 2026-12-31 |
| [0030](0030-a-step-through-a-deref-is-a-call-that-the-compiler-writes.md) | A step through a program's `Deref` is a call that the compiler writes | 2026-12-31 |
| [0031](0031-a-map-hashes-with-the-hasher-that-its-type-names.md) | A map hashes with the hasher that its type names | 2026-12-31 |
| [0032](0032-a-trait-object-does-what-a-bound-promises.md) | A trait object does what a bound promises | 2026-12-31 |
| [0033](0033-a-trait-object-type-has-impls-of-its-own.md) | A trait object type has impls and functions of its own | 2026-12-31 |
| [0034](0034-a-procedural-macro-is-compiled-and-called.md) | A procedural macro is compiled, and called by the compiler | 2026-12-31 |
| [0035](0035-a-build-script-is-run.md) | A build script is run | 2027-01-01 |
| [0036](0036-what-a-package-needs-is-compiled-once-and-kept.md) | What a package needs is compiled once, and kept | 2027-01-01 |
| [0037](0037-a-raw-pointer-is-a-place-not-an-address.md) | A raw pointer is a place, not an address | 2026-12-31 |
| [0038](0038-a-tcp-stream-is-an-sbcl-socket.md) | A TCP stream is an SBCL socket | 2026-12-31 |
| [0039](0039-what-sbcl-has-is-used.md) | What SBCL has is used before anything is written | 2026-12-31 |
| [0040](0040-lisp-calls-generic-rust-by-its-plain-name.md) | Lisp calls generic Rust by its plain name | 2026-12-31 |
| [0041](0041-an-async-function-is-cut-where-it-waits.md) | An async function is cut where it waits | 2027-01-01 |
| [0042](0042-what-a-package-has-by-its-path-is-kept-too.md) | What a package has by its path is kept too | 2027-01-01 |
| [0043](0043-an-executable-has-no-compiler-in-it.md) | An executable has no compiler in it | 2027-01-01 |
| [0044](0044-a-transparent-struct-of-a-number-is-that-number.md) | A transparent struct of a number is that number | 2027-01-02 |
| [0045](0045-an-array-behind-a-reference-may-be-a-part-of-a-row.md) | An array behind a reference may be a part of a row | 2027-01-02 |

## Writing one

Copy the shape of any of these: a title that states the decision, its status
and date, then **Context** (what forced a choice), **Decision** (what was
chosen), **Consequences** (what follows, the unwelcome parts included), and
**Alternatives weighed** where there were any. Say only what was decided and
why. Number it with the next number, and add it to the table.

---

[All the documentation](../README.md)
