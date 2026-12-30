// What is behind a reference to a reference was lent by what the inner one
// was, and not by where that is kept: so the place that the outer one is to
// can be written to again while what was taken through it is in use. And what
// a method hands back of what a call gave is lent no longer than it is used.

use std::collections::{BTreeSet, HashMap};

struct Hold {
    crates: Vec<u32>,
}

impl Hold {
    fn crates(&mut self) -> &mut Vec<u32> {
        &mut self.crates
    }
}

fn longer<'a>(one: &'a str, other: &'a str) -> &'a str {
    if one.len() > other.len() {
        one
    } else {
        other
    }
}

fn behind<'a>(kept: &mut &'a str) -> &'a str {
    kept
}

fn two_and_the_rest<I: Iterator<Item = u32>>(items: &mut I) -> (u32, u32) {
    let two = items.take(2).sum();
    (two, items.map(|n| n * 10).sum())
}

fn doubled(rows: &mut Vec<u32>) -> u32 {
    for each in rows.into_iter() {
        *each *= 2;
    }
    let sum = rows.into_iter().map(|n| *n).sum();
    rows.push(sum);
    sum
}

fn main() {
    // a `&mut` to a `&str`, where a `&str` is wanted
    let mut name: &str = "keel";
    let first: &str = &mut name;
    name = "rib";
    println!("{first} {name}");
    let long = longer("oar", &mut name);
    name = "mast";
    println!("{long} {name}");
    let later = "sail".max(&mut name);
    name = "yard";
    println!("{later} {name} {}", behind(&mut name));

    // a method of what a `&&str` leads to
    let text = String::from(" tide ");
    let mut words: Vec<&str> = vec![&text, " ebb "];
    let last = words.iter().max().unwrap().trim();
    let first = words.first().unwrap().trim_start();
    words.clear();
    println!("{last} {first:?} {}", words.len());
    let row = vec![3, 1, 2];
    let mut rows: Vec<&Vec<u32>> = vec![&row];
    let cells = rows.last().unwrap().iter();
    rows.clear();
    println!("{} {}", cells.count(), rows.len());

    // what is lent is given back once it has been used
    let mut names: HashMap<u32, String> = HashMap::from([(1, text)]);
    let long = names.get(&1).unwrap().trim().len();
    names.clear();
    names.entry(2).or_default().push_str("neap");
    let short = names.entry(2).or_default().trim().to_string();
    names.clear();
    println!("{long} {short} {}", names.len());
    let mut hold = Hold { crates: vec![1, 2] };
    for each in hold.crates().iter_mut() {
        *each += 1;
    }
    let sum = hold.crates().iter().sum();
    hold.crates().push(sum);
    println!("{:?}", hold.crates);

    // what is copied into a collection was lent by what it was a reference to,
    // and not by the collection that it is copied from
    let coast = String::from("ness");
    let mut seen: BTreeSet<&str> = BTreeSet::new();
    let mut tides = Vec::new();
    for _ in 0..2 {
        let fresh: BTreeSet<&str> = ["bay", &coast]
            .into_iter()
            .filter(|place| !seen.contains(place))
            .collect();
        seen.extend(&fresh);
        tides.push(fresh);
    }
    println!("{seen:?} {tides:?}");
    let mut places: Vec<&str> = Vec::new();
    let mut depths: HashMap<&str, u32> = HashMap::new();
    {
        let more: Vec<&str> = vec![&coast];
        places.extend(&more);
        places.extend(more.iter());
        let sounded: HashMap<&str, u32> = HashMap::from([(coast.as_str(), 4)]);
        depths.extend(&sounded);
    }
    println!("{places:?} {depths:?}");

    // a `&mut` that a method takes is lent anew
    println!("{:?}", two_and_the_rest(&mut vec![1, 2, 3].into_iter()));
    println!("{} {:?}", doubled(&mut hold.crates), hold.crates);
}
