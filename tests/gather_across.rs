// What the items of an iterator are gathered into: `extend`, `collect`,
// `sum` and `product`, by the impls of `Extend`, `FromIterator`, `Sum` and
// `Product` that the library has for its own types, and by a program's for
// its own.

use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::ffi::OsString;
use std::iter::{Product, Sum};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Tonnes(u32);

#[derive(Debug, Clone, Copy, PartialEq)]
struct Scale(f64);

// a hold: what is stowed in it, and the weight of that
#[derive(Debug, Default)]
struct Hold {
    crates: Vec<String>,
    weight: u32,
}

impl Extend<(String, u32)> for Hold {
    fn extend<I: IntoIterator<Item = (String, u32)>>(&mut self, iter: I) {
        for (name, weight) in iter {
            self.crates.push(name);
            self.weight += weight;
        }
    }
}

// what is named and not weighed counts for one
impl<'a> Extend<&'a str> for Hold {
    fn extend<I: IntoIterator<Item = &'a str>>(&mut self, iter: I) {
        for name in iter {
            self.crates.push(name.to_uppercase());
            self.weight += 1;
        }
    }
}

impl FromIterator<(String, u32)> for Hold {
    fn from_iter<I: IntoIterator<Item = (String, u32)>>(iter: I) -> Self {
        let mut hold = Hold::default();
        hold.extend(iter);
        hold
    }
}

impl Sum for Tonnes {
    fn sum<I: Iterator<Item = Tonnes>>(iter: I) -> Self {
        let mut total = 0;
        for load in iter {
            total += load.0;
        }
        Tonnes(total)
    }
}

impl<'a> Sum<&'a Tonnes> for Tonnes {
    fn sum<I: Iterator<Item = &'a Tonnes>>(iter: I) -> Self {
        Tonnes(iter.map(|load| load.0).sum())
    }
}

// so many of them: a load for each
impl Sum<u32> for Tonnes {
    fn sum<I: Iterator<Item = u32>>(iter: I) -> Self {
        Tonnes(iter.count() as u32)
    }
}

// in kilograms
impl Sum<Tonnes> for u64 {
    fn sum<I: Iterator<Item = Tonnes>>(iter: I) -> Self {
        iter.map(|load| load.0 as u64 * 1000).sum()
    }
}

impl Product for Scale {
    fn product<I: Iterator<Item = Scale>>(iter: I) -> Self {
        let mut by = 1.0;
        for scale in iter {
            by *= scale.0;
        }
        Scale(by)
    }
}

fn total<S: Sum<u32>>(weights: &[u32]) -> S {
    weights.iter().copied().sum()
}

fn scaled<P: Product<f64>>(by: &[f64]) -> P {
    by.iter().copied().product()
}

fn stowed<C: Default + Extend<u8>>(marks: &[u8]) -> C {
    let mut into = C::default();
    into.extend(marks.iter().copied());
    into
}

fn made<C: FromIterator<char>>(word: &str) -> C {
    word.chars().collect()
}

fn texts() {
    // a String grows by chars, by references to them, by pieces of text and
    // by Strings
    let mut log = String::from("log:");
    log.extend(['a', 'b']);
    log.extend(['c', 'd'].iter());
    log.extend(["-ef", "-gh"]);
    log.extend(vec![String::from("+i"), String::from("+j")]);
    log.extend("xyz".chars().rev());
    log.extend("one two".split(' '));
    println!("{}", log);

    // and a path by its parts
    let mut chart = PathBuf::from("/charts");
    chart.extend(["north", "sea"]);
    chart.extend(vec![String::from("dogger")]);
    chart.extend([Path::new("bank.txt")]);
    println!("{}", chart.display());
    let mut mast = OsString::from("fore");
    mast.extend([OsString::from("-"), OsString::from("mast")]);
    println!("{:?}", mast);

    // collected into what holds a text without being a String
    let hull: Box<str> = ['h', 'u', 'l', 'l'].iter().collect();
    let side: Box<str> = ["port", "side"].into_iter().collect();
    println!("{} {} {}", hull, side, hull.len() + side.len());
    let berth: PathBuf = ["quay", "seven", "b.txt"].iter().collect();
    let again = ["x", "y"].iter().map(|part| Path::new(part).to_path_buf()).collect::<PathBuf>();
    println!("{} {}", berth.display(), again.display());
    let whole: OsString = [OsString::from("mizzen"), OsString::from("mast")].into_iter().collect();
    println!("{:?}", whole);
}

