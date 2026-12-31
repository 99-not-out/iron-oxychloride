// A macro that a `use` makes an item of: called by a path, brought in by another `use`,
// under another name, and above the line that defines it.

mod gauge {
    pub fn early() -> u32 {
        // (defined further down, in a module that comes later)
        crate::rig::knots!(3) + crate::rig::twice!(4)
    }
}

mod rig {
    macro_rules! knots {
        ($n:expr) => {
            $n * 2
        };
    }
    pub(crate) use knots;

    macro_rules! double {
        ($n:expr) => {
            $n + $n
        };
    }
    pub(crate) use double as twice;

    macro_rules! hail {
        ($($name:ident),*) => {
            vec![$(stringify!($name)),*]
        };
    }
    pub(crate) use {hail, knots as speed};

    pub mod bow {
        use super::knots;
        use crate::rig::twice as doubled;

        pub fn both(n: u32) -> u32 {
            knots!(n) + doubled!(n)
        }
    }
}

use rig::hail;

macro_rules! outer {
    ($n:expr) => {
        $crate::rig::speed!($n) + rig::knots!(1)
    };
}

fn main() {
    println!("{}", gauge::early());
    println!("{}", rig::bow::both(5));
    println!("{:?}", hail!(fore, aft));
    println!("{}", outer!(10));
    {
        use crate::rig::speed as pace;
        println!("{}", pace!(6));
    }
    let vessel = self::rig::hail![sloop];
    println!("{vessel:?}");
}
