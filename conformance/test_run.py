#!/usr/bin/env python3
"""Checks of the scorer itself: how it decides that a program's order is not fixed, and how it
compares what such a program printed.

    conformance/test_run.py

Nothing here runs rustc or clrust, or needs the book.
"""

import base64
import importlib.util
import os
import shutil
import tempfile
import threading
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("conformance_run", os.path.join(HERE, "run.py"))
scorer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scorer)


def ran(stdout, code=0, stderr=b"", timed_out=False):
    return scorer.Ran(None if timed_out else code, stdout, stderr, timed_out)


class Percent(unittest.TestCase):
    """percent(n, m): what a score is out of a hundred, to the nearest one."""

    def test_nearest(self):
        self.assertEqual(scorer.percent(253, 257), "98%")
        self.assertEqual(scorer.percent(0, 0), "-")

    def test_all_is_all(self):
        self.assertEqual(scorer.percent(309, 310), "99%")
        self.assertEqual(scorer.percent(310, 310), "100%")


class Same(unittest.TestCase):
    """same(a, b, order): did two runs print the same, where ORDER says what may differ?"""

    def test_fixed_is_to_the_byte(self):
        self.assertTrue(scorer.same(b"ebb\nflow\n", b"ebb\nflow\n", "fixed"))
        self.assertFalse(scorer.same(b"ebb\nflow\n", b"flow\nebb\n", "fixed"))
        self.assertFalse(scorer.same(b"[1, 2]\n", b"[2, 1]\n", "fixed"))

    def test_lines_may_come_in_any_order(self):
        self.assertTrue(scorer.same(b"ebb\nflow\nneap\n", b"neap\nebb\nflow\n", "lines"))

    def test_lines_are_counted(self):
        self.assertFalse(scorer.same(b"ebb\nebb\nflow\n", b"ebb\nflow\nflow\n", "lines"))
        self.assertFalse(scorer.same(b"ebb\nflow\n", b"ebb\n", "lines"))
        self.assertFalse(scorer.same(b"ebb\nflow\n", b"ebb\nflow\nflow\n", "lines"))

    def test_lines_differ_by_what_they_say(self):
        self.assertFalse(scorer.same(b"ebb\nflow\n", b"ebb\nflood\n", "lines"))

    def test_the_last_newline_is_part_of_it(self):
        self.assertFalse(scorer.same(b"ebb\nflow\n", b"flow\nebb", "lines"))
        self.assertFalse(scorer.same(b"[1, 2]\n", b"[2, 1]", "items"))

    def test_the_items_of_a_list_stay_put_where_only_lines_may_move(self):
        self.assertFalse(scorer.same(b"[1, 2]\nebb\n", b"ebb\n[2, 1]\n", "lines"))

    def test_items_of_a_list_in_any_order(self):
        self.assertTrue(scorer.same(b"[Ok(0), Ok(1), Ok(2)]\n", b"[Ok(2), Ok(0), Ok(1)]\n", "items"))

    def test_items_of_a_set_and_of_a_map_in_any_order(self):
        self.assertTrue(scorer.same(b"A: {1, 2, 3}\n", b"A: {3, 1, 2}\n", "items"))
        self.assertTrue(scorer.same(b'{"ebb": 1, "flow": 2}\n', b'{"flow": 2, "ebb": 1}\n', "items"))

    def test_lines_move_as_well_where_items_may(self):
        self.assertTrue(scorer.same(b"ebb\n[1, 2]\n", b"[2, 1]\nebb\n", "items"))

    def test_items_are_counted_and_differ_by_what_they_say(self):
        self.assertFalse(scorer.same(b"[1, 1, 2]\n", b"[1, 2, 2]\n", "items"))
        self.assertFalse(scorer.same(b"[1, 2]\n", b"[1, 3]\n", "items"))
        self.assertFalse(scorer.same(b'{"ebb": 1, "flow": 2}\n', b'{"ebb": 2, "flow": 1}\n', "items"))

    def test_a_list_inside_a_map(self):
        self.assertTrue(scorer.same(b'{"a": [1, 2], "b": [3]}\n', b'{"b": [3], "a": [2, 1]}\n', "items"))
        self.assertFalse(scorer.same(b'{"a": [1, 2], "b": [3]}\n', b'{"a": [1, 3], "b": [2]}\n', "items"))

    def test_items_stay_in_their_own_list(self):
        self.assertFalse(scorer.same(b"[1, 2] [3, 4]\n", b"[1, 3] [2, 4]\n", "items"))

    def test_a_tuple_keeps_its_order(self):
        self.assertFalse(scorer.same(b"(1, 2)\n", b"(2, 1)\n", "items"))
        self.assertFalse(scorer.same(b"[(1, 2)]\n", b"[(2, 1)]\n", "items"))
        self.assertTrue(scorer.same(b"[(1, 2), (3, 4)]\n", b"[(3, 4), (1, 2)]\n", "items"))

    def test_a_tuple_is_one_item(self):
        self.assertFalse(scorer.same(b"[(1, 2), (3, 4)]\n", b"[(1, 4), (3, 2)]\n", "items"))

    def test_the_fields_of_a_struct_keep_their_order(self):
        self.assertFalse(scorer.same(b"Tide { high: 1, low: 2 }\n", b"Tide { low: 2, high: 1 }\n", "items"))
        self.assertTrue(scorer.same(b"[Tide { high: 1, low: 2 }, Tide { high: 3, low: 4 }]\n",
                                    b"[Tide { high: 3, low: 4 }, Tide { high: 1, low: 2 }]\n", "items"))
        self.assertFalse(scorer.same(b"Tide { a: 1, b: 2, c: 3, d: 4 }\n",
                                     b"Tide { a: 1, c: 3, b: 2, d: 4 }\n", "items"))

    def test_a_comma_in_a_string_parts_nothing(self):
        self.assertTrue(scorer.same(b'["ebb, flow", "neap"]\n', b'["neap", "ebb, flow"]\n', "items"))
        self.assertFalse(scorer.same(b'["ebb, flow", "neap"]\n', b'["flow, ebb", "neap"]\n', "items"))

    def test_a_bracket_in_a_string_opens_nothing(self):
        self.assertTrue(scorer.same(b'["]", "a", "["]\n', b'["[", "]", "a"]\n', "items"))
        self.assertFalse(scorer.same(b'"[1, 2]"\n', b'"[2, 1]"\n', "items"))

    def test_a_quote_inside_a_string(self):
        self.assertTrue(scorer.same(b'["say \\"a, b\\"", "c"]\n', b'["c", "say \\"a, b\\""]\n', "items"))
        self.assertTrue(scorer.same(b'["x\\", y", "z"]\n', b'["z", "x\\", y"]\n', "items"))

    def test_a_char_that_is_a_bracket_or_a_quote(self):
        self.assertTrue(scorer.same(b"['[', 'a', '\"']\n", b"['\"', '[', 'a']\n", "items"))

    def test_an_apostrophe_hides_no_list(self):
        self.assertTrue(scorer.same(b"Don't have [1, 2]\n", b"Don't have [2, 1]\n", "items"))

    def test_brackets_that_do_not_match_leave_the_line_as_it_is(self):
        self.assertFalse(scorer.same(b"[1, 2\n", b"[2, 1\n", "items"))
        self.assertFalse(scorer.same(b"1, 2]\n", b"2, 1]\n", "items"))
        self.assertFalse(scorer.same(b"[(1, 2])\n", b"[(2, 1])\n", "items"))
        self.assertFalse(scorer.same(b"[1, 2)\n", b"[2, 1)\n", "items"))

    def test_only_a_comma_and_a_space_part_two_items(self):
        self.assertFalse(scorer.same(b"[1,2]\n", b"[2,1]\n", "items"))
        self.assertFalse(scorer.same(b"[1,2]\n", b"[1, 2]\n", "items"))
        self.assertFalse(scorer.same(b"[1,2, 3]\n", b"[1,9, 3]\n", "items"))

    def test_a_comma_outside_any_list_parts_nothing(self):
        self.assertFalse(scorer.same(b"ebb, flow\n", b"flow, ebb\n", "items"))
        self.assertFalse(scorer.same(b"ebb, [1]\n", b"flow, [1]\n", "items"))
        self.assertTrue(scorer.same(b"ebb, flow [1, 2]\n", b"ebb, flow [2, 1]\n", "items"))


