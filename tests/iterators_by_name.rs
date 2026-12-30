// What goes through a collection, kept in a struct or taken by a function
// under the name that its own module has for it.

use std::collections::{
    binary_heap, btree_set, hash_set, linked_list, vec_deque, BTreeSet, BinaryHeap, HashSet,
    LinkedList, VecDeque,
};
use std::sync::mpsc;

struct Watches<'a> {
    left: vec_deque::Iter<'a, u32>,
    name: &'a str,
}

impl Watches<'_> {
    fn next(&mut self) -> Option<String> {
        self.left.next().map(|hour| format!("{} {hour}", self.name))
    }
}

struct Given {
    berths: vec_deque::IntoIter<String>,
}

fn longest(names: btree_set::Iter<'_, String>) -> usize {
    names.map(|name| name.len()).max().unwrap_or(0)
}

fn counted(names: hash_set::Iter<'_, u32>, more: hash_set::IntoIter<u32>) -> u32 {
    names.sum::<u32>() + more.sum::<u32>()
}

fn joined(names: linked_list::Iter<'_, char>, more: linked_list::IntoIter<char>) -> String {
    names.copied().chain(more).collect()
}

fn kept(one: std::option::IntoIter<u8>, other: std::option::Iter<'_, u8>) -> u8 {
    one.sum::<u8>() + other.sum::<u8>()
}

fn heard(calls: mpsc::Iter<'_, String>) -> Vec<String> {
    calls.collect()
}

fn main() {
    let hours = VecDeque::from([4, 8]);
    let mut watches = Watches {
        left: hours.iter(),
        name: "bell",
    };
    println!(
        "{:?} {:?} {:?}",
        watches.next(),
        watches.next(),
        watches.next()
    );
    let mut given = Given {
        berths: VecDeque::from([String::from("fore")]).into_iter(),
    };
    println!("{:?} {:?}", given.berths.next(), given.berths.next());
    println!(
        "{}",
        longest(BTreeSet::from(["oar".to_string(), "keel".to_string()]).iter())
    );
    let depths = HashSet::from([1, 2]);
    println!("{}", counted(depths.iter(), depths.clone().into_iter()));
    let letters = LinkedList::from(['a', 'b']);
    println!("{}", joined(letters.iter(), letters.clone().into_iter()));
    println!("{}", kept(Some(1).into_iter(), Some(2).iter()));
    let heap = BinaryHeap::from([3]);
    let mut all: binary_heap::Iter<'_, i32> = heap.iter();
    println!("{:?}", all.next());

    let (call, calls) = mpsc::channel();
    call.send(String::from("ahoy")).unwrap();
    drop(call);
    println!("{:?}", heard(calls.iter()));
}
