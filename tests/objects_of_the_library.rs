//! Trait objects of the library's own traits. Each of them that there are
//! objects of is lent as one here, and what the object's type promises is
//! called on it; of those that there are none of, `tests/refuse/` has some.

use std::any::Any;
use std::borrow::{Borrow, BorrowMut};
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, HashMap};
use std::error::Error;
use std::fmt::{
    self, Binary, Debug, Display, LowerExp, LowerHex, Octal, UpperExp, UpperHex, Write as _,
};
use std::hash::{BuildHasher, Hasher};
use std::io::{self, BufRead, Cursor, Read, Write};
use std::iter::FusedIterator;
use std::ops::*;
use std::rc::Rc;
use std::slice::SliceIndex;

fn any(it: &dyn Any) -> Option<u8> {
    it.downcast_ref::<u8>().copied()
}

fn borrowed(it: &dyn Borrow<str>) -> usize {
    it.borrow().len()
}

fn borrowed_mut(it: &mut dyn BorrowMut<[u8]>) {
    it.borrow_mut()[0] += 1;
}

fn equal(it: &dyn PartialEq<u8>, to: u8) -> bool {
    *it == to
}

fn below(it: &dyn PartialOrd<u8>, than: u8) -> bool {
    *it < than
}

fn as_mut(it: &mut dyn AsMut<[u8]>) {
    it.as_mut().reverse();
}

fn as_ref(it: &dyn AsRef<str>) -> String {
    it.as_ref().to_uppercase()
}

fn error(it: &dyn Error) -> String {
    match it.source() {
        Some(source) => format!("{}, of {}", it, source),
        None => it.to_string(),
    }
}

fn numbers(b: &dyn Binary, o: &dyn Octal, l: &dyn LowerHex, u: &dyn UpperHex) -> String {
    format!("{:b} {:#o} {:x} {:04X}", b, o, l, u)
}

fn powers(l: &dyn LowerExp, u: &dyn UpperExp) -> String {
    format!("{:e} {:E}", l, u)
}

fn printed(d: &dyn Debug, p: &dyn Display) -> String {
    format!("{:?} {:>6}|", d, p)
}

fn written(to: &mut dyn fmt::Write) -> fmt::Result {
    to.write_str("ab")?;
    to.write_char('c')?;
    write!(to, "{}", 4)
}

fn built(by: &dyn BuildHasher<Hasher = DefaultHasher>) -> bool {
    let (mut one, mut two) = (by.build_hasher(), by.build_hasher());
    one.write_u8(1);
    two.write_u8(1);
    one.finish() == two.finish()
}

struct Adding(u64);

impl Hasher for Adding {
    fn write(&mut self, bytes: &[u8]) {
        self.0 += bytes.iter().map(|&byte| byte as u64).sum::<u64>();
    }
    fn finish(&self) -> u64 {
        self.0
    }
}

fn hashed(with: &mut dyn Hasher) -> u64 {
    with.write(&[1, 2, 3]);
    with.write_u16(4);
    with.finish()
}

fn lines(from: &mut dyn BufRead) -> io::Result<Vec<String>> {
    let mut first = String::new();
    from.read_line(&mut first)?;
    let mut all = vec![first.trim_end().to_string()];
    for line in from.lines() {
        all.push(line?);
    }
    Ok(all)
}

fn read(from: &mut dyn Read) -> io::Result<String> {
    let mut start = [0; 2];
    from.read_exact(&mut start)?;
    let mut rest = String::new();
    from.read_to_string(&mut rest)?;
    Ok(format!("{:?} {}", start, rest))
}

fn put(to: &mut dyn Write) -> io::Result<()> {
    to.write_all(b"one ")?;
    writeln!(to, "{}", 2)?;
    to.flush()
}

fn gone_through(it: &mut dyn Iterator<Item = u8>) -> (Option<u8>, u32) {
    (it.next(), it.map(u32::from).sum())
}

fn from_both_ends(it: &mut dyn DoubleEndedIterator<Item = u8>) -> (Option<u8>, Option<u8>) {
    (it.next(), it.next_back())
}

fn how_many(it: &dyn ExactSizeIterator<Item = u8>) -> usize {
    it.len()
}

fn over(it: &mut dyn FusedIterator<Item = u8>) -> bool {
    while it.next().is_some() {}
    it.next().is_none()
}

fn assigned(it: &mut u8) {
    let by: &mut dyn AddAssign<u8> = it;
    *by += 9;
    let by: &mut dyn SubAssign<u8> = it;
    *by -= 1;
    let by: &mut dyn MulAssign<u8> = it;
    *by *= 3;
    let by: &mut dyn DivAssign<u8> = it;
    *by /= 2;
    let by: &mut dyn RemAssign<u8> = it;
    *by %= 100;
}

fn assigned_bits(it: &mut u8) {
    let by: &mut dyn BitOrAssign<u8> = it;
    *by |= 0b1000_0001;
    let by: &mut dyn BitAndAssign<u8> = it;
    *by &= 0b1111_0000;
    let by: &mut dyn BitXorAssign<u8> = it;
    *by ^= 0b0000_0110;
    let by: &mut dyn ShlAssign<u8> = it;
    *by <<= 1;
    let by: &mut dyn ShrAssign<u8> = it;
    *by >>= 2;
}

fn target(it: &dyn Deref<Target = u8>) -> u8 {
    **it
}

fn target_mut(it: &mut dyn DerefMut<Target = u8>) {
    **it += 1;
}

fn at(it: &dyn Index<usize, Output = u8>, n: usize) -> u8 {
    it[n]
}

fn at_name<'a>(it: &'a dyn Index<&'a str, Output = u8>, name: &'a str) -> u8 {
    it[name]
}

