# The Emacs mode

`clrust-mode` is a minor mode for Rust buffers. It sends Rust to a running
SBCL through [SLIME](https://slime.common-lisp.dev/), the way SLIME sends
Lisp: compile the function around the cursor, look at what it became, trace
it, call it from the Lisp REPL beside it. The keys are SLIME's own where
SLIME has one for the same thing.

- [The quick way: `bin/clrust-emacs`](#the-quick-way-binclrust-emacs)
- [Keys in a Rust buffer](#keys-in-a-rust-buffer)
- [What happens when you compile](#what-happens-when-you-compile)
- [From your own configuration](#from-your-own-configuration)
- [Options](#options)
- [Checking it](#checking-it)

## The quick way: `bin/clrust-emacs`

```sh
bin/clrust-emacs                 # opens examples/demo.rs beside a Lisp REPL
bin/clrust-emacs FILE.rs ...     # or the files you name
```

This starts Emacs with a configuration of its own, `emacs/init.el`, so your
`~/.emacs.d` is neither read nor written. It needs Emacs 29 or later, for
`--init-directory`. Everything that Emacs wants to save lands under `emacs/`.

The first run installs SLIME and
[rust-mode](https://github.com/rust-lang/rust-mode) from GNU ELPA and NonGNU
ELPA into `emacs/elpa`, which needs the network once, and compiles SLIME's
Lisp side into `emacs/swank-fasl`. Later runs go straight to starting SBCL
with clrust loaded and connecting to it.

`CLRUST_EMACS=/path/to/emacs bin/clrust-emacs` picks the Emacs. The Lisp is
the `sbcl` on your `PATH`, unless the option `clrust-sbcl` names another.

[The tour](tour.md) is eleven steps from there.

## Keys in a Rust buffer

| Key | Does |
| --- | --- |
| `C-c C-c` (also `C-M-x`) | compile the item around the cursor |
| `C-c C-k` | compile the whole buffer |
| `C-c C-r` | call `main` |
| `C-c M-t` | compile the buffer with its tests, and run them |
| `C-c C-e` | evaluate Rust: the region, or an expression you type |
| `C-c RET` | show the Lisp that the item compiles to |
| `C-c M-m` | show the Rust that the macro call around the cursor writes; with `C-u`, all the way |
| `C-c M-d` | disassemble the function around the cursor |
| `C-c C-t` | trace or untrace it |
| `C-c C-y` | start a call to it in the Lisp REPL |
| `C-c C-z` | go to the Lisp REPL |

Each is a command that `M-x` finds: `clrust-compile-defun`,
`clrust-compile-buffer`, `clrust-run-main`, `clrust-test-buffer`,
`clrust-eval`, `clrust-expand`, `clrust-macroexpand`, `clrust-disassemble`,
`clrust-toggle-trace`, `clrust-call-defun` and `clrust-switch-to-repl`.
`C-c C-l` compiles the buffer as `C-c C-k` does, and `C-x C-e` the item as
`C-c C-c` does.

Inside `impl Solid for Sphere`, "the function around the cursor" is that
impl's method: `C-c RET` shows its `defmethod`, and `C-c M-d` its machine code.
Inside something generic it is every Lisp function made from it so far: they
are shown, traced and disassembled together, and `C-c C-y` asks which one to
call when there are several.

What a command has to show goes into a buffer of its own, which `q` puts
away: `*clrust lisp*` for the Lisp that an item compiled to,
`*clrust macroexpansion*` for the Rust that a macro wrote,
`*clrust disassembly*` and `*clrust tests*`.

## What happens when you compile

`C-c C-c` sends the item around the cursor to the Lisp, where it is checked
and compiled as part of the program that is already there. It takes effect
at once: a function that is compiled again is the one that its callers get
from their next call on, in a program that is running as much as in one that
is not. That is how step 5 of [the tour](tour.md) changes `examples/live.rs`
while it prints.

Compile errors are shown in rustc's style and move the cursor to the error.
`M-x clrust-repl` starts [the `rust>` prompt](repl.md) inside the Lisp REPL.

What the program prints goes to the Lisp REPL, and a panic opens SLIME's
debugger with Rust's message, the Rust functions on the stack and the
restarts that the panic offers. Press the number of one.
[A panic you can answer](beyond-rust.md#a-panic-you-can-answer) says what
each does.

The Lisp REPL is in the package that the buffer's Rust is compiled into,
`RUST-USER` unless the buffer says otherwise, so a Rust function is called
there by its name: `(add 1 2)`. `C-c C-y` writes the start of such a call
for the function around the cursor.

## From your own configuration

Install `slime` and `rust-mode` from your package archive, then:

```elisp
(load "/path/to/clrust/emacs/clrust.el")
(add-hook 'rust-mode-hook #'clrust-mode)
```

`M-x clrust-slime` starts SBCL with the compiler loaded and connects SLIME to
it. It loads clrust from its sources through ASDF, so nothing has to be built
first. If you have a SLIME connection already, load the system into it
yourself and the keys work as they are:

```lisp
(asdf:load-asd "/path/to/clrust/clrust.asd")
(asdf:load-system :clrust)
```

## Options

`M-x customize-group RET clrust` shows them.

| Option | Default | |
| --- | --- | --- |
| `clrust-sbcl` | `"sbcl"` | the SBCL that `M-x clrust-slime` runs |
| `clrust-swank-fasl-directory` | `nil` | where SLIME's Lisp side keeps its compiled files; `nil` is SLIME's default, a directory under `~/.slime` |
| `clrust-show-key-hints` | `nil` | whether Rust buffers show the keys in their header line. The demo configuration turns it on |
| `clrust-package` | `"RUST-USER"` | the Lisp package that this buffer's Rust is compiled into. It is local to a buffer and safe as a file-local variable |

Two files that should not see each other's names can say so at their tops:

```rust
// -*- clrust-package: "SURVEY" -*-
```

## Checking it

```sh
tests/emacs.sh         # 63 checks through a real SLIME session, in batch
```

The script starts Emacs in batch mode with the demo configuration, connects
SLIME as `bin/clrust-emacs` does, runs the commands of `clrust.el` on the
example files and checks what each reports. It needs the packages, so run
`bin/clrust-emacs` once first. It is timing-sensitive: run it on a machine
that is doing nothing else.

---

[All the documentation](README.md)
