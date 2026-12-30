// What a lock, a channel and an atomic number hand back has on loan what the
// signature says: a guard, the lock; and what is taken out of a lock holds
// what the lock did.

use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::mpsc;
use std::sync::{Condvar, Mutex, RwLock};

fn guarded_by_what_goes_first() {
    let held;
    {
        let lock = Mutex::new(1);
        held = lock.lock().unwrap();
    }
    println!("{}", held);
}

fn moved_while_it_is_held() {
    let lock = Mutex::new(1);
    let held = lock.lock().unwrap();
    let other = lock;
    println!("{}", held);
}

fn changed_while_it_is_read() {
    let mut lock = RwLock::new(vec![1]);
    let held = lock.read().unwrap();
    lock.get_mut().unwrap().push(2);
    println!("{:?}", held);
}

fn locked_while_it_is_lent() {
    let mut lock = Mutex::new(1);
    let inside = lock.get_mut().unwrap();
    let held = lock.lock();
    *inside += 1;
}

fn taken_out_of_one() {
    let inside;
    {
        let text = String::from("ebb");
        inside = Mutex::new(&text).into_inner();
    }
    println!("{:?}", inside);
}

fn waited_for() {
    let held;
    {
        let bell = Condvar::new();
        let lock = Mutex::new(1);
        held = bell.wait(lock.lock().unwrap()).unwrap();
    }
    println!("{}", held);
}

fn taken_out_by_a_match() {
    let held;
    {
        let lock = Mutex::new(1);
        held = match lock.lock() {
            Ok(guard) => guard,
            Err(poison) => poison.into_inner(),
        };
    }
    println!("{}", held);
}

fn sent_and_gone() {
    let other = String::from("flood");
    let (tx, _rx) = mpsc::channel();
    {
        let text = String::from("ebb");
        tx.send(&text).unwrap();
    }
    tx.send(&other).unwrap();
}

fn read_while_it_is_lent() {
    let mut count = AtomicU8::new(3);
    let inside = count.get_mut();
    let seen = count.load(Ordering::SeqCst);
    *inside = seen;
}

fn main() {}
