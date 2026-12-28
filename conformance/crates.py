#!/usr/bin/env python3
"""How many crates from crates.io have unit tests that come out the same under clrust as under rustc.

    conformance/crates.py          run every crate's tests, then rewrite the results and the report
    conformance/crates.py heck     run the crates whose name contains "heck" and show why each one
                                   fails; nothing is rewritten
    conformance/crates.py ''       run them all, and rewrite nothing

A crate here is one that people use, as crates.io has it: the version named below, whole and
unchanged. Each is named with the checksum that the index of crates.io gives for its file, and
no other file is unpacked. None of them was written with clrust in mind, which is the point of
them here.

rustc decides what a crate's tests should say. A crate counts when its manifest asks for no
other crate and has no build script, so that rustc alone makes the tests of its library; and
when those report the same thing each of three times, run one at a time, in a directory of
their own, within ten seconds a time. cargo is not needed, and nothing of a crate is run but
those tests.

A crate passes when `clrust test` reports the same of its library: the same tests, each coming
out as it did, the same words from each one that fails, and the same exit status. That is how
conformance/algorithms.py sets the two against each other, and it is done by the same code.
conformance/test_crates.py checks the rest of this scorer.

Two kinds of test are not run: those in a crate's `tests/` directory, which use the crate as
another crate would, and the examples in its documentation, which rustdoc makes tests of.

Needs rustc and a built clrust. The crates are fetched into build/crates, and what rustc made
of each is remembered there, so only the first run is slow. Nothing of a crate is kept anywhere
else.
"""

import argparse
import difflib
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WORK = os.path.join(ROOT, "build", "crates")
CLRUST = os.path.join(ROOT, "bin", "clrust")

RESULTS = os.path.join(HERE, "crates.tsv")
REPORT = os.path.join(HERE, "crates.md")
PAGES = (os.path.join(ROOT, "README.md"),            # the score is said in these as well
         os.path.join(ROOT, "docs", "conformance.md"))

RUNS = 3               # times the tests that rustc built are run, to see what is the same each time
RUN_SECONDS = 10       # each of them gets this long
CLRUST_SECONDS = 60    # clrust compiles and runs in one go
LARGEST = 32 << 20     # no file of a crate is larger than this: crates.io takes 10 MB at most
CACHE_FORMAT = 1       # raise to throw away what is remembered about rustc

# What this shares with the scorer of TheAlgorithms/Rust: how what two test runners said is set
# against each other. And with the scorer of Rust by Example: how a process is run and stopped.
_spec = importlib.util.spec_from_file_location("conformance_algorithms", os.path.join(HERE, "algorithms.py"))
tests = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tests)
Ran, run, first_line = tests.Ran, tests.run, tests.first_line


class Refused(Exception):
    """A file that is not unpacked: it is not the one that was pinned, or it holds something
    that is not the crate's."""


class Crate:
    """A crate at one version, and the SHA-256 of the file crates.io has for it."""

    def __init__(self, name, version, checksum):
        self.name, self.version, self.checksum = name, version, checksum
        self.ident = "%s-%s" % (name, version)
        self.url = "https://static.crates.io/crates/%s/%s.crate" % (name, self.ident)


# Each checksum is the `cksum` of that version in the index of crates.io (index.crates.io).
CRATES = [
    Crate("strsim", "0.11.1", "7da8b5736845d9f2fcb837ea5d9e2628564b3b043a70948a3f0b778838c5fb4f"),
    Crate("heck", "0.5.0", "2304e00983f87ffb38b55b444b5e3b60a884b5d30c0fca7d82fe33449bbe55ea"),
    Crate("version-compare", "0.2.2", "0d4a1f349e2ec5ca1ec3dcaa1baae4dac542a45b9d7ea1778f88ab1ed96e48c9"),
]


def scratch():
    os.makedirs(os.path.join(WORK, "tmp"), exist_ok=True)
    return tempfile.TemporaryDirectory(dir=os.path.join(WORK, "tmp"))


# ---------------------------------------------------------------- the crates

