// What the library's functions take is anything that implements a trait: a
// path is whatever is `AsRef<Path>`, part of one whatever is `AsRef<OsStr>`,
// what is written to a file `AsRef<[u8]>`. What is none of them is refused
// by that trait, at what was given: and inside it, where a `&` is written in
// front of what is the reason.

use std::ffi::OsStr;
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{self, BufReader};
use std::path::{Path, PathBuf};
use std::process::Command;

struct Pebble;

fn paths() {
    let pebble = Pebble;
    let _a = File::open(pebble);
    let _b = File::open(&Pebble);
    let _c = fs::read_to_string(5);
    let _d = PathBuf::from("a").join(Pebble);
    let _e = fs::write(Pebble, "x");
    let _f = fs::rename("a", 5.5);
    let _g = File::open(Some("a"));
    let _h = File::open(("a", 1));
    let _i = fs::read(vec![1u8]);
    let _j = Command::new("x").current_dir(7u8);
    let mut kept = PathBuf::new();
    kept.push('a');
}

fn parts_of_paths() {
    let _a = Command::new(Pebble);
    let _b = Command::new("x").arg(5);
    let _c = Command::new("x").env("K", 5.5);
    let _d = PathBuf::from("a").with_extension(7u8);
    let _e = Command::new("x").env_remove('k');
}

fn several_parts() {
    let _a = Command::new("x").args(&[1, 2]);
}

fn bytes() {
    let _a = fs::write("p", Pebble);
    let _b = fs::write("p", 5);
    let _c = fs::write("p", &Some(1u8));
}

fn streams() {
    let _a = Command::new("x").stdin(Pebble);
    let _b = Command::new("x").stdout(5);
}

fn payloads() {
    let _a = io::Error::new(io::ErrorKind::Other, Pebble);
    let _b = io::Error::other(5);
}

fn read_from() {
    let mut out: Vec<u8> = Vec::new();
    let _a = io::copy(&mut Pebble, &mut out);
    let _b = BufReader::new(Pebble);
}

fn written_to() {
    let mut text: &[u8] = b"abc";
    let _a = io::copy(&mut text, &mut Pebble);
    let _b = io::copy(&mut text, &mut 5u8);
}

// `Path::new` takes a reference to what will do: so what is no reference is
// of the wrong type, and what is one is asked for what it refers to
fn lent() {
    let _a = Path::new(5);
    let _b = Path::new(String::from("a"));
    let _c = Path::new(&Pebble);
    let _d = OsStr::new(&7u8);
}

fn written_into() {
    let mut pebble = Pebble;
    let _a = write!(pebble, "x");
    let _b = writeln!(&mut pebble, "x");
    let _c = write!(5u8, "x");
}

fn main() {
    lent();
    written_into();
    paths();
    parts_of_paths();
    several_parts();
    bytes();
    streams();
    payloads();
    read_from();
    written_to();
}
