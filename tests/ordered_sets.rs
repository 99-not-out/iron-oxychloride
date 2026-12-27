// BTreeSet: a set that keeps what is in it in order.

use std::cmp::Ordering;
use std::collections::BTreeSet;

// Ordered by how far it has to go, and then by name.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Leg {
    miles: u32,
    port: String,
}

impl PartialOrd for Leg {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Leg {
    fn cmp(&self, other: &Self) -> Ordering {
        if self.miles == other.miles {
            self.port.cmp(&other.port)
        } else {
            self.miles.cmp(&other.miles)
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Default)]
struct Watch {
    hands: BTreeSet<String>,
}

fn leg(miles: u32, port: &str) -> Leg {
    Leg { miles, port: port.to_string() }
}

fn evens(of: &BTreeSet<i32>) -> BTreeSet<i32> {
    of.iter().filter(|n| *n % 2 == 0).cloned().collect()
}

fn main() {
    let mut depths: BTreeSet<i32> = BTreeSet::new();
    println!("{:?} {} {}", depths, depths.len(), depths.is_empty());
    println!("{} {} {}", depths.insert(40), depths.insert(-3), depths.insert(40));
    for depth in [12, 7, 99, 7, 0] {
        depths.insert(depth);
    }
    println!("{:?} {} {}", depths, depths.len(), depths.is_empty());
    println!("{} {} {:?} {:?}", depths.contains(&7), depths.contains(&8), depths.get(&12), depths.get(&13));
    println!("{:?} {:?}", depths.first(), depths.last());
    println!("{:?}", depths.iter().rev().collect::<Vec<_>>());
    println!("{:?}", depths.range(1..41).collect::<Vec<_>>());
    println!("{:?} {:?}", depths.range(..=0).last(), depths.range(50..).next());
    println!("{:?} {:?}", depths.iter().next(), depths.iter().next_back());
    println!("{} {}", depths.remove(&12), depths.remove(&12));
    println!("{:?} {:?} {:?}", depths.take(&99), depths.take(&99), depths.replace(7));
    println!("{:?} {:?} {:?}", depths.pop_first(), depths.pop_last(), depths);
    println!("{:?}", evens(&depths));
    depths.retain(|d| *d > 0);
    println!("{:?}", depths);
    depths.clear();
    println!("{:?} {:?}", depths, depths.first());
    println!("{:?}", depths.pop_last());

    let low: BTreeSet<u8> = (1..=6).collect();
    let odd = BTreeSet::from([9, 1, 5, 3, 7]);
    println!("{:?} {:?}", low, odd);
    println!("{:?}", low.union(&odd).collect::<Vec<_>>());
    println!("{:?}", low.intersection(&odd).collect::<Vec<_>>());
    println!("{:?}", low.difference(&odd).collect::<Vec<_>>());
    println!("{:?}", odd.difference(&low).collect::<Vec<_>>());
    println!("{:?}", low.symmetric_difference(&odd).collect::<Vec<_>>());
    println!("{:?} {:?}", &low | &odd, &low & &odd);
    println!("{:?} {:?}", &low - &odd, &low ^ &odd);
    let small: BTreeSet<u8> = [3, 5].into_iter().collect();
    println!("{} {} {}", small.is_subset(&odd), odd.is_subset(&small), odd.is_superset(&small));
    println!("{} {}", small.is_disjoint(&low), small.is_disjoint(&BTreeSet::from([2, 4])));
    let mut all = low.clone();
    all.extend(odd.iter().copied());
    all.extend([0, 20]);
    let mut high = all.split_off(&6);
    println!("{:?} {:?}", all, high);
    all.append(&mut high);
    println!("{:?} {:?} {}", all, high, all.iter().map(|n| *n as u32).sum::<u32>());
    let mut seen = Vec::new();
    for n in &all {
        seen.push(n * 2);
    }
    for n in all {
        seen.push(n);
    }
    println!("{:?}", seen);

    let a = BTreeSet::from(["b", "a"]);
    let mut b: BTreeSet<&str> = BTreeSet::new();
    b.insert("a");
    b.insert("b");
    println!("{} {} {}", a == b, a != b, a < b);
    b.insert("c");
    println!("{} {} {} {:?}", a == b, a < b, a > b, a.cmp(&b));
    let words: BTreeSet<String> = "the quick brown fox jumps over the lazy dog".split(' ').map(String::from).collect();
    println!("{:?} {}", words, words.contains("fox"));
    println!("{:?}", words.iter().map(|w| w.len()).collect::<BTreeSet<_>>());
    let letters: BTreeSet<char> = "mississippi".chars().collect();
    println!("{:?}", letters);
    println!("{:?}", letters.into_iter().rev().collect::<String>());

    let mut route: BTreeSet<Leg> = BTreeSet::new();
    route.insert(leg(300, "Leith"));
    route.insert(leg(40, "Hull"));
    route.insert(leg(300, "Bergen"));
    route.insert(leg(40, "Hull"));
    println!("{}", route.len());
    println!("{:?}", route.iter().map(|l| l.port.as_str()).collect::<Vec<_>>());
    while let Some(next) = route.pop_first() {
        print!("{}:{} ", next.port, next.miles);
        if next.miles == 40 {
            route.insert(leg(next.miles + 100, "Whitby"));
        }
    }
    println!();
    println!("{:?} {:?}", route.first(), leg(1, "a").cmp(&leg(1, "b")));

    let mut watch = Watch::default();
    watch.hands.insert(String::from("mate"));
    watch.hands.insert(String::from("bosun"));
    let other = Watch { hands: BTreeSet::from([String::from("cook")]) };
    println!("{:?} {} {}", watch, watch == other, watch < other);
    println!("{:#?}", watch);
    let mut nested: BTreeSet<BTreeSet<u8>> = BTreeSet::new();
    nested.insert(BTreeSet::from([2, 1]));
    nested.insert(BTreeSet::new());
    nested.insert(BTreeSet::from([1]));
    nested.insert(BTreeSet::from([1, 2]));
    println!("{:?} {}", nested, nested.len());
    let pairs: BTreeSet<(u8, char)> = [(2, 'x'), (1, 'z'), (2, 'a')].into_iter().collect();
    println!("{:?} {:?}", pairs, pairs.range((2, 'b')..).next());
    let empty: BTreeSet<u8> = Default::default();
    println!("{:?} {}", empty, empty == BTreeSet::new());
}
