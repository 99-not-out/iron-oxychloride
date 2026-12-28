#!/usr/bin/env python3
"""Checks of the scorer of crates: which crate it takes and what it will not unpack, what it
reads in a manifest, and what it writes down.

    conformance/test_crates.py

Nothing here runs rustc or clrust, or fetches anything.
"""

import hashlib
import importlib.util
import io
import os
import tarfile
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("conformance_crates", os.path.join(HERE, "crates.py"))
scorer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scorer)

PLAIN = """
[package]
name = "sea-marks"
version = "1.2.0"
edition = "2021"
"""


def archive(path, members, links=()):
    """A .crate file at PATH: a gzipped tar of MEMBERS, {name: text}, and of LINKS, (name,
    what it points to)."""
    with tarfile.open(path, "w:gz") as tar:
        for name, text in members.items():
            data = text.encode()
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
        for name, target in links:
            info = tarfile.TarInfo(name)
            info.type = tarfile.SYMTYPE
            info.linkname = target
            tar.addfile(info)
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def tree(root, files):
    for name, text in files.items():
        path = os.path.join(root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
    return root


class Pins(unittest.TestCase):
    """The crates are named in the scorer, each with its version and the checksum of its file."""

    def test_each_is_pinned_by_a_whole_checksum(self):
        for crate in scorer.CRATES:
            self.assertRegex(crate.checksum, r"^[0-9a-f]{64}$", crate.ident)
            self.assertRegex(crate.version, r"^\d+\.\d+\.\d+$", crate.ident)

    def test_no_crate_is_there_twice(self):
        names = [crate.name for crate in scorer.CRATES]
        self.assertEqual(len(names), len(set(names)))

    def test_it_is_known_by_its_name_and_version(self):
        crate = scorer.Crate("sea-marks", "1.2.0", "0" * 64)
        self.assertEqual(crate.ident, "sea-marks-1.2.0")

    def test_where_it_is_fetched_from(self):
        crate = scorer.Crate("sea-marks", "1.2.0", "0" * 64)
        self.assertEqual(crate.url, "https://static.crates.io/crates/sea-marks/sea-marks-1.2.0.crate")


class Unpacked(unittest.TestCase):
    """A crate's file is unpacked only if it is the file that was pinned, and only into its
    own directory."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.file = os.path.join(self.tmp.name, "sea-marks-1.2.0.crate")
        self.into = os.path.join(self.tmp.name, "unpacked")

    def crate(self, checksum):
        return scorer.Crate("sea-marks", "1.2.0", checksum)

    def test_the_pinned_file_is_unpacked_under_its_name_and_version(self):
        checksum = archive(self.file, {"sea-marks-1.2.0/Cargo.toml": PLAIN,
                                       "sea-marks-1.2.0/src/lib.rs": "pub fn lit() {}\n"})
        where = scorer.unpacked(self.crate(checksum), self.file, self.into)
        self.assertEqual(os.path.basename(where), "sea-marks-1.2.0")
        with open(os.path.join(where, "src", "lib.rs")) as f:
            self.assertEqual(f.read(), "pub fn lit() {}\n")

    def test_it_is_not_unpacked_a_second_time(self):
        checksum = archive(self.file, {"sea-marks-1.2.0/Cargo.toml": PLAIN})
        where = scorer.unpacked(self.crate(checksum), self.file, self.into)
        with open(os.path.join(where, "kept"), "w") as f:
            f.write("as it was\n")
        self.assertEqual(scorer.unpacked(self.crate(checksum), self.file, self.into), where)
        self.assertTrue(os.path.exists(os.path.join(where, "kept")))

    def test_another_file_than_the_pinned_one_is_refused_and_nothing_is_unpacked(self):
        archive(self.file, {"sea-marks-1.2.0/Cargo.toml": PLAIN})
        with self.assertRaises(scorer.Refused) as refused:
            scorer.unpacked(self.crate("0" * 64), self.file, self.into)
        self.assertIn("checksum", str(refused.exception))
        self.assertFalse(os.path.exists(self.into) and os.listdir(self.into))

    def test_a_member_outside_the_crate_s_directory_is_refused(self):
        for name in ("../sea-marks-1.2.0-evil/x", "/abs/x", "another-0.1.0/src/lib.rs",
                     "sea-marks-1.2.0/../../x"):
            with self.subTest(name=name):
                checksum = archive(self.file, {"sea-marks-1.2.0/Cargo.toml": PLAIN, name: "x\n"})
                with self.assertRaises(scorer.Refused):
                    scorer.unpacked(self.crate(checksum), self.file, self.into)
                self.assertFalse(os.path.exists(self.into) and os.listdir(self.into))

    def test_a_link_is_refused(self):
        checksum = archive(self.file, {"sea-marks-1.2.0/Cargo.toml": PLAIN},
                           links=[("sea-marks-1.2.0/src", "/etc")])
        with self.assertRaises(scorer.Refused):
            scorer.unpacked(self.crate(checksum), self.file, self.into)
        self.assertFalse(os.path.exists(self.into) and os.listdir(self.into))


class StandsAlone(unittest.TestCase):
    """A crate counts when its manifest asks for nothing but rustc: no other crate, and no
    program to run before it is built."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def why_not(self, manifest, files=None):
        root = tree(self.tmp.name, dict({"Cargo.toml": manifest, "src/lib.rs": ""}, **(files or {})))
        return scorer.why_not_alone(scorer.manifest(root), root)

    def test_a_crate_with_a_library_and_nothing_else(self):
        self.assertIsNone(self.why_not(PLAIN))

    def test_one_that_needs_another_crate(self):
        why = self.why_not(PLAIN + '[dependencies]\nlog = "0.4"\nfnv = { version = "1" }\n')
        self.assertEqual(why, "needs other crates: fnv, log")

    def test_one_that_may_need_another_crate(self):
        why = self.why_not(PLAIN + '[dependencies]\nserde = { version = "1", optional = true }\n')
        self.assertEqual(why, "needs another crate: serde")

    def test_one_whose_tests_need_another_crate(self):
        why = self.why_not(PLAIN + '[dev-dependencies]\nquickcheck = "1"\n')
        self.assertEqual(why, "needs another crate: quickcheck")

    def test_one_that_needs_another_crate_on_some_machine(self):
        why = self.why_not(PLAIN + "[target.'cfg(unix)'.dependencies]\nlibc = \"0.2\"\n")
        self.assertEqual(why, "needs another crate: libc")

    def test_one_that_is_built_by_a_program_of_its_own(self):
        self.assertEqual(self.why_not(PLAIN.replace("[package]", '[package]\nbuild = "make.rs"')),
                         "has a build script")
        self.assertEqual(self.why_not(PLAIN + '[build-dependencies]\ncc = "1"\n'),
                         "needs another crate: cc")

    def test_a_build_script_that_cargo_would_find_by_itself(self):
        self.assertEqual(self.why_not(PLAIN, {"build.rs": "fn main() {}\n"}), "has a build script")

    def test_a_file_by_that_name_that_the_manifest_says_is_none(self):
        manifest = PLAIN.replace("[package]", "[package]\nbuild = false")
        self.assertIsNone(self.why_not(manifest, {"build.rs": "fn main() {}\n"}))

    def test_one_whose_manifest_is_part_of_another(self):
        manifest = '[package]\nname = "sea-marks"\nversion = "1.2.0"\nedition.workspace = true\n'
        self.assertEqual(self.why_not(manifest), "its manifest needs a workspace")

    def test_one_with_no_library(self):
        root = tree(self.tmp.name, {"Cargo.toml": PLAIN, "src/main.rs": "fn main() {}\n"})
        self.assertEqual(scorer.why_not_alone(scorer.manifest(root), root), "has no library")


class Library(unittest.TestCase):
    """What rustc is told of a crate's library is what cargo would tell it."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def library(self, manifest, files=None):
        root = tree(self.tmp.name, dict({"Cargo.toml": manifest, "src/lib.rs": ""}, **(files or {})))
        return scorer.library(scorer.manifest(root), root)

    def test_it_is_src_lib_rs_under_the_crate_s_name_with_no_hyphen(self):
        name, path, edition, cfgs = self.library(PLAIN)
        self.assertEqual((name, edition, cfgs), ("sea_marks", "2021", []))
        self.assertEqual(path, os.path.join(self.tmp.name, "src", "lib.rs"))

    def test_a_manifest_that_says_no_edition_means_the_first(self):
        manifest = '[package]\nname = "lead"\nversion = "0.1.0"\n'
        self.assertEqual(self.library(manifest)[2], "2015")

    def test_the_manifest_may_name_the_library_and_say_where_it_is(self):
        manifest = PLAIN + '[lib]\nname = "marks"\npath = "lib/marks.rs"\n'
        name, path, _, _ = self.library(manifest, {"lib/marks.rs": ""})
        self.assertEqual(name, "marks")
        self.assertEqual(path, os.path.join(self.tmp.name, "lib", "marks.rs"))

    def test_the_features_that_are_on_unless_one_says_otherwise(self):
        manifest = PLAIN + '[features]\ndefault = ["std"]\nstd = ["alloc"]\nalloc = []\nrare = []\n'
        self.assertEqual(self.library(manifest)[3], ["alloc", "default", "std"])

    def test_no_feature_is_on_where_none_is_the_default(self):
        self.assertEqual(self.library(PLAIN + '[features]\nrare = []\n')[3], [])


class OtherTests(unittest.TestCase):
    """The tests that are not the library's own are counted, and not run."""

    def test_each_file_of_the_tests_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree(tmp, {"Cargo.toml": PLAIN, "src/lib.rs": "", "tests/afloat.rs": "", "tests/ashore.rs": "",
                       "tests/data/chart.txt": ""})
            self.assertEqual(scorer.other_tests(tmp), 2)

    def test_none_where_there_is_no_such_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree(tmp, {"Cargo.toml": PLAIN, "src/lib.rs": ""})
            self.assertEqual(scorer.other_tests(tmp), 0)


class Outputs(unittest.TestCase):
    """What a whole run writes down: a line for each crate, the report, and the score where
    the pages state it."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.readme = os.path.join(self.tmp.name, "README.md")
        with open(self.readme, "w") as f:
            f.write("before\n- <!-- crates -->an old score<!-- /crates -->.\nafter\n")
        for name, value in (("RESULTS", "crates.tsv"), ("REPORT", "crates.md")):
            old = getattr(scorer, name)
            setattr(scorer, name, os.path.join(self.tmp.name, value))
            self.addCleanup(setattr, scorer, name, old)
        old = scorer.PAGES
        scorer.PAGES = (self.readme, os.path.join(self.tmp.name, "no-such-page.md"))
        self.addCleanup(setattr, scorer, "PAGES", old)

    def rows(self):
        """(crate, status, reason, tests that come out the same, tests, files of other tests)"""
        return [(scorer.Crate("sea-marks", "1.2.0", "a" * 64), "pass", "", 41, 41, 0),
                (scorer.Crate("lead", "0.3.1", "b" * 64), "fail",
                 "2 of 7 tests come out differently: tests::by_the_mark", 5, 7, 2),
                (scorer.Crate("log-line", "2.0.0", "c" * 64), "skip", "needs another crate: libc", 0, 0, 0)]

    def test_the_score_counts_the_crates_that_count_and_their_tests(self):
        headline = scorer.write_outputs(self.rows(), "rustc 1.100.1 (abc 2026-11-01)")
        self.assertEqual(headline, "Crates: the unit tests of 1 of 2 crates run identically (46 of 48 tests)")

    def test_one_crate_is_one_crate(self):
        headline = scorer.write_outputs(self.rows()[:1], "rustc 1.100.1 (abc 2026-11-01)")
        self.assertEqual(headline, "Crates: the unit tests of 1 of 1 crate run identically (41 of 41 tests)")

    def test_a_line_for_each_crate(self):
        scorer.write_outputs(self.rows(), "rustc 1.100.1 (abc 2026-11-01)")
        with open(scorer.RESULTS) as f:
            lines = [line.rstrip("\n") for line in f if not line.startswith("#")]
        self.assertEqual(lines, ["sea-marks\t1.2.0\tpass\t41\t41\t",
                                 "lead\t0.3.1\tfail\t5\t7\t2 of 7 tests come out differently: "
                                 "tests::by_the_mark",
                                 "log-line\t2.0.0\tskip\t0\t0\tneeds another crate: libc"])

    def test_the_report_says_what_became_of_each(self):
        scorer.write_outputs(self.rows(), "rustc 1.100.1 (abc 2026-11-01)")
        with open(scorer.REPORT) as f:
            report = f.read()
        self.assertIn("**Crates: the unit tests of 1 of 2 crates run identically (46 of 48 tests).**", report)
        self.assertIn("| [sea-marks](https://crates.io/crates/sea-marks) | 1.2.0 | 41 | 41 | | |", report)
        self.assertIn("| [lead](https://crates.io/crates/lead) | 0.3.1 | 7 | 5 "
                      "| 2 of 7 tests come out differently: tests::by_the_mark | 2 files in `tests/` |", report)
        self.assertIn("- log-line 2.0.0: needs another crate: libc", report)
        self.assertIn("rustc (1.100.1)", report)

    def test_a_crate_with_nothing_left_out_is_not_said_to_have_any(self):
        scorer.write_outputs(self.rows()[:1], "rustc 1.100.1 (abc 2026-11-01)")
        with open(scorer.REPORT) as f:
            self.assertNotIn("## Left out", f.read())

    def test_the_pages_that_state_the_score_are_given_the_new_one(self):
        scorer.write_outputs(self.rows(), "rustc 1.100.1 (abc 2026-11-01)")
        with open(self.readme) as f:
            self.assertEqual(f.read(), "before\n- <!-- crates -->Crates: the unit tests of 1 of 2 crates run "
                                       "identically (46 of 48 tests)<!-- /crates -->.\nafter\n")


class SameTests(unittest.TestCase):
    """How many of a crate's tests come out under clrust as they do under rustc."""

    WANT = {"counts": True, "exit": 101, "tests": 3, "report": (
        "\nrunning 3 tests\ntest a ... ok\ntest b ... FAILED\ntest c ... ignored\n\n"
        "test result: FAILED. 1 passed; 1 failed; 1 ignored; 0 measured; 0 filtered out; finished in no time\n\n")}

    def got(self, text, code=101):
        return scorer.Ran(code, text.encode(), b"", False)

    def test_every_one_where_the_two_say_the_same(self):
        self.assertEqual(scorer.same_tests(self.WANT, self.got(self.WANT["report"])), 3)

    def test_one_that_comes_out_otherwise_is_not_counted(self):
        said = self.WANT["report"].replace("test b ... FAILED", "test b ... ok")
        self.assertEqual(scorer.same_tests(self.WANT, self.got(said)), 2)

    def test_one_that_clrust_does_not_run_is_not_counted(self):
        said = self.WANT["report"].replace("test c ... ignored\n", "")
        self.assertEqual(scorer.same_tests(self.WANT, self.got(said)), 2)

    def test_none_where_clrust_refuses_the_crate(self):
        self.assertEqual(scorer.same_tests(self.WANT, scorer.Ran(1, b"", b"error: no\n", False)), 0)

    def test_none_where_it_does_not_finish(self):
        self.assertEqual(scorer.same_tests(self.WANT, scorer.Ran(None, b"", b"", True)), 0)


class Expected(unittest.TestCase):
    """What Rust makes of a crate's tests is asked of rustc once, and remembered."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        old = scorer.WORK
        scorer.WORK = self.tmp.name
        self.addCleanup(setattr, scorer, "WORK", old)
        self.root = tree(os.path.join(self.tmp.name, "sea-marks-1.2.0"),
                         {"Cargo.toml": PLAIN + '[features]\ndefault = ["std"]\nstd = []\n', "src/lib.rs": ""})
        self.calls = []
        old = scorer.run
        self.addCleanup(setattr, scorer, "run", old)

    def answer(self, built, said=b"\nrunning 1 test\ntest lit ... ok\n\ntest result: ok. 1 passed; 0 failed; "
                                 b"0 ignored; 0 measured; 0 filtered out; finished in 0.00s\n\n"):
        def run(command, cwd, seconds):
            self.calls.append(command)
            if command[0] == "rustc":
                return scorer.Ran(0 if built else 1, b"", b"", False)
            return scorer.Ran(0, said, b"", False)
        scorer.run = run

    def expected(self):
        return scorer.expected(scorer.Crate("sea-marks", "1.2.0", "a" * 64), self.root, "rustc 1.100.1")

    def test_rustc_is_told_the_name_the_edition_and_the_features(self):
        self.answer(True)
        self.expected()
        rustc = self.calls[0]
        self.assertEqual(rustc[:2], ["rustc", "--test"])
        for pair in (["--crate-name", "sea_marks"], ["--edition", "2021"], ["--cap-lints", "allow"],
                     ["--cfg", 'feature="default"'], ["--cfg", 'feature="std"']):
            at = rustc.index(pair[0]) if pair[0] != "--cfg" else rustc.index(pair[1]) - 1
            self.assertEqual(rustc[at:at + 2], pair)
        self.assertEqual(rustc[-1], os.path.join(self.root, "src", "lib.rs"))

    def test_its_tests_are_run_as_often_as_it_says_one_at_a_time(self):
        self.answer(True)
        want = self.expected()
        self.assertEqual((want["counts"], want["tests"], want["exit"]), (True, 1, 0))
        runs = self.calls[1:]
        self.assertEqual(len(runs), scorer.RUNS)
        self.assertTrue(all(run[1:] == ["--test-threads=1"] for run in runs))

    def test_one_that_rustc_does_not_build_does_not_count_and_nothing_is_run(self):
        self.answer(False)
        want = self.expected()
        self.assertEqual(want, {"counts": False, "why": "rustc does not make tests of its library"})
        self.assertEqual(len(self.calls), 1)

    def test_a_crate_that_does_not_stand_alone_is_not_built(self):
        self.answer(True)
        with open(os.path.join(self.root, "Cargo.toml"), "a") as f:
            f.write('[dependencies]\nlog = "0.4"\n')
        self.assertEqual(self.expected(), {"counts": False, "why": "needs another crate: log"})
        self.assertEqual(self.calls, [])

    def test_what_was_found_is_remembered(self):
        self.answer(True)
        first = self.expected()
        asked = len(self.calls)
        self.assertEqual(self.expected(), first)
        self.assertEqual(len(self.calls), asked)

    def test_another_rustc_is_asked_again(self):
        self.answer(True)
        self.expected()
        asked = len(self.calls)
        scorer.expected(scorer.Crate("sea-marks", "1.2.0", "a" * 64), self.root, "rustc 1.101.0")
        self.assertGreater(len(self.calls), asked)


if __name__ == "__main__":
    unittest.main()
