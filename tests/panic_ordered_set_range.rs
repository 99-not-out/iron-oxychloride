// And so does the range that a BTreeSet is asked for.

use std::collections::BTreeSet;

fn main() {
    let marks: BTreeSet<i16> = [30, -10, 20].into_iter().collect();
    let (from, to) = (25, -10);
    println!("{:?}", marks.range(to..=from).collect::<Vec<_>>());
    println!("{:?}", marks.range(to..=to).collect::<Vec<_>>());
    println!("{:?}", marks.range(from..=to).collect::<Vec<_>>());
}
