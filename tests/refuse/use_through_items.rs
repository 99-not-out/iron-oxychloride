// A `use` whose path goes on through something that is no module: a struct,
// a variant, a function, a constant, of the program's or of the library's.
// What rustc calls unresolved is the path as far as that thing.

mod yard {
    pub struct Spar;
    impl Spar {
        pub fn new() -> Spar {
            Spar
        }
    }
    pub enum Knot {
        Reef,
        Bend,
    }
    pub fn hauled() {}
    pub const SPAN: u8 = 3;
}

use yard::Spar::new;
use yard::Knot::Reef::tied;
use yard::hauled::again;
use yard::SPAN::wide;
use std::string::String::from_utf8;
use core::primitive::u8::MAX;
use std::cmp::{self, Ordering::Less::then};
use std::mem::{swap::both, take};

fn main() {}
