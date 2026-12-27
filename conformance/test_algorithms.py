#!/usr/bin/env python3
"""Checks of the scorer of TheAlgorithms/Rust: which files it takes, how it sets what two
test runners said against each other, and what it writes down.

    conformance/test_algorithms.py

Nothing here runs rustc or clrust, or needs the files.
"""

import importlib.util
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("conformance_algorithms", os.path.join(HERE, "algorithms.py"))
scorer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scorer)

PASSED = b"""
running 2 tests
test tests::a_reef_is_found ... ok
test tests::deep_water_is_left ... ok

test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.31s

"""

FAILED = b"""
running 3 tests
test tests::a_reef_is_found ... ok
test tests::deep_water_is_left ... FAILED
test tests::not_at_night ... ignored

failures:

---- tests::deep_water_is_left stdout ----

thread 'tests::deep_water_is_left' (20429332) panicked at src/charts/soundings.rs:41:9:
assertion `left == right` failed
  left: 4
 right: 5
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace


failures:
    tests::deep_water_is_left

test result: FAILED. 1 passed; 1 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.02s

"""

# the same, as clrust says it: it does not say where the panic was
FAILED_HERE = b"""
running 3 tests
test tests::a_reef_is_found ... ok
test tests::deep_water_is_left ... FAILED
test tests::not_at_night ... ignored

failures:

---- tests::deep_water_is_left stdout ----

thread 'tests::deep_water_is_left' panicked:
assertion `left == right` failed
  left: 4
 right: 5


failures:
    tests::deep_water_is_left

test result: FAILED. 1 passed; 1 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s

"""


def ran(stdout, code=0, stderr=b"", timed_out=False):
    return scorer.Ran(None if timed_out else code, stdout, stderr, timed_out)


def program(ident="charts/soundings", code="fn sound() {}"):
    return scorer.Program(ident, "/nowhere/src/%s.rs" % ident, code)


