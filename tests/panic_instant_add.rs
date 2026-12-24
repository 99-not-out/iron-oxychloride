// An Instant has its limits as well, far off as they are.
use std::time::{Duration, Instant};

fn main() {
    let now = Instant::now();
    let soon = now + Duration::from_secs(86_400);
    println!("{}", soon > now);
    let never = now + Duration::MAX;
    println!("{}", never > soon);
}
