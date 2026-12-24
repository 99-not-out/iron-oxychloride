// Nor more than a Duration can hold.
use std::time::Duration;

fn main() {
    let nearly = Duration::MAX - Duration::from_nanos(1);
    println!("{}", nearly + Duration::from_nanos(1) == Duration::MAX);
    println!("{:?}", nearly + Duration::from_nanos(2));
}
