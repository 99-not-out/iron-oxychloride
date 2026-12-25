// What a thread is given is the thread's from then on: the one who gave it
// has it no longer.

use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread;

fn used_after_it_is_moved_in() {
    let cargo = vec![String::from("salt"), String::from("tar")];
    let loader = thread::spawn(move || println!("{} crates", cargo.len()));
    println!("{:?}", cargo);
    loader.join().unwrap();
}

fn sent_and_then_used() {
    let (tx, rx) = mpsc::channel();
    let signal = String::from("all clear");
    tx.send(signal).unwrap();
    println!("sent {signal}");
    println!("{}", rx.recv().unwrap());
}

fn sent_from_a_thread_and_then_used() {
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        let flags = vec!['a', 'b'];
        tx.send(flags).unwrap();
        println!("{}", flags.len());
    });
    println!("{:?}", rx.recv().unwrap());
}

fn a_mutex_for_each_thread() {
    let ledger = Mutex::new(0);
    let mut clerks = Vec::new();
    for _ in 0..3 {
        clerks.push(thread::spawn(move || {
            *ledger.lock().unwrap() += 1;
        }));
    }
    for clerk in clerks {
        clerk.join().unwrap();
    }
}

fn an_arc_that_was_not_cloned() {
    let tally = Arc::new(Mutex::new(Vec::new()));
    let writer = thread::spawn(move || tally.lock().unwrap().push(1u8));
    writer.join().unwrap();
    println!("{:?}", tally.lock().unwrap());
}

fn joined_twice() {
    let diver = thread::spawn(|| 40);
    let depth = diver.join().unwrap();
    let again = diver.join().unwrap();
    println!("{depth} {again}");
}

fn the_sender_went_with_it() {
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || tx.send(1).unwrap());
    tx.send(2).unwrap();
    println!("{}", rx.recv().unwrap());
}

fn the_receiver_went_with_it() {
    let (tx, rx) = mpsc::channel::<u8>();
    let listener = thread::spawn(move || rx.iter().count());
    drop(tx);
    println!("{} {:?}", listener.join().unwrap(), rx.try_recv());
}

// These are all as Rust wants them.

fn a_clone_for_each_thread() {
    let ledger = Arc::new(Mutex::new(0));
    let mut clerks = Vec::new();
    for _ in 0..3 {
        let ledger = Arc::clone(&ledger);
        clerks.push(thread::spawn(move || {
            *ledger.lock().unwrap() += 1;
        }));
    }
    for clerk in clerks {
        clerk.join().unwrap();
    }
    println!("{}", ledger.lock().unwrap());
}

fn what_is_copied_is_still_here() {
    let knots = 7;
    let (tx, rx) = mpsc::channel();
    tx.send(knots).unwrap();
    thread::spawn(move || println!("{knots}")).join().unwrap();
    println!("{knots} {}", rx.recv().unwrap());
}

fn main() {
    used_after_it_is_moved_in();
    sent_and_then_used();
    sent_from_a_thread_and_then_used();
    a_mutex_for_each_thread();
    an_arc_that_was_not_cloned();
    joined_twice();
    the_sender_went_with_it();
    the_receiver_went_with_it();
    a_clone_for_each_thread();
    what_is_copied_is_still_here();
}
