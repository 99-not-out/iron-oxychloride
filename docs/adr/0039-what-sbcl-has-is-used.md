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
| the calls of the system that `sb-unix` lacks, `chdir` to `unsetenv`; reading a directory; what an error's number is called | `sb-posix`, which knows the numbers of the system that it was built on. It adds half a megabyte to an executable of 70 |
| UTF-8 | `octets-to-string` and `string-to-octets`. Rust and SBCL judge alike what is UTF-8. Where bytes are not, our own says how far they were right, which Rust tells and SBCL does not |
| `char`'s questions, upper and lower case | `sb-unicode`: the same answer as rustc for every character |
| a float as text | `sb-impl::flonum-to-digits`, the shortest digits that read back |
| wrapping arithmetic, `count_ones`, `leading_zeros` | `ldb`, `logcount`, `integer-length`: machine instructions |
| `sort` | `stable-sort` |
| a closure and a trait object that Lisp can call | `sb-mop` |
| a profile of a Rust program | `sb-sprof`, [by whoever wants one](../beyond-rust.md) |

### Looked at, and not used

| what | why not |
| --- | --- |
| Lisp's `search`, for `str::find` and all that looks for a text in a text | it is for any two sequences. Ten searches through 940 KB took 95 ms with it, and take 9 with a loop that asks once where the characters are; rustc's take 2.5 |
| `sb-ext:posix-getenv`, for `env::var` | makes text of what a variable holds, which may be bytes that are none. `getenv` is called by name, as are `confstr` and `gai_strerror`, which no module of SBCL's has |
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

- Four things in `src/` were not as this page says when it was written: the
  search, the reading of UTF-8, two tables of error numbers and thirteen calls
  of the C library. They were changed at once.
- A new version of SBCL is a reason to look again. The timings are from an M-series
  Mac.
