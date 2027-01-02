// Bounds on a type that is no type parameter: `Ink: PartialEq<T>` and
// `u32: Add<T>`, and impls whose own condition is the trait they are of.
use std::cmp::Ordering;
use std::ops::{Add, AddAssign, Index, Mul};

#[derive(Debug)]
struct Ink(Vec<u8>);

impl PartialEq for Ink {
    fn eq(&self, other: &Ink) -> bool {
        self.0 == other.0
    }
}

impl PartialEq<str> for Ink {
    fn eq(&self, other: &str) -> bool {
        self.0 == other.as_bytes()
    }
}

impl PartialEq<[u8]> for Ink {
    fn eq(&self, other: &[u8]) -> bool {
        self.0 == other
    }
}

// whatever it is equal to, it is equal to a reference to
impl<'a, T: ?Sized> PartialEq<&'a T> for Ink
where
    Ink: PartialEq<T>,
{
    fn eq(&self, other: &&'a T) -> bool {
        *self == **other
    }
}

impl PartialOrd for Ink {
    fn partial_cmp(&self, other: &Ink) -> Option<Ordering> {
        self.0.partial_cmp(&other.0)
    }
}

impl PartialOrd<str> for Ink {
    fn partial_cmp(&self, other: &str) -> Option<Ordering> {
        self.0.as_slice().partial_cmp(other.as_bytes())
    }
}

impl<'a, T: ?Sized> PartialOrd<&'a T> for Ink
where
    Ink: PartialOrd<T>,
{
    fn partial_cmp(&self, other: &&'a T) -> Option<Ordering> {
        self.partial_cmp(&**other)
    }
}

struct Metres(u32);

impl Add<u8> for Metres {
    type Output = Metres;
    fn add(self, more: u8) -> Metres {
        Metres(self.0 + more as u32)
    }
}

impl Add<Metres> for u32 {
    type Output = u32;
    fn add(self, more: Metres) -> u32 {
        self + more.0
    }
}

struct Grid(Vec<u8>);

impl Index<usize> for Grid {
    type Output = u8;
    fn index(&self, at: usize) -> &u8 {
        &self.0[at]
    }
}

fn is<T>(ink: &Ink, what: &T) -> (bool, bool)
where
    Ink: PartialEq<T>,
{
    (*ink == *what, ink != what)
}

fn comes_before<T: ?Sized>(ink: &Ink, what: &T) -> bool
where
    Ink: PartialOrd<T>,
{
    *ink < *what
}

fn more<T: Copy>(by: T) -> u32
where
    u32: Add<T, Output = u32>,
{
    40u32 + by + by
}

fn one_more<T>(by: T) -> u32
where
    u32: Add<T, Output = u32>,
{
    1u32 + by
}

fn further<T>(by: T) -> u32
where
    Metres: Add<T, Output = Metres>,
{
    (Metres(5) + by).0
}

fn scaled<T>(by: T) -> f64
where
    f64: Mul<T, Output = f64>,
{
    -(2.5f64 * by)
}

fn longer<T>(mut text: String, by: T) -> String
where
    String: AddAssign<T>,
{
    text += by;
    text
}

fn at<I>(grid: &Grid, all: &Vec<u8>, here: I) -> (u8, u8)
where
    I: Copy,
    Grid: Index<I, Output = u8>,
    Vec<u8>: Index<I, Output = u8>,
{
    (grid[here], all[here])
}

fn main() {
    let ink = Ink(b"blue".to_vec());
    println!("{} {}", ink == *"blue", ink == "blue");
    println!("{} {}", ink == "red", ink != &"red");
    println!("{} {}", ink == b"blue"[..], ink == &b"blue"[..]);
    println!("{} {}", ink == Ink(vec![]), ink == &Ink(b"blue".to_vec()));
    println!("{} {} {}", ink < *"red", ink < "red", ink > Ink(vec![]));
    println!("{:?} {:?}", ink.partial_cmp("blue"), ink.partial_cmp(&"a"));

    println!("{:?} {:?}", is(&ink, &"blue"), is(&ink, &Ink(vec![1])));
    println!("{} {}", comes_before(&ink, "c"), comes_before(&ink, &"a"));
    println!("{} {} {}", more(1u32), more(&2u32), one_more(Metres(6)));
    println!("{} {} {}", further(3), scaled(2.0), scaled(&3.0));
    println!("{}", longer(String::from("in"), "k"));
    println!("{:?}", at(&Grid(vec![1, 2]), &vec![3, 4], 1));
}
