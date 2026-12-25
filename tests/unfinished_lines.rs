// A line that is not finished yet, when another thread prints one. What a
// thread has printed of its line comes first, wherever the other thread could
// tell that it had got so far: as it does when both write to one buffer.

use std::io::{self, Write};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc;
use std::sync::{Barrier, Condvar, Mutex, RwLock};
use std::thread;
use std::time::Duration;

// Wait until `flag` is up, doing nothing that anybody could tell by.
fn until(flag: &AtomicBool) {
    while !flag.load(Ordering::SeqCst) {}
}

fn reaches(count: &AtomicUsize, mark: usize) {
    while count.load(Ordering::SeqCst) != mark {}
}

// The speaker starts a line and lets a listener know, by `tell`. The listener,
// who finds out by `told`, prints a line of its own at once; and then the
// speaker finishes.
fn interrupted(how: &str, tell: impl FnOnce(), told: impl FnOnce() + Send) {
    let coughed = AtomicBool::new(false);
    thread::scope(|s| {
        s.spawn(|| {
            told();
            println!("(a cough)");
            coughed.store(true, Ordering::SeqCst);
        });
        print!("{how}: as I was saying, ");
        tell();
        until(&coughed);
        println!("{how}: as I say.");
    });
}

// The speaker starts a line and then waits, by `wait`. The listener prints a
// line of its own in its own good time, and lets the speaker go on by `free`.
fn kept_waiting(how: &str, wait: impl FnOnce(), free: impl FnOnce() + Send) {
    thread::scope(|s| {
        s.spawn(|| {
            thread::sleep(Duration::from_millis(150));
            println!("(a yawn)");
            free();
        });
        print!("{how}: where was I, ");
        wait();
        println!("{how}: ah yes.");
    });
}

