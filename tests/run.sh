#!/bin/sh
# The test suite.
#
#   tests/run.sh            run everything
#   tests/run.sh --rustc    first regenerate the .expected files with rustc
#   tests/run.sh NAME       run one of the Rust programs (tests/NAME.rs, or examples/NAME.rs)
#
# 1. Every tests/*.rs, and examples/demo.rs and solids.rs, is run through clrust and compared
#    with what the same program prints when real Rust compiles it. A .expected
#    file is rustc's stdout plus a line "exit: N"; a .panic file is the message
#    rustc's program panicked with, which ours has to match as well.
# 2. tests/interop.lisp checks what rustc cannot: calls between Lisp and Rust,
#    restarts, macros, redefinition.
# 3. tests/repl.in is fed to the rust> prompt and compared with tests/repl.expected.
#
# The Emacs side has its own script, tests/emacs.sh.

here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="${TMPDIR:-/tmp}/clrust-tests.$$"
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0

# every line of Rust's panic message must appear in ours
same_panic() {
  while IFS= read -r line; do
    grep -qxF -- "$line" "$2" || return 1
  done < "$1"
}

regenerate=
if [ "$1" = "--rustc" ]; then regenerate=1; shift; fi

if [ -n "$1" ]; then
  sources="$here/tests/$1.rs"
  [ -f "$sources" ] || sources="$here/examples/$1.rs"
else
  sources="$(ls "$here"/tests/*.rs) $here/examples/demo.rs $here/examples/solids.rs"
fi

for src in $sources; do
  name="$(basename "$src" .rs)"
  if [ -n "$regenerate" ]; then
    if rustc --edition 2021 -A warnings -o "$tmp/$name" "$src" 2> "$tmp/$name.rustc"; then
      "$tmp/$name" > "$tmp/$name.out" 2> "$tmp/$name.stderr"
      echo "exit: $?" >> "$tmp/$name.out"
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
  "$here/bin/clrust" run "$src" > "$tmp/$name.got" 2> "$tmp/$name.err"
  echo "exit: $?" >> "$tmp/$name.got"
  if ! diff -u "$here/tests/$name.expected" "$tmp/$name.got" > "$tmp/$name.diff"; then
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

if [ -z "$1" ]; then
  if "${SBCL:-sbcl}" --noinform --non-interactive --load "$here/tests/interop.lisp" \
       > "$tmp/interop.out" 2>&1; then
    grep "^ok" "$tmp/interop.out"; pass=$((pass + 1))
  else
    grep -v "^;" "$tmp/interop.out" | head -40; fail=$((fail + 1))
  fi

  "$here/bin/clrust" repl < "$here/tests/repl.in" > "$tmp/repl.got" 2>&1
  if diff -u "$here/tests/repl.expected" "$tmp/repl.got" > "$tmp/repl.diff"; then
    echo "ok   repl"; pass=$((pass + 1))
  else
    echo "FAIL repl"; head -40 "$tmp/repl.diff"; fail=$((fail + 1))
  fi
fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