class OrderOf(unittest.TestCase):
    """order_of(outputs): the least that has to be let go for rustc's own runs to agree."""

    def test_the_same_each_time(self):
        self.assertEqual(scorer.order_of([b"ebb\nflow\n"] * 3), "fixed")

    def test_lines_in_another_order(self):
        self.assertEqual(scorer.order_of([b"ebb\nflow\n", b"ebb\nflow\n", b"flow\nebb\n"]), "lines")

    def test_items_in_another_order(self):
        self.assertEqual(scorer.order_of([b"{1, 2}\nebb\n", b"{2, 1}\nebb\n"]), "items")

    def test_something_else_each_time(self):
        self.assertIsNone(scorer.order_of([b"at 0x10\n", b"at 0x20\n"]))
        self.assertIsNone(scorer.order_of([b"ebb\n", b"ebb\n", b"ebb\nflow\n"]))


class Agreed(unittest.TestCase):
    """agreed(runs, threads): what rustc's runs of one program agree on."""

    def test_the_same_each_time_counts_as_it_is(self):
        result = scorer.agreed([ran(b"ebb\nflow\n")] * 3, False)
        self.assertTrue(result["counts"])
        self.assertEqual(result["order"], "fixed")
        self.assertEqual(result["exit"], 0)
        self.assertEqual(base64.b64decode(result["stdout"]), b"ebb\nflow\n")

    def test_another_order_counts_with_what_may_move(self):
        result = scorer.agreed([ran(b"ebb\nflow\n"), ran(b"flow\nebb\n")], False)
        self.assertTrue(result["counts"])
        self.assertEqual(result["order"], "lines")
        result = scorer.agreed([ran(b"[1, 2]\n"), ran(b"[2, 1]\n")], False)
        self.assertEqual(result["order"], "items")

    def test_something_else_each_time_does_not_count(self):
        result = scorer.agreed([ran(b"at 0x10\n"), ran(b"at 0x20\n")], False)
        self.assertEqual(result, {"counts": False, "why": "prints something different each time"})

    def test_another_exit_status_does_not_count(self):
        result = scorer.agreed([ran(b"ebb\n"), ran(b"ebb\n", code=1)], False)
        self.assertFalse(result["counts"])

    def test_one_that_does_not_finish_does_not_count(self):
        result = scorer.agreed([ran(b"ebb\n"), ran(b"", timed_out=True)], False)
        self.assertEqual(result, {"counts": False,
                                  "why": "does not finish in %d seconds" % scorer.RUN_SECONDS})

    def test_threads_alike_each_time_are_alike_by_luck(self):
        result = scorer.agreed([ran(b"[Ok(0), Ok(1)]\nebb\n")] * 3, True)
        self.assertTrue(result["counts"])
        self.assertEqual(result["order"], "items")

    def test_threads_that_print_something_else_each_time_do_not_count(self):
        result = scorer.agreed([ran(b"at 0x10\n"), ran(b"at 0x20\n")], True)
        self.assertFalse(result["counts"])

    def test_a_panic_has_to_be_the_same(self):
        said = b"thread 'main' panicked at main.rs:2:5:\nno tide\nnote: run with `RUST_BACKTRACE=1`\n"
        result = scorer.agreed([ran(b"", 101, said)] * 2, False)
        self.assertEqual(result["panic"], ["no tide"])
        other = said.replace(b"no tide", b"no moon")
        self.assertFalse(scorer.agreed([ran(b"", 101, said), ran(b"", 101, other)], False)["counts"])

    def test_panics_of_threads_in_any_order(self):
        one = b"thread '<unnamed>' panicked at main.rs:2:5:\nno tide\n"
        two = b"thread '<unnamed>' panicked at main.rs:2:5:\nno moon\n"
        result = scorer.agreed([ran(b"", 101, one + two), ran(b"", 101, two + one)], True)
        self.assertTrue(result["counts"])
        self.assertEqual(sorted(result["panic"]), ["no moon", "no tide"])
        self.assertFalse(scorer.agreed([ran(b"", 101, one + two), ran(b"", 101, two + one)], False)["counts"])


