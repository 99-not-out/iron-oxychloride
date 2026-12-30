// Every method that a HashMap, a BTreeMap and what `entry` gives have of
// their own, each called as a method; and what they do with what has a
// destructor, or an `==` and an order of its own.

use std::cmp::Ordering;
use std::collections::{BTreeMap, HashMap};
use std::fmt::Debug;
use std::hash::{Hash, Hasher};

#[derive(Debug)]
struct Pail(u8);

impl Drop for Pail {
    fn drop(&mut self) {
        println!("  emptied {}", self.0);
    }
}

// equal whatever the case it is written in, and in order the other way round
#[derive(Debug, Clone)]
struct Label(&'static str);

impl PartialEq for Label {
    fn eq(&self, other: &Self) -> bool {
        self.0.eq_ignore_ascii_case(other.0)
    }
}
impl Eq for Label {}
impl Hash for Label {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.0.to_ascii_lowercase().hash(state);
    }
}
impl PartialOrd for Label {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Label {
    fn cmp(&self, other: &Self) -> Ordering {
        other.0.to_ascii_lowercase().cmp(&self.0.to_ascii_lowercase())
    }
}

fn sorted<T: Ord>(items: impl Iterator<Item = T>) -> Vec<T> {
    let mut row: Vec<T> = items.collect();
    row.sort();
    row
}

fn show<T: Debug>(what: &str, value: T) {
    println!("{}: {:?}", what, value);
}

fn hashed() {
    let mut m: HashMap<String, i32> = HashMap::new();
    show("empty", (m.is_empty(), m.len()));
    show("insert", (m.insert("ebb".to_string(), 1), m.insert("ebb".to_string(), 2)));
    m.insert("flow".to_string(), 3);
    show("get", (m.get("ebb"), m.get(&"flow".to_string()), m.get("neap")));
    if let Some(n) = m.get_mut("flow") {
        *n *= 10;
    }
    show("get_key_value", m.get_key_value("flow"));
    show("contains_key", (m.contains_key("flow"), m.contains_key("slack")));
    show("keys", sorted(m.keys()));
    show("values", sorted(m.values()));
    for n in m.values_mut() {
        *n += 1;
    }
    for (k, n) in m.iter_mut() {
        *n += k.len() as i32;
    }
    show("iter", sorted(m.iter()));
    show("remove", (m.remove("ebb"), m.remove("ebb")));
    show("remove_entry", (m.remove_entry("flow"), m.remove_entry("flow")));
    for (i, word) in ["a", "b", "c", "d"].iter().enumerate() {
        m.insert(word.to_string(), i as i32);
    }
    m.retain(|k, n| {
        *n += 1;
        k != "a"
    });
    show("retain", sorted(m.iter()));
    show("into_keys", sorted(m.clone().into_keys()));
    show("into_values", sorted(m.clone().into_values()));
    show("into_iter", sorted(m.clone().into_iter()));
    m.reserve(10);
    m.shrink_to_fit();
    show("drain", sorted(m.drain()));
    m.insert("last".to_string(), 0);
    m.clear();
    show("clear", (m.len(), HashMap::<u8, u8>::with_capacity(4).is_empty()));
}

fn ordered() {
    let mut m: BTreeMap<u32, &str> = BTreeMap::new();
    show("empty", (m.is_empty(), m.first_key_value(), m.last_key_value()));
    for (k, v) in [(30, "c"), (10, "a"), (20, "b"), (50, "e"), (40, "d")] {
        m.insert(k, v);
    }
    show("insert", (m.insert(10, "A"), m.len()));
    show("get", (m.get(&10), m.get(&11), m.contains_key(&20)));
    if let Some(v) = m.get_mut(&20) {
        *v = "B";
    }
    show("ends", (m.first_key_value(), m.last_key_value(), m.get_key_value(&20)));
    show("range", m.range(20..40).collect::<Vec<_>>());
    show("range", (m.range(..=20).count(), m.range(30..).count(), m.range(..).count()));
    for (_, v) in m.range_mut(40..) {
        *v = "late";
    }
    show("all", &m);
    show("pop", (m.pop_first(), m.pop_last()));
    let mut late = m.split_off(&40);
    show("split_off", (&m, &late));
    late.insert(20, "again");
    m.append(&mut late);
    show("append", (&m, late.len()));
    show("remove", (m.remove(&20), m.remove(&20), m.remove_entry(&30)));
    m.extend([(1, "x"), (2, "y"), (3, "z")]);
    m.retain(|k, _| k % 2 == 1);
    show("keys", (m.keys().collect::<Vec<_>>(), m.values().collect::<Vec<_>>()));
    for v in m.values_mut() {
        *v = "same";
    }
    for (k, v) in m.iter_mut() {
        if *k == 3 {
            *v = "three";
        }
    }
    show("iter", m.iter().rev().collect::<Vec<_>>());
    show("into_keys", m.clone().into_keys().collect::<Vec<_>>());
    show("into_values", m.clone().into_values().collect::<Vec<_>>());
    show("into_iter", m.clone().into_iter().next_back());
    m.clear();
    show("clear", m.len());
}

fn entries() {
    let mut m: HashMap<&str, Vec<u8>> = HashMap::new();
    m.entry("one").or_insert(vec![1]).push(2);
    m.entry("one").or_insert_with(Vec::new).push(3);
    m.entry("two").or_insert_with(|| vec![9]).push(8);
    m.entry("three").or_insert_with_key(|k| vec![k.len() as u8]);
    m.entry("four").or_default().push(4);
    m.entry("four").and_modify(|v| v.push(5)).or_default();
    m.entry("five").and_modify(|v| v.push(5)).or_insert(vec![]);
    show("entries", sorted(m.iter()));
    show("key", m.entry("six").key());

    let mut counts: BTreeMap<char, usize> = BTreeMap::new();
    for c in "tidal".chars().chain("tide".chars()) {
        *counts.entry(c).or_insert(0) += 1;
    }
    *counts.entry('t').or_default() += 10;
    counts.entry('z').and_modify(|n| *n = 100).or_insert_with(|| 26);
    counts.entry('t').and_modify(|n| *n *= 2);
    show("counts", (&counts, counts.clone().entry('q').key()));
    *counts.entry('y').or_insert_with_key(|c| *c as usize) -= 1;
    show("counts", counts);
}

fn of_their_own() {
    let mut m = HashMap::new();
    m.insert(Label("Ebb"), 1);
    show("own ==", (m.insert(Label("EBB"), 2), m.get(&Label("ebb")), m.len()));
    show("kept", m.keys().next());
    *m.entry(Label("eBB")).or_insert(0) += 5;
    show("remove_entry", m.remove_entry(&Label("ebb")));

    let mut m = BTreeMap::from([(Label("a"), 1), (Label("C"), 3), (Label("b"), 2)]);
    show("own order", m.keys().map(|k| k.0).collect::<Vec<_>>());
    show("range", m.range(Label("B")..).map(|(k, _)| k.0).collect::<Vec<_>>());
    show("get", (m.get(&Label("c")), m.first_key_value()));
    m.append(&mut BTreeMap::from([(Label("A"), 10), (Label("d"), 4)]));
    show("append", &m);
    show("split_off", m.split_off(&Label("b")));
}

fn destructors() {
    let mut m = BTreeMap::new();
    for i in 1..=6 {
        m.insert(i, Pail(i));
    }
    println!("insert");
    drop(m.insert(1, Pail(10)));
    println!("remove");
    m.remove(&2);
    println!("retain");
    m.retain(|k, _| *k != 3);
    println!("append");
    m.append(&mut BTreeMap::from([(4, Pail(40))]));
    println!("entry");
    m.entry(5).or_insert(Pail(50));
    println!("clear");
    m.clear();
    let mut h = HashMap::from([(1, Pail(60))]);
    println!("entry");
    h.entry(1).or_insert_with(|| Pail(61));
    h.entry(1).and_modify(|p| p.0 += 1);
    println!("retain");
    h.retain(|_, p| p.0 != 61);
    println!("over {}", h.len());
}

fn main() {
    hashed();
    ordered();
    entries();
    of_their_own();
    destructors();
}
