#!/bin/sh
# The test suite.
#
#   tests/run.sh            run everything
#   tests/run.sh --rustc    first regenerate the .expected files with rustc
#   tests/run.sh NAME       run one of the Rust programs (tests/NAME.rs, tests/files/NAME.rs,
#                           examples/NAME.rs, tests/refuse/NAME.rs or tests/unit/NAME.rs),
#                           or the packages of tests/crates/NAME
#
# 1. Every tests/*.rs, and examples/demo.rs, solids.rs, ring.rs, crew.rs and hold.rs,
#    is run through clrust and compared with what the same program prints when
#    real Rust compiles it. A .expected
#    file is rustc's stdout plus a line "exit: N"; a .panic file is the message
#    rustc's program panicked with, which ours has to match as well. A .args file
#    holds the arguments the program is run with, one to a line, and a .stdin
#    file what it reads from standard input. A program whose first line is
#    `// edition:2015` is compiled as that edition of Rust. Each program runs
#    in an empty directory of its own, so the files it makes are its alone.
#    The .expected files are from macOS. Where rustc's program prints something
#    else on another system, as the number of an error, what it prints there is
#    in NAME.linux.expected, and --rustc writes that file when it is run there.
# 2. Every tests/refuse/*.rs is a program that Rust will not compile. Its .expected
#    file has a line for each error rustc reports: the error's code, the line and
#    column of the program it points at, and what it says. clrust has to refuse
#    the program with the same errors, at the same places: when it is asked to
#    expand it, and again when it is asked to run it. Where there is a .said
#    file as well, it has every word that clrust is to print of them: the notes
#    under each error are clrust's own, and rustc has no say in them.
# 3. Every tests/unit/*.rs is a program with tests in it: functions marked #[test].
#    `clrust test` has to say of them what the program says that `rustc --test`
#    makes of it, run with --test-threads=1: which pass and which fail, what the
#    failed ones printed, and the same exit status. A .args file has a line for
#    each time the tests are run, with what the test runner is given that time:
#    names to look for, --ignored and the like. Two things are not compared:
#    how long it took, and where a panic was, which clrust does not say.
#    Every tests/unit/refuse/*.rs is one that `rustc --test` will not build:
#    `clrust test` has to refuse it with the same errors.
#    Every directory tests/crates/NAME holds packages of cargo's, and
#    tests/crates/NAME.in what is asked of them, a line for each time:
#      run DIR [OPTION...] [-- ARGUMENT...]    the program of the package in DIR
#      test DIR [OPTION...] [-- ARGUMENT...]   its tests, and those of its `tests`
#      check DIR [OPTION...]                   the errors in it, as of tests/refuse
#      tree DIR [OPTION...]                    the crates that it needs, the version
#                                              of each and its features
#    The options are cargo's, and it is cargo that says what the answer is.
#    Both work on a copy, since cargo writes a Cargo.lock beside a manifest.
#    tests/kept.sh then checks what clrust keeps of such a package between runs:
#    when the crates that it needs are compiled again, and when they are not.
#    tests/kept_by_path.sh does the same for those that it has by their path.
# 4. tests/interop.lisp checks what rustc cannot: calls between Lisp and Rust,
#    restarts, macros, redefinition. tests/contract.lisp finds what compiled
#    code uses of the runtime, in the Lisp of the programs here (those of
#    tests/unit with their tests as well), and tests/runtime-alone.lisp loads
#    the runtime with no compiler: that has to go without a warning, and all
#    that compiled code uses has to be there. tests/nodes.lisp goes through
#    the syntax tree of the programs here, as each is read and again as the
#    compiler leaves it: each node has to be of a kind that
#    src/syntax/nodes.lisp declares, with the fields that it is declared
#    with, and each kind that is declared has to be made by one of the
#    programs. It also holds docs/reference/syntax-tree.md to what the
#    declarations give. tests/impls.lisp asks the compiler which of the
#    library's types implement which of its traits, and compares with what
#    rustc says of each pair, which tests/impls.expected holds
#    (tests/impls.py writes that file, and needs rustc; the check does not).
#    It then compiles a use of every impl that a program uses by writing
#    something, and has every type that is not Copy moved. Before any of
#    that it looks at what reading the library's declarations has left in
#    the compiler, which every start of it would carry. It takes half a
#    minute, and goes on beside the programs. tests/std_paths.lisp asks the
#    compiler of every path that the library's own modules give a program:
#    whether a `use` of it names anything, by each of `std`, `core` and
#    `alloc` and by the name alone, and compares with what rustc says, which
#    tests/std_paths.expected holds (tests/std_paths.py writes that file, and needs
#    rustc; the check does not). tests/std_sigs.lisp makes a line of Rust of
#    every function that the library declares, which compiles only if Rust's
#    library has that function taking and giving those types under those
#    bounds, and of each bound a line without it, which must not compile; and
#    compares what the declarations need with what rustc says of each line,
#    which tests/std_sigs.expected holds (tests/std_sigs.py writes that file,
#    and needs rustc; the check does not).
# 5. tests/repl.in is fed to the rust> prompt and compared with tests/repl.expected.
#    tests/cli.in has command lines, one to a line. Each is run in a directory
#    that holds an empty directory, `berth`, a program in a directory whose
#    name Lisp would take for a pattern, `[aft]`, and a program whose names
#    meet Lisp's and each other, `ebb.rs`; the first line that it prints and
#    its exit status are compared with tests/cli.expected.
# 6. tests/compiled.lisp, Rust inside a Lisp file, is compiled to a fasl in one
#    Lisp and loaded into another, which runs the checks at the end of the file:
#    among them, that what the fasl defines has the names there that it had
#    where the fasl was made.
# 7. tests/executables.sh builds some of the programs into executables, a program
#    or two for each part of the runtime, and runs those as the programs are run
#    above: there is no compiler in them, so what the runtime still asked of it
#    would be missed there and nowhere else. They go on beside the programs.
#    By itself, tests/executables.sh all does it with every one of them.
# 8. conformance/test_run.py checks the scorer of conformance/run.py: how it tells
#    that a program prints in no one order, and how it compares what such a
#    program printed. It needs python3, as the scorer does, and is left out
#    where there is none. conformance/test_algorithms.py does the same for the
#    scorer of conformance/algorithms.py: what it takes for a file's tests,
#    and how it reads what a test run reported. And conformance/test_crates.py
#    for the scorer of conformance/crates.py: which file of a crate it will
#    unpack, and what it reads in a manifest.
# 9. tests/docs.py follows every link between the project's pages (README.md,
#    AGENTS.md, docs/, conformance/): each has to lead to a file that is there,
#    and to a heading of it where it names one. tests/test_docs.py checks that
#    script first. Both need python3 as well.
# 10. tests/terminal.py gives two programs that start others a terminal, which
#    nothing else here has: what shares one has to be able to read from it, and
#    a program in the background is not to be stopped. It needs python3.
#
# Nothing is waited for without end. A program has two minutes, and each of the
# other checks ten; what is not over by then is stopped, with all that it
# started, and has failed. CLRUST_TEST_SECONDS is how long a program gets, if
# not 120, and 0 is for as long as it takes. This needs perl: where there is
# none, nothing is timed.
#
# The Emacs side has its own script, tests/emacs.sh.

