// Seconds without end are not a Duration.
use std::time::Duration;

fn main() {
    let brief = Duration::from_secs_f64(0.0);
    println!("{:?} {}", brief, brief.is_zero());
    let endless = Duration::from_secs_f64(f64::INFINITY);
    println!("{:?}", endless);
}
