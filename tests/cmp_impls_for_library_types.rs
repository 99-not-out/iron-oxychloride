// A program may write an impl of PartialEq or of PartialOrd for a type of the library's,
// where what that is compared with is a type of the program's: `impl PartialEq<Feet> for
// u32`. It answers for a `u32 == Feet`, as it is written and where a Vec, an array or a
// slice holds the two.
use std::cmp::Ordering;

// (nothing compares a Feet with a Feet: it is only ever on the right)
#[derive(Debug)]
struct Feet(u32);

impl PartialEq<Feet> for u32 {
    fn eq(&self, other: &Feet) -> bool {
        *self == other.0
    }
}

impl PartialOrd<Feet> for u32 {
    fn partial_cmp(&self, other: &Feet) -> Option<Ordering> {
        self.partial_cmp(&other.0)
    }
}

impl PartialEq<Feet> for str {
    fn eq(&self, other: &Feet) -> bool {
        self.parse::<u32>().ok() == Some(other.0)
    }
}

impl PartialEq<Feet> for (u32, u32) {
    fn eq(&self, other: &Feet) -> bool {
        self.0 + self.1 == other.0
    }
}

// (and one that compares both ways round, and with itself)
#[derive(Debug, PartialEq)]
struct Yards(u32);

impl PartialEq<u32> for Yards {
    fn eq(&self, other: &u32) -> bool {
        self.0 == *other
    }
}

impl PartialEq<Yards> for u32 {
    fn eq(&self, other: &Yards) -> bool {
        *self == other.0
    }
}

fn same<A: PartialEq<B>, B>(a: &A, b: &B) -> bool {
    a == b
}

fn below<A: PartialOrd<B>, B>(a: A, b: B) -> bool {
    a < b
}

fn main() {
    println!("{} {} {}", 3u32 == Feet(3), 3u32 != Feet(3), 3 == Feet(4));
    println!("{} {} {}", 2u32 < Feet(3), 5u32 >= Feet(6), 5 <= Feet(5));
    println!("{:?}", 4u32.partial_cmp(&Feet(9)));
    println!("{} {}", *"12" == Feet(12), *"twelve" == Feet(12));
    println!("{} {}", (5, 7) == Feet(12), (5u32, 7u32) != Feet(12));

    println!("{} {}", vec![1u32, 2] == vec![Feet(1), Feet(2)], vec![1u32, 2] == vec![Feet(1), Feet(3)]);
    println!("{} {}", [4u32, 5] == [Feet(4), Feet(5)], [4, 5] != [Feet(4), Feet(6)]);
    println!("{} {}", vec![1u32] == [Feet(1)], &[1u32][..] == &[Feet(2)][..]);
    println!("{}", vec![(1u32, 2u32), (3, 4)] == vec![Feet(3), Feet(7)]);

    println!("{} {} {}", 3u32 == Yards(3), Yards(3) == 3u32, Yards(3) == Yards(3));
    println!("{} {}", vec![1u32, 2] == vec![Yards(1), Yards(2)], vec![Yards(1)] == vec![2u32]);
    println!("{} {}", [Yards(1)] != [Yards(2)], vec![vec![1u32]] == vec![vec![Yards(1)]]);

    println!("{} {}", same(&3u32, &Feet(3)), same(&vec![3u32], &vec![Feet(4)]));
    println!("{} {}", below(3u32, Feet(4)), below(4u32, Feet(4)));
    let feet = vec![Feet(1), Feet(5), Feet(9)];
    println!("{:?}", feet.iter().position(|f| 5u32 == *f));
    println!("{}", feet.iter().filter(|f| 4u32 < **f).count());
}
