// The same, found out by unwrap: the panic shows the error as {:?} does.

use std::fs;

fn main() {
    println!("reading the log");
    let log = fs::read_to_string("ship.log").unwrap();
    println!("{} lines", log.lines().count());
}
