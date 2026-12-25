// A program is over when its `main` is. Threads that are still at it are not
// waited for, what they hold is not dropped, and what `main` printed last
// comes out though the line was never finished.

use std::sync::mpsc;
use std::thread;
use std::time::Duration;

// A lamp, and the room that it is in.
struct Lamp(&'static str);

impl Drop for Lamp {
    fn drop(&mut self) {
        println!("the lamp in the {} is put out", self.0);
    }
}

fn main() {
    // one sleeps on
    thread::spawn(|| {
        let lit = Lamp("attic");
        thread::sleep(Duration::from_secs(600));
        println!("morning in the {}", lit.0);
    });
    // one waits to be woken, and nobody will
    thread::spawn(|| {
        let _lit = Lamp("cellar");
        loop {
            thread::park();
        }
    });
    // one waits for a word that only it could send
    let (word, heard) = mpsc::channel::<u8>();
    thread::spawn(move || {
        let _lit = Lamp("study");
        let _mine = word;
        heard.recv()
    });
    // and one never stops
    thread::spawn(|| {
        let _lit = Lamp("pantry");
        loop {
            thread::yield_now();
        }
    });

    let hall = Lamp("hall");
    thread::sleep(Duration::from_millis(40));
    drop(hall);
    print!("the house is shut up for the night");
}
