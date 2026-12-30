// A map is asked for a key by a reference to anything that its keys lend
// themselves as, and what that is may be known only later; and what `entry`
// gives has a name for either kind of map.

use std::borrow::Borrow;
use std::collections::{btree_map, hash_map, BTreeMap, BTreeSet, HashMap, HashSet};
use std::hash::Hash;
use std::rc::Rc;

fn told<K, Q, V>(map: &HashMap<K, V>, wanted: &Q) -> String
where
    K: Borrow<Q> + Hash + Eq,
    Q: Hash + Eq + ?Sized,
    V: std::fmt::Display,
{
    match map.get(wanted) {
        Some(v) => format!("<{}>", v),
        None => String::from("<>"),
    }
}

fn bump(entry: btree_map::Entry<String, u32>) {
    *entry.or_insert(10) += 1;
}

fn named(entry: hash_map::Entry<'_, u8, char>) -> char {
    *entry.or_insert('n')
}

fn main() {
    // asked before anything says what the keys are
    let mut seen = HashMap::new();
    for word in ["ebb", "flow", "ebb"] {
        if !seen.contains_key(word) {
            seen.insert(word, word.len());
        }
    }
    println!("{} {:?}", seen.len(), seen.get("flow"));
    let mut owned = HashMap::new();
    if !owned.contains_key("ebb") {
        owned.insert("ebb".to_string(), 1);
    }
    println!("{:?}", owned);
    let mut numbers = BTreeSet::new();
    println!("{}", numbers.contains(&7));
    numbers.insert(7u64);

    println!("{} {}", told(&owned, "ebb"), told(&owned, &"flow".to_string()));
    let shared: HashMap<Rc<str>, u8> = HashMap::from([(Rc::from("neap"), 3)]);
    let key: Rc<str> = "neap".into();
    println!("{} {} {:?}", told(&shared, "neap"), told(&shared, &key), shared.get(&*key));
    let rows: HashSet<Vec<u8>> = HashSet::from([vec![1, 2]]);
    println!("{} {}", rows.contains(&[1u8, 2][..]), rows.contains(&vec![1]));

    let mut tides: BTreeMap<String, u32> = BTreeMap::new();
    for word in ["c", "a", "b"] {
        bump(tides.entry(word.to_string()));
    }
    bump(tides.entry("b".to_string()));
    let from = String::from("b");
    println!("{:?}", tides.range::<String, _>(&from..).collect::<Vec<_>>());
    println!("{:?}", tides.range(from..).count());
    println!("{}", named(HashMap::from([(1, 'y')]).entry(1)));

    let maps = [BTreeMap::from([(1, 'a')]), BTreeMap::new()];
    println!("{:?}", maps.iter().map(BTreeMap::len).collect::<Vec<_>>());
    println!("{:?}", maps.iter().map(|m| BTreeMap::get(m, &1)).collect::<Vec<_>>());
}
