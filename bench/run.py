#!/usr/bin/env python3
"""How fast a program runs as clrust builds it, beside the same program as rustc builds it.

    bench/run.py                 build and time every program in this directory
    bench/run.py mix sieve       only those
    bench/run.py some/tides.rs   a program of your own: any file that both compilers take
    bench/run.py --runs N        how many times each executable is run (default 5)
    bench/run.py --clrust PATH   the clrust to build with (default: this checkout's bin/clrust)
    bench/run.py --keep          leave the executables in build/bench (clrust's are 68 MB each)

Each program is built four ways, into build/bench:

    rustc -O                 a release build: integer overflow wraps, the code is optimized
    clrust build --release   overflow wraps
    rustc                    a debug build: overflow panics
    clrust build             overflow panics

The four have to print the same and end the same, or the program is not timed: that is said,
and this script ends with 1. (A program that overflows an integer is such a one: its release
builds wrap and its debug builds panic.)

A time is from starting the executable to its end, by the clock on the wall, and it is the
least of the N runs. Each executable is run once before those, which is not counted: the
first run of a new file is slowed by the system looking it over. Memory is the most that a
run had in use at one time. Under each column of ratios stands their geometric mean.

The programs are small, each a different kind of work, and none reads anything: how much
work there is stands at the top of each as constants, sized so that rustc's release build
takes a twentieth of a second or more.

Needs rustc and a built clrust.
"""

import argparse
import math
import os
import platform
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORK = os.path.join(ROOT, "build", "bench")
RUSTC = ["rustc", "--edition", "2021", "-A", "warnings"]

# (what the build is called, what its file ends with, the command that makes it: in which
# CLRUST, SOURCE and EXE stand for the three files)
BUILDS = [
    ("rustc -O", "rustc-o", RUSTC + ["-O", "-o", "EXE", "SOURCE"]),
    ("clrust --release", "clrust-release", ["CLRUST", "build", "--release", "SOURCE", "-o", "EXE"]),
    ("rustc", "rustc", RUSTC + ["-o", "EXE", "SOURCE"]),
    ("clrust", "clrust", ["CLRUST", "build", "SOURCE", "-o", "EXE"]),
]
# (a build of clrust's, and the build of rustc's that it is set beside)
PAIRS = [("clrust --release", "rustc -O"), ("clrust", "rustc")]


def run(command, limit):
    """Run COMMAND to its end, or for LIMIT seconds.
    => (seconds, what it printed, its exit status, the most bytes it had in use)."""
    start = time.perf_counter()
    child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT)
    assert child.stdout is not None
    watch = threading.Timer(limit, child.kill)
    watch.start()
    try:
        printed = child.stdout.read()
        _, status, usage = os.wait4(child.pid, 0)
    finally:
        watch.cancel()
    seconds = time.perf_counter() - start
    child.stdout.close()
    # (the child has been waited for here, so that Popen does not wait for it again)
    child.returncode = os.waitstatus_to_exitcode(status)
    # (macOS counts bytes, Linux kilobytes)
    memory = usage.ru_maxrss * (1 if sys.platform == "darwin" else 1024)
    return seconds, printed.decode("utf-8", "replace"), child.returncode, memory


def source_of(name):
    """The file that NAME means: itself, if it is one, or the program of that name here."""
    return name if name.endswith(".rs") else os.path.join(HERE, name + ".rs")


def measure(source, clrust, runs, limit, keep):
    """Build the program in SOURCE each way and run each build RUNS times.
    => {build: {"build": seconds, "size": bytes, "run": seconds, "memory": bytes}}, or a
    string that says what went wrong."""
    if not os.path.exists(source):
        return "there is no %s" % os.path.relpath(source)
    name = os.path.basename(source)[:-len(".rs")]
    measured, shown = {}, None
    for build, suffix, command in BUILDS:
        exe = os.path.join(WORK, "%s.%s" % (name, suffix))
        if os.path.exists(exe):
            os.remove(exe)
        try:
            files = {"CLRUST": clrust, "SOURCE": source, "EXE": exe}
            seconds, said, status, _ = run([files.get(word, word) for word in command], limit)
            if status != 0 or not os.path.exists(exe):
                return "%s did not build it:\n%s" % (build, said.rstrip())
            best = {"build": seconds, "size": os.path.getsize(exe)}
            for counted in [False] + [True] * runs:
                seconds, printed, status, memory = run([exe], limit)
                if seconds >= limit:
                    return "the %s build was stopped after %d seconds" % (build, limit)
                if shown is None:
                    shown = (printed, status)
                elif (printed, status) != shown:
                    return ("the %s build does not do what the %s build does:\n"
                            "%s\n(exit %d), not\n%s\n(exit %d)"
                            % (build, BUILDS[0][0], printed.rstrip(), status,
                               shown[0].rstrip(), shown[1]))
                if counted:
                    best["run"] = min(best.get("run", seconds), seconds)
                    best["memory"] = max(best.get("memory", 0), memory)
            measured[build] = best
        finally:
            if not keep and os.path.exists(exe):
                os.remove(exe)
    return measured


