// A `Once` whose closure panicked is poisoned. Nothing was done, nothing will be, and
// whoever asks it again is told so with a panic; the closure they came with is dropped
// without being called.

use std::panic;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Once, OnceLock};
use std::thread;
use std::time::Duration;

static RIGGING: Once = Once::new();
static BALLAST: Once = Once::new();
static SLOW: Once = Once::new();
static TRIED: AtomicUsize = AtomicUsize::new(0);
static BERTH: OnceLock<String> = OnceLock::new();

struct Crate(&'static str);

impl Crate {
    fn stow(&self) {
        println!("{} is stowed", self.0);
    }
}

impl Drop for Crate {
    fn drop(&mut self) {
        println!("the crate of {} is put down", self.0);
    }
}

fn main() {
    println!("{} {:?}", RIGGING.is_completed(), RIGGING);
    let first = panic::catch_unwind(|| {
        RIGGING.call_once(|| {
            TRIED.fetch_add(1, Ordering::SeqCst);
            panic!("a shroud parted");
        })
    });
    println!("{} {} {}", first.is_err(), RIGGING.is_completed(), TRIED.load(Ordering::SeqCst));

    // the second closure is not called
    let second = panic::catch_unwind(|| {
        RIGGING.call_once(|| {
            TRIED.fetch_add(10, Ordering::SeqCst);
            println!("the rigging is set up after all");
        })
    });
    println!("{} {} {}", second.is_err(), RIGGING.is_completed(), TRIED.load(Ordering::SeqCst));

    // nor is one that another thread brings, which ends with the same panic
    let third = thread::spawn(|| RIGGING.call_once(|| println!("set up by another hand"))).join();
    println!("{} {:?}", third.is_err(), RIGGING);

    // what the closure had is dropped, called or not
    let rope = Crate("rope");
    let fourth = panic::catch_unwind(panic::AssertUnwindSafe(move || {
        RIGGING.call_once(move || rope.stow());
    }));
    println!("{}", fourth.is_err());
    let lead = Crate("lead");
    BALLAST.call_once(move || lead.stow());
    let more = Crate("more lead");
    BALLAST.call_once(move || more.stow());
    println!("{}", BALLAST.is_completed());

    // a thread that was waiting for the closure, when it panicked, is told too
    let slow = thread::spawn(|| {
        SLOW.call_once(|| {
            thread::sleep(Duration::from_millis(80));
            panic!("the tide turned");
        })
    });
    thread::sleep(Duration::from_millis(20));
    let waiting = thread::spawn(|| SLOW.call_once(|| println!("nobody waited for the tide")));
    println!("{} {} {}", slow.join().is_err(), waiting.join().is_err(), SLOW.is_completed());

    // a OnceLock is not poisoned: its closure may panic and the next one be called
    let nowhere = panic::catch_unwind(|| BERTH.get_or_init(|| panic!("no berth is free")).len());
    println!("{} {:?}", nowhere.is_err(), BERTH.get());
    println!("{} {:?}", BERTH.get_or_init(|| String::from("the outer mole")), BERTH.get());
}
