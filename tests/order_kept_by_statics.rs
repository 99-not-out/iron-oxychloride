// Maps, sets and a heap that are made where a `static` is, before anything
// runs, of types that have an order of their own: each is handed that order
// when it is made, or when it is used, and keeps to it.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, BinaryHeap};
use std::sync::{LazyLock, Mutex};

// Names are filed by their length, and then as they are spelled.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Entry(&'static str);

impl Ord for Entry {
    fn cmp(&self, other: &Entry) -> Ordering {
        self.0.len().cmp(&other.0.len()).then_with(|| self.0.cmp(other.0))
    }
}

impl PartialOrd for Entry {
    fn partial_cmp(&self, other: &Entry) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Shelf {
    Top = 2,
    Floor = 0,
    Middle = 1,
}

static FILED: Mutex<BTreeSet<Entry>> = Mutex::new(BTreeSet::new());
static SHELVES: Mutex<BTreeMap<Shelf, Vec<Entry>>> = Mutex::new(BTreeMap::new());
static QUEUE: Mutex<BinaryHeap<(Shelf, Entry)>> = Mutex::new(BinaryHeap::new());
static INDEX: LazyLock<BTreeMap<Entry, Shelf>> = LazyLock::new(|| {
    [(Entry("ledger"), Shelf::Top), (Entry("ink"), Shelf::Floor), (Entry("quill"), Shelf::Middle)]
        .into_iter()
        .collect()
});

thread_local! {
    static LAST: std::cell::RefCell<BTreeSet<Shelf>> = std::cell::RefCell::new(BTreeSet::new());
}

fn file(name: &'static str, shelf: Shelf) {
    FILED.lock().unwrap().insert(Entry(name));
    SHELVES.lock().unwrap().entry(shelf).or_default().push(Entry(name));
    QUEUE.lock().unwrap().push((shelf, Entry(name)));
    LAST.with(|last| last.borrow_mut().insert(shelf));
}

fn main() {
    file("register", Shelf::Top);
    file("map", Shelf::Floor);
    file("atlas", Shelf::Middle);
    file("log", Shelf::Top);
    println!("{:?}", FILED.lock().unwrap());
    println!("{:?}", SHELVES.lock().unwrap());
    print!("queue:");
    while let Some((shelf, entry)) = QUEUE.lock().unwrap().pop() {
        print!(" {:?}/{}", shelf, entry.0);
    }
    println!();
    println!("{:?}", *INDEX);
    println!("{:?} {:?}", INDEX.first_key_value(), INDEX.get(&Entry("quill")));
    LAST.with(|last| println!("{:?}", last.borrow()));
}
