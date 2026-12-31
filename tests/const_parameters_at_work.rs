// What const parameters are most used for: a row of a fixed capacity, numbers
// modulo one that is known, a door that is open or shut by its type, grids,
// what a macro writes for each of several sizes.

use std::array;
use std::collections::HashMap;
use std::fmt;
use std::iter::Sum;
use std::ops::{Add, AddAssign, Index, IndexMut, Mul, Neg, Sub};
use std::str::FromStr;

// ---- a row of a fixed capacity

#[derive(Debug, Clone)]
struct Shelf<T, const PLACES: usize> {
    jars: [Option<T>; PLACES],
    filled: usize,
}

#[derive(Debug, PartialEq)]
struct NoRoom<T>(T);

impl<T: Copy, const PLACES: usize> Shelf<T, PLACES> {
    const PLACES: usize = PLACES;

    fn new() -> Self {
        Self {
            jars: [None; PLACES],
            filled: 0,
        }
    }

    fn put(&mut self, jar: T) -> Result<(), NoRoom<T>> {
        if self.filled == PLACES {
            return Err(NoRoom(jar));
        }
        self.jars[self.filled] = Some(jar);
        self.filled += 1;
        Ok(())
    }

    fn take(&mut self) -> Option<T> {
        self.filled = self.filled.checked_sub(1)?;
        self.jars[self.filled].take()
    }

    fn iter(&self) -> impl Iterator<Item = &T> + '_ {
        self.jars[..self.filled].iter().flatten()
    }
}

impl<T: Copy, const PLACES: usize> Extend<T> for Shelf<T, PLACES> {
    fn extend<I: IntoIterator<Item = T>>(&mut self, jars: I) {
        for jar in jars {
            if self.put(jar).is_err() {
                break;
            }
        }
    }
}

// ---- numbers modulo one that is known

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq, Hash)]
struct Wheel<const TEETH: u64>(u64);

impl<const TEETH: u64> Wheel<TEETH> {
    fn turned(by: u64) -> Self {
        Self(by % TEETH)
    }

    fn times(self, mut n: u64) -> Self {
        let mut each = self;
        let mut made = Self::turned(1);
        while n > 0 {
            if n & 1 == 1 {
                made = made * each;
            }
            each = each * each;
            n >>= 1;
        }
        made
    }
}

impl<const TEETH: u64> Add for Wheel<TEETH> {
    type Output = Self;
    fn add(self, by: Self) -> Self {
        Self::turned(self.0 + by.0)
    }
}

impl<const TEETH: u64> Sub for Wheel<TEETH> {
    type Output = Self;
    fn sub(self, by: Self) -> Self {
        Self::turned(self.0 + TEETH - by.0)
    }
}

impl<const TEETH: u64> Mul for Wheel<TEETH> {
    type Output = Self;
    fn mul(self, by: Self) -> Self {
        Self::turned(self.0 * by.0)
    }
}

impl<const TEETH: u64> Neg for Wheel<TEETH> {
    type Output = Self;
    fn neg(self) -> Self {
        Self::default() - self
    }
}

impl<const TEETH: u64> AddAssign for Wheel<TEETH> {
    fn add_assign(&mut self, by: Self) {
        *self = *self + by;
    }
}

impl<const TEETH: u64> Sum for Wheel<TEETH> {
    fn sum<I: Iterator<Item = Self>>(all: I) -> Self {
        all.fold(Self::default(), |sum, one| sum + one)
    }
}

impl<const TEETH: u64> From<u64> for Wheel<TEETH> {
    fn from(by: u64) -> Self {
        Self::turned(by)
    }
}

impl<const TEETH: u64> fmt::Display for Wheel<TEETH> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} of {}", self.0, TEETH)
    }
}

type Clock = Wheel<12>;
const PRIME: u64 = 1_000_003;

// ---- open or shut, by its type

struct Lock<const OPEN: bool> {
    key: String,
}

impl Lock<false> {
    fn new(key: &str) -> Self {
        Lock {
            key: key.to_string(),
        }
    }

    fn open(self, with: &str) -> Result<Lock<true>, Self> {
        if with == self.key {
            Ok(Lock { key: self.key })
        } else {
            Err(self)
        }
    }
}

impl Lock<true> {
    fn shut(self) -> Lock<false> {
        Lock { key: self.key }
    }
}

impl<const OPEN: bool> Lock<OPEN> {
    fn state(&self) -> &'static str {
        if OPEN {
            "open"
        } else {
            "shut"
        }
    }
}

// ---- grids

struct Grid<T, const W: usize, const H: usize> {
    rows: [[T; W]; H],
}

impl<T: Copy + Default, const W: usize, const H: usize> Grid<T, W, H> {
    fn new() -> Self {
        Grid {
            rows: [[T::default(); W]; H],
        }
    }

    fn turned(&self) -> Grid<T, H, W> {
        let mut turned = Grid::<T, H, W>::new();
        for y in 0..H {
            for x in 0..W {
                turned[(y, x)] = self[(x, y)];
            }
        }
        turned
    }
}

