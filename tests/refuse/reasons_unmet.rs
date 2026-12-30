// Where a type does not implement a trait, rustc says which type is the
// reason, and there may be several: a pair is Ord where both of its parts
// are, and a key is one that is Eq and Hash. Where the type is what a function
// was given, it points into what is written there, at the part that is the
// reason; and where a `&` in front would have done, as it would for Clone, it
// says so of the whole type and not of the part.

use std::collections::{BTreeSet, BinaryHeap, HashMap, HashSet};
use std::hash::Hash;
use std::rc::Rc;

struct Pebble;

#[derive(Clone, Debug)]
struct Slate(u8);

#[derive(Clone, PartialEq, Debug)]
struct Grit(f32);

fn kept<T: Clone>(_it: T) {}
fn keyed<T: Eq + Hash>(_it: T) {}

// an impl that asks two things of a type, or one thing of two types
fn several() {
    let grits = vec![Grit(1.0)];
    let _own: HashSet<Grit> = grits.into_iter().collect();
    let mut pairs = vec![(1.5f32, 2.5f64)];
    pairs.sort();
    let mixed = vec![(Slate(1), Pebble)];
    let _has = mixed.contains(&(Slate(1), Pebble));
    let counted = vec![(Slate(1), 1u8)];
    let _tally: HashMap<Slate, u8> = counted.into_iter().collect();
    let ranked = vec![(1.5f32, Slate(1))];
    let _order: BTreeSet<(f32, Slate)> = ranked.into_iter().collect();
    let both = vec![(Pebble, Slate(1))];
    let _most = both.iter().max();
    let _heap: BinaryHeap<Slate> = BinaryHeap::from(vec![Slate(1)]);
}

// the same reason twice is said once
fn said_once() {
    let mut twins = vec![(1.5f32, 2.5f32)];
    twins.sort();
    keyed((Grit(1.0), Grit(2.0)));
}

// a tuple is Clone by itself, and rustc says in which tuple
fn within() {
    let rows = vec![vec![(Pebble, Slate(1))]];
    let _own = rows.to_vec();
    kept((Pebble, 1u8));
    let pair = (Pebble, 1u8);
    kept(pair);
    kept(((Pebble, 1u8), 2u8));
    kept(Some((Pebble, 1u8)));
}

// what a function is given, and the part of it that is the reason
fn given() {
    keyed(Grit(1.0));
    keyed((Grit(1.0), 2.5f64));
    keyed(Some(Grit(1.0)));
    keyed(vec![Grit(1.0)]);
    let grits = vec![Grit(1.0)];
    keyed(grits);
    keyed([Grit(1.0)]);
    keyed(Some((Grit(1.0), 1u8)));
    let spare = Some(Grit(1.0));
    keyed(spare);
    keyed(&Grit(1.0));
    keyed(Box::new(Grit(1.0)));
    keyed(&[Grit(1.0)][..]);
    keyed(1.5f32);
    keyed(Ok::<u8, Grit>(1));
    keyed(Err::<u8, Grit>(Grit(1.0)));
    keyed((Some(Grit(1.0)), 1u8));
}

// what a `&` in front would have made Clone is said as it is
fn borrowed_would_do() {
    kept(Some(Pebble));
    kept(vec![Pebble]);
    kept(Vec::<Pebble>::new());
    let heap: Vec<Pebble> = Vec::new();
    kept(heap);
    let spare = Some(Pebble);
    kept(spare);
    kept([Pebble]);
    kept(Some(Some(Pebble)));
    kept(Box::new(Pebble));
    kept(Ok::<Pebble, u8>(Pebble));
    kept(&mut Pebble);
    kept(Pebble);
}

// the functions of the library that ask something
fn asked_by_the_library() {
    let _most = std::cmp::max(Slate(1), Slate(2));
    let _least = std::cmp::min(2.5f64, 1.5);
    let mut held = Pebble;
    let _was = std::mem::take(&mut held);
    let _all = std::iter::repeat(Pebble);
    let _some = std::iter::repeat(Some(Pebble));
    let shared = Rc::new(Pebble);
    let _own = Rc::unwrap_or_clone(shared);
    let mut rows = vec![vec![Slate(1)]];
    rows.iter_mut().for_each(|row| row.sort());
    let heaps = vec![vec![Pebble]];
    let _copies: Vec<Vec<Pebble>> = heaps.iter().map(|heap| heap.to_vec()).collect();
}

// a map is indexed by a key that is Eq and Hash, or that has an order
fn indexed() {
    let tally: HashMap<Slate, u32> = HashMap::new();
    let _n = tally[&Slate(1)];
    let weights: HashMap<f32, u32> = HashMap::new();
    let key = 1.5f32;
    let _w = weights[&key];
    let boxed: Box<HashMap<Slate, u32>> = Box::new(HashMap::new());
    let _b = boxed[&Slate(1)];
    let pebble = Pebble;
    let _p = pebble[0];
}

fn main() {
    several();
    said_once();
    within();
    given();
    borrowed_would_do();
    asked_by_the_library();
    indexed();
}
