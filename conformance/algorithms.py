#!/usr/bin/env python3
"""How much of TheAlgorithms/Rust has tests that come out the same under clrust as under rustc.

    conformance/algorithms.py               run every file's tests, then rewrite the results and
                                            the report
    conformance/algorithms.py sorting/      run the files whose path contains "sorting/" and show
                                            why each one fails; nothing is rewritten
    conformance/algorithms.py --note TEXT   label the line this run adds to the history
    conformance/algorithms.py --jobs N      files to run at once (default: one per core)

TheAlgorithms/Rust (https://github.com/TheAlgorithms/Rust, at the commit pinned below) is a
collection of algorithms by many hands: each in a file of its own, with its unit tests in the
same file. None of it was written with clrust in mind, which is the point of it here.

The repository decides nothing else. rustc does: a file counts when rustc compiles a copy of
it on its own, in a directory with nothing else in it and with no crate but the standard
library; it has tests; and they report the same thing each of three times, run one at a time,
in a directory of their own, within ten seconds a time. That leaves out the files that need
another file of the repository or another crate, and any whose tests come out one way now
and another way then.

A file passes when `clrust test` reports the same of it: the same tests, each coming out as it
did, the same words from each one that fails, and the same exit status. Where a panic was, and
how long the tests took, are no part of a report: tests/run.sh sets the reports of clrust's own
unit tests against rustc's in the same way. conformance/test_algorithms.py checks how this
scorer does it.

Needs rustc, git and a built clrust. The repository is fetched into build/algorithms, and what
rustc made of each file is remembered there, so only the first run is slow. Nothing of the
repository is kept anywhere else.
"""

import argparse
import concurrent.futures
import datetime
import difflib
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORK = os.path.join(ROOT, "build", "algorithms")
CLRUST = os.path.join(ROOT, "bin", "clrust")

REPO_URL = "https://github.com/TheAlgorithms/Rust"
REPO_REV = "976f1cdcdab3fab85301c38b28c28e6c5c503e9a"  # 26 November 2026
EDITION = "2021"       # as its Cargo.toml says

RESULTS = os.path.join(HERE, "algorithms.tsv")
HISTORY = os.path.join(HERE, "algorithms-history.tsv")
REPORT = os.path.join(HERE, "algorithms.md")
README = os.path.join(ROOT, "README.md")
GUIDE = os.path.join(ROOT, "docs", "conformance.md")  # the score is said there as well

RUNS = 3               # times the tests that rustc built are run, to see what is the same each time
RUN_SECONDS = 10       # each of them gets this long
CLRUST_SECONDS = 60    # clrust compiles and runs in one go
CACHE_FORMAT = 1       # raise to throw away what is remembered about rustc

# What this shares with the scorer of Rust by Example: how a process is run and stopped.
_spec = importlib.util.spec_from_file_location("conformance_run", os.path.join(HERE, "run.py"))
book = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(book)
Ran, run, git, percent, first_line = book.Ran, book.run, book.git, book.percent, book.first_line


def scratch():
    os.makedirs(os.path.join(WORK, "tmp"), exist_ok=True)
    return tempfile.TemporaryDirectory(dir=os.path.join(WORK, "tmp"))


# ---------------------------------------------------------------- the repository

def fetch():
    """The directory of the repository's Rust, fetched first if it is not there."""
    repo = os.path.join(WORK, "Rust")
    if os.path.isdir(os.path.join(repo, ".git")) and git("rev-parse", "HEAD", cwd=repo) == REPO_REV:
        return os.path.join(repo, "src")
    print("fetching TheAlgorithms/Rust at %s ..." % REPO_REV[:7], file=sys.stderr)
    os.makedirs(repo, exist_ok=True)
    for args in (["init", "-q"], ["fetch", "-q", "--depth", "1", REPO_URL, REPO_REV],
                 ["checkout", "-q", "FETCH_HEAD"]):
        if subprocess.run(["git"] + args, cwd=repo).returncode != 0:
            sys.exit("could not fetch %s" % REPO_URL)
    return os.path.join(repo, "src")


class Program:
    """One file: its path under the repository's src without `.rs`, where it is, what it says."""

    def __init__(self, ident, file, code):
        self.id, self.file, self.code = ident, file, code
        self.directory = ident.split("/")[0] if "/" in ident else "."


def programs(src):
    """Every Rust file under SRC. None is left out for what it is called: rustc says which of
    them stand alone. (A link is no file: what it led to would not be the repository's.)"""
    found = []
    for folder, _, files in os.walk(src):
        for name in files:
            path = os.path.join(folder, name)
            if not name.endswith(".rs") or os.path.islink(path):
                continue
            with open(path, encoding="utf-8", errors="replace") as f:
                code = f.read()
            found.append(Program(os.path.relpath(path, src)[:-3].replace(os.sep, "/"), path, code))
    return sorted(found, key=lambda p: p.id)