class Run(unittest.TestCase):
    """A program that was written a moment ago is started, whoever has it open."""

    def test_a_program_that_is_still_open_for_writing(self):
        with tempfile.TemporaryDirectory() as place:
            program = os.path.join(place, "program")
            shutil.copy(shutil.which("true"), program)
            # (as a process has it that another thread started while it was being written)
            written = open(program, "ab")
            threading.Timer(0.2, written.close).start()
            self.assertEqual(0, scorer.run([program], place, 20).code)


class Expected(unittest.TestCase):
    """expected(program, rustc_version): what is made of a program, from the runs of what rustc
    compiled. Here nothing is compiled, and each run gives the next of self.outputs."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = {name: getattr(scorer, name) for name in ("WORK", "compiled", "run")}
        self.outputs, self.asked = [], 0
        self.started = []   # (the file that was run, the directory it ran in, what was in the file)

        def stand_in(code, edition, tmp):
            with open(os.path.join(tmp, "program"), "wb") as f:
                f.write(b"what rustc made")
            os.chmod(os.path.join(tmp, "program"), 0o755)
            return code

        def next_run(argv, cwd, seconds):
            self.asked += 1
            with open(argv[0], "rb") as f:
                self.started.append((argv[0], cwd, f.read(), os.access(argv[0], os.X_OK)))
            if self.outputs == "its own place":
                return ran(argv[0].encode() + b"\n")
            if self.outputs == "its own name":
                return ran(os.path.basename(argv[0]).encode() + b"\n")
            return self.outputs[min(self.asked, len(self.outputs)) - 1]

        scorer.WORK = self.tmp.name
        scorer.compiled = stand_in
        scorer.run = next_run

    def tearDown(self):
        for name, value in self.saved.items():
            setattr(scorer, name, value)
        self.tmp.cleanup()

    def expected(self, code="fn main() { tide(); }"):
        return scorer.expected(scorer.Program("made/up#1", "2021", code), "rustc 1.0.0")

    def test_a_program_is_run_as_often_as_it_says(self):
        self.outputs = [ran(b"ebb\nflow\n")]
        result = self.expected()
        self.assertEqual(self.asked, scorer.RUNS)
        self.assertGreaterEqual(scorer.RUNS, 8)
        self.assertEqual(result["order"], "fixed")
        self.assertEqual(result["code"], "fn main() { tide(); }")
        self.assertFalse(result["repaired"])

    def test_the_last_run_counts_as_the_first_does(self):
        self.outputs = [ran(b"ebb\nflow\n")] * (scorer.RUNS - 1) + [ran(b"flow\nebb\n")]
        self.assertEqual(self.expected()["order"], "lines")

    def test_one_that_does_not_finish_is_run_no_more(self):
        self.outputs = [ran(b"ebb\n"), ran(b"", timed_out=True), ran(b"ebb\n")]
        result = self.expected()
        self.assertEqual(self.asked, 2)
        self.assertFalse(result["counts"])
        self.assertIn("does not finish", result["why"])

    def test_one_that_starts_threads_has_no_one_order(self):
        self.outputs = [ran(b"[1, 2]\n")]
        result = self.expected("fn main() { thread::spawn(tide); }")
        self.assertTrue(result["counts"])
        self.assertEqual(result["order"], "items")
        self.assertEqual(self.asked, scorer.RUNS)

    def test_what_was_made_of_a_program_is_remembered(self):
        self.outputs = [ran(b"ebb\n")]
        first = self.expected()
        asked = self.asked
        self.assertEqual(self.expected(), first)
        self.assertEqual(self.asked, asked)

    def test_one_that_prints_something_else_each_time_does_not_count(self):
        self.outputs = [ran(b"at 0x10\n"), ran(b"at 0x20\n")]
        self.assertEqual(self.expected(), {"counts": False, "why": "prints something different each time"})

    def test_a_program_is_run_from_more_than_one_place_under_more_than_one_name(self):
        self.outputs = [ran(b"ebb\n")]
        self.assertTrue(self.expected()["counts"])
        files = [file for file, _, _, _ in self.started]
        self.assertGreaterEqual(len({os.path.dirname(file) for file in files}), 2)
        self.assertGreaterEqual(len({os.path.basename(file) for file in files}), 2)
        # (and it is what rustc made each time, there to be run)
        self.assertEqual({(made, runnable) for _, _, made, runnable in self.started},
                         {(b"what rustc made", True)})

    def test_each_run_has_a_directory_of_its_own_with_nothing_in_it(self):
        seen = []
        run = scorer.run

        def looking(argv, cwd, seconds):
            seen.append((cwd, os.listdir(cwd)))
            return run(argv, cwd, seconds)

        scorer.run = looking
        self.outputs = [ran(b"ebb\n")]
        self.expected()
        self.assertEqual(len({cwd for cwd, _ in seen}), scorer.RUNS)
        self.assertEqual([found for _, found in seen], [[]] * scorer.RUNS)

    def test_one_that_prints_where_it_is_itself_does_not_count(self):
        self.outputs = "its own place"
        self.assertEqual(self.expected(), {"counts": False, "why": "prints something different each time"})

    def test_one_that_prints_its_own_name_does_not_count(self):
        self.outputs = "its own name"
        self.assertEqual(self.expected(), {"counts": False, "why": "prints something different each time"})


class Judge(unittest.TestCase):
    """judge(want, got): does what clrust did pass?"""

    def want(self, stdout, order, code=0, panic=()):
        return {"counts": True, "order": order, "exit": code, "panic": list(panic),
                "stdout": base64.b64encode(stdout).decode()}

    def test_fixed_passes_only_to_the_byte(self):
        self.assertEqual(scorer.judge(self.want(b"ebb\nflow\n", "fixed"), ran(b"ebb\nflow\n")), (True, ""))
        self.assertEqual(scorer.judge(self.want(b"ebb\nflow\n", "fixed"), ran(b"flow\nebb\n")),
                         (False, "prints something different"))

    def test_what_was_remembered_before_orders_were_is_fixed(self):
        want = self.want(b"ebb\nflow\n", "fixed")
        del want["order"]
        self.assertEqual(scorer.judge(want, ran(b"ebb\nflow\n")), (True, ""))
        self.assertFalse(scorer.judge(want, ran(b"flow\nebb\n"))[0])

    def test_any_order_passes_where_the_order_is_not_fixed(self):
        self.assertEqual(scorer.judge(self.want(b"ebb\nflow\n", "lines"), ran(b"flow\nebb\n")), (True, ""))
        self.assertEqual(scorer.judge(self.want(b"[1, 2]\n", "items"), ran(b"[2, 1]\n")), (True, ""))

    def test_another_line_fails_whatever_the_order(self):
        self.assertEqual(scorer.judge(self.want(b"ebb\nflow\n", "lines"), ran(b"flow\nflood\n")),
                         (False, "prints something different"))

    def test_the_exit_status_has_to_be_the_same(self):
        passed, reason = scorer.judge(self.want(b"ebb\n", "lines"), ran(b"ebb\n", code=1))
        self.assertFalse(passed)

    def test_a_panic_has_to_say_the_same(self):
        want = self.want(b"", "lines", code=101, panic=["no tide"])
        self.assertEqual(scorer.judge(want, ran(b"", 101, b"thread 'main' panicked at x:\nno tide\n")), (True, ""))
        self.assertEqual(scorer.judge(want, ran(b"", 101, b"thread 'main' panicked at x:\nno moon\n")),
                         (False, "panics with a different message"))


class Shown(unittest.TestCase):
    """shown(stdout, order): the lines of a run, as they are set against another run's."""

    def test_fixed_is_shown_as_it_was_printed(self):
        self.assertEqual(scorer.shown(b"flow\nebb\n", "fixed"), ["flow", "ebb", ""])

    def test_what_may_move_is_shown_in_one_order(self):
        self.assertEqual(scorer.shown(b"flow\nebb\n", "lines"), scorer.shown(b"ebb\nflow\n", "lines"))
        self.assertEqual(scorer.shown(b"[2, 1]\nebb\n", "items"), scorer.shown(b"ebb\n[1, 2]\n", "items"))
        self.assertNotEqual(scorer.shown(b"[2, 1]\n", "lines"), scorer.shown(b"[1, 2]\n", "lines"))