fn rows() {
    // what is Copy is taken by reference as well
    let soundings = vec![7, 3, 9, 3];
    let mut seen: HashSet<i32> = HashSet::new();
    seen.extend(&soundings);
    seen.extend(soundings.iter());
    seen.extend([12]);
    let mut sorted: Vec<i32> = seen.iter().copied().collect();
    sorted.sort();
    println!("{:?}", sorted);
    let mut ordered: BTreeSet<i32> = BTreeSet::new();
    ordered.extend(&soundings);
    ordered.extend([1, 2]);
    println!("{:?}", ordered);
    let mut deepest: BinaryHeap<i32> = BinaryHeap::new();
    deepest.extend(&soundings);
    deepest.extend(vec![8]);
    println!("{:?}", deepest.into_sorted_vec());
    let mut queue: VecDeque<i32> = VecDeque::new();
    queue.extend(&soundings);
    queue.extend([4]);
    println!("{:?}", queue);
    let mut list: LinkedList<u8> = LinkedList::new();
    list.extend(&[1u8, 2]);
    list.extend([3u8]);
    println!("{:?}", list);

    let depths: BTreeMap<i32, f64> = BTreeMap::from([(1, 2.5), (2, 4.0)]);
    let mut charted: BTreeMap<i32, f64> = BTreeMap::new();
    charted.extend(&depths);
    charted.extend([(3, 8.5)]);
    println!("{:?}", charted);
    let mut hashed: HashMap<i32, f64> = HashMap::new();
    hashed.extend(&depths);
    hashed.extend(vec![(9, 0.5)]);
    let mut pairs: Vec<(i32, f64)> = hashed.into_iter().collect();
    pairs.sort_by(|a, b| a.0.cmp(&b.0));
    println!("{:?} {:?}", pairs, depths);

    // collected into what holds a row without being a Vec
    let boxed: Box<[u8]> = (1..=4).collect();
    let shared: Rc<[u8]> = boxed.iter().map(|b| b * 2).collect();
    let across: Arc<[String]> = ["a", "b"].iter().map(|s| s.to_string()).collect();
    println!("{:?} {:?} {:?}", boxed, shared, across);
    println!("{} {} {} {}", boxed.len(), shared[3], Rc::strong_count(&shared), across.len());
}

fn of_the_program() {
    let mut hold = Hold::default();
    hold.extend(vec![(String::from("tea"), 40), (String::from("salt"), 25)]);
    hold.extend(["rope", "tar"]);
    println!("{:?}", hold);
    let other: Hold = [("coal", 90u32), ("iron", 120)].iter().map(|(name, w)| (name.to_string(), *w)).collect();
    println!("{:?}", other);
    let third = Hold::from_iter([(String::from("oak"), 7)]);
    println!("{:?}", third);

    let loads = [Tonnes(4), Tonnes(11), Tonnes(27)];
    let by_value: Tonnes = loads.into_iter().sum();
    let by_reference: Tonnes = loads.iter().sum();
    let none: Tonnes = Vec::<Tonnes>::new().into_iter().sum();
    println!("{:?} {:?} {:?}", by_value, by_reference, none);
    let in_kilograms = loads.iter().copied().sum::<u64>();
    let counted = [5u32, 6, 7].into_iter().sum::<Tonnes>();
    println!("{} {:?}", in_kilograms, counted);
    let scale: Scale = [Scale(1.5), Scale(2.0), Scale(4.0)].into_iter().product();
    println!("{:?} {:?}", scale, Vec::<Scale>::new().into_iter().product::<Scale>());

    // through an Option or a Result: the first that is missing ends it
    let all: Option<Tonnes> = [Some(Tonnes(1)), Some(Tonnes(2))].into_iter().sum();
    let short: Option<Tonnes> = [Some(Tonnes(1)), None, Some(Tonnes(5))].into_iter().sum();
    let weighed: Result<Tonnes, String> = ["3", "4"]
        .iter()
        .map(|w| w.parse::<u32>().map(Tonnes).map_err(|e| e.to_string()))
        .sum();
    let unweighed: Result<Tonnes, String> = ["3", "heavy"]
        .iter()
        .map(|w| w.parse::<u32>().map(Tonnes).map_err(|e| e.to_string()))
        .sum();
    println!("{:?} {:?} {:?} {:?}", all, short, weighed, unweighed);
}

fn under_bounds() {
    let small: u32 = total(&[1, 2, 3]);
    let loads: Tonnes = total(&[1, 2, 3]);
    println!("{} {:?} {}", small, loads, total::<u32>(&[]));
    let by: f64 = scaled(&[1.5, 4.0]);
    println!("{}", by);

    let row: Vec<u8> = stowed(&[3, 1, 2, 3]);
    let queue: VecDeque<u8> = stowed(&[3, 1, 2, 3]);
    let set: BTreeSet<u8> = stowed(&[3, 1, 2, 3]);
    let heap: BinaryHeap<u8> = stowed(&[3, 1, 2, 3]);
    println!("{:?} {:?} {:?} {:?}", row, queue, set, heap.into_sorted_vec());

    let word: String = made("anchor");
    let letters: Vec<char> = made("anchor");
    let unique: BTreeSet<char> = made("anchorage");
    let kept: Box<str> = made("keel");
    println!("{} {:?} {:?} {}", word, letters, unique, kept);
}

fn main() {
    texts();
    rows();
    of_the_program();
    under_bounds();
}