fn main() {
    // an atomic that is written to
    let flag = AtomicBool::new(false);
    interrupted("store", || flag.store(true, Ordering::SeqCst), || until(&flag));
    let count = AtomicUsize::new(0);
    interrupted("fetch_add", || drop(count.fetch_add(1, Ordering::SeqCst)), || reaches(&count, 1));
    interrupted("swap", || drop(count.swap(5, Ordering::SeqCst)), || reaches(&count, 5));
    interrupted(
        "compare_exchange",
        || drop(count.compare_exchange(5, 6, Ordering::SeqCst, Ordering::SeqCst)),
        || reaches(&count, 6),
    );
    interrupted(
        "fetch_update",
        || drop(count.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| Some(n + 1))),
        || reaches(&count, 7),
    );

    // a lock that is given back
    let till = Mutex::new(0u8);
    let held = till.lock().unwrap();
    interrupted("unlock", move || drop(held), || drop(till.lock().unwrap()));
    let shelf = RwLock::new(0u8);
    let held = shelf.read().unwrap();
    interrupted("done reading", move || drop(held), || drop(shelf.write().unwrap()));

    // a message, and a sender that goes
    let (tx, rx) = mpsc::channel();
    interrupted("send", || tx.send(1u8).unwrap(), move || drop(rx.recv()));
    let (tx, rx) = mpsc::sync_channel(1);
    interrupted("send, with a bound", || tx.send(1u8).unwrap(), move || drop(rx.recv()));
    let (tx, rx) = mpsc::channel::<u8>();
    interrupted("hang up", move || drop(tx), move || drop(rx.recv()));

    // word that is given, with the lock in hand
    let (ready, bell) = (Mutex::new(false), Condvar::new());
    let word = &bell;
    let mut go = ready.lock().unwrap();
    interrupted(
        "notify",
        move || {
            *go = true;
            word.notify_one();
        },
        || {
            let mut gone = ready.lock().unwrap();
            while !*gone {
                gone = word.wait(gone).unwrap();
            }
        },
    );

    // ... and by one who has given the lock back by then: the listener is
    // waiting before anything is said
    let (ready, bell) = (Mutex::new(false), Condvar::new());
    let (waiting, coughed) = (AtomicBool::new(false), AtomicBool::new(false));
    thread::scope(|s| {
        s.spawn(|| {
            let mut gone = ready.lock().unwrap();
            waiting.store(true, Ordering::SeqCst);
            while !*gone {
                gone = bell.wait(gone).unwrap();
            }
            println!("(a cough)");
            coughed.store(true, Ordering::SeqCst);
        });
        until(&waiting);
        *ready.lock().unwrap() = true;
        print!("notify, without the lock: as I was saying, ");
        bell.notify_all();
        until(&coughed);
        println!("notify, without the lock: as I say.");
    });

    // the last to come to a barrier lets the others go
    let line = Barrier::new(2);
    interrupted("barrier", || drop(line.wait()), || drop(line.wait()));

    // a thread that is started, one that is woken, and one that is done
    let (coughed, snored) = (AtomicBool::new(false), AtomicBool::new(false));
    thread::scope(|s| {
        print!("spawn: as I was saying, ");
        s.spawn(|| {
            println!("(a cough)");
            coughed.store(true, Ordering::SeqCst);
        });
        until(&coughed);
        println!("spawn: as I say.");

        let dozing = s.spawn(|| {
            thread::park();
            println!("(a snore)");
            snored.store(true, Ordering::SeqCst);
        });
        print!("unpark: as I was saying, ");
        dozing.thread().unpark();
        until(&snored);
        println!("unpark: as I say.");

        let (heard, hearing) = mpsc::channel::<()>();
        let speaker = s.spawn(move || {
            drop(hearing.recv());
            print!("the end of a thread: and that is all");
        });
        heard.send(()).unwrap();
        speaker.join().unwrap();
        println!(" (applause)");
    });

    // a thread that waits: for time to pass, for a lock, for a message, for
    // another thread, to be woken, for word, at a barrier, for a scope to end
    kept_waiting("sleep", || thread::sleep(Duration::from_millis(400)), || ());

    let till = Mutex::new(0u8);
    let taken = AtomicBool::new(false);
    let given = AtomicBool::new(false);
    thread::scope(|s| {
        s.spawn(|| {
            let held = till.lock().unwrap();
            taken.store(true, Ordering::SeqCst);
            thread::sleep(Duration::from_millis(150));
            println!("(a yawn)");
            drop(held);
        });
        until(&taken);
        print!("lock: where was I, ");
        drop(till.lock().unwrap());
        println!("lock: ah yes.");
        given.store(true, Ordering::SeqCst);
    });

    let (tx, rx) = mpsc::channel();
    kept_waiting("recv", move || drop(rx.recv()), move || tx.send(1u8).unwrap());

    let late = thread::spawn(|| {
        thread::sleep(Duration::from_millis(150));
        println!("(a yawn)");
    });
    print!("join: where was I, ");
    late.join().unwrap();
    println!("join: ah yes.");

    let me = thread::current();
    let woken = AtomicBool::new(false);
    kept_waiting(
        "park",
        || {
            while !woken.load(Ordering::SeqCst) {
                thread::park();
            }
        },
        || {
            woken.store(true, Ordering::SeqCst);
            me.unpark();
        },
    );

    let (ready, word) = (Mutex::new(false), Condvar::new());
    kept_waiting(
        "wait",
        || drop(word.wait_while(ready.lock().unwrap(), |gone| !*gone)),
        || {
            *ready.lock().unwrap() = true;
            word.notify_all();
        },
    );

    let line = Barrier::new(2);
    kept_waiting("barrier", || drop(line.wait()), || drop(line.wait()));

    thread::scope(|s| {
        s.spawn(|| {
            thread::sleep(Duration::from_millis(150));
            println!("(a yawn)");
        });
        print!("the end of a scope: where was I, ");
    });
    println!("the end of a scope: ah yes.");

    let passed = AtomicBool::new(false);
    kept_waiting(
        "yield_now",
        || {
            while !passed.load(Ordering::SeqCst) {
                thread::yield_now();
            }
        },
        || passed.store(true, Ordering::SeqCst),
    );

    // bytes go where the line has got to, and what is flushed is out
    thread::scope(|s| {
        s.spawn(|| ()).join().unwrap();
        print!("in words, ");
        io::stdout().write_all(b"in bytes, ").unwrap();
        println!("and in words again");
        let both = String::from("one line\nand a half");
        print!("{both}");
        io::stdout().flush().unwrap();
        println!(", and the other half");
        // (bytes that are no text at all go out as they are)
        io::stdout().write_all(&[b'<', 0xc3, 0x28, b'>', b'\n']).unwrap();
    });
    drop(given);
}