class Scored(unittest.TestCase):
    """scored(program, rustc_version): one line of the results. Here nothing is compiled or
    run: what rustc made of the program, and what clrust did with it, are given."""

    def setUp(self):
        self.saved = {name: getattr(scorer, name) for name in ("expected", "try_clrust")}
        self.program = scorer.Program("made/up#1", "2021", "fn main() {}")

    def tearDown(self):
        for name, value in self.saved.items():
            setattr(scorer, name, value)

    def scored(self, want, passed=True, reason=""):
        scorer.expected = lambda program, version: want
        scorer.try_clrust = lambda program, want: (passed, reason, ran(b""))
        return scorer.scored(self.program, "rustc 1.0.0")[:3]

    def test_one_that_does_not_count_is_left_out_with_why(self):
        self.assertEqual(self.scored({"counts": False, "why": "rustc does not compile it"}),
                         (self.program, "skip", "rustc does not compile it"))

    def test_a_pass_in_another_order_is_marked(self):
        self.assertEqual(self.scored({"counts": True, "order": "lines"}),
                         (self.program, "pass", "its lines in any order"))
        self.assertEqual(self.scored({"counts": True, "order": "fixed"}), (self.program, "pass", ""))

    def test_a_failure_says_why(self):
        self.assertEqual(self.scored({"counts": True, "order": "lines"}, False, "prints something different"),
                         (self.program, "fail", "prints something different"))


