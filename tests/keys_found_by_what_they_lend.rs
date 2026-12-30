// A map is asked for a key by what the key lends: one whose keys are
// `Rc<Plot>` is asked by a `&Plot`, and one whose keys are `Vec<Plot>` by a
// slice. What is asked with has to be found by the `==`, the `hash` and the
// order of the type, as a key itself is.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Plot {
    row: u8,
    bed: u8,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum Crop {
    Fallow,
    Sown(String),
}

// The same furrow, whichever way it was ploughed.
#[derive(Debug, Clone)]
struct Furrow {
    length: u16,
    westward: bool,
}

impl PartialEq for Furrow {
    fn eq(&self, other: &Furrow) -> bool {
        self.length == other.length
    }
}

impl Eq for Furrow {}

impl std::hash::Hash for Furrow {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        self.length.hash(state);
    }
}

impl PartialOrd for Furrow {
    fn partial_cmp(&self, other: &Furrow) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Furrow {
    fn cmp(&self, other: &Furrow) -> std::cmp::Ordering {
        other.length.cmp(&self.length)
    }
}

fn plot(row: u8, bed: u8) -> Plot {
    Plot { row, bed }
}

fn furrow(length: u16, westward: bool) -> Furrow {
    Furrow { length, westward }
}

fn that_hash() {
    // An Rc<T> and an Arc<T> by a &T.
    let mut shared: HashSet<Rc<Plot>> = HashSet::new();
    shared.insert(Rc::new(plot(1, 2)));
    println!("{} {}", shared.contains(&plot(1, 2)), shared.contains(&plot(2, 1)));
    println!("{} {:?}", shared.contains(&Rc::new(plot(1, 2))), shared.get(&plot(1, 2)));
    println!("{} {}", shared.remove(&plot(1, 2)), shared.len());

    let mut counted: HashMap<Arc<Crop>, u32> = HashMap::new();
    counted.insert(Arc::new(Crop::Sown("rye".to_string())), 4);
    counted.insert(Arc::new(Crop::Fallow), 1);
    println!("{:?} {:?}", counted.get(&Crop::Sown("rye".to_string())), counted.get(&Crop::Fallow));
    if let Some(n) = counted.get_mut(&Crop::Fallow) {
        *n += 10;
    }
    println!("{:?} {}", counted.remove(&Crop::Fallow), counted.contains_key(&Crop::Fallow));
    println!("{}", counted[&Crop::Sown("rye".to_string())]);

    let ploughed: HashMap<Rc<Furrow>, &str> = HashMap::from([(Rc::new(furrow(40, true)), "long")]);
    println!("{:?} {:?}", ploughed.get(&furrow(40, false)), ploughed.get(&furrow(41, true)));
    println!("{:?}", ploughed.get(&Rc::new(furrow(40, false))));

    let names: HashSet<Rc<String>> = [Rc::new("oats".to_string()), Rc::new("flax".to_string())].into_iter().collect();
    println!("{} {}", names.contains(&"oats".to_string()), names.contains(&"hemp".to_string()));
    let rows: HashMap<Rc<Vec<Plot>>, u8> = HashMap::from([(Rc::new(vec![plot(1, 1)]), 9)]);
    println!("{:?} {:?}", rows.get(&vec![plot(1, 1)]), rows.get(&vec![plot(1, 2)]));
    let twice: HashSet<Rc<Rc<Furrow>>> = HashSet::from([Rc::new(Rc::new(furrow(7, true)))]);
    println!("{} {}", twice.contains(&Rc::new(furrow(7, false))), twice.contains(&Rc::new(Rc::new(furrow(8, true)))));
    let numbered: HashMap<Rc<u32>, char> = HashMap::from([(Rc::new(5), 'e')]);
    println!("{:?} {:?}", numbered.get(&5), numbered.get(&6));

    // A Box<T> by a &T, a Vec<T> by a slice, a String by a str, a PathBuf by a Path.
    let boxed: HashSet<Box<Plot>> = HashSet::from([Box::new(plot(3, 3))]);
    println!("{}", boxed.contains(&plot(3, 3)));
    let beds: HashMap<Vec<Plot>, &str> = HashMap::from([(vec![plot(1, 1), plot(1, 2)], "north")]);
    println!("{:?} {:?}", beds.get(&[plot(1, 1), plot(1, 2)][..]), beds.get(&[plot(1, 1)][..]));
    let sown: HashMap<String, Crop> = HashMap::from([("east".to_string(), Crop::Fallow)]);
    println!("{:?}", sown.get("east"));
    let sheds: HashSet<PathBuf> = HashSet::from([PathBuf::from("yard/shed")]);
    println!("{}", sheds.contains(Path::new("yard/shed")));
}

fn that_keep_an_order() {
    let mut ordered: BTreeSet<Rc<Plot>> = BTreeSet::new();
    ordered.insert(Rc::new(plot(2, 2)));
    ordered.insert(Rc::new(plot(1, 9)));
    println!("{} {} {:?}", ordered.contains(&plot(2, 2)), ordered.contains(&plot(2, 3)), ordered.first());
    println!("{} {}", ordered.remove(&plot(1, 9)), ordered.len());

    let mut yields: BTreeMap<Arc<Crop>, u8> = BTreeMap::from([(Arc::new(Crop::Sown("rye".to_string())), 7)]);
    println!("{:?} {:?}", yields.get(&Crop::Sown("rye".to_string())), yields.get(&Crop::Fallow));
    if let Some(n) = yields.get_mut(&Crop::Sown("rye".to_string())) {
        *n += 1;
    }
    println!("{:?}", yields.remove(&Crop::Sown("rye".to_string())));

    let lengths: BTreeMap<Rc<Furrow>, u8> = BTreeMap::from([(Rc::new(furrow(10, true)), 1), (Rc::new(furrow(30, true)), 3)]);
    println!("{:?} {:?}", lengths.get(&furrow(30, false)), lengths.get(&furrow(20, true)));
    println!("{:?}", lengths.keys().map(|f| f.length).collect::<Vec<_>>());
    println!("{:?}", lengths.range(Rc::new(furrow(30, false))..).map(|(f, n)| (f.length, *n)).collect::<Vec<_>>());

    let listed: BTreeMap<Vec<Plot>, u8> = BTreeMap::from([(vec![plot(4, 4)], 1)]);
    println!("{:?}", listed.get(&[plot(4, 4)][..]));
    let worded: BTreeSet<Rc<String>> = BTreeSet::from([Rc::new("drill".to_string())]);
    println!("{} {}", worded.contains(&"drill".to_string()), worded.contains(&"harrow".to_string()));
}

// And the other way about: a map of plain keys is asked with an Rc, a Box
// or a reference to a reference, each of which is looked through.
fn asked_through_a_pointer() {
    let plain: HashSet<Plot> = HashSet::from([plot(1, 1)]);
    let shared = Rc::new(plot(1, 1));
    let boxed = Box::new(plot(1, 1));
    let lent = &plot(1, 1);
    println!("{} {} {} {}", plain.contains(&*shared), plain.contains(&shared), plain.contains(&boxed), plain.contains(&lent));
    let other = Arc::new(plot(9, 9));
    println!("{} {:?}", plain.contains(&other), plain.get(&shared));

    let mut found: HashMap<Furrow, u8> = HashMap::from([(furrow(12, true), 1)]);
    let counted = Rc::new(furrow(12, false));
    println!("{:?} {:?}", found.get(&counted).copied(), found.remove(&counted));
    println!("{}", found.len());

    let sorted: BTreeSet<Plot> = BTreeSet::from([plot(1, 1), plot(2, 2)]);
    println!("{} {} {}", sorted.contains(&shared), sorted.contains(&boxed), sorted.contains(&other));
    let by_length: BTreeMap<Furrow, u8> = BTreeMap::from([(furrow(12, true), 1)]);
    println!("{:?}", by_length.get(&counted));
    let words: HashSet<String> = HashSet::from(["sow".to_string()]);
    let word = Box::new("sow".to_string());
    println!("{}", words.contains(&*word));
}

fn main() {
    that_hash();
    that_keep_an_order();
    asked_through_a_pointer();
}
