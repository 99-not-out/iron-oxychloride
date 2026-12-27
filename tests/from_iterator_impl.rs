// A type of the program's own that implements FromIterator is what `collect()` can make, and
// what `Type::from_iter` and `FromIterator::from_iter` make of anything that can be looped over.

use std::collections::{BTreeMap, HashSet, VecDeque};
use std::iter::FromIterator;

#[derive(Debug)]
struct Bag {
    items: Vec<u32>,
    total: u32,
}

impl FromIterator<u32> for Bag {
    fn from_iter<I: IntoIterator<Item = u32>>(iter: I) -> Self {
        iter.into_iter().fold(Bag { items: Vec::new(), total: 0 }, |mut bag, n| {
            bag.total += n;
            bag.items.push(n);
            bag
        })
    }
}

#[derive(Debug)]
struct Ring<T> {
    held: Vec<T>,
}

impl<T: Clone> FromIterator<T> for Ring<T> {
    fn from_iter<I>(iter: I) -> Self
    where
        I: IntoIterator<Item = T>,
    {
        let mut held: Vec<T> = iter.into_iter().collect();
        if let Some(first) = held.first().cloned() {
            held.push(first);
        }
        Ring { held }
    }
}

// one type, made of two kinds of thing
#[derive(Debug, Default)]
struct Ledger {
    lines: BTreeMap<String, i64>,
}

impl FromIterator<(String, i64)> for Ledger {
    fn from_iter<I: IntoIterator<Item = (String, i64)>>(iter: I) -> Self {
        let mut ledger = Ledger::default();
        for (name, sum) in iter {
            *ledger.lines.entry(name).or_insert(0) += sum;
        }
        ledger
    }
}

impl<'a> FromIterator<&'a str> for Ledger {
    fn from_iter<I: IntoIterator<Item = &'a str>>(iter: I) -> Self {
        iter.into_iter().map(|name| (name.to_uppercase(), 1)).collect()
    }
}

fn weigh(ring: Ring<String>) -> usize { ring.held.iter().map(|s| s.len()).sum() }

fn gathered<C: FromIterator<u32>>(upto: u32) -> C { (0..upto).collect() }

fn main() {
    let bag: Bag = (1..5).collect();
    println!("{:?}", bag);
    let other = Bag::from_iter(vec![7, 8]);
    let third = [3u32, 4].into_iter().map(|n| n * 2).collect::<Bag>();
    println!("{:?} {:?}", other, third);

    let ring: Ring<char> = "tide".chars().collect();
    let numbered = Ring::from_iter(vec![1u8, 2]);
    let guessed: Ring<_> = (1..4).rev().collect();
    let total: i64 = guessed.held.iter().sum();
    println!("{:?} {:?} {:?} {}", ring, numbered, guessed, total);

    // said later
    let later = vec![String::from("oar"), String::from("sail")].into_iter().collect();
    println!("{}", weigh(later));

    let ledger: Ledger = vec![(String::from("rope"), 4), (String::from("tar"), 1), (String::from("rope"), -1)]
        .into_iter()
        .collect();
    let names: Ledger = ["sail", "oar", "sail"].iter().copied().collect();
    println!("{:?} {:?}", ledger, names);

    // the long ways round
    let long: Bag = FromIterator::from_iter(1..3);
    let longer = <Bag as FromIterator<u32>>::from_iter([10, 20]);
    let empty = Ring::<u8>::from_iter(Vec::new());
    println!("{:?} {:?} {:?}", long, longer, empty);

    // inside what collect() makes of Results and Options
    let parsed: Result<Bag, std::num::ParseIntError> = ["1", "2"].iter().map(|s| s.parse::<u32>()).collect();
    let failed: Result<Bag, std::num::ParseIntError> = ["1", "x"].iter().map(|s| s.parse::<u32>()).collect();
    let some: Option<Ring<u8>> = [Some(1u8), Some(2)].into_iter().collect();
    println!("{:?} {} {:?}", parsed, failed.is_err(), some);

    // and where a generic function asks for anything that can be made so
    let bagged: Bag = gathered(4);
    let listed: Vec<u32> = gathered(3);
    let ringed = gathered::<Ring<u32>>(2);
    println!("{:?} {:?} {:?}", bagged, listed, ringed);

    // the library's own types are made the same ways
    let row: Vec<u8> = Vec::from_iter(1..3);
    let text = String::from_iter(vec!['e', 'b', 'b']);
    let set = HashSet::<u8>::from_iter([1, 1, 2]);
    let deque = VecDeque::from_iter(row.iter().map(|n| n * 2));
    let pairs = BTreeMap::from_iter([(2, 'b'), (1, 'a')]);
    let wide = Vec::<u64>::from_iter([5_000_000_000]);
    println!("{:?} {} {} {:?} {:?} {:?}", row, text, set.len(), deque, pairs, wide);
    let by_trait: VecDeque<u8> = FromIterator::from_iter(1..3);
    let qualified = <Vec<char> as FromIterator<char>>::from_iter("ab".chars());
    let joined = <String as FromIterator<&str>>::from_iter(["ne", "ap"]);
    println!("{:?} {:?} {}", by_trait, qualified, joined);
}