class Programs(unittest.TestCase):
    """programs(src): the files that are looked at."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        for name, text in (("lib.rs", "pub mod charts;"), ("charts/mod.rs", "mod soundings;"),
                           ("charts/soundings.rs", "fn sound() {}"), ("tides/tables/neaps.rs", "fn neap() {}"),
                           ("charts/legend.txt", "a wreck"), ("main.rs", "fn main() {}")):
            path = os.path.join(self.tmp.name, name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as f:
                f.write(text)

    def tearDown(self):
        self.tmp.cleanup()

    def test_every_rust_file_whatever_it_is_called(self):
        # (rustc says which of them stand alone: no name is left out for what it is)
        found = scorer.programs(self.tmp.name)
        self.assertEqual([p.id for p in found],
                         ["charts/mod", "charts/soundings", "lib", "main", "tides/tables/neaps"])

    def test_a_link_to_a_file_is_no_file(self):
        os.symlink(os.path.join(self.tmp.name, "charts", "legend.txt"), os.path.join(self.tmp.name, "wreck.rs"))
        self.assertNotIn("wreck", [p.id for p in scorer.programs(self.tmp.name)])

    def test_a_file_is_known_by_its_path_and_kept_with_its_text(self):
        second = scorer.programs(self.tmp.name)[1]
        self.assertEqual(second.file, os.path.join(self.tmp.name, "charts", "soundings.rs"))
        self.assertEqual(second.code, "fn sound() {}")

    def test_its_directory_is_the_first_it_is_under(self):
        found = {p.id: p.directory for p in scorer.programs(self.tmp.name)}
        self.assertEqual(found, {"charts/mod": "charts", "charts/soundings": "charts", "tides/tables/neaps": "tides",
                                 "lib": ".", "main": "."})


class Report(unittest.TestCase):
    """report(text): what a test runner said, as it is set against what another said."""

    def test_how_long_the_tests_took_is_left_out(self):
        said = scorer.report("test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; "
                             "finished in 0.31s")
        self.assertEqual(said, "test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; "
                               "finished in no time")

    def test_where_a_panic_was_is_left_out_and_which_thread_of_the_machine_it_was_in(self):
        self.assertEqual(scorer.report("thread 'tests::deep' (20429332) panicked at src/charts/soundings.rs:41:9:"),
                         "thread 'tests::deep' panicked:")

    def test_what_clrust_says_of_a_panic_is_that_already(self):
        self.assertEqual(scorer.report("thread 'tests::deep' panicked:"), "thread 'tests::deep' panicked:")

    def test_what_rustc_says_of_backtraces_is_left_out(self):
        said = scorer.report("  left: 4\nnote: run with `RUST_BACKTRACE=1` environment variable to display "
                             "a backtrace\n\nfailures:")
        self.assertEqual(said, "  left: 4\n\nfailures:")

    def test_the_rest_is_kept_to_the_letter(self):
        text = "running 1 test\ntest tests::finished in 3s of slack ... ok\n  left: `panicked at x:1:1:`\n"
        self.assertEqual(scorer.report(text), text)

    def test_two_runners_that_say_the_same_are_the_same(self):
        self.assertEqual(scorer.report(FAILED.decode()), scorer.report(FAILED_HERE.decode()))
        self.assertNotEqual(scorer.report(FAILED.decode()), scorer.report(PASSED.decode()))


class Outcomes(unittest.TestCase):
    """outcomes(report): how each test came out."""

    def test_each_test_by_its_name(self):
        self.assertEqual(scorer.outcomes(scorer.report(FAILED.decode())),
                         {"tests::a_reef_is_found": "ok", "tests::deep_water_is_left": "FAILED",
                          "tests::not_at_night": "ignored"})

    def test_one_that_has_to_panic_is_named_as_the_runner_names_it(self):
        self.assertEqual(scorer.outcomes("test tests::aground - should panic ... ok\n"),
                         {"tests::aground - should panic": "ok"})

    def test_one_that_is_ignored_for_a_reason(self):
        self.assertEqual(scorer.outcomes("test tests::in_fog ... ignored, no lights\n"),
                         {"tests::in_fog": "ignored, no lights"})

    def test_what_a_failing_test_printed_names_no_test(self):
        said = scorer.report(FAILED.decode()).replace("assertion `left == right` failed",
                                                      "test tests::made_up ... ok")
        self.assertEqual(sorted(scorer.outcomes(said)),
                         ["tests::a_reef_is_found", "tests::deep_water_is_left", "tests::not_at_night"])

    def test_the_line_that_sums_up_is_no_test(self):
        self.assertEqual(scorer.outcomes("test result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; "
                                         "0 filtered out; finished in no time\n"), {})


class Agreed(unittest.TestCase):
    """agreed(runs): what the runs of a file's tests, as rustc built them, agree on."""

    def test_the_same_each_time_counts(self):
        result = scorer.agreed([ran(PASSED), ran(PASSED), ran(PASSED)])
        self.assertEqual(result, {"counts": True, "exit": 0, "tests": 2,
                                  "report": scorer.report(PASSED.decode())})

    def test_another_time_taken_is_the_same(self):
        slower = PASSED.replace(b"finished in 0.31s", b"finished in 1.07s")
        self.assertTrue(scorer.agreed([ran(PASSED), ran(slower)])["counts"])

    def test_tests_that_fail_in_rust_count_as_well(self):
        result = scorer.agreed([ran(FAILED, 101), ran(FAILED, 101)])
        self.assertTrue(result["counts"])
        self.assertEqual((result["exit"], result["tests"]), (101, 3))

    def test_a_test_that_comes_out_otherwise_another_time_does_not_count(self):
        other = PASSED.replace(b"deep_water_is_left ... ok", b"deep_water_is_left ... FAILED")
        self.assertEqual(scorer.agreed([ran(PASSED), ran(PASSED), ran(other)]),
                         {"counts": False, "why": "its tests say something different each time"})

    def test_another_exit_status_does_not_count(self):
        self.assertEqual(scorer.agreed([ran(PASSED), ran(PASSED, 101)]),
                         {"counts": False, "why": "its tests say something different each time"})

    def test_one_that_does_not_finish_does_not_count(self):
        result = scorer.agreed([ran(PASSED), ran(b"", timed_out=True)])
        self.assertEqual(result, {"counts": False,
                                  "why": "its tests do not finish in %d seconds" % scorer.RUN_SECONDS})

    def test_one_with_no_tests_does_not_count(self):
        none = (b"\nrunning 0 tests\n\ntest result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; "
                b"0 filtered out; finished in 0.00s\n\n")
        self.assertEqual(scorer.agreed([ran(none), ran(none)]), {"counts": False, "why": "has no tests"})

    def test_one_whose_tests_are_cut_short_does_not_count(self):
        cut = b"\nrunning 2 tests\ntest tests::a_reef_is_found ... ok\n"
        self.assertEqual(scorer.agreed([ran(cut, -11), ran(cut, -11)]),
                         {"counts": False, "why": "its tests do not run to their end"})


