// An order that a program writes for a type of its own is the order of that
// type wherever the library compares two of its values, and inside whatever
// holds them.

use std::cmp::{Ordering, Reverse};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};

// The watches of a night, written here by the hour that each begins at, and
// ordered as they are kept: the first watch begins the evening before.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Watch {
    Middle,
    Morning,
    First,
}

impl Watch {
    fn begins(self) -> u8 {
        match self {
            Watch::First => 20,
            Watch::Middle => 0,
            Watch::Morning => 4,
        }
    }
}

impl Ord for Watch {
    fn cmp(&self, other: &Self) -> Ordering {
        // the middle watch begins at midnight, and comes after the first
        let hours = |watch: &Watch| (watch.begins() + 4) % 24;
        hours(self).cmp(&hours(other))
    }
}

impl PartialOrd for Watch {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

// A struct that is ordered by one of its fields, the longest first.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Cable {
    name: &'static str,
    fathoms: u32,
}

impl Ord for Cable {
    fn cmp(&self, other: &Self) -> Ordering {
        other.fathoms.cmp(&self.fathoms).then_with(|| self.name.cmp(other.name))
    }
}

impl PartialOrd for Cable {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

// One that holds them, and derives its order from theirs.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Duty {
    watch: Watch,
    cable: Cable,
}

fn cable(name: &'static str, fathoms: u32) -> Cable {
    Cable { name, fathoms }
}

fn main() {
    let night = vec![Watch::Morning, Watch::First, Watch::Middle];

    let mut kept = night.clone();
    kept.sort();
    println!("{:?}", kept);
    kept.sort_unstable_by(|a, b| b.cmp(a));
    println!("{:?}", kept);
    println!("{:?} {:?}", night.iter().max(), night.iter().min());
    println!("{:?} {:?}", night.iter().copied().max(), night.iter().copied().min());
    println!("{} {}", Watch::First < Watch::Middle, Watch::Morning <= Watch::Middle);
    println!("{:?}", Watch::Middle.max(Watch::Morning));
    println!("{:?}", std::cmp::min(Watch::Middle, Watch::First));
    println!("{:?}", Watch::First.clamp(Watch::Middle, Watch::Morning));

    // inside other things
    println!("{}", vec![Watch::First, Watch::Morning] < vec![Watch::Middle]);
    println!("{:?}", (Watch::Morning, 1).cmp(&(Watch::First, 2)));
    println!("{:?}", Some(Watch::Middle).cmp(&Some(Watch::Morning)));
    println!("{:?}", [Watch::Middle; 2].partial_cmp(&[Watch::Middle, Watch::First]));
    println!("{:?}", Reverse(Watch::First).cmp(&Reverse(Watch::Morning)));
    let mut pairs = vec![(Watch::Morning, 'a'), (Watch::First, 'c'), (Watch::First, 'b')];
    pairs.sort();
    println!("{:?}", pairs);
    println!("{:?}", pairs.iter().map(|pair| pair.0).max());
    println!("{:?}", pairs.iter().max_by_key(|pair| pair.0));
    pairs.sort_by_key(|pair| Reverse(pair.0));
    println!("{:?}", pairs);

    // the ordered collections
    let watches: BTreeSet<Watch> = night.iter().copied().collect();
    println!("{:?} {:?} {:?}", watches, watches.first(), watches.last());
    println!("{:?}", watches.range(Watch::Middle..).collect::<Vec<_>>());
    let mut hands = BTreeMap::new();
    for (watch, count) in [(Watch::Morning, 3), (Watch::First, 5), (Watch::Middle, 2)] {
        hands.insert(watch, count);
    }
    println!("{:?} {:?}", hands, hands.first_key_value());
    let mut heap: BinaryHeap<Watch> = night.iter().copied().collect();
    print!("{:?}", heap.peek());
    while let Some(watch) = heap.pop() {
        print!(" {:?}", watch);
    }
    println!();

    // a struct with an order of its own, and one that derives from it
    let mut cables = vec![cable("bower", 90), cable("kedge", 40), cable("sheet", 120), cable("stream", 90)];
    cables.sort();
    println!("{:?}", cables.iter().map(|c| c.name).collect::<Vec<_>>());
    println!("{:?}", cables.iter().max().map(|c| c.name));
    println!("{:?}", cables.binary_search(&cable("kedge", 40)));
    println!("{}", cable("kedge", 40) > cable("sheet", 120));
    let longest: BTreeSet<Cable> = cables.iter().cloned().collect();
    println!("{:?}", longest.iter().next().map(|c| c.fathoms));

    let early = Duty { watch: Watch::First, cable: cable("kedge", 40) };
    let late = Duty { watch: Watch::Middle, cable: cable("sheet", 120) };
    let same = Duty { watch: Watch::First, cable: cable("sheet", 120) };
    println!("{} {} {:?}", early < late, early < same, same.cmp(&early));
    let mut duties = vec![late.clone(), early.clone(), same.clone()];
    duties.sort();
    println!("{:?}", duties.iter().map(|d| (d.watch, d.cable.name)).collect::<Vec<_>>());
    println!("{:?}", duties.iter().min().map(|d| d.cable.name));
}
