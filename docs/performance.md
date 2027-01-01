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
      (f64/ sum (float casts 0.0d0)))))
```

The loop in it allocates nothing. `sum` is a float in a register, and adding
to it is one instruction of the machine's, as `(disassemble 'mean)` shows.
(`with-rust-floats` lets a float overflow, or be divided by zero, as Rust's
are: the answer is an infinity or a NaN, where Lisp would signal an error.
`f64/` is the machine's division and no more. Lisp's own `/` is that too,
but of it the compiler reasons that `x / x` is 1, which a nought divided by
itself is not.)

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
| `mandel`: floats in local variables | 0.298 | 0.318 | 1.1 | 0.614 | 0.319 | 0.5 |
| `trees`: boxes made, walked and thrown away | 0.239 | 0.273 | 1.1 | 0.436 | 0.338 | 0.8 |
| `mix`: 64-bit integers that wrap, shift and rotate | 0.151 | 0.475 | 3.1 | 0.598 | 0.476 | 0.8 |
| `sieve`: a `Vec<bool>`, indexed | 0.040 | 0.221 | 5.5 | 0.203 | 0.233 | 1.1 |
| `sorting`: `sort` and `binary_search` over a `Vec<u64>` | 0.092 | 0.539 | 5.9 | 1.278 | 0.545 | 0.4 |
| `words`: strings counted in a `HashMap` | 0.139 | 0.869 | 6.2 | 0.846 | 0.907 | 1.1 |
| `shapes`: calls through `dyn` | 0.121 | 0.801 | 6.6 | 0.256 | 0.828 | 3.2 |
| `orbits`: floats in a `Vec` of structs | 0.186 | 2.717 | 14.6 | 2.592 | 3.181 | 1.2 |
| `chains`: iterator adaptors and closures | 0.113 | 2.079 | 18.3 | 1.393 | 2.408 | 1.7 |
| geometric mean | | | 4.8 | | | 1.0 |

A time of clrust's is good to about a tenth, and not only because a machine
has other things to do: the same compiled code runs that much faster or
slower with where it comes to lie in the executable. `chains` was built
eight times with nothing changed but how many functions that are never
called stood at the end of the file, and its `clrust build --release` took
from 2.02 to 2.11 seconds; in the two runs of all nine that were made the
same day, 1.94 and 2.08. With such functions added to the runtime instead, it
was from 2.08 to 2.38.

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
  two closures in it (`words`). A `for` over `iter_mut()` makes none for
  an item that its body only reads and writes: it goes to each where it
  lies in the row.

`--release` changes little for six of the nine: it leaves out the overflow
checks, and those are cheap. `chains`, `orbits` and `trees` are a sixth to a
quarter slower as builds that check, and some of that is not the checks. A
build that checks keeps more for the debugger, and so that SBCL does not
hold on to every variable that is used once, which made some functions take
a minute to compile, [it is told not to](contributing.md#how-it-works).
Where it would have known more of a value for having had the variable, the
code is slower: `orbits` loses a sixth to that and `trees` a tenth. Lisp's
own checks stay in either way, so `(mean "fathom")` is a
type error, and the Lisp goes on. Compiling without them was tried: two of
the nine programs ran an eighth faster and the rest the same.

An executable is a whole Lisp with the program in it: 47 megabytes, or 13
with `--compress`. Running, it has 60 megabytes in use before the program has
made anything of its own, and 120 by the time Lisp first collects what the
program threw away, where rustc's has under two. Building one takes a quarter
of a second.

---

[All the documentation](README.md)
