// A hook is told of every panic, that of `main` included. And a lock that a
// destructor takes, as a panic has the thread on its way out, is not poisoned
// by that: the one that the thread had before is.

use std::panic::{catch_unwind, set_hook, AssertUnwindSafe};
use std::sync::{Arc, Mutex, RwLock};
use std::thread;

struct Logbook {
    entries: Arc<Mutex<Vec<&'static str>>>,
    pages: Arc<RwLock<u32>>,
}

impl Drop for Logbook {
    fn drop(&mut self) {
        for entry in ["struck", "signed"] {
            self.entries.lock().unwrap().push(entry);
            *self.pages.write().unwrap() += 1;
        }
        println!("closed, panicking: {}", thread::panicking());
    }
}

struct Nested<'a>(&'a Mutex<u8>);

impl Drop for Nested<'_> {
    fn drop(&mut self) {
        let inner = catch_unwind(AssertUnwindSafe(|| {
            let _held = self.0.lock().unwrap();
            panic!("inside a destructor");
        }));
        println!("caught {} {}", inner.is_err(), self.0.is_poisoned());
    }
}

fn main() {
    set_hook(Box::new(|info| {
        let text = match info.payload().downcast_ref::<String>() {
            Some(text) => text.as_str(),
            None => info.payload().downcast_ref::<&str>().unwrap(),
        };
        println!(
            "[{}] {text}",
            thread::current().name().unwrap_or("a thread")
        );
    }));
    let entries = Arc::new(Mutex::new(vec![]));
    let pages = Arc::new(RwLock::new(0));
    let book = Logbook {
        entries: entries.clone(),
        pages: pages.clone(),
    };
    let ended = thread::spawn(move || {
        let _book = book;
        panic!("aground");
    });
    println!("{} {:?} {:?}", ended.join().is_err(), entries, pages);

    let held = entries.clone();
    let ended = thread::spawn(move || {
        let _held = held.lock().unwrap();
        panic!("with the lock");
    });
    println!("{} {}", ended.join().is_err(), entries.is_poisoned());

    let lock = Mutex::new(1);
    let outer = catch_unwind(AssertUnwindSafe(|| {
        let _nested = Nested(&lock);
        panic!("outside");
    }));
    println!("caught {} {}", outer.is_err(), lock.is_poisoned());

    let _book = Logbook {
        entries: Arc::default(),
        pages,
    };
    let depths = [4, 2];
    println!("{}", depths[entries.is_poisoned() as usize + 1]);
}
