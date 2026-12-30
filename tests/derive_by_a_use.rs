// A derive macro named by a path that a `use` gives the start of: it is where
// the trait of its name is, whatever the module is called here, and the
// preludes have them all.

use std::fmt;
use std::cmp as order;
use core::prelude::rust_2021 as early;

#[derive(fmt::Debug, order::PartialEq, early::Clone)]
struct Peg(u8);

mod rack {
    use std::{clone, hash};

    #[derive(clone::Clone, hash::Hash, super::fmt::Debug, std::prelude::v1::PartialEq, core::cmp::Eq)]
    pub struct Hook {
        pub at: u8,
    }
}

fn main() {
    let peg = Peg(3);
    println!("{:?} {}", peg.clone(), peg == Peg(3));
    let hook = rack::Hook { at: 4 };
    println!("{:?} {}", hook.clone(), hook == rack::Hook { at: 5 });
}
