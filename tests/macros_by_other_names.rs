// What an `extern crate` or a `use` calls a crate or a macro of the library's
// is what it is called from there on.
extern crate alloc as heap;
extern crate core as bare;
extern crate self as harbour;
extern crate std as base;

use base::println as say;
use heap::string::{String, ToString};
use std::{format as text, vec as row};

pub struct Buoy(pub u8);

pub mod lamps {
    // (handed on, for what calls them by a path)
    pub use core::{concat, stringify};
    pub(crate) use std::matches as fits;

    pub fn lit() -> u8 {
        4
    }

    pub mod inner {
        pub fn twice() -> u8 {
            harbour::lamps::lit() * 2
        }
    }
}

mod yard {
    extern crate std as planks;

    pub fn label(n: u8) -> planks::string::String {
        planks::format!("<{n}>")
    }
}

macro_rules! named {
    ($name:ident) => {
        $crate::lamps::concat!("the ", $crate::lamps::stringify!($name), "!")
    };
}

macro_rules! from_outside {
    () => {
        ::harbour::lamps::lit() + harbour::lamps::inner::twice()
    };
}

use lamps::fits;

fn main() {
    base::println!("{}", base::cmp::max(1, 2));
    let mut sizes = base::vec![1, 2];
    sizes.extend(heap::vec![3; 2]);
    ::base::println!("{sizes:?} {}", ::base::mem::size_of::<u32>());

    say!("{} {}", from_outside!(), ::harbour::Buoy(9).0);
    let few: base::vec::Vec<u8> = row![7, 8];
    let said: String = text!("{few:?}");
    say!("{said} {}", 30.to_string());
    say!("{} {}", fits!(few.len(), 2 | 3), crate::lamps::fits!(1, 2));
    say!("{}", named!(quay));
    say!("{}", yard::label(5));

    bare::assert!(few.len() == 2);
    bare::assert_eq!(few[0], 7, "the first of {few:?}");
    match "a + b" {
        bare::stringify!(a + b) => base::print!("same\n"),
        _ => base::print!("other\n"),
    }
}
