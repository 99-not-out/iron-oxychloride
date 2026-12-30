// A trait that asks its implementors for other traits: an impl for a type
// that has not got them is refused, once for each that is missing, at the
// type that the impl is for.

use std::fmt::{Debug, Display};
use std::ops::{Add, Mul};

struct Plank;

#[derive(Debug)]
struct Beam {
    span: u32,
}

trait Stock {
    fn length(&self) -> u32;
}

// what the library has for its own types
trait Tally: Add<Output = Self> + Copy {}
impl Tally for u32 {}
impl Tally for String {}

trait Labelled: Display {}
impl Labelled for u8 {}
impl Labelled for Plank {}
impl Labelled for Vec<u8> {}

trait Kept: Debug + Clone {}
impl Kept for Plank {}
impl Kept for Beam {}

trait Graded: Ord {}
impl Graded for i64 {}
impl Graded for f64 {}

// what the trait is given, and what comes of it
trait Scaled: Mul<f64> {}
impl Scaled for f64 {}
impl Scaled for u8 {}

trait Doubled: Add<Output = u64> + Sized {}
impl Doubled for u64 {}
impl Doubled for u32 {}

// a trait of the program's own above another
trait Measured: Stock {}
impl Stock for Beam {
    fn length(&self) -> u32 {
        self.span
    }
}
impl Measured for Beam {}
impl Measured for Plank {}

// and an impl that is for many types at once
trait Stacked: Clone {}
impl<T: Clone> Stacked for Vec<T> {}
impl<T> Stacked for Option<T> {}

fn main() {
    let beam = Beam { span: 4 };
    println!("{} {:?}", beam.length(), beam);
}
