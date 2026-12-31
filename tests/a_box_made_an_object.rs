//! A box may be made a trait object itself, and not what is in it: where the
//! box is what has the trait, or has it in a way of its own.

use std::any::Any;
use std::fmt::Display;
use std::ops::{Deref, DerefMut};

trait Weighed {
    fn weight(&self) -> u32;
    fn carried(&self) -> String {
        format!("{} carried", self.weight())
    }
}

struct Stone(u32);
struct Feather;

impl Weighed for Stone {
    fn weight(&self) -> u32 {
        self.0
    }
}

/// A stone in a crate weighs more.
impl Weighed for Box<Stone> {
    fn weight(&self) -> u32 {
        self.0 + 10
    }
}

/// A feather is weighed in one only.
impl Weighed for Box<Feather> {
    fn weight(&self) -> u32 {
        1
    }
}

trait Labelled {
    fn label(&self) -> String;
}

impl Labelled for u8 {
    fn label(&self) -> String {
        format!("no. {}", self)
    }
}

impl<T: Labelled> Labelled for Box<T> {
    fn label(&self) -> String {
        format!("a box with {}", (**self).label())
    }
}

fn label(it: &dyn Labelled) -> String {
    it.label()
}

fn weigh(it: &dyn Weighed) -> String {
    it.carried()
}

fn kinds(it: &dyn Any) -> &'static str {
    if it.is::<u8>() {
        "a byte"
    } else if it.is::<Box<u8>>() {
        "a box of one"
    } else if it.is::<Box<Box<u8>>>() {
        "a box of a box of one"
    } else {
        "something else"
    }
}

fn first(it: &dyn Deref<Target = [u8]>) -> u8 {
    (**it)[0]
}

fn doubled(it: &mut dyn DerefMut<Target = u8>) {
    **it *= 2;
}

fn shown(it: &dyn Display) -> String {
    format!("<{}>", it)
}

/// An iterator in a box is one, where any iterator is what is given back.
fn marks(up: bool, to: u32) -> impl Iterator<Item = u32> {
    if up {
        Box::new(1..=to) as Box<dyn Iterator<Item = _>>
    } else {
        Box::new((1..=to).rev().map(|n| n * 10))
    }
}

fn halves(of: &[u32]) -> impl Iterator<Item = u32> + '_ {
    let all: Box<dyn Iterator<Item = u32>> = Box::new(of.iter().map(|n| n / 2));
    all
}

fn main() {
    let stone = Box::new(Stone(5));
    println!("{}, {}", weigh(&stone), weigh(&*stone));
    println!("{}", weigh(&Box::new(Feather)));

    let mut all: Vec<Box<dyn Weighed>> = vec![Box::new(Box::new(Stone(1))), Box::new(Stone(2))];
    all.push(Box::new(Box::new(Feather)));
    all.push(stone);
    println!("{:?}", all.iter().map(|it| it.weight()).collect::<Vec<_>>());

    let byte = Box::new(7u8);
    println!("{}, {}", label(&byte), label(&*byte));
    println!("{}, {}", kinds(&byte), kinds(&*byte));
    println!("{}, {}", kinds(&Box::new(byte)), kinds(&"x"));
    let any: Box<dyn Any> = Box::new(8u8);
    println!("{} {:?}", kinds(&*any), any.downcast::<u8>());

    let list = vec![3u8, 4].into_boxed_slice();
    let mut byte = Box::new(9u8);
    doubled(&mut byte);
    println!("{} {} {}", first(&list), byte, shown(&byte));

    println!(
        "{:?} {:?}",
        marks(true, 3).collect::<Vec<_>>(),
        marks(false, 2).sum::<u32>()
    );
    println!("{:?}", halves(&[4, 9]).collect::<Vec<_>>());
}
