// A type that is compared with another type, by an impl of the program's: inside what the
// library has, and by the methods of the comparing traits as well as by the operators.
use std::cmp::Ordering;

#[derive(Debug, Clone, Copy)]
struct Feet(u32);

impl PartialEq<u32> for Feet {
    fn eq(&self, other: &u32) -> bool {
        self.0 == *other
    }
}

impl PartialEq for Feet {
    fn eq(&self, other: &Feet) -> bool {
        self.0 == other.0
    }
}

impl PartialOrd<u32> for Feet {
    fn partial_cmp(&self, other: &u32) -> Option<Ordering> {
        self.0.partial_cmp(other)
    }
}

fn same<A: PartialEq<B>, B>(a: &A, b: &B) -> bool {
    a == b
}

fn main() {
    // inside a Vec, a slice and an array
    println!("{} {}", vec![Feet(1), Feet(2)] == vec![1u32, 2], vec![Feet(1)] != vec![2u32]);
    println!("{} {}", [Feet(3), Feet(4)] == [3u32, 4], &[Feet(5)][..] == &[6u32][..]);
    println!("{} {}", vec![Feet(1)] == [1u32], vec![Feet(1)] == &[1u32][..]);
    println!("{} {}", same(&vec![Feet(7)], &vec![7u32]), same(&Feet(7), &8u32));
    // by the methods
    println!("{} {} {}", Feet(3).eq(&3), Feet(3).ne(&3), Feet(3).ne(&4));
    println!("{} {}", Feet(3).eq(&Feet(3)), Feet(3).ne(&Feet(3)));
    println!("{:?} {} {}", Feet(3).partial_cmp(&4), Feet(3).lt(&4), Feet(3).ge(&3));
    // and by the operators
    println!("{} {} {}", Feet(3) == 3, Feet(3) < 4, Feet(3) >= 4);
}
