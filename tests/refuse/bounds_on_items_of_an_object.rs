// An object says what its associated types are, and not what they can do.

use std::fmt::Display;

fn listed(things: &mut dyn Iterator<Item: Display>) -> usize {
    things.count()
}

fn main() {
    println!("{}", listed(&mut [1].iter()));
}
