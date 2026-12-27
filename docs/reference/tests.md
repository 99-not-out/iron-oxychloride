# A test is a function, run when it is asked for

A `#[test]` is compiled only when tests are asked for. It is then a function
like any other, which `clrust test`, `:test` at the prompt and `rust:test`
from Lisp run and report on as `cargo test` does.

```rust
fn knots(metres_per_second: f64) -> f64 {
    metres_per_second * 3600.0 / 1852.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_metre_a_second_is_nearly_two_knots() {
        assert!((knots(1.0) - 1.94).abs() < 0.01);
    }

    #[test]
    fn five_metres_a_second_is_ten_knots() {
        println!("reading the log");
        assert_eq!(knots(5.0) as u32, 10);
    }

    #[test]
    #[should_panic(expected = "too fast")]
    fn nothing_does_a_thousand() {
        assert!(knots(600.0) < 1000.0, "too fast for the log line");
    }

    #[test]
    #[ignore = "needs a calm day"]
    fn the_log_line_agrees() {
        unimplemented!()
    }

    #[test]
    fn slack_water_is_still() -> Result<(), String> {
        if knots(0.0) == 0.0 { Ok(()) } else { Err("drifting".to_string()) }
    }
}
```

```
$ bin/clrust test log.rs

running 5 tests
test tests::a_metre_a_second_is_nearly_two_knots ... ok
test tests::five_metres_a_second_is_ten_knots ... FAILED
test tests::nothing_does_a_thousand - should panic ... ok
test tests::slack_water_is_still ... ok
test tests::the_log_line_agrees ... ignored, needs a calm day

failures:

---- tests::five_metres_a_second_is_ten_knots stdout ----
reading the log

thread 'tests::five_metres_a_second_is_ten_knots' panicked:
assertion `left == right` failed
  left: 9
 right: 10


failures:
    tests::five_metres_a_second_is_ten_knots

test result: FAILED. 3 passed; 1 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

That is what the program that `rustc --test` builds prints, but for where the
panic was; and it exits with 101 as that does, or with 0 when nothing failed.
`clrust test log.rs still thousand` runs the tests that have one of those
words in their names, and the rest are counted as filtered out. `--exact`
takes the words for whole names, `--ignored` runs the ignored tests alone,
and `--include-ignored` runs them with the others.

`clrust test` compiles the file with `test` added to
[`rust:*cfg*`](cfg.md), which is what brings a
`#[cfg(test)]` module in, and a `#[test]` function is compiled only then. It
is an ordinary function. Compiling it also notes it among the tests of its
crate, and `main` is not called. From Lisp:

```lisp
(rust:test "log.rs")                             ; prints that report
;; => NIL, 3, 1, 1, 0     not all passed: 3 did, 1 failed, 1 was ignored, none were left out
(rust:run-tests :filters '("still" "thousand"))  ; the tests that are compiled already
;; => T, 2, 0, 0, 3
(tests::a-metre-a-second-is-nearly-two-knots)    ; => NIL: it returned, which is passing
(tests::five-metres-a-second-is-ten-knots)       ; a panic, and so the debugger
```

`rust:run-tests` runs the tests of a crate one after another, in the thread
that called it, and keeps back what each prints unless it fails. `:package`
says which crate, `:exact`, `:ignored` and `:include-ignored` are the
command's options, and `:stream` is where the report goes.

A piece that is compiled by itself is compiled with its tests. A `#[test] fn`
typed at the prompt is defined and noted, and `:test` runs what there is:
`:test still` those with `still` in their names, and `:test log.rs` compiles
a file as `clrust test` does and runs the tests in it. In Emacs `C-c C-c` on
a test compiles it, and `C-c M-t` compiles the buffer with its tests, runs
them, and shows the report in a buffer of its own. `clrust run`, `rust:load`
and `C-c C-k` leave the tests out, as `cargo build` does.

What rustc refuses of a test is refused here in the same words: a `#[test]`
on anything but a function that is no member of an impl or a trait; a test
that takes arguments, or has type parameters; one that is to panic and
returns something; and one that returns anything but `()` or a `Result` of
that (E0277). A `#[test]` inside a function is warned of and never run.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
