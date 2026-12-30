// `deref` and `deref_mut` of a guard: what the guard has borrowed, or locked,
// to be looked at and to be changed.
use std::cell::RefCell;
use std::ops::{Deref, DerefMut};
use std::sync::{Arc, Mutex};

fn main() {
    let depth = RefCell::new(4);
    *depth.borrow_mut().deref_mut() += 1;
    let mut guard = depth.borrow_mut();
    *guard.deref_mut() += 1;
    *DerefMut::deref_mut(&mut guard) += 1;
    println!("{}", guard.deref());
    drop(guard);

    let crew = Arc::new(Mutex::new(vec!["Mags"]));
    crew.lock().unwrap().deref_mut().push("Tam");
    let mut guard = crew.lock().unwrap();
    guard.deref_mut().push("Bo");
    DerefMut::deref_mut(&mut guard).push("Wyn");
    println!("{:?} {}", guard.deref(), depth.borrow());
}
