// Where a bound says what a type is added to or compared with, rustc takes it
// before any impl: nothing else will do there.
use std::ops::Add;

struct Ink(u8);

impl PartialEq for Ink {
    fn eq(&self, other: &Ink) -> bool {
        self.0 == other.0
    }
}

impl PartialEq<u8> for Ink {
    fn eq(&self, other: &u8) -> bool {
        self.0 == *other
    }
}

fn is<T>(ink: &Ink, other: &Ink, what: &T) -> bool
where
    Ink: PartialEq<T>,
{
    *ink == *what && *ink == *other
}

fn sum<T>(by: T) -> u32
where
    u32: Add<T, Output = u32>,
{
    let n: u32 = 2;
    (n + 1) + by
}

fn main() {
    is(&Ink(1), &Ink(2), &3u8);
    sum(4u32);
}
