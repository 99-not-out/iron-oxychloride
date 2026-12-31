#!/bin/sh
# Fetches kafka-rust, at the commit that this was tried with, into
# build/kafka-rust, and makes it ready for clrust: see docs/kafka.md.
# Needs git, python3 and cargo, which only fetches here. Nothing of
# kafka-rust's is in this repository.
set -e
here=$(cd "$(dirname "$0")" && pwd)
there="$here/../../build/kafka-rust"
commit=6681c81e0f7a84547e972ec545f3ed278d2ecfec # version 0.11.0

if [ ! -d "$there" ]; then
  mkdir -p "$(dirname "$there")"
  git clone --quiet https://github.com/kafka-rust/kafka-rust "$there"
  git -C "$there" checkout --quiet "$commit"
fi
python3 "$here/prepare.py" "$there"
# (byteorder and fnv, which it uses as they are)
cargo fetch --quiet --manifest-path "$here/Cargo.toml"
echo "kafka-rust is in build/kafka-rust, ready for clrust"