def unpacked(crate, file, into):
    """The directory of CRATE, unpacked under INTO from FILE, its `.crate` file. Only the file
    that was pinned is unpacked, and only if everything in it is a plain file or a directory
    of the crate's own: otherwise Refused, and nothing is left behind."""
    home = os.path.join(into, crate.checksum)
    where = os.path.join(home, crate.ident)
    if os.path.isdir(where):
        return where
    digest = hashlib.sha256()
    with open(file, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    if digest.hexdigest() != crate.checksum:
        raise Refused("%s: the checksum of %s is %s, and not the one that is pinned"
                      % (crate.ident, os.path.basename(file), digest.hexdigest()))
    with tarfile.open(file, "r:gz") as tar:
        members = tar.getmembers()
        for member in members:
            parts = member.name.split("/")
            if (parts[0] != crate.ident or ".." in parts or "" in parts[:-1] or os.path.isabs(member.name)
                    or not (member.isfile() or member.isdir()) or member.size > LARGEST):
                raise Refused("%s: `%s` is not a file of the crate's own" % (crate.ident, member.name))
        os.makedirs(into, exist_ok=True)
        tmp = tempfile.mkdtemp(dir=into)
        try:
            tar.extractall(tmp, members=members, filter="data")
            os.rename(tmp, home)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    return where


def fetch(crate):
    """The directory of CRATE, fetched and unpacked first if it is not there."""
    where = os.path.join(WORK, "unpacked", crate.checksum, crate.ident)
    if os.path.isdir(where):
        return where
    file = os.path.join(WORK, "download", crate.ident + ".crate")
    if not os.path.exists(file):
        print("fetching %s ..." % crate.ident, file=sys.stderr)
        os.makedirs(os.path.dirname(file), exist_ok=True)
        with urllib.request.urlopen(crate.url, timeout=120) as response:
            data = response.read(LARGEST + 1)
        if len(data) > LARGEST:
            raise Refused("%s: its file is too large" % crate.ident)
        with open(file + ".part", "wb") as f:
            f.write(data)
        os.replace(file + ".part", file)
    return unpacked(crate, file, os.path.join(WORK, "unpacked"))


# ---------------------------------------------------------------- what a manifest says

def manifest(root):
    with open(os.path.join(root, "Cargo.toml"), "rb") as f:
        return tomllib.load(f)


def library_file(facts, root):
    """Where the manifest says the library is, if that is a file of the crate's."""
    path = os.path.join(root, *facts.get("lib", {}).get("path", "src/lib.rs").split("/"))
    real, home = os.path.realpath(path), os.path.realpath(root)
    inside = os.path.commonpath([real, home]) == home
    return path if inside and os.path.isfile(real) else None


def why_not_alone(facts, root):
    """None if rustc alone can make the tests of the crate's library, as its manifest FACTS and
    its directory ROOT have it; otherwise why not."""
    package = facts.get("package", {})
    if any(isinstance(value, dict) and value.get("workspace") for value in package.values()):
        return "its manifest needs a workspace"
    kinds = ("dependencies", "dev-dependencies", "build-dependencies")
    needed = set()
    for table in [facts] + list(facts.get("target", {}).values()):
        for kind in kinds:
            needed.update(table.get(kind, {}))
    if needed:
        return "needs %s: %s" % ("another crate" if len(needed) == 1 else "other crates",
                                 ", ".join(sorted(needed)))
    build = package.get("build")
    if build or (build is None and os.path.exists(os.path.join(root, "build.rs"))):
        return "has a build script"
    if not library_file(facts, root):
        return "has no library"
    return None


def library(facts, root):
    """(the name of the library, its file, its edition, the features that are on by default):
    what cargo would tell rustc of the crate."""
    package, lib = facts["package"], facts.get("lib", {})
    features = facts.get("features", {})
    on, todo = set(), ["default"]
    while todo:
        feature = todo.pop()
        if feature in features and feature not in on:
            on.add(feature)
            todo += [f for f in features[feature] if "/" not in f and not f.startswith("dep:")]
    return (lib.get("name") or package["name"].replace("-", "_"),
            library_file(facts, root) or os.path.join(root, "src", "lib.rs"),
            package.get("edition", "2015"),
            sorted(on))


def other_tests(root):
    """How many files of tests the crate has beside its library's own: those are not run."""
    folder = os.path.join(root, "tests")
    if not os.path.isdir(folder):
        return 0
    return sum(name.endswith(".rs") and os.path.isfile(os.path.join(folder, name))
               for name in os.listdir(folder))


# ---------------------------------------------------------------- what rustc says, and clrust

def expected(crate, root, rustc_version):
    """What Rust makes of the tests of CRATE's library, which is under ROOT: what the scorer of
    TheAlgorithms/Rust calls AGREED, or {"counts": False, "why"}. Remembered under
    build/crates/expected."""
    key = hashlib.sha256(("%d\0%s\0%s" % (CACHE_FORMAT, rustc_version, crate.checksum)).encode()).hexdigest()
    cache = os.path.join(WORK, "expected", key + ".json")
    if os.path.exists(cache):
        with open(cache) as f:
            return json.load(f)
    facts = manifest(root)
    why = why_not_alone(facts, root)
    if why:
        result = {"counts": False, "why": why}
    else:
        name, file, edition, features = library(facts, root)
        with scratch() as tmp:
            command = ["rustc", "--test", "--crate-name", name, "--edition", edition, "--cap-lints", "allow"]
            for feature in features:
                command += ["--cfg", 'feature="%s"' % feature]
            if run(command + ["-o", os.path.join(tmp, "tests"), file], tmp, 600).code != 0:
                result = {"counts": False, "why": "rustc does not make tests of its library"}
            else:
                runs = []
                while len(runs) < RUNS and not (runs and runs[-1].timed_out):
                    with scratch() as cwd:
                        runs.append(run([os.path.join(tmp, "tests"), "--test-threads=1"], cwd, RUN_SECONDS))
                result = tests.agreed(runs)
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    with open(cache + ".part", "w") as f:
        json.dump(result, f)
    os.replace(cache + ".part", cache)
    return result


def same_tests(want, got):
    """How many of the tests come out in GOT, a run of clrust's, as rustc had them."""
    if got.timed_out or got.code is None:
        return 0
    ours = tests.outcomes(tests.report(got.stdout.decode("utf-8", "replace")))
    return sum(ours.get(name) == how for name, how in tests.outcomes(want["report"]).items())


def scored(crate, rustc_version):
    """(crate, status, what is written beside it, the tests that come out the same, the tests,
    the files of other tests, clrust's run or None, what Rust made of it): a line of the results."""
    root = fetch(crate)
    want = expected(crate, root, rustc_version)
    if not want["counts"]:
        return crate, "skip", want["why"], 0, 0, 0, None, want
    with scratch() as cwd:
        got = run([CLRUST, "test", library(manifest(root), root)[1], "--test-threads=1"], cwd, CLRUST_SECONDS)
    passed, reason = tests.judge(want, got)
    return (crate, "pass" if passed else "fail", reason, same_tests(want, got), want["tests"],
            other_tests(root), got, want)


# ---------------------------------------------------------------- the report

def write_outputs(rows, rustc_version):
    """rows: (crate, status, reason, tests that come out the same, tests, files of other tests)."""
    counted = [r for r in rows if r[1] in ("pass", "fail")]
    n, m = sum(r[1] == "pass" for r in counted), len(counted)
    headline = "Crates: the unit tests of %d of %d crate%s run identically (%d of %d tests)" % (
        n, m, "" if m == 1 else "s", sum(r[3] for r in counted), sum(r[4] for r in counted))

    with open(RESULTS, "w", encoding="utf-8") as f:
        f.write("# Crates of crates.io, against %s. Written by conformance/crates.py.\n" % rustc_version)
        f.write("# crate, version, then pass: its library's tests report the same under clrust. fail: they"
                " do not. skip: rustc alone makes no tests of it that say one thing.\n")
        f.write("# Then how many of its tests come out the same, how many it has, and what went wrong.\n")
        for crate, status, reason, same, total, _ in rows:
            f.write("%s\t%s\t%s\t%d\t%d\t%s\n" % (crate.name, crate.version, status, same, total, reason))

    out = ["# Crates", "",
           "**%s.**" % headline, "",
           "Each of these is a crate that people use, as [crates.io](https://crates.io) has it: the",
           "version named, whole and unchanged. A crate counts when its manifest asks for no other crate",
           "and has no build script, so that rustc (%s) alone makes the tests of its library, and when"
           % rustc_version.split(" (")[0].replace("rustc ", ""),
           "those report the same thing each of %d times. A crate passes when `clrust test` reports the" % RUNS,
           "same of its library: the same tests, each coming out as it did, the same words from each one",
           "that fails, and the same exit status. Where a panic was, and how long the tests took, are no",
           "part of a report.", "",
           "`conformance/crates.py` measures all this and rewrites this page. `crates.tsv` has the verdict",
           "on each crate, and `conformance/crates.py heck` runs one of them and shows what went wrong if",
           "it fails. A crate is pinned in the scorer by the checksum of its file, and no other file is",
           "unpacked.", "",
           "| Crate | Version | Tests | Identical | What stops it | Not run |",
           "|---|---|---:|---:|---|---|"]
    for crate, status, reason, same, total, others in counted:
        out.append("| [%s](https://crates.io/crates/%s) | %s | %d | %d |%s|%s|" % (
            crate.name, crate.name, crate.version, total, same,
            " %s " % reason.replace("|", "\\|") if reason else " ",
            " %d file%s in `tests/` " % (others, "" if others == 1 else "s") if others else " "))
    out += ["", "## Not run", "",
            "Two kinds of test are left out of all this, and of the score:", "",
            "- the files in a crate's `tests/` directory. Each is a program that uses the crate as another",
            "  crate would, and clrust compiles one crate at a time.",
            "- the examples in a crate's documentation, which rustdoc makes tests of."]
    skipped = [r for r in rows if r[1] == "skip"]
    if skipped:
        out += ["", "## Left out", "",
                "%d more crate%s named in the scorer and %s not count:"
                % (len(skipped), " is" if len(skipped) == 1 else "s are", "does" if len(skipped) == 1 else "do"),
                ""]
        out += ["- %s %s: %s" % (crate.name, crate.version, reason) for crate, _, reason, _, _, _ in skipped]
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")

    for page in PAGES:
        if os.path.exists(page):
            with open(page, encoding="utf-8") as f:
                text = f.read()
            new = re.sub(r"(<!-- crates -->).*?(<!-- /crates -->)",
                         lambda mo: mo.group(1) + headline + mo.group(2), text, flags=re.S)
            if new != text:
                with open(page, "w", encoding="utf-8") as f:
                    f.write(new)
    return headline


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description="Score clrust against the unit tests of crates from crates.io.")
    ap.add_argument("only", nargs="*", help="run only the crates whose name contains one of these")
    args = ap.parse_args()

    rustc_version = subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip()
    if not rustc_version:
        sys.exit("rustc is needed: it decides what each crate's tests should report")
    chosen = [c for c in CRATES if not args.only or any(s in c.name for s in args.only)]
    if not chosen:
        sys.exit("no crate has a name containing %s" % " or ".join(args.only))

    # one call alone first, so that a stale compiler image is rebuilt before anything is timed
    with scratch() as tmp:
        with open(os.path.join(tmp, "warm.rs"), "w") as f:
            f.write("fn main() {}\n")
        warm = run([CLRUST, "run", "warm.rs"], tmp, 600)
        if warm.code != 0:
            sys.exit("clrust does not run:\n" + warm.stderr.decode("utf-8", "replace"))

    try:
        done = [scored(crate, rustc_version) for crate in chosen]
    except Refused as refused:
        sys.exit(str(refused))

    if args.only:
        for crate, status, reason, same, total, _, got, want in done:
            print("%-4s %s%s%s" % (status, crate.ident, "  %d of %d tests" % (same, total) if total else "",
                                   "  " + reason if reason else ""))
            if status != "fail" or got is None:
                continue
            err = got.stderr.decode("utf-8", "replace").rstrip()
            for line in err.split("\n")[:12] if err else []:
                print("     | " + line)
            said = tests.report(got.stdout.decode("utf-8", "replace"))
            if not reason.startswith("error: ") and said != want["report"]:
                diff = list(difflib.unified_diff(want["report"].split("\n"), said.split("\n"),
                                                 "rustc", "clrust", lineterm="", n=1))
                for line in diff[:24]:
                    print("     " + line)
        counted = [d for d in done if d[1] != "skip"]
        print("%d of %d identical" % (sum(d[1] == "pass" for d in counted), len(counted)))
        return

    print(write_outputs([d[:6] for d in done], rustc_version))
    for crate, status, reason, same, total, _, _, _ in done:
        print("%-4s %s  %d of %d tests%s" % (status, crate.ident, same, total, "  " + reason if reason else ""))


if __name__ == "__main__":
    main()
