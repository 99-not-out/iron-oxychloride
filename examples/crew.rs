// crew.rs -- threads: a Rust thread is a Lisp thread.
//
// `thread::spawn` starts a thread of the Lisp's own, under the name it was
// given, and a Rust function can be called from any Lisp thread. What the
// threads share is behind an `Arc`, a `Mutex` or an atomic, and what they
// tell each other goes down a channel. A panic ends the thread it is in and
// no other.
//
// In Emacs (bin/clrust-emacs), compile with C-c C-k and run main with
// C-c C-r. Then from the Lisp REPL (C-c C-z):
//   (defvar *watch* (watch.keep "night watch"))
//   M-x slime-list-threads                  ; there it is, by name
//   (watch.report *watch* "a light to the north")
//   (watch.stand-down *watch*)              ; => 1, and the thread is done
//   (sb-thread:join-thread                  ; Rust, in a thread that Lisp made
//    (sb-thread:make-thread (lambda () (unload (vector "tea" "tin") 2))))

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

/// Every crate that any crane has lifted, since the program started.
static LIFTED: AtomicUsize = AtomicUsize::new(0);

// ------------------------------------------- threads that share their work

/// Unload `hold` with `cranes` cranes at once. => what is on the quay, in
/// order of name, and how many crates each crane says it lifted.
fn unload(hold: &[&str], cranes: usize) -> (Vec<String>, Vec<usize>) {
    let hold: Vec<String> = hold.iter().map(|cargo| cargo.to_string()).collect();
    let hold = Arc::new(Mutex::new(hold));
    let quay = Arc::new(Mutex::new(Vec::new()));
    let mut crew = Vec::new();

    let (radio, harbour_master) = mpsc::channel();
    for n in 0..cranes {
        let hold = Arc::clone(&hold);
        let quay = Arc::clone(&quay);
        let radio = radio.clone();
        let crane = thread::Builder::new().name(format!("crane {n}"));
        let started = crane.spawn(move || {
            let mut lifts = 0;
            loop {
                // the hold is locked for as long as it takes to pick a crate
                let next = hold.lock().unwrap().pop();
                let Some(load) = next else { break };
                quay.lock().unwrap().push(load);
                LIFTED.fetch_add(1, Ordering::Relaxed);
                lifts += 1;
            }
            radio.send((n, lifts)).unwrap();
        });
        crew.push(started.unwrap());
    }
    // The harbour master hears from each crane once, and then from nobody:
    // the loop below ends when the last sender has gone, and this is one.
    drop(radio);

    let mut lifts = vec![0; cranes];
    for (n, count) in harbour_master {
        lifts[n] = count;
    }
    for crane in crew {
        crane.join().unwrap();
    }
    let mut stacked = quay.lock().unwrap().clone();
    stacked.sort();
    (stacked, lifts)
}

// ------------------------------------------------- threads that borrow

/// The weight of the heaviest crate in the manifest. Each half is searched
/// by a thread of its own, and both only borrow it: a scope waits for the
/// threads that it started, so they may.
fn heaviest(manifest: &[(&str, u32)]) -> u32 {
    let (fore, aft) = manifest.split_at(manifest.len() / 2);
    thread::scope(|s| {
        let fore = s.spawn(|| fore.iter().map(|(_, weight)| *weight).max());
        let aft = s.spawn(|| aft.iter().map(|(_, weight)| *weight).max());
        let fore = fore.join().unwrap().unwrap_or(0);
        let aft = aft.join().unwrap().unwrap_or(0);
        fore.max(aft)
    })
}

// ------------------------------------------- a thread that waits to be told

/// Somebody who listens until told to stand down.
struct Watch {
    calls: Sender<String>,
    keeper: JoinHandle<usize>,
}

impl Watch {
    /// Start a watch: a thread called `name`, which counts what it is told.
    fn keep(name: &str) -> Watch {
        let (calls, heard) = mpsc::channel::<String>();
        let keeper = thread::Builder::new()
            .name(name.to_string())
            .spawn(move || heard.iter().count())
            .unwrap();
        Watch { calls, keeper }
    }

    fn report(&self, sighting: &str) {
        self.calls.send(sighting.to_string()).unwrap();
    }

    /// End the watch. => how many reports it heard.
    fn stand_down(self) -> usize {
        drop(self.calls);
        self.keeper.join().unwrap()
    }
}

// ------------------------------------------------- a thread that fails

/// A crane that drops its load. The panic ends that thread and no other:
/// whoever joins it is told.
fn dropped_load() -> Result<u32, String> {
    let crane = thread::spawn(|| -> u32 { panic!("the sling gave way") });
    crane.join().map_err(|_| String::from("a crane is out of action"))
}

fn main() {
    let hold = ["tea", "tin", "timber", "tar", "twine", "tallow", "teak"];
    let (stacked, lifts) = unload(&hold, 3);
    println!("on the quay: {}", stacked.join(", "));
    println!(
        "{} lifts by {} cranes, {} in all",
        lifts.iter().sum::<usize>(),
        lifts.len(),
        LIFTED.load(Ordering::Relaxed)
    );

    let manifest = [("tea", 40), ("tin", 310), ("timber", 925), ("tar", 180), ("teak", 760)];
    println!("the heaviest crate weighs {}", heaviest(&manifest));

    let watch = Watch::keep("night watch");
    watch.report("a light to the north");
    watch.report("the tide has turned");
    println!("the watch heard {} reports", watch.stand_down());

    match dropped_load() {
        Ok(weight) => println!("landed {weight}"),
        Err(why) => println!("{why}"),
    }
    println!("and this is {:?}", thread::current().name());
}
