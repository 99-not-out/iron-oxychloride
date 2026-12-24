// A Duration is not divided into no parts.
use std::time::Duration;

fn main() {
    let shift = Duration::from_secs(8 * 3_600);
    for crews in [3, 2, 0] {
        println!("{:?} each", shift / crews);
    }
}