# ---------------------------------------------------------------- what a test runner said

PANICKED = re.compile(r"^thread '(.*)'(?: \(\d+\))? panicked at .*:$", re.M)
TOOK = re.compile(r"finished in [0-9.]*s$", re.M)
BACKTRACE = re.compile(r"^note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace\n", re.M)
OUTCOME = re.compile(r"^test (.+?) \.\.\. (.+)$", re.M)
AFTER_THE_TESTS = re.compile(r"^(?:failures:|test result: .*)$", re.M)
ENDED = re.compile(r"^test result: ", re.M)


def report(text):
    """What a test runner printed, as it is set against what another printed: without where
    each panic was and which thread of the machine it was in, without how long the tests took,
    and without what rustc says of backtraces. tests/run.sh leaves out the same."""
    text = PANICKED.sub(r"thread '\1' panicked:", text)
    text = TOOK.sub("finished in no time", text)
    return BACKTRACE.sub("", text)


def outcomes(said):
    """{the name of a test: how it came out} from a report. A test is named as the runner names
    it, so one that has to panic is `name - should panic`. What comes after the tests, where
    one that failed is quoted, names no more of them."""
    return dict(OUTCOME.findall(AFTER_THE_TESTS.split(said, maxsplit=1)[0]))


# ---------------------------------------------------------------- what rustc says

def built(program, tmp):
    """Does rustc make tests of a copy of the file, alone in the directory TMP? They are then
    at TMP/tests."""
    name = os.path.basename(program.file)
    shutil.copyfile(program.file, os.path.join(tmp, name))
    made = run(["rustc", "--edition", EDITION, "-A", "warnings", "--test", "--crate-name", "alone",
                "-o", "tests", name], tmp, 300)
    return made.code == 0


def agreed(runs):
    """What the runs of a file's tests, as rustc built them, agree on: {"counts": True, "exit",
    "tests", "report"}, with how many tests there are and what was said of them, or {"counts":
    False, "why"}."""
    if any(r.timed_out for r in runs):
        return {"counts": False, "why": "its tests do not finish in %d seconds" % RUN_SECONDS}
    first = runs[0]
    said = [report(r.stdout.decode("utf-8", "replace")) for r in runs]
    if any(s != said[0] for s in said) or any(r.code != first.code for r in runs):
        return {"counts": False, "why": "its tests say something different each time"}
    if not ENDED.search(said[0]):
        return {"counts": False, "why": "its tests do not run to their end"}
    tests = len(outcomes(said[0]))
    if not tests:
        return {"counts": False, "why": "has no tests"}
    return {"counts": True, "exit": first.code, "tests": tests, "report": said[0]}


def expected(program, rustc_version):
    """What Rust makes of a file's tests: what AGREED gives, or {"counts": False, "why"} where
    rustc makes no tests of the file alone. Remembered under build/algorithms/expected."""
    key = hashlib.sha256(("%d\0%s\0%s\0%s" % (CACHE_FORMAT, rustc_version, EDITION,
                                               program.code)).encode()).hexdigest()
    cache = os.path.join(WORK, "expected", key[:2], key + ".json")
    if os.path.exists(cache):
        with open(cache) as f:
            return json.load(f)
    with scratch() as tmp:
        if built(program, tmp):
            runs = []
            while len(runs) < RUNS and not (runs and runs[-1].timed_out):
                with scratch() as cwd:
                    runs.append(run([os.path.join(tmp, "tests"), "--test-threads=1"], cwd, RUN_SECONDS))
            result = agreed(runs)
        else:
            result = {"counts": False, "why": "rustc does not compile it on its own"}
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    with open(cache + ".part", "w") as f:
        json.dump(result, f)
    os.replace(cache + ".part", cache)
    return result


# ---------------------------------------------------------------- what clrust says

REFUSED = re.compile(r"^error(?:\[E\d+\])?: (.*)$", re.M)


def judge(want, got):
    """(passed, reason) for what clrust did with a file's tests, against what Rust did."""
    if got.timed_out:
        return False, "does not finish in %d seconds" % CLRUST_SECONDS
    said = report(got.stdout.decode("utf-8", "replace"))
    if got.code == want["exit"] and said == want["report"]:
        return True, ""
    err = got.stderr.decode("utf-8", "replace")
    refused = REFUSED.search(err)
    if refused and got.code == 1 and not got.stdout:
        return False, "error: " + refused.group(1).strip()
    if not ENDED.search(said):
        what = first_line(err)
        return False, "stops before its tests are over" + (": " + what if what else "")
    theirs, ours = outcomes(want["report"]), outcomes(said)
    names = sorted(set(theirs) | set(ours))
    differ = [name for name in names if theirs.get(name) != ours.get(name)]
    if differ:
        return False, "%d of %d tests come%s out differently: %s" % (
            len(differ), len(names), "s" if len(differ) == 1 else "", differ[0])
    if got.code != want["exit"]:
        return False, "exits with %s, not %s" % (got.code, want["exit"])
    return False, "a test that fails says something different"


