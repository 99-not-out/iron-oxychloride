// A thread that the program started runs out of stack. That is no panic:
// nobody who joins the thread is told, for the whole program ends there and
// then, by aborting, whatever the other threads were doing.

use std::sync::mpsc;
use std::thread;

struct Flag(u32);

impl Drop for Flag {
    fn drop(&mut self) {
        println!("flag {} is struck", self.0);
    }
}

fn dive(depth: u64, flag: &Flag) -> u64 {
    if depth == u64::MAX {
        u64::from(flag.0)
    } else {
        dive(depth + 1, flag) + 1
    }
}

fn main() {
    // (a thread that panics is said to have, and the program goes on)
    let first = thread::spawn(|| -> u32 { panic!("the line parted") });
    println!("the first diver came back: {}", first.join().is_ok());

    let (ready, go) = mpsc::channel::<()>();
    let _ashore = Flag(1);
    let diver = thread::Builder::new()
        .name(String::from("diver"))
        .spawn(move || {
            let flag = Flag(2);
            go.recv().unwrap();
            dive(0, &flag)
        })
        .unwrap();
    println!("the diver goes down");
    ready.send(()).unwrap();
    match diver.join() {
        Ok(depth) => println!("the diver came back from {}", depth),
        Err(_) => println!("the diver did not come back"),
    }
    println!("all hands ashore");
}
