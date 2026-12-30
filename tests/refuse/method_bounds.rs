// A method of the library asks things of the types it is found for: in a
// `where` of its own, or in the bounds of the impl block that it is written
// in. Of the first rustc says E0277 at the method's name. Of the second it
// says that the type has no such method, E0599: unless the type was not
// known when the method was looked for, and then that is E0277 as well.

use std::cell::Cell;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, VecDeque};

struct Pebble;

#[derive(Clone, Debug)]
struct Slate(u8);

#[derive(Clone, PartialEq, Debug)]
struct Grit(f32);

// sorting takes an order
fn sorted() {
    let mut weights = vec![2.5f32, 1.0];
    weights.sort();
    weights.sort_unstable();
    let mut slabs = vec![Slate(2), Slate(1)];
    slabs.sort();
    let _at = slabs.binary_search(&Slate(1));
    slabs.sort_by_key(|slab| Grit(slab.0 as f32));
    slabs.sort_unstable_by_key(|slab| Grit(slab.0 as f32));
    slabs.sort_by_cached_key(|slab| Grit(slab.0 as f32));
    let mut rows = vec![vec![1.5f64]];
    rows.sort();
    let mut loose = vec![1.5, 0.5];
    loose.sort();
    let mut pairs = vec![(1u8, 2.5f32)];
    pairs.sort();
    let mut fixed = [Slate(2), Slate(1)];
    fixed.sort();
}

// looking for one thing among others takes `==`
fn looked_for() {
    let slabs = vec![Slate(1)];
    let _has = slabs.contains(&Slate(1));
    let row = [Slate(3)];
    let _in_row = row.contains(&Slate(3));
    let mut line: VecDeque<Slate> = VecDeque::new();
    line.push_back(Slate(4));
    let _queued = line.contains(&Slate(4));
    let pebbles = vec![Pebble];
    let _there = pebbles.contains(&Pebble);
    let rows = vec![vec![Slate(1)]];
    let _whole = rows.contains(&vec![Slate(1)]);
}

// a copy of each takes Clone, or Copy
fn copied_out() {
    let pebbles = vec![Pebble, Pebble];
    let _again = pebbles.to_vec();
    let _each = pebbles.iter().cloned();
    let _twice = pebbles.repeat(2);
    let slabs = vec![Slate(1)];
    let _dear = slabs.iter().copied();
    let found: Option<&Pebble> = pebbles.first();
    let _own = found.cloned();
    let first: Option<&Slate> = slabs.first();
    let _cheap = first.copied();
    let fixed = [Pebble, Pebble];
    let _as_vec = fixed.to_vec();
    let rows = vec![vec![Pebble]];
    let _flat = rows.concat();
}

// what is made where there is none takes Default
fn defaulted() {
    let spare: Option<Pebble> = None;
    let _one = spare.unwrap_or_default();
    let dug: Result<Pebble, u8> = Err(1);
    let _other = dug.unwrap_or_default();
    let mut kept: Option<Pebble> = None;
    let _taken = kept.take().unwrap_or_default();
}

// the panic of an `unwrap` shows what was there instead
fn unwrapped() {
    let weighed: Result<u8, Pebble> = Ok(1);
    let _n = weighed.unwrap();
    let again: Result<u8, Pebble> = Ok(1);
    let _m = again.expect("a weight");
    let lost: Result<Pebble, u8> = Err(1);
    let _why = lost.unwrap_err();
}

// the greatest and the least take an order
fn greatest() {
    let weights = [2.5f64, 1.0];
    let _top = weights.iter().max();
    let _low = weights.iter().copied().min();
    let slabs = vec![Slate(1)];
    let _by = slabs.iter().max_by_key(|slab| Grit(slab.0 as f32));
    let _least = slabs.iter().min_by_key(|slab| Grit(slab.0 as f32));
    let _most = slabs.into_iter().max();
    let singles = vec![2.5f32];
    let _one = singles.into_iter().max();
    let grits = vec![Grit(1.0)];
    let _fine = grits.iter().min();
}

