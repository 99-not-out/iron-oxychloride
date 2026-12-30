// What a map or a set is asked for a key with is a reference to what the keys
// lend themselves as, and to nothing else.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::rc::Rc;

fn a_reference_more(map: &HashMap<&str, u8>) -> bool {
    map.contains_key(&&"a")
}

fn a_string_for_text(map: &HashMap<&str, u8>, key: String) -> bool {
    map.contains_key(&key)
}

fn a_number_for_text(map: &HashMap<String, u8>) -> bool {
    map.get(&5).is_some()
}

fn a_string_for_shared_text(map: &HashMap<Rc<str>, u8>, key: String) -> bool {
    map.contains_key(&key)
}

fn an_array_for_a_row(set: &HashSet<Vec<u8>>) -> bool {
    set.contains(&[1u8])
}

fn what_a_loop_lends(set: &HashSet<char>, letters: &[char]) -> usize {
    letters.iter().filter(|c| set.contains(c)).count()
}

fn in_order_by_nothing<K, V>(map: &BTreeMap<K, V>, key: &K) -> bool {
    map.contains_key(key)
}

fn main() {}
