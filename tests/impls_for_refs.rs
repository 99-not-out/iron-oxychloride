// A trait can be implemented for a reference: `impl Add for &Grid` is what `&a + &b` calls,
// and `impl Named for &str` is what a `&str` has, by itself or behind a type parameter.

use std::fmt::Display;
use std::ops::{Add, AddAssign, Mul, Neg, Sub};

#[derive(Debug, Clone, PartialEq)]
struct Grid {
    cells: Vec<i32>,
}

impl Add<&Grid> for &Grid {
    type Output = Grid;
    fn add(self, other: &Grid) -> Grid {
        Grid { cells: self.cells.iter().zip(&other.cells).map(|(a, b)| a + b).collect() }
    }
}

impl Sub for &Grid {
    type Output = Grid;
    fn sub(self, other: Self) -> Grid {
        Grid { cells: self.cells.iter().zip(&other.cells).map(|(a, b)| a - b).collect() }
    }
}

impl Mul<i32> for &Grid {
    type Output = Grid;
    fn mul(self, by: i32) -> Grid {
        Grid { cells: self.cells.iter().map(|a| a * by).collect() }
    }
}

impl Neg for &Grid {
    type Output = Grid;
    fn neg(self) -> Grid {
        Grid { cells: self.cells.iter().map(|a| -a).collect() }
    }
}

// by value, the two are joined end to end; and one can be added to in place from a borrowed one
impl Add for Grid {
    type Output = Grid;
    fn add(mut self, other: Grid) -> Grid {
        self.cells.extend(other.cells);
        self
    }
}

impl Add<&Grid> for Grid {
    type Output = Grid;
    fn add(mut self, other: &Grid) -> Grid {
        self.cells.extend(other.cells.iter().map(|c| c * 100));
        self
    }
}

impl AddAssign<&Grid> for Grid {
    fn add_assign(&mut self, other: &Grid) {
        for (mine, theirs) in self.cells.iter_mut().zip(&other.cells) {
            *mine += theirs;
        }
    }
}

// what is in a hold, by weight; two of them make one, in whichever hold is named later
#[derive(Debug, Clone, Copy, PartialEq)]
struct Load<T> {
    hold: char,
    tons: T,
}

impl<T: Copy + Add<Output = T>> Add<&Load<T>> for &Load<T> {
    type Output = Load<T>;
    fn add(self, other: &Load<T>) -> Load<T> {
        Load { hold: self.hold.max(other.hold), tons: self.tons + other.tons }
    }
}

trait Loud {
    fn loud(&self) -> String;
}

impl Loud for &str {
    fn loud(&self) -> String {
        self.to_uppercase()
    }
}

impl Loud for String {
    fn loud(&self) -> String {
        self.to_uppercase() + "!"
    }
}

fn shout<T: Loud>(x: T) -> String {
    x.loud()
}

// a berth on the quay is asked for by where it is, or by the ship that lies in it
trait Sought {
    fn berth(self, quay: &[&str]) -> Option<usize>;
}

impl Sought for usize {
    fn berth(self, quay: &[&str]) -> Option<usize> {
        if self < quay.len() { Some(self) } else { None }
    }
}

impl Sought for &str {
    fn berth(self, quay: &[&str]) -> Option<usize> {
        quay.iter().position(|ship| *ship == self)
    }
}

impl Sought for String {
    fn berth(self, quay: &[&str]) -> Option<usize> {
        self.trim().berth(quay)
    }
}

fn apart<A: Sought, B: Sought>(one: A, other: B, quay: &[&str]) -> Option<usize> {
    let (here, there) = (one.berth(quay)?, other.berth(quay)?);
    Some(here.abs_diff(there))
}

// only for the reference: a Grid, or a row of numbers, is borrowed to be asked
trait Tally {
    fn tally(self) -> i32;
}

impl Tally for &Grid {
    fn tally(self) -> i32 {
        self.cells.iter().sum()
    }
}

impl Tally for &[i32] {
    fn tally(self) -> i32 {
        self.iter().sum::<i32>() * 2
    }
}

impl<T: Display> Tally for &Load<T> {
    fn tally(self) -> i32 {
        format!("{}{}", self.hold, self.tons).len() as i32
    }
}

fn total<T: Tally>(of: T) -> i32 {
    of.tally()
}

fn main() {
    let a = Grid { cells: vec![1, 2] };
    let b = Grid { cells: vec![10, 20] };
    println!("{:?} {:?} {:?} {:?}", &a + &b, &b - &a, &a * 3, -&a);
    println!("{:?} {:?}", a.clone() + b.clone(), a.clone() + &b);
    let sum = &(&a + &b) + &a;
    let mut grown = a.clone();
    grown += &b;
    grown += &sum;
    println!("{:?} {:?} {:?} {:?}", sum, grown, a, b);

    let p = Load { hold: 'b', tons: 1.5 };
    let q = Load { hold: 'a', tons: 4.25 };
    let words = Load { hold: 'c', tons: 7u8 };
    println!("{:?} {:?} {:?}", &p + &q, &q + &p, &words + &words);

    let text = "abc";
    println!("{} {} {} {}", text.loud(), "x".loud(), String::from("d").loud(), shout("e"));
    println!("{} {}", shout(String::from("f")), <&str as Loud>::loud(&"g"));
    let quay = ["Tern", "Gannet", "Skua", "Auk"];
    println!("{:?} {:?}", apart(0usize, "Skua", &quay), apart("Shag", 1, &quay));
    println!("{:?} {:?}", apart(String::from(" Auk "), "Gannet", &quay), apart("Tern", 4, &quay));
    println!("{:?} {:?} {:?}", "Gannet".berth(&quay), text.berth(&quay).is_none(), 3.berth(&quay));

    let row = [1, 2, 3];
    println!("{} {} {} {}", a.tally(), (&b).tally(), row[..2].tally(), words.tally());
    println!("{} {} {}", total(&a), total(&row[..]), total(&p));
    // through the trait's path, the reference is `Self`
    println!("{} {} {}", Tally::tally(&a), <&Grid as Tally>::tally(&b), Loud::loud(&text));
    // a Vec and an array are slices to the impl for `&[i32]`; a Box and an Rc lead to a Grid
    let boxed = Box::new(Grid { cells: vec![5, 6] });
    let shared = std::rc::Rc::new(Grid { cells: vec![7] });
    println!("{} {} {} {}", vec![1, 2].tally(), row.tally(), boxed.tally(), shared.tally());
    // each name is a `&&str` here, which is what `loud` of the impl for `&str` takes
    let names = vec!["p", "q"];
    let loud: Vec<String> = names.iter().map(|name| name.loud()).collect();
    println!("{:?} {}", loud, (&text).loud());
    // the Grid is still there: it was only borrowed
    println!("{:?} {:?}", a, row);
}
