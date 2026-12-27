// A BTreeMap has nothing to hand over for a key it does not hold.

use std::collections::BTreeMap;

fn main() {
    let tides: BTreeMap<&str, f32> = BTreeMap::from([("high", 4.5), ("low", 0.5)]);
    println!("{}", tides["low"] + tides[&"high"]);
    let asked = String::from("slack");
    println!("{}", tides[asked.as_str()]);
}
