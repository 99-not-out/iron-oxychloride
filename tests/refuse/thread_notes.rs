// What is said of a thread that is given what it may not have: where it was
// given it, and why that will not do. (The words are rustc's; see the .said
// file.)

use std::cell::RefCell;
use std::rc::Rc;
use std::thread;

static LAMP_HOURS: RefCell<u32> = RefCell::new(0);

fn borrowed_by_the_thread() {
    let mut flashes = 0;
    let keeper = thread::spawn(|| flashes += 1);
    keeper.join().unwrap();
    println!("{flashes}");
}

fn a_reference_goes_with_it() {
    let fog = vec![String::from("thick")];
    let worst = &fog[0];
    thread::spawn(move || println!("{worst}"));
}

fn started_in_a_closure() {
    let ships = vec![4, 2];
    let count = || {
        thread::spawn(|| println!("{}", ships.len()));
    };
    count();
}

fn started_in_a_closure_that_owns_it() {
    let oil = String::from("colza");
    let trim = move || {
        thread::spawn(|| println!("{oil}"));
    };
    trim();
}

fn not_to_be_sent() {
    let wick = Rc::new(3u8);
    thread::spawn(move || println!("{wick}"));
}

fn not_to_be_shared() {
    let lens = RefCell::new(1u8);
    thread::scope(|s| {
        s.spawn(|| *lens.borrow_mut() += 1);
    });
}

fn not_to_be_handed_back() {
    let relief = thread::spawn(|| Rc::new(String::from("dawn")));
    drop(relief);
}

fn main() {
    borrowed_by_the_thread();
    a_reference_goes_with_it();
    started_in_a_closure();
    started_in_a_closure_that_owns_it();
    not_to_be_sent();
    not_to_be_shared();
    not_to_be_handed_back();
    println!("{}", LAMP_HOURS.borrow());
}
