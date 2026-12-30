// `I::Item` of an iterator, in a program that has a trait of its own with an associated type
// called `Item`: the iterator's is meant, and the program's trait has nothing to do with it.
use std::fmt::{Debug, Display};

trait Shelf {
    type Item;
    fn first(&self) -> Self::Item;
}

struct One(u8);

impl Shelf for One {
    type Item = u8;
    fn first(&self) -> u8 {
        self.0
    }
}

fn shown<I>(it: I) -> String
where
    I: Iterator,
    I::Item: Display,
{
    it.map(|x| x.to_string()).collect::<Vec<_>>().join(",")
}

fn largest<I: Iterator>(it: I) -> Option<I::Item>
where
    I::Item: PartialOrd + Copy,
{
    let mut best: Option<I::Item> = None;
    for x in it {
        if best.map_or(true, |b| x > b) {
            best = Some(x);
        }
    }
    best
}

fn listed<C>(items: C) -> Vec<String>
where
    C: IntoIterator,
    C::Item: Debug,
{
    items.into_iter().map(|x| format!("{:?}", x)).collect()
}

fn told<S>(s: &S) -> String
where
    S: Shelf,
    S::Item: Debug,
{
    format!("{:?}", s.first())
}

fn main() {
    println!("{}", shown(vec![1, 2].into_iter()));
    println!("{:?} {:?}", largest([3.5, 9.25, 1.0].iter().copied()), largest(Vec::<u8>::new().into_iter()));
    println!("{:?}", listed(vec!["a", "b"]));
    println!("{}", told(&One(4)));
}
