//! What a function gives back as an `impl Trait` is one type, whatever is
//! behind it, and has all that its trait has: methods that take or give a
//! `Self`, and those that the trait provides for every type, with type
//! parameters of their own.

use std::fmt::{Debug, Display};

#[derive(Debug, Clone, PartialEq)]
struct Pair<T>(T, T);

trait Gauge {
    fn level(&self) -> u32;
    fn next(&self) -> Self;
    fn add(&mut self, other: Self);
    fn levels(&self, other: &Self) -> (u32, u32);
    fn swap_with(&mut self, other: &mut Self);

    fn pair(self) -> Pair<Self>
    where
        Self: Sized,
    {
        Pair(self.next(), self)
    }
    fn above(&self, other: &Self) -> bool {
        self.level() > other.level()
    }
    fn plus<N: Into<u32>>(&self, more: N) -> u32 {
        self.level() + more.into()
    }
    fn told<A, F>(&self, tell: F, with: A) -> String
    where
        A: Display + Clone,
        F: Fn(u32, A) -> String,
    {
        format!("{} {}", tell(self.level(), with.clone()), with)
    }
    fn this(self) -> Self
    where
        Self: Sized,
    {
        self
    }
}

#[derive(Debug, Clone)]
struct Tank {
    level: u32,
}

impl Gauge for Tank {
    fn level(&self) -> u32 {
        self.level
    }
    fn next(&self) -> Self {
        Tank {
            level: self.level + 1,
        }
    }
    fn add(&mut self, other: Self) {
        self.level += other.level;
    }
    fn levels(&self, other: &Self) -> (u32, u32) {
        (self.level, other.level)
    }
    fn swap_with(&mut self, other: &mut Self) {
        std::mem::swap(&mut self.level, &mut other.level);
    }
}

impl Gauge for u32 {
    fn level(&self) -> u32 {
        *self
    }
    fn next(&self) -> Self {
        self + 10
    }
    fn add(&mut self, other: Self) {
        *self += other;
    }
    fn levels(&self, other: &Self) -> (u32, u32) {
        (*self, *other)
    }
    fn swap_with(&mut self, other: &mut Self) {
        std::mem::swap(self, other);
    }
}

fn tank(level: u32) -> impl Gauge + Debug + Clone {
    Tank { level }
}

fn bare(level: u32) -> impl Gauge {
    level
}

fn worked<G: Gauge>(mut gauge: G) -> u32 {
    let mut next = gauge.next();
    println!("{:?} {}", gauge.levels(&next), next.above(&gauge));
    gauge.swap_with(&mut next);
    println!("{:?}", gauge.levels(&next));
    gauge.add(next);
    gauge.level()
}

/// What one such function gives, another hands on.
fn topped(level: u32) -> impl Gauge {
    let mut gauge = tank(level);
    gauge.add(tank(100));
    gauge
}

/// With a trait of the library's that takes a type, and what that needs.
fn matcher(words: Vec<String>) -> impl PartialEq<str> + PartialEq<usize> {
    struct AnyOf(Vec<String>);
    impl PartialEq<str> for AnyOf {
        fn eq(&self, other: &str) -> bool {
            self.0.iter().any(|word| word == other)
        }
    }
    impl PartialEq<usize> for AnyOf {
        fn eq(&self, other: &usize) -> bool {
            self.0.len() == *other
        }
    }
    AnyOf(words)
}

fn main() {
    println!("{} {}", worked(tank(3)), worked(bare(4)));
    println!("{:?}", tank(5).pair());
    let Pair(next, first) = bare(6).pair();
    println!("{} {}", next.level(), first.level());
    println!("{} {}", tank(1).plus(2u8), bare(1).plus('a'));
    println!(
        "{}",
        tank(7).told(|level, unit| format!("{}{}", level, unit), "cm")
    );
    println!(
        "{}",
        bare(8).told(|level, unit| format!("{}/{}", level, unit), 0.5)
    );
    println!("{}", tank(9).this().clone().next().this().level());
    println!("{} {}", topped(1).level(), topped(2).next().level());

    let mut all: Vec<_> = (1..4).map(bare).collect();
    let last = all.pop().unwrap();
    all[0].add(last);
    println!(
        "{:?}",
        all.iter().map(|gauge| gauge.level()).collect::<Vec<_>>()
    );

    let words = matcher(vec!["ebb".into(), "flow".into()]);
    println!("{} {} {}", words == *"flow", words == *"neap", words == 2);
}
