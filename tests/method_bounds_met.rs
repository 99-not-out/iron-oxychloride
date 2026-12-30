// The methods and functions of the library that ask something of the types
// they are found for, with types that have it: nothing is refused, and each
// does what rustc's does. (tests/refuse/method_bounds.rs has the types that
// have it not.)

use std::cell::{Cell, RefCell};
use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::hash::Hash;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Grade(u8);

#[derive(Clone, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Crate {
    label: String,
    grade: Grade,
}

#[derive(Clone, Debug, PartialEq, PartialOrd)]
struct Weight(f64);

const BLANK: Vec<u8> = Vec::new();

fn crate_of(label: &str, grade: u8) -> Crate {
    Crate { label: label.to_string(), grade: Grade(grade) }
}

fn labels(crates: &[Crate]) -> Vec<&str> {
    crates.iter().map(|c| c.label.as_str()).collect()
}

fn double(n: u8) -> u8 {
    n * 2
}

fn sorting() {
    let mut names = vec![String::from("pear"), String::from("fig"), String::from("plum")];
    names.sort();
    println!("{:?} {:?}", names, names.binary_search(&String::from("pear")));
    let mut pairs = vec![(2u8, "b"), (1, "z"), (2, "a")];
    pairs.sort_unstable();
    println!("{:?}", pairs);
    let mut rows = vec![vec![3, 1], vec![2], vec![3, 0]];
    rows.sort();
    println!("{:?}", rows);
    let mut crates = vec![crate_of("nails", 2), crate_of("bolts", 3), crate_of("pins", 1)];
    crates.sort_by_key(|c| c.grade);
    println!("{:?}", labels(&crates));
    crates.sort_unstable_by_key(|c| Reverse(c.label.clone()));
    println!("{:?}", labels(&crates));
    crates.sort_by_cached_key(|c| (c.label.len(), c.grade));
    println!("{:?}", labels(&crates));
    crates.sort();
    println!("{:?}", crates.first());
    let mut flags = [true, false, true];
    flags.sort();
    let mut letters = ['q', 'a', 'm'];
    letters.sort();
    println!("{:?} {:?} {:?}", flags, letters, letters.binary_search(&'m'));
    let mut wrapped = vec![Some(3), None, Some(1)];
    wrapped.sort();
    let mut texts: Vec<&str> = vec!["delta", "alpha", "charlie"];
    texts.sort();
    println!("{:?} {:?}", wrapped, texts);
    let mut queue: VecDeque<u32> = VecDeque::from(vec![1, 3, 5, 7]);
    println!("{:?} {}", queue.binary_search(&5), queue.contains(&4));
    queue.resize(6, 9);
    println!("{:?}", queue);
}

fn looking() {
    let weights = vec![Weight(1.5), Weight(2.5), Weight(2.5)];
    println!("{}", weights.contains(&Weight(2.5)));
    let mut once = weights.clone();
    once.dedup();
    println!("{:?}", once);
    let mut floats = vec![1.0f32, 1.0, 2.0];
    floats.dedup();
    println!("{:?} {}", floats, floats.contains(&2.0));
    let words = ["ab", "cd"];
    println!("{} {}", words.contains(&"cd"), words.concat());
    let nested = vec![vec![Weight(0.5)], vec![Weight(1.0), Weight(2.0)]];
    println!("{:?}", nested.concat());
    let list: LinkedList<u8> = [1u8, 2, 3].into_iter().collect();
    println!("{}", list.contains(&2));
}

fn copying() {
    let mut grades = vec![Grade(1); 2];
    grades.resize(4, Grade(7));
    grades.extend_from_slice(&[Grade(3), Grade(4)]);
    println!("{:?}", grades);
    let part = grades[1..3].to_vec();
    println!("{:?} {:?}", part, [Grade(5)].repeat(2));
    let mut texts = vec![String::new(); 3];
    texts.fill(String::from("x"));
    println!("{:?}", texts);
    texts.clone_from_slice(&[String::from("a"), String::from("b"), String::from("c")]);
    println!("{:?}", texts);
    let mut marks = [0u8; 4];
    marks.copy_from_slice(&[4, 3, 2, 1]);
    println!("{:?}", marks);
    let names = vec![Some(String::from("oak")), None];
    let firsts: Vec<Option<String>> = names.iter().map(|n| n.as_ref().cloned()).collect();
    println!("{:?}", firsts);
    let found: Option<&u8> = marks.iter().max();
    println!("{:?} {:?}", found.copied(), found.cloned());
    let total: Vec<u8> = marks.iter().copied().collect();
    let again: Vec<String> = texts.iter().cloned().collect();
    println!("{:?} {:?}", total, again);
    let fns: Vec<fn(u8) -> u8> = vec![double, double];
    let more = fns.to_vec();
    println!("{}", more[1](4));
    let shared = vec![Rc::new(5u8); 2];
    println!("{}", Rc::strong_count(&shared[0]));
}

