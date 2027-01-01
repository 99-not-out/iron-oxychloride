// An exported macro is at the root of its crate, and a path leads to it there
// by `super` and `self` as well as by `crate`.

#[macro_export]
macro_rules! tonnage {
    ($hold:expr) => {
        $hold.0 * 2
    };
    ($hold:expr, $more:expr) => {
        $crate::tonnage!($hold) + $more
    };
}

use self::tonnage as burden;

pub struct Hold(pub i32);

mod quay {
    use super::{tonnage, Hold};

    pub fn berth(hold: Hold) -> i32 {
        tonnage!(hold, 1)
    }

    pub mod crane {
        use super::super::tonnage as lift;
        use super::super::Hold;

        pub fn hoist() -> i32 {
            lift!(Hold(5)) + super::super::tonnage!(Hold(1))
        }
    }
}

mod office {
    macro_rules! tally {
        ($($one:expr),*) => { 0 $(+ $one)* };
    }
    pub(crate) use tally;

    pub mod desk {
        pub fn sum() -> i32 {
            super::tally!(1, 2, 3) + super::super::office::tally!(4)
        }
    }
}

fn main() {
    println!("{} {}", quay::berth(Hold(4)), quay::crane::hoist());
    println!("{} {}", burden!(Hold(6)), office::desk::sum());
}