class Expected(unittest.TestCase):
    """expected(program, rustc_version): what Rust makes of a file's tests. Here nothing is
    built: BUILT says whether rustc would build it, and each run gives the next of self.outputs."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = {name: getattr(scorer, name) for name in ("WORK", "built", "run")}
        self.outputs, self.builds, self.started = [ran(PASSED)], True, []

        def stand_in(program, tmp):
            if self.builds:
                with open(os.path.join(tmp, "tests"), "wb") as f:
                    f.write(b"what rustc made")
                os.chmod(os.path.join(tmp, "tests"), 0o755)
            return self.builds

        def next_run(argv, cwd, seconds):
            self.started.append((argv, cwd, os.listdir(cwd), seconds))
            return self.outputs[min(len(self.started), len(self.outputs)) - 1]

        scorer.WORK = self.tmp.name
        scorer.built = stand_in
        scorer.run = next_run

    def tearDown(self):
        for name, value in self.saved.items():
            setattr(scorer, name, value)
        self.tmp.cleanup()

    def expected(self, code="fn sound() {}"):
        return scorer.expected(program(code=code), "rustc 1.0.0")

    def test_one_that_rustc_does_not_build_alone_does_not_count_and_nothing_is_run(self):
        self.builds = False
        self.assertEqual(self.expected(), {"counts": False, "why": "rustc does not compile it on its own"})
        self.assertEqual(self.started, [])

    def test_its_tests_are_run_as_often_as_it_says_one_at_a_time(self):
        self.assertTrue(self.expected()["counts"])
        self.assertEqual(len(self.started), scorer.RUNS)
        self.assertGreaterEqual(scorer.RUNS, 3)
        for argv, _, _, seconds in self.started:
            self.assertEqual(argv[1:], ["--test-threads=1"])
            self.assertEqual(seconds, scorer.RUN_SECONDS)

    def test_each_run_has_a_directory_of_its_own_with_nothing_in_it(self):
        self.expected()
        self.assertEqual(len({cwd for _, cwd, _, _ in self.started}), scorer.RUNS)
        self.assertEqual([found for _, _, found, _ in self.started], [[]] * scorer.RUNS)

    def test_one_that_does_not_finish_is_run_no_more(self):
        self.outputs = [ran(PASSED), ran(b"", timed_out=True), ran(PASSED)]
        self.assertFalse(self.expected()["counts"])
        self.assertEqual(len(self.started), 2)

    def test_what_was_made_of_a_file_is_remembered(self):
        first = self.expected()
        runs = len(self.started)
        self.assertEqual(self.expected(), first)
        self.assertEqual(len(self.started), runs)

    def test_another_text_is_another_file(self):
        self.expected()
        runs = len(self.started)
        self.expected("fn sound() { deeper(); }")
        self.assertEqual(len(self.started), 2 * runs)


class Judge(unittest.TestCase):
    """judge(want, got): does what clrust did with a file's tests pass?"""

    def want(self, stdout, code=0):
        return scorer.agreed([ran(stdout, code), ran(stdout, code)])

    def test_the_same_of_every_test_passes(self):
        self.assertEqual(scorer.judge(self.want(PASSED), ran(PASSED)), (True, ""))

    def test_how_long_it_took_and_where_a_panic_was_are_no_part_of_it(self):
        self.assertEqual(scorer.judge(self.want(FAILED, 101), ran(FAILED_HERE, 101)), (True, ""))

    def test_a_file_that_clrust_refuses_fails_with_what_it_said_first(self):
        refusal = (b"error[E0425]: cannot find function `fathom` in this scope\n  --> soundings.rs:4:9\n"
                   b"error: cannot find type `Lead` in this scope\n")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(b"", 1, refusal)),
                         (False, "error: cannot find function `fathom` in this scope"))

    def test_tests_that_ran_are_no_refusal_whatever_they_said_of_errors(self):
        got = PASSED.replace(b"deep_water_is_left ... ok", b"deep_water_is_left ... FAILED")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(got, 1, b"error: no lights\n")),
                         (False, "1 of 2 tests comes out differently: tests::deep_water_is_left"))

    def test_an_error_with_another_exit_status_is_no_refusal(self):
        self.assertEqual(scorer.judge(self.want(PASSED), ran(b"", 2, b"error: the chart is torn\n")),
                         (False, "stops before its tests are over: error: the chart is torn"))

    def test_a_test_that_comes_out_otherwise_is_named(self):
        got = PASSED.replace(b"deep_water_is_left ... ok", b"deep_water_is_left ... FAILED")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(got, 101)),
                         (False, "1 of 2 tests comes out differently: tests::deep_water_is_left"))

    def test_the_first_of_several_is_named(self):
        got = PASSED.replace(b"... ok", b"... FAILED")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(got, 101)),
                         (False, "2 of 2 tests come out differently: tests::a_reef_is_found"))

    def test_a_test_that_is_not_run_comes_out_otherwise(self):
        got = PASSED.replace(b"test tests::deep_water_is_left ... ok\n", b"").replace(b"2 tests", b"1 test")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(got)),
                         (False, "1 of 2 tests comes out differently: tests::deep_water_is_left"))

    def test_a_test_that_fails_with_other_words(self):
        got = FAILED_HERE.replace(b"  left: 4", b"  left: 3")
        self.assertEqual(scorer.judge(self.want(FAILED, 101), ran(got, 101)),
                         (False, "a test that fails says something different"))

    def test_one_that_does_not_finish(self):
        self.assertEqual(scorer.judge(self.want(PASSED), ran(b"", timed_out=True)),
                         (False, "does not finish in %d seconds" % scorer.CLRUST_SECONDS))

    def test_one_that_is_stopped_before_its_tests_are_over(self):
        cut = b"\nrunning 2 tests\ntest tests::a_reef_is_found ... ok\n"
        self.assertEqual(scorer.judge(self.want(PASSED), ran(cut, 2, b"\nControl stack exhausted\n  more\n")),
                         (False, "stops before its tests are over: Control stack exhausted"))

    def test_one_that_is_stopped_and_says_nothing(self):
        cut = b"\nrunning 2 tests\ntest tests::a_reef_is_found ... ok\n"
        self.assertEqual(scorer.judge(self.want(PASSED), ran(cut, -9)),
                         (False, "stops before its tests are over"))

    def test_a_test_that_only_clrust_runs_comes_out_otherwise(self):
        got = PASSED.replace(b"test tests::deep_water_is_left ... ok\n",
                             b"test tests::deep_water_is_left ... ok\ntest tests::shoals ... ok\n")
        self.assertEqual(scorer.judge(self.want(PASSED), ran(got)),
                         (False, "1 of 3 tests comes out differently: tests::shoals"))

    def test_the_exit_status_has_to_be_the_same(self):
        self.assertEqual(scorer.judge(self.want(PASSED), ran(PASSED, 101)),
                         (False, "exits with 101, not 0"))


