// `for x in collection` takes the collection: each turn takes one thing out of
// it, the loop drops what a `break` leaves, and nothing is dropped twice.

use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::rc::{Rc, Weak};

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Bale(u32);

impl Drop for Bale {
    fn drop(&mut self) {
        println!("  bale {} is gone", self.0);
    }
}

struct Shed {
    racks: BTreeMap<u32, Bale>,
    floor: VecDeque<Bale>,
    sign: Bale,
}

fn racks(from: u32, to: u32) -> BTreeMap<u32, Bale> {
    let mut made = BTreeMap::new();
    for n in from..to {
        made.insert(n, Bale(n));
    }
    made
}

fn queue(from: u32, to: u32) -> VecDeque<Bale> {
    (from..to).map(Bale).collect()
}

// a parameter: what is taken out of it is kept, and goes with what keeps it
fn stacked(row: VecDeque<Bale>) -> Vec<Bale> {
    let mut stack = Vec::new();
    for bale in row {
        stack.push(bale);
    }
    println!("  stacked {}", stack.len());
    stack
}

// left by a `return`: what was not come to goes there
fn first_heavy(racks: BTreeMap<u32, Bale>, limit: u32) -> Option<u32> {
    for (at, bale) in racks {
        if bale.0 >= limit {
            return Some(at);
        }
    }
    None
}

fn shares(of: &Rc<String>, count: u32) -> HashMap<u32, Rc<String>> {
    let mut held = HashMap::new();
    for n in 0..count {
        held.insert(n, Rc::clone(of));
    }
    held
}

fn main() {
    println!("an ordered map, to its end");
    let all = racks(1, 4);
    for (at, bale) in all {
        println!("  {} holds {}", at, bale.0);
    }
    println!("and left early");
    let some = racks(4, 8);
    for (at, bale) in some {
        if at == 5 {
            println!("  stopping at {}", bale.0);
            break;
        }
    }
    println!("a `continue` drops what the turn had");
    for (at, bale) in racks(8, 11) {
        if at == 9 {
            continue;
        }
        println!("  kept {} for a while", bale.0);
    }

    println!("a map and a set with one thing in each");
    let mut one = HashMap::new();
    one.insert("only", Bale(11));
    for (name, bale) in one {
        println!("  {} is {}", name, bale.0);
    }
    let mut lone = HashSet::new();
    lone.insert(Bale(12));
    for bale in lone {
        println!("  {} was in the set", bale.0);
    }

    println!("an ordered set");
    let mut sorted = BTreeSet::new();
    sorted.insert(Bale(15));
    sorted.insert(Bale(13));
    sorted.insert(Bale(14));
    for bale in sorted {
        if bale.0 == 14 {
            break;
        }
        println!("  {} came first", bale.0);
    }

    println!("a queue that a function is given");
    let stack = stacked(queue(16, 19));
    println!("  the last is {}", stack[2].0);
    drop(stack);

    println!("a list and a heap");
    let mut list = LinkedList::new();
    list.push_back(Bale(20));
    list.push_front(Bale(19));
    for bale in list {
        println!("  {} off the list", bale.0);
    }
    let mut heap = BinaryHeap::new();
    heap.push(Bale(21));
    heap.push(Bale(22));
    for bale in heap {
        println!("  {} off the heap", bale.0);
        break;
    }

    println!("the fields of a struct, one after the other");
    let shed = Shed { racks: racks(23, 25), floor: queue(25, 27), sign: Bale(27) };
    for (at, _) in shed.racks {
        println!("  rack {}", at);
    }
    for bale in shed.floor {
        println!("  {} off the floor", bale.0);
        break;
    }
    println!("  the sign is {}", shed.sign.0);

    println!("what a function hands back");
    for (at, bale) in racks(28, 30) {
        println!("  {} holds {}", at, bale.0);
    }
    for _ in queue(30, 32) {
        println!("  one of the queue");
    }
    for bale in queue(32, 35) {
        if bale.0 == 33 {
            break;
        }
    }
    println!("  first heavy: {:?}", first_heavy(racks(35, 39), 36));

    println!("one inside another");
    let mut sheds = BTreeMap::new();
    sheds.insert("north", queue(40, 42));
    sheds.insert("south", queue(42, 45));
    'sheds: for (name, row) in sheds {
        for bale in row {
            if bale.0 == 43 {
                println!("  leaving {} at {}", name, bale.0);
                break 'sheds;
            }
            println!("  {} has {}", name, bale.0);
        }
    }

    println!("shares are counted once");
    let ledger = Rc::new(String::from("ledger"));
    let mut kept = Vec::new();
    for (n, share) in shares(&ledger, 3) {
        if n != 1 {
            kept.push(share);
        }
    }
    println!("  {} owners", Rc::strong_count(&ledger));
    let held = shares(&ledger, 2);
    for (_, share) in held {
        println!("  {} of {}", share.len(), Rc::strong_count(&ledger));
        break;
    }
    println!("  {} owners", Rc::strong_count(&ledger));
    drop(kept);
    println!("  alone again: {}", Rc::try_unwrap(ledger).is_ok());

    println!("and what was moved out of the loop is still there");
    let tally = Rc::new(Bale(50));
    let watcher: Weak<Bale> = Rc::downgrade(&tally);
    let mut line = VecDeque::new();
    line.push_back(tally);
    let mut saved = Vec::new();
    for share in line {
        saved.push(share);
    }
    match watcher.upgrade() {
        Some(bale) => println!("  bale {} is still here", bale.0),
        None => println!("  the bale has gone"),
    }

    println!("an array that is Copy is copied: the loop has its own");
    let mut weights = [3, 5, 8];
    for weight in weights {
        weights[2] = 0;
        println!("  {}", weight);
    }
    println!("  {:?}", weights);
    let marks = [(1, 'a'), (2, 'b')];
    for mut mark in marks {
        mark.0 += 10;
        println!("  {:?}", mark);
    }
    println!("  {:?}", marks);
    println!("the end");
}