here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="${TMPDIR:-/tmp}/clrust-tests.$$"
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0

seconds="${CLRUST_TEST_SECONDS:-120}"
case "$seconds" in ''|*[!0-9]*) seconds=120 ;; esac
command -v perl > /dev/null 2>&1 || seconds=0

# limited MARK SECONDS COMMAND...: run the command, with what it reads and writes as they
# are here. If it is not over in so many seconds it is stopped, and whatever it started
# with it, and the file MARK is made to say so.
limited() {
  mark="$1"; allowed="$2"; shift 2
  if [ "$allowed" -gt 0 ]; then
    perl -e '
      my ($mark, $allowed) = (shift, shift);
      my $pid = fork();
      defined $pid or die "limited: $!\n";
      if ($pid == 0) { setpgrp(0, 0); exec { $ARGV[0] } @ARGV; exit 127; }
      # (the command is a group of its own, so that all of it can be stopped at once;
      # and so what would have stopped it from the keyboard has to be passed on)
      $SIG{INT} = $SIG{TERM} = $SIG{HUP} = sub { kill "KILL", -$pid; exit 130; };
      $SIG{ALRM} = sub { open(my $late, ">", $mark); close $late; kill "KILL", -$pid; };
      alarm $allowed;
      waitpid($pid, 0);
      alarm 0;
      exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);
    ' "$mark" "$allowed" "$@"
  else
    "$@"
  fi
}

# expected_of NAME: the file that says what the program NAME prints on this system
system="$(uname -s | tr '[:upper:]' '[:lower:]')"
expected_of() {
  if [ -f "$here/tests/$1.$system.expected" ]; then echo "$here/tests/$1.$system.expected"
  else echo "$here/tests/$1.expected"; fi
}

# expects NAME FILE: FILE is what rustc's program NAME prints on this system
expects() {
  if [ "$system" = darwin ] || [ ! -f "$here/tests/$1.expected" ]; then cp "$2" "$here/tests/$1.expected"
  elif cmp -s "$2" "$here/tests/$1.expected"; then rm -f "$here/tests/$1.$system.expected"
  else cp "$2" "$here/tests/$1.$system.expected"; fi
}

# every line of Rust's panic message must appear in ours
same_panic() {
  while IFS= read -r line; do
    grep -qxF -- "$line" "$2" || return 1
  done < "$1"
}

