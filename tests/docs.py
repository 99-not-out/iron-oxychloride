#!/usr/bin/env python3
"""Every link between the project's pages leads somewhere.

    tests/docs.py            check every Markdown page of the project
    tests/docs.py DIR        check the pages under DIR instead

A page is a `.md` file: README.md, AGENTS.md, and what is under docs/ and conformance/. A link
to another file of the project has to name a file, or a directory, that is there. One that
ends in `#name` has to name a heading of the page it leads to, by the name that GitHub gives
the heading. Links to other sites are not followed.

What is fetched or built is no page of the project's: build/, .git/ and the packages that
Emacs installs under emacs/ are not looked at.

tests/test_docs.py checks this script, and tests/run.sh runs both.
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

SKIPPED = {".git", ".claude", "build", "emacs"}   # directories at the top that hold no page of ours

FENCE = re.compile(r"^\s*(```|~~~)")
HEADING = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.*?)[ \t]*#*[ \t]*$")
LINK = re.compile(r"!?\[([^\]]*)\]\(\s*([^)\s]+)\s*\)")
CODE = re.compile(r"`[^`\n]*`")
ELSEWHERE = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")   # https:, mailto: and their kin


def prose(text):
    """TEXT with every line that is inside a fenced block of code made empty: the lines that
    are left keep their numbers."""
    out, inside = [], None
    for line in text.split("\n"):
        mark = FENCE.match(line)
        if inside:
            if mark and mark.group(1) == inside:
                inside = None
            out.append("")
        elif mark:
            inside = mark.group(1)
            out.append("")
        else:
            out.append(line)
    return out


def slug(heading):
    """The name that GitHub links to HEADING by."""
    text = LINK.sub(lambda mo: mo.group(1), heading)     # a link leaves its text
    text = re.sub(r"[^\w\- ]", "", text.lower())         # what is no letter, digit, _, - or space goes
    return text.replace(" ", "-")


def anchors(text):
    """The names of the headings of a page. One that comes a second time is `name-1`."""
    seen, names = {}, set()
    for line in prose(text):
        mo = HEADING.match(line)
        if not mo:
            continue
        name = slug(mo.group(2))
        count = seen.get(name, 0)
        seen[name] = count + 1
        names.add(name if count == 0 else "%s-%d" % (name, count))
    return names


def links(text):
    """Where a page points: (line, target) for each link, in the order they are written.
    What is written as code is no link, though the text of a link may be code."""
    lines = prose(text)
    # (a span of code is left as long as it was, so that a link keeps its place)
    whole = "\n".join(CODE.sub(lambda mo: "`" + "x" * (len(mo.group(0)) - 2) + "`", line) for line in lines)
    found = []
    for mo in LINK.finditer(whole):
        found.append((whole.count("\n", 0, mo.start()) + 1, mo.group(2)))
    return found


def pages(root):
    """The pages under ROOT, as paths from it, in order."""
    found = []
    for directory, subdirectories, files in os.walk(root):
        if os.path.abspath(directory) == os.path.abspath(root):
            subdirectories[:] = [d for d in subdirectories if d not in SKIPPED]
        subdirectories.sort()
        for name in sorted(files):
            if name.endswith(".md"):
                found.append(os.path.relpath(os.path.join(directory, name), root))
    return found


def check(root):
    """What is wrong with the links of the pages under ROOT: (wrong, links, pages), where WRONG
    has a line for each link that leads nowhere, and the other two count what was looked at."""
    root = os.path.abspath(root)
    names = {}

    def anchors_of(path):
        if path not in names:
            with open(path, encoding="utf-8") as f:
                names[path] = anchors(f.read())
        return names[path]

    wrong, count, listed = [], 0, pages(root)
    for page in listed:
        full = os.path.join(root, page)
        with open(full, encoding="utf-8") as f:
            text = f.read()
        for line, target in links(text):
            if ELSEWHERE.match(target):
                continue
            count += 1
            path, _, anchor = target.partition("#")
            there = os.path.normpath(os.path.join(os.path.dirname(full), path)) if path else full
            why = None
            if there != root and not there.startswith(root + os.sep):
                why = "it leads out of the project"
            elif not os.path.exists(there):
                why = "there is no such file"
            elif anchor and there.endswith(".md") and os.path.isfile(there) and anchor not in anchors_of(there):
                why = "there is no such heading"
            if why:
                wrong.append("%s:%d: %s: %s" % (page, line, target, why))
    return wrong, count, len(listed)


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else ROOT
    wrong, count, how_many = check(root)
    for line in wrong:
        print(line)
    print("%d links in %d pages%s" % (count, how_many, ", %d of them wrong" % len(wrong) if wrong else ""))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