class Unordered(unittest.TestCase):
    """unordered(done): the ids of the programs that count and do not print in one order."""

    def test_those_that_count_and_have_no_one_order(self):
        def line(ident, status, want):
            return scorer.Program(ident, "2021", "fn main() {}"), status, "", None, want
        done = [line("a#1", "pass", {"counts": True, "order": "fixed"}),
                line("b#1", "pass", {"counts": True, "order": "lines"}),
                line("c#1", "fail", {"counts": True, "order": "items"}),
                line("d#1", "pass", {"counts": True}),
                line("e#1", "skip", {"counts": False, "why": "rustc does not compile it"})]
        self.assertEqual(scorer.unordered(done), {"b#1", "c#1"})


class Verdict(unittest.TestCase):
    """verdict(want, passed, reason): what is written of a program that counts."""

    def test_a_pass_to_the_byte_needs_no_word(self):
        self.assertEqual(scorer.verdict({"order": "fixed"}, True, ""), ("pass", ""))
        self.assertEqual(scorer.verdict({}, True, ""), ("pass", ""))

    def test_a_pass_in_another_order_says_what_may_differ(self):
        self.assertEqual(scorer.verdict({"order": "lines"}, True, ""), ("pass", "its lines in any order"))
        status, note = scorer.verdict({"order": "items"}, True, "")
        self.assertEqual(status, "pass")
        self.assertIn("items of a list", note)

    def test_a_failure_keeps_its_reason(self):
        self.assertEqual(scorer.verdict({"order": "lines"}, False, "prints something different"),
                         ("fail", "prints something different"))


