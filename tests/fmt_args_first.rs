// Every argument of a formatting macro is worked out before any of them is
// made into text: what an argument does to something that stands earlier in
// the list shows in what is printed of it.

use std::cell::{Cell, RefCell};
use std::fmt;
use std::fmt::Write;
use std::rc::Rc;

fn note(log: &RefCell<Vec<&'static str>>, what: &'static str) -> usize {
    log.borrow_mut().push(what);
    log.borrow().len()
}

fn bump(counter: &Cell<u32>) -> u32 {
    counter.set(counter.get() + 1);
    counter.get()
}

// a gauge shows whatever its needle stands at when it is looked at
struct Gauge<'a> {
    name: &'static str,
    needle: &'a Cell<u32>,
}

impl fmt::Display for Gauge<'_> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{} at {}", self.name, self.needle.get())
    }
}

#[derive(Debug)]
struct Ledger {
    owner: &'static str,
    lines: RefCell<Vec<u32>>,
}

impl Ledger {
    fn enter(&self, amount: u32) -> u32 {
        self.lines.borrow_mut().push(amount);
        self.lines.borrow().iter().sum()
    }
}

fn shared_push(shelf: &Rc<RefCell<Vec<char>>>, c: char) -> char {
    shelf.borrow_mut().push(c);
    c
}

fn main() {
    // the case as it was met: a log, and a call that adds to it
    let log = RefCell::new(vec!["start"]);
    println!("{:?} has {}", log, note(&log, "first"));
    println!("{:?} has {} and then {}", log, note(&log, "second"), note(&log, "third"));

    // a number that was read is a number: only what is looked at late sees the change
    let counter = Cell::new(0);
    println!("{} {} {}", counter.get(), bump(&counter), counter.get());
    println!("{:?} {} {:?}", counter, bump(&counter), counter);
    println!("{1} {0:?} {1}", counter, bump(&counter));

    // an `impl Display` that reads what a later argument changes
    let needle = Cell::new(10);
    let gauge = Gauge { name: "steam", needle: &needle };
    println!("{} / {}", gauge, bump(&needle));
    println!("{:>14} / {:<4}/ {}", gauge, bump(&needle), gauge);
    println!("{gauge} / {next}", next = bump(&needle));

    // the same through format!, write! and writeln!
    let made = format!("{:?} after {}", log, note(&log, "fourth"));
    println!("{}", made);
    let mut page = String::new();
    write!(page, "{:?}|{}", counter, bump(&counter)).unwrap();
    writeln!(page, "|{} / {}", gauge, bump(&needle)).unwrap();
    print!("{}", page);

    // a struct that holds what changes, a tuple of both, and an Rc to it
    let ledger = Ledger { owner: "Ines", lines: RefCell::new(Vec::new()) };
    println!("{:?} comes to {}", ledger, ledger.enter(40));
    println!("{:?} comes to {}", (&ledger.lines, ledger.owner), ledger.enter(2));
    let shelf = Rc::new(RefCell::new(vec!['a']));
    println!("{:?} then {}", shelf, shared_push(&shelf, 'b'));
    println!("{:?} then {}", Rc::clone(&shelf), shared_push(&shelf, 'c'));
    let held = shelf.borrow().len();
    println!("{} then {}, of {:?}", held, shared_push(&shelf, 'd'), shelf.borrow().len());

    // a width that an argument gives, worked out where it is written
    let width = Cell::new(3);
    println!("[{:>w$}] [{:>5}]", 7, bump(&width), w = width.get() as usize);
    println!("[{:?}] [{:>w$}]", width, bump(&width), w = width.get() as usize);

    // the message of a panic is made the same way
    let outcome = std::panic::catch_unwind(|| {
        let tally = Cell::new(1);
        if tally.get() > 0 {
            panic!("{:?} and {}", tally, bump(&tally));
        }
    });
    println!("{}", outcome.is_err());
    assert!(counter.get() > 0, "{:?} {}", counter, bump(&counter));
    println!("{:?}", counter);
}
