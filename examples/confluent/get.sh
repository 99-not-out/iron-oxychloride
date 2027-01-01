#!/bin/sh
# Fetches Confluent's Kafka client, at the version that this was tried with,
# into build/kafka-clients, and makes a package of it that clrust compiles, in
# build/confluent-kafka: see docs/confluent.md. Needs git, python3 and cargo,
# which builds the client once, since it is the client's own build script that
# writes the code of Kafka's messages. Nothing of the client's is in this
# repository.
set -e
here=$(cd "$(dirname "$0")" && pwd)
build="$here/../../build"
there="$build/kafka-clients"
version=rust/v1.1.0

if [ ! -d "$there" ]; then
  mkdir -p "$build"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$version" --filter=blob:none --sparse \
    https://github.com/confluentinc/kafka-clients "$there"
  git -C "$there" sparse-checkout set rust
fi
if ! find "$there/rust/target" -path '*/generated/mod.rs' 2> /dev/null | grep -q .; then
  cargo build --quiet --manifest-path "$there/rust/Cargo.toml" --package confluent-kafka \
    --lib --no-default-features
fi
python3 "$here/prepare.py" "$there/rust" "$build/confluent-kafka"
# (the crates that are used as they are)
cargo fetch --quiet --manifest-path "$here/Cargo.toml"
echo "the client is in build/confluent-kafka, ready for clrust"
