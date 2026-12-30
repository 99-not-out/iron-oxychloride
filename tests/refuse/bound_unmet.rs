// A bound that the type does not meet is E0277, in the words that the trait
// has for it, at the place that gave the type parameter its type: the type
// in a turbofish, or the one argument that is of it, or else what is called.

use std::collections::HashMap;
use std::fmt::{Debug, Display};
use std::hash::Hash;

struct Slab {
    grain: u8,
}

trait Quarried {
    fn tonnes(&self) -> u32;
}

impl Quarried for Slab {
    fn tonnes(&self) -> u32 {
        u32::from(self.grain) * 3
    }
}

struct Hoist {
    lifts: u32,
}

impl Hoist {
    fn raise<T: Clone>(&mut self, load: T) -> T {
        self.lifts += 1;
        load
    }
}

struct Pallet<T> {
    load: T,
}

impl<T: Display> Pallet<T> {
    fn empty(load: T) -> Pallet<T> {
        Pallet { load }
    }

    fn chalked(&self) -> String {
        format!("[{}]", self.load)
    }
}

enum Berth<T> {
    Free,
    Taken(T),
}

impl<T: Clone + Debug> Berth<T> {
    fn twin(&self) -> Option<T> {
        match self {
            Berth::Free => None,
            Berth::Taken(load) => Some(load.clone()),
        }
    }
}

fn stacked<T: Clone>() -> usize {
    std::mem::size_of::<T>()
}

fn split<T: Clone>(whole: &T) -> (T, T) {
    (whole.clone(), whole.clone())
}

fn matched<T: PartialEq>(left: T, right: T) -> bool {
    left == right
}

fn fresh<T: Default>() -> T {
    T::default()
}

fn labelled<A: Clone, B: Debug>(first: A, second: B) -> (A, String) {
    (first, format!("{:?}", second))
}

fn checked<T>(load: T) -> T
where
    T: Clone + Debug,
{
    load
}

fn weighed<T: Quarried>(load: &T) -> u32 {
    load.tonnes()
}

fn ranked<T: Ord>(a: T, b: T) -> T {
    if a < b { b } else { a }
}

fn keyed<T: Eq + Hash>(key: T) -> HashMap<T, u8> {
    let mut found = HashMap::new();
    found.insert(key, 1);
    found
}

fn copied<T: Copy>(item: T) -> (T, T) {
    (item, item)
}

fn written<T: Display>(item: T) -> String {
    format!("{}", item)
}

fn shown<T: Debug>(item: T) -> String {
    format!("{:?}", item)
}

fn sorted<T: PartialOrd>(mut pair: (T, T)) -> (T, T) {
    if pair.1 < pair.0 {
        std::mem::swap(&mut pair.0, &mut pair.1);
    }
    pair
}

fn main() {
    // the type is given in a turbofish
    let room = stacked::<Slab>();
    let slab = Slab { grain: 4 };
    let again = split::<Slab>(&slab);

    // one argument is of the type
    let halves = split(&slab);
    let mut hoist = Hoist { lifts: 0 };
    let raised = hoist.raise(Slab { grain: 2 });
    let named = labelled(7u8, Slab { grain: 6 });

    // two bounds, and neither is met
    let passed = checked(Slab { grain: 1 });

    // two arguments are of the type, or none is
    let same = matched(Slab { grain: 1 }, Slab { grain: 1 });
    let blank: Slab = fresh();

    // a trait of the program's own
    let heavy = weighed(&12u8);

    // what the library's types lack, and what a reference to one lacks
    let top = ranked(1.5, 2.5);
    let table = keyed(2.5f32);
    let rows = keyed(vec![0.5f64]);
    let lent = keyed(&1.0f64);
    let pair = copied(String::from("chalk"));
    let text = written(vec![1u8, 2]);
    let seen = shown(Slab { grain: 9 });
    let order = sorted((Slab { grain: 1 }, Slab { grain: 2 }));

    // what an impl asks of its type: the method is there, and the bounds are not met
    let pallet = Pallet { load: Slab { grain: 3 } };
    let mark = pallet.chalked();
    let lent = &pallet;
    let marked = lent.chalked();
    let bare = Pallet::empty(Slab { grain: 5 });
    let berth = Berth::Taken(Slab { grain: 7 });
    let twin = berth.twin();

    println!("{} {} {}", room, hoist.lifts, same);
}
