// What is made once is shared as what it holds may be, and lent as any value
// is. Each of these, rustc refuses.

use std::cell::{Cell, OnceCell};
use std::rc::Rc;
use std::sync::{LazyLock, OnceLock};
use std::thread;

// one thread's own cannot be every thread's
static SIGHTINGS: OnceCell<u32> = OnceCell::new();

// nor can one that all may have, if what it holds cannot be shared
static TALLY: LazyLock<Cell<u32>> = LazyLock::new(|| Cell::new(0));
static OBSERVER: OnceLock<Rc<String>> = OnceLock::new();
static RELIEF: LazyLock<Rc<String>> = LazyLock::new(|| Rc::new(String::from("nobody")));

fn lent_then_emptied() {
    let mut slot: OnceLock<String> = OnceLock::new();
    slot.set(String::from("Vega")).ok();
    let held = slot.get();
    let taken = slot.take();
    println!("{held:?} {taken:?}");
}

fn looked_at_then_given_away() {
    let stars = LazyLock::new(|| vec![String::from("Altair")]);
    let first = &stars[0];
    drop(stars);
    println!("{first}");
}

fn borrowed_by_another_thread() {
    let seen: OnceCell<u32> = OnceCell::new();
    thread::scope(|night| {
        night.spawn(|| seen.set(4).ok());
    });
    println!("{:?}", seen.get());
}

fn main() {
    lent_then_emptied();
    looked_at_then_given_away();
    borrowed_by_another_thread();
    println!("{:?} {:?} {:?} {:?}", SIGHTINGS, TALLY, OBSERVER, RELIEF);
}
