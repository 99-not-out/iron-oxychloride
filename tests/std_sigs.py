#!/usr/bin/env python3
"""Every function that the library declares: rustc's answers.

    python3 tests/std_sigs.py          write tests/std_sigs.expected again, from rustc

A function or a method of the library's is declared in Rust, in
src/library/std.rs and the files under src/library/std/ (docs/adr/0025).
tests/std_sigs.lisp makes a question of each declaration, a line of Rust that
compiles only if Rust's library has that function, at that path, taking and
giving those types under those bounds; and of each bound of the declaration a
line with the bound left out, which must not compile. This puts each line to
rustc, in a module that has in sight what the library's module has.

The answers are kept in tests/std_sigs.expected, which is never written by
hand: a line for each question, with what rustc says before it. That is
`yes`, or the number of the first error that rustc has for the line.
tests/std_sigs.lisp makes the questions again from the declarations as they
are, and each has to have the answer that the declaration needs.
"""

import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EXPECTED = os.path.join(HERE, "std_sigs.expected")


def questions():
    """What tests/std_sigs.lisp asks, in its order: the questions, each
    (label, module, want, text), and what each module has in sight."""
    done = subprocess.run(
        [os.environ.get("SBCL", "sbcl"), "--noinform", "--non-interactive",
         "--load", os.path.join(HERE, "std_sigs.lisp")],
        capture_output=True, text=True, env=dict(os.environ, CLRUST_SIGS="questions"))
    asked = [tuple(line[2:].split("\t")) for line in done.stdout.splitlines()
             if line.startswith("? ")]
    sights = dict(line[2:].split("\t") for line in done.stdout.splitlines()
                  if line.startswith("@ "))
    if done.returncode != 0 or not asked or any(len(question) != 4 for question in asked):
        sys.exit("tests/std_sigs.lisp gave no questions:\n" + (done.stdout + done.stderr)[-2000:])
    return asked, sights


def rustc_errors(asked, sights):
    """The questions of ASKED that rustc has an error for, each by where it is
    in ASKED, with the number of its first error."""
    lines = ["#![allow(warnings)]", "extern crate alloc;"]
    owner = {}
    modules = []
    for question in asked:
        if question[1] not in modules:
            modules.append(question[1])
    for m, module in enumerate(modules):
        lines.append("mod m%d { %s" % (m, sights[module]))
        for at, question in enumerate(asked):
            if question[1] == module:
                owner[len(lines) + 1] = at
                lines.append(question[3].replace("fn Q", "fn q%d" % at, 1))
        lines.append("}")
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "sigs.rs")
        with open(path, "w") as f:
            f.write("\n".join(lines) + "\n")
        done = subprocess.run(
            ["rustc", "--edition", "2021", "--crate-type", "lib", "--emit", "metadata",
             "--error-format", "json", "-o", os.path.join(tmp, "sigs.rmeta"), path],
            capture_output=True, text=True)
    errors = {}
    for line in done.stderr.splitlines():
        if not line.startswith("{"):
            continue
        said = json.loads(line)
        if said.get("level") != "error":
            continue
        at = [span["line_start"] for span in said.get("spans", []) if span.get("is_primary")]
        if at and at[0] in owner:
            errors.setdefault(owner[at[0]], (said.get("code") or {}).get("code") or "E----")
        elif at:
            sys.exit("rustc has an error that is about no question, at line %d (%s): %s"
                     % (at[0], lines[at[0] - 1][:200], said.get("message")))
        elif not said.get("message", "").startswith("aborting due to"):
            sys.exit("rustc has an error that is at no line: %s" % said.get("message"))
    if done.returncode != 0 and not errors:
        sys.exit("rustc failed and said nothing of a line:\n" + done.stderr[:2000])
    return errors


def ask_rustc(asked, sights):
    """rustc's answer to each of ASKED. What is wrong with a name is all that
    rustc says while any name is wrong: so the questions that it has an error
    for are taken out, and the rest is given to it again, until nothing is
    left that it refuses."""
    answers = {}
    left = list(asked)
    for _ in range(8):
        errors = rustc_errors(left, sights)
        if not errors:
            break
        for at, code in errors.items():
            answers[left[at]] = code
        left = [question for at, question in enumerate(left) if at not in errors]
    else:
        sys.exit("rustc still has errors after eight rounds")
    for question in left:
        answers[question] = "yes"
    return answers


def main():
    if sys.argv[1:]:
        sys.exit(__doc__)
    asked, sights = questions()
    answers = ask_rustc(asked, sights)
    with open(EXPECTED, "w") as out:
        for question in asked:
            out.write("%s\t%s\n" % (answers[question], "\t".join(question)))
    counts = {}
    for answer in answers.values():
        counts[answer] = counts.get(answer, 0) + 1
    print("%d questions: %s" % (len(asked), ", ".join(
        "%d %s" % (counts[answer], answer) for answer in sorted(counts))))


if __name__ == "__main__":
    main()
