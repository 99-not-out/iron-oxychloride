#!/usr/bin/env python3
"""terminal.py: programs that start others where there is a terminal.

The rest of the suite has none, and there are two things that only go wrong at
one. A program that shares it, and reads from it, is stopped by the system if
it is not of the process group that the terminal is for: `git commit` would
open an editor that never answers. And a program that a shell has in the
background is stopped if it takes the terminal for itself. Each is asked both
with SBCL's posix_spawn and with its fork, which a `current_dir` makes it use.

Run by tests/run.sh, or by itself."""
import os, pathlib, pty, select, signal, sys, tempfile, time

CLRUST = pathlib.Path(__file__).resolve().parent.parent / "bin" / "clrust"
LIMIT = 60

READS = """
use std::process::Command;
fn main() {
    let ask = ["-c", "read said; echo heard $said"];
    println!("{}", Command::new("sh").args(ask).status().unwrap());
    println!("{}", Command::new("sh").args(ask).current_dir("/").status().unwrap());
}
"""
STARTS = """
use std::process::Command;
fn main() {
    println!("{}", Command::new("echo").arg("here").status().unwrap());
    println!("{}", Command::new("echo").arg("there").current_dir("/").status().unwrap());
}
"""


def in_background(command):
    """Run COMMAND as a shell runs `command &`, and say how that ended."""
    child = os.fork()
    if child == 0:
        os.setpgid(0, 0)
        os.execv(command[0], command)
    _, status = os.waitpid(child, os.WUNTRACED)
    if os.WIFSTOPPED(status):
        os.killpg(child, signal.SIGKILL)
        return f"stopped by {signal.Signals(os.WSTOPSIG(status)).name}"
    return "over"


def at_terminal(command, typed="", background=False):
    """What is on the terminal once COMMAND, started at one of its own, is over,
    TYPED having been typed: the lines but those typed."""
    leader, terminal = pty.fork()
    if leader == 0:
        if background:
            print(in_background(command), flush=True)
            os._exit(0)
        os.execv(command[0], command)
    os.write(terminal, typed.encode())
    shown, end = b"", time.time() + LIMIT
    while True:
        ready, _, _ = select.select([terminal], [], [], max(0, end - time.time()))
        if not ready:
            os.killpg(leader, signal.SIGKILL)
            shown += b"\nnot over after %d seconds\n" % LIMIT
            break
        try:
            more = os.read(terminal, 4096)
        except OSError:             # as Linux says that the terminal is shut
            break
        if not more:
            break
        shown += more
    os.waitpid(leader, 0)
    os.close(terminal)
    return [line for line in shown.decode().splitlines() if line and line not in typed.split("\n")]


def main():
    failed = 0
    with tempfile.TemporaryDirectory() as directory:
        def command(name, text):
            path = pathlib.Path(directory, name)
            path.write_text(text)
            return [str(CLRUST), str(path)]
        ended = "exit status: 0"
        for what, wanted, got in (
            ("what shares the terminal reads from it",
             ["heard one", ended, "heard two", ended],
             at_terminal(command("reads.rs", READS), typed="one\ntwo\n")),
            ("a program in the background is not stopped",
             ["here", ended, "there", ended, "over"],
             at_terminal(command("starts.rs", STARTS), background=True)),
        ):
            if got != wanted:
                failed += 1
                print(f"FAIL terminal: {what}\n  expected: {wanted}\n  got:      {got}")
    if not failed:
        print("ok   terminal (2 programs)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
