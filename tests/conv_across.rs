// One value made from another, across the library: `From` and `Into`, `TryFrom` and `TryInto`,
// `FromStr`, and `AsRef`. Each conversion is one that the library has an impl for, and it is asked
// for in every way that a program asks: by the type's name, by `.into()` with the type to come, by
// the trait's own name, as a bound of a generic function, and by `?`.

use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::convert::{Infallible, TryFrom, TryInto};
use std::error::Error;
use std::ffi::{OsStr, OsString};
use std::fmt;
use std::num::{ParseIntError, TryFromIntError};
use std::ops::Add;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::str::FromStr;
use std::sync::Arc;

// a type of the program's with conversions of its own
#[derive(Debug, PartialEq, Clone, Copy)]
struct Knots(u32);

impl From<u8> for Knots {
    fn from(n: u8) -> Self { Knots(n as u32) }
}

impl From<Knots> for u32 {
    fn from(k: Knots) -> u32 { k.0 }
}

impl TryFrom<i64> for Knots {
    type Error = String;
    fn try_from(n: i64) -> Result<Self, String> {
        if n < 0 { Err(format!("{} is astern", n)) } else { Ok(Knots(n as u32)) }
    }
}

impl FromStr for Knots {
    type Err = ParseIntError;
    fn from_str(text: &str) -> Result<Self, ParseIntError> {
        Ok(Knots(text.trim_end_matches("kn").parse()?))
    }
}

#[derive(Debug)]
enum Fault {
    Unread(ParseIntError),
    Narrow(TryFromIntError),
    Said(String),
}

impl fmt::Display for Fault {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Fault::Unread(e) => write!(f, "unread: {}", e),
            Fault::Narrow(e) => write!(f, "narrow: {}", e),
            Fault::Said(text) => write!(f, "said: {}", text),
        }
    }
}

impl Error for Fault {}

impl From<ParseIntError> for Fault {
    fn from(e: ParseIntError) -> Self { Fault::Unread(e) }
}

impl From<TryFromIntError> for Fault {
    fn from(e: TryFromIntError) -> Self { Fault::Narrow(e) }
}

impl From<&str> for Fault {
    fn from(text: &str) -> Self { Fault::Said(text.to_string()) }
}

// generic over what the conversion is
fn widened<T: Into<i64>>(n: T) -> i64 { n.into() }

// a kind of number that is made From a small one: what a number written in something generic
// is, follows from that
trait Tally: Copy + Add<Output = Self> + From<u8> + fmt::Debug {}

impl Tally for i16 {}
impl Tally for u32 {}
impl Tally for f32 {}
impl Tally for f64 {}

fn start<T: Tally>() -> T { 0.into() }

fn grown<T: Tally>(by: T) -> T {
    let unit: T = 1.into();
    by + unit + T::from(2)
}

fn made<T: From<u8> + fmt::Debug>(n: u8) -> String { format!("{:?}", T::from(n)) }

fn tried<T>(n: i64) -> String
where
    T: TryFrom<i64> + fmt::Debug,
    T::Error: fmt::Debug,
{
    format!("{:?}", T::try_from(n))
}

fn narrowed<T: TryInto<u8>>(n: T) -> Option<u8> { n.try_into().ok() }

fn read<T: FromStr>(text: &str) -> Option<T> { text.parse().ok() }

fn named(text: impl Into<String>) -> String {
    let mut name: String = text.into();
    name.push('!');
    name
}

fn length<S: AsRef<str>>(text: S) -> usize { text.as_ref().len() }

fn total<B: AsRef<[u8]>>(bytes: B) -> u32 { bytes.as_ref().iter().map(|b| *b as u32).sum() }

fn doubled<R: AsMut<[u8]>>(mut row: R) -> R {
    for b in row.as_mut().iter_mut() {
        *b *= 2;
    }
    row
}

fn last_part<P: AsRef<Path>>(at: P) -> String {
    at.as_ref().file_name().map(|name| name.to_string_lossy().to_string()).unwrap_or_default()
}

// `?` passes an error on as it is, or makes the function's own from it
fn speed(text: &str) -> Result<u8, Fault> {
    let wide: i64 = text.parse()?;
    if wide == 13 {
        return Err("unlucky".into());
    }
    let small = u8::try_from(wide)?;
    Ok(small)
}

fn logged(text: &str) -> Result<u8, Box<dyn Error>> {
    let wide: i32 = text.parse()?;
    if wide == 0 {
        return Err("becalmed".into());
    }
    if wide == 1 {
        return Err(Box::new(Fault::Said(String::from("one"))));
    }
    let small = u8::try_from(wide)?;
    let knots = speed(text)?;
    Ok(small.max(knots))
}

