# 0039. What SBCL has is used before anything is written

- Status: accepted
- Date: 2026-12-31

## Context

The first design of `std::net` called the system's socket functions by hand.
SBCL has a module that does nearly all of it, and [decision
0038](0038-a-tcp-stream-is-an-sbcl-socket.md) uses that. The question was then
what else had been overlooked. So all that SBCL 2.6.11 comes with was held
against what `src/` does for itself: its 20 modules, which are loaded when they
are asked for, and the packages that are always there.

The runtime is 13,600 lines and uses some 180 names of SBCL's by now. Where it
does a thing itself, there is mostly a reason: Rust says exactly what is to
come out, and SBCL's own does something near it.

## Decision

- **What SBCL can do, SBCL does.** Its modules are part of it and no
  dependency. Before something is written for the runtime, this page is looked
  at, and then SBCL.
- **What is written all the same says why**, here if it is a part of this size.
- **Rust's behaviour comes first, and then speed.** A function of SBCL's that
  gives another answer is not used, and one that is much slower than a few lines
  of our own is not either.

### Used

| for | what |
| --- | --- |
| threads, `Mutex`, `Condvar`, atomics | `sb-thread`, and `sb-ext:cas` |
| `HashMap` | SBCL's hash tables, with Rust's `==` and hash |
| files, processes, time | `fd-stream`, `run-program`, `sb-unix` |
| `TcpStream` | `sb-bsd-sockets` |
| `char`'s questions, upper and lower case | `sb-unicode`: the same answer as rustc for every character |
| a float as text | `sb-impl::flonum-to-digits`, the shortest digits that read back |
| wrapping arithmetic, `count_ones`, `leading_zeros` | `ldb`, `logcount`, `integer-length`: machine instructions |
| `sort` | `stable-sort` |
| a closure and a trait object that Lisp can call | `sb-mop` |
| a profile of a Rust program | `sb-sprof`, [by whoever wants one](../beyond-rust.md) |

### To be changed

| what | found |
| --- | --- |
| `str::find`, and all that looks for a text in a text | this is Lisp's `search`, and it is the slow one: 6.7 ms for a megabyte, where a loop over a simple string takes 0.3. A Rust program that looks for a word takes 43 times as long as under rustc |
| `String::from_utf8`, `read_to_string` | the runtime decodes UTF-8 itself. `octets-to-string` judges eleven awkward cases alike and takes two thirds of the time for ASCII, a third for the rest. Our own is still needed to say where bad text goes wrong |
| `io::ErrorKind` | two tables of error numbers, written by hand, and the one for Linux has never been run. `sb-posix` has all but one of them by name, for the system that it was built on |
| nine calls of the C library, `chdir` to `unsetenv`, and four for reading a directory | `sb-posix` has them all. It adds 0.8 MB to an executable of 70 |

### Looked at, and not used

| what | why not |
| --- | --- |
| `sb-concurrency`, `sb-queue` | a mailbox has no bound, and does not know that its senders or its receiver have gone, which is half of what `mpsc` is. There is no lock for many readers as `RwLock` is: an `frlock` has the reader try again |
| `sb-brothertree`, `sb-lockless` | internal, and keyed by numbers, addresses or strings. A `BTreeMap` is in the order of any `Ord` |
| `sb-rotate-byte` | saves a quarter to half of a nanosecond for each `rotate_left` |
| Lisp's `sin`, `log` and the like | an `f32` is worked out as an `f64` and rounded, which is not always the `f32` that Rust has, and the logarithm of a negative number is complex. The C library is where Rust gets them, and is what is called |
| reading a float with Lisp's reader | another grammar, and no faster to speak of |
| `sxhash` | `DefaultHasher` is SipHash, and a program can print what it gives |
| `sb-gmp`, `sb-mpfr` | need a C library that is not SBCL's. No integer of Rust's has more than 128 bits |
| `sb-simd` | `std::simd` is not in stable Rust, and a `Vec` here holds Lisp objects |
| `sb-md5` | Rust's library has no such thing |
| block compilation | measured in [decision 0014](0014-keep-lisp-safety-and-live-redefinition.md) |
| more room between collections (`bytes-consed-between-gcs`) | of three benchmarks, the one that makes trees went from 0.27 s to 0.17 with 200 MB in place of 51, and two did not change. A program would take up to that much more memory. It is for whoever runs the program to say |
| `sb-cltl2` | the one walk over Lisp code that there is uses `sb-walker`, which is always there |
| `sb-introspect` | for the tests and the editor, which have it |
| `sb-executable`, `sb-aclrepl`, `sb-grovel`, `sb-rt`, `sb-manual`, `sb-capstone`, `sb-simple-streams` | nothing here that they are for |

### Could be something new

- **`sb-cover`**: `clrust test --coverage`, which cargo needs another program for.
- **`sb-alien`**: `extern "C"`, so that Rust here can call a C library.

Neither is decided on.

## Consequences

- The four changes are made one by one, each with a test, and leave this page's
  second table for its first.
- A new version of SBCL is a reason to look again. The timings are from an M-series
  Mac.