class Blocker(unittest.TestCase):
    """blocker(reason): what a failing file is listed under."""

    def test_what_the_library_lacks_is_named(self):
        self.assertEqual(scorer.blocker("error: cannot find type `BTreeMap` in this scope"),
                         ("Something missing from the standard library", "`BTreeMap`"))
        self.assertEqual(scorer.blocker("error: no method named `is_multiple_of` found for type `usize`"),
                         ("Something missing from the standard library", "`is_multiple_of`"))
        self.assertEqual(scorer.blocker("error: cannot find function `VecDeque::new` in this scope"),
                         ("Something missing from the standard library", "`VecDeque::new`"))

    def test_tests_that_come_out_otherwise_are_one_kind(self):
        self.assertEqual(scorer.blocker("1 of 2 tests comes out differently: tests::deep_water_is_left"),
                         ("A test comes out differently", None))
        self.assertEqual(scorer.blocker("3 of 9 tests come out differently: tests::a"),
                         ("A test comes out differently", None))

    def test_a_cast_is_named_by_what_it_is_from_and_to(self):
        self.assertEqual(scorer.blocker("error: cannot cast `&[_; 0]` as `&[&str]`"),
                         ("A cast that clrust does not make", "`&[_; 0]` as `&[&str]`"))

    def test_one_that_is_stopped_is_listed_with_what_stopped_it(self):
        self.assertEqual(scorer.blocker("stops before its tests are over: Control stack exhausted"),
                         ("Stops before its tests are over", "Control stack exhausted"))
        self.assertEqual(scorer.blocker("stops before its tests are over"),
                         ("Stops before its tests are over", None))

    def test_what_is_not_known_is_listed_in_its_own_words(self):
        self.assertEqual(scorer.blocker("error: something new under the sun"), ("something new under the sun", None))
        self.assertEqual(scorer.blocker("a test that fails says something different"),
                         ("a test that fails says something different", None))


