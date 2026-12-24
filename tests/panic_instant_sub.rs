// And cannot be put back before the first moment there is.
use std::time::{Duration, Instant};

fn main() {
    let now = Instant::now();
    let earlier = now - Duration::from_secs(1);
    println!("{}", earlier < now);
    let never = now - Duration::MAX;
    println!("{}", never < earlier);
}
