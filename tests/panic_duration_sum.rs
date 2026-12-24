// Summing durations is checked too.
use std::time::Duration;

fn main() {
    let spans = vec![Duration::from_secs(u64::MAX / 2), Duration::from_secs(u64::MAX / 2)];
    println!("{}", spans.iter().sum::<Duration>().as_secs() == u64::MAX - 1);
    let more = [spans[0], spans[1], Duration::from_secs(2)];
    println!("{:?}", more.iter().sum::<Duration>());
}
