// Which trait's associated type a `T::Output` is: that of a trait which the
// type parameter is asked to have, wherever that is asked, and whatever other
// traits have one of the same name.

use std::collections::HashMap;
use std::fmt::{Debug, Display};

trait Sizes {
    type Output;
    fn size(&self) -> Self::Output;
}

impl Sizes for u8 {
    type Output = u32;
    fn size(&self) -> u32 {
        *self as u32 * 100
    }
}

impl Sizes for &'static str {
    type Output = usize;
    fn size(&self) -> usize {
        self.len()
    }
}

trait Fits<T> {
    const ROOM: u8;
    fn fits(&self, in_what: T) -> bool;
}

impl Fits<u32> for u8 {
    const ROOM: u8 = 3;
    fn fits(&self, in_what: u32) -> bool {
        *self as u32 <= in_what
    }
}

impl Fits<usize> for &'static str {
    const ROOM: u8 = 9;
    fn fits(&self, in_what: usize) -> bool {
        self.len() < in_what
    }
}

// the bound that says which comes after the one that asks
fn worth<T>(it: T) -> (u8, bool)
where
    T: Fits<T::Output> + Sizes,
{
    (T::ROOM, it.fits(it.size()))
}

fn in_brackets<T: Fits<T::Output> + Sizes>(it: T) -> bool {
    it.fits(it.size())
}

fn in_another<T, U>(it: T, other: U) -> bool
where
    U: Fits<T::Output>,
    T: Sizes,
{
    other.fits(it.size())
}

// a trait with a parameter, which the bound gives
trait Turned<Into> {
    type Output;
    fn turned(&self) -> Self::Output;
}

impl Turned<String> for u8 {
    type Output = String;
    fn turned(&self) -> String {
        format!("no. {self}")
    }
}

impl Turned<char> for u8 {
    type Output = char;
    fn turned(&self) -> char {
        *self as char
    }
}

trait Beside<A, B> {
    fn beside(&self, b: B) -> String;
}

impl<A, B: Debug> Beside<A, B> for u8 {
    fn beside(&self, b: B) -> String {
        format!("{self} beside {b:?}")
    }
}

fn twice_over<T>(it: T) -> String
where
    T: Beside<u8, T::Output> + Turned<char>,
{
    it.beside(it.turned())
}

fn by_name<T>(it: &T) -> <T as Turned<String>>::Output
where
    T: Turned<String>,
{
    it.turned()
}

// a struct and its impls
trait Shelf {
    type Item;
    fn first(&self) -> Option<Self::Item>;
    fn all(&self) -> Vec<Self::Item>;
}

struct Row(Vec<u8>);

impl Shelf for Row {
    type Item = u8;
    fn first(&self) -> Option<u8> {
        self.0.first().copied()
    }
    fn all(&self) -> Vec<u8> {
        self.0.clone()
    }
}

struct Held<A: Shelf> {
    more: Vec<A::Item>,
    shelf: A,
}

impl<A: Shelf> Held<A> {
    fn new(shelf: A) -> Self {
        Held {
            more: shelf.all(),
            shelf,
        }
    }
    fn put<I: IntoIterator<Item = A::Item>>(&mut self, items: I) -> &mut Self {
        for item in items {
            self.more.push(item);
        }
        self
    }
    fn mapped<F>(&self, f: F) -> Vec<String>
    where
        F: Fn(&A::Item) -> String,
    {
        self.more.iter().map(f).collect()
    }
}

impl<A: Shelf> Extend<A::Item> for Held<A> {
    fn extend<T: IntoIterator<Item = A::Item>>(&mut self, iter: T) {
        for item in iter {
            self.more.insert(0, item);
        }
    }
}

impl<A: Shelf> FromIterator<A::Item> for Held<A>
where
    A: Default,
{
    fn from_iter<T: IntoIterator<Item = A::Item>>(iter: T) -> Self {
        let mut held = Held {
            more: Vec::new(),
            shelf: A::default(),
        };
        held.put(iter);
        held
    }
}

impl Default for Row {
    fn default() -> Row {
        Row(vec![])
    }
}

// what a method of a trait asks of `Self` in a `where` of its own
trait Draw {
    type Error;
    fn draw(&mut self) -> Result<u8, Self::Error>;
}

trait Fork: Sized {
    fn made(from: u8) -> Self;
    fn fork(&mut self) -> Result<Self, Self::Error>
    where
        Self: Draw,
    {
        Ok(Self::made(self.draw()?))
    }
    fn forks(&mut self, many: usize) -> Vec<Result<Self, String>>
    where
        Self: Draw,
        Self::Error: Display,
    {
        (0..many)
            .map(|_| self.fork().map_err(|e| e.to_string()))
            .collect()
    }
}

#[derive(Debug)]
struct Well(u8);

impl Draw for Well {
    type Error = String;
    fn draw(&mut self) -> Result<u8, String> {
        self.0 += 1;
        if self.0 > 2 {
            return Err(format!("dry at {}", self.0));
        }
        Ok(self.0)
    }
}

impl Fork for Well {
    fn made(from: u8) -> Well {
        Well(from * 10)
    }
}

// what a trait above says, and a trait of the library's
trait Sized2: Sizes {
    fn doubled(&self) -> (Self::Output, Self::Output) {
        (self.size(), self.size())
    }
}

impl Sized2 for u8 {}

fn above<T: Fits<T::Output> + Sized2>(it: T) -> bool {
    it.fits(it.doubled().1)
}

fn added<T>(a: T, b: T) -> T::Output
where
    T: std::ops::Add + Copy,
    T::Output: Into<u64>,
{
    a + b
}

// two parameters with a trait each that has an `Item`
fn counted<S, I>(shelf: &S, items: I) -> HashMap<I::Item, Vec<S::Item>>
where
    S: Shelf,
    I: Iterator,
    I::Item: std::hash::Hash + Eq,
{
    items.map(|key| (key, shelf.all())).collect()
}

fn main() {
    println!("{:?} {:?}", worth(1u8), worth("quay"));
    println!("{} {}", in_brackets(200u8), in_brackets("a"));
    println!(
        "{} {}",
        in_another(1u8, 101u8),
        in_another("bollard", "pier")
    );
    println!("{} {}", twice_over(65u8), by_name(&7));

    let mut held = Held::new(Row(vec![7, 8]));
    held.put([1, 2]).put(vec![3]);
    held.extend([9, 10]);
    println!("{:?} {:?}", held.more, held.shelf.first());
    println!("{:?}", held.mapped(|n| format!("<{n}>")));
    let made: Held<Row> = (1..4).collect();
    println!("{:?} {:?}", made.more, made.shelf.first());

    let mut well = Well(0);
    println!("{:?}", well.fork());
    println!("{:?}", well.forks(2));
    println!("{} {:?}", above(5u8), 5u8.doubled());
    println!("{}", added(3u32, 4));
    let counts = counted(&Row(vec![4, 5]), ["x", "y"].into_iter());
    println!("{:?} {}", counts["y"], counts.len());
}