# the errors in what a compiler printed, one to a line: "E0382 12:20 borrow of moved value: `x`"
verdicts() {
  awk '/^error(\[E[0-9]+\])?: / {
         code = "E----"
         if (match($0, /\[E[0-9]+\]/)) code = substr($0, RSTART + 1, RLENGTH - 2)
         sub(/^error(\[E[0-9]+\])?: /, ""); said = $0; open = 1; next
       }
       /^ *--> / && open { n = split($NF, part, ":"); print code, part[n - 1] ":" part[n], said; open = 0 }' "$1" |
    LC_ALL=C sort -t: -k1.7,1n -k2,2n -k1,1
}

# what a test runner printed, as it is compared: without how long it took, without
# where a panic was (and which of the machine's threads it was in), and without what
# rustc's says of backtraces after the first panic
test_report() {
  sed -e "s/^thread '\(.*\)' ([0-9]*) panicked at .*:\$/thread '\1' panicked:/" \
      -e 's/finished in [0-9.]*s$/finished in no time/' \
      -e '/^note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace$/d' "$1"
}

# unit_runs NAME DIR COMMAND...: run the command in DIR once for each line of
# tests/unit/NAME.args (once, with nothing, if there is no such file), with that line's
# words after it. What it printed each time is written out as TEST_REPORT has it, under
# the line it was given and over its exit status.
unit_runs() {
  unit="$1"; dir="$2"; shift 2
  if [ -f "$here/tests/unit/$unit.args" ]; then
    cat "$here/tests/unit/$unit.args"
  else
    echo
  fi > "$tmp/$unit.lines"
  while IFS= read -r line <&3; do
    echo "\$ test $line"
    # (the words of the line are the runner's arguments: none has a space in it)
    (cd "$dir" && limited "$tmp/$unit.late" "$seconds" "$@" $line) > "$tmp/$unit.raw" 2> /dev/null < /dev/null
    status=$?
    test_report "$tmp/$unit.raw"
    echo "exit: $status"
  done 3< "$tmp/$unit.lines"
}

# crate_runs NAME cargo|clrust: do what each line of tests/crates/NAME.in asks, with the
# one or the other, and write out what came of each, under the line and over its exit
# status
crate_runs() {
  package="$1"; by="$2"
  cp -R "$here/tests/crates/$package" "$tmp/$package.$by"
  while IFS= read -r line <&3; do
    echo "\$ $line"
    # (no word of a line has a space in it)
    set -- $line
    what="$1"; dir="$tmp/$package.$by/$2"; shift 2
    options=
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do options="$options $1"; shift; done
    [ $# -gt 0 ] && shift
    if [ "$by" = cargo ]; then
      case "$what" in
        run) set -- cargo run --offline --quiet $options -- "$@" ;;
        test) case "$options" in
                *" --lib"*|*" --bin"*|*" --test"*) ;;
                *) options="$options --tests" ;;
              esac
              set -- cargo test --offline $options -- --test-threads=1 "$@" ;;
        check) set -- cargo check --offline --quiet $options ;;
        tree) set -- cargo tree --offline -e normal --prefix none --no-dedupe -f '{p}|{f}' $options ;;
      esac
    else
      case "$what" in
        run) set -- "$here/bin/clrust" run $options . "$@" ;;
        test) set -- "$here/bin/clrust" test .. $options "$@" ;;
        check) set -- "$here/bin/clrust" run . $options ;;
        tree) set -- "${SBCL:-sbcl}" --noinform --non-interactive --load "$here/tests/crates.lisp" ;;
      esac
    fi
    # (tests are started from a directory further down, and are to run in the package's)
    [ "$what" = test ] && dir="$dir/src"
    (cd "$dir" && CARGO_TARGET_DIR="$tmp/target" CLRUST_TREE=".$options" RUSTFLAGS="-A warnings" \
       limited "$tmp/$package.late" "$seconds" "$@") > "$tmp/$package.raw" 2> "$tmp/$package.err" < /dev/null
    status=$?
    case "$what" in
      test) test_report "$tmp/$package.raw" ;;
      check) verdicts "$tmp/$package.err" ;;
      # (where a package is, which is said of those that have a path, is not the question)
      tree) sed -e 's/ (.*)|/|/' "$tmp/$package.raw" | sort -u ;;
      *) cat "$tmp/$package.raw" ;;
    esac
    # (cargo leaves with 101 for an error of the compiler's, and clrust with 1)
    [ "$what" = check ] || echo "exit: $status"
    if [ "$by" = clrust ] && [ "$what" != check ]; then cat "$tmp/$package.err" >> "$tmp/$package.errs"; fi
  done 3< "$here/tests/crates/$package.in"
}

regenerate=
if [ "$1" = "--rustc" ]; then regenerate=1; shift; fi

