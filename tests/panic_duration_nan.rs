// Nor is one that is not a number, or is too big for the seconds to be counted.
use std::time::Duration;

fn main() {
    let none = Duration::ZERO;
    println!("{:?}", none.div_f64(4.0));
    println!("{:?}", none.div_f64(0.0));
}
