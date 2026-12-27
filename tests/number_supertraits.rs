// A trait can ask of its implementors what the numbers have without an impl block to say so:
// the operators, a conversion from a smaller number, an order, a default.

use std::fmt::Display;
use std::ops::{Add, AddAssign, Mul, Neg, Sub};

// what can be counted up from nothing
trait Tally: Copy + From<u8> + AddAssign {}

impl Tally for i16 {}
impl Tally for u64 {}
impl Tally for f64 {}

// and what can be reckoned with besides
trait Element: Tally + Mul<Output = Self> + Sub<Output = Self> + Add<Output = Self> {}

impl Element for i16 {}
impl Element for u64 {}
impl Element for f64 {}

trait Signed: Element + Neg<Output = Self> + PartialOrd + Default + Display {
    fn magnitude(self) -> Self {
        if self < Self::default() {
            -self
        } else {
            self
        }
    }
}

impl Signed for i16 {}
impl Signed for f64 {}

// a type of the program's own meets the same demands with impls
#[derive(Debug, Clone, Copy, PartialEq)]
struct Odds(u32, u32);

impl Add for Odds {
    type Output = Odds;
    fn add(self, other: Odds) -> Odds {
        Odds(self.0 * other.1 + other.0 * self.1, self.1 * other.1)
    }
}

impl Sub for Odds {
    type Output = Odds;
    fn sub(self, other: Odds) -> Odds {
        Odds(self.0 * other.1 - other.0 * self.1, self.1 * other.1)
    }
}

impl Mul for Odds {
    type Output = Odds;
    fn mul(self, other: Odds) -> Odds {
        Odds(self.0 * other.0, self.1 * other.1)
    }
}

impl AddAssign for Odds {
    fn add_assign(&mut self, other: Odds) {
        *self = *self + other;
    }
}

impl From<u8> for Odds {
    fn from(n: u8) -> Odds {
        Odds(n as u32, 1)
    }
}

impl Tally for Odds {}
impl Element for Odds {}

fn total<T: Element>(items: &[T]) -> T {
    let mut sum = T::from(0);
    for &item in items {
        sum += item * item - item;
    }
    sum
}

fn spread<T: Signed>(items: &[T]) -> String {
    let mut widest = T::default();
    for &item in items {
        if item.magnitude() > widest {
            widest = item.magnitude();
        }
    }
    format!("{}", widest + T::from(1))
}

fn main() {
    println!("{} {} {}", total(&[1i16, 2, 3]), total(&[10u64, 20]), total(&[0.5, 1.5]));
    println!("{:?}", total(&[Odds(3, 2), Odds(3, 1)]));
    println!("{} {}", spread(&[3i16, -9, 4]), spread(&[-0.25, 0.125]));
    println!("{} {}", (-7i16).magnitude(), 2.5f64.magnitude());
}