only="$1"
refused=
units=
unit_refused=
crates=
if [ -n "$only" ]; then
  sources="$here/tests/$only.rs"
  [ -f "$sources" ] || sources="$here/tests/files/$only.rs"
  [ -f "$sources" ] || sources="$here/examples/$only.rs"
  if [ ! -f "$sources" ] && [ -f "$here/tests/refuse/$only.rs" ]; then
    sources=; refused="$here/tests/refuse/$only.rs"
  fi
  if [ ! -f "$sources" ] && [ -z "$refused" ] && [ -f "$here/tests/unit/$only.rs" ]; then
    sources=; units="$here/tests/unit/$only.rs"
  fi
  if [ ! -f "$sources" ] && [ -z "$refused$units" ] && [ -f "$here/tests/unit/refuse/$only.rs" ]; then
    sources=; unit_refused="$here/tests/unit/refuse/$only.rs"
  fi
  if [ ! -f "$sources" ] && [ -z "$refused$units$unit_refused" ] && [ -f "$here/tests/crates/$only.in" ]; then
    sources=; crates="$here/tests/crates/$only.in"
  fi
else
  sources="$(ls "$here"/tests/*.rs) $(ls "$here"/tests/files/*.rs) $here/examples/demo.rs $here/examples/solids.rs $here/examples/ring.rs $here/examples/crew.rs $here/examples/hold.rs"
  refused="$(ls "$here"/tests/refuse/*.rs 2> /dev/null)"
  units="$(ls "$here"/tests/unit/*.rs 2> /dev/null)"
  unit_refused="$(ls "$here"/tests/unit/refuse/*.rs 2> /dev/null)"
  crates="$(ls "$here"/tests/crates/*.in 2> /dev/null)"
fi

# The compiler is built first, where it has to be: that takes as long as it takes, and
# is no test's time.
if ! "$here/bin/clrust" eval '()' > /dev/null 2> "$tmp/image.err" < /dev/null; then
  cat "$tmp/image.err"; echo "the compiler could not be made ready"; exit 1
fi

# The library's impls against rustc's take half a minute, what is kept of a package
# a quarter of one, and so do the executables and what is kept of crates by path:
# those checks are started here, go on beside the programs, and are looked at when
# all the rest is over.
longer=$((seconds * 5))
if [ -z "$only" ]; then
  limited "$tmp/impls.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
    --load "$here/tests/impls.lisp" > "$tmp/impls.out" 2>&1 < /dev/null &
  impls=$!
  limited "$tmp/kept.late" "$longer" "$here/tests/kept.sh" > "$tmp/kept.out" 2>&1 < /dev/null &
  kept=$!
  limited "$tmp/by_path.late" "$longer" "$here/tests/kept_by_path.sh" > "$tmp/by_path.out" 2>&1 < /dev/null &
  by_path=$!
  limited "$tmp/executables.late" "$longer" "$here/tests/executables.sh" > "$tmp/executables.out" 2>&1 < /dev/null &
  executables=$!
fi

for src in $sources; do
  name="$(basename "$src" .rs)"
  # the program's own arguments become this script's, to keep each one whole
  set --
  if [ -f "$here/tests/$name.args" ]; then
    while IFS= read -r arg; do set -- "$@" "$arg"; done < "$here/tests/$name.args"
  fi
  input=/dev/null
  [ -f "$here/tests/$name.stdin" ] && input="$here/tests/$name.stdin"
  if [ -n "$regenerate" ]; then
    edition="$(sed -n '1s|^// edition:||p' "$src")"
    if rustc --edition "${edition:-2021}" -A warnings -o "$tmp/$name" "$src" 2> "$tmp/$name.rustc"; then
      mkdir "$tmp/$name.rustc-dir"
      (cd "$tmp/$name.rustc-dir" && limited "$tmp/$name.rustc-late" "$seconds" "$tmp/$name" "$@") \
        < "$input" > "$tmp/$name.out" 2> "$tmp/$name.stderr"
      echo "exit: $?" >> "$tmp/$name.out"
      if [ -f "$tmp/$name.rustc-late" ]; then
        echo "FAIL $name (rustc's program was not over after $seconds seconds)"; fail=$((fail + 1))
        continue
      fi
      expects "$name" "$tmp/$name.out"
      rm -f "$here/tests/$name.panic"
      if grep -q "panicked at" "$tmp/$name.stderr"; then
        grep -v -e "^thread '" -e "^note: run with" -e "^$" "$tmp/$name.stderr" > "$here/tests/$name.panic"
      fi
    else
      echo "rustc rejects $name.rs:"; cat "$tmp/$name.rustc"; fail=$((fail + 1))
      continue
    fi
  fi
  [ -f "$here/tests/$name.expected" ] || { echo "FAIL $name (no .expected: tests/run.sh --rustc $name writes it)"; fail=$((fail + 1)); continue; }
  mkdir "$tmp/$name.dir"
  (cd "$tmp/$name.dir" && limited "$tmp/$name.late" "$seconds" "$here/bin/clrust" run "$src" "$@") \
    < "$input" > "$tmp/$name.got" 2> "$tmp/$name.err"
  echo "exit: $?" >> "$tmp/$name.got"
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL $name (not over after $seconds seconds)"
    diff -u "$(expected_of "$name")" "$tmp/$name.got" | head -40; head -12 "$tmp/$name.err"
    fail=$((fail + 1))
  elif ! diff -u "$(expected_of "$name")" "$tmp/$name.got" > "$tmp/$name.diff"; then
    echo "FAIL $name"; head -40 "$tmp/$name.diff"; head -12 "$tmp/$name.err"; fail=$((fail + 1))
  elif [ -f "$here/tests/$name.panic" ] && ! same_panic "$here/tests/$name.panic" "$tmp/$name.err"; then
    echo "FAIL $name (panic message)"
    echo "  expected: $(cat "$here/tests/$name.panic")"
    echo "  got:      $(cat "$tmp/$name.err")"
    fail=$((fail + 1))
  else
    echo "ok   $name"; pass=$((pass + 1))
  fi
