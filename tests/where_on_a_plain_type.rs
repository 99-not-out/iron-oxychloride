// A `where` that asks something of a type with no parameter in it, `u64: From<T>`: it adds
// to what is known of that type, and takes nothing away.
use std::convert::TryFrom;
use std::fmt::Debug;

fn need<U: From<A>, A>(a: A) -> U {
    U::from(a)
}

fn widen<T>(x: T) -> u64
where
    u64: From<T>,
{
    // (the library's own `u64: From<u8>` is still there beside the bound)
    let a: u64 = need(1u8);
    let b: u64 = need(2u16);
    u64::from(x) + a + b
}

fn widened_twice<T: Copy>(x: T) -> (u64, f64)
where
    u64: From<T>,
    f64: From<T>,
{
    let half: f64 = need(0.5f32);
    (x.into(), f64::from(x) + half)
}

// what the impl that the bound promises has for an associated type
fn narrowed<T>(x: T) -> String
where
    u8: TryFrom<T>,
    <u8 as TryFrom<T>>::Error: Debug,
{
    format!("{:?}", u8::try_from(x))
}

fn narrow_or<T>(x: T, or: u8) -> u8
where
    u8: TryFrom<T>,
{
    match u8::try_from(x) {
        Ok(n) => n,
        Err(_) => or,
    }
}

// a type of the program's in the same place
struct Knots(u32);

impl From<u8> for Knots {
    fn from(n: u8) -> Knots {
        Knots(n as u32 * 2)
    }
}

impl From<bool> for Knots {
    fn from(up: bool) -> Knots {
        Knots(if up { 1 } else { 0 })
    }
}

fn logged<T>(x: T) -> u32
where
    Knots: From<T>,
{
    let still: Knots = need(true);
    let three: Knots = need(3u8);
    Knots::from(x).0 + three.0 + still.0
}

fn main() {
    println!("{} {}", widen(7u32), widen(true));
    println!("{:?} {:?}", widened_twice(3u8), widened_twice(40_000u16));
    println!("{} {}", narrowed(9u64), narrowed(900u64));
    println!("{} {}", narrow_or(-1i32, 7), narrow_or(200u16, 7));
    println!("{} {}", logged(5u8), logged(false));
}
