// A BTreeMap or a BTreeSet that is lent cannot be changed while the loan is in use, and what
// is moved into one is gone from where it was.

use std::collections::{BTreeMap, BTreeSet};

fn main() {
    let mut tides: BTreeMap<u8, String> = BTreeMap::new();
    tides.insert(1, String::from("ebb"));

    let first = tides.first_key_value();
    tides.insert(2, String::from("flood"));
    println!("{:?}", first);

    let low = tides.get(&1);
    tides.pop_first();
    println!("{:?}", low);

    let span = tides.range(1..3);
    tides.clear();
    println!("{}", span.count());

    let slack = String::from("slack");
    tides.insert(3, slack);
    println!("{}", slack);

    let mut eddies: BTreeMap<char, String> = BTreeMap::new();
    let turning = eddies.entry('n').or_default();
    let again = eddies.range_mut('a'..'z');
    turning.push('!');
    drop(again);

    let mut marks: BTreeSet<String> = BTreeSet::new();
    let buoy = String::from("buoy");
    marks.insert(buoy);
    println!("{}", buoy.len());

    let nearest = marks.first();
    marks.pop_last();
    println!("{:?}", nearest);

    let mut others: BTreeSet<String> = BTreeSet::new();
    let shared = marks.union(&others);
    others.insert(String::from("wreck"));
    println!("{}", shared.count());

    let mut spare = BTreeMap::new();
    spare.insert(9, String::from("neap"));
    let kept = tides.keys();
    tides.append(&mut spare);
    println!("{}", kept.count());

    let upper = tides.split_off(&2);
    let ebb = tides.last_key_value();
    tides.retain(|_, tide| tide.len() > 3);
    println!("{:?} {}", ebb, upper.len());
}
