// A float that is negative is no number of seconds for a Duration.
use std::time::Duration;

fn main() {
    let rate = -0.25;
    println!("{:?}", Duration::from_secs(4).mul_f64(0.25));
    println!("{:?}", Duration::from_secs(4).mul_f64(rate));
}
