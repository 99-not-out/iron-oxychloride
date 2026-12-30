// What a trait asks of its associated types and of its own type parameters, every impl has
// to meet: one that does not is E0277, at the type that falls short.
use std::fmt::Display;

trait Weighed {
    fn weight(&self) -> u32;
}

impl Weighed for u8 {
    fn weight(&self) -> u32 {
        *self as u32
    }
}

trait Crate {
    type Part: Weighed;
    type Label: Display + Clone;
    fn part(&self) -> Self::Part;
}

struct Tin;
struct Chest;
struct Plain;
struct Sack<T>(T);

impl Crate for Tin {
    type Part = u8;
    type Label = String;
    fn part(&self) -> u8 {
        7
    }
}

impl Crate for Chest {
    type Part = String;
    type Label = Plain;
    fn part(&self) -> String {
        String::new()
    }
}

impl<T> Crate for Sack<T> {
    type Part = T;
    type Label = &'static str;
    fn part(&self) -> T {
        todo!()
    }
}

impl<T: Weighed> Crate for Vec<T> {
    type Part = T;
    type Label = char;
    fn part(&self) -> T {
        todo!()
    }
}

// a bound that names no trait
trait Shelf {
    type Item: Nonesuch;
}

// what a trait asks of its own parameters, in its heading and in a `where`
trait Keyed<K: Eq> {
    fn key(&self) -> K;
}

impl Keyed<f64> for Tin {
    fn key(&self) -> f64 {
        0.5
    }
}

impl Keyed<Plain> for Chest {
    fn key(&self) -> Plain {
        Plain
    }
}

impl Keyed<u8> for Chest {
    fn key(&self) -> u8 {
        1
    }
}

trait Marked
where
    Self: Clone,
    u64: From<Self>,
{
    fn mark(&self) -> u64;
}

impl Marked for Plain {
    fn mark(&self) -> u64 {
        1
    }
}

impl Marked for u8 {
    fn mark(&self) -> u64 {
        2
    }
}

trait Pair<A, B = A>
where
    A: Display,
    B: Default,
{
    fn pair(&self) -> (A, B);
}

impl Pair<Plain> for Plain {
    fn pair(&self) -> (Plain, Plain) {
        (Plain, Plain)
    }
}

impl<T> Pair<T, u8> for Vec<T> {
    fn pair(&self) -> (T, u8) {
        todo!()
    }
}

impl<T: Display> Pair<T, String> for Sack<T> {
    fn pair(&self) -> (T, String) {
        todo!()
    }
}

fn main() {}
