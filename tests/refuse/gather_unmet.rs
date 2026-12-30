// Gathering into what the library has no impl for.

use std::borrow::BorrowMut;
use std::collections::{BTreeMap, HashSet, VecDeque};
use std::iter::{Product, Sum};
use std::ops::Deref;

struct Flint;

struct Tally(u32);

fn total<S: Sum<u8>>(of: Vec<u8>) -> S {
    of.into_iter().sum()
}

fn scaled<P: Product<f64>>(by: Vec<f64>) -> P {
    by.into_iter().product()
}

fn grown<C: Extend<char>>(into: &mut C) {
    into.extend(['a']);
}

fn made<C: FromIterator<u8>>(of: Vec<u8>) -> C {
    of.into_iter().collect()
}

fn behind<D: Deref<Target = str>>(of: D) -> usize {
    of.len()
}

fn lent<B: BorrowMut<[u8]>>(mut by: B) {
    by.borrow_mut()[0] = 1;
}

fn under_bounds() {
    let _flint: Flint = total(vec![1]);
    let _text: String = scaled(vec![1.5]);
    grown(&mut Vec::<u8>::new());
    grown(&mut Flint);
    let _made: VecDeque<char> = made(vec![1]);
    let _tally: Tally = made(vec![1]);
    behind(5u8);
    behind(vec![1u8]);
    lent(String::new());
}

fn sums() {
    let _total = [1u8, 2].into_iter().sum::<Flint>();
    let _all: String = [1u8, 2].iter().product();
    let _wide: i64 = [1i32, 2].iter().sum();
    let _tally: Tally = [Tally(1)].into_iter().sum();
    let _chars: u32 = "abc".chars().sum();
    let _scaled = [1.5f64].iter().product::<Tally>();
}

fn collected() {
    let _made: Flint = [1u8, 2].into_iter().collect();
    let _text: String = [1u8, 2].into_iter().collect();
    let _set = ["a"].into_iter().collect::<HashSet<i32>>();
    let _map: BTreeMap<u8, u8> = [1u8, 2].into_iter().collect();
    let _boxed: Box<str> = [1u8, 2].into_iter().collect();
}

fn extended() {
    let mut text = String::new();
    text.extend(vec![1u8, 2]);
    let mut seen: HashSet<i32> = HashSet::new();
    seen.extend(vec!["a"]);
    let mut queue: VecDeque<String> = VecDeque::new();
    queue.extend(vec![1u8]);
}

// A range that is written where it is gone through is where rustc points,
// and not at the name of what is asked of it.
fn of_ranges() {
    let _letters: String = (1u8..4).collect();
    let _upto: String = (1u8..=4).sum();
    let _onward: Flint = ((1u32..)).product();
    let _typed = (1u8..4).sum::<Flint>();
    let depths = 2u8..5;
    let _named: String = depths.collect();
}

fn main() {
    under_bounds();
    sums();
    collected();
    extended();
    of_ranges();
}
