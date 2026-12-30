// What `entry` gives has the map on loan, and so has what is made of it; and
// the key that it is asked for is in the map from then on.

use std::collections::{BTreeMap, HashMap};

fn by_its_key() {
    let mut map: HashMap<&str, u8> = HashMap::new();
    {
        let text = String::from("ebb");
        map.entry(&text).or_insert(1);
    }
    println!("{:?}", map.len());
}

fn handed_back_twice() {
    let mut map: HashMap<u8, u8> = HashMap::new();
    let one = map.entry(1).or_insert(1);
    let two = map.entry(2).or_insert(2);
    *one += *two;
}

fn cleared_between(map: &mut BTreeMap<u8, u8>) {
    let place = map.entry(1);
    map.clear();
    place.and_modify(|n| *n += 1).or_default();
}

fn main() {}
