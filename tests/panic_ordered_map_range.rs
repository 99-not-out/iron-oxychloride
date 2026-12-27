// The range that a BTreeMap is asked for runs upwards.

use std::collections::BTreeMap;

fn main() {
    let fathoms: BTreeMap<u32, char> = (1..6).zip("abcde".chars()).collect();
    let (from, to) = (4, 2);
    println!("{:?}", fathoms.range(to..from).collect::<Vec<_>>());
    println!("{:?}", fathoms.range(from..from).collect::<Vec<_>>());
    println!("{:?}", fathoms.range(from..to).collect::<Vec<_>>());
}
