// Nanoseconds past a whole second carry into the seconds, which can overflow.
use std::time::Duration;

fn main() {
    println!("{:?}", Duration::new(u64::MAX - 1, 1_999_999_999));
    println!("{:?}", Duration::new(u64::MAX, 1_000_000_000));
}
