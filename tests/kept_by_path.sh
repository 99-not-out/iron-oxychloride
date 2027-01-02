#!/bin/sh
# What is kept of the crates that a package has by their path (docs/adr/0042):
# where compiling those takes more than three seconds, a second image has them as
# well, and is of use for as long as no file of theirs is another. Run by
# tests/run.sh, or by itself.
#
# The package is tests/crates/mooring, and `bollard` is the crate beside it. Here
# its build script sleeps for as long as it has to, and writes a line to the file
# that BOLLARD_LOG names: how many there are is how often the crate was compiled.
# Most of the time goes by asleep, so the five parts run at once, each with a
# package of its own.

here="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$1" != --part ]; then
  all="$(mktemp -d "${TMPDIR:-/tmp}/clrust-path.XXXXXX")"
  trap 'rm -rf "$all"' EXIT
  for part in kept files script others later; do
    "$0" --part "$part" "$all/$part" > "$all/$part.out" 2>&1 &
  done
  wait
  cat "$all"/*.out | grep -v '^[0-9]* of [0-9]*$'
  # (each ends with how many of its checks were as they should be)
  grep -h '^[0-9]* of [0-9]*$' "$all"/*.out |
    awk '{ good += $1; all += $3; parts++ }
         END { if (parts == 5 && good == all) printf "ok   kept by path (%d checks)\n", all; else exit 1 }'
  exit
fi

part="$2"; tmp="$3"
mkdir -p "$tmp"
cp -R "$here/tests/crates/mooring" "$tmp/mooring"
cd "$tmp/mooring" || exit 1
unset CARGO_TARGET_DIR ROPE_MADE_FOR ROPE_MAKER ROPE_LOG
BOLLARD_LOG="$tmp/log"; export BOLLARD_LOG
checks=0; failed=0

# same WHAT WANTED GOT
same() {
  checks=$((checks + 1))
  if [ "$2" != "$3" ]; then
    failed=$((failed + 1))
    printf 'FAIL kept by path: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"
    [ -s "$tmp/err" ] && head -12 "$tmp/err"
  fi
}
compiled() { if [ -f "$BOLLARD_LOG" ]; then wc -l < "$BOLLARD_LOG" | tr -d ' '; else echo 0; fi; }
by_path() { grep -l -i ':by-path t' target/clrust/kept/*/asked 2> /dev/null | wc -l | tr -d ' '; }
# how many images there are of crates by path, when nobody is making one any more (a run
# that starts before one is there does without it). The oldest of three goes a moment
# after the newest has its name.
images() {
  sleep 0.2
  tries=0
  while ls -d target/clrust/kept/*.* > /dev/null 2>&1 && [ "$tries" -lt 300 ]; do
    sleep 0.1; tries=$((tries + 1))
  done
  tries=0
  while [ "$(by_path)" -gt 2 ] && [ "$tries" -lt 50 ]; do sleep 0.1; tries=$((tries + 1)); done
  by_path
}
# what `bollard` has to say, and clrust's exit status; what else is said is in $tmp/err
run() {
  "$here/bin/clrust" run "$@" . < /dev/null > "$tmp/out" 2> "$tmp/err"
  printf '%s %s\n' "$?" "$(grep strands "$tmp/out")"
}
# run it, and then how often it has been compiled, and how many images there are
runs() { said="$(run "$@")"; there="$(images)"; echo "$said, $(compiled), $there"; }
warned() { grep -c 'the bollard is worn' "$tmp/err"; }
# a date that is not this very second's: what is edited now is not kept
settle() { find bollard -type f -exec touch -t 202601010000 {} +; }

# as it is, it is compiled in no time, and no image is made of it
if [ "$part" = kept ]; then same "a small crate" "0 3 strands hold 50, 0, 0" "$(runs)"; fi

cat > bollard/build.rs <<'RUST'
use std::io::Write;

fn main() {
    let strands = std::env::var("DEP_ROPE_STRANDS").unwrap();
    println!("cargo::rustc-env=STRANDS={strands}");
    println!("cargo::warning=the bollard is worn");
    let log = std::env::var("BOLLARD_LOG").unwrap();
    let mut log = std::fs::OpenOptions::new().create(true).append(true).open(log).unwrap();
    writeln!(log, "compiled").unwrap();
    std::thread::sleep(std::time::Duration::from_millis(3100));
}
RUST
settle

case "$part" in
kept)
  same "one that takes long" "0 3 strands hold 50, 1, 1" "$(runs)"
  same "its warning" 1 "$(warned)"
  same "the second run" "0 3 strands hold 50, 1, 1" "$(runs)"
  same "its warning again" 1 "$(warned)"
  "$here/bin/clrust" build . -o "$tmp/moor" > "$tmp/out" 2> "$tmp/err" < /dev/null
  same "an executable" "3 strands hold 50, 1" "$("$tmp/moor" < /dev/null | grep strands), $(compiled)"
  # the package itself is compiled each time
  sed 's/{}", bollard/so {}", bollard/' src/main.rs > "$tmp/main.rs" && cp "$tmp/main.rs" src/main.rs
  same "an edit of the package" "0 so 3 strands hold 50, 1, 1" "$(runs)"
  # nobody waits for the image: who reads what the program prints has it all when that is
  # over, and the image is still being made then (or it was made in no time: once more)
  for try in 1 2 3; do
    rm -rf target/clrust/kept/*
    "$here/bin/clrust" run . < /dev/null 2> "$tmp/err" | cat > "$tmp/out"
    making="$(ls -d target/clrust/kept/*.* 2> /dev/null | wc -l | tr -d ' ')"
    there="$(images)"
    [ "$making" = 1 ] && break
  done
  same "it is not waited for, and then it is there" "1, 1" "$making, $there"
  ;;

files)
  same "as it was" "0 3 strands hold 50, 1, 1" "$(runs)"
  # another text of the same length, with another date
  sed 's/strands hold/strands bear/' bollard/src/lib.rs > "$tmp/lib.rs" && cp "$tmp/lib.rs" bollard/src/lib.rs
  touch -t 202601020000 bollard/src/lib.rs
  same "an edit of the crate" "0 3 strands bear 50, 2, 1" "$(runs)"
  same "is kept in the place of the other" "0 3 strands bear 50, 2, 1" "$(runs)"
  # the script says nothing of when it is to be run again: so any file of the crate counts
  echo "paint it" > bollard/notes.txt; touch -t 202601010000 bollard/notes.txt
  same "another file beside it" "0 3 strands bear 50, 3, 1" "$(runs)"
  # a file that was written as late as it was read may be written again in the same second
  touch -t 203001010000 bollard/src/lib.rs
  same "a file that is not settled" "0 3 strands bear 50, 4, 1" "$(runs)"
  same "is not kept" "0 3 strands bear 50, 5, 1" "$(runs)"
  ;;

script)
  # where the script says what it reads, that counts, and what is compiled
  { echo 'mod load;'; sed 's/^fn main() {/&\
    println!("cargo::rerun-if-changed=bolts");/' bollard/build.rs; } > "$tmp/build.rs"
  cp "$tmp/build.rs" bollard/build.rs
  echo '//! Nothing yet.' > bollard/load.rs
  mkdir bollard/bolts; echo 4 > bollard/bolts/count
  echo "paint it" > bollard/notes.txt
  printf '\npub const NOTES: &str = include_str!("../notes.txt");\n' >> bollard/src/lib.rs
  settle
  same "one that says what it reads" "0 3 strands hold 50, 1, 1" "$(runs)"
  echo "more of it" > bollard/more.txt
  same "what it does not name" "0 3 strands hold 50, 1, 1" "$(runs)"
  echo 5 > bollard/bolts/more; touch -t 202601010000 bollard/bolts/more
  same "what is in a directory that it names" "0 3 strands hold 50, 2, 1" "$(runs)"
  echo "paint it all" > bollard/notes.txt; touch -t 202601010000 bollard/notes.txt
  same "what is included" "0 3 strands hold 50, 3, 1" "$(runs)"
  echo '//! Nothing at all.' > bollard/load.rs; touch -t 202601010000 bollard/load.rs
  same "a module of the script" "0 3 strands hold 50, 4, 1" "$(runs)"
  ;;

later)
  # what the image was made without is not missed: of the crate, what is generic is compiled
  # for other types now, with the functions and the impls that are written in it, what a
  # trait provides for another type, and its constants are worked out again
  cat >> bollard/src/lib.rs <<'RUST'

pub const fn twice(n: usize) -> usize {
    n * 2
}

pub const BITTS: usize = 2 * 2;
pub const ROWS: usize = twice(3);

pub fn coiled<T: std::fmt::Debug>(what: T) -> String {
    struct Coil(usize);
    impl Coil {
        fn turns(&self) -> usize {
            inner(self.0)
        }
    }
    fn inner(n: usize) -> usize {
        n + 1
    }
    format!("{what:?} in {}", Coil(twice(3)).turns())
}

pub trait Named {
    fn name(&self) -> String;
    fn hail(&self) -> String {
        fn loud(text: &str) -> String {
            text.to_uppercase()
        }
        format!("ahoy, {}", loud(&self.name()))
    }
}

pub struct Rack<T>(pub Vec<T>);

impl<T: Clone> Rack<T> {
    pub fn first(&self) -> Option<T> {
        self.0.first().cloned()
    }
}

pub fn each(times: usize, mut what: impl FnMut(usize)) {
    (0..times).for_each(|at| what(at));
}
RUST
  settle
  same "as it is" "0 3 strands hold 50, 1, 1" "$(runs)"
  cat > src/main.rs <<'RUST'
struct Gull(u8);

impl bollard::Named for Gull {
    fn name(&self) -> String {
        format!("gull {}", self.0)
    }
}

fn main() {
    use bollard::Named;
    let row = [7u8; bollard::BITTS];
    println!("strands {} {} {}", row.len(), bollard::ROWS, bollard::twice(5));
    println!("strands {} {}", bollard::coiled('x'), bollard::coiled(vec![2.5f32]));
    println!("strands {}", Gull(3).hail());
    println!("strands {:?}", bollard::Rack(vec![(1u8, 'b')]).first());
    let mut sum = 0u64;
    bollard::each(4, |at| sum += at as u64);
    println!("strands {sum} {}", matches!(4usize, bollard::BITTS));
}
RUST
  same "another program" "0 strands 4 6 10
strands 'x' in 7 [2.5] in 7
strands ahoy, GULL 3
strands Some((1, 'b'))
strands 6 true, 1, 1" "$(runs)"
  ;;

others)
  # what is for the tests, for --release or with a feature is another; and two are kept
  same "as it is" "0 3 strands hold 50, 1, 1" "$(runs)"
  same "with --release" "0 3 strands hold 50, 2, 2" "$(runs --release)"
  same "with a feature" "0 3 strands hold 100, 3, 2" "$(runs --features wide)"
  same "the second is still there" "0 3 strands hold 50, 3, 2" "$(runs --release)"
  same "and the first is gone" "0 3 strands hold 50, 4, 2" "$(runs)"
  ;;
esac

echo "$((checks - failed)) of $checks"
