// A number that nothing gives a type to, handed to `T::from` in generic code or turned
// `.into()` a T, is of the type that the bound says a T is made from: whatever type T
// stands for this time.

use std::ops::Add;

fn widened<T: From<f32>>() -> T {
    T::from(0.1)
}

fn large<T: From<u32>>() -> T {
    T::from(3_000_000_000)
}

fn small<T: From<u8>>() -> T {
    T::from(200)
}

fn raised<T: From<u16> + Add<Output = T>>(x: T) -> T {
    x + T::from(40_000)
}

fn widened_into<T: From<f32>>() -> T {
    0.1.into()
}

fn large_into<T: From<u32>>() -> T {
    3_000_000_000.into()
}

// The number is of that type for whatever else is done with it,
fn small_into<T: From<u8>>() -> (T, u8) {
    let n = 7;
    let made: T = n.into();
    (made, !n)
}

// and where it is the number's type that is bounded.
fn taken<T>() -> T
where
    u16: Into<T>,
{
    40_000.into()
}

// The bound may be by a trait that has `From` above it.
trait Counted: From<u8> + Copy {}

impl Counted for u64 {}
impl Counted for f32 {}

fn counted<T: Counted>() -> (T, String) {
    let n = 9;
    let made: T = n.into();
    (made, format!("{}", !n))
}

struct Reading(f64);

impl From<f32> for Reading {
    fn from(volts: f32) -> Reading {
        Reading(volts as f64 * 2.0)
    }
}

trait Scaled: Sized + From<f32> {
    fn tenth() -> Self {
        Self::from(0.1)
    }
}

impl Scaled for f64 {}
impl Scaled for Reading {}

fn main() {
    println!("{} {}", widened::<f64>(), widened::<f32>());
    println!("{} {}", large::<f64>(), large::<u64>());
    println!("{} {} {}", small::<u8>(), small::<i64>(), small::<f32>());
    println!("{} {}", raised(1.5f64), raised(7u32));
    println!("{} {}", widened::<Reading>().0, <f64 as Scaled>::tenth());
    println!("{}", <Reading as Scaled>::tenth().0);
    println!("{} {}", widened_into::<f64>(), widened_into::<f32>());
    println!("{} {}", large_into::<f64>(), large_into::<u64>());
    let (made, flipped) = small_into::<u64>();
    println!("{} {} {}", made, flipped, small_into::<f64>().0);
    println!("{} {}", taken::<u32>(), taken::<f64>());
    println!("{:?} {:?}", counted::<u64>(), counted::<f32>());
}
