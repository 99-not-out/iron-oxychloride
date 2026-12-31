//! What is known of an associated type: what the trait asks of it, and what an
//! `impl` for every type that has a trait makes of it.

use std::any::type_name;
use std::borrow::{Borrow, Cow};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::ops::{Add, Index, Mul, Range};

// `Owned` can be borrowed as the type that it is owned from: `ToOwned` says so

enum Cargo<'a, T: ToOwned + ?Sized> {
    Lent(&'a T),
    Kept(<T as ToOwned>::Owned),
}

impl<T: ToOwned + ?Sized> Cargo<'_, T> {
    fn seen(&self) -> &T {
        match self {
            Cargo::Lent(held) => held,
            Cargo::Kept(held) => held.borrow(),
        }
    }

    fn kept(self) -> T::Owned {
        match self {
            Cargo::Lent(held) => held.to_owned(),
            Cargo::Kept(held) => held,
        }
    }
}

struct Rows<T: ToOwned + ?Sized> {
    rows: Vec<T::Owned>,
}

impl<T: ToOwned + ?Sized> Rows<T> {
    fn of(parts: &[&T]) -> Rows<T> {
        Rows {
            rows: parts.iter().copied().map(ToOwned::to_owned).collect(),
        }
    }

    fn get(&self, at: usize) -> Option<&T> {
        self.rows.get(at).map(Borrow::borrow)
    }

    fn iter(&self) -> impl Iterator<Item = &T> {
        (0..self.rows.len()).map(|at| self.get(at).expect("it is there"))
    }
}

fn as_seen<T: ToOwned + ?Sized>(held: &Cow<'_, T>) -> usize
where
    T: Measured,
{
    let whole: &T = held.as_ref();
    whole.measure()
}

// what every `Measured` type is seen as is that type

trait Measured {
    fn measure(&self) -> usize;
    fn halves(&self) -> (&Self, &Self);
}

impl Measured for str {
    fn measure(&self) -> usize {
        self.len()
    }
    fn halves(&self) -> (&str, &str) {
        self.split_at(self.len() / 2)
    }
}

impl Measured for [u8] {
    fn measure(&self) -> usize {
        self.len()
    }
    fn halves(&self) -> (&[u8], &[u8]) {
        self.split_at(self.len() / 2)
    }
}

trait Seen {
    type As: Measured + ?Sized;
    fn seen(&self) -> &Self::As;
}

impl<T: Measured + ?Sized> Seen for T {
    type As = T;
    fn seen(&self) -> &T {
        self
    }
}

impl Seen for String {
    type As = str;
    fn seen(&self) -> &str {
        self
    }
}

fn halved<'x, T: Seen + ?Sized>(of: &'x T) -> Vec<&'x T::As> {
    let whole = of.seen();
    let (one, other) = whole.halves();
    let mut found = vec![again(one)];
    found.push(again(other));
    found.extend(longer(whole, one));
    found
}

fn again<T: Seen + ?Sized>(of: &T) -> &T::As {
    of.seen()
}

fn longer<'x, T: Seen + ?Sized>(one: &'x T, other: &'x T) -> Option<&'x T::As> {
    (one.seen().measure() > other.seen().measure()).then(|| one.seen())
}

// what a row is of, by its `Index`

fn first_two<R>(row: &R) -> (u64, &'static str)
where
    R: Index<usize> + ?Sized,
    R::Output: Hash,
{
    let mut state = DefaultHasher::new();
    row[0].hash(&mut state);
    let first = state.finish();
    let mut state = DefaultHasher::new();
    row[1].hash(&mut state);
    (first ^ state.finish(), type_name::<R::Output>())
}

fn alike<A, B>(one: &A, other: &B, len: usize) -> usize
where
    A: Index<usize> + ?Sized,
    B: Index<usize> + ?Sized,
    B::Output: PartialEq<A::Output>,
{
    (0..len).filter(|&at| other[at] == one[at]).count()
}

fn of_a_part<R: Index<Range<usize>> + ?Sized>(_: &R) -> &'static str {
    type_name::<R::Output>()
}

fn blank<R>(_: &R) -> R::Output
where
    R: Index<usize> + ?Sized,
    R::Output: Default + Sized,
{
    <R::Output as Default>::default()
}

// of two traits that both have an Output, it is the one that is asked for

#[derive(Clone, Copy, Debug)]
struct Along(i32, i32);

impl Add for Along {
    type Output = Along;
    fn add(self, other: Along) -> Along {
        Along(self.0 + other.0, self.1 + other.1)
    }
}

impl Mul for Along {
    type Output = i32;
    fn mul(self, other: Along) -> i32 {
        self.0 * other.0 + self.1 * other.1
    }
}

impl Mul<i32> for Along {
    type Output = Along;
    fn mul(self, by: i32) -> Along {
        Along(self.0 * by, self.1 * by)
    }
}

fn squared<T: Mul + Copy>(one: T) -> T::Output {
    let made: T::Output = one * one;
    made
}

fn doubled<T: Add + Copy>(one: T) -> T::Output {
    let made: T::Output = one + one;
    made
}

fn thrice<T: Mul<i32>>(one: T) -> T::Output {
    let made: T::Output = one * 3;
    made
}

struct Kept<T: Mul>(T, Option<T::Output>);

impl<T: Mul + Copy> Kept<T> {
    fn fill(&mut self) -> &'static str {
        let made: T::Output = self.0 * self.0;
        self.1 = Some(made);
        type_name::<T::Output>()
    }
}

fn main() {
    let lent: Cargo<str> = Cargo::Lent("tar");
    let kept: Cargo<str> = Cargo::Kept(String::from("oakum"));
    println!("{} {}", lent.seen(), kept.seen().len());
    println!("{} {}", lent.kept(), kept.kept());
    let kept: Cargo<[u8]> = Cargo::Kept(vec![1, 2]);
    println!("{:?}", kept.seen());
    println!("{:?}", kept.kept());

    let rows: Rows<str> = Rows::of(&["a", "bc"]);
    println!("{:?} {:?}", rows.get(1), rows.get(2));
    println!("{:?}", rows.iter().map(str::len).collect::<Vec<_>>());
    println!("{}", as_seen::<str>(&Cow::Borrowed("rope")));

    println!("{:?}", halved("abcde"));
    println!("{:?}", halved(&String::from("xyz")));
    println!("{:?}", halved(&[1u8, 2, 3][..]));

    println!("{:?}", first_two(&[1u8, 1][..]));
    println!("{:?}", first_two(&vec!["a", "a"]).1);
    println!("{:?}", first_two(&[3i64, 3]).1);
    println!("{}", alike(&[1, 2, 3][..], &vec![1, 5, 3], 3));
    println!(
        "{}",
        alike(&["a", "b"], &[String::from("a"), String::new()], 2)
    );
    println!("{} {}", of_a_part("abc"), of_a_part(&vec![1u8]));
    println!("{} {:?}", blank(&[1u8][..]), blank(&vec!["x"]));

    let along = Along(1, 2);
    println!(
        "{} {:?} {:?}",
        squared(along),
        doubled(along),
        thrice(along)
    );
    let mut kept = Kept(along, None);
    println!("{} {:?}", kept.fill(), kept.1);
    println!("{} {} {}", squared(1.5), doubled(4u8), thrice(5));
}
