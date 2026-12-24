// RefCell and Cell: what is shared can still be changed.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Debug, Clone, PartialEq)]
struct Entry {
    hour: u32,
    note: String,
}

#[derive(Debug)]
struct Log {
    title: &'static str,
    entries: RefCell<Vec<Entry>>,
    reads: Cell<u32>,
}

impl Log {
    fn new(title: &'static str) -> Log {
        Log { title, entries: RefCell::new(Vec::new()), reads: Cell::new(0) }
    }

    // `&self`, and yet it writes
    fn write(&self, hour: u32, note: &str) {
        self.entries.borrow_mut().push(Entry { hour, note: note.to_string() });
    }

    fn last(&self) -> Option<Entry> {
        self.reads.set(self.reads.get() + 1);
        self.entries.borrow().last().cloned()
    }

    fn count(&self) -> usize {
        self.reads.set(self.reads.get() + 1);
        self.entries.borrow().len()
    }
}

struct Watch {
    name: &'static str,
    log: Rc<Log>,
}

impl Watch {
    fn report(&self, hour: u32, note: &str) {
        self.log.write(hour, &format!("{}: {}", self.name, note));
    }
}

fn main() {
    let log = Rc::new(Log::new("deck log"));
    let first = Watch { name: "first", log: Rc::clone(&log) };
    let middle = Watch { name: "middle", log: Rc::clone(&log) };
    first.report(20, "all quiet");
    middle.report(0, "wind backing");
    first.report(22, "light on the port bow");
    println!("{} entries in the {}", log.count(), log.title);
    println!("{:?}", log.last());
    println!("{} readings, {} holders", log.reads.get(), Rc::strong_count(&log));

    // changed in place, through a borrow
    {
        let mut entries = log.entries.borrow_mut();
        entries[0].hour = 21;
        entries.retain(|entry| entry.hour != 0);
        entries.push(Entry { hour: 23, note: String::from("relieved") });
    }
    for entry in log.entries.borrow().iter() {
        println!("  {:02}00 {}", entry.hour, entry.note);
    }
    let hours: Vec<u32> = log.entries.borrow().iter().map(|entry| entry.hour).collect();
    println!("{:?}", hours);
    println!("{:?}", log);

    // a RefCell on its own
    let cell = RefCell::new(vec![3, 1, 2]);
    cell.borrow_mut().sort();
    println!("{:?} {}", cell.borrow(), cell.borrow().len());
    let old = cell.replace(vec![9]);
    println!("{:?} then {:?}", old, cell);
    let taken = cell.take();
    println!("{:?} then {:?}", taken, cell.borrow());
    *cell.borrow_mut() = vec![4, 5];
    let other = RefCell::new(vec![6]);
    cell.swap(&other);
    println!("{:?} {:?}", cell, other);
    println!("{:?}", cell.into_inner());

    let mut owned = RefCell::new(String::from("sound"));
    owned.get_mut().push_str("ings");
    println!("{}", owned.borrow());
    let total = RefCell::new(10);
    *total.borrow_mut() += 5;
    {
        let mut n = total.borrow_mut();
        *n *= 2;
    }
    println!("{} {:?}", total.borrow(), total);

    // a Cell: in and out by value
    let depth = Cell::new(7);
    depth.set(depth.get() + 1);
    let before = depth.replace(12);
    println!("{} {} {:?}", before, depth.get(), depth);
    let spare = Cell::new(3);
    depth.swap(&spare);
    println!("{} {} {}", depth.get(), spare.get(), spare.take());
    println!("{} {}", spare.get(), depth.into_inner());
    let flag = Cell::new(false);
    flag.set(!flag.get());
    println!("{}", flag.get());
    let mut plain = Cell::new(1.5);
    *plain.get_mut() += 1.0;
    println!("{}", plain.get());

    // shared, and changed by whoever holds it
    let shared = Rc::new(RefCell::new(HashMap::new()));
    let writer = Rc::clone(&shared);
    writer.borrow_mut().insert("fathoms", 12);
    shared.borrow_mut().insert("cables", 3);
    *shared.borrow_mut().get_mut("fathoms").unwrap() += 1;
    let mut keys: Vec<&str> = shared.borrow().keys().copied().collect();
    keys.sort();
    println!("{:?} {:?} {}", keys, shared.borrow().get("fathoms"), Rc::strong_count(&shared));

    // equal when what they hold is equal; the same when they are one
    let a = Rc::new(RefCell::new(Entry { hour: 4, note: String::from("dawn") }));
    let b = Rc::new(RefCell::new(Entry { hour: 4, note: String::from("dawn") }));
    let c = Rc::clone(&a);
    println!("{} {} {}", a == b, Rc::ptr_eq(&a, &b), Rc::ptr_eq(&a, &c));
    c.borrow_mut().hour = 5;
    println!("{} {} {}", a == b, a.borrow().hour, b.borrow().hour);
    let small = Rc::new(3);
    let large = Rc::new(8);
    println!("{} {} {:?}", small < large, *small + *large, small.max(large));

    // the one that loses is dropped there and then, the one that wins is moved
    let keep = Rc::new(1);
    {
        let low = Rc::clone(&keep);
        let high = Rc::new(2);
        let top = low.max(high);
        println!("{} {}", top, Rc::strong_count(&keep));
        let again = Rc::clone(&keep);
        let least = again.min(top);
        println!("{} {}", least, Rc::strong_count(&keep));
    }
    println!("{}", Rc::strong_count(&keep));
    let other = Rc::new(0);
    {
        let high = Rc::clone(&keep);
        let low = Rc::clone(&other);
        let top = high.max(low);
        println!("{} {} {}", top, Rc::strong_count(&keep), Rc::strong_count(&other));
        let least = Rc::clone(&keep).min(Rc::clone(&other));
        println!("{} {} {}", least, Rc::strong_count(&keep), Rc::strong_count(&other));
        // of two that are equal, the larger is the second and the smaller the first
        let twin = Rc::new(1);
        let later = Rc::clone(&keep).max(Rc::clone(&twin));
        println!("{} {} {}", Rc::ptr_eq(&later, &twin), Rc::strong_count(&keep), Rc::strong_count(&twin));
        let sooner = Rc::clone(&keep).min(Rc::clone(&twin));
        println!("{} {} {}", Rc::ptr_eq(&sooner, &keep), Rc::strong_count(&keep), Rc::strong_count(&twin));
    }
    println!("{} {}", Rc::strong_count(&keep), Rc::strong_count(&other));

    // a copy of a cell is a cell of its own
    let original = RefCell::new(vec![1, 2]);
    let copy = original.clone();
    copy.borrow_mut().push(3);
    println!("{:?} {:?} {}", original, copy, original == copy);
    let low = RefCell::new(2);
    let high = RefCell::new(5);
    println!("{} {} {:?}", low < high, low >= high, low.partial_cmp(&high));
    let lamp = Cell::new(4);
    let other = lamp.clone();
    other.set(9);
    println!("{} {} {}", lamp.get(), other.get(), lamp == other);
    let mut cells = vec![Cell::new(3), Cell::new(1), Cell::new(2)];
    cells.sort();
    println!("{:?}", cells);
}
