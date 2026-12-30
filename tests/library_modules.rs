// The standard library by its modules: one thing, by each of the paths that
// Rust has for it.

extern crate alloc;

use core::cmp::Ordering::{self, *};
use std::collections;
use std::collections::hash_map::HashMap as Ledger;
use std::collections::{btree_map::BTreeMap, BTreeSet, VecDeque as Queue};
use std::f64;
use std::fmt::{self, Display as Shown};
use std::str;
use std::sync::atomic::{AtomicUsize, Ordering as Order};
use std::{mem, time};

struct Berth {
    ship: alloc::string::String,
    draught: f64,
}

impl Shown for Berth {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} drawing {:.1}", self.ship, self.draught)
    }
}

// (a trait and a type of one name, in two modules of the library)
struct Chalked(std::path::PathBuf);

impl std::fmt::Display for Chalked {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> Result<(), std::fmt::Error> {
        let shown: std::path::Display = self.0.display();
        write!(f, "<{}>", shown)
    }
}

fn deeper(a: &Berth, b: &Berth) -> Ordering {
    match a.draught.partial_cmp(&b.draught) {
        Some(Less) => Less,
        Some(Greater) => core::cmp::Ordering::Greater,
        _ => Equal,
    }
}

mod tally {
    // (a module has the prelude, and nothing of what the crate brought in)
    pub fn of(marks: &[u8]) -> Option<std::collections::BTreeSet<u8>> {
        let mut seen = std::collections::BTreeSet::new();
        for mark in marks {
            seen.insert(*mark);
        }
        if seen.is_empty() { None } else { Some(seen) }
    }

    pub fn longest(words: &[String]) -> usize {
        use std::cmp;
        words.iter().fold(0, |most, word| cmp::max(most, word.len()))
    }
}

fn main() {
    let mut ledger: Ledger<&str, u32> = Ledger::new();
    ledger.insert("pilot", 3);
    let mut tides: collections::BTreeMap<u8, alloc::vec::Vec<u8>> = BTreeMap::new();
    tides.entry(1).or_default().push(4);
    let seen: BTreeSet<u8> = tides.keys().copied().collect();
    let mut waiting: Queue<::std::string::String> = collections::VecDeque::new();
    waiting.push_back(::std::string::String::from("Wren"));
    println!("{:?} {:?} {:?} {:?}", ledger, tides, seen, waiting);

    let mut a = Berth { ship: "Wren".to_string(), draught: 2.5 };
    let mut b = Berth { ship: alloc::string::String::from("Teal"), draught: 4.0 };
    mem::swap(&mut a, &mut b);
    println!("{a}; {b}; {:?} {:?}", deeper(&a, &b), deeper(&b, &b));
    println!("{}", Chalked(std::path::PathBuf::from("log/first")));

    let count = AtomicUsize::new(0);
    count.fetch_add(ledger["pilot"] as usize, Order::SeqCst);
    println!("{}", count.load(std::sync::atomic::Ordering::Relaxed));

    // a module that has the name of a type of the language: what the module
    // has, and then what the type has
    println!("{:.3} {} {}", f64::consts::PI, f64::MAX > 1e300, f64::sqrt(16.0));
    println!("{:?} {}", str::from_utf8(&[104, 105]), str::len("four"));
    println!("{} {} {:?}", std::u32::MAX, core::i8::MIN, std::char::from_u32(0x41));

    let pause = time::Duration::from_millis(1500);
    println!("{:?} {}", pause, core::time::Duration::ZERO.as_secs());
    println!("{:?} {}", tally::of(&[3, 1, 3]), tally::longest(&["oar".to_string(), "thwart".to_string()]));
    let landed: std::result::Result<u8, std::num::ParseIntError> = "7".parse::<u8>();
    println!("{:?} {:?}", landed, std::option::Option::Some(2u8).map(u32::from));
}
