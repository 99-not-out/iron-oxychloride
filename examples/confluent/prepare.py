"""prepare.py FROM TO: makes a package that clrust compiles, in TO, of
Confluent's Kafka client, whose sources are in FROM.

Three things are done, and the sources are otherwise as they are:

- The client's build script writes the code of Kafka's messages from their
  descriptions. cargo has run it by now (get.sh sees to that). What it wrote
  is copied, and the package gets a build script that puts it where the client
  looks for it.
- The manifest names what a plaintext connection without compression needs,
  and no more: see docs/confluent.md.
- The files under instead/ are laid over the client's of the same names.
"""

import pathlib
import shutil
import sys

MANIFEST = '''[package]
name = "confluent-kafka"
version = "1.1.0"
edition = "2024"
build = "build.rs"

# (what the client can be asked for, and is not here)
[features]
default = []
gzip = []
snappy = []
lz4 = []
zstd = []
aws-lc-rs = []
rustls = []
webpki-roots = []
platform-verifier = []
integration-tests = []
multilanguage-tests = []
ffi = []

[lib]
name = "confluent_kafka"

[dependencies]
ambassador = "0.5"
async-trait = "0.1"
bytes = "1"
crc32c = "0.6"
crc32fast = "1"
dashmap = "6"
dns-lookup = "4.0.2"
futures-util = "0.3"
indexmap = "2"
log = "0.4"
rand = "0.9"
regex = "1.0"
rustc-hash = "2"
tokio = { version = "1", features = [
    "io-util", "macros", "net", "rt", "rt-multi-thread", "sync", "time",
] }
tokio-util = "0.7"
uuid = { version = "1", features = ["v4"] }
'''

BUILD = '''// The code of Kafka's messages, as the client's own build script wrote it.
use std::{env, fs, path::Path};

fn main() {
    let to = Path::new(&env::var("OUT_DIR").unwrap()).join("generated");
    fs::create_dir_all(&to).unwrap();
    for entry in fs::read_dir("generated").unwrap() {
        let from = entry.unwrap().path();
        fs::copy(&from, to.join(from.file_name().unwrap())).unwrap();
    }
    println!("cargo::rerun-if-changed=generated");
}
'''


def generated(client):
    """The folder that cargo's build of the client wrote last."""
    built = (client / 'target').glob('*/build/confluent-kafka*/**/out/generated')
    found = sorted((folder for folder in built if (folder / 'mod.rs').exists()),
                   key=lambda folder: (folder / 'mod.rs').stat().st_mtime)
    if not found:
        sys.exit('prepare.py: cargo has not built the client in %s yet' % client)
    return found[-1]


def main():
    here = pathlib.Path(__file__).resolve().parent
    client, to = (pathlib.Path(name) for name in sys.argv[1:3])
    messages = generated(client)
    to.mkdir(parents=True, exist_ok=True)
    for name in ('src', 'generated'):
        if (to / name).exists():
            shutil.rmtree(to / name)
    shutil.copytree(client / 'src', to / 'src')
    shutil.copytree(messages, to / 'generated')
    shutil.copytree(here / 'instead', to / 'src', dirs_exist_ok=True)
    (to / 'Cargo.toml').write_text(MANIFEST)
    (to / 'build.rs').write_text(BUILD)


main()
