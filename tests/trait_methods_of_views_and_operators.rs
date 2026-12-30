// The traits that say what a thing can be seen as, what it leads to, what an
// operator does, what is gone through and what is read and written: each
// method of theirs called after a dot, by the path of the trait, and in a body
// that knows the bound and no more.

use std::borrow::{Borrow, BorrowMut};
use std::cell::RefCell;
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, VecDeque};
use std::error::Error;
use std::ffi::OsStr;
use std::fmt;
use std::hash::Hasher;
use std::io::{self, BufRead, Cursor, Read, Write};
use std::ops::{Add, BitAnd, BitOr, Deref, DerefMut, Div, Mul, Neg, Not, Rem, Shl, Sub};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::Duration;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Knots(f64);

impl Add for Knots {
    type Output = Knots;
    fn add(self, other: Knots) -> Knots {
        Knots(self.0 + other.0)
    }
}

impl Mul<u32> for Knots {
    type Output = f64;
    fn mul(self, hours: u32) -> f64 {
        self.0 * hours as f64
    }
}

struct Label(String, Vec<u8>);

impl AsRef<str> for Label {
    fn as_ref(&self) -> &str {
        &self.0
    }
}

impl AsRef<[u8]> for Label {
    fn as_ref(&self) -> &[u8] {
        &self.1
    }
}

impl AsMut<Vec<u8>> for Label {
    fn as_mut(&mut self) -> &mut Vec<u8> {
        &mut self.1
    }
}

#[derive(Debug)]
struct Leak {
    cause: Option<Box<dyn Error>>,
}

impl fmt::Display for Leak {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "a leak")
    }
}

impl Error for Leak {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        self.cause.as_deref()
    }
}

struct Pump(u8);

impl Read for Pump {
    fn read(&mut self, into: &mut [u8]) -> io::Result<usize> {
        let mut count = 0;
        while count < into.len() && self.0 > 0 {
            into[count] = b'a' + self.0;
            self.0 -= 1;
            count += 1;
        }
        Ok(count)
    }
}

fn letters(of: impl AsRef<str>) -> usize {
    of.as_ref().len()
}

fn names<P: AsRef<Path>>(of: &P) -> Vec<String> {
    of.as_ref()
        .iter()
        .map(|name| name.to_string_lossy().to_string())
        .collect()
}

fn found<K: Borrow<str>>(among: &[K], name: &str) -> Option<usize> {
    among.iter().position(|k| k.borrow() == name)
}

fn total<T: Add<Output = T> + Copy>(all: &[T], none: T) -> T {
    all.iter().fold(none, |sum, x| sum.add(*x))
}

fn drained<R: Read>(mut from: R) -> String {
    let mut text = String::new();
    from.read_to_string(&mut text).unwrap();
    text
}

fn second_line<R: BufRead>(from: R) -> String {
    from.lines().nth(1).unwrap().unwrap()
}

fn twice<W: Write>(to: &mut W, text: &str) -> io::Result<()> {
    to.write_all(text.as_bytes())?;
    to.by_ref().write_all(text.as_bytes())?;
    to.flush()
}

fn gathered<C: Default + Extend<u8>>(more: &[u8]) -> C {
    let mut made = C::default();
    made.extend(more.iter().copied());
    made.extend(vec![9]);
    made
}

fn counted<I: IntoIterator>(of: I) -> usize {
    of.into_iter().count()
}

