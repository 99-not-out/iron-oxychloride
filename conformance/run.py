#!/usr/bin/env python3
"""How much of Rust by Example runs the same under clrust as under rustc.

    conformance/run.py               run every program, then rewrite the results and the report
    conformance/run.py trait/        run the programs whose id contains "trait/" and show why
                                     each one fails; nothing is rewritten
    conformance/run.py --note TEXT   label the line this run adds to the history
    conformance/run.py --jobs N      programs to run at once (default: one per core)

A program is a Rust code block of the book (https://github.com/rust-lang/rust-by-example,
at the commit pinned below). A block with no `fn main` gets one, as rustdoc would give it.

The book decides nothing else. rustc does: a program counts when rustc compiles it and it
then prints the same thing each of eight times, in eight different directories, within ten
seconds a time. Every other time it is run from a copy that has another name and is
somewhere else. That leaves out the examples that are meant not to compile, the ones that
need another file or crate, and the ones that print an address, a time, or where they are
themselves.

The same thing may be printed in another order. A program that goes over a HashMap prints
what is in it in whatever order that comes, and one that starts threads prints as they get
to it: neither order is any part of the answer. rustc shows which programs those are as
well. Where its own runs differ only in the order of their lines, the lines may come in any
order; where they differ in the order of the items of a list, a set or a map that is
printed on one line, those may too. A program that starts threads is taken to be one of
these whatever its runs did: eight alike would only be luck.

Many of the book's examples carry one line that Rust rejects, for the reader to comment out
("FIXME ^ Comment out this line"). Where rustc points at a line and the book has FIXME, TODO
or Error beside it, the line is commented out and the program is tried again.

A program passes when clrust gives the same standard output and the same exit status, and,
if Rust panicked, the same panic message. conformance/test_run.py checks how the scorer
itself compares two outputs.

Needs rustc, git and a built clrust. The book is fetched into build/conformance, and what
rustc made of each program is remembered there, so only the first run is slow.
"""

import argparse
import base64
import concurrent.futures
import datetime
import difflib
import errno
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import textwrap
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORK = os.path.join(ROOT, "build", "conformance")
CLRUST = os.path.join(ROOT, "bin", "clrust")

BOOK_URL = "https://github.com/rust-lang/rust-by-example"
BOOK_REV = "dcc14f912bf8790792a2df082eddc82ab2539229"  # 29 September 2026

RESULTS = os.path.join(HERE, "results.tsv")
HISTORY = os.path.join(HERE, "history.tsv")
REPORT = os.path.join(HERE, "README.md")
README = os.path.join(ROOT, "README.md")
GUIDE = os.path.join(ROOT, "docs", "conformance.md")  # the score is said there as well

RUNS = 8               # times a program rustc compiled is run, to see what is the same each time
RUN_SECONDS = 10       # each of them gets this long
CLRUST_SECONDS = 60    # clrust compiles and runs in one go
CACHE_FORMAT = 4       # raise to throw away what is remembered about rustc

# What may differ between two runs of a program that are still the same answer, from nothing
# to most: nothing; the order of the lines; that, and the order of the items of a list, a set
# or a map that is printed on one line.
ORDERS = ("fixed", "lines", "items")


# ---------------------------------------------------------------- processes

class Ran:
    def __init__(self, code, stdout, stderr, timed_out=False):
        self.code, self.stdout, self.stderr, self.timed_out = code, stdout, stderr, timed_out


def started(argv, cwd):
    """The process that runs argv. Linux does not start a program that somebody has open for
    writing; and what another thread starts, while this one writes a program, has that open
    until it is a program itself. So then it is tried again."""
    for wait in (0.01, 0.05, 0.2, 1, 2, None):
        try:
            return subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, start_new_session=True)
        except OSError as error:
            if error.errno != errno.ETXTBSY or wait is None:
                raise
            time.sleep(wait)


def run(argv, cwd, seconds):
    """Run argv with no input; kill it, and anything it started, when time is up."""
    proc = started(argv, cwd)
    try:
        out, err = proc.communicate(timeout=seconds)
        return Ran(proc.returncode, out, err)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        out, err = proc.communicate()
        return Ran(None, out, err, timed_out=True)