fn defaults() {
    let missing: Option<Crate> = None;
    println!("{:?}", missing.unwrap_or_default());
    let failed: Result<Vec<u8>, String> = Err(String::from("no"));
    println!("{:?}", failed.unwrap_or_default());
    let mut counts: HashMap<&str, Vec<u8>> = HashMap::new();
    counts.entry("a").or_default().push(1);
    counts.entry("a").or_default().push(2);
    println!("{:?}", counts["a"]);
    let mut sorted: BTreeMap<Grade, (u8, String)> = BTreeMap::new();
    sorted.entry(Grade(2)).or_default().0 += 1;
    println!("{:?}", sorted);
    let cell = Cell::new((3u8, true));
    println!("{:?} {:?} {:?}", cell.get(), cell.take(), cell.get());
    let held = RefCell::new(vec![1u8]);
    println!("{:?} {:?}", held.take(), held);
    let mut slot = String::from("full");
    let was = std::mem::take(&mut slot);
    println!("{:?} {:?}", was, slot);
}

fn unwrapping() -> Result<(), Box<dyn std::error::Error>> {
    let parsed: Result<u8, std::num::ParseIntError> = "12".parse::<u8>();
    println!("{}", parsed.clone().unwrap() + parsed.expect("a number"));
    let refused: Result<Crate, String> = Err(String::from("empty"));
    println!("{}", refused.unwrap_err());
    let boxed: Result<u8, Box<dyn std::error::Error>> = Ok(4);
    println!("{}", boxed.unwrap());
    let unit: Result<(), std::fmt::Error> = Ok(());
    unit.unwrap();
    let n: u8 = "7".parse()?;
    println!("{}", n);
    Ok(())
}

fn greatest() {
    let crates = vec![crate_of("nails", 2), crate_of("bolts", 3), crate_of("pins", 1)];
    println!("{:?}", crates.iter().max().map(|c| &c.label));
    println!("{:?}", crates.iter().min_by_key(|c| c.grade).map(|c| &c.label));
    println!("{:?}", crates.iter().max_by_key(|c| (c.label.len(), Reverse(c.grade))).map(|c| &c.label));
    println!("{:?} {:?}", "storm".chars().max(), "storm".chars().min());
    println!("{:?}", [1.5f64, 0.5].iter().cloned().fold(f64::MIN, f64::max));
    let a = [1, 2, 3];
    let b = [1, 2, 4];
    println!("{:?} {:?}", a.iter().cmp(b.iter()), a.iter().partial_cmp(b.iter()));
    println!("{} {} {}", a.iter().eq(b.iter()), a.iter().ne(b.iter()), a.iter().lt(b.iter()));
    let light = [Weight(1.0)];
    let heavy = [Weight(2.0)];
    println!("{:?} {}", light.iter().partial_cmp(heavy.iter()), light.iter().ge(heavy.iter()));
    println!("{:?} {:?}", std::cmp::max("ab", "b"), std::cmp::min(Grade(3), Grade(2)));
    println!("{:?}", std::cmp::max((1, "z"), (1, "a")));
}