done

for src in $refused; do
  name="$(basename "$src" .rs)"
  if [ -n "$regenerate" ]; then
    edition="$(sed -n '1s|^// edition:||p' "$src")"
    if rustc --edition "${edition:-2021}" -A warnings -o "$tmp/$name" "$src" 2> "$tmp/$name.rustc"; then
      echo "rustc accepts refuse/$name.rs"; fail=$((fail + 1))
      continue
    fi
    verdicts "$tmp/$name.rustc" > "$here/tests/refuse/$name.expected"
  fi
  [ -f "$here/tests/refuse/$name.expected" ] || { echo "FAIL refuse/$name (no .expected: tests/run.sh --rustc $name writes it)"; fail=$((fail + 1)); continue; }
  if limited "$tmp/$name.late" "$seconds" "$here/bin/clrust" expand "$src" > /dev/null 2> "$tmp/$name.err" < /dev/null; then
    echo "FAIL refuse/$name (clrust accepts it)"; fail=$((fail + 1))
    continue
  fi
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL refuse/$name (not over after $seconds seconds)"; fail=$((fail + 1))
    continue
  fi
  verdicts "$tmp/$name.err" > "$tmp/$name.verdicts"
  if ! diff -u "$here/tests/refuse/$name.expected" "$tmp/$name.verdicts" > "$tmp/$name.diff"; then
    echo "FAIL refuse/$name"; head -40 "$tmp/$name.diff"; fail=$((fail + 1))
  elif [ -f "$here/tests/refuse/$name.said" ] &&
       ! grep -v "^clrust: building the compiler image" "$tmp/$name.err" |
         sed "s|$here/||g" |
         diff -u "$here/tests/refuse/$name.said" - > "$tmp/$name.diff"; then
    echo "FAIL refuse/$name (what is said of the errors)"; head -40 "$tmp/$name.diff"; fail=$((fail + 1))
  # and again as `clrust run` reads a program: its items as items, where
  # `clrust expand` reads them as the prompt reads its lines
  elif limited "$tmp/$name.late" "$seconds" "$here/bin/clrust" run "$src" > /dev/null 2> "$tmp/$name.err" < /dev/null; then
    echo "FAIL refuse/$name (clrust runs it)"; fail=$((fail + 1))
  elif [ -f "$tmp/$name.late" ]; then
    echo "FAIL refuse/$name (not over after $seconds seconds, when it is run)"; fail=$((fail + 1))
  elif ! verdicts "$tmp/$name.err" | diff -u "$here/tests/refuse/$name.expected" - > "$tmp/$name.diff"; then
    echo "FAIL refuse/$name (when it is run)"; head -40 "$tmp/$name.diff"; fail=$((fail + 1))
  else
    echo "ok   refuse/$name"; pass=$((pass + 1))
  fi
done

for src in $units; do
  name="$(basename "$src" .rs)"
  # (the program is run where it is called by its name alone: that is how it is named
  # in what is said of a test that did not panic as it should)
  mkdir "$tmp/$name.unit"
  cp "$src" "$tmp/$name.unit/$name.rs"
  if [ -n "$regenerate" ]; then
    edition="$(sed -n '1s|^// edition:||p' "$src")"
    if (cd "$tmp/$name.unit" &&
        rustc --edition "${edition:-2021}" -A warnings --test -o "$tmp/$name.unit/$name-tests" "$name.rs") 2> "$tmp/$name.rustc"; then
      unit_runs "$name" "$tmp/$name.unit" "$tmp/$name.unit/$name-tests" --test-threads=1 > "$tmp/$name.out"
      if [ -f "$tmp/$name.late" ]; then
        echo "FAIL unit/$name (rustc's tests were not over after $seconds seconds)"; fail=$((fail + 1))
        continue
      fi
      cp "$tmp/$name.out" "$here/tests/unit/$name.expected"
    else
      echo "rustc rejects unit/$name.rs:"; cat "$tmp/$name.rustc"; fail=$((fail + 1))
      continue
    fi
  fi
  [ -f "$here/tests/unit/$name.expected" ] || { echo "FAIL unit/$name (no .expected: tests/run.sh --rustc $name writes it)"; fail=$((fail + 1)); continue; }
  unit_runs "$name" "$tmp/$name.unit" "$here/bin/clrust" test "$name.rs" > "$tmp/$name.got"
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL unit/$name (not over after $seconds seconds)"; fail=$((fail + 1))
  elif ! diff -u "$here/tests/unit/$name.expected" "$tmp/$name.got" > "$tmp/$name.diff"; then
    echo "FAIL unit/$name"; head -60 "$tmp/$name.diff"; fail=$((fail + 1))
  else
    echo "ok   unit/$name"; pass=$((pass + 1))
  fi
