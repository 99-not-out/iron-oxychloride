// A type that can be seen as several others: which of them is meant is what
// was asked for, whatever else the program can see it as.

use std::borrow::Borrow;
use std::ffi::OsStr;
use std::path::{Path, PathBuf};

// Text, as its bytes.
#[derive(Debug)]
struct Raw {
    size: usize,
}

static SHORT: Raw = Raw { size: 1 };
static LONG: Raw = Raw { size: 9 };

impl AsRef<Raw> for str {
    fn as_ref(&self) -> &Raw {
        if self.len() < 4 {
            &SHORT
        } else {
            &LONG
        }
    }
}

impl AsRef<Raw> for [u8] {
    fn as_ref(&self) -> &Raw {
        if self.len() < 4 {
            &SHORT
        } else {
            &LONG
        }
    }
}

impl AsRef<Raw> for Path {
    fn as_ref(&self) -> &Raw {
        &LONG
    }
}

impl Borrow<Raw> for String {
    fn borrow(&self) -> &Raw {
        &SHORT
    }
}

impl From<&str> for Raw {
    fn from(text: &str) -> Raw {
        Raw { size: text.len() }
    }
}

fn letters(path: &Path) -> usize {
    path.as_os_str().len()
}

fn of_path<P: AsRef<Path> + ?Sized>(path: &P) -> usize {
    letters(path.as_ref())
}

fn of_any_path<P: AsRef<Path>>(path: P) -> PathBuf {
    path.as_ref().join("end")
}

fn of_text<S: AsRef<str>>(text: S) -> usize {
    text.as_ref().len()
}

fn of_bytes<B: AsRef<[u8]> + ?Sized>(bytes: &B) -> u8 {
    AsRef::<[u8]>::as_ref(bytes)[0]
}

fn of_os<O: AsRef<OsStr>>(name: O) -> bool {
    let name: &OsStr = name.as_ref();
    name.is_empty()
}

fn of_raw<R: AsRef<Raw> + ?Sized>(raw: &R) -> usize {
    raw.as_ref().size
}

fn both<P: AsRef<Path> + AsRef<Raw> + ?Sized>(what: &P) -> (usize, usize) {
    let path: &Path = what.as_ref();
    let raw: &Raw = what.as_ref();
    (letters(path), raw.size)
}

fn lent<B: Borrow<str>>(text: B) -> usize {
    text.borrow().len()
}

fn main() {
    println!("{} {}", of_path("abc"), of_path("a/b/c/d"));
    println!("{}", of_any_path("abc").display());
    println!("{} {}", of_text("abcd"), of_text(String::from("ab")));
    println!("{} {}", of_bytes("abc"), of_bytes(b"xyz".as_slice()));
    println!("{} {}", of_os("abc"), of_os(""));
    println!(
        "{} {} {}",
        of_raw("abc"),
        of_raw("abcdef"),
        of_raw(b"abcdef".as_slice())
    );
    println!("{:?} {:?}", both("abc"), both(Path::new("x")));
    println!("{}", lent(String::from("four")));
    let raw: &Raw = "abc".as_ref();
    println!("{raw:?} {:?}", Raw::from("abcde"));
}
