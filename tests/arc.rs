// An Arc: one value with several owners, who may be in different threads.

use std::sync::{Arc, Weak};
use std::thread;

#[derive(Debug)]
struct Ledger {
    name: String,
    entries: Vec<i64>,
}

impl Ledger {
    fn balance(&self) -> i64 {
        self.entries.iter().sum()
    }
}

impl Drop for Ledger {
    fn drop(&mut self) {
        println!("the {} ledger is closed", self.name);
    }
}

// What one clerk makes of a ledger that the others have as well.
fn audit(ledger: Arc<Ledger>, clerk: usize) -> String {
    format!("clerk {clerk} finds {} in {}", ledger.balance(), ledger.name)
}

fn longest(names: &Arc<Vec<String>>) -> usize {
    names.iter().map(|name| name.len()).max().unwrap_or(0)
}

struct Branch {
    town: &'static str,
    books: Arc<Ledger>,
    head_office: Weak<Ledger>,
}

fn main() {
    let ledger = Arc::new(Ledger { name: String::from("harbour"), entries: vec![120, -45, 300] });
    println!("owners at first: {}", Arc::strong_count(&ledger));

    // an owner for each thread
    let mut clerks = Vec::new();
    for clerk in 1..=3 {
        let ledger = Arc::clone(&ledger);
        clerks.push(thread::spawn(move || audit(ledger, clerk)));
    }
    for clerk in clerks {
        println!("{}", clerk.join().unwrap());
    }
    println!("owners once the clerks are done: {}", Arc::strong_count(&ledger));

    // it is the value that is asked, and shown, and compared
    println!("{} entries, the first {}", ledger.entries.len(), ledger.entries[0]);
    println!("{:?}", ledger);
    let seven = Arc::new(7);
    let another = Arc::new(7);
    println!("{} {} {}", *seven + 1, seven == another, Arc::ptr_eq(&seven, &another));
    let same = seven.clone();
    println!("{} {}", Arc::ptr_eq(&seven, &same), Arc::strong_count(&same));
    let names = Arc::new(vec![String::from("quay"), String::from("breakwater")]);
    println!("the longest name has {} letters, and the second is {}", longest(&names), names[1]);

    // the last owner takes the value with it, wherever it is
    let reader = Arc::clone(&ledger);
    let last = thread::spawn(move || {
        println!("a reader sees {} entries", reader.entries.len());
    });
    last.join().unwrap();
    println!("owners after the reader: {}", Arc::strong_count(&ledger));
    let last = thread::spawn(move || {
        println!("the last reader sees {}", ledger.balance());
    });
    last.join().unwrap();
    println!("nobody has the harbour ledger now");

    // the only owner can have the value back, or change it
    let alone = Arc::new(String::from("ebb"));
    let shared = Arc::clone(&alone);
    match Arc::try_unwrap(alone) {
        Ok(text) => println!("unwrapped {text}"),
        Err(still) => println!("still shared: {still} ({})", Arc::strong_count(&still)),
    }
    match Arc::try_unwrap(shared) {
        Ok(text) => println!("unwrapped {text}"),
        Err(still) => println!("still shared: {still}"),
    }
    let mut tide = Arc::new(vec![1, 2]);
    if let Some(levels) = Arc::get_mut(&mut tide) {
        levels.push(3);
    }
    let earlier = Arc::clone(&tide);
    let alone_still = Arc::get_mut(&mut tide).is_some();
    println!("changed in place: {:?}; and alone still? {}", tide, alone_still);
    Arc::make_mut(&mut tide).push(4);
    println!("a copy was changed: {:?} {:?}", earlier, tide);
    println!("into_inner: {:?} {:?}", Arc::into_inner(earlier), Arc::into_inner(tide));

    // a Weak does not keep the value
    let books = Arc::new(Ledger { name: String::from("branch"), entries: vec![5] });
    let head = Arc::new(Ledger { name: String::from("head office"), entries: vec![50, 50] });
    let branch = Branch { town: "Wick", books: Arc::clone(&books), head_office: Arc::downgrade(&head) };
    println!("{} owners and {} watching", Arc::strong_count(&head), Arc::weak_count(&head));
    match branch.head_office.upgrade() {
        Some(office) => println!("{} reports to {} ({})", branch.town, office.name, office.balance()),
        None => println!("{} reports to nobody", branch.town),
    }
    // (what it gives back is an Arc like any other: it can go to a thread)
    let lent: Arc<Ledger> = branch.head_office.upgrade().unwrap();
    let inspector = thread::spawn(move || audit(lent, 9));
    println!("{}", inspector.join().unwrap());
    let watcher = thread::spawn(move || {
        let found = branch.head_office.upgrade().map(|office| office.balance());
        println!("from another thread: {:?}, and the branch has {}", found, branch.books.balance());
        branch.head_office
    });
    let watching = watcher.join().unwrap();
    drop(head);
    println!("the head office is gone: {}", watching.upgrade().is_none());
    println!("the branch ledger has {} owner", Arc::strong_count(&books));
}
