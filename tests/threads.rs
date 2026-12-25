// Threads that are started and waited for: what each hands back, what it
// took with it, and what becomes of one that panics.

use std::thread;
use std::time::Duration;

struct Kiln {
    name: String,
}

impl Drop for Kiln {
    fn drop(&mut self) {
        println!("the {} kiln goes cold", self.name);
    }
}

// What comes out of a firing: each pot that went in, glazed.
fn fired(pots: Vec<u32>) -> Vec<u32> {
    pots.into_iter().map(|pot| pot * 10 + 1).collect()
}

fn stoke() -> u32 {
    println!("the stoker is at work");
    40 + 2
}

fn main() {
    // one is started, and waited for
    let helper = thread::spawn(|| {
        println!("the helper wedges the clay");
        7
    });
    let wedged = helper.join().unwrap();
    println!("wedged {wedged} times");

    // what a `move` closure took goes with it
    let clay = vec![3, 1, 4];
    let potter = thread::spawn(move || {
        let total: u32 = clay.iter().sum();
        (clay.len(), total)
    });
    let (lumps, weight) = potter.join().unwrap();
    println!("{lumps} lumps, {weight} in all");

    // several at once, joined in the order they were started
    let mut kilns = Vec::new();
    for shelf in 0..4u32 {
        kilns.push(thread::spawn(move || fired(vec![shelf, shelf + 1])));
    }
    for (n, kiln) in kilns.into_iter().enumerate() {
        println!("kiln {n}: {:?}", kiln.join().unwrap());
    }

    // a function will do as well as a closure, and so will a closure that was kept
    let stoker = thread::spawn(stoke);
    println!("stoked to {}", stoker.join().unwrap());
    let glaze = String::from("celadon");
    let dip = move || format!("dipped in {glaze}");
    let dipper = thread::spawn(dip);
    println!("{}", dipper.join().unwrap());

    // one that hands nothing back
    let sweeper = thread::spawn(|| println!("the sweeper sweeps"));
    let nothing: () = sweeper.join().unwrap();
    println!("swept: {nothing:?}");

    // what a thread owns is dropped when the thread is done, before it is joined
    let old = Kiln { name: String::from("old") };
    let last = thread::spawn(move || {
        println!("firing the {} kiln a last time", old.name);
    });
    last.join().unwrap();
    println!("the last firing is over");

    // ... unless it hands it back
    let new = Kiln { name: String::from("new") };
    let first = thread::spawn(move || {
        println!("firing the {} kiln for the first time", new.name);
        new
    });
    let kept = first.join().unwrap();
    println!("the {} kiln is still warm", kept.name);

    // a thread may start another
    let outer = thread::spawn(|| {
        let inner = thread::spawn(|| 6 * 7);
        inner.join().unwrap() + 1
    });
    println!("from the inner, by the outer: {}", outer.join().unwrap());

    // a thread that panics takes nobody with it: whoever joins it is told
    let clumsy = thread::spawn(|| {
        let pots: Vec<u32> = Vec::new();
        if pots.is_empty() {
            panic!("the shelf gave way");
        }
        pots.len()
    });
    match clumsy.join() {
        Ok(n) => println!("{n} pots survived"),
        Err(_) => println!("the clumsy one was not heard from again"),
    }
    let careful = thread::spawn(|| 3);
    println!("the careful one: {:?}", careful.join().is_ok());

    // is it done yet?
    let quick = thread::spawn(|| 1);
    while !quick.is_finished() {
        thread::sleep(Duration::from_millis(1));
    }
    println!("quick is finished: {}", quick.is_finished());
    println!("and made {}", quick.join().unwrap());

    // who is who
    let me = thread::current();
    println!("this is {:?}", me.name());
    let other = thread::spawn(|| thread::current().name().map(|name| name.to_string()));
    println!("that was {:?}", other.join().unwrap());
    let named = thread::Builder::new()
        .name(String::from("glazer"))
        .spawn(|| thread::current().name().map(|name| name.to_uppercase()))
        .unwrap();
    println!("the handle says {:?}", named.thread().name());
    println!("and the thread itself {:?}", named.join().unwrap());
    let here = thread::current().id();
    let there = thread::spawn(|| thread::current().id()).join().unwrap();
    println!("the same thread: {} {}", here == thread::current().id(), here == there);

    thread::yield_now();
    println!("the pottery closes");
}
