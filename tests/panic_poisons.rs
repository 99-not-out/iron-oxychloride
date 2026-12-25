// A thread that is on its way out with a panic says so, and leaves what it
// had locked poisoned: the main thread as much as any other.

use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread;

struct Flare(&'static str);

impl Drop for Flare {
    fn drop(&mut self) {
        println!("{} flare: panicking is {}", self.0, thread::panicking());
    }
}

struct Sounding(Arc<Mutex<u32>>);

impl Drop for Sounding {
    fn drop(&mut self) {
        println!("the lead is poisoned: {}", self.0.is_poisoned());
    }
}

fn main() {
    {
        let _calm = Flare("white");
    }
    let depth = Arc::new(Mutex::new(4));
    let tally = Mutex::new(0u32);
    let _alarm = Flare("red");
    let _sounding = Sounding(Arc::clone(&depth));
    println!("the lead is poisoned: {}", depth.is_poisoned());

    let (cast_off, wait) = mpsc::channel::<()>();
    thread::scope(|s| {
        let tally = &tally;
        s.spawn(move || {
            // not before the main thread has let go of the line
            wait.recv().ok();
            match tally.lock() {
                Ok(count) => println!("the tally is sound at {}", *count),
                Err(spoiled) => println!("the tally was left at {}", **spoiled.get_ref()),
            }
        });
        let mut count = tally.lock().unwrap();
        *count += 1;
        let _cast_off = cast_off;
        let mut fathoms = depth.lock().unwrap();
        *fathoms += 1;
        panic!("the lead line parted");
    });
    println!("nobody gets this far");
}
