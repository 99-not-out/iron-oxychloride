//! What a collection, an Option or a tuple holds is compared by the impl for
//! the reference that it is, where the program has written one.

use std::cmp::Ordering;

#[derive(Debug)]
struct Buoy {
    depth: u8,
}

// (one lies a fathom deeper than its chart says)
impl PartialEq<u8> for &Buoy {
    fn eq(&self, charted: &u8) -> bool {
        self.depth == *charted + 1
    }
}

impl PartialEq<&Buoy> for u8 {
    fn eq(&self, buoy: &&Buoy) -> bool {
        buoy.depth == *self + 1
    }
}

impl PartialOrd<u8> for &Buoy {
    fn partial_cmp(&self, charted: &u8) -> Option<Ordering> {
        (self.depth - 1).partial_cmp(charted)
    }
}

struct Anchor(u8);

impl PartialEq<u8> for &mut Anchor {
    fn eq(&self, held: &u8) -> bool {
        self.0 == *held * 2
    }
}

// Each is equal to another as well, which is another impl.
#[derive(Debug, PartialEq)]
struct Lamp(u8);

impl PartialEq<u8> for &Lamp {
    fn eq(&self, lit: &u8) -> bool {
        self.0 == *lit + 1
    }
}

fn main() {
    let (near, far) = (Buoy { depth: 3 }, Buoy { depth: 5 });
    println!("{} {}", &near == 2u8, &near < 3u8);
    println!("{} {}", vec![&near] == vec![2u8], [&near] == [3u8]);
    println!("{} {}", vec![2u8] == vec![&near], [2u8, 4] == [&near, &far]);
    println!("{}", [&near, &far][..] == [2u8, 4][..]);
    println!(
        "{}",
        vec![vec![&near], vec![&far]] == vec![vec![2u8], vec![4]]
    );
    println!("{}", vec![&near, &far] == vec![2u8]);

    let mut anchor = Anchor(8);
    println!("{}", &mut anchor == 4u8);
    println!("{}", vec![&mut anchor] == vec![4u8]);

    let lamp = Lamp(3);
    println!(
        "{} {}",
        vec![&lamp] == vec![2u8],
        vec![&lamp] == vec![&Lamp(3)]
    );
    println!(
        "{} {}",
        Some(&lamp) == Some(&Lamp(4)),
        (&lamp, 1) == (&Lamp(3), 1)
    );
    assert_eq!(vec![&lamp], [&lamp]);
}
