#!/bin/sh
# What is kept of a package between runs (docs/adr/0036): the crates that do not
# change are compiled once, and every run after that goes on from there. Run by
# tests/run.sh, or by itself.
#
# The package is tests/crates/mooring. The build script of `rope`, one of its
# vendored crates, writes a line to the file that ROPE_LOG names: how many lines
# there are is how often the vendored crates were compiled.

here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/clrust-kept.XXXXXX")"
trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT
cp -R "$here/tests/crates/mooring" "$tmp/mooring"
cd "$tmp/mooring" || exit 1
unset CARGO_TARGET_DIR ROPE_MADE_FOR ROPE_MAKER
ROPE_LOG="$tmp/log"; export ROPE_LOG
checks=0; failed=0

# same WHAT WANTED GOT
same() {
  checks=$((checks + 1))
  if [ "$2" != "$3" ]; then
    failed=$((failed + 1))
    printf 'FAIL kept: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"
    [ -s "$tmp/err" ] && head -12 "$tmp/err"
  fi
}
compiled() { if [ -f "$ROPE_LOG" ]; then wc -l < "$ROPE_LOG" | tr -d ' '; else echo 0; fi; }
images() { find target/clrust/kept -name image 2> /dev/null | wc -l | tr -d ' '; }
# clrust's answer on one line, and its exit status; what it says on stderr is in $tmp/err
clrust() {
  "$here/bin/clrust" "$@" > "$tmp/out" 2> "$tmp/err"
  printf '%s %s\n' "$?" "$(tr '\n' '|' < "$tmp/out")"
}

plain='0 Cleat { bow: 2, stern: 3 } holds 5|50 of 10|Some(3) unsigned|3 strands hold 50|[] ""|'
wide='0 Cleat { bow: 2, stern: 3 } holds 5|100 of 20|Some(3) unsigned|3 strands hold 100|[] ""|'

same "the first run" "$plain" "$(clrust run . < /dev/null)"
same "compiled for it" 1 "$(compiled)"
same "an image of it" 1 "$(images)"
same "the second run" "$plain" "$(clrust run . < /dev/null)"
same "not compiled again" 1 "$(compiled)"

same "what it is given and what it reads" \
  '0 Cleat { bow: 2, stern: 3 } holds 5|50 of 10|Some(3) unsigned|3 strands hold 50|["to", "the quay", "--release", "håvn"] "ebb\n"|' \
  "$(echo ebb | clrust run . to "the quay" --release håvn)"
clrust run . slip < /dev/null > "$tmp/slip"
same "how it ends" "101" "$(cut -d' ' -f1 "$tmp/slip")"
same "what it says then" "the mooring slipped" "$(grep slipped "$tmp/err")"
clrust test . < /dev/null > "$tmp/tested"
same "its tests" "0 2" "$(cut -d' ' -f1 "$tmp/tested") $(grep -c '\.\.\. ok$' "$tmp/out")"
clrust expand . < /dev/null > "$tmp/expanded"
same "the Lisp of it" "0 1" "$(cut -d' ' -f1 "$tmp/expanded") $(grep -c '(defun main' "$tmp/out")"
same "none of these compiled it" 1 "$(compiled)"

# the package itself is compiled each time, and so is a crate that it has by its path
# and that takes no three seconds (tests/kept_by_path.sh has one that does)
sed 's/strands hold/strands bear/' bollard/src/lib.rs > "$tmp/lib.rs" && cp "$tmp/lib.rs" bollard/src/lib.rs
sed 's/ of {}/ from {}/' src/main.rs > "$tmp/main.rs" && cp "$tmp/main.rs" src/main.rs
same "after an edit" "0 Cleat { bow: 2, stern: 3 } holds 5|50 from 10|Some(3) unsigned|3 strands bear 50|[] \"\"|" \
  "$(clrust run . < /dev/null)"
same "which changed nothing of what it needs" 1 "$(compiled)"
cp "$here/tests/crates/mooring/src/main.rs" src/main.rs
cp "$here/tests/crates/mooring/bollard/src/lib.rs" bollard/src/lib.rs

# what is another image: features, and --release
same "with a feature" "$wide" "$(clrust run --features wide . < /dev/null)"
same "compiled with it" 2 "$(compiled)"
same "with it again" "$wide" "$(clrust run --features wide . < /dev/null)"
same "with --release" "$plain" "$(clrust run --release . < /dev/null)"
same "compiled for that" 3 "$(compiled)"
same "without either" "$plain" "$(clrust run . < /dev/null)"
same "all three are there" "3 3" "$(compiled) $(images)"

# what a build script asked of the environment is asked again
ROPE_MADE_FOR=7; export ROPE_MADE_FOR
same "another variable" '0 Cleat { bow: 2, stern: 3 } holds 5|35 of 7|Some(3) unsigned|3 strands hold 35|[] ""|' \
  "$(clrust run . < /dev/null)"
same "compiled for it, in the other's place" "4 3" "$(compiled) $(images)"
clrust run . < /dev/null > /dev/null
same "and once" 4 "$(compiled)"
unset ROPE_MADE_FOR
same "without the variable" "$plain" "$(clrust run . < /dev/null)"
same "compiled again" "5 3" "$(compiled) $(images)"
# what `option_env!` found there as well, and a file that a script names which
# is not in its package
ROPE_MAKER=Ann; export ROPE_MAKER
same "a variable that a crate has in it" \
  '0 Cleat { bow: 2, stern: 3 } holds 5|50 of 10|Some(3) Ann|3 strands hold 50|[] ""|' "$(clrust run . < /dev/null)"
