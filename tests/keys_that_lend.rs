// A map is asked for a key by whatever the key lends: that is for the key's
// own type to say, with an `impl Borrow`.

use std::borrow::Borrow;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::hash::{Hash, Hasher};
use std::sync::Arc;

#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Name(String);

impl Borrow<str> for Name {
    fn borrow(&self) -> &str {
        &self.0
    }
}

// A state is what it was made of, and lends that.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct State(Arc<[u8]>);

impl Borrow<[u8]> for State {
    fn borrow(&self) -> &[u8] {
        &self.0
    }
}

// An `==` and a `hash` of its own, which go by part of it: and it lends that part.
#[derive(Clone, Debug)]
struct Berth {
    number: u32,
    note: &'static str,
}

impl PartialEq for Berth {
    fn eq(&self, other: &Berth) -> bool {
        self.number == other.number
    }
}
impl Eq for Berth {}
impl Hash for Berth {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.number.hash(state);
    }
}
impl Borrow<u32> for Berth {
    fn borrow(&self) -> &u32 {
        &self.number
    }
}

// Of any type; and two things may be lent.
#[derive(Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Row<T>(Vec<T>);

impl<T> Borrow<[T]> for Row<T> {
    fn borrow(&self) -> &[T] {
        &self.0
    }
}
impl<T> Borrow<Vec<T>> for Row<T> {
    fn borrow(&self) -> &Vec<T> {
        &self.0
    }
}

// A key of two parts, asked for by two that are only borrowed: what both are is
// an object of one trait.
trait Pair {
    fn parts(&self) -> (&str, u8);
}
#[derive(Debug, PartialEq, Eq, Hash)]
struct Owned(String, u8);
struct Parts<'a>(&'a str, u8);

impl Pair for Owned {
    fn parts(&self) -> (&str, u8) {
        (&self.0, self.1)
    }
}
impl Pair for Parts<'_> {
    fn parts(&self) -> (&str, u8) {
        (self.0, self.1)
    }
}
impl PartialEq for dyn Pair + '_ {
    fn eq(&self, other: &Self) -> bool {
        self.parts() == other.parts()
    }
}
impl Eq for dyn Pair + '_ {}
impl Hash for dyn Pair + '_ {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.parts().hash(state);
    }
}
impl<'a> Borrow<dyn Pair + 'a> for Owned {
    fn borrow(&self) -> &(dyn Pair + 'a) {
        self
    }
}

fn found<K, Q>(map: &HashMap<K, i32>, wanted: &Q) -> i32
where
    K: Borrow<Q> + Eq + Hash,
    Q: Eq + Hash + ?Sized,
{
    map.get(wanted).copied().unwrap_or(-1)
}

fn main() {
    let mut ages = HashMap::new();
    ages.insert(Name("ada".into()), 36);
    ages.insert(Name("grace".into()), 85);
    println!("{:?} {:?}", ages.get("ada"), ages.get("alan"));
    println!("{:?} {}", ages.get(&Name("grace".into())), ages["grace"]);
    println!(
        "{} {}",
        found(&ages, "grace"),
        found(&ages, &Name("x".into()))
    );
    *ages.get_mut("ada").unwrap() += 1;
    println!(
        "{:?} {}",
        ages.get_key_value("ada"),
        ages.contains_key("ad")
    );
    println!(
        "{:?} {:?} {}",
        ages.remove("ada"),
        ages.remove_entry("grace"),
        ages.len()
    );

    let mut states: HashMap<State, usize> = HashMap::new();
    for bytes in [&[1u8, 2][..], &[], &[1, 2], &[7]] {
        let next = states.len();
        if !states.contains_key(bytes) {
            states.insert(State(Arc::from(bytes)), next);
        }
    }
    println!(
        "{:?} {:?} {}",
        states.get(&[7u8][..]),
        states.get(&[][..]),
        states.len()
    );

    let mut berths = HashSet::from([Berth {
        number: 3,
        note: "deep",
    }]);
    println!("{:?} {}", berths.get(&3), berths.contains(&4));
    println!(
        "{} {:?}",
        berths.insert(Berth {
            number: 3,
            note: "other"
        }),
        berths.take(&3)
    );

    let mut sorted = BTreeMap::new();
    for (i, word) in ["fore", "aft", "mid"].into_iter().enumerate() {
        sorted.insert(Name(word.to_string()), i);
    }
    println!(
        "{:?} {} {:?}",
        sorted.get("mid"),
        sorted["aft"],
        sorted.get("bow")
    );
    println!("{:?} {:?}", sorted.remove("fore"), sorted);
    let rows = BTreeSet::from([Row(vec![2, 1]), Row(vec![1]), Row(vec![])]);
    println!("{} {}", rows.contains(&[2, 1][..]), rows.contains(&[3][..]));
    println!("{:?}", rows.get(&vec![1]));

    let pairs = HashMap::from([
        (Owned("quay".into(), 1), 'a'),
        (Owned("quay".into(), 2), 'b'),
    ]);
    println!("{:?}", pairs.get(&Parts("quay", 2) as &dyn Pair));
    println!("{:?}", pairs.get(&Parts("pier", 2) as &dyn Pair));
}
