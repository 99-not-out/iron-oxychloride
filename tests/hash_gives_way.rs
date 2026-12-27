// A HashMap that is given a key it has already keeps its own key: the one that came is
// dropped, and then the value that gives way to the new one. That is so when it is filled
// from an iterator or an array, too. A HashSet keeps the element it has.

use std::collections::{HashMap, HashSet};

#[derive(Debug, PartialEq, Eq, Hash)]
struct Badge(u8);

impl Drop for Badge {
    fn drop(&mut self) {
        println!("    badge {} handed in", self.0);
    }
}

#[derive(Debug)]
struct Locker(&'static str);

impl Drop for Locker {
    fn drop(&mut self) {
        println!("    locker {} emptied", self.0);
    }
}

fn main() {
    println!("extend");
    let mut room: HashMap<Badge, Locker> = HashMap::new();
    room.insert(Badge(4), Locker("d"));
    room.extend([(Badge(4), Locker("D"))]);
    println!("  {:?}", room);
    println!("retain");
    room.insert(Badge(5), Locker("e"));
    room.retain(|badge, _| badge.0 == 5);
    println!("  {:?}", room);
    room.retain(|_, locker| locker.0 != "e");
    println!("  {}", room.len());

    println!("collect");
    let pairs = vec![(Badge(7), Locker("first")), (Badge(7), Locker("second")), (Badge(7), Locker("third"))];
    let made: HashMap<Badge, Locker> = pairs.into_iter().collect();
    println!("  {:?}", made);
    drop(made);
    println!("from");
    let made = HashMap::from([(Badge(8), Locker("first")), (Badge(8), Locker("second"))]);
    println!("  {:?}", made);
    drop(made);
    println!("from_iter");
    let made: HashMap<Badge, Locker> = HashMap::from_iter([(Badge(9), Locker("first")), (Badge(9), Locker("second"))]);
    println!("  {:?}", made);
    drop(made);

    println!("set collect");
    let set: HashSet<Badge> = vec![Badge(1), Badge(1)].into_iter().collect();
    println!("  {:?}", set);
    drop(set);
    println!("set from");
    let set = HashSet::from([Badge(2), Badge(2), Badge(2)]);
    println!("  {:?}", set);
    drop(set);
    println!("set from_iter");
    let set: HashSet<Badge> = HashSet::from_iter(vec![Badge(3), Badge(3)]);
    println!("  {:?}", set);
    println!("end");
}