done

for src in $unit_refused; do
  name="$(basename "$src" .rs)"
  mkdir "$tmp/$name.unit"
  cp "$src" "$tmp/$name.unit/$name.rs"
  if [ -n "$regenerate" ]; then
    edition="$(sed -n '1s|^// edition:||p' "$src")"
    if (cd "$tmp/$name.unit" &&
        rustc --edition "${edition:-2021}" -A warnings --test -o "$tmp/$name.unit/$name-tests" "$name.rs") 2> "$tmp/$name.rustc"; then
      echo "rustc --test accepts unit/refuse/$name.rs"; fail=$((fail + 1))
      continue
    fi
    verdicts "$tmp/$name.rustc" > "$here/tests/unit/refuse/$name.expected"
  fi
  [ -f "$here/tests/unit/refuse/$name.expected" ] || { echo "FAIL unit/refuse/$name (no .expected: tests/run.sh --rustc $name writes it)"; fail=$((fail + 1)); continue; }
  if (cd "$tmp/$name.unit" &&
      limited "$tmp/$name.late" "$seconds" "$here/bin/clrust" test "$name.rs") > /dev/null 2> "$tmp/$name.err" < /dev/null; then
    echo "FAIL unit/refuse/$name (clrust accepts it)"; fail=$((fail + 1))
    continue
  fi
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL unit/refuse/$name (not over after $seconds seconds)"; fail=$((fail + 1))
    continue
  fi
  verdicts "$tmp/$name.err" > "$tmp/$name.verdicts"
  if ! diff -u "$here/tests/unit/refuse/$name.expected" "$tmp/$name.verdicts" > "$tmp/$name.diff"; then
    echo "FAIL unit/refuse/$name"; head -40 "$tmp/$name.diff"; fail=$((fail + 1))
  else
    echo "ok   unit/refuse/$name"; pass=$((pass + 1))
  fi
done

for src in $crates; do
  name="$(basename "$src" .in)"
  if [ -n "$regenerate" ]; then
    crate_runs "$name" cargo > "$tmp/$name.out"
    if [ -f "$tmp/$name.late" ]; then
      echo "FAIL crates/$name (cargo's were not over after $seconds seconds)"; fail=$((fail + 1))
      continue
    fi
    cp "$tmp/$name.out" "$here/tests/crates/$name.expected"
  fi
  [ -f "$here/tests/crates/$name.expected" ] || { echo "FAIL crates/$name (no .expected: tests/run.sh --rustc $name writes it)"; fail=$((fail + 1)); continue; }
  crate_runs "$name" clrust > "$tmp/$name.got"
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL crates/$name (not over after $seconds seconds)"; fail=$((fail + 1))
  elif ! diff -u "$here/tests/crates/$name.expected" "$tmp/$name.got" > "$tmp/$name.diff"; then
    echo "FAIL crates/$name"; head -60 "$tmp/$name.diff"; head -12 "$tmp/$name.errs"; fail=$((fail + 1))
  else
    echo "ok   crates/$name"; pass=$((pass + 1))
  fi
done