def scratch():
    os.makedirs(os.path.join(WORK, "tmp"), exist_ok=True)
    return tempfile.TemporaryDirectory(dir=os.path.join(WORK, "tmp"))


def git(*args, cwd=ROOT):
    r = subprocess.run(["git"] + list(args), cwd=cwd, capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


# ---------------------------------------------------------------- the book

def fetch_book():
    book = os.path.join(WORK, "rust-by-example")
    if git("rev-parse", "HEAD", cwd=book) if os.path.isdir(os.path.join(book, ".git")) else None:
        if git("rev-parse", "HEAD", cwd=book) == BOOK_REV:
            return os.path.join(book, "src")
    print("fetching Rust by Example at %s ..." % BOOK_REV[:7], file=sys.stderr)
    os.makedirs(book, exist_ok=True)
    for args in (["init", "-q"], ["fetch", "-q", "--depth", "1", BOOK_URL, BOOK_REV],
                 ["checkout", "-q", "FETCH_HEAD"]):
        r = subprocess.run(["git"] + args, cwd=book)
        if r.returncode != 0:
            sys.exit("could not fetch %s" % BOOK_URL)
    return os.path.join(book, "src")


FENCE_OPEN = re.compile(r"^( *)(`{3,})([^`]*)$")
FENCE_CLOSE = re.compile(r"^ *(`{3,}) *$")
MAIN = re.compile(r"\bfn\s+main\s*\(")


def code_blocks(text):
    """(info string, code) for each fenced block of a Markdown page."""
    blocks, fence = [], None
    for line in text.split("\n"):
        if fence is None:
            m = FENCE_OPEN.match(line)
            if m:
                fence = (len(m.group(1)), len(m.group(2)), m.group(3).strip(), [])
            continue
        indent, ticks, info, body = fence
        m = FENCE_CLOSE.match(line)
        if m and len(m.group(1)) >= ticks:
            blocks.append((info, "\n".join(body) + "\n"))
            fence = None
        else:
            body.append(line[indent:] if not line[:indent].strip() else line)
    return blocks


def unhide(code):
    """rustdoc hides a line that starts with `# `, and still compiles it."""
    out = []
    for line in code.split("\n"):
        s = line.lstrip()
        if s == "#":
            out.append("")
        elif s.startswith("# "):
            out.append(line.replace("# ", "", 1))
        elif s.startswith("##"):
            out.append(line.replace("#", "", 1))
        else:
            out.append(line)
    return "\n".join(out)


def forms(code):
    """The ways to make a program of a block, to try in order."""
    if MAIN.search(code):
        return [code]
    lines = code.split("\n")
    n = 0
    while n < len(lines) and (lines[n].startswith("#![") or not lines[n].strip()):
        n += 1
    head, body = "\n".join(lines[:n]), "\n".join(lines[n:])
    return [code + "\nfn main() {}\n",                                  # only items
            (head + "\n" if head else "") + "fn main() {\n" + body + "}\n"]  # statements


class Program:
    def __init__(self, ident, edition, code):
        self.id, self.edition, self.code = ident, edition, code
        self.chapter = ident.split("/")[0].split("#")[0]
        self.file = os.path.join(WORK, "programs", ident.replace("/", ".").replace("#", "-") + ".rs")


def programs(src):
    found = []
    for folder, _, files in os.walk(src):
        for name in files:
            if not name.endswith(".md"):
                continue
            path = os.path.join(folder, name)
            page = os.path.relpath(path, src)[:-3]
            n = 0
            with open(path, encoding="utf-8") as f:
                text = f.read()
            for info, code in code_blocks(text):
                words = [w.strip().lower() for w in re.split(r"[,\s]+", info) if w.strip()]
                if not words or words[0] != "rust":
                    continue
                n += 1
                edition = next((w[7:] for w in words if w.startswith("edition")), "2021")
                found.append(Program("%s#%d" % (page, n), edition, unhide(code)))
    return sorted(found, key=lambda p: p.id)


# ---------------------------------------------------------------- the same, in any order

CHAR = re.compile(rb"'(?:\\u\{[0-9a-fA-F]{1,6}\}|\\.|[^\\'])'")
CLOSES = {b"]": b"[", b"}": b"{", b")": b"("}


def items_settled(line):
    """A line, with the items of each list, set and map that is printed on it in one order:
    those of each `[...]`, and of each `{...}` with no space inside its braces, which is how
    `{:?}` prints a set or a map (a struct gets one, and its fields keep their order, as what
    is in `(...)` does). An item ends at a comma and a space. Nothing in a string or a char is
    looked at, and a line whose brackets do not match is left as it is."""
    groups = [[b"", [], bytearray()]]  # of each bracket still open: it, its items so far, the last
    i, n = 0, len(line)
    while i < n:
        c = line[i:i + 1]
        last = groups[-1][2]
        if c == b'"':
            j = i + 1
            while j < n and line[j:j + 1] != b'"':
                j += 2 if line[j:j + 1] == b"\\" else 1
            last += line[i:j + 1]
            i = j + 1
        elif c == b"'" and CHAR.match(line, i):
            end = CHAR.match(line, i).end()
            last += line[i:end]
            i = end
        elif c in CLOSES.values():
            groups.append([c, [], bytearray()])
            i += 1
        elif c in CLOSES:
            if groups[-1][0] != CLOSES[c]:  # (outside every bracket, none is open: b"")
                return line
            opener, items, last = groups.pop()
            items.append(bytes(last))
            if opener == b"[" or (opener == b"{" and not items[0].startswith(b" ")):
                items.sort()
            groups[-1][2] += opener + b", ".join(items) + c
            i += 1
        elif c == b"," and line[i + 1:i + 2] == b" " and len(groups) > 1:
            groups[-1][1].append(bytes(last))
            groups[-1][2] = bytearray()
            i += 2
        else:
            last += c
            i += 1
    return bytes(groups[0][2]) if len(groups) == 1 else line


def settled(stdout, order):
    """What a run printed, as lines, with what ORDER lets differ put in one order."""
    lines = stdout.split(b"\n")
    if order == "fixed":
        return lines
    if order == "items":
        lines = [items_settled(line) for line in lines]
    return sorted(lines)


def same(a, b, order):
    """Did two runs print the same, but for what ORDER lets differ?"""
    return settled(a, order) == settled(b, order)


def shown(stdout, order):
    """The lines of a run as they are set against another run's: two runs that are the same
    are shown alike."""
    return [line.decode("utf-8", "replace") for line in settled(stdout, order)]


def order_of(outputs):
    """The least that has to be let differ for OUTPUTS, what each run of one program printed,
    to be the same: one of ORDERS, or None where more than their order differs."""
    for order in ORDERS:
        if all(same(outputs[0], other, order) for other in outputs[1:]):
            return order
    return None


# ---------------------------------------------------------------- what rustc says

def panic_lines(stderr):
    text = stderr.decode("utf-8", "replace")
    if "panicked at" not in text:
        return []
    return [l for l in text.split("\n")
            if l.strip() and not l.startswith("thread '") and not l.startswith("note: run with")]


THREADS = re.compile(r"\bthread::(spawn|scope)\b")
MARKED = re.compile(r"//.*(FIXME|TODO|[Ee]rror|ERROR)")
REPAIRS = 8  # rounds of commenting out before giving up on a program


def compile_rust(code, edition, tmp):
    """Compile code in tmp. True, or the lines (from 1) that rustc's errors point at."""
    with open(os.path.join(tmp, "main.rs"), "w", encoding="utf-8") as f:
        f.write(code)
    built = run(["rustc", "--edition", edition, "-A", "warnings", "--error-format=json",
                 "-o", "program", "main.rs"], tmp, 300)
    if built.code == 0:
        return True
    lines = set()
    for message in built.stderr.decode("utf-8", "replace").split("\n"):
        try:
            d = json.loads(message)
        except ValueError:
            continue
        if d.get("level") == "error":
            for span in d.get("spans", []):
                if span.get("is_primary"):
                    lines.update(range(span["line_start"], span["line_end"] + 1))
    return lines


def compiled(code, edition, tmp):
    """The code that rustc compiled, in tmp: code itself, or code with the lines the book
    marks as wrong commented out. None when rustc will not have it."""
    for _ in range(REPAIRS):
        wrong = compile_rust(code, edition, tmp)
        if wrong is True:
            return code
        lines = code.split("\n")
        fixable = [n for n in wrong
                   if n <= len(lines) and not lines[n - 1].lstrip().startswith("//")
                   and any(MARKED.search(l) for l in lines[max(0, n - 3):n + 2])]
        if not fixable:
            return None
        for n in fixable:
            lines[n - 1] = "// " + lines[n - 1]
        code = "\n".join(lines)
    return None


def placed(program, elsewhere, n):
    """The file that the nth run of what rustc made, PROGRAM, is started from: every other
    time a copy of it in the directory ELSEWHERE, under another name. A program that prints
    its own name, or where it is, then prints something else from one run to the next, and
    is seen to."""
    if n % 2 == 0:
        return program
    other = os.path.join(elsewhere, "another-%d" % n)
    shutil.copy2(program, other)
    return other


def agreed(runs, threads):
    """What the runs of a program that rustc compiled agree on: {"counts": True, "order",
    "stdout", "exit", "panic"}, with one of ORDERS and what the first of them printed, or
    {"counts": False, "why"}. THREADS: the program starts some. The order it prints in is then
    taken not to be fixed whatever these runs did: all of them alike would only be luck."""
    if any(r.timed_out for r in runs):
        return {"counts": False, "why": "does not finish in %d seconds" % RUN_SECONDS}
    first = runs[0]
    order = order_of([r.stdout for r in runs])
    if order is not None and threads:
        order = ORDERS[-1]
    panics = [panic_lines(r.stderr) for r in runs]
    if order != "fixed":  # (each thread that panics says so, in whatever order they come to it)
        panics = [sorted(lines) for lines in panics]
    if order is None or any(r.code != first.code for r in runs) or any(p != panics[0] for p in panics):
        return {"counts": False, "why": "prints something different each time"}
    return {"counts": True, "order": order, "exit": first.code,
            "stdout": base64.b64encode(first.stdout).decode(), "panic": panic_lines(first.stderr)}


def expected(program, rustc_version):
    """What Rust makes of a program: {"counts": True, "code", "order", "stdout", "exit", "panic"}
    or {"counts": False, "why"}. Remembered under build/conformance/expected."""
    key = hashlib.sha256(("%d\0%s\0%s\0%s" % (CACHE_FORMAT, rustc_version, program.edition,
                                               program.code)).encode()).hexdigest()
    cache = os.path.join(WORK, "expected", key[:2], key + ".json")
    if os.path.exists(cache):
        with open(cache) as f:
            return json.load(f)
    result = {"counts": False, "why": "rustc does not compile it"}
    for form in forms(program.code):
        with scratch() as tmp:
            code = compiled(form, program.edition, tmp)
            if code is None:
                continue
            runs = []
            try:
                while len(runs) < RUNS and not (runs and runs[-1].timed_out):
                    with scratch() as cwd, scratch() as elsewhere:
                        program_file = placed(os.path.join(tmp, "program"), elsewhere, len(runs))
                        runs.append(run([program_file], cwd, RUN_SECONDS))
            except OSError:  # `#![crate_type = "lib"]` compiles, to something that cannot be run
                result = {"counts": False, "why": "is a library, with nothing to run"}
                break
            result = agreed(runs, bool(THREADS.search(program.code)))
            if result["counts"]:
                result.update(code=code, repaired=code != form)
            break
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    with open(cache + ".part", "w") as f:
        json.dump(result, f)
    os.replace(cache + ".part", cache)
    return result


# ---------------------------------------------------------------- what clrust says

def first_line(text):
    for line in text.split("\n"):
        if line.strip():
            return line.strip()
    return ""


def judge(want, got):
    """(passed, reason) for a clrust run against what Rust did."""
    err = got.stderr.decode("utf-8", "replace")
    if got.timed_out:
        return False, "does not finish in %d seconds" % CLRUST_SECONDS
    if got.code == want["exit"] and same(got.stdout, base64.b64decode(want["stdout"]),
                                         want.get("order", "fixed")):
        if all(line in err.split("\n") for line in want["panic"]):
            return True, ""
        return False, "panics with a different message"
    m = re.search(r"^error: (.*)$", err, re.M)
    if m and got.code == 1 and not got.stdout:
        return False, "error: " + m.group(1).strip()
    if got.code == 101 and want["exit"] != 101:
        m = re.search(r"panicked[^\n]*\n(.*)", err)
        return False, "panics: " + (m.group(1).strip() if m else first_line(err))
    if got.code != want["exit"]:
        if got.code not in (0, 1, 101):
            return False, "clrust fails: " + first_line(err)
        return False, "exits with %s, not %s" % (got.code, want["exit"])
    return False, "prints something different"


def try_clrust(program, want):
    os.makedirs(os.path.dirname(program.file), exist_ok=True)
    with open(program.file, "w", encoding="utf-8") as f:
        f.write(want["code"])
    with scratch() as cwd:
        got = run([CLRUST, "run", program.file], cwd, CLRUST_SECONDS)
    passed, reason = judge(want, got)
    return passed, reason, got


# What is said of a program that passed without printing in Rust's order, by what may differ.
ANY_ORDER = {"lines": "its lines in any order",
             "items": "its lines, and the items of a list on a line, in any order"}


def scored(program, rustc_version):
    """(program, status, what is written beside it, clrust's run or None, what Rust made of
    it) for one program: a line of the results."""
    want = expected(program, rustc_version)
    if not want["counts"]:
        return program, "skip", want["why"], None, want
    passed, reason, got = try_clrust(program, want)
    status, reason = verdict(want, passed, reason)
    return program, status, reason, got, want


def unordered(done):
    """The ids of the programs among DONE, as SCORED gives them, that do not print in one
    order. (Only of one that counts is an order remembered.)"""
    return {program.id for program, _, _, _, want in done if want.get("order", "fixed") != "fixed"}


def verdict(want, passed, reason):
    """(status, what is written beside it) for a program that counts: of one that passed
    without having to print in Rust's order, what was let differ."""
    if passed:
        return "pass", ANY_ORDER.get(want.get("order"), "")
    return "fail", reason


# What stops a program, named from clrust's first complaint about it: (pattern, name, detail).
# The first pattern that matches wins. With a detail group, the things it captured are listed.
BLOCKERS = [
    (r"`Drop` is not supported", "`Drop`: nothing here knows when a value goes out of scope", None),
    (r"modules are not supported|`adder::add`", "Modules and other crates", None),
    (r"`macro_rules!`", "`macro_rules!`", None),
    (r"raw pointers|unions are not supported|extern \"Lisp\"|`as_ptr`", "Unsafe Rust: unions, C functions", None),
    (r"expected an item .*found `\{`|found keyword `in`",
     "An attribute on a block, `#[cfg(...)] { ... }` (the book guards its inline assembly this way)", None),
    (r"cannot find (?:function |type |macro |trait )?(`[^`]+`)|no method named (`[^`]+`)",
     "Something missing from the standard library", True),
    (r"^panics: (.*)", "Panics where Rust does not", True),
]


def blocker(reason):
    """(name, detail or None) for the reason a program failed."""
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


def percent(n, m):
    """N of M out of a hundred, to the nearest one; but 100% is all of them, and not nearly all."""
    if not m:
        return "-"
    return "%d%%" % (100 if n == m else min(99, round(100.0 * n / m)))


def assembly_note(counted, host):
    """The book's inline assembly is all for x86-64. Anywhere else rustc leaves it out, and a
    program that passes by doing nothing should be seen to."""
    guarded = [status for program, status, _ in counted
               if "asm!" in program.code and 'cfg(target_arch = "x86_64")' in program.code]
    if not guarded or host.startswith("x86_64"):
        return []
    passed = sum(status == "pass" for status in guarded)
    return ["%d of the %d are the book's inline assembly, each inside `#[cfg(target_arch = \"x86_64\")]`."
            % (len(guarded), len(counted)),
            "This was measured on `%s`, where rustc leaves that code out, and so does clrust:"
            % (host or "a machine of another kind"),
            "%s pass by doing nothing. On x86-64 they would fail, because clrust has no `asm!`."
            % ("all %d" % passed if passed == len(guarded) else "%d of them" % passed), ""]


def unordered_note(counted, free):
    """What the report says of the programs that do not print in one order: FREE has their ids."""
    found = [(program, status) for program, status, _ in counted if program.id in free]
    if not found:
        return []
    k = len(found)
    threaded = sum(1 for program, _ in found if THREADS.search(program.code))
    passing = sum(status == "pass" for _, status in found)
    varied = "printed in another order from one of rustc's runs to the next"
    if k == 1:
        kinds = ["it starts threads" if threaded else "it " + varied]
        passes = "It passes." if passing else "It does not pass."
    else:
        kinds = [text for count, text in
                 ((threaded, "%d start%s threads" % (threaded, "s" if threaded == 1 else "")),
                  (k - threaded, "%d %s" % (k - threaded, varied))) if count]
        passes = ("None of them passes." if passing == 0 else "All of them pass." if passing == k
                  else "1 of them passes." if passing == 1 else "%d of them pass." % passing)
    return textwrap.wrap(
        "%d of the %d do%s not print in one order: %s. The order is then no part of the answer: "
        "the same lines in any order pass. Where rustc's runs differed inside a line as well, or "
        "the program starts threads, the items of a list, a set or a map that is printed on a "
        "line may come in any order too. %s"
        % (k, len(counted), "es" if k == 1 else "", " and ".join(kinds), passes),
        width=96, break_long_words=False, break_on_hyphens=False) + [""]


def write_outputs(rows, quiet, repaired, rustc_version, note, host="", free=()):
    """rows: (program, status, reason); quiet: ids of the counted programs that print nothing;
    free: ids of those that do not print in one order."""
    counted = [r for r in rows if r[1] in ("pass", "fail")]
    n, m = sum(r[1] == "pass" for r in counted), len(counted)

    with open(RESULTS, "w", encoding="utf-8") as f:
        f.write("# Rust by Example at %s, against %s. Written by conformance/run.py.\n"
                % (BOOK_REV[:7], rustc_version))
        f.write("# pass: the same under clrust, in any order where it says so. fail: not."
                " skip: Rust itself gives no one answer.\n")
        for program, status, reason in rows:
            f.write("%s\t%s\t%s\n" % (program.id, status, reason))

    history = read_history()
    if note or not history or history[-1][2:4] != [str(n), str(m)]:
        commit = git("rev-parse", "--short", "HEAD") or "-"
        if git("status", "--porcelain", "--", "src"):
            commit += "+"
        history.append([datetime.date.today().isoformat(), commit, str(n), str(m), note or ""])
        with open(HISTORY, "w", encoding="utf-8") as f:
            f.write("# date\tclrust commit (+: with changes not yet committed)\tidentical\tprograms\tnote\n")
            for line in history:
                f.write("\t".join(line) + "\n")

    chapters, blockers, skipped = {}, {}, {}
    for program, status, reason in rows:
        if status == "skip":
            skipped[reason] = skipped.get(reason, 0) + 1
            continue
        c = chapters.setdefault(program.chapter, [0, 0])
        c[1] += 1
        c[0] += status == "pass"
        if status == "fail":
            name, detail = blocker(reason)
            blockers.setdefault(name, []).append(detail)
    ranked = sorted(blockers.items(), key=lambda kv: (-len(kv[1]), kv[0]))
    quiet_passed = sum(1 for program, status, _ in counted if status == "pass" and program.id in quiet)
    unordered = unordered_note(counted, free)

    headline = "Rust by Example: %d of %d programs run identically (%s)" % (n, m, percent(n, m))
    out = ["# Conformance", "",
           "**%s.**" % headline, "",
           "A program is a Rust code block of [Rust by Example](%s) at commit `%s`; a block with no"
           % (BOOK_URL, BOOK_REV[:7]),
           "`fn main` gets one, as rustdoc would give it. It counts when rustc (%s) compiles it and it"
           % rustc_version.split(" (")[0].replace("rustc ", ""),
           "then prints the same thing each of %d times, or the same things in another order. Every other"
           % RUNS,
           "time it is run from a copy under another name, somewhere else, so a program that prints where",
           "it is itself does not count. It passes when clrust gives the same output and exit status, and",
           "the same panic message if Rust panicked.", "",
           "The book leaves a line that Rust rejects in many examples, for the reader to comment out.",
           "Where rustc points at a line and the book has FIXME, TODO or Error beside it, the line is",
           "commented out first; %d programs count that way." % repaired, "",
           "%d of the %d print nothing. For those, passing only means that clrust accepts the program"
           % (len(quiet), m),
           "and it ends quietly; %d of them do." % quiet_passed, "",
           *unordered,
           *assembly_note(counted, host),
           "`conformance/run.py` measures all this and rewrites this page. `results.tsv` has the verdict",
           "on each program, and `conformance/run.py trait/` runs part of the book and shows what went",
           "wrong in each failure.", "",
           "## What stops the rest", "",
           "Each failing program is listed once, under the first thing clrust complains about in it.", "",
           "| Programs | Stopped by |", "|---:|---|"]
    for name, details in ranked:
        cell = name.replace("|", "\\|")
        seen = {}
        for d in details:
            if d:
                seen[d] = seen.get(d, 0) + 1
        if seen:
            cell += ": " + ", ".join(d + (" (%d)" % c if c > 1 else "")
                                     for d, c in sorted(seen.items(), key=lambda kv: (-kv[1], kv[0])))
        out.append("| %d | %s |" % (len(details), cell))
    out += ["", "## By chapter", "", "| Chapter | Identical | Programs | |", "|---|---:|---:|---:|"]
    for name in sorted(chapters):
        a, b = chapters[name]
        out.append("| %s | %d | %d | %s |" % (name, a, b, percent(a, b)))
    out += ["", "## History", "",
            "A line is added when the score changes. A `+` after the commit means the compiler had",
            "changes that were not yet committed.", "",
            "| Date | clrust | Identical | Programs | | Note |", "|---|---|---:|---:|---:|---|"]
    for date, commit, a, b, text in history:
        out.append("| %s | `%s` | %s | %s | %s | %s |" % (date, commit, a, b, percent(int(a), int(b)), text))
    out += ["", "## Left out", "",
            "%d more code blocks have no one right answer:" % sum(skipped.values()), ""]
    for why, count in sorted(skipped.items(), key=lambda kv: -kv[1]):
        out.append("- %d: %s" % (count, why))
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")

    for page in (README, GUIDE):
        if os.path.exists(page):
            with open(page, encoding="utf-8") as f:
                text = f.read()
            new = re.sub(r"(<!-- conformance -->).*?(<!-- /conformance -->)",
                         lambda mo: mo.group(1) + headline + mo.group(2), text, flags=re.S)
            if new != text:
                with open(page, "w", encoding="utf-8") as f:
                    f.write(new)
    return headline, ranked


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description="Score clrust against Rust by Example.")
    ap.add_argument("only", nargs="*", help="run only the programs whose id contains one of these")
    ap.add_argument("--note", help="label for the line added to the history")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    args = ap.parse_args()

    rustc_version = subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip()
    if not rustc_version:
        sys.exit("rustc is needed: it decides what each program should print")
    all_programs = programs(fetch_book())
    chosen = [p for p in all_programs if not args.only or any(s in p.id for s in args.only)]
    if not chosen:
        sys.exit("no program has an id containing %s" % " or ".join(args.only))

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
            order = want.get("order", "fixed")
            want_out = shown(base64.b64decode(want["stdout"]), order)
            got_out = shown(got.stdout, order)
            if not reason.startswith("error: ") and want_out != got_out:
                if order != "fixed":
                    print("     (it passes with %s: both are shown in one order)" % ANY_ORDER[order])
                diff = list(difflib.unified_diff(want_out, got_out, "rustc", "clrust", lineterm="", n=1))
                for line in diff[:24]:
                    print("     " + line)
        counted = [d for d in done if d[1] != "skip"]
        print("%d of %d identical" % (sum(d[1] == "pass" for d in counted), len(counted)))
        return

    rows = [(program, status, reason) for program, status, reason, _, _ in done]
    quiet = {program.id for program, status, _, _, want in done
             if status != "skip" and want["exit"] == 0 and not base64.b64decode(want["stdout"]).strip()}
    repaired = sum(1 for d in done if d[1] != "skip" and d[4].get("repaired"))
    verbose = subprocess.run(["rustc", "-vV"], capture_output=True, text=True).stdout
    host = next((line[6:].strip() for line in verbose.splitlines() if line.startswith("host: ")), "")
    headline, ranked = write_outputs(rows, quiet, repaired, rustc_version, args.note, host,
                                     unordered(done))
    print(headline)
    for name, details in ranked:
        print("%5d  %s" % (len(details), name))


if __name__ == "__main__":
    main()
