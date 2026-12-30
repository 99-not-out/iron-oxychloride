// Every body here is used, most of them with several types or through several
// impls. What is wrong with one is said once, where it is written, and of none
// of the types that it is used with.
use std::fmt::Debug;

trait Gauge {
    const FLOOR: u32 = Self::CEILING;
    fn level(&self) -> u32;
    fn doubled(&self) -> u32 {
        self.level() * 2 + self.depth()
    }
}

struct Tank(u32);
struct Well(u32);

impl Gauge for Tank {
    fn level(&self) -> u32 {
        self.0
    }
}

impl Gauge for Well {
    fn level(&self) -> u32 {
        self.0 + 1
    }
}

struct Pair<A, B>(A, B);

impl<A: Gauge, B> Gauge for Pair<A, B> {
    fn level(&self) -> u32 {
        self.0.level() + self.1.level()
    }
}

impl<A, B> Pair<A, B> {
    fn swapped(self) -> Pair<B, A> {
        Pair(self.1, self.0).flipped()
    }
}

fn shown<T>(x: &T) -> String {
    format!("{:?}", x)
}

fn mirrored<T: Debug, U>(a: T, b: U) -> (T, U) {
    (a, -b)
}

fn main() {
    println!("{} {}", Tank(1).doubled(), Well(2).doubled());
    println!("{} {}", Tank::FLOOR, Well::FLOOR);
    println!("{}", Pair(Tank(1), Well(2)).level());
    println!("{}", Pair(Tank(1), 7u8).level());
    let _p = Pair(1u8, "a").swapped();
    let _q = Pair("b", 2.5).swapped();
    println!("{} {}", shown(&1), shown(&"x"));
    println!("{:?} {:?}", mirrored(1, 2i32), mirrored("x", 0.5));
}
