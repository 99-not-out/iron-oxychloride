// A type may have methods of its own that are called what a trait of the library calls
// its: `clone`, `into`, `cmp`, `max`, `eq`. Generic code knows the type by its bounds, and
// calls the trait's; code that names the type calls the type's own.

use std::cmp::Ordering;
use std::fmt::Debug;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Sack(u32);

impl Sack {
    fn clone(&self) -> u8 {
        2
    }
    fn into(self) -> &'static str {
        "own"
    }
    fn cmp(&self, _other: &Sack) -> u8 {
        3
    }
    fn max(self, _other: Sack) -> u8 {
        4
    }
    fn eq(&self, _other: &Sack) -> u8 {
        5
    }
    const LIMIT: u32 = 6;
    fn fresh() -> Sack {
        Sack(7)
    }
}

impl From<Sack> for u64 {
    fn from(sack: Sack) -> u64 {
        sack.0 as u64 + 1000
    }
}

impl Eq for Sack {}

impl PartialOrd for Sack {
    fn partial_cmp(&self, other: &Sack) -> Option<Ordering> {
        Some(Ord::cmp(self, other))
    }
}

impl Ord for Sack {
    fn cmp(&self, other: &Sack) -> Ordering {
        self.0.cmp(&other.0)
    }
}

// A reference is copied where the type behind it is not promised to be Clone,
fn again<T>(of: &T) -> &T {
    of.clone()
}

// and where it is, the value is.
fn twice<T: Clone>(of: &T) -> (T, T) {
    (of.clone(), of.clone())
}

fn converted<T: Into<u64>>(of: T) -> u64 {
    of.into()
}

fn ordered<T: Ord + Copy>(a: T, b: T) -> (Ordering, T) {
    (a.cmp(&b), a.max(b))
}

fn alike<T: PartialEq>(a: &T, b: &T) -> bool {
    a.eq(b)
}

// A trait's own constants and functions, one of each provided, beside the type's.
trait Stock {
    const LIMIT: u32;
    const DOUBLE: u32 = Self::LIMIT * 2;
    fn fresh() -> Self;
    fn limits() -> (u32, u32) {
        (Self::LIMIT, Self::DOUBLE)
    }
    fn restocked() -> Self
    where
        Self: Sized,
    {
        Self::fresh()
    }
}

impl Stock for Sack {
    const LIMIT: u32 = 60;
    fn fresh() -> Sack {
        Sack(70)
    }
}

fn stocked<T: Stock + Debug>() -> (u32, u32, T) {
    (T::LIMIT, T::DOUBLE, T::fresh())
}

// The same of a pair, whose constant is worked out from its parts'.
struct Pair<A, B>(A, B);

impl<A: Stock, B: Stock> Stock for Pair<A, B> {
    const LIMIT: u32 = A::LIMIT + B::LIMIT;
    fn fresh() -> Pair<A, B> {
        Pair(A::fresh(), B::restocked())
    }
}

fn main() {
    let sack = Sack(3);
    println!("{} {:?} {:?}", sack.clone(), again(&sack), twice(&sack));
    println!("{} {}", sack.into(), converted(sack));
    println!("{} {} {:?}", sack.cmp(&Sack(9)), sack.max(Sack(9)), ordered(Sack(1), Sack(2)));
    println!("{} {}", sack.eq(&Sack(3)), alike(&sack, &Sack(3)));
    println!("{:?} {:?}", <Sack as Stock>::limits(), <Sack as Stock>::restocked());
    println!("{:?} {} {:?}", stocked::<Sack>(), Sack::LIMIT, Sack::fresh());
    let pair = <Pair<Sack, Sack> as Stock>::fresh();
    println!("{:?} {:?} {:?}", <Pair<Sack, Sack> as Stock>::limits(), pair.0, pair.1);
}