def table(title, rows, cell, ratio=None):
    """Print one table: a line for each of ROWS, (name, measured), with CELL of each build;
    and beside each of clrust's how many times rustc's it is, if RATIO is given, the function
    that gives the number to divide. Their geometric mean is the last line."""
    print()
    print(title)
    heads = ["%-9s" % ""]
    for ours, theirs in PAIRS:
        heads += ["%10s" % theirs, "%17s" % ours] + (["%8s" % "times"] if ratio else [])
    print(" ".join(heads))
    ratios = {ours: [] for ours, _ in PAIRS}
    for name, measured in rows:
        cells = ["%-9s" % name]
        for ours, theirs in PAIRS:
            a, b = measured[theirs], measured[ours]
            cells += ["%10s" % cell(a), "%17s" % cell(b)]
            if ratio:
                ratios[ours].append(ratio(b) / ratio(a))
                cells.append("%7.1fx" % ratios[ours][-1])
        print(" ".join(cells))
    if ratio and len(rows) > 1:
        cells = ["%-9s" % "mean"]
        for ours, _ in PAIRS:
            mean = math.exp(sum(math.log(r) for r in ratios[ours]) / len(ratios[ours]))
            cells += ["%10s" % "", "%17s" % "", "%7.1fx" % mean]
        print(" ".join(cells))


def megabytes(count):
    return "%.1f" % (count / 1e6)


def version(command):
    try:
        return subprocess.run(command, capture_output=True, text=True).stdout.strip().splitlines()[0]
    except (OSError, IndexError):
        return "%s: not found" % command[0]


def main():
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("names", nargs="*",
                        help="the programs to time, by name or as files (default: all of them)")
    parser.add_argument("--runs", type=int, default=5, help="runs of each executable (default 5)")
    parser.add_argument("--clrust", default=os.path.join(ROOT, "bin", "clrust"),
                        help="the clrust to build with")
    parser.add_argument("--limit", type=float, default=600.0,
                        help="seconds after which a build or a run is stopped (default 600)")
    parser.add_argument("--keep", action="store_true",
                        help="leave the executables in build/bench")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs takes a number above 0")
    names = args.names or sorted(f[:-3] for f in os.listdir(HERE) if f.endswith(".rs"))
    os.makedirs(WORK, exist_ok=True)
    # (clrust builds its own image when its sources have changed: before anything is timed)
    subprocess.run([args.clrust, "eval", "1"], stdin=subprocess.DEVNULL, capture_output=True)
    print("%s; %s; %s %s" % (version(["rustc", "--version"]), version(["sbcl", "--version"]),
                             platform.system(), platform.machine()))
    rows, wrong = [], False
    for name in names:
        source = source_of(name)
        measured = measure(source, args.clrust, args.runs, args.limit, args.keep)
        if isinstance(measured, str):
            print("%s: %s" % (name, measured), file=sys.stderr)
            wrong = True
        else:
            rows.append((os.path.basename(source)[:-len(".rs")], measured))
    if rows:
        runs = "the least of %d runs" % args.runs if args.runs > 1 else "one run"
        table("Seconds to run, %s; and how many times rustc's time clrust's is" % runs, rows,
              lambda m: "%.3f" % m["run"], ratio=lambda m: m["run"])
        table("Megabytes in use at most", rows, lambda m: megabytes(m["memory"]),
              ratio=lambda m: m["memory"])
        table("Seconds to build", rows, lambda m: "%.2f" % m["build"])
        table("Megabytes of executable", rows, lambda m: megabytes(m["size"]))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
