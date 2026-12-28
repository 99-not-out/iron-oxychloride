// `T::from(12)`, where all that is known of T is what it is made From: the
// number is of the type that the bound names, whatever T is in the end. The
// bound may be written on the function, in a `where`, on the impl that the
// function is in, or on a trait that T has to implement.

use std::fmt::Display;
use std::ops::Add;

fn dozen<T: From<u8>>() -> T {
    T::from(12)
}

fn gross<T>() -> T
where
    T: From<u8> + Add<Output = T> + Copy,
{
    let dozen = T::from(12);
    let mut total = T::from(0);
    for _ in 0..12 {
        total = total + dozen;
    }
    total
}

// what a type has to do to be counted in
trait Counted: From<u8> + Copy + Add<Output = Self> {
    fn unit() -> Self {
        Self::from(1)
    }

    fn twice(self) -> Self {
        self + self
    }
}

impl Counted for u64 {}
impl Counted for f64 {}
impl Counted for i16 {}

fn tally<T: Counted>(times: usize) -> T {
    let mut count = T::from(0);
    for _ in 0..times {
        count = count + T::unit();
    }
    count.twice()
}

// a trait's own method, written for whatever implements the trait: what `self`
// is made into is known only of each type that does
trait Reading: Copy + Into<u64> {
    fn wide(&self) -> u64 {
        (*self).into()
    }

    fn doubled(&self) -> u64 {
        let wide: u64 = (*self).into();
        wide * 2
    }
}

impl Reading for u8 {}
impl Reading for u32 {}

trait Sounding: Copy
where
    u64: From<Self>,
{
    fn deep(&self) -> u64 {
        u64::from(*self)
    }
}

impl Sounding for u16 {}
impl Sounding for bool {}

// an impl for every type that the bound holds of: `Self` is one of them
trait Zeroed {
    fn zeroed() -> Self;
    fn one_more(self) -> Self;
}

impl<T: From<u8> + Add<Output = T>> Zeroed for T {
    fn zeroed() -> Self {
        Self::from(0)
    }

    fn one_more(self) -> T {
        self + <Self>::from(1)
    }
}

struct Bin<T> {
    held: Vec<T>,
}

impl<T: From<u8> + Copy> Bin<T> {
    fn primed() -> Bin<T> {
        Bin { held: vec![T::from(1), T::from(2)] }
    }
}

trait Emptied {
    fn emptied() -> Self;
}

impl<T: From<u8>> Emptied for Bin<T> {
    fn emptied() -> Self {
        Bin { held: vec![T::from(0)] }
    }
}

// the same, with the type between angle brackets
fn spare<T: From<u8>>() -> T {
    <T>::from(7)
}

// the number has a name, and is used again as what the bound made it
fn counted_twice<T: From<u8> + Display>() -> String {
    let knots = 5;
    let run = T::from(knots);
    let again: u8 = knots;
    format!("{} {}", run, again)
}

fn half<T: From<f32>>() -> T {
    T::from(0.5)
}

fn lit<T: From<bool>>() -> T {
    T::from(true)
}

fn lettered<T: From<char>>() -> T {
    T::from('a')
}

// what is given has a type of its own, and the bound says that it will do
fn widened<T: From<u16>>(span: u16) -> T {
    T::from(span)
}

// more than an i32 holds: the number is a u32, as the bound says
fn far<T: From<u32>>() -> T {
    T::from(3_000_000_000)
}

fn main() {
    println!("{} {} {} {} {}", dozen::<u8>(), dozen::<u64>(), dozen::<i16>(), dozen::<f32>(), dozen::<f64>());
    println!("{} {} {}", dozen::<u128>(), dozen::<usize>(), dozen::<isize>());
    println!("{} {} {}", gross::<u8>(), gross::<i64>(), gross::<f32>());
    println!("{} {} {}", tally::<u64>(3), tally::<f64>(4), tally::<i16>(5));
    println!("{} {} {} {}", 7u8.wide(), 9u32.wide(), 7u8.doubled(), 9u32.doubled());
    println!("{} {}", 300u16.deep(), true.deep());
    println!("{} {} {} {}", u64::zeroed(), f64::zeroed(), 7i16.one_more(), 0.5f32.one_more());
    println!("{:?} {:?}", Bin::<u32>::primed().held, Bin::<f64>::primed().held);
    println!("{:?} {:?}", Bin::<u8>::emptied().held, Bin::<f32>::emptied().held);
    println!("{} {} {}", spare::<u16>(), spare::<f64>(), spare::<u8>());
    println!("{} | {} | {}", counted_twice::<u64>(), counted_twice::<f64>(), counted_twice::<i16>());
    println!("{} {}", half::<f32>(), half::<f64>());
    println!("{} {} {}", lit::<u8>(), lit::<i64>(), lit::<f64>());
    println!("{} {} {}", lettered::<u32>(), lettered::<u64>(), lettered::<u128>());
    println!("{} {} {}", widened::<u32>(9), widened::<f32>(9), widened::<usize>(9));
    println!("{} {}", far::<u64>(), far::<u32>());
}
