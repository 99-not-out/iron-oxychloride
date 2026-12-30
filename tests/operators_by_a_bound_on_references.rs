// An operator that a `where` asks of a reference to a type parameter, `&'a T: Add<&'a T>`.
use std::ops::{Add, Mul, Neg, Sub};

fn added<'a, T>(a: &'a T, b: &'a T) -> T
where
    &'a T: Add<&'a T, Output = T>,
{
    a + b
}

fn gap<'a, T>(a: &'a T, b: &'a T) -> T
where
    &'a T: Sub<&'a T, Output = T>,
{
    a - b
}

// the reference on one side only, and what comes of it used again
fn scaled<'a, T>(a: &'a T, by: T) -> T
where
    &'a T: Mul<T, Output = T>,
    T: Add<Output = T> + Copy,
{
    a * by + by
}

fn turned<'a, T>(a: &'a T) -> T
where
    &'a T: Neg<Output = T>,
{
    -a
}

// a type of the program's that is added by reference
#[derive(Debug, Clone, PartialEq)]
struct Span(u32, u32);

impl<'a> Add<&'a Span> for &'a Span {
    type Output = Span;
    fn add(self, other: &Span) -> Span {
        Span(self.0.min(other.0), self.1.max(other.1))
    }
}

fn summed<'a, T>(items: &'a [T], first: T) -> T
where
    &'a T: Add<&'a T, Output = T>,
    T: Clone,
{
    let mut all = first;
    for pair in items.windows(2) {
        let both = &pair[0] + &pair[1];
        all = both.clone();
    }
    all
}

fn main() {
    println!("{} {} {}", added(&2, &40), added(&1.5, &0.25), gap(&9i64, &4));
    println!("{} {}", scaled(&3u8, 4), turned(&2.5f32));
    println!("{:?}", added(&Span(3, 5), &Span(1, 4)));
    println!("{:?} {}", summed(&[Span(2, 3), Span(7, 9), Span(4, 5)], Span(0, 0)), summed(&[1u16, 2, 3], 0));
}
