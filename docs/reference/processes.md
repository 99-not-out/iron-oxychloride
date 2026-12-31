# A `Command` is started by `run-program`

`Command` starts another program with SBCL's `run-program`, and the ends of
the child's pipes are Lisp streams.

```rust
use std::io::Write;
use std::process::{Command, Stdio};

fn sorted(names: &[&str]) -> String {
    let mut sort = Command::new("sort")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .expect("there is no `sort` to run");
    let mut unsorted = sort.stdin.take().unwrap();
    for name in names {
        writeln!(unsorted, "{name}").unwrap();
    }
    drop(unsorted); // the end of the pipe is shut: `sort` has it all
    let out = sort.wait_with_output().unwrap();
    String::from_utf8(out.stdout).unwrap()
}
```

```lisp
(sorted #("ketch" "brig" "yawl"))
;; => "brig
;; ketch
;; yawl
;; "
```

`std::process` has `Command` (`new`, `arg`, `args`, `env`, `envs`,
`env_remove`, `env_clear`, `current_dir`, `stdin`, `stdout`, `stderr`,
`spawn`, `output`, `status`, `get_program`); `Stdio` (`piped`, `null`,
`inherit`, and `from` a `File` or the end of another program's pipe, which is
how a pipeline is made); `Child` (`wait`, `try_wait`, `kill`, `id`,
`wait_with_output`, and its `stdin`, `stdout` and `stderr`); `ExitStatus`
(`success`, `code`); `Output`; `process::id` and `process::exit`.

- **The program is started by `sb-ext:run-program`**, and it is the Lisp
  that waits for it. One that is not there, or that may not be run, is the
  `Err` that Rust gives (`NotFound`, `PermissionDenied`), and nothing is
  started.
- **The end of a pipe is a Lisp stream**, as [a `File`
  is](files-and-streams.md): `write!` writes to a
  `ChildStdin`, a `BufReader` reads the lines of a `ChildStdout`, and so does
  `read-line`. What is written is in the pipe at once. Unlike a `File`, the
  end of a pipe is shut when its owner is done with it, since that is what
  tells the program at the other end that there is no more to come.
- **What the program prints goes where this program's output goes**, unless
  the `Command` says otherwise. Where `*standard-output*` is on a descriptor,
  a terminal or a file, the program is given the descriptor. Where it is not,
  in SLIME or inside `with-output-to-string`, what the program prints is
  copied there while the program is waited for. Standard input is shared
  only where it is on a descriptor: otherwise the program has nothing to
  read.
- **A program that is started has SIGPIPE as a Rust program's has**: `yes |
  head -n 3` ends without a word. A Lisp process ignores SIGPIPE, and what a
  process ignores, the programs it starts ignore too. So from its first
  `Command` on, the Lisp catches SIGPIPE instead, and does nothing about it:
  to the Lisp that is what ignoring was, and the programs it starts do not
  inherit it.

`main` can say what the program leaves with. It returns an `ExitCode`, or a
`Result<ExitCode, E>`, whose `Err` is printed and leaves with 1, as that of
any `main` does:

```rust
use std::process::ExitCode;

fn main() -> ExitCode {
    let hands = std::env::args().skip(1).count();
    println!("{hands} aboard");
    if hands < 3 {
        return ExitCode::from(4);
    }
    ExitCode::SUCCESS
}
```

```
$ bin/clrust status.rs Ada Bo; echo $?
2 aboard
4
```

`process::abort()` stops the program there and then with 134, which is what a
shell reports of a program that aborted; the program was not sent the signal,
and `ExitStatus::code()` has the number where rustc's is `None`.

These are left out: `Command::get_args`, `get_envs` and `get_current_dir`;
an `impl Termination` of the program's own; and what `std::os::unix::process`
adds (`exec`, `uid`, `ExitStatus::signal`). The
program is looked for along the `PATH` of this process, even when the
`Command` gives it another. `{:#?}` shows a `Command` on one line. And a
`Child` can be written as a struct literal, which rustc refuses because one
of its fields is private.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
