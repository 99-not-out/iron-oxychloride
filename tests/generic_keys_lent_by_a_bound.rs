// A map or a set is asked about a key by what the key lends: in generic code it is a
// bound that says what that is, `K: Borrow<Q>`.

use std::borrow::Borrow;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::hash::Hash;

fn price_of<K, Q, V>(prices: &HashMap<K, V>, what: &Q) -> Option<V>
where
    K: Borrow<Q> + Eq + Hash,
    Q: Eq + Hash + ?Sized,
    V: Copy,
{
    prices.get(what).copied()
}

fn stocked<K, Q, V>(prices: &HashMap<K, V>, what: &Q) -> bool
where
    K: Borrow<Q> + Eq + Hash,
    Q: Eq + Hash + ?Sized,
{
    prices.contains_key(what)
}

fn sold<K, Q, V>(prices: &mut HashMap<K, V>, what: &Q) -> Option<V>
where
    K: Borrow<Q> + Eq + Hash,
    Q: Eq + Hash + ?Sized,
{
    prices.remove(what)
}

fn rank_of<K, Q>(ranks: &BTreeMap<K, u32>, who: &Q) -> u32
where
    K: Borrow<Q> + Ord,
    Q: Ord + ?Sized,
{
    match ranks.get(who) {
        Some(rank) => *rank,
        None => 0,
    }
}

fn listed<T, Q>(seen: &HashSet<T>, sorted: &BTreeSet<T>, what: &Q) -> (bool, bool)
where
    T: Borrow<Q> + Eq + Hash + Ord,
    Q: Eq + Hash + Ord + ?Sized,
{
    (seen.contains(what), sorted.contains(what))
}

fn main() {
    let mut prices: HashMap<String, u32> = HashMap::new();
    prices.insert(String::from("plum"), 40);
    prices.insert(String::from("quince"), 75);
    println!("{:?} {:?}", price_of(&prices, "plum"), price_of(&prices, "medlar"));
    println!("{} {}", stocked(&prices, "quince"), stocked(&prices, &String::from("sloe")));
    println!("{:?} {:?} {}", sold(&mut prices, "plum"), sold(&mut prices, "plum"), prices.len());

    let mut ranks: BTreeMap<String, u32> = BTreeMap::new();
    ranks.insert(String::from("rook"), 5);
    println!("{} {}", rank_of(&ranks, "rook"), rank_of(&ranks, "pawn"));

    let mut by_number: HashMap<u16, &str> = HashMap::new();
    by_number.insert(7, "seven");
    println!("{:?} {}", price_of(&by_number, &7), stocked(&by_number, &8));

    let rows: HashMap<Vec<u8>, char> = [(vec![1, 2], 'a'), (vec![3], 'b')].into_iter().collect();
    println!("{:?} {:?}", price_of(&rows, &[3u8][..]), price_of(&rows, &vec![1u8, 2]));

    let seen: HashSet<String> = [String::from("ash"), String::from("elm")].into_iter().collect();
    let sorted: BTreeSet<String> = seen.iter().cloned().collect();
    println!("{:?} {:?}", listed(&seen, &sorted, "elm"), listed(&seen, &sorted, "oak"));
}