fn set(it: &mut dyn IndexMut<usize, Output = u8>, n: usize) {
    it[n] *= 2;
}

fn told(it: &dyn ToString) -> String {
    it.to_string()
}

// Those whose only function takes its value whole: there is the type.
type Unary = (
    Option<Box<dyn Neg<Output = i8>>>,
    Option<Box<dyn Not<Output = u8>>>,
);
type Sums = (
    Box<dyn Add<u8, Output = u8>>,
    Box<dyn Sub<u8, Output = u8>>,
    Box<dyn Mul<u8, Output = u8>>,
    Box<dyn Div<u8, Output = u8>>,
    Box<dyn Rem<u8, Output = u8>>,
);
type Bits = (
    Option<Box<dyn BitAnd<u8, Output = u8>>>,
    Option<Box<dyn BitOr<u8, Output = u8>>>,
    Option<Box<dyn BitXor<u8, Output = u8>>>,
    Option<Box<dyn Shl<u8, Output = u8>>>,
    Option<Box<dyn Shr<u8, Output = u8>>>,
);
type Others = (
    Option<Box<dyn IntoIterator<Item = u8, IntoIter = std::vec::IntoIter<u8>>>>,
    Option<Box<dyn SliceIndex<[u8], Output = u8>>>,
);

#[derive(Debug)]
struct Leak(fmt::Error);

impl Display for Leak {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("a leak")
    }
}

impl Error for Leak {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        Some(&self.0)
    }
}

struct Meter {
    marks: [u8; 3],
    by_name: BTreeMap<&'static str, u8>,
}

impl Index<usize> for Meter {
    type Output = u8;
    fn index(&self, n: usize) -> &u8 {
        &self.marks[n % 3]
    }
}

impl IndexMut<usize> for Meter {
    fn index_mut(&mut self, n: usize) -> &mut u8 {
        &mut self.marks[n % 3]
    }
}

impl Index<&str> for Meter {
    type Output = u8;
    fn index(&self, name: &str) -> &u8 {
        &self.by_name[name]
    }
}

fn main() {
    println!("{:?} {:?}", any(&7u8), any(&7u16));
    println!("{} {}", borrowed(&"ebb"), borrowed(&String::from("flow")));
    let (mut list, mut array) = (vec![1u8, 2, 3], [4u8, 5]);
    borrowed_mut(&mut list);
    borrowed_mut(&mut array);
    println!("{:?} {:?}", list, array);
    println!(
        "{} {} {} {}",
        equal(&3u8, 3),
        equal(&3u8, 4),
        below(&3u8, 4),
        below(&3u8, 3)
    );
    as_mut(&mut list);
    as_mut(&mut array);
    println!(
        "{:?} {:?} {} {}",
        list,
        array,
        as_ref(&"up"),
        as_ref(&String::from("and up"))
    );
    println!("{}; {}", error(&Leak(fmt::Error)), error(&fmt::Error));
    println!(
        "{} {}",
        numbers(&5u8, &8u16, &255i32, &171u64),
        powers(&1500.0f64, &12u32)
    );
    println!("{} {}", printed(&Some("x"), &2.5), printed(&list, &"y"));

    let mut text = String::new();
    println!("{:?} {}", written(&mut text), text);
    println!(
        "{} {}",
        built(&std::hash::RandomState::new()),
        hashed(&mut Adding(10))
    );
    println!("{:?}", lines(&mut Cursor::new("a\nb\nc")).unwrap());
    println!("{:?}", lines(&mut "d\n\ne\n".as_bytes()).unwrap());
    println!(
        "{} {}",
        read(&mut &b"12three"[..]).unwrap(),
        read(&mut &b"1"[..]).is_err()
    );
    let mut out = Vec::new();
    put(&mut out).unwrap();
    println!("{:?}", String::from_utf8_lossy(&out));
    put(&mut io::stdout()).unwrap();

    println!(
        "{:?} {:?}",
        gone_through(&mut (1..5)),
        gone_through(&mut list.iter().copied())
    );
    println!(
        "{:?} {}",
        from_both_ends(&mut list.clone().into_iter()),
        how_many(&array.into_iter())
    );
    println!("{}", over(&mut list.drain(1..)));

    let (mut sum, mut bits) = (40u8, 0b0110_0000u8);
    assigned(&mut sum);
    assigned_bits(&mut bits);
    println!("{} {:08b}", sum, bits);

    let (mut boxed, shared) = (Box::new(8u8), Rc::new(9u8));
    target_mut(&mut boxed);
    println!("{} {}", target(&boxed), target(&shared));

    let mut meter = Meter {
        marks: [1, 2, 3],
        by_name: BTreeMap::from([("low", 4)]),
    };
    set(&mut meter, 4);
    set(&mut list, 0);
    println!(
        "{} {} {}",
        at(&meter, 1),
        at(&list, 0),
        at_name(&meter, "low")
    );
    println!("{} {}", told(&'c'), told(&1.5));

    let (unary, bits, others): (Unary, Bits, Others) = Default::default();
    println!(
        "{} {}",
        unary.0.is_none() && unary.1.is_none(),
        others.0.is_none() && others.1.is_none()
    );
    println!("{}", bits.0.is_none() && bits.4.is_none());
    let sums: Sums = (
        Box::new(1u8),
        Box::new(2u8),
        Box::new(3u8),
        Box::new(4u8),
        Box::new(5u8),
    );
    drop(sums);

    let mut all: HashMap<&str, Box<dyn Debug>> = HashMap::new();
    all.insert("list", Box::new(list));
    all.insert("word", Box::new("w"));
    println!("{:?} {:?}", all["list"], all["word"]);
}
