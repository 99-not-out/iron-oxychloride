// std::panic::catch_unwind: a panic inside the closure stops there. What it held is dropped,
// the message is still said on standard error, and the caller gets an Err.

use std::panic::{self, catch_unwind, AssertUnwindSafe};
use std::sync::{Arc, Mutex};

struct Noisy(&'static str);

impl Drop for Noisy {
    fn drop(&mut self) {
        println!("dropped {}", self.0);
    }
}

fn risky(n: i32) -> i32 {
    let _held = Noisy("inside");
    if n > 2 {
        panic!("{} is too many", n);
    }
    n * 10
}

fn main() {
    let fine = catch_unwind(|| risky(1));
    println!("{:?}", fine);
    let bad = panic::catch_unwind(|| risky(5));
    println!("{} {} {:?}", bad.is_err(), bad.is_ok(), bad);

    // what the language itself panics with is caught as well
    let items = vec![1, 2, 3];
    let far = std::panic::catch_unwind(|| items[7]);
    println!("{}", far.is_err());
    let zero = items.len() - 3;
    println!("{:?}", catch_unwind(|| 10 / zero).is_err());
    let nothing: Option<u8> = None;
    println!("{:?}", catch_unwind(|| nothing.unwrap()).map(|n| n + 1).is_err());
    println!("{:?}", catch_unwind(|| items.iter().sum::<i32>()).unwrap_or(-1));

    // a closure that changes what it borrowed has to be vouched for
    let mut count = 0;
    let counted = catch_unwind(AssertUnwindSafe(|| {
        count += 1;
        if count > 0 {
            panic!("counted to {}", count);
        }
        count
    }));
    println!("{} {}", counted.is_err(), count);

    // one inside another: the inner one's panic goes no further than the inner one
    let outer = catch_unwind(|| {
        let inner = catch_unwind(|| risky(9));
        println!("inner {}", inner.is_err());
        risky(2)
    });
    println!("{:?} {}", outer, std::thread::panicking());

    // what was moved into the closure goes with it
    let kept = Noisy("moved");
    let gone = catch_unwind(move || {
        let mine = kept;
        if mine.0.len() == 5 {
            panic!("with {}", mine.0);
        }
        1
    });
    println!("{}", gone.is_err());

    // a lock held when the panic came is poisoned, and one taken afterwards is not
    let shared = Arc::new(Mutex::new(0));
    let theirs = Arc::clone(&shared);
    let locked = catch_unwind(move || {
        let mut guard = theirs.lock().unwrap();
        *guard += 1;
        panic!("while locked");
    });
    println!("{} {}", locked.is_err(), shared.is_poisoned());
    let calm = Mutex::new(5);
    println!("{:?} {}", calm.lock().map(|n| *n + 1).ok(), calm.is_poisoned());

    match catch_unwind(|| risky(3)) {
        Ok(n) => println!("made {}", n),
        Err(_) => println!("caught"),
    }
    println!("end");
}
