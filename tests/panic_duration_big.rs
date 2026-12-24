// A Duration counts its seconds in a u64: 2^64 of them, given as a float, are one too many.
use std::time::Duration;

fn main() {
    let most = Duration::from_secs_f64(18_446_744_073_709_549_568.0);
    println!("{}", most.as_secs());
    let over = Duration::from_secs_f64(18_446_744_073_709_551_616.0);
    println!("{:?}", over);
}
