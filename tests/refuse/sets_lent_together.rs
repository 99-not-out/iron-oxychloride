// What goes over two sets has both of them on loan: neither can be changed until it is done
// with, whichever of the two the method was called on.

use std::collections::{BTreeSet, HashSet};

fn main() {
    let mut inbound: HashSet<u16> = HashSet::from([1, 2, 3]);
    let mut outbound: HashSet<u16> = HashSet::from([3, 4]);

    let either = inbound.union(&outbound);
    outbound.insert(5);
    println!("{}", either.count());

    let both = inbound.intersection(&outbound);
    outbound.clear();
    println!("{}", both.count());

    let only = inbound.difference(&outbound);
    outbound.remove(&3);
    inbound.remove(&1);
    println!("{}", only.count());

    let one = inbound.symmetric_difference(&outbound);
    outbound.retain(|n| *n > 3);
    println!("{}", one.count());

    let mut moored: BTreeSet<String> = BTreeSet::new();
    let mut adrift: BTreeSet<String> = BTreeSet::new();
    moored.insert(String::from("ketch"));

    let either = moored.union(&adrift);
    adrift.insert(String::from("yawl"));
    println!("{}", either.count());

    let both = moored.intersection(&adrift);
    adrift.pop_first();
    println!("{}", both.count());

    let only = moored.difference(&adrift);
    adrift.clear();
    moored.clear();
    println!("{}", only.count());

    let one = moored.symmetric_difference(&adrift).next();
    adrift.pop_last();
    println!("{:?}", one);

    // and what is done with is no loan
    let total = moored.union(&adrift).count();
    adrift.insert(String::from("sloop"));
    println!("{}", total);
}
