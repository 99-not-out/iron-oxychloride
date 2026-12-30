#!/usr/bin/env python3
"""Every path of the library's own modules: rustc's answers.

    python3 tests/std_paths.py          write tests/std_paths.expected again, from rustc

The library is declared in src/library/std.rs and the files under
src/library/std/, as a crate with the modules that Rust's library has
(docs/adr/0024). tests/std_paths.lisp lists what those declarations give a
program to name, as questions, and this puts each question to rustc:

    use std::collections::HashMap     does a `use` of the path name anything?
    use HashMap                       and of the name alone: has the prelude it?
    type 0 2 std::collections::HashMap    is it a type, written with so many
                                          lifetimes and so many types?
    trait 1 std::ops::Add             is it a trait, written with so many types?

The answers are kept in tests/std_paths.expected, which is never written by hand:
a line for each question, with what rustc says before it. That is `yes`; or
`no`, where the path names nothing; or `unstable`, where it names what only a
nightly rustc lets a program use; or the number of the error that rustc has
for the line, where it is another. tests/std_paths.lisp asks the compiler the
same of each, and the two have to agree.
"""

import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EXPECTED = os.path.join(HERE, "std_paths.expected")

ANSWERS = {"E0432": "no", "E0433": "no", "E0658": "unstable"}


def questions():
    """What tests/std_paths.lisp asks, in its order."""
    done = subprocess.run(
        [os.environ.get("SBCL", "sbcl"), "--noinform", "--non-interactive",
         "--load", os.path.join(HERE, "std_paths.lisp")],
        capture_output=True, text=True, env=dict(os.environ, CLRUST_PATHS="questions"))
    asked = [line[2:] for line in done.stdout.splitlines() if line.startswith("? ")]
    if done.returncode != 0 or not asked:
        sys.exit("tests/std_paths.lisp gave no questions:\n" + (done.stdout + done.stderr)[-2000:])
    return asked


def written(question, n):
    """QUESTION as a line of Rust that rustc has an error for where the
    answer is not yes."""
    words = question.split(" ")
    if words[0] == "use":
        return "use %s as _;" % words[1]
    if words[0] == "type":
        lifetimes, types, path = int(words[1]), int(words[2]), words[3]
        names = ["'l%d" % i for i in range(lifetimes)] + ["T%d" % i for i in range(types)]
        given = "<%s>" % ", ".join(names) if names else ""
        return "type K%d%s = %s%s;" % (n, given, path, given)
    if words[0] == "trait":
        types, path = int(words[1]), words[2]
        names = ["T%d" % i for i in range(types)]
        given = "<%s>" % ", ".join(names) if names else ""
        return "trait K%d%s: %s%s {}" % (n, given, path, given)
    sys.exit("a question that is not understood: %s" % question)


def rustc_errors(lines):
    """The lines that rustc has an error for, numbered from 0, each with the
    number of its first error."""
    source = "\n".join(["#![allow(warnings)]", "extern crate alloc;"] + lines) + "\n"
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "paths.rs")
        with open(path, "w") as f:
            f.write(source)
        done = subprocess.run(
            ["rustc", "--edition", "2021", "--crate-type", "lib", "--emit", "metadata",
             "--error-format", "json", "-o", os.path.join(tmp, "paths.rmeta"), path],
            capture_output=True, text=True)
    errors = {}
    for line in done.stderr.splitlines():
        if not line.startswith("{"):
            continue
        said = json.loads(line)
        if said.get("level") != "error":
            continue
        at = [span["line_start"] for span in said.get("spans", []) if span.get("is_primary")]
        if at:
            errors.setdefault(at[0] - 3, (said.get("code") or {}).get("code") or "E----")
        elif not said.get("message", "").startswith("aborting due to"):
            sys.exit("rustc has an error that is at no line: %s" % said.get("message"))
    if done.returncode != 0 and not errors:
        sys.exit("rustc failed and said nothing of a line:\n" + done.stderr[:2000])
    if any(at < 0 or at >= len(lines) for at in errors):
        sys.exit("rustc has an error that is about no question: %s" % errors)
    return errors


def ask_rustc(asked):
    """rustc's answer to each of ASKED. What is wrong with a name is all that
    rustc says while any name is wrong: so the lines that it has an error for
    are taken out, and the rest is given to it again, until nothing is left
    that it refuses."""
    answers = {}
    left = list(asked)
    for _ in range(6):
        lines = [written(question, n) for n, question in enumerate(left)]
        errors = rustc_errors(lines)
        if not errors:
            break
        for at, code in errors.items():
            answers[left[at]] = ANSWERS.get(code, code)
        left = [question for at, question in enumerate(left) if at not in errors]
    else:
        sys.exit("rustc still has errors after six rounds")
    for question in left:
        answers[question] = "yes"
    return answers


def main():
    if sys.argv[1:]:
        sys.exit(__doc__)
    asked = questions()
    answers = ask_rustc(asked)
    with open(EXPECTED, "w") as out:
        for question in asked:
            out.write("%s\t%s\n" % (answers[question], question))
    counts = {}
    for answer in answers.values():
        counts[answer] = counts.get(answer, 0) + 1
    print("%d questions: %s" % (len(asked), ", ".join(
        "%d %s" % (counts[answer], answer) for answer in sorted(counts))))


if __name__ == "__main__":
    main()
