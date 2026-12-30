// The library's errors that are not Copy are gone once they have been handed over, as a String
// is: what a number is not read from, and what a path does not begin with.

use std::num::{ParseFloatError, ParseIntError};
use std::path::{Path, StripPrefixError};

fn logged(e: ParseIntError) -> String { e.to_string() }

fn unread(text: &str) -> String {
    let e: ParseIntError = text.parse::<u8>().unwrap_err();
    let first = logged(e);
    let second = logged(e);
    first + &second
}

fn unfloated(text: &str) -> (ParseFloatError, ParseFloatError) {
    let e = text.parse::<f64>().unwrap_err();
    let kept = e;
    (kept, e)
}

fn unprefixed(at: &Path) -> usize {
    let e: StripPrefixError = at.strip_prefix("/nowhere").unwrap_err();
    let a = e;
    let b = e;
    a.to_string().len() + b.to_string().len()
}

fn both(text: &str) -> bool {
    let r: Result<u8, ParseIntError> = text.parse();
    let a = r;
    let b = r;
    a.is_ok() && b.is_ok()
}

fn main() {
    println!("{} {:?} {} {}", unread("x"), unfloated("y"), unprefixed(Path::new("/here")), both("7"));
}