class Written(unittest.TestCase):
    """write_outputs: the results, the history, the report, and the line in the README
    and in the guide."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = {name: getattr(scorer, name)
                      for name in ("RESULTS", "HISTORY", "REPORT", "README", "GUIDE")}
        for name in self.saved:
            setattr(scorer, name, os.path.join(self.tmp.name, name.lower()))
        with open(scorer.README, "w", encoding="utf-8") as f:
            f.write("Before. <!-- algorithms -->an old line<!-- /algorithms -->. After.\n")
        with open(scorer.GUIDE, "w", encoding="utf-8") as f:
            f.write("A page. <!-- algorithms -->an older line<!-- /algorithms -->, and the rest of it.\n")

    def tearDown(self):
        for name, value in self.saved.items():
            setattr(scorer, name, value)
        self.tmp.cleanup()

    def rows(self):
        return [(program("charts/soundings"), "pass", ""),
                (program("charts/wrecks"), "fail", "error: cannot find type `BTreeMap` in this scope"),
                (program("tides/neaps"), "pass", ""),
                (program("tides/springs"), "fail", "1 of 4 tests comes out differently: tests::at_the_full"),
                (program("tides/tables"), "skip", "rustc does not compile it on its own"),
                (program("lights"), "skip", "has no tests")]

    def how_many(self):
        return {"charts/soundings": 3, "charts/wrecks": 2, "tides/neaps": 5, "tides/springs": 4}

    def written(self, rows=None, note=""):
        headline, _ = scorer.write_outputs(rows or self.rows(), self.how_many(), "rustc 1.0.0 (abc 2026-01-01)", note)
        read = {}
        for name in self.saved:
            with open(getattr(scorer, name), encoding="utf-8") as f:
                read[name] = f.read()
        return headline, read

    def test_the_headline_counts_the_files_that_count(self):
        headline, _ = self.written()
        self.assertEqual(headline, "TheAlgorithms/Rust: the tests of 2 of 4 files run identically (50%)")

    def test_the_readme_gets_the_headline_between_its_marks_and_nothing_else_is_touched(self):
        headline, read = self.written()
        self.assertEqual(read["README"], "Before. <!-- algorithms -->%s<!-- /algorithms -->. After.\n" % headline)

    def test_the_guide_gets_the_headline_between_its_marks_too(self):
        headline, read = self.written()
        self.assertEqual(read["GUIDE"],
                         "A page. <!-- algorithms -->%s<!-- /algorithms -->, and the rest of it.\n" % headline)

    def test_a_guide_that_is_not_there_is_not_made(self):
        os.remove(scorer.GUIDE)
        scorer.write_outputs(self.rows(), self.how_many(), "rustc 1.0.0 (abc 2026-01-01)", "")
        self.assertFalse(os.path.exists(scorer.GUIDE))

    def test_the_results_have_a_line_for_each_file(self):
        results = self.written()[1]["RESULTS"]
        self.assertIn("charts/soundings\tpass\t\n", results)
        self.assertIn("charts/wrecks\tfail\terror: cannot find type `BTreeMap` in this scope\n", results)
        self.assertIn("tides/tables\tskip\trustc does not compile it on its own\n", results)
        self.assertTrue(results.startswith("# TheAlgorithms/Rust at %s, against rustc 1.0.0" % scorer.REPO_REV[:7]))

    def test_the_report_says_what_stops_the_rest(self):
        report = self.written()[1]["REPORT"]
        self.assertIn("| 1 | Something missing from the standard library: `BTreeMap` |", report)
        self.assertIn("| 1 | A test comes out differently |", report)

    def test_the_report_counts_by_directory(self):
        report = self.written()[1]["REPORT"]
        self.assertIn("| charts | 1 | 2 | 50% |", report)
        self.assertIn("| tides | 1 | 2 | 50% |", report)
        self.assertNotIn("| lights |", report)

    def test_the_report_says_how_many_tests_there_are(self):
        report = " ".join(self.written()[1]["REPORT"].split())
        self.assertIn("The 4 files have 14 tests between them", report)

    def test_the_report_says_what_was_left_out_and_why(self):
        report = self.written()[1]["REPORT"]
        self.assertIn("- 1: rustc does not compile it on its own", report)
        self.assertIn("- 1: has no tests", report)

    def test_the_history_gets_a_line_when_the_score_changes(self):
        self.written()
        with open(scorer.HISTORY, encoding="utf-8") as f:
            first = [line for line in f if not line.startswith("#")]
        self.written()
        with open(scorer.HISTORY, encoding="utf-8") as f:
            again = [line for line in f if not line.startswith("#")]
        better = [(p, "pass", "") if status == "fail" else (p, status, reason) for p, status, reason in self.rows()]
        self.written(better)
        with open(scorer.HISTORY, encoding="utf-8") as f:
            third = [line for line in f if not line.startswith("#")]
        self.assertEqual(len(first), 1)
        self.assertEqual(first[0].split("\t")[2:4], ["2", "4"])
        self.assertEqual(again, first)
        self.assertEqual(len(third), 2)
        self.assertEqual(third[1].split("\t")[2:4], ["4", "4"])

    def test_a_note_adds_a_line_whatever_the_score(self):
        self.written()
        _, read = self.written(note="Soundings taken again")
        lines = [line for line in read["HISTORY"].split("\n") if line and not line.startswith("#")]
        self.assertEqual(len(lines), 2)
        self.assertTrue(lines[1].endswith("\tSoundings taken again"))
        self.assertIn("Soundings taken again", read["REPORT"])


if __name__ == "__main__":
    unittest.main()