class Report(unittest.TestCase):
    """write_outputs: what the report and the results say of programs with no one order."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = {name: getattr(scorer, name)
                      for name in ("RESULTS", "HISTORY", "REPORT", "README", "GUIDE")}
        for name in self.saved:
            setattr(scorer, name, os.path.join(self.tmp.name, name.lower()))

    def tearDown(self):
        for name, value in self.saved.items():
            setattr(scorer, name, value)
        self.tmp.cleanup()

    def test_the_headline_goes_between_the_marks_of_the_readme_and_of_the_guide(self):
        marked = "Before. <!-- conformance -->%s<!-- /conformance -->. After.\n"
        for path in (scorer.README, scorer.GUIDE):
            with open(path, "w", encoding="utf-8") as f:
                f.write(marked % "an old line")
        headline, _ = scorer.write_outputs(self.rows(), set(), 0, "rustc 1.0.0 (abc 2026-01-01)", "", "", ())
        self.assertEqual(headline, "Rust by Example: 2 of 4 programs run identically (50%)")
        for path in (scorer.README, scorer.GUIDE):
            with open(path, encoding="utf-8") as f:
                self.assertEqual(f.read(), marked % headline)

    def test_a_page_that_is_not_there_is_not_made(self):
        with open(scorer.README, "w", encoding="utf-8") as f:
            f.write("<!-- conformance --><!-- /conformance -->\n")
        self.written(self.rows())
        self.assertFalse(os.path.exists(scorer.GUIDE))

    def test_a_page_with_no_marks_is_left_as_it_is(self):
        with open(scorer.GUIDE, "w", encoding="utf-8") as f:
            f.write("Nothing here is the scorer's.\n")
        self.written(self.rows())
        with open(scorer.GUIDE, encoding="utf-8") as f:
            self.assertEqual(f.read(), "Nothing here is the scorer's.\n")

    def written(self, rows, free=()):
        scorer.write_outputs(rows, set(), 0, "rustc 1.0.0 (abc 2026-01-01)", "", "", free)
        with open(scorer.REPORT, encoding="utf-8") as f:
            report = " ".join(f.read().split())
        with open(scorer.RESULTS, encoding="utf-8") as f:
            results = f.read()
        return report, results

    def rows(self):
        return [(scorer.Program("hello#1", "2021", "fn main() {}"), "pass", ""),
                (scorer.Program("std/hash#1", "2021", "fn main() { /* a map */ }"), "pass",
                 "its lines in any order"),
                (scorer.Program("std_misc/threads#1", "2021", "fn main() { thread::spawn(f); }"), "fail",
                 "error: cannot find function `thread::spawn` in this scope"),
                (scorer.Program("std_misc/channels#1", "2021", "fn main() { thread::spawn(f); }"), "fail",
                 "error: cannot find function `mpsc::channel` in this scope")]

    def test_the_report_counts_those_with_no_one_order(self):
        report, _ = self.written(self.rows(), {"std/hash#1", "std_misc/threads#1", "std_misc/channels#1"})
        self.assertIn("3 of the 4 do not print in one order: 2 start threads and 1 printed in another "
                      "order from one of rustc's runs to the next.", report)
        self.assertIn("1 of them passes.", report)

    def test_one_that_starts_threads_is_said_so(self):
        rows = self.rows()[:3]
        report, _ = self.written(rows, {"std_misc/threads#1"})
        self.assertIn("1 of the 3 does not print in one order: it starts threads.", report)
        self.assertIn("It does not pass.", report)

    def test_how_many_of_them_pass(self):
        free = {"std/hash#1", "std_misc/threads#1", "std_misc/channels#1"}
        rows = self.rows()
        failing = [(program, "fail", "prints something different") if program.id in free
                   else (program, status, reason) for program, status, reason in rows]
        self.assertIn("None of them passes.", self.written(failing, free)[0])
        passing = [(program, "pass", "") for program, _, _ in rows]
        self.assertIn("All of them pass.", self.written(passing, free)[0])
        two = [(program, "fail" if program.id == "std_misc/channels#1" else "pass", "")
               for program, _, _ in rows]
        self.assertIn("2 of them pass.", self.written(two, free)[0])
        self.assertIn("It passes.", self.written(rows[:2], {"std/hash#1"})[0])
        self.assertIn("1 of the 2 does not print in one order: it printed in another order from one "
                      "of rustc's runs to the next.", self.written(rows[:2], {"std/hash#1"})[0])
        report = self.written(rows[:3], {"std/hash#1", "std_misc/threads#1"})[0]
        self.assertIn("2 of the 3 do not print in one order: 1 starts threads and 1 printed in", report)

    def test_the_report_keeps_to_its_width(self):
        free = {"std/hash#1", "std_misc/threads#1", "std_misc/channels#1"}
        scorer.write_outputs(self.rows(), set(), 0, "rustc 1.0.0 (abc 2026-01-01)", "", "", free)
        with open(scorer.REPORT, encoding="utf-8") as f:
            lines = f.read().split("\n")
        start = next(n for n, line in enumerate(lines) if "do not print in one order" in line)
        paragraph = lines[start:lines.index("", start)]
        self.assertGreater(len(paragraph), 2)
        self.assertLessEqual(max(len(line) for line in paragraph), 100)

    def test_the_report_says_nothing_of_them_where_there_are_none(self):
        report, _ = self.written(self.rows()[:1])
        self.assertNotIn("in one order", report)

    def test_the_report_says_how_often_rustc_runs_a_program(self):
        report, _ = self.written(self.rows()[:1])
        self.assertIn("prints the same thing each of %d times, or the same things in another order"
                      % scorer.RUNS, report)

    def test_the_results_say_how_a_program_passed(self):
        _, results = self.written(self.rows(), {"std/hash#1", "std_misc/threads#1", "std_misc/channels#1"})
        self.assertIn("std/hash#1\tpass\tits lines in any order\n", results)
        self.assertIn("hello#1\tpass\t\n", results)
        self.assertIn("in any order where it says so", results.split("\n")[1])


if __name__ == "__main__":
    unittest.main()
