// Multiplying a Duration by a number is checked as adding is.
use std::time::Duration;

fn main() {
    let year = Duration::from_secs(31_557_600);
    println!("{:?}", year * 1_000);
    println!("{:?}", 4_000_000_000 * (year * 4_000_000_000));
}
