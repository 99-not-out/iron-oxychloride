// What compares with what, one kind of thing with another: a String with a
// &str, a Vec with an array and a slice, a VecDeque with any of them, and
// paths with text. Each is an impl of PartialEq or PartialOrd that the
// library has for the two types as they are written here.

use std::collections::VecDeque;
use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};
use std::rc::Rc;

#[derive(Debug, Clone, PartialEq, PartialOrd)]
struct Crate {
    label: String,
    load: u32,
}

#[derive(Debug)]
struct Tally {
    count: u32,
}

// a Tally is equal to a number, and comes before or after one
impl PartialEq<u32> for Tally {
    fn eq(&self, other: &u32) -> bool {
        self.count == *other
    }
}

impl PartialOrd<u32> for Tally {
    fn partial_cmp(&self, other: &u32) -> Option<std::cmp::Ordering> {
        self.count.partial_cmp(other)
    }
}

fn show(what: &str, verdict: bool) {
    println!("{:<34} {}", what, verdict);
}

fn text() {
    let owned = String::from("larch");
    let lent: &str = "larch";
    let other = String::from("lime");
    show("String == &str", owned == lent);
    show("&str == String", lent == owned);
    show("String == str", owned == *lent);
    show("str == String", *lent == owned);
    show("&String == &str", &owned == &lent[..]);
    show("&str == &String", lent == &owned);
    show("String != &str", other != lent);
    show("String == String", owned == other);
    show("String < String", owned < other);
    show("&str < &str", lent < "lime");
    show("&&str == &&str", &lent == &"larch");
}

fn rows() {
    let grown = vec![3u8, 5, 8];
    let fixed = [3u8, 5, 8];
    let part: &[u8] = &fixed[..];
    let mut spare = [3u8, 5, 9];
    let short = [3u8, 5];
    show("Vec == [T; N]", grown == fixed);
    show("Vec == &[T; N]", grown == &fixed);
    show("Vec == &[T]", grown == part);
    show("Vec == [T]", grown == *part);
    show("Vec == &mut [T]", grown == &mut spare[..]);
    show("&[T] == Vec", part == grown);
    show("[T] == Vec", *part == grown);
    show("&mut [T] == Vec", &mut spare[..] == grown);
    show("[T; N] == [T]", fixed == *part);
    show("[T; N] == &[T]", fixed == part);
    show("[T] == [T; N]", *part == fixed);
    show("&[T] == [T; N]", part == fixed);
    show("&[T] == &[T; N]", part == &fixed);
    show("&[T; N] == &[T]", &short == &part[..2]);
    show("&Vec == &[T]", &grown == &part);
    show("Vec == Vec", grown == vec![3, 5, 8]);
    show("Vec == [integer; N]", grown == [3, 5, 8]);
    show("Vec < Vec", grown < vec![3, 6]);
    show("[T; N] < [T; N]", fixed < spare);
    show("&[T] < &[T]", part < &spare[..]);

    let names = vec![String::from("oak"), String::from("yew")];
    show("Vec<String> == [&str; N]", names == ["oak", "yew"]);
    show("Vec<String> == Vec<&str>", names == vec!["oak", "elm"]);
    show("[&str; N] == [String] slice", ["oak", "yew"] == names[..]);
    let nested = vec![vec![1u8, 2], vec![3]];
    show("Vec<Vec<u8>> == [&[u8]; N]", nested == [&[1u8, 2][..], &[3][..]]);
}

fn queues() {
    let mut line: VecDeque<u8> = VecDeque::new();
    line.push_back(5);
    line.push_back(8);
    line.push_front(3);
    let grown = vec![3u8, 5, 8];
    let mut fixed = [3u8, 5, 8];
    show("VecDeque == Vec", line == grown);
    show("VecDeque == &[T]", line == &grown[..]);
    show("VecDeque == [T; N]", line == fixed);
    show("VecDeque == &[T; N]", line == &fixed);
    show("VecDeque == &mut [T; N]", line == &mut fixed);
    show("VecDeque == &mut [T]", line == &mut fixed[..2]);
    show("VecDeque == VecDeque", line == line.clone());
    show("VecDeque < VecDeque", line < VecDeque::from(vec![4u8]));
}

