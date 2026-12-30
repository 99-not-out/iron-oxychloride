// One value made from another where the library, or the program, has no conversion for the two
// types: `.into()`, `T::from`, `.try_into()`, `T::try_from`, `.parse()`, and an argument that is
// to be `Into` something. rustc says each where the conversion is asked for, as the `From` or
// `TryFrom` that is missing, and goes on with the function.

use std::convert::TryFrom;
use std::convert::TryInto;
use std::error::Error;
use std::fmt;
use std::path::PathBuf;

struct Pebble;

#[derive(Debug)]
struct Gauge(u8);

impl From<u8> for Gauge {
    fn from(level: u8) -> Self { Gauge(level) }
}

// made from whatever can be shown
struct Label(String);

impl<T: fmt::Display> From<T> for Label {
    fn from(shown: T) -> Self { Label(shown.to_string()) }
}

struct Depth { fathoms: u16, marks: Vec<u8> }

fn sounding() -> u16 { 40 }

fn named(text: impl Into<String>) -> String { text.into() }

fn widened<T: Into<i64>>(n: T) -> i64 { n.into() }

fn stored<P: Into<PathBuf>>(at: P) -> PathBuf { at.into() }

// a number into a narrower one, by each kind of thing that has the number
fn narrowed(lead: u16, depth: Depth) {
    let a: u8 = lead.into();
    let b: u8 = sounding().into();
    let c: u8 = depth.fathoms.into();
    let d: u8 = (lead + 1).into();
    let e: u8 = 300u16.into();
    let f: i8 = 200u8.into();
    let g: u32 = (-1i32).into();
    let h: f32 = 7i64.into();
    let i: usize = 7u32.into();
    let _ = (a, b, c, d, e, f, g, h, i);
}

// into a type of the program that is made from nothing, or from something else
fn unmade(lead: u16, depth: Depth) {
    let a: Pebble = lead.into();
    let b: Pebble = depth.marks.into();
    let c: Pebble = "shingle".into();
    let d: Pebble = String::new().into();
    let e: Pebble = [1u8, 2].into();
    let f: Pebble = (1u8, 'x').into();
    let g: Pebble = 2.5.into();
    let h: Pebble = 9.into();
    let i: Pebble = Some(3u8).into();
    let j: Pebble = (&lead).into();
    let k: Gauge = 3u16.into();
    let l: Gauge = "low".into();
    let m: Label = Pebble.into();
    let _ = (a, b, c, d, e, f, g, h, i, j, k, l, m);
}

// between the library's own types
fn unrelated(text: String, row: Vec<u8>) {
    let a: Vec<u8> = 5u8.into();
    let b: String = 5u8.into();
    let c: u8 = 'x'.into();
    let d: char = 120u32.into();
    let e: String = row.into();
    let f: bool = 1u8.into();
    let g: PathBuf = 5u8.into();
    let h: Option<String> = 5u8.into();
    let i: Box<dyn Error> = Pebble.into();
    let j: Vec<String> = text.into();
    let _ = (a, b, c, d, e, f, g, h, i, j);
}

// by the name of the type that is to be made
fn called() {
    let a = String::from(5);
    let b = i64::from(1.5);
    let c = u8::from(7u16);
    let d = f32::from(7i32);
    let e = char::from(120u32);
    let f = Gauge::from("low");
    let g = Gauge::from(3u16);
    let h = Label::from(Pebble);
    let i = Vec::<u8>::from(5u8);
    let j = PathBuf::from(5u8);
    let k = <Box<dyn Error>>::from(Pebble);
    let _ = (a, b, c, d, e, f, g, h, i, j, k);
}

// given where something that is `Into` a type is asked for
fn given() {
    let a = named(5);
    let b = named(Pebble);
    let c = widened(2.5);
    let d = widened(Pebble);
    let e = widened(7u64);
    let f = stored(5u8);
    let _ = (a, b, c, d, e, f);
}

// tried: there is no conversion to try
fn tried(lead: u16, depth: Depth) {
    let a: Result<Pebble, _> = lead.try_into();
    let b: Result<Pebble, _> = depth.marks.try_into();
    let c: Result<u8, _> = Pebble.try_into();
    let d: Result<u8, _> = 2.5f32.try_into();
    let e: Result<Gauge, _> = 2.5f32.try_into();
    let f = u8::try_from(Pebble);
    let g = u8::try_from(2.5f32);
    let h = Gauge::try_from("low");
    let i = char::try_from(7i64);
    let _ = (a, b, c, d, e, f, g, h, i);
}

// read from text
fn read() {
    let a = "7".parse::<Pebble>();
    let b: Result<Pebble, _> = "7".parse();
    let c = "7".parse::<Gauge>();
    let d = "7".parse::<Vec<u8>>();
    let e = "7".parse::<&str>();
    let _ = (a, b, c, d, e);
}

fn main() {
    narrowed(1, Depth { fathoms: 2, marks: Vec::new() });
    unmade(1, Depth { fathoms: 2, marks: Vec::new() });
    unrelated(String::new(), Vec::new());
    called();
    given();
    tried(1, Depth { fathoms: 2, marks: Vec::new() });
    read();
}
