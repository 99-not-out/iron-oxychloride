#!/bin/sh
# The test suite.
#
#   tests/run.sh            run everything
#   tests/run.sh --rustc    first regenerate the .expected files with rustc
#   tests/run.sh NAME       run one of the Rust programs (tests/NAME.rs, examples/NAME.rs
#                           or tests/refuse/NAME.rs)
#
# 1. Every tests/*.rs, and examples/demo.rs, solids.rs, ring.rs and crew.rs, is run through clrust and
#    compared with what the same program prints when real Rust compiles it. A .expected
#    file is rustc's stdout plus a line "exit: N"; a .panic file is the message
#    rustc's program panicked with, which ours has to match as well. A .args file
#    holds the arguments the program is run with, one to a line, and a .stdin
#    file what it reads from standard input. A program whose first line is
#    `// edition:2015` is compiled as that edition of Rust. Each program runs
#    in an empty directory of its own, so the files it makes are its alone.
# 2. Every tests/refuse/*.rs is a program that Rust will not compile. Its .expected
#    file has a line for each error rustc reports: the error's code, the line and
#    column of the program it points at, and what it says. clrust has to refuse
#    the program with the same errors, at the same places. Where there is a .said
#    file as well, it has every word that clrust is to print of them: the notes
#    under each error are clrust's own, and rustc has no say in them.
# 3. tests/interop.lisp checks what rustc cannot: calls between Lisp and Rust,
#    restarts, macros, redefinition.
# 4. tests/repl.in is fed to the rust> prompt and compared with tests/repl.expected.
# 5. tests/compiled.lisp, Rust inside a Lisp file, is compiled to a fasl in one
#    Lisp and loaded into another, which runs the checks at the end of the file.
# 6. examples/crew.rs is built into a standalone executable, which has to print
#    what the program prints when it is run from its source: its threads are
#    then the threads of a Lisp that was saved and started again.
# 7. conformance/test_run.py checks the scorer of conformance/run.py: how it tells
#    that a program prints in no one order, and how it compares what such a
#    program printed. It needs python3, as the scorer does, and is left out
#    where there is none.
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
    sort -t: -k1.7,1n -k2,2n -k1,1
}

regenerate=
if [ "$1" = "--rustc" ]; then regenerate=1; shift; fi

only="$1"
refused=
if [ -n "$only" ]; then
  sources="$here/tests/$only.rs"
  [ -f "$sources" ] || sources="$here/examples/$only.rs"
  if [ ! -f "$sources" ] && [ -f "$here/tests/refuse/$only.rs" ]; then
    sources=; refused="$here/tests/refuse/$only.rs"
  fi
else
  sources="$(ls "$here"/tests/*.rs) $here/examples/demo.rs $here/examples/solids.rs $here/examples/ring.rs $here/examples/crew.rs"
  refused="$(ls "$here"/tests/refuse/*.rs 2> /dev/null)"
fi

# The compiler is built first, where it has to be: that takes as long as it takes, and
# is no test's time.
if ! "$here/bin/clrust" eval '()' > /dev/null 2> "$tmp/image.err" < /dev/null; then
  cat "$tmp/image.err"; echo "the compiler could not be made ready"; exit 1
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
      cp "$tmp/$name.out" "$here/tests/$name.expected"
      rm -f "$here/tests/$name.panic"
      if grep -q "panicked at" "$tmp/$name.stderr"; then
        grep -v -e "^thread '" -e "^note: run with" -e "^$" "$tmp/$name.stderr" > "$here/tests/$name.panic"
      fi
    else
      echo "rustc rejects $name.rs:"; cat "$tmp/$name.rustc"; fail=$((fail + 1))
      continue
    fi
  fi
  [ -f "$here/tests/$name.expected" ] || { echo "SKIP $name (no .expected)"; continue; }
  mkdir "$tmp/$name.dir"
  (cd "$tmp/$name.dir" && limited "$tmp/$name.late" "$seconds" "$here/bin/clrust" run "$src" "$@") \
    < "$input" > "$tmp/$name.got" 2> "$tmp/$name.err"
  echo "exit: $?" >> "$tmp/$name.got"
  if [ -f "$tmp/$name.late" ]; then
    echo "FAIL $name (not over after $seconds seconds)"
    diff -u "$here/tests/$name.expected" "$tmp/$name.got" | head -40; head -12 "$tmp/$name.err"
    fail=$((fail + 1))
  elif ! diff -u "$here/tests/$name.expected" "$tmp/$name.got" > "$tmp/$name.diff"; then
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
  [ -f "$here/tests/refuse/$name.expected" ] || { echo "SKIP refuse/$name (no .expected)"; continue; }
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
         diff -u "$here/tests/refuse/$name.said" - > "$tmp/$name.diff"; then
    echo "FAIL refuse/$name (what is said of the errors)"; head -40 "$tmp/$name.diff"; fail=$((fail + 1))
  else
    echo "ok   refuse/$name"; pass=$((pass + 1))
  fi
done

if [ -z "$only" ]; then
  longer=$((seconds * 5))
  if limited "$tmp/interop.late" "$longer" "${SBCL:-sbcl}" --noinform --non-interactive \
       --load "$here/tests/interop.lisp" > "$tmp/interop.out" 2>&1 < /dev/null; then
    grep "^ok" "$tmp/interop.out"; pass=$((pass + 1))
  else
    [ -f "$tmp/interop.late" ] && echo "FAIL interop (not over after $longer seconds)"
    grep -v "^;" "$tmp/interop.out" | head -40; fail=$((fail + 1))
  fi

  limited "$tmp/repl.late" "$seconds" "$here/bin/clrust" repl < "$here/tests/repl.in" > "$tmp/repl.got" 2>&1
  if [ -f "$tmp/repl.late" ]; then
    echo "FAIL repl (not over after $seconds seconds)"; tail -5 "$tmp/repl.got"; fail=$((fail + 1))
  elif diff -u "$here/tests/repl.expected" "$tmp/repl.got" > "$tmp/repl.diff"; then
    echo "ok   repl"; pass=$((pass + 1))
  else
    echo "FAIL repl"; head -40 "$tmp/repl.diff"; fail=$((fail + 1))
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

  mkdir "$tmp/built.dir"
  if limited "$tmp/built.late" "$longer" "$here/bin/clrust" build "$here/examples/crew.rs" -o "$tmp/built" \
       > "$tmp/built.log" 2>&1 < /dev/null; then
    (cd "$tmp/built.dir" && limited "$tmp/built.late" "$seconds" "$tmp/built") \
      < /dev/null > "$tmp/built.got" 2> "$tmp/built.err"
    echo "exit: $?" >> "$tmp/built.got"
    if [ -f "$tmp/built.late" ]; then
      echo "FAIL built (not over after $seconds seconds)"; fail=$((fail + 1))
    elif ! diff -u "$here/tests/crew.expected" "$tmp/built.got" > "$tmp/built.diff"; then
      echo "FAIL built"; head -40 "$tmp/built.diff"; head -12 "$tmp/built.err"; fail=$((fail + 1))
    elif ! same_panic "$here/tests/crew.panic" "$tmp/built.err"; then
      echo "FAIL built (panic message)"
      echo "  expected: $(cat "$here/tests/crew.panic")"
      echo "  got:      $(cat "$tmp/built.err")"
      fail=$((fail + 1))
    else
      echo "ok   built"; pass=$((pass + 1))
    fi
  else
    echo "FAIL built (no executable)"; head -20 "$tmp/built.log"; fail=$((fail + 1))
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
  else
    echo "skip scorer (there is no python3)"
  fi
fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
