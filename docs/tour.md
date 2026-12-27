# The tour

Eleven steps through clrust in Emacs: from compiling a file to changing a
function while it runs. Each step is a file under `examples/` and a few keys.

You need SBCL and Emacs 29 or later. `bin/clrust-emacs` is a self-contained
Emacs configuration, so your own `~/.emacs.d` is neither read nor written.
Its first run installs SLIME and rust-mode into `emacs/elpa`, which needs the
network once. [The Emacs mode](emacs.md) has every key and how to use the
mode from your own configuration.

No Emacs? `bin/clrust repl examples/demo.rs` loads a file and starts
[the `rust>` prompt](repl.md), where a comma before a form evaluates Lisp:
`,(add 4294967295 2)`. Steps 2, 4 and 8 work there as they are written, and
steps 10 and 11 are command lines.

## The steps

Run `bin/clrust-emacs`. It opens `examples/demo.rs` on the left and a Lisp
REPL, in the package `RUST-USER`, on the right.

1. **Compile.** `C-c C-k` compiles the file; `C-c C-r` calls `main`, and its
   output appears in the REPL. `C-c C-c` compiles only the item under the
   cursor.

2. **Call Rust from Lisp.** `C-c C-z` goes to the REPL:

   ```lisp
   (add 4294967295 2)                                   ; => 1
   (mapcar #'fib '(10 20 30))
   (point.manhattan (make-point :x 1 :y 2) (make-point :x 4 :y 6))   ; => 7
   (area (make-shape-circle :center (make-point :x 0 :y 0) :radius 2d0))
   (describe 'add)
   ```

3. **Look inside.** With the cursor in a function, `C-c RET` shows the Lisp it
   compiled to, `C-c M-d` shows its machine code, and `C-c C-t` traces it (run
   `(fib 5)` afterwards to see the calls).

4. **Panic into the debugger.** A panic is a Lisp condition:

   ```lisp
   (total-ports "8080" "http")
   ```

   The SLIME debugger opens with Rust's message (`` called `Result::unwrap()`
   on an `Err` value: ParseIntError { kind: InvalidDigit } ``), the Rust
   functions on the stack, and a `USE-VALUE` restart. Press `0`, type `80`,
   and the call finishes with `8160`. Overflow panics offer `WRAP`, and
   out-of-range indexing offers `USE-INDEX`.

5. **Redefine a function while it runs.** Open `examples/live.rs`, compile it
   with `C-c C-k`, and run `(main)` in the REPL. It prints a line every
   second. While it runs, change the string that `mood` returns and press
   `C-c C-c`: the next line uses the new definition.

6. **Write Rust macros in Lisp.** Rust source is s-expressions to the
   compiler, so `defmacro` is the proc-macro system. Open
   `examples/macros.lisp`, compile it with `C-c C-k`, and run `(tour)`.

7. **Implement a Rust trait in Lisp.** `examples/solids.rs` has a trait
   `Solid` and some types that implement it. Open `examples/solids.lisp`,
   compile it with `C-c C-k`, and run `(solid-tour)`: a Lisp class and Lisp's
   lists implement `Solid` too, Rust functions take them as `&dyn Solid`, and
   an `:around` method changes what Rust's own callers get.

8. **Use something generic.** `examples/ring.rs` has a ring buffer,
   `Ring<T>`, and a function `tally<T>`. Compile it with `C-c C-k`. Each is
   now a Lisp struct or function for every type that `main` uses it with:

   ```lisp
   (apropos "TALLY<")                            ; TALLY<I32> and TALLY<STRING>
   (tally<i32> (vector 3 1 3) 3)                 ; => 2
   (rust:eval "tally(&['a', 'b', 'a'], &'a')")   ; => 2, and now there is a TALLY<CHAR>
   ```

   With the cursor in `tally`, `C-c RET` shows all of them and `C-c C-t`
   traces all of them. In `Ring::push`, `C-c C-y` asks which `Ring` you mean.

9. **Start threads.** `examples/crew.rs` unloads a ship with three cranes, each
   a thread. Compile it with `C-c C-k` and run it with `C-c C-r`: what the
   threads print arrives in the REPL, and so does the panic of the one that
   drops its load, which stops nothing else. A Rust thread is a Lisp thread:

   ```lisp
   (defvar *watch* (watch.keep "night watch"))   ; a thread that waits to be told
   ;; M-x slime-list-threads shows it, by the name Rust gave it
   (watch.report *watch* "a light to the north")
   (watch.stand-down *watch*)                    ; => 1, and the thread is done
   ```

10. **Call Lisp from Rust.** `examples/interop.rs` declares Lisp functions in
    an `extern "Lisp"` block and calls them, bignums included.

11. **Ship a binary.** `bin/clrust build examples/demo.rs -o build/demo` writes a
    standalone executable: about 48 MB, starting in under 20 ms. With
    `--compress` it is 13 MB and starts in about 40 ms.

## Where next

- [What clrust adds to Rust](beyond-rust.md) goes through the same ground
  without an editor, and says what each of these costs.
- [Lisp and Rust together](lisp-interop.md) has how each Rust thing looks
  from Lisp.
- [The compiler guide](compiler-guide.md) is for running Rust programs and
  nothing more.

---

[All the documentation](README.md)