def try_clrust(program, want):
    with scratch() as cwd:
        got = run([CLRUST, "test", program.file, "--test-threads=1"], cwd, CLRUST_SECONDS)
    passed, reason = judge(want, got)
    return passed, reason, got


def scored(program, rustc_version):
    """(program, status, what is written beside it, clrust's run or None, what Rust made of
    it) for one file: a line of the results."""
    want = expected(program, rustc_version)
    if not want["counts"]:
        return program, "skip", want["why"], None, want
    passed, reason, got = try_clrust(program, want)
    return program, "pass" if passed else "fail", reason, got, want


# What stops a file, named from the reason it failed: (pattern, name, detail). The first pattern
# that matches wins. With a detail group, the things it captured are listed.
BLOCKERS = [
    (r"cannot find (?:function |type |macro |trait )?(`[^`]+`)|no method named (`[^`]+`)",
     "Something missing from the standard library", True),
    (r"cannot cast (`[^`]+` as `[^`]+`)", "A cast that clrust does not make", True),
    (r"^\d+ of \d+ tests comes? out differently", "A test comes out differently", None),
    (r"^stops before its tests are over(?:: (.*))?$", "Stops before its tests are over", True),
]


def blocker(reason):
    """(name, detail or None) for the reason a file failed."""
    for pattern, name, detail in BLOCKERS:
        m = re.search(pattern, reason)
        if m:
            return name, next((g for g in m.groups() if g), None) if detail else None
    return (reason[7:] if reason.startswith("error: ") else reason), None


# ---------------------------------------------------------------- the report

def read_history():
    if not os.path.exists(HISTORY):
        return []
    with open(HISTORY, encoding="utf-8") as f:
        return [line.rstrip("\n").split("\t") for line in f if line.strip() and not line.startswith("#")]


