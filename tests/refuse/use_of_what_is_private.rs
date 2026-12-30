// A `use` of a name that is a type and a value, both of them private, is
// refused as one of the type; and of a name that is private in a module on
// the way, as one of the module.

#[allow(non_camel_case_types)]
mod yard {
    struct spar {
        length: u32,
    }

    fn spar() -> u32 {
        4
    }

    fn halyard() -> u32 {
        6
    }

    mod locker {
        pub fn shackle() -> u32 {
            2
        }
    }
}

use yard::halyard;
use yard::locker::shackle;
use yard::spar;

fn main() {}