fn numbers() {
    // a number From one that it holds every value of, and From a bool
    let a = i64::from(7u8) + i64::from(-7i32) + i64::from(true);
    let b: u64 = 7u32.into();
    let c: f64 = 7i32.into();
    let d = f64::from(1.5f32) + f64::from(3u16);
    let e: i128 = i64::MIN.into();
    let f = usize::from(200u8) + usize::from(false);
    let g: u8 = u8::from(true);
    println!("{} {} {} {} {} {} {}", a, b, c, d, e, f, g);
    // a char, and the numbers that hold one
    let h = u32::from('a');
    let i: char = 98u8.into();
    let j = char::from(99u8);
    let k: u64 = 'd'.into();
    println!("{} {} {} {}", h, i, j, k);
    // anything From itself
    let l = u8::from(5u8);
    let m: String = String::from("same").into();
    let n: Knots = Knots(4).into();
    println!("{} {} {:?}", l, m, n);
    // by the trait's name
    let o: u32 = From::from(9u16);
    let p: i64 = Into::into(9u8);
    let q = <u64 as From<u32>>::from(9);
    println!("{} {} {}", o, p, q);
    println!("{} {} {}", widened(3u8), widened(-3i16), widened(true));
    println!("{} {} {}", made::<u32>(8), made::<f64>(8), made::<Knots>(8));
    // a number written where a type parameter is wanted
    println!("{:?} {:?} {:?}", start::<i16>(), start::<u32>(), start::<f32>());
    println!("{:?} {:?} {:?} {:?}", grown(4i16), grown(4u32), grown(0.5f32), grown(0.25f64));
}

fn texts() {
    let a = String::from("oak");
    let b: String = "elm".into();
    let c = String::from('x');
    let d: String = 'y'.into();
    let e: Box<str> = "ash".into();
    let f: Rc<str> = Rc::from("yew");
    let g: Arc<str> = String::from("fir").into();
    let h = String::from(e.clone());
    println!("{} {} {} {} {} {} {} {}", a, b, c, d, e, f, g, h);
    let i: Vec<u8> = "ab".into();
    let j = Vec::from(String::from("cd"));
    let k: Vec<u8> = Vec::from("ef");
    println!("{:?} {:?} {:?}", i, j, k);
    let l = PathBuf::from("deck/log.txt");
    let m: PathBuf = String::from("hold").into();
    let n: OsString = "keel".into();
    let o = OsString::from(String::from("mast"));
    let p = PathBuf::from(&a);
    let q: PathBuf = OsString::from("spar").into();
    let r: OsString = l.clone().into();
    println!("{:?} {:?} {:?} {:?} {:?} {:?} {:?}", l, m, n, o, p, q, r);
    println!("{} {}", named("oak"), named(String::from("elm")));
    println!("{} {} {}", length("oak"), length(String::from("elms")), length(&a));
    println!("{} {} {}", total("ab"), total(vec![1u8, 2]), total([3u8, 4]));
    // and what is seen to be changed: a row as a slice, text as a str
    let mut marks = vec![1u8, 2, 3];
    {
        let seen: &mut [u8] = marks.as_mut();
        seen[0] = 9;
        seen.reverse();
    }
    let mut pair = [4u8, 5];
    {
        let seen: &mut [u8] = pair.as_mut();
        seen[1] = 7;
    }
    let mut word = String::from("oak");
    {
        let seen: &mut str = word.as_mut();
        seen.make_ascii_uppercase();
    }
    println!("{:?} {:?} {} {:?} {:?}", marks, pair, word, doubled(vec![1u8, 2]), doubled([3u8, 4]));
    println!("{} {} {}", last_part("deck/log.txt"), last_part(&l), last_part(String::from("a/b")));
    let s: &OsStr = n.as_ref();
    let t: &Path = "deck".as_ref();
    let u: &[u8] = a.as_ref();
    let v: &str = a.as_ref();
    println!("{:?} {:?} {:?} {}", s, t, u, v);
}

fn rows() {
    let a = Vec::from([1u8, 2, 3]);
    let b: Vec<u8> = [4u8, 5].into();
    let c: Vec<u8> = (&[6u8, 7][..]).into();
    let d = Vec::from(&[8u8, 9]);
    println!("{:?} {:?} {:?} {:?}", a, b, c, d);
    let e = VecDeque::from(vec![1, 2, 3]);
    let f: VecDeque<u8> = [4, 5].into();
    let g: Vec<i32> = e.clone().into();
    let h = Vec::from(f.clone());
    println!("{:?} {:?} {:?} {:?}", e, f, g, h);
    let i = BinaryHeap::from(vec![3, 9, 4]);
    let j: BinaryHeap<u8> = [2, 8].into();
    let k = Vec::from(j.clone());
    println!("{:?} {:?} {}", i.peek(), j.into_sorted_vec(), k.len());
    let l = LinkedList::from([1, 2]);
    let m = HashSet::from([7, 7, 8]);
    let n = BTreeSet::from([3, 1, 2]);
    let o = HashMap::from([("oak", 1), ("elm", 2)]);
    let p: BTreeMap<&str, i32> = [("yew", 3), ("ash", 4)].into();
    println!("{:?} {} {:?} {} {:?}", l, m.len(), n, o["elm"], p);
    let q: Box<[u8]> = vec![1, 2].into();
    let r: Rc<[u8]> = Rc::from(vec![3, 4]);
    let s: Vec<u8> = q.clone().into();
    println!("{:?} {:?} {:?}", q, r, s);
}