def write_outputs(rows, tests, rustc_version, note):
    """rows: (program, status, reason); tests: how many tests each file that counts has, by
    its id."""
    counted = [r for r in rows if r[1] in ("pass", "fail")]
    n, m = sum(r[1] == "pass" for r in counted), len(counted)

    with open(RESULTS, "w", encoding="utf-8") as f:
        f.write("# TheAlgorithms/Rust at %s, against %s. Written by conformance/algorithms.py.\n"
                % (REPO_REV[:7], rustc_version))
        f.write("# pass: its tests report the same under clrust. fail: they do not."
                " skip: rustc makes no tests of it alone that say one thing.\n")
        for program, status, reason in rows:
            f.write("%s\t%s\t%s\n" % (program.id, status, reason))

    history = read_history()
    if note or not history or history[-1][2:4] != [str(n), str(m)]:
        commit = git("rev-parse", "--short", "HEAD") or "-"
        if git("status", "--porcelain", "--", "src"):
            commit += "+"
        history.append([datetime.date.today().isoformat(), commit, str(n), str(m), note or ""])
        with open(HISTORY, "w", encoding="utf-8") as f:
            f.write("# date\tclrust commit (+: with changes not yet committed)\tidentical\tfiles\tnote\n")
            for line in history:
                f.write("\t".join(line) + "\n")

    directories, blockers, skipped = {}, {}, {}
    for program, status, reason in rows:
        if status == "skip":
            skipped[reason] = skipped.get(reason, 0) + 1
            continue
        d = directories.setdefault(program.directory, [0, 0])
        d[1] += 1
        d[0] += status == "pass"
        if status == "fail":
            name, detail = blocker(reason)
            blockers.setdefault(name, []).append(detail)
    ranked = sorted(blockers.items(), key=lambda kv: (-len(kv[1]), kv[0]))

    headline = "TheAlgorithms/Rust: the tests of %d of %d files run identically (%s)" % (n, m, percent(n, m))
    out = ["# TheAlgorithms/Rust", "",
           "**%s.**" % headline, "",
           "[TheAlgorithms/Rust](%s) at commit `%s` is a collection of algorithms by many hands: each"
           % (REPO_URL, REPO_REV[:7]),
           "in a file of its own, with its unit tests in the same file. A file counts when rustc (%s)"
           % rustc_version.split(" (")[0].replace("rustc ", ""),
           "compiles a copy of it on its own, in a directory with nothing else in it; it has tests; and",
           "they report the same thing each of %d times. That leaves out the files that need another file"
           % RUNS,
           "of the repository or another crate. A file passes when `clrust test` reports the same of it:",
           "the same tests, each coming out as it did, the same words from each one that fails, and the",
           "same exit status. Where a panic was, and how long the tests took, are no part of a report.", "",
           "The %d files have %d tests between them." % (m, sum(tests.get(r[0].id, 0) for r in counted)), "",
           "`conformance/algorithms.py` measures all this and rewrites this page. `algorithms.tsv` has the",
           "verdict on each file, and `conformance/algorithms.py sorting/` runs part of the repository and",
           "shows what went wrong in each failure.", "",
           "## What stops the rest", "",
           "Each failing file is listed once: under the first thing clrust complains about in it, or",
           "under what became of its tests.", "",
           "| Files | Stopped by |", "|---:|---|"]
    for name, details in ranked:
        cell = name.replace("|", "\\|")
        seen = {}
        for d in details:
            if d:
                seen[d] = seen.get(d, 0) + 1
        if seen:
            cell += ": " + ", ".join(d.replace("|", "\\|") + (" (%d)" % c if c > 1 else "")
                                     for d, c in sorted(seen.items(), key=lambda kv: (-kv[1], kv[0])))
        out.append("| %d | %s |" % (len(details), cell))
    out += ["", "## By directory", "", "| Directory | Identical | Files | |", "|---|---:|---:|---:|"]
    for name in sorted(directories):
        a, b = directories[name]
        out.append("| %s | %d | %d | %s |" % (name, a, b, percent(a, b)))
    out += ["", "## History", "",
            "A line is added when the score changes. A `+` after the commit means the compiler had",
            "changes that were not yet committed.", "",
            "| Date | clrust | Identical | Files | | Note |", "|---|---|---:|---:|---:|---|"]
    for date, commit, a, b, text in history:
        out.append("| %s | `%s` | %s | %s | %s | %s |" % (date, commit, a, b, percent(int(a), int(b)), text))
    out += ["", "## Left out", "",
            "%d more files do not count:" % sum(skipped.values()), ""]
    for why, count in sorted(skipped.items(), key=lambda kv: (-kv[1], kv[0])):
        out.append("- %d: %s" % (count, why))
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")

    for page in (README, GUIDE):
        if os.path.exists(page):
            with open(page, encoding="utf-8") as f:
                text = f.read()
            new = re.sub(r"(<!-- algorithms -->).*?(<!-- /algorithms -->)",
                         lambda mo: mo.group(1) + headline + mo.group(2), text, flags=re.S)
            if new != text:
                with open(page, "w", encoding="utf-8") as f:
                    f.write(new)
    return headline, ranked


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description="Score clrust against the tests of TheAlgorithms/Rust.")
    ap.add_argument("only", nargs="*", help="run only the files whose path contains one of these")
    ap.add_argument("--note", help="label for the line added to the history")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    args = ap.parse_args()

    rustc_version = subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip()
    if not rustc_version:
        sys.exit("rustc is needed: it decides what each file's tests should report")
    all_programs = programs(fetch())
    chosen = [p for p in all_programs if not args.only or any(s in p.id for s in args.only)]
    if not chosen:
        sys.exit("no file has a path containing %s" % " or ".join(args.only))

    # one call alone first, so a stale compiler image is rebuilt once and not by every job
    with scratch() as tmp:
        with open(os.path.join(tmp, "warm.rs"), "w") as f:
            f.write("fn main() {}\n")
        warm = run([CLRUST, "run", "warm.rs"], tmp, 600)
        if warm.code != 0:
            sys.exit("clrust does not run:\n" + warm.stderr.decode("utf-8", "replace"))

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        done = list(pool.map(lambda program: scored(program, rustc_version), chosen))

    if args.only:
        for program, status, reason, got, want in done:
            print("%-4s %s%s" % (status, program.id, "  " + reason if reason else ""))
            if status != "fail" or got is None:
                continue
            print("     " + os.path.relpath(program.file, ROOT))
            err = got.stderr.decode("utf-8", "replace").rstrip()
            for line in err.split("\n")[:12] if err else []:
                print("     | " + line)
            said = report(got.stdout.decode("utf-8", "replace"))
            if not reason.startswith("error: ") and said != want["report"]:
                diff = list(difflib.unified_diff(want["report"].split("\n"), said.split("\n"),
                                                 "rustc", "clrust", lineterm="", n=1))
                for line in diff[:24]:
                    print("     " + line)
        counted = [d for d in done if d[1] != "skip"]
        print("%d of %d identical" % (sum(d[1] == "pass" for d in counted), len(counted)))
        return

    rows = [(program, status, reason) for program, status, reason, _, _ in done]
    tests = {program.id: want["tests"] for program, status, _, _, want in done if status != "skip"}
    headline, ranked = write_outputs(rows, tests, rustc_version, args.note)
    print(headline)
    for name, details in ranked:
        print("%5d  %s" % (len(details), name))


if __name__ == "__main__":
    main()
