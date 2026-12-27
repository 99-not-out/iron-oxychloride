# How fast it is

The Lisp compiler is at its best with numbers whose types it knows, and Rust
knows the type of every number. So the Lisp that clrust writes says what each
of them is: a parameter, a result, a field, a `let`, what a pattern or a
closure takes, what a loop is handed.

```rust
fn mean(depths: &[f64]) -> f64 {
    let mut sum = 0.0;
    let mut casts = 0;
    for depth in depths {
        sum += depth;
        casts += 1;
    }
    sum / casts as f64
}
```

compiles to

```lisp
(defun mean (depths)
  "fn mean(depths: &[f64]) -> f64"
  (declare (type vector depths))
  (with-rust-floats
    (let* ((sum 0.0d0) (casts 0))
      (declare (type double-float sum)
               (type (signed-byte 32) casts))
      (loop for depth of-type double-float across depths
            do (setq sum (+ sum depth)) (setq casts (i32+ casts 1)))
      (/ sum (float casts 0.0d0)))))
```

The loop in it allocates nothing. `sum` is a float in a register, and adding
to it is one instruction of the machine's, as `(disassemble 'mean)` shows.
(`with-rust-floats` lets a float overflow, or be divided by zero, as Rust's
are: the answer is an infinity or a NaN, where Lisp would signal an error.)

`bench/` has nine small programs, each a different kind of work, and
`bench/run.py` times them as rustc builds them and as clrust does:

```sh
bench/run.py               # build and time all nine
bench/run.py mix sieve     # only those
bench/run.py tides.rs      # a program of your own, if both compilers take it
```

Each program is built four ways: by `rustc -O` and by
`clrust build --release`, where integer overflow wraps, and by `rustc` and by
`clrust build`, where it panics. The four have to print the same, or the
program is not timed. These are seconds, the least of five runs, on one
machine (ARM64 macOS, rustc 1.100.1, SBCL 2.6.11), and how many times
rustc's time clrust's is:

| | `rustc -O` | `clrust build --release` | | `rustc` | `clrust build` | |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `mandel`: floats in local variables | 0.298 | 0.317 | 1.1 | 0.615 | 0.318 | 0.5 |
| `trees`: boxes made, walked and thrown away | 0.236 | 0.270 | 1.1 | 0.437 | 0.302 | 0.7 |
| `mix`: 64-bit integers that wrap, shift and rotate | 0.151 | 0.475 | 3.1 | 0.599 | 0.500 | 0.8 |
| `sieve`: a `Vec<bool>`, indexed | 0.040 | 0.221 | 5.6 | 0.204 | 0.235 | 1.2 |
| `sorting`: `sort` and `binary_search` over a `Vec<u64>` | 0.092 | 0.535 | 5.8 | 1.365 | 0.537 | 0.4 |
| `words`: strings counted in a `HashMap` | 0.140 | 0.874 | 6.3 | 0.842 | 0.918 | 1.1 |
| `shapes`: calls through `dyn` | 0.121 | 0.808 | 6.7 | 0.256 | 0.837 | 3.3 |
| `orbits`: floats in a `Vec` of structs | 0.188 | 2.713 | 14.4 | 2.624 | 2.723 | 1.0 |
| `chains`: iterator adaptors and closures | 0.113 | 2.338 | 20.7 | 1.358 | 2.454 | 1.8 |
| geometric mean | | | 4.9 | | | 1.0 |

A time of clrust's is good to about a tenth, and not only because a machine
has other things to do: the same compiled code runs that much faster or
slower with where it comes to lie in the executable. `chains` was built
eight times with nothing changed but how many functions that are never
called stood at the end of the file, and its `clrust build --release` took
from 2.18 to 2.36 seconds.

So clrust's code runs about as fast as what rustc makes when it is not asked
to optimize, and rustc's optimizer is some five times ahead: hardly at all
where the work is floats in local variables or allocation, and most where
rustc makes one loop out of many small pieces. What costs the time, where it
is lost:

- **An iterator is a closure that is called for each item**, and an adaptor
  is another closure around it. `zip` and `enumerate` make a tuple for each
  item as well. rustc compiles a whole chain into one loop (`chains`).
- **`bodies[i].x` is looked up each time it is written.** The index is
  checked and the struct fetched for each, where rustc keeps what it has
  already found (`orbits`).
- **A `Vec` holds Lisp objects, whatever its type.** An item of a `Vec<bool>`
  is a word, not a byte (`sieve`), and a float that is stored in a `Vec<f64>`
  is allocated.
- **What goes from one function to another goes as a Lisp object.** An `f64`
  that a function returns is allocated, and so is a `u64` that is too big for
  a fixnum. Inside a function they are in registers (`mix`, `shapes`).
- **A call through `dyn` is a call of a generic function**, which finds its
  method by the class of the value (`shapes`).
- **A `&mut` to a variable is an object** that is made for the purpose, with
  two closures in it (`words`).

`--release` changes little here: it leaves out the overflow checks, and those
are cheap. Lisp's own checks stay in either way, so `(mean "fathom")` is a
type error, and the Lisp goes on. Compiling without them was tried: two of
the nine programs ran an eighth faster and the rest the same.

An executable is a whole Lisp with the program in it: 48 megabytes, or 13
with `--compress`. Running, it has 50 megabytes in use before the program has
made anything of its own, and 110 by the time Lisp first collects what the
program threw away, where rustc's has under two. Building one takes a fifth
of a second.

---

[All the documentation](README.md)