fn keyed() {
    let mut by_name: HashMap<String, u32> = HashMap::new();
    by_name.insert(String::from("oak"), 3);
    by_name.reserve(4);
    println!("{:?} {:?} {}", by_name.get("oak"), by_name.get_key_value("oak"), by_name.contains_key("elm"));
    if let Some(n) = by_name.get_mut("oak") {
        *n += 1;
    }
    println!("{:?} {:?}", by_name.remove_entry("oak"), by_name.remove("oak"));
    let mut by_pair: HashMap<(u8, char), Vec<Grade>> = HashMap::new();
    by_pair.entry((1, 'a')).or_default().push(Grade(1));
    println!("{:?}", by_pair[&(1, 'a')]);
    let mut by_crate: HashMap<Crate, [u8; 2]> = HashMap::new();
    by_crate.insert(crate_of("pins", 1), [1, 2]);
    println!("{:?}", by_crate.get(&crate_of("pins", 1)));
    let mut by_row: HashMap<Vec<u8>, bool> = HashMap::new();
    by_row.insert(vec![1, 2], true);
    by_row.shrink_to_fit();
    println!("{:?}", by_row.get(&vec![1, 2]));
    let mut seen: HashSet<Option<Grade>> = HashSet::new();
    println!("{} {}", seen.insert(Some(Grade(1))), seen.insert(Some(Grade(1))));
    println!("{} {:?}", seen.contains(&None), seen.get(&Some(Grade(1))));
    println!("{:?} {}", seen.take(&Some(Grade(1))), seen.len());
    let evens: HashSet<u8> = [2, 4, 6].into_iter().collect();
    let small: HashSet<u8> = [1, 2, 3, 4].into_iter().collect();
    let mut both: Vec<u8> = evens.intersection(&small).copied().collect();
    both.sort();
    let mut either: Vec<u8> = evens.union(&small).copied().collect();
    either.sort();
    let mut only: Vec<u8> = evens.difference(&small).copied().collect();
    only.sort();
    let mut odd: Vec<u8> = evens.symmetric_difference(&small).copied().collect();
    odd.sort();
    println!("{:?} {:?} {:?} {:?}", both, either, only, odd);
    println!("{} {} {}", evens.is_subset(&small), evens.is_superset(&small), evens.is_disjoint(&small));
    let mut swapped: HashSet<&str> = HashSet::new();
    swapped.insert("a");
    swapped.reserve(2);
    println!("{:?} {}", swapped.replace("a"), swapped.remove("a"));
}

fn ordered() {
    let mut ranks: BTreeMap<Reverse<u8>, &str> = BTreeMap::new();
    ranks.insert(Reverse(1), "low");
    ranks.insert(Reverse(9), "high");
    println!("{:?} {:?}", ranks.first_key_value(), ranks.last_key_value());
    println!("{:?} {:?}", ranks.get(&Reverse(9)), ranks.contains_key(&Reverse(2)));
    let mut log: BTreeMap<(u8, String), f32> = BTreeMap::new();
    log.insert((2, String::from("b")), 0.5);
    log.insert((1, String::from("z")), 1.5);
    *log.entry((1, String::from("z"))).or_default() += 1.0;
    println!("{:?}", log);
    println!("{:?} {:?}", log.pop_first(), log.pop_last());
    let mut more: BTreeMap<u8, u8> = (1..=6).map(|n| (n, n * n)).collect();
    let tail = more.split_off(&4);
    more.retain(|k, _| k % 2 == 1);
    println!("{:?} {:?} {:?}", more, tail, tail.range(5..).collect::<Vec<_>>());
    let mut other = BTreeMap::new();
    other.insert(0u8, 0u8);
    more.append(&mut other);
    println!("{:?}", more.get_key_value(&0));
    println!("{:?} {:?}", more.remove(&1), more.remove_entry(&3));
    if let Some(v) = more.get_mut(&0) {
        *v = 10;
    }
    println!("{:?}", more);
    let mut set: BTreeSet<Crate> = BTreeSet::new();
    set.insert(crate_of("pins", 1));
    set.insert(crate_of("bolts", 3));
    println!("{:?} {:?}", set.first().map(|c| &c.label), set.last().map(|c| &c.label));
    println!("{} {:?}", set.contains(&crate_of("pins", 1)), set.get(&crate_of("nails", 2)));
    let low: BTreeSet<char> = "abcd".chars().collect();
    let high: BTreeSet<char> = "cdef".chars().collect();
    println!("{:?} {:?}", low.union(&high).collect::<Vec<_>>(), low.intersection(&high).collect::<Vec<_>>());
    println!(
        "{:?} {:?}",
        low.difference(&high).collect::<Vec<_>>(),
        low.symmetric_difference(&high).collect::<Vec<_>>()
    );
    println!("{} {} {}", low.is_subset(&high), low.is_superset(&high), low.is_disjoint(&high));
    let mut chars = low.clone();
    println!("{:?} {:?} {:?}", chars.pop_first(), chars.pop_last(), chars.take(&'b'));
    println!("{} {:?} {:?}", chars.remove(&'c'), chars.replace('c'), chars.range('a'..).next());
    let mut rest = chars.split_off(&'d');
    chars.append(&mut rest);
    chars.retain(|c| *c != 'x');
    println!("{:?}", chars);
}