fn main() {
    // what a thing is seen as
    let text = String::from("brig");
    let seen: &str = text.as_ref();
    let bytes: &[u8] = text.as_ref();
    let path: &Path = text.as_ref();
    let os: &OsStr = "sloop".as_ref();
    println!("{} {:?} {:?} {:?}", seen, bytes, path, os);
    println!(
        "{} {}",
        AsRef::<str>::as_ref(&text).len(),
        AsRef::<[u8]>::as_ref("yawl")[0]
    );
    let mut label = Label("hold".to_string(), vec![1, 2]);
    println!("{} {}", letters(&label), letters("ketch"));
    label.as_mut().push(3);
    let raw: &[u8] = label.as_ref();
    println!("{:?} {:?}", raw, AsRef::<[u8]>::as_ref(&&label));
    let mut row = vec![3, 1, 2];
    AsMut::<[i32]>::as_mut(&mut row).sort();
    let part: &mut [i32] = row.as_mut();
    part[0] = 7;
    println!("{:?} {:?}", row, names(&PathBuf::from("a/b")));
    println!("{:?} {:?}", names(&"c/d/e"), names(&&Path::new("f")));
    println!(
        "{:?} {:?}",
        found(&["fore", "main"], "main"),
        found(&[String::from("jib")], "gaff")
    );
    let lent: &str = Borrow::borrow(&text);
    let whole: &String = text.borrow();
    println!("{} {}", lent, whole);
    let ends: &mut [i32] = row.borrow_mut();
    ends[2] = 0;
    println!("{:?}", row);

    // what it leads to
    let shared = Rc::new(vec![1u8, 2, 3]);
    let kept = RefCell::new(vec![4u8]);
    println!(
        "{} {} {}",
        shared.deref().len(),
        Deref::deref(&text).len(),
        Box::new(5).deref()
    );
    kept.borrow_mut().deref_mut().push(6);
    println!("{:?} {}", kept.borrow().deref(), Deref::deref(&&8));
    let mut boxed = Box::new(1);
    *boxed.deref_mut() += 1;
    *DerefMut::deref_mut(&mut boxed) += 1;
    println!("{}", boxed);

    // what an operator does
    println!(
        "{} {} {} {}",
        3.add(4),
        7u8.sub(2),
        2.5f64.mul(2.0),
        9.div(2)
    );
    println!(
        "{} {} {} {}",
        9.rem(4),
        6.bitand(3),
        true.bitor(false),
        1u8.shl(3)
    );
    println!(
        "{} {} {} {}",
        4i32.neg(),
        (-2.5f64).neg(),
        1u8.not(),
        true.not()
    );
    println!("{} {}", Add::add(&3, 4), Neg::neg(5));
    println!(
        "{:?} {}",
        [1, 2, 3].into_iter().fold(0, Add::add),
        [2, 5].into_iter().fold(1, Mul::mul)
    );
    println!(
        "{} {}",
        text.clone().add("antine"),
        Add::add(String::from("top"), "sail")
    );
    println!(
        "{:?} {}",
        Knots(1.5).add(Knots(2.0)),
        Mul::mul(Knots(1.5), 4)
    );
    println!(
        "{:?} {}",
        total(&[Knots(1.0), Knots(0.5)], Knots(0.0)),
        total(&[1, 2, 3], 0)
    );
    println!("{:?}", Duration::from_secs(2).add(Duration::from_millis(5)));
    let (one, two) = (BTreeSet::from([1, 2]), BTreeSet::from([2, 3]));
    println!(
        "{:?} {:?} {:?}",
        (&one).bitor(&two),
        (&one).bitand(&two),
        Sub::sub(&one, &two)
    );

    // what is gone through, and what is put in
    println!(
        "{} {} {}",
        counted(vec![1, 2]),
        counted(&[1, 2, 3]),
        counted(Some(4))
    );
    println!("{} {}", counted(1..5), counted(&HashMap::from([(1, 'a')])));
    println!(
        "{:?}",
        IntoIterator::into_iter(vec![5, 6])
            .rev()
            .collect::<Vec<_>>()
    );
    for n in (&mut row).into_iter() {
        *n += 1;
    }
    println!(
        "{:?} {:?}",
        row,
        Some(3).into_iter().chain(None).collect::<Vec<i32>>()
    );
    println!(
        "{:?} {:?}",
        gathered::<Vec<u8>>(&[1]),
        gathered::<VecDeque<u8>>(&[2, 3])
    );
    println!(
        "{:?} {:?}",
        gathered::<BTreeSet<u8>>(&[9, 1]),
        gathered::<BinaryHeap<u8>>(&[4]).into_sorted_vec()
    );
    let mut ledger: BTreeMap<String, u8> = BTreeMap::new();
    ledger.extend([("tar".to_string(), 1)]);
    Extend::extend(&mut ledger, vec![("oil".to_string(), 2)]);
    let mut hashed: HashSet<char> = HashSet::new();
    hashed.extend("aab".chars());
    let mut long = String::new();
    long.extend(['a', 'b']);
    long.extend(["cd", "ef"]);
    long.extend(vec![String::from("g")]);
    println!("{:?} {} {}", ledger, hashed.len(), long);

    // what is read, and what is written
    println!("{} {}", drained(Pump(3)), drained(&b"bilge"[..]));
    println!(
        "{} {}",
        second_line(&b"one\ntwo\n"[..]),
        second_line(Cursor::new("x\ny"))
    );
    let mut pump = Pump(4);
    let mut two_bytes = [0; 2];
    println!(
        "{} {:?}",
        Read::read(&mut pump, &mut two_bytes).unwrap(),
        two_bytes
    );
    println!(
        "{:?}",
        pump.by_ref()
            .bytes()
            .map(|b| b.unwrap())
            .collect::<Vec<u8>>()
    );
    println!(
        "{:?}",
        BufRead::split(&b"a,b"[..], b',')
            .map(|p| p.unwrap())
            .collect::<Vec<_>>()
    );
    let mut out: Vec<u8> = Vec::new();
    twice(&mut out, "ho").unwrap();
    Write::write_all(&mut out, b"!").unwrap();
    println!("{}", String::from_utf8_lossy(&out));

    // what a hasher is fed, and where an error came from
    let (mut a, mut b) = (DefaultHasher::new(), DefaultHasher::new());
    a.write_u16(258);
    b.write(&[2, 1]);
    println!(
        "{} {}",
        a.finish() == b.finish(),
        Hasher::finish(&a) == DefaultHasher::new().finish()
    );
    let deep = Leak {
        cause: Some(Box::new("x".parse::<u8>().unwrap_err())),
    };
    println!("{:?}", deep.source().map(|e| e.to_string()));
    let above: Box<dyn Error> = Box::new(Leak {
        cause: Some(Box::new(deep)),
    });
    println!(
        "{}",
        above
            .source()
            .and_then(|e| e.source())
            .map_or(0, |e| e.to_string().len())
    );
    println!("{}", "y".parse::<i32>().unwrap_err().source().is_none());
}
