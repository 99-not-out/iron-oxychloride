#!/bin/sh
# What `clrust build` makes (docs/adr/0043): an executable has no compiler in
# it, so whatever the runtime or a program still asked of that would be missed
# when the program runs, and not before.
#
#   tests/executables.sh        a program or two for each part of the runtime,
#                               as tests/run.sh runs it
#   tests/executables.sh all    every program of tests/, tests/files/ and
#                               examples/ that the suite runs: for when the
#                               runtime or this has changed. It takes minutes:
#                               macOS looks at each new executable, and at one
#                               at a time, before it starts
#   tests/executables.sh NAME...   those
#
# Each is built, run as the suite runs it, and has to do what the suite expects.

here="$(cd "$(dirname "$0")/.." && pwd)"
some="demo crew boxes_of_objects type_names anything_at_all text ordered_maps hash_maps
  files commands net_tcp raw_pointers rc_dyn threads thread_locals channels durations
  async_await panics_told_by_a_hook exit_drops sys_stack_overflow"

# what NAME prints on this system (as in tests/run.sh)
expected_of() {
  there="$here/tests/$1.$(uname -s | tr '[:upper:]' '[:lower:]').expected"
  if [ -f "$there" ]; then echo "$there"; else echo "$here/tests/$1.expected"; fi
}

# every line of Rust's panic message must appear in ours (as in tests/run.sh)
same_panic() {
  while IFS= read -r line; do grep -qxF -- "$line" "$2" || return 1; done < "$1"
}

source_of() {
  for place in tests tests/files examples; do
    [ -f "$here/$place/$1.rs" ] && echo "$here/$place/$1.rs" && return
  done
}

# one NAME: says what is wrong with it, or nothing
one() {
  name="$1"; src="$(source_of "$name")"
  [ -n "$src" ] || { echo "FAIL executables: there is no program $name"; return; }
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/clrust-built.XXXXXX")"
  set --
  if [ -f "$here/tests/$name.args" ]; then
    while IFS= read -r arg; do set -- "$@" "$arg"; done < "$here/tests/$name.args"
  fi
  input=/dev/null
  [ -f "$here/tests/$name.stdin" ] && input="$here/tests/$name.stdin"
  mkdir "$tmp/in"
  if "$here/bin/clrust" build "$src" -o "$tmp/$name" > "$tmp/log" 2>&1 < /dev/null; then
    (cd "$tmp/in" && "$tmp/$name" "$@") < "$input" > "$tmp/got" 2> "$tmp/err"
    echo "exit: $?" >> "$tmp/got"
    if ! diff -u "$(expected_of "$name")" "$tmp/got" > "$tmp/diff"; then
      echo "FAIL executables: $name"; head -20 "$tmp/diff"; head -6 "$tmp/err"
    elif [ -f "$here/tests/$name.panic" ] && ! same_panic "$here/tests/$name.panic" "$tmp/err"; then
      echo "FAIL executables: $name (panic message)"; head -6 "$tmp/err"
    fi
  else
    echo "FAIL executables: $name was not built"; head -20 "$tmp/log"
  fi
  rm -rf "$tmp"
}

# own NAME WANTED, and the program on standard input: what it prints, under `clrust
# run` and then as an executable, is WANTED
own() {
  dir="$(mktemp -d "${TMPDIR:-/tmp}/clrust-built.XXXXXX")"
  cat > "$dir/$1.rs"
  "$here/bin/clrust" build "$dir/$1.rs" -o "$dir/$1" > "$dir/log" 2>&1 < /dev/null
  got="$("$here/bin/clrust" run "$dir/$1.rs" 2> "$dir/err") $("$dir/$1" 2>> "$dir/err")"
  if [ "$got" != "$2" ]; then
    printf 'FAIL executables: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$got"
    head -12 "$dir/log" "$dir/err"
  fi
  rm -rf "$dir"
}

if [ "$1" = "--one" ]; then one "$2"; exit; fi

"$here/bin/clrust" eval '()' > /dev/null || exit 1
beside=3
case "$1" in
  "") names="$some" ;;
  all) beside=8
       names="$(for src in "$here"/tests/*.rs "$here"/tests/files/*.rs "$here"/examples/*.rs; do
                  name="$(basename "$src" .rs)"
                  [ -f "$here/tests/$name.expected" ] && echo "$name"
                done)" ;;
  *) names="$*" ;;
esac

wrong="$(
  printf '%s\n' $names | xargs -n 1 -P "$beside" "$0" --one
  if [ -z "$1" ] || [ "$1" = all ]; then
    own no_compiler_in_it 'here gone' <<'RUST'
fn main() {
    let there: bool = lisp!("(and (find-package \"CLRUST.COMPILER\") t)");
    println!("{}", if there { "here" } else { "gone" });
}
RUST
    own asks_the_interface '42 42' <<'RUST'
fn main() {
    let n: i32 = lisp!("(values (rust:eval \"6 * 7\"))");
    println!("{n}");
}
RUST
    own asks_by_another_name '42 no EVAL' <<'RUST'
fn main() {
    let said: String = lisp!(
        "(handler-case (princ-to-string (funcall (find-symbol \"EVAL\" \"RUST\") \"6 * 7\"))
           (undefined-function (e) (format nil \"no ~A\" (symbol-name (cell-error-name e)))))"
    );
    println!("{said}");
}
RUST
    own asks_the_compiler 'true true' <<'RUST'
extern "Lisp" {
    #[link_name = "clrust::digits-p"]
    fn is_number(text: &str) -> bool;
}

fn main() {
    println!("{}", is_number("42"));
}
RUST
  fi
)"
if [ -n "$wrong" ]; then
  printf '%s\n' "$wrong"; exit 1
fi
echo "ok   executables ($(printf '%s\n' $names | wc -l | tr -d ' ') programs)"