impl<T, const W: usize, const H: usize> Index<(usize, usize)> for Grid<T, W, H> {
    type Output = T;
    fn index(&self, (x, y): (usize, usize)) -> &T {
        &self.rows[y][x]
    }
}

impl<T, const W: usize, const H: usize> IndexMut<(usize, usize)> for Grid<T, W, H> {
    fn index_mut(&mut self, (x, y): (usize, usize)) -> &mut T {
        &mut self.rows[y][x]
    }
}

impl<T, const W: usize, const H: usize> IntoIterator for Grid<T, W, H> {
    type Item = [T; W];
    type IntoIter = array::IntoIter<[T; W], H>;
    fn into_iter(self) -> Self::IntoIter {
        self.rows.into_iter()
    }
}

// ---- keys of a fixed length

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Code<const LEN: usize>([u8; LEN]);

impl<const LEN: usize> FromStr for Code<LEN> {
    type Err = String;
    fn from_str(text: &str) -> Result<Self, String> {
        let bytes = text.as_bytes();
        bytes
            .try_into()
            .map(Code)
            .map_err(|_| format!("{} is not {} long", text, LEN))
    }
}

// ---- what a macro writes

trait Packed {
    fn bytes() -> usize;
}

macro_rules! packed {
    ($($n:literal),*) => {
        $(impl Packed for [u16; $n] {
            fn bytes() -> usize {
                2 * $n
            }
        })*
    };
}

packed!(1, 2, 4);

macro_rules! wheel {
    ($teeth:expr, $by:expr) => {
        Wheel::<{ $teeth }>::turned($by)
    };
    (plain $teeth:literal) => {
        Wheel::<$teeth>
    };
}

// ---- and functions

fn squares<const N: usize>() -> [usize; N] {
    array::from_fn(|i| i * i)
}

fn made<F: Fn(usize) -> T, T, const N: usize>(by: F) -> [T; N] {
    array::from_fn(by)
}

fn first<const N: usize>(of: &[u8]) -> Option<[u8; N]> {
    of.get(..N)?.try_into().ok()
}

fn moved<const BY: i32>(x: i32) -> i32 {
    x + BY
}

fn parts<const BETWEEN: char>(text: &str) -> Vec<&str> {
    text.split(BETWEEN).collect()
}

fn joined<const A: usize, const B: usize>(a: [u8; A], b: [u8; B]) -> Vec<u8> {
    let mut all = Vec::with_capacity(A + B);
    all.extend(a);
    all.extend_from_slice(&b);
    all
}

fn main() {
    let mut shelf = Shelf::<_, 3>::new();
    println!(
        "{:?} {:?} {:?} {:?}",
        shelf.put('a'),
        shelf.put('b'),
        shelf.put('c'),
        shelf.put('d')
    );
    println!(
        "{:?} {:?} {}",
        shelf.take(),
        shelf.iter().collect::<String>(),
        Shelf::<u8, 7>::PLACES
    );
    shelf.extend("xyz".chars());
    println!("{:?}", shelf);

    let nine: Clock = 9.into();
    println!("{} {} {}", nine + Clock::turned(5), -nine, nine - Wheel(11));
    let small = Wheel::<PRIME>::turned(5);
    println!(
        "{} {}",
        small.times(PRIME - 1),
        small.times(PRIME - 2) * small
    );
    let mut sum: Wheel<7> = (1..=10).map(Wheel::from).sum();
    sum += Wheel(3);
    println!("{} {:?}", sum, sum);

    let lock = Lock::new("brass");
    println!("{}", lock.state());
    match lock.open("tin") {
        Ok(_) => println!("it should not open"),
        Err(lock) => {
            let open = lock.open("brass").ok().expect("the right key");
            println!("{} {}", open.state(), open.shut().state());
        }
    }

    let mut grid = Grid::<i32, 3, 2>::new();
    grid[(2, 1)] = 7;
    grid[(0, 0)] = 1;
    for row in grid.turned() {
        println!("{:?}", row);
    }

    let mut seen: HashMap<Code<3>, u32> = HashMap::new();
    for code in ["abc", "xyz", "abc", "four"] {
        match code.parse::<Code<3>>() {
            Ok(code) => *seen.entry(code).or_insert(0) += 1,
            Err(why) => println!("{}", why),
        }
    }
    println!(
        "{:?} {:?}",
        seen.get(&Code(*b"abc")),
        seen.get(&Code(*b"abd"))
    );

    println!("{} {}", <[u16; 4]>::bytes(), <[u16; 2] as Packed>::bytes());
    println!("{} {}", wheel!(3 + 4, 9), wheel!(plain 5)(4));

    let few: [usize; 5] = squares();
    println!("{:?} {:?}", few, squares::<2>());
    println!("{:?}", made::<_, _, 3>(|i| "x".repeat(i)));
    println!("{:?} {:?}", first::<3>(b"hello"), first::<9>(b"hello"));
    println!(
        "{} {:?}",
        moved::<-7>(3),
        [1, 2].map(moved::<{ i32::MAX - 5 }>)
    );
    println!("{:?} {:?}", parts::<';'>("a;b"), joined([1, 2], [3]));
}