fn holders() {
    let a = Option::from(5u8);
    let b: Option<&str> = "oak".into();
    let c = Box::from(6u8);
    let d: Rc<String> = String::from("elm").into();
    let e: Arc<u8> = Arc::from(7);
    let f = std::cell::RefCell::from(8u8);
    let g: std::cell::Cell<u8> = 9.into();
    let h = std::sync::Mutex::from(String::from("yew"));
    println!("{:?} {:?} {} {} {} {:?} {} {}", a, b, c, d, e, f, g.get(), h.lock().unwrap());
    let i: Box<dyn Error> = "by text".into();
    let j: Box<dyn Error> = String::from("by a string").into();
    let k: Box<dyn Error> = Fault::Said(String::from("by an error")).into();
    let l = Box::<dyn Error>::from("by the name");
    println!("{} / {} / {} / {}", i, j, k, l);
    let m = std::io::Error::from(std::io::ErrorKind::NotFound);
    println!("{:?}", m.kind());
}

fn trying() {
    // a number that may not fit
    let a = u8::try_from(200i32);
    let b = u8::try_from(300i32);
    let c: Result<i8, _> = 200u8.try_into();
    let d: Result<u16, TryFromIntError> = (-1i64).try_into();
    println!("{:?} {:?} {:?} {:?}", a, b, c, d);
    // one that is sure to: the error of that is one that there is no value of
    let e: Result<i64, Infallible> = i64::try_from(7i32);
    let f = u32::try_from(7u8).unwrap();
    let g: Result<u8, Infallible> = 7u8.try_into();
    println!("{:?} {} {:?}", e, f, g);
    // a char and a number
    let h = char::try_from(97u32);
    let i = char::try_from(0xD800u32);
    let j = u8::try_from('a');
    let k = u8::try_from('é').is_ok();
    let l = u8::try_from('€');
    println!("{:?} {:?} {:?} {} {:?}", h, i, j, k, l);
    if let Err(e) = i { println!("{}", e); }
    if let Err(e) = l { println!("{}", e); }
    // a bool and a number
    let m = bool::try_from(1u8);
    let n = bool::try_from(2i32).is_err();
    println!("{:?} {}", m, n);
    // a type of the program's
    let o = Knots::try_from(12i64);
    let p: Result<Knots, _> = (-3i64).try_into();
    let q = Knots::try_from(5u8);
    println!("{:?} {:?} {:?}", o, p, q);
    println!("{} {} {}", tried::<u8>(7), tried::<u8>(700), tried::<Knots>(-1));
    println!("{} {}", tried::<i64>(7), tried::<i128>(-7));
    println!("{:?} {:?} {:?}", narrowed(7u32), narrowed(700u32), narrowed(-7i8));
}

fn reading() {
    let a = "true".parse::<bool>();
    let b = "yes".parse::<bool>();
    let c: Result<char, _> = "x".parse();
    let d = "".parse::<char>();
    let e = "xy".parse::<char>();
    println!("{:?} {:?} {:?} {:?} {:?}", a, b, c, d, e);
    if let Err(e) = b { println!("{}", e); }
    if let Err(e) = d { println!("{}", e); }
    if let Err(e) = e { println!("{}", e); }
    let f = "larch".parse::<String>();
    let g: Result<PathBuf, Infallible> = "deck/log".parse();
    let h = "keel".parse::<OsString>().unwrap();
    println!("{:?} {:?} {:?}", f, g, h);
    let i = bool::from_str("false");
    let j = u8::from_str("77");
    let k = f64::from_str("2.5");
    let l = Knots::from_str("12kn");
    let m: Knots = "9kn".parse().unwrap();
    println!("{:?} {:?} {:?} {:?} {:?}", i, j, k, l, m);
    println!("{:?} {:?} {:?}", read::<u8>("7"), read::<u8>("x"), read::<bool>("true"));
    println!("{:?} {:?} {:?}", read::<Knots>("3kn"), read::<char>("q"), read::<String>("pine"));
}

fn main() {
    numbers();
    texts();
    rows();
    holders();
    trying();
    reading();
    for text in ["7", "x", "300", "13"] {
        match speed(text) {
            Ok(n) => println!("{}", n),
            Err(fault) => println!("{} / {:?}", fault, fault),
        }
    }
    for text in ["7", "x", "300", "0", "1", "13"] {
        match logged(text) {
            Ok(n) => println!("{}", n),
            Err(error) => println!("{}", error),
        }
    }
    let knots: u32 = Knots(11).into();
    println!("{}", knots + u32::from(Knots(1)));
}
