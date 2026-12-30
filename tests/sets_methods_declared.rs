// Every method that a HashSet and a BTreeSet have of their own, each called
// as a method; and what they do with what has a destructor, or an order of
// its own.

use std::cmp::{Ordering, Reverse};
use std::collections::{BTreeSet, HashSet};
use std::fmt::Debug;

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Pail(u8);

impl Drop for Pail {
    fn drop(&mut self) {
        println!("  emptied {}", self.0);
    }
}

// told apart by its first part alone
#[derive(Debug, Clone)]
struct Berth(u8, &'static str);

impl PartialEq for Berth {
    fn eq(&self, other: &Self) -> bool {
        self.0 == other.0
    }
}
impl Eq for Berth {}
impl PartialOrd for Berth {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Berth {
    fn cmp(&self, other: &Self) -> Ordering {
        self.0.cmp(&other.0)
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
    let mut s: HashSet<String> = HashSet::new();
    show("empty", (s.is_empty(), s.len()));
    show("insert", (s.insert("ebb".to_string()), s.insert("ebb".to_string())));
    s.insert("flow".to_string());
    show("contains", (s.contains("ebb"), s.contains(&"neap".to_string())));
    show("get", (s.get("flow"), s.get("neap")));
    show("replace", (s.replace("flow".to_string()), s.replace("neap".to_string())));
    show("take", (s.take("neap"), s.take("neap")));
    show("remove", (s.remove("ebb"), s.remove("ebb")));
    s.extend(["a".to_string(), "bc".to_string()]);
    s.retain(|w| w.len() < 4);
    show("retain", sorted(s.iter()));
    s.reserve(4);
    s.shrink_to_fit();
    show("into_iter", sorted(s.clone().into_iter()));
    show("drain", (sorted(s.drain()), s.len()));
    let mut t: HashSet<u8> = HashSet::with_capacity(3);
    t.insert(1);
    t.clear();
    show("clear", t.len());

    let (a, b) = (HashSet::from([1, 2, 3, 4]), HashSet::from([3, 4, 5]));
    show("union", sorted(a.union(&b)));
    show("intersection", sorted(a.intersection(&b).copied()));
    show("difference", sorted(a.difference(&b)));
    show("symmetric_difference", sorted(a.symmetric_difference(&b)));
    let some = HashSet::from([1, 2]);
    show("within", (some.is_subset(&a), a.is_superset(&some), some.is_disjoint(&b)));
    show("without", (a.is_subset(&some), some.is_superset(&a), a.is_disjoint(&b)));
}

fn ordered() {
    let mut s: BTreeSet<i32> = BTreeSet::new();
    show("empty", (s.is_empty(), s.first(), s.last()));
    for x in [5, 1, 4, 2, 3] {
        s.insert(x);
    }
    show("insert", (s.insert(5), s.len(), &s));
    show("ends", (s.first(), s.last(), s.get(&4), s.contains(&9)));
    show("range", (s.range(2..4).collect::<Vec<_>>(), s.range(..=2).count()));
    show("pop", (s.pop_first(), s.pop_last()));
    let mut late = s.split_off(&3);
    show("split_off", (&s, &late));
    late.insert(2);
    s.append(&mut late);
    show("append", (&s, late.len()));
    show("take", (s.take(&2), s.remove(&2), s.replace(3), s.replace(7)));
    s.retain(|x| x % 2 == 1);
    show("iter", s.iter().rev().collect::<Vec<_>>());
    show("into_iter", s.clone().into_iter().map(|x| x * 2).collect::<Vec<_>>());
    s.clear();
    show("clear", s.len());

    let (a, b) = (BTreeSet::from(['a', 'b', 'c']), BTreeSet::from(['c', 'd']));
    show("union", a.union(&b).collect::<String>());
    show("intersection", a.intersection(&b).collect::<String>());
    show("difference", a.difference(&b).collect::<String>());
    show("symmetric_difference", a.symmetric_difference(&b).collect::<String>());
    show("with", (a.is_subset(&b), a.is_superset(&BTreeSet::from(['a'])), a.is_disjoint(&b)));
}

fn of_their_own() {
    let mut s = BTreeSet::from([Berth(2, "two"), Berth(1, "one")]);
    show("own order", (s.insert(Berth(1, "uno")), s.get(&Berth(1, ""))));
    show("replace", (s.replace(Berth(1, "uno")), s.first()));
    show("range", s.range(Berth(2, "")..).collect::<Vec<_>>());
    let other = BTreeSet::from([Berth(2, "dos"), Berth(3, "tres")]);
    show("intersection", s.intersection(&other).collect::<Vec<_>>());
    show("union", s.union(&other).map(|b| b.1).collect::<Vec<_>>());
    let back: BTreeSet<Reverse<u8>> = [1, 3, 2].into_iter().map(Reverse).collect();
    show("reverse", (back.first(), back.contains(&Reverse(2))));
}

fn destructors() {
    let mut s: HashSet<Pail> = HashSet::new();
    println!("insert");
    s.insert(Pail(1));
    s.insert(Pail(1));
    println!("remove");
    s.remove(&Pail(1));
    println!("ordered");
    let mut s: BTreeSet<Pail> = (2..6).map(Pail).collect();
    println!("retain");
    s.retain(|p| p.0 != 3);
    println!("append");
    s.append(&mut BTreeSet::from([Pail(5), Pail(6)]));
    println!("clear");
    s.clear();
    println!("over");
}

fn main() {
    hashed();
    ordered();
    of_their_own();
    destructors();
}
