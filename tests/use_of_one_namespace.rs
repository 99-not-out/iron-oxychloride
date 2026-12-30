// A name can be a type and a value at once, and a `use` brings in whichever
// of the two may be named where it is written: that the other is private is
// no error.

#[allow(non_camel_case_types)]
mod yard {
    pub struct spar {
        pub length: u32,
    }

    fn spar() -> u32 {
        4
    }

    pub fn doubled() -> u32 {
        spar() * 2
    }
}

#[allow(non_camel_case_types)]
mod dock {
    struct crane {
        reach: u32,
    }

    pub fn crane() -> u32 {
        let own = crane { reach: 7 };
        own.reach
    }

    pub mod berth {
        pub use super::crane;

        pub fn twice() -> u32 {
            crane() + crane()
        }
    }
}

// (the same by way of a `use` that hands it on, by a list, by another name
// and by a `*`)
use dock::crane;
use yard::{doubled, spar};

mod renamed {
    use crate::dock::berth::crane as hoist;
    use crate::yard::spar as beam;

    pub fn all() -> (u32, u32) {
        let made = beam { length: 3 };
        (hoist(), made.length)
    }
}

mod starred {
    use crate::dock::*;
    use crate::yard::*;

    pub fn all() -> (u32, u32, u32) {
        let made = spar { length: 11 };
        (crane(), made.length, berth::twice())
    }
}

fn main() {
    let made = spar { length: 9 };
    println!("{} {} {}", made.length, doubled(), crane());
    println!("{:?} {:?}", renamed::all(), starred::all());
}
