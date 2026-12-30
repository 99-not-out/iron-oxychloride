// Two enums that have variants of the same names, in another order. Each is
// ordered as it was declared, whatever the other says, wherever the library
// compares two values: `<`, sort, max and min, the ordered collections.

use std::cmp::{max, min, Reverse};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Tide {
    Low,
    High,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Alarm {
    High,
    Low,
}

// one with a variant that holds something, between two that hold nothing
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
enum Berth {
    Low,
    Numbered(u8),
    High,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
struct Reading {
    tide: Tide,
    alarm: Alarm,
}

fn main() {
    // by the operators
    println!("{} {}", Tide::Low < Tide::High, Alarm::Low < Alarm::High);
    println!("{} {}", Tide::High >= Tide::Low, Alarm::High >= Alarm::Low);
    println!("{:?} {:?}", Tide::Low.cmp(&Tide::High), Alarm::Low.cmp(&Alarm::High));
    println!("{:?} {:?}", Tide::Low.partial_cmp(&Tide::High), Alarm::Low.partial_cmp(&Alarm::High));

    // sorted
    let mut tides = vec![Tide::High, Tide::Low, Tide::High, Tide::Low];
    tides.sort();
    let mut alarms = vec![Alarm::High, Alarm::Low, Alarm::High, Alarm::Low];
    alarms.sort();
    println!("{:?} {:?}", tides, alarms);
    tides.sort_by(|a, b| b.cmp(a));
    alarms.sort_unstable();
    println!("{:?} {:?}", tides, alarms);
    println!("{:?} {:?}", [Tide::Low, Tide::High].binary_search(&Tide::High), [Alarm::High, Alarm::Low].binary_search(&Alarm::Low));
    println!("{:?} {:?}", [Tide::High].binary_search(&Tide::Low), [Alarm::High].binary_search(&Alarm::Low));

    // the most and the least
    println!("{:?} {:?}", tides.iter().max(), alarms.iter().max());
    println!("{:?} {:?}", tides.iter().min(), alarms.iter().min());
    println!("{:?} {:?}", max(Tide::Low, Tide::High), max(Alarm::Low, Alarm::High));
    println!("{:?} {:?}", min(Tide::Low, Tide::High), Alarm::Low.min(Alarm::High));
    println!("{:?} {:?}", Tide::High.clamp(Tide::Low, Tide::Low), Alarm::High.max(Alarm::Low));

    // inside other things
    println!("{}", vec![Tide::Low, Tide::High] < vec![Tide::High]);
    println!("{}", vec![Alarm::Low, Alarm::High] < vec![Alarm::High]);
    println!("{}", (1, Tide::Low) < (1, Tide::High));
    println!("{}", (1, Alarm::Low) < (1, Alarm::High));
    println!("{} {}", Some(Tide::Low) < Some(Tide::High), Some(Alarm::Low) < Some(Alarm::High));
    println!("{}", [Alarm::Low, Alarm::Low] > [Alarm::Low, Alarm::High]);
    let lower = Reading { tide: Tide::Low, alarm: Alarm::Low };
    let upper = Reading { tide: Tide::Low, alarm: Alarm::High };
    println!("{} {:?}", lower < upper, lower.cmp(&upper));
    println!("{:?}", Reverse(Alarm::Low).cmp(&Reverse(Alarm::High)));

    // the ordered collections
    let set: BTreeSet<Alarm> = [Alarm::Low, Alarm::High, Alarm::Low].into_iter().collect();
    println!("{:?} {:?}", set, set.first());
    let mut by_tide = BTreeMap::new();
    by_tide.insert(Tide::High, "flood");
    by_tide.insert(Tide::Low, "ebb");
    println!("{:?} {:?}", by_tide, by_tide.keys().next_back());
    let mut heap = BinaryHeap::from(vec![Alarm::High, Alarm::Low, Alarm::High]);
    println!("{:?} {}", heap.pop(), heap.len());
    let mut least = BinaryHeap::new();
    least.push(Reverse(Tide::High));
    least.push(Reverse(Tide::Low));
    println!("{:?}", least.pop().map(|Reverse(tide)| tide));

    // and a variant that holds something, among those that hold nothing
    let mut berths = vec![Berth::High, Berth::Numbered(7), Berth::Low, Berth::Numbered(2)];
    berths.sort();
    println!("{:?}", berths);
    println!("{} {}", Berth::Low < Berth::Numbered(0), Berth::Numbered(200) < Berth::High);
    println!("{:?}", berths.iter().max());
    berths.dedup();
    println!("{}", berths.len());
}
