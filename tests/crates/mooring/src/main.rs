//! Moors a boat with what its crates have: they are compiled once, and kept.

use rope::{Line, Strength};
use splice::Splice;
use std::io::Read;

#[derive(Splice, Debug)]
struct Cleat {
    bow: u32,
    stern: u32,
}

fn main() {
    let cleat = Cleat { bow: 2, stern: 3 };
    println!("{:?} holds {}", cleat, cleat.spliced());
    let line = Line::new(vec![cleat.bow, cleat.stern]);
    println!("{} of {}", line.strength(), rope::MADE_FOR);
    println!("{:?} {}", line.longest(), rope::MAKER.unwrap_or("unsigned"));
    println!("{}", bollard::holds(&line));

    let given: Vec<String> = std::env::args().skip(1).collect();
    let mut told = String::new();
    std::io::stdin().read_to_string(&mut told).unwrap();
    println!("{given:?} {told:?}");
    if given.iter().any(|word| word == "slip") {
        panic!("the mooring slipped");
    }
}
