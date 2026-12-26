// A program in several files. `mod quay;` is the module in quay.rs, or in
// quay/mod.rs, beside this file; a module that one of those declares is in
// the directory that is named after it.

mod quay;

mod yard {
    // (a module that is written here may have one in a file: yard/crane.rs)
    pub mod crane;

    pub fn idle() -> bool {
        !crane::lifting(0)
    }
}

// (the file of a module that is left out is never looked for)
#[cfg(test)]
mod sea_trials;

use quay::berth::{self, Mooring};

fn main() {
    println!("the quay is {} metres long", quay::length());
    println!("the yard is idle: {}", yard::idle());
    let mut mooring = Mooring::new("Halcyon");
    mooring.take_up(berth::bollard::count() + 3);
    println!("{mooring:?}");
    println!("{}", quay::describe(&mooring));
    println!("{}", yard::crane::Crane::default().lift(12));
}
