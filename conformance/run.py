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
then prints the same thing twice, in two different directories, within ten seconds. That
leaves out the examples that are meant not to compile, the ones that need another file or
crate, and the ones that print an address or a time. Programs that start threads are left
out as well: two runs alike would only be luck.

Many of the book's examples carry one line that Rust rejects, for the reader to comment out
("FIXME ^ Comment out this line"). Where rustc points at a line and the book has FIXME, TODO
or Error beside it, the line is commented out and the program is tried again.

A program passes when clrust gives the same standard output and the same exit status, and,
if Rust panicked, the same panic message.

Needs rustc, git and a built clrust. The book is fetched into build/conformance, and what
rustc made of each program is remembered there, so only the first run is slow.
"""

import argparse
import base64
import concurrent.futures
import datetime
import difflib
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile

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

RUN_SECONDS = 10       # a program rustc compiled gets this long
CLRUST_SECONDS = 60    # clrust compiles and runs in one go
CACHE_FORMAT = 2       # raise to throw away what is remembered about rustc


# ---------------------------------------------------------------- processes

class Ran:
    def __init__(self, code, stdout, stderr, timed_out=False):
        self.code, self.stdout, self.stderr, self.timed_out = code, stdout, stderr, timed_out


def run(argv, cwd, seconds):
    """Run argv with no input; kill it, and anything it started, when time is up."""
    proc = subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, start_new_session=True)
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


def expected(program, rustc_version):
    """What Rust makes of a program: {"counts": True, "code", "stdout", "exit", "panic"}
    or {"counts": False, "why"}. Remembered under build/conformance/expected."""
    if THREADS.search(program.code):  # two runs alike would only be luck
        return {"counts": False, "why": "starts threads, so the order of what it prints is not fixed"}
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
                for _ in range(2):
                    with scratch() as cwd:
                        runs.append(run([os.path.join(tmp, "program")], cwd, RUN_SECONDS))
            except OSError:  # `#![crate_type = "lib"]` compiles, to something that cannot be run
                result = {"counts": False, "why": "is a library, with nothing to run"}
                break
            a, b = runs
            if a.timed_out or b.timed_out:
                result = {"counts": False, "why": "does not finish in %d seconds" % RUN_SECONDS}
            elif (a.code, a.stdout, panic_lines(a.stderr)) != (b.code, b.stdout, panic_lines(b.stderr)):
                result = {"counts": False, "why": "prints something different each time"}
            else:
                result = {"counts": True, "code": code, "repaired": code != form, "exit": a.code,
                          "stdout": base64.b64encode(a.stdout).decode(),
                          "panic": panic_lines(a.stderr)}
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
    if got.code == want["exit"] and got.stdout == base64.b64decode(want["stdout"]):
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


# What stops a program, named from clrust's first complaint about it: (pattern, name, detail).
# The first pattern that matches wins. With a detail group, the things it captured are listed.
BLOCKERS = [
    (r"`Drop` is not supported", "`Drop`: nothing here knows when a value goes out of scope", None),
    (r"modules are not supported|`adder::add`", "Modules and other crates", None),
    (r"`macro_rules!`", "`macro_rules!`", None),
    (r"raw pointers|found `union`|extern \"Lisp\"|`as_ptr`", "Unsafe Rust: raw pointers, unions, C functions", None),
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
    return "%d%%" % round(100.0 * n / m) if m else "-"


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


def write_outputs(rows, quiet, repaired, rustc_version, note, host=""):
    """rows: (program, status, reason); quiet: ids of the counted programs that print nothing."""
    counted = [r for r in rows if r[1] in ("pass", "fail")]
    n, m = sum(r[1] == "pass" for r in counted), len(counted)

    with open(RESULTS, "w", encoding="utf-8") as f:
        f.write("# Rust by Example at %s, against %s. Written by conformance/run.py.\n"
                % (BOOK_REV[:7], rustc_version))
        f.write("# pass: identical under clrust. fail: not. skip: Rust itself gives no one answer.\n")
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

    headline = "Rust by Example: %d of %d programs run identically (%s)" % (n, m, percent(n, m))
    out = ["# Conformance", "",
           "**%s.**" % headline, "",
           "A program is a Rust code block of [Rust by Example](%s) at commit `%s`; a block with no"
           % (BOOK_URL, BOOK_REV[:7]),
           "`fn main` gets one, as rustdoc would give it. It counts when rustc (%s) compiles it and it"
           % rustc_version.split(" (")[0].replace("rustc ", ""),
           "then prints the same thing twice. It passes when clrust gives the same output and exit",
           "status, and the same panic message if Rust panicked.", "",
           "The book leaves a line that Rust rejects in many examples, for the reader to comment out.",
           "Where rustc points at a line and the book has FIXME, TODO or Error beside it, the line is",
           "commented out first; %d programs count that way." % repaired, "",
           "%d of the %d print nothing. For those, passing only means that clrust accepts the program"
           % (len(quiet), m),
           "and it ends quietly; %d of them do." % quiet_passed, "",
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

    if os.path.exists(README):
        with open(README, encoding="utf-8") as f:
            text = f.read()
        new = re.sub(r"(<!-- conformance -->).*?(<!-- /conformance -->)",
                     lambda mo: mo.group(1) + headline + mo.group(2), text, flags=re.S)
        if new != text:
            with open(README, "w", encoding="utf-8") as f:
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

    def one(program):
        want = expected(program, rustc_version)
        if not want["counts"]:
            return program, "skip", want["why"], None, want
        passed, reason, got = try_clrust(program, want)
        return program, "pass" if passed else "fail", reason, got, want

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        done = list(pool.map(one, chosen))

    if args.only:
        for program, status, reason, got, want in done:
            print("%-4s %s%s" % (status, program.id, "  " + reason if reason else ""))
            if status != "fail" or got is None:
                continue
            print("     " + os.path.relpath(program.file, ROOT))
            err = got.stderr.decode("utf-8", "replace").rstrip()
            for line in err.split("\n")[:12] if err else []:
                print("     | " + line)
            want_out = base64.b64decode(want["stdout"]).decode("utf-8", "replace").split("\n")
            got_out = got.stdout.decode("utf-8", "replace").split("\n")
            if not reason.startswith("error: ") and want_out != got_out:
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
    headline, ranked = write_outputs(rows, quiet, repaired, rustc_version, args.note, host)
    print(headline)
    for name, details in ranked:
        print("%5d  %s" % (len(details), name))


if __name__ == "__main__":
    main()