fn heaped() {
    let mut heap = BinaryHeap::new();
    heap.push((2u8, "two"));
    heap.push((9, "nine"));
    heap.push((5, "five"));
    println!("{:?}", heap.peek());
    println!("{:?}", heap.pop());
    let mut least: BinaryHeap<Reverse<Grade>> = vec![Reverse(Grade(4)), Reverse(Grade(1))].into();
    println!("{:?}", least.pop());
    let mut other = BinaryHeap::from(vec![(7u8, "seven")]);
    heap.append(&mut other);
    heap.retain(|(n, _)| n % 2 == 1);
    println!("{:?}", heap.into_sorted_vec());
    let texts: BinaryHeap<String> = ["b", "c", "a"].iter().map(|s| s.to_string()).collect();
    println!("{:?}", texts.into_sorted_vec());
}

// in a function that is written for any type that has what is asked

fn most<T: Ord + Clone>(items: &[T]) -> Option<T> {
    let mut sorted = items.to_vec();
    sorted.sort();
    sorted.dedup();
    sorted.last().cloned()
}

fn tally<K: Eq + Hash, I: IntoIterator<Item = K>>(keys: I) -> HashMap<K, usize> {
    let mut counts = HashMap::new();
    for key in keys {
        *counts.entry(key).or_default() += 1;
    }
    counts
}

fn distinct<T: Ord>(items: Vec<T>) -> usize {
    let set: BTreeSet<T> = items.into_iter().collect();
    set.len()
}

fn copies<T: Clone + std::fmt::Debug>(it: T) -> String {
    format!("{:?}", vec![it; 2])
}

trait Ranked: Sized {
    fn rank(&self) -> u8;

    fn best(all: Vec<Self>) -> Option<Self>
    where
        Self: Ord,
    {
        all.into_iter().max()
    }

    fn in_order(mut all: Vec<Self>) -> Vec<Self>
    where
        Self: Ord + Clone,
    {
        all.sort();
        all.to_vec()
    }
}

impl Ranked for Grade {
    fn rank(&self) -> u8 {
        self.0
    }
}

fn generic() {
    println!("{:?} {:?}", most(&[3, 9, 4]), most(&["b".to_string(), "a".to_string()]));
    let counts = tally("abracadabra".chars());
    let mut pairs: Vec<(char, usize)> = counts.into_iter().collect();
    pairs.sort();
    println!("{:?}", pairs);
    println!("{} {}", distinct(vec![(1, 'a'), (1, 'a'), (2, 'b')]), copies(Some("x")));
    println!("{:?} {:?}", Grade::best(vec![Grade(2), Grade(8)]), Grade::in_order(vec![Grade(2), Grade(1)]));
    println!("{}", Grade(4).rank());
}

// `[x; n]` and `vec![x; n]`

fn repeated() {
    let mut rows = [BLANK; 3];
    rows[1].push(4);
    let grades = [Grade(2); 3];
    let one = [String::from("only"); 1];
    let none: [String; 0] = [String::from("never"); 0];
    let pairs = [(1u8, 'x'); 2];
    let nested = [[0u8; 2]; 2];
    let lent = [&rows; 2];
    println!("{:?} {:?} {:?} {:?} {:?} {:?} {}", rows, grades, one, none, pairs, nested, lent.len());
    let mut lists = vec![Vec::<u8>::new(); 2];
    lists[0].push(1);
    let texts = vec![String::from("ab"); 2];
    let boxes = vec![Box::new(3u8); 2];
    let maybe = vec![Some(Grade(1)); 2];
    let tuples = vec![(String::new(), 0.5f32); 1];
    println!("{:?} {:?} {:?} {:?} {:?}", lists, texts, boxes, maybe, tuples);
    let endless: Vec<Crate> = std::iter::repeat(crate_of("pins", 1)).take(2).collect();
    println!("{}", endless.len());
    let shared = Rc::new(vec![1u8]);
    let mut own = Rc::clone(&shared);
    Rc::make_mut(&mut own).push(2);
    println!("{:?} {:?} {:?}", shared, own, Rc::unwrap_or_clone(own.clone()));
}

fn main() {
    sorting();
    looking();
    copying();
    defaults();
    if let Err(e) = unwrapping() {
        println!("{}", e);
    }
    greatest();
    keyed();
    ordered();
    heaped();
    generic();
    repeated();
}