if [ -z "$only" ]; then
  if limited "$tmp/interop.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
       --load "$here/tests/interop.lisp" > "$tmp/interop.out" 2>&1 < /dev/null; then
    grep "^ok" "$tmp/interop.out"; pass=$((pass + 1))
  else
    [ -f "$tmp/interop.late" ] && echo "FAIL interop (not over after $longer seconds)"
    # (the checks that failed, each with what was expected and what came: not the
    # compiler's notes that the others left behind)
    grep -A 3 "^FAIL" "$tmp/interop.out" | head -60; fail=$((fail + 1))
  fi

  # what compiled code uses of the runtime, and the runtime by itself: the
  # first writes the names down for the second. Then every tree against the
  # declarations of its nodes, and every path of the library's modules
  # against what rustc says of it, and every function that the library
  # declares against what rustc says of its signature.
  CLRUST_CONTRACT="$tmp/contract.names"
  export CLRUST_CONTRACT
  for check in contract runtime-alone nodes std_paths std_sigs; do
    if limited "$tmp/$check.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
         --load "$here/tests/$check.lisp" > "$tmp/$check.out" 2>&1 < /dev/null; then
      grep "^ok" "$tmp/$check.out"; pass=$((pass + 1))
    else
      [ -f "$tmp/$check.late" ] && echo "FAIL $check (not over after $longer seconds)"
      grep -v "^;" "$tmp/$check.out" | head -40; fail=$((fail + 1))
    fi
  done

  # (how long its tests took is no part of the transcript. No more is the name that SBCL
  # gives the thread on Linux when it speaks of a stack, nor when it says that it guards
  # the stack again, which is at once or later. The file that is named is named from the
  # top of the project)
  (cd "$here" && limited "$tmp/repl.late" "$seconds" "$here/bin/clrust" repl) < "$here/tests/repl.in" 2>&1 |
    sed -e 's/finished in [0-9.]*s$/finished in no time/' \
        -e 's/^\(.*INFO: Control stack guard page [a-z]*\) "[^"]*"$/\1/' |
    perl -pe 's/INFO: Control stack guard page reprotected\n//' > "$tmp/repl.got"
  if [ -f "$tmp/repl.late" ]; then
    echo "FAIL repl (not over after $seconds seconds)"; tail -5 "$tmp/repl.got"; fail=$((fail + 1))
  elif diff -u "$here/tests/repl.expected" "$tmp/repl.got" > "$tmp/repl.diff"; then
    echo "ok   repl"; pass=$((pass + 1))
  else
    echo "FAIL repl"; head -40 "$tmp/repl.diff"; fail=$((fail + 1))
  fi

  # what the command line has to say for itself: of a file that is not there, of a
  # directory, and of a word that is neither a file nor a command
  mkdir -p "$tmp/cli.dir/berth" "$tmp/cli.dir/[aft]"
  # (a program of two files, in a directory that is named as many a directory
  # is, and whose name Lisp would read as a pattern if it were given the chance)
  printf 'mod log;\nfn main() {\n    println!("{}", log::line());\n}\n' > "$tmp/cli.dir/[aft]/wake.rs"
  printf 'pub fn line() -> String {\n    String::from("astern")\n}\n' > "$tmp/cli.dir/[aft]/log.rs"
  # (a program with a function that is named after one of Lisp's, and one that
  # is named as the accessor of a field would be: run, tested or built, it
  # says nothing of either, as rustc says nothing)
  printf 'struct Tide {\n    ebb: u8,\n}\nfn tide_ebb(t: &Tide) -> u8 {\n    t.ebb + 1\n}\nfn reverse(n: u8) -> u8 {\n    255 - n\n}\nfn main() {\n    println!("{}", reverse(tide_ebb(&Tide { ebb: 1 })));\n}\n' > "$tmp/cli.dir/ebb.rs"
  # (packages of cargo's that clrust makes nothing of, and says why)
  cp -R "$here/tests/crates/turned-away" "$tmp/cli.dir/turned-away"
  while IFS= read -r line <&3; do
    echo "\$ clrust $line"
    # (the words of the line are the arguments: none has a space in it, and a
    # star in one is a star)
    (cd "$tmp/cli.dir" && set -f && limited "$tmp/cli.late" "$seconds" "$here/bin/clrust" $line) \
      > "$tmp/cli.raw" 2>&1 < /dev/null
    status=$?
    # (where an executable is written is said in full: all but the end of that
    # is the directory that this was run in)
    head -1 "$tmp/cli.raw" | sed -e 's|^clrust: writing .*/cli\.dir/|clrust: writing |' \
                                 -e 's|`/[^`]*/cli\.dir/|`|'
    echo "exit: $status"
  done 3< "$here/tests/cli.in" > "$tmp/cli.got"
  if [ -f "$tmp/cli.late" ]; then
    echo "FAIL command line (not over after $seconds seconds)"; tail -5 "$tmp/cli.got"; fail=$((fail + 1))
  elif diff -u "$here/tests/cli.expected" "$tmp/cli.got" > "$tmp/cli.diff"; then
    echo "ok   command line"; pass=$((pass + 1))
  else
    echo "FAIL command line"; head -60 "$tmp/cli.diff"; fail=$((fail + 1))
  fi

  # (the paths reach Lisp through the environment, whatever characters they hold)
  CLRUST_ASD="$here/clrust.asd"
  CLRUST_TEST_SOURCE="$here/tests/compiled.lisp"
  CLRUST_TEST_FASL="$tmp/compiled.fasl"
  export CLRUST_ASD CLRUST_TEST_SOURCE CLRUST_TEST_FASL
  system='(progn (asdf:load-asd (sb-ext:posix-getenv "CLRUST_ASD"))
                 (handler-bind ((warning (function muffle-warning))) (asdf:load-system :clrust)))'
  # twice: the second time, this Lisp has already made everything once
  build='(dotimes (i 2)
           (multiple-value-bind (fasl warnings failure)
               (compile-file (sb-ext:posix-getenv "CLRUST_TEST_SOURCE")
                             :output-file (sb-ext:posix-getenv "CLRUST_TEST_FASL"))
             (declare (ignore warnings))
             (when (or failure (null fasl)) (sb-ext:exit :code 1))))'
  if limited "$tmp/compiled.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
       --eval '(require :asdf)' --eval "$system" \
       --eval "$build" > "$tmp/compiled.build" 2>&1 < /dev/null &&
     limited "$tmp/compiled.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
       --eval '(require :asdf)' --eval "$system" \
       --eval '(load (sb-ext:posix-getenv "CLRUST_TEST_FASL"))' \
       --eval '(clrust-compiled-test:run)' > "$tmp/compiled.out" 2>&1 < /dev/null; then
    grep "^ok" "$tmp/compiled.out"; pass=$((pass + 1))
  else
    echo "FAIL compiled$([ -f "$tmp/compiled.late" ] && echo " (not over after $longer seconds)")"
    cat "$tmp/compiled.build" "$tmp/compiled.out" 2> /dev/null | grep -v "^;" | head -40
    fail=$((fail + 1))
  fi

  # the time limit itself: what does not end is stopped, with what it started
  if [ "$seconds" -gt 0 ]; then
    limited "$tmp/limit.late" 1 sh -c 'sleep 30 & echo $! > "$0"; wait' "$tmp/limit.pid"
    if [ -f "$tmp/limit.late" ] && ! kill -0 "$(cat "$tmp/limit.pid")" 2> /dev/null; then
      echo "ok   time limit"; pass=$((pass + 1))
    else
      echo "FAIL time limit"; fail=$((fail + 1))
    fi
  else
    echo "skip time limit (nothing is timed: there is no perl, or CLRUST_TEST_SECONDS is 0)"
  fi

  if command -v python3 > /dev/null 2>&1; then
    if python3 "$here/conformance/test_run.py" > "$tmp/scorer.out" 2>&1; then
      echo "ok   scorer ($(sed -n 's/^Ran \([0-9]*\) tests.*/\1/p' "$tmp/scorer.out") checks)"
      pass=$((pass + 1))
    else
      echo "FAIL scorer"; head -40 "$tmp/scorer.out"; fail=$((fail + 1))
    fi
    if python3 "$here/conformance/test_algorithms.py" > "$tmp/algorithms.out" 2>&1; then
      echo "ok   scorer of tests ($(sed -n 's/^Ran \([0-9]*\) tests.*/\1/p' "$tmp/algorithms.out") checks)"
      pass=$((pass + 1))
    else
      echo "FAIL scorer of tests"; head -40 "$tmp/algorithms.out"; fail=$((fail + 1))
    fi
    if python3 "$here/conformance/test_crates.py" > "$tmp/crates.out" 2>&1; then
      echo "ok   scorer of crates ($(sed -n 's/^Ran \([0-9]*\) tests.*/\1/p' "$tmp/crates.out") checks)"
      pass=$((pass + 1))
    else
      echo "FAIL scorer of crates"; head -40 "$tmp/crates.out"; fail=$((fail + 1))
    fi
    if python3 "$here/tests/terminal.py" > "$tmp/terminal.out" 2>&1 < /dev/null; then
      grep "^ok" "$tmp/terminal.out"; pass=$((pass + 1))
    else
      echo "FAIL terminal"; head -40 "$tmp/terminal.out"; fail=$((fail + 1))
    fi
    if python3 "$here/tests/test_docs.py" > "$tmp/docs.out" 2>&1 &&
       python3 "$here/tests/docs.py" > "$tmp/docs.out" 2>&1; then
      echo "ok   docs ($(sed -n 's/^\([0-9]*\) links in .*/\1/p' "$tmp/docs.out") links)"
      pass=$((pass + 1))
    else
      echo "FAIL docs"; head -40 "$tmp/docs.out"; fail=$((fail + 1))
    fi
  else
    echo "skip scorer, terminal and docs (there is no python3)"
  fi

  if wait "$kept"; then
    grep "^ok" "$tmp/kept.out"; pass=$((pass + 1))
  else
    [ -f "$tmp/kept.late" ] && echo "FAIL kept (not over after $longer seconds)"
    head -60 "$tmp/kept.out"; fail=$((fail + 1))
  fi

  if wait "$by_path"; then
    grep "^ok" "$tmp/by_path.out"; pass=$((pass + 1))
  else
    [ -f "$tmp/by_path.late" ] && echo "FAIL kept by path (not over after $longer seconds)"
    head -60 "$tmp/by_path.out"; fail=$((fail + 1))
  fi

  if wait "$executables"; then
    grep "^ok" "$tmp/executables.out"; pass=$((pass + 1))
  else
    [ -f "$tmp/executables.late" ] && echo "FAIL executables (not over after $longer seconds)"
    head -60 "$tmp/executables.out"; fail=$((fail + 1))
  fi

  # the library's impls against rustc's, which went on beside all of that: each
  # of its parts is a check
  wait "$impls"; over=$?
  grep "^ok" "$tmp/impls.out"; pass=$((pass + $(grep -c "^ok" "$tmp/impls.out")))
  if [ "$over" -ne 0 ]; then
    [ -f "$tmp/impls.late" ] && echo "FAIL impls (not over after $longer seconds)"
    grep -v -e "^ok" -e "^;" "$tmp/impls.out" | head -60; fail=$((fail + 1))
  fi
fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
