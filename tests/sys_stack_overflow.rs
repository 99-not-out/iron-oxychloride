// Calls that never come back: the main thread runs out of stack. The program
// ends there and then, by aborting. Nothing is unwound, so nothing is dropped,
// and a line that was not finished is never printed.

use std::thread;

struct Buoy(&'static str);

impl Drop for Buoy {
    fn drop(&mut self) {
        println!("the {} buoy is taken in", self.0);
    }
}

fn sink(depth: u64, buoy: &Buoy) -> u64 {
    if depth == u64::MAX {
        buoy.0.len() as u64
    } else {
        sink(depth + 1, buoy) + 1
    }
}

fn main() {
    // (a thread that panics is said to have, and the program goes on)
    let lookout = thread::spawn(|| -> u32 { panic!("fog on the water") });
    println!("the lookout came back: {}", lookout.join().is_ok());

    let near = Buoy("near");
    {
        let _far = Buoy("far");
    }
    println!("sounding");
    print!("the bottom is at ");
    let depth = sink(0, &near);
    println!("{} fathoms", depth);
}
