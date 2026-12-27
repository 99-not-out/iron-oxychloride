#!/usr/bin/env python3
"""Checks of tests/docs.py, which checks the links between the project's pages.

    tests/test_docs.py
"""

import importlib.util
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("docs_check", os.path.join(HERE, "docs.py"))
docs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(docs)


class Anchors(unittest.TestCase):
    """slug and anchors: the name that a heading can be linked to by."""

    def test_a_heading_is_its_words_in_small_letters_joined_by_hyphens(self):
        self.assertEqual(docs.slug("What is missing"), "what-is-missing")

    def test_what_marks_code_is_dropped_and_what_it_marks_is_kept(self):
        self.assertEqual(docs.slug("The `rust>` prompt"), "the-rust-prompt")
        self.assertEqual(docs.slug("`#[cfg]` is answered by Lisp"), "cfg-is-answered-by-lisp")

    def test_punctuation_goes_and_an_underscore_stays(self):
        self.assertEqual(docs.slug("A test is a function, run when it is asked for"),
                         "a-test-is-a-function-run-when-it-is-asked-for")
        self.assertEqual(docs.slug("`macro_rules!` and its kin"), "macro_rules-and-its-kin")

    def test_a_hyphen_is_kept_and_each_space_is_one_of_its_own(self):
        self.assertEqual(docs.slug("ADR 0007: The run-time side - values"), "adr-0007-the-run-time-side---values")

    def test_a_link_in_a_heading_leaves_its_text(self):
        self.assertEqual(docs.slug("See [the tour](tour.md) first"), "see-the-tour-first")

    def test_every_heading_of_a_page_is_an_anchor(self):
        page = "# One\n\ntext\n\n## Two things\n\n###### Six deep\n"
        self.assertEqual(docs.anchors(page), {"one", "two-things", "six-deep"})

    def test_a_heading_that_comes_twice_is_numbered_the_second_time(self):
        page = "## Keys\n\n## Keys\n\n## Keys\n"
        self.assertEqual(docs.anchors(page), {"keys", "keys-1", "keys-2"})

    def test_a_line_of_code_that_begins_with_a_hash_is_no_heading(self):
        page = "# Real\n\n```sh\n# only a comment\nbin/clrust\n```\n\n~~~\n## nor this\n~~~\n"
        self.assertEqual(docs.anchors(page), {"real"})

    def test_a_hash_with_no_space_after_it_is_no_heading(self):
        self.assertEqual(docs.anchors("#[derive(Debug)] is an attribute\n"), set())


class Links(unittest.TestCase):
    """links: where a page points, and the line each link begins on."""

    def test_a_link_is_found_with_its_line(self):
        self.assertEqual(docs.links("one\ntwo [the guide](docs/guide.md) three\n"), [(2, "docs/guide.md")])

    def test_several_on_a_line_are_all_found(self):
        self.assertEqual(docs.links("[a](a.md) and [b](b.md#part)\n"), [(1, "a.md"), (1, "b.md#part")])

    def test_a_link_whose_text_is_broken_over_two_lines_is_found_where_it_begins(self):
        self.assertEqual(docs.links("first\nsee [a value with a\n`Drop` is](drop.md) now\n"), [(2, "drop.md")])

    def test_a_link_whose_text_is_code_is_found(self):
        self.assertEqual(docs.links("asked of [`rust:*cfg*`](cfg.md) then\n"), [(1, "cfg.md")])

    def test_what_looks_like_a_link_inside_code_is_none(self):
        self.assertEqual(docs.links("write `row[i](x)` there\n"), [])
        self.assertEqual(docs.links("```rust\nlet y = f[0](x);\n```\n"), [])

    def test_a_picture_is_a_link_to_its_file(self):
        self.assertEqual(docs.links("![the prompt](prompt.png)\n"), [(1, "prompt.png")])


class Checked(unittest.TestCase):
    """check: what is wrong with the links of the pages under a directory."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name

    def tearDown(self):
        self.tmp.cleanup()

    def page(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def wrong(self):
        return docs.check(self.root)[0]

    def test_links_that_lead_somewhere_are_all_right(self):
        self.page("README.md", "# Top\n\n[guide](docs/guide.md), [its part](docs/guide.md#a-part), "
                               "[here](#top), [the folder](docs/), [a file](src/a.lisp)\n")
        self.page("docs/guide.md", "# Guide\n\n## A part\n\n[back](../README.md#top) [beside](other.md)\n")
        self.page("docs/other.md", "# Other\n")
        self.page("src/a.lisp", ";;; code\n")
        wrong, links, pages = docs.check(self.root)
        self.assertEqual(wrong, [])
        self.assertEqual((links, pages), (7, 3))

    def test_a_file_that_is_not_there_is_said(self):
        self.page("README.md", "# Top\n\nline\n[gone](docs/gone.md)\n")
        self.assertEqual(self.wrong(), ["README.md:4: docs/gone.md: there is no such file"])

    def test_a_heading_that_is_not_there_is_said(self):
        self.page("README.md", "# Top\n\n[part](docs/guide.md#no-such-part) [here](#nor-this)\n")
        self.page("docs/guide.md", "# Guide\n")
        self.assertEqual(self.wrong(), ["README.md:3: docs/guide.md#no-such-part: there is no such heading",
                                        "README.md:3: #nor-this: there is no such heading"])

    def test_a_link_is_read_from_where_its_page_is(self):
        self.page("docs/guide.md", "# Guide\n\n[wrong](docs/other.md) [right](other.md)\n")
        self.page("docs/other.md", "# Other\n")
        self.assertEqual(self.wrong(), ["docs/guide.md:3: docs/other.md: there is no such file"])

    def test_other_sites_are_not_followed(self):
        self.page("README.md", "# Top\n\n[Rust](https://www.rust-lang.org/) [mail](mailto:nobody@example.org) "
                               "[old](http://example.org/#part)\n")
        wrong, links, _ = docs.check(self.root)
        self.assertEqual((wrong, links), ([], 0))

    def test_a_link_that_leaves_the_project_is_said(self):
        self.page("README.md", "# Top\n\n[out](../elsewhere.md)\n")
        self.assertEqual(self.wrong(), ["README.md:3: ../elsewhere.md: it leads out of the project"])

    def test_what_is_fetched_or_built_is_not_looked_at(self):
        self.page("README.md", "# Top\n")
        self.page("build/book/page.md", "[gone](gone.md)\n")
        self.page("emacs/elpa/slime/README.md", "[gone](gone.md)\n")
        self.page(".git/description.md", "[gone](gone.md)\n")
        wrong, _, pages = docs.check(self.root)
        self.assertEqual((wrong, pages), ([], 1))

    def test_an_anchor_in_a_file_that_is_no_page_is_not_asked_for(self):
        self.page("README.md", "# Top\n\n[the line](src/a.lisp#L10)\n")
        self.page("src/a.lisp", ";;; code\n")
        self.assertEqual(self.wrong(), [])


if __name__ == "__main__":
    unittest.main()
