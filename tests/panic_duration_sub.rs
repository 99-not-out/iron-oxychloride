// A Duration cannot be less than nothing.
use std::time::Duration;

fn main() {
    let spent = Duration::from_millis(1_500);
    let budget = Duration::from_secs(1);
    println!("{:?} over", spent - budget);
    println!("{:?} left", budget - spent);
}
