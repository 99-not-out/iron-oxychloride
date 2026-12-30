// The clauses of a `where` may come in any order: one that speaks of `S::Item` may stand
// before the one that says what trait `S` has the `Item` of.
use std::convert::TryFrom;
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

fn told<S>(s: &S) -> String
where
    S::Item: Debug,
    S: Shelf,
{
    format!("{:?}", s.first())
}

fn pair<A, B>(a: &A, b: &B) -> String
where
    <A as Shelf>::Item: Display,
    B::Item: Into<u64>,
    B: Shelf,
    A: Shelf,
{
    let wide: u64 = b.first().into();
    format!("{}+{}", a.first(), wide)
}

fn narrowed<T>(x: T) -> String
where
    <u8 as TryFrom<T>>::Error: Debug,
    u8: TryFrom<T>,
{
    format!("{:?}", u8::try_from(x))
}

fn shown<I>(it: I) -> String
where
    I::Item: Display,
    I: Iterator,
{
    it.map(|x| x.to_string()).collect::<Vec<_>>().join(",")
}

struct Rack<S>(S);

impl<S> Rack<S>
where
    S::Item: PartialOrd + Copy,
    S: Shelf,
{
    fn over(&self, least: S::Item) -> bool {
        self.0.first() > least
    }
}

fn main() {
    println!("{} {}", told(&One(4)), pair(&One(1), &One(2)));
    println!("{} {}", narrowed(9u64), narrowed(900u64));
    println!("{}", shown(vec![1, 2].into_iter()));
    println!("{} {}", Rack(One(5)).over(4), Rack(One(5)).over(5));
}
