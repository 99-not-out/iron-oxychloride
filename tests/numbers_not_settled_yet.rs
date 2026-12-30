// A whole number that nothing has given a type yet is of some type of numbers,
// and of no other: so a reference too many to one is a reference to be seen
// through, and a key asked for by a reference to a reference is that key.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

fn main() {
    let mut depths = vec![9, 4, 7];
    depths.sort_by(|a, b| a.cmp(&b));
    println!("{depths:?}");
    depths.sort_by(|a, b| b.partial_cmp(a).unwrap());
    println!("{depths:?}");
    println!("{:?}", depths.iter().max_by(|a, b| a.cmp(&b)));
    println!("{:?}", depths.iter().min_by(|a, b| b.cmp(&a)));

    let mut heights = vec![2.5, 0.5, 1.5];
    heights.sort_by(|a, b| a.partial_cmp(b).unwrap_or(Ordering::Equal));
    println!("{heights:?}");

    // how often each word is said, the most said first
    let mut said = HashMap::new();
    for word in "row row row the boat the".split(' ') {
        *said.entry(word).or_insert(0) += 1;
    }
    let mut order: Vec<_> = said.iter().collect();
    order.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    println!("{order:?}");

    // what one row has and another has as well
    let ours: HashSet<_> = [1, 2, 3].into_iter().collect();
    let theirs = vec![2, 3, 4];
    let both: Vec<_> = theirs.iter().filter(|x| ours.contains(x)).collect();
    let rest: Vec<_> = theirs.iter().filter(|x| !ours.contains(x)).collect();
    println!("{both:?} {rest:?}");

    let sorted: BTreeSet<_> = [5, 6].into_iter().collect();
    println!("{}", [6, 7].iter().filter(|x| sorted.contains(x)).count());

    let mut seen = HashSet::new();
    seen.insert((0, 1));
    let steps = [(0, 1), (1, 1)];
    let fresh: Vec<_> = steps.iter().filter(|step| !seen.contains(step)).collect();
    println!("{fresh:?}");

    let prices = HashMap::from([(1, "one"), (2, "two")]);
    let wanted = [2, 3];
    let found: Vec<_> = wanted.iter().filter(|k| prices.contains_key(k)).collect();
    println!("{found:?}");
    for k in wanted.iter() {
        println!("{:?} {:?}", prices.get(&k), prices.get(k));
    }
    let tides = BTreeMap::from([(1, 'l'), (2, 'h')]);
    println!(
        "{:?}",
        wanted
            .iter()
            .filter_map(|k| tides.get(&k))
            .collect::<Vec<_>>()
    );

    let row = &vec![1, 2];
    let other = &vec![1, 3];
    println!("{} {:?}", row.lt(other), row.cmp(&other));
}