fn paths() {
    let kept = PathBuf::from("crates/oak//lid");
    let seen: &Path = Path::new("crates/oak/lid");
    let name = String::from("crates/oak/lid");
    let raw: &OsStr = OsStr::new("crates/oak/lid");
    let held = OsString::from("crates/oak/lid/");
    show("PathBuf == Path", kept == *seen);
    show("PathBuf == &Path", kept == seen);
    show("Path == PathBuf", *seen == kept);
    show("&Path == PathBuf", seen == kept);
    show("PathBuf == str", kept == *"crates/oak/lid");
    show("PathBuf == String", kept == name);
    show("Path == str", *seen == *"crates/oak/./lid");
    show("Path == String", *seen == name);
    show("str == Path", *"crates//oak/lid" == *seen);
    show("String == PathBuf", name == kept);
    show("String == Path", name == *seen);
    show("&Path == &str", seen == &"crates/oak/lid"[..]);
    show("PathBuf == OsStr", kept == *raw);
    show("PathBuf == &OsStr", kept == raw);
    show("PathBuf == OsString", kept == held);
    show("Path == OsString", *seen == held);
    show("&Path == OsStr", seen == *raw);
    show("OsStr == Path", *raw == *seen);
    show("&OsStr == PathBuf", raw == kept);
    show("OsString == PathBuf", held == kept);
    show("OsString == &Path", held == seen);
    show("PathBuf < Path", kept < *Path::new("crates/oak/rim"));
    show("&Path < PathBuf", seen < PathBuf::from("crates/ash"));
    show("Path < OsString", *seen < OsString::from("crates/oak/lid/x"));
    show("OsStr > PathBuf", *raw > PathBuf::from("crates"));
    show("OsString == str", held == *"crates/oak/lid/");
    show("OsString == &str", held == "crates/oak/lid");
    show("str == OsString", *"crates/oak/lid/" == held);
    show("&str == OsString", "crates/oak/lid/" == held);
    show("OsStr == str", *raw == *"crates/oak/lid");
    show("str == OsStr", *"crates/oak" == *raw);
    show("OsString == OsStr", held == *raw);
    show("OsString == &OsStr", held == raw);
    show("&OsStr == OsString", raw == held);
    show("OsStr < OsString", *raw < held);
    show("OsString < &OsStr", held < raw);
    show("OsStr < str", *raw < *"crates/pine");
    show("OsString >= str", held >= *"crates/oak/lid/");
}

fn the_rest() {
    let first = Crate { label: String::from("tea"), load: 40 };
    let second = Crate { label: String::from("tea"), load: 55 };
    let tally = Tally { count: 12 };
    let boxed = Box::new(first.clone());
    let shared = Rc::new(second.clone());
    show("Crate == Crate", first == second);
    show("Crate < Crate", first < second);
    show("&Crate == &Crate", &first == &first);
    show("&Crate < &Crate", &second < &first);
    show("&mut Crate == &Crate", &mut first.clone() == &first);
    show("&&Crate != &&Crate", &&first != &&second);
    show("Box<Crate> == Box<Crate>", boxed == Box::new(first.clone()));
    show("Rc<Crate> > Rc<Crate>", shared > Rc::new(first.clone()));
    show("Tally == u32", tally == 12);
    show("Tally != u32", tally != 12);
    show("Tally < u32", tally < 20);
    show("Tally >= u32", tally >= 13);
    show("&Tally == &u32", &tally == &12);
    show("Option == Option", Some(first.load) == Some(40));
    show("Option < Option", None < Some(first.load));
    show("Result == Result", Ok::<u32, String>(55) == Ok(second.load));
    show("tuple == tuple", (first.load, "tea") == (40, "tea"));
    show("tuple < tuple", (first.load, "tea") < (40, "tin"));
    show("char <= char", 'a' <= 'b');
    show("bool < bool", false < true);
    show("f64 != f64", 0.1 + 0.2 != 0.3);
    show("() == ()", () == ());
}

fn main() {
    text();
    rows();
    queues();
    paths();
    the_rest();
}
