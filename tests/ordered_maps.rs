// BTreeMap: a map that keeps its keys in order.

use std::cmp::Ordering;
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Deck {
    Hold,
    Main,
    Bridge,
}

// The heaviest first; and of two as heavy as each other, the one whose label reads first.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Crate {
    label: &'static str,
    weight: u32,
}

impl Ord for Crate {
    fn cmp(&self, other: &Self) -> Ordering {
        match other.weight.cmp(&self.weight) {
            Ordering::Equal => self.label.cmp(other.label),
            lighter_or_heavier => lighter_or_heavier,
        }
    }
}

impl PartialOrd for Crate {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

#[derive(Debug, Clone, PartialEq, Default)]
struct Manifest {
    stowed: BTreeMap<String, u32>,
}

struct Seal(u8);

impl Drop for Seal {
    fn drop(&mut self) {
        println!("  seal {} broken", self.0);
    }
}

fn heaviest(stowed: &BTreeMap<String, u32>) -> Option<(&String, &u32)> {
    stowed.iter().max_by_key(|(_, weight)| **weight)
}

fn main() {
    // in, out and asked for
    let mut ages: BTreeMap<&str, u32> = BTreeMap::new();
    println!("{:?} {} {}", ages, ages.len(), ages.is_empty());
    println!("{:?} {:?}", ages.insert("mast", 40), ages.insert("keel", 90));
    println!("{:?} {:?}", ages.insert("sail", 3), ages.insert("mast", 41));
    println!("{:?} {} {}", ages, ages.len(), ages.is_empty());
    println!("{:?} {:?} {}", ages.get("keel"), ages.get("oar"), ages["sail"]);
    println!("{} {}", ages.contains_key("mast"), ages.contains_key("rope"));
    println!("{:?} {:?}", ages.get_key_value("sail"), ages.get_key_value("z"));
    if let Some(age) = ages.get_mut("sail") {
        *age += 1;
    }
    println!("{:?} {:?} {:?}", ages.remove("keel"), ages.remove("keel"), ages);
    println!("{:?} {:?}", ages.remove_entry("mast"), ages);
    ages.clear();
    println!("{:?} {}", ages, ages.len());

    // in order, whatever order they went in
    let mut squares = BTreeMap::new();
    for n in [7i32, -2, 5, 0, -9, 3] {
        squares.insert(n, n * n);
    }
    println!("{:?}", squares);
    println!("{:?}", squares.keys().collect::<Vec<_>>());
    println!("{:?}", squares.values().copied().collect::<Vec<i32>>());
    println!("{:?}", squares.iter().rev().map(|(k, _)| *k).collect::<Vec<_>>());
    println!("{:?} {:?}", squares.keys().next(), squares.keys().next_back());
    println!("{:?} {:?}", squares.first_key_value(), squares.last_key_value());
    println!("{:?}", squares.range(-2..5).collect::<Vec<_>>());
    println!("{:?}", squares.range(-2..=5).map(|(k, v)| k + v).collect::<Vec<_>>());
    println!("{:?}", squares.range(4..).map(|(k, _)| *k).collect::<Vec<_>>());
    println!("{:?}", squares.range(..0).map(|(k, _)| *k).rev().collect::<Vec<_>>());
    println!("{:?}", squares.range(..).count());
    println!("{:?} {:?}", squares.range(1..3).next(), squares.range(100..).next());
    for (_, square) in squares.range_mut(0..4) {
        *square += 1000;
    }
    for (n, square) in &squares {
        print!("{}:{} ", n, square);
    }
    println!();
    for (_, square) in &mut squares {
        *square %= 1000;
    }
    for square in squares.values_mut() {
        *square *= 2;
    }
    for (n, square) in squares.iter_mut() {
        if *n < 0 {
            *square = 0;
        }
    }
    println!("{:?}", squares);
    println!("{:?} {:?}", squares.pop_first(), squares.pop_last());
    println!("{:?} {:?}", squares.pop_first(), squares);
    let upper = squares.split_off(&4);
    println!("{:?} {:?}", squares, upper);
    squares.retain(|n, square| *n > 0 && *square > 10);
    println!("{:?}", squares);
    let mut total = 0;
    for (n, square) in upper {
        total += n + square;
    }
    println!("{}", total);

    // the entry of a key
    let mut tally: BTreeMap<char, usize> = BTreeMap::new();
    for letter in "sassafras".chars() {
        *tally.entry(letter).or_insert(0) += 1;
    }
    println!("{:?}", tally);
    *tally.entry('z').or_default() += 5;
    tally.entry('a').and_modify(|n| *n *= 10).or_insert(77);
    tally.entry('b').and_modify(|n| *n *= 10).or_insert(77);
    let made = *tally.entry('c').or_insert_with(|| 12);
    println!("{:?} {}", tally, made);
    println!("{:?}", tally.entry('q').key());
    println!("{}", tally.len());
    let mut routes: BTreeMap<u8, BTreeMap<u8, f32>> = BTreeMap::new();
    routes.entry(3).or_default().insert(1, 2.5);
    routes.entry(1).or_default().insert(3, 2.5);
    routes.entry(3).or_default().insert(0, 0.25);
    println!("{:?} {:?}", routes, routes[&3].keys().next());
    let mut berths: BTreeMap<Deck, Vec<&str>> = BTreeMap::new();
    berths.entry(Deck::Bridge).or_default().push("mate");
    berths.entry(Deck::Hold).or_default().push("cook");
    berths.entry(Deck::Bridge).or_default().push("master");
    berths.entry(Deck::Main).or_insert_with(Vec::new);
    println!("{:?}", berths);
    println!("{:#?}", berths);

    // made from other things, and into them
    let from_array = BTreeMap::from([(3, 'c'), (1, 'a'), (2, 'b'), (1, 'z')]);
    let collected: BTreeMap<String, usize> = ["pear", "fig", "apple"].iter().map(|w| (w.to_string(), w.len())).collect();
    let mut merged = from_array.clone();
    merged.extend([(9, 'i'), (2, 'B')]);
    merged.extend(vec![(0, 'o')]);
    println!("{:?} {:?} {:?}", from_array, collected, merged);
    let mut more = BTreeMap::from([(5, 'e'), (9, 'I')]);
    merged.append(&mut more);
    println!("{:?} {:?}", merged, more);
    let keys: Vec<i32> = merged.clone().into_keys().collect();
    let values: String = merged.clone().into_values().collect();
    let pairs: Vec<(i32, char)> = merged.into_iter().rev().take(2).collect();
    println!("{:?} {:?} {:?}", keys, values, pairs);
    let empty: BTreeMap<u8, u8> = Default::default();
    println!("{:?} {}", empty, empty == BTreeMap::new());

    // compared
    let a = BTreeMap::from([(1, "one"), (2, "two")]);
    let mut b: BTreeMap<i32, &str> = [(2, "two"), (1, "one")].into_iter().collect();
    println!("{} {}", a == b, a != b);
    b.insert(3, "three");
    println!("{} {} {}", a == b, a < b, a > b);
    b.insert(1, "uno");
    println!("{} {:?}", a < b, a.cmp(&b));
    println!("{:?}", a.iter().zip(b.iter()).filter(|(x, y)| x == y).count());

    // keys that are ordered their own way
    let mut cargo: BTreeMap<Crate, usize> = BTreeMap::new();
    for (label, weight) in [("tea", 30), ("nails", 10), ("silk", 30), ("rope", 45)] {
        cargo.insert(Crate { label, weight }, label.len());
    }
    println!("{:?}", cargo.insert(Crate { label: "silk", weight: 30 }, 9));
    println!("{:?}", cargo);
    println!("{:?} {:?}", cargo.get(&Crate { label: "nails", weight: 10 }), cargo.get(&Crate { label: "nails", weight: 11 }));
    println!("{:?}", cargo.keys().map(|c| c.label).collect::<Vec<_>>());

    // inside other things
    let mut manifest = Manifest::default();
    manifest.stowed.insert(String::from("rope"), 12);
    manifest.stowed.insert(String::from("anchor"), 300);
    manifest.stowed.insert(String::from("lamp"), 2);
    let copy = manifest.clone();
    *manifest.stowed.get_mut("lamp").unwrap() += 1;
    println!("{:?} {:?} {}", manifest, heaviest(&manifest.stowed), manifest == copy);
    println!("{:#?}", copy);

    // what is left in one is dropped with it
    println!("seals");
    let mut sealed: BTreeMap<u8, Seal> = BTreeMap::new();
    sealed.insert(2, Seal(2));
    sealed.insert(1, Seal(1));
    sealed.insert(3, Seal(3));
    sealed.insert(4, Seal(4));
    let old = sealed.insert(2, Seal(20));
    println!("  replaced {}", old.map(|seal| seal.0).unwrap_or(0));
    sealed.remove(&3);
    println!("  removed");
    let first = sealed.pop_first();
    println!("  popped {:?}", first.as_ref().map(|(n, _)| *n));
    drop(first);
    println!("  end");
}
