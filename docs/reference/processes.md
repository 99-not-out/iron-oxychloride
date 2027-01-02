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
- **That takes about 1 ms, or about 90.** SBCL has two ways to start a program.
  With `posix_spawn` it takes as long as it does under rustc, some 1 ms on one
  machine. But SBCL does not pass on a `current_dir` then, and looks for the
  program along this process's `PATH`. So where the `Command` has a
  `current_dir`, or has a `PATH` of its own (or none, by `env_clear`) and only
  a name to look for, SBCL makes a copy of the whole process first, as `fork`
  does. That took 90 ms for what `clrust build` makes, and the longer the
  larger the program. Where many programs are to be started elsewhere,
  `Command::new("sh").args(["-c", "cd there && ls"])` is the quick way.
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
- **What shares a terminal can read from it**, as an editor or a pager has to,
  and Ctrl-C ends the two together. A program that is given something else to
  read, a pipe or nothing at all, is in a process group of its own, where
  under rustc it is in this one's: Ctrl-C does not reach it.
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

These are left out: an `impl Termination` of the program's own, and what
`std::os::unix::process` adds (`exec`, `uid`, `ExitStatus::signal`). A
`current_dir` that is a file is a `NotADirectory`, where rustc on macOS has
`NotFound`. `{:#?}` shows a `Command` on one line. And a
`Child` can be written as a struct literal, which rustc refuses because one
of its fields is private.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