// the methods of an impl block that asks something are not there at all
fn of_the_block() {
    let mut pebbles = vec![Pebble, Pebble];
    pebbles.dedup();
    pebbles.resize(4, Pebble);
    pebbles.extend_from_slice(&[Pebble]);
    let mut rows = vec![vec![Pebble]];
    rows.dedup();
    let held = Cell::new(String::from("ore"));
    let _text = held.get();
    let shelf = Cell::new(vec![1u8]);
    let _emptied = shelf.take();
    let _whole = shelf.get();
}

// a map that hashes its keys has to hash them, and tell them apart
fn hashed() {
    let mut tally: HashMap<Slate, u32> = HashMap::new();
    tally.insert(Slate(1), 1);
    let _n = tally.get(&Slate(1));
    let _there = tally.contains_key(&Slate(1));
    let _slot = tally.entry(Slate(2));
    let _gone = tally.remove(&Slate(1));
    let _changed = tally.get_mut(&Slate(1));
    let _size = tally.len();
    let _none = tally.is_empty();
    for (_slab, _count) in tally.iter() {}
    let _slabs = tally.keys();
    let _counts = tally.values();
    let mut seen: HashSet<Slate> = HashSet::new();
    seen.insert(Slate(1));
    let _was = seen.contains(&Slate(1));
    let _dropped = seen.remove(&Slate(1));
    let _how_many = seen.len();
    let other: HashSet<Slate> = HashSet::new();
    let _both = seen.union(&other);
    let mut by_weight: HashMap<f64, u8> = HashMap::new();
    by_weight.insert(1.5, 1);
    let mut by_row: HashMap<Vec<Slate>, u32> = HashMap::new();
    by_row.insert(vec![Slate(1)], 1);
    let mut pairs: HashSet<(Grit, u8)> = HashSet::new();
    pairs.insert((Grit(1.0), 1));
}

// a heap puts what it holds in order
fn heaped() {
    let mut heap: BinaryHeap<Slate> = BinaryHeap::new();
    heap.push(Slate(1));
    let _top = heap.pop();
    let _next = heap.peek();
    let _size = heap.len();
}

// a map that keeps its keys in order asks it of each method, and of what it
// is asked about as well
fn ordered() {
    let mut ranks: BTreeMap<Slate, u8> = BTreeMap::new();
    ranks.insert(Slate(1), 1);
    let _r = ranks.get(&Slate(1));
    let _has = ranks.contains_key(&Slate(1));
    let _gone = ranks.remove(&Slate(1));
    let _slot = ranks.entry(Slate(1));
    let _size = ranks.len();
    let _lowest = ranks.first_key_value();
    let mut marks: BTreeSet<f64> = BTreeSet::new();
    marks.insert(1.5);
    let _in = marks.contains(&1.5);
    let mut slabs: BTreeSet<Slate> = BTreeSet::new();
    let _out = slabs.remove(&Slate(1));
}

// what the type is, is found out after the method was looked for
fn found_out_late() {
    let mut tally = HashMap::new();
    tally.insert(Slate(1), 1u8);
    let mut seen = HashSet::new();
    seen.insert(Slate(2));
    let mut heap = BinaryHeap::new();
    heap.push(Slate(3));
    let mut ranks = BTreeMap::new();
    ranks.insert(Slate(4), 1u8);
    let mut pebbles = Vec::new();
    pebbles.dedup();
    pebbles.push(Pebble);
    let mut slabs = Vec::new();
    slabs.sort();
    slabs.push(Slate(1));
    let mut others = Vec::new();
    let _has = others.contains(&Slate(1));
    others.push(Slate(1));
    let held = Cell::new(Default::default());
    let _g = held.get();
    held.set(String::new());
}

fn main() {
    sorted();
    looked_for();
    copied_out();
    defaulted();
    unwrapped();
    greatest();
    of_the_block();
    hashed();
    heaped();
    ordered();
    found_out_late();
}