unset ROPE_MAKER
same "without it" "$plain" "$(clrust run . < /dev/null)"
same "compiled for each" "7 3" "$(compiled) $(images)"
echo closed > ropeyard.txt
clrust run . < /dev/null > /dev/null; clrust run . < /dev/null > /dev/null
same "a file that a script watches" "8 3" "$(compiled) $(images)"

# no more than four of a package: the one that was made first goes
clrust run --release --features wide . < /dev/null > /dev/null
same "a fourth" "9 4" "$(compiled) $(images)"
sed 's/^version = .*/version = "1.2.1"/' vendor/rope/Cargo.toml > "$tmp/rope.toml" && cp "$tmp/rope.toml" vendor/rope/Cargo.toml
same "another version" "$plain" "$(clrust run . < /dev/null)"
same "a fifth, and the first is gone" "10 4" "$(compiled) $(images)"

# what only the tests need is another matter, if it is not there already
printf '[dev-dependencies]\nfibre = "0.2"\n' >> Cargo.toml
clrust test . < /dev/null > /dev/null
same "the tests need what is there" "10 4" "$(compiled) $(images)"
mkdir -p vendor/chafe/src
printf '[package]\nname = "chafe"\nversion = "0.1.0"\nedition = "2021"\n' > vendor/chafe/Cargo.toml
echo 'pub fn worn() -> bool { true }' > vendor/chafe/src/lib.rs
printf 'chafe = "0.1"\n' >> Cargo.toml
clrust test . < /dev/null > "$tmp/tested"
same "they need one more" "0 2 11 4" "$(cut -d' ' -f1 "$tmp/tested") $(grep -c '\.\.\. ok$' "$tmp/out") $(compiled) $(images)"
clrust run . < /dev/null > /dev/null; clrust test . < /dev/null > /dev/null
same "and the program does not" "11 4" "$(compiled) $(images)"

# the prompt goes on from it, and with what it is told
same "the prompt" '0 rust> 10 : u32|' "$(echo 'rope::MADE_FOR' | clrust repl . | sed 's/rust> |*$//')"

# one that another clrust made, or that is not whole, is not gone on from
for asked in target/clrust/kept/*/asked; do echo '(:clrust "another"' > "$asked"; done
same "after another clrust" "$plain" "$(clrust run . < /dev/null)"
same "nothing of its is left" "12 1" "$(compiled) $(images)"

# an executable has the crates in it, but not what only the macros need
"$here/bin/clrust" build . -o "$tmp/moor" > "$tmp/out" 2> "$tmp/err" < /dev/null
same "an executable" "$plain" "0 $("$tmp/moor" < /dev/null | tr '\n' '|')"
same "and nothing else is said of it" "clrust: writing" "$(cat "$tmp/out" "$tmp/err" | sed 's/ [^ ]*moor$//')"
same "with what it needs" "1 0" \
  "$(grep -a -c RUST.ROPE "$tmp/moor" | sed 's/^[1-9][0-9]*$/1/') $(grep -a -c RUST.FIBRE "$tmp/moor")"
same "made without compiling it" 12 "$(compiled)"

# a crate that does not compile is said to be so, once, and nothing is kept
echo 'pub fn frayed() -> u32 { "" }' >> vendor/rope/src/lib.rs
rm -rf target/clrust/kept
clrust run . < /dev/null > "$tmp/frayed"
same "a mistake in a crate" "1 1" "$(cut -d' ' -f1 "$tmp/frayed") $(grep -c 'mismatched types' "$tmp/err")"
same "is not kept" 0 "$(images)"
cp "$here/tests/crates/mooring/vendor/rope/src/lib.rs" vendor/rope/src/lib.rs

# two at once, with nothing there
"$here/bin/clrust" run . > "$tmp/one" 2> "$tmp/err.one" < /dev/null & one=$!
"$here/bin/clrust" run . > "$tmp/two" 2> "$tmp/err.two" < /dev/null; two=$?
wait "$one"
same "two at once" "$plain$plain" "$? $(tr '\n' '|' < "$tmp/one")$two $(tr '\n' '|' < "$tmp/two")"
same "make one" 1 "$(images)"
same "and leave nothing" 1 "$(ls target/clrust/kept | wc -l | tr -d ' ')"

# stopped as it compiles: nothing is left, and nobody goes on with it
"$here/bin/clrust" run --release . > "$tmp/out" 2> "$tmp/err" < /dev/null & one=$!
while ! grep -q compiling "$tmp/err" 2> /dev/null; do sleep 0.01; done
kill -INT "$one"; wait "$one"
same "stopped" "130 1" "$? $(ls target/clrust/kept | wc -l | tr -d ' ')"
same "and the other with it" 0 "$(pgrep -f "^$here/build/clrust-image keep-crates" | wc -l | tr -d ' ')"

# where nothing can be written, the program is run all the same
chmod a-w target/clrust/kept
same "no room for it" "$wide" "$(clrust run --features wide . < /dev/null)"
same "which is said" 1 "$(grep -c 'is not kept' "$tmp/err")"
chmod u+w target/clrust/kept

[ "$failed" -eq 0 ] && echo "ok   kept ($checks checks)"
[ "$failed" -eq 0 ]
