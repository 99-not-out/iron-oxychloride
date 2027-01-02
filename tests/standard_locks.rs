//! `lock()` of a standard stream keeps every other thread out until what it
//! gave is dropped, whatever holds that; and a handle that was taken before
//! there was a second thread writes through the same door as one taken after.

use std::io::{self, BufRead, BufWriter, Read, Stdout, StdoutLock, Write};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

struct Ledger<'a> {
    page: u32,
    out: StdoutLock<'a>,
}

impl Ledger<'_> {
    fn line(&mut self, text: &str) {
        self.page += 1;
        self.out.write_all(text.as_bytes()).unwrap();
        self.out
            .write_all(format!(" (page {})\n", self.page).as_bytes())
            .unwrap();
    }
}

/// Starts a thread that prints TEXT, calls WORK while it tries to, and waits
/// for it: what WORK writes comes first if it has the lock all the while.
fn against(text: &'static str, work: impl FnOnce()) {
    let (ready, started) = mpsc::channel();
    let other = thread::spawn(move || {
        started.recv().unwrap();
        println!("  the other thread: {text}");
    });
    LATER.with(|later| *later.borrow_mut() = Some(ready));
    work();
    other.join().unwrap();
}

thread_local! {
    static LATER: std::cell::RefCell<Option<mpsc::Sender<()>>> = const { std::cell::RefCell::new(None) };
}

/// The other thread may go, and is given the time to.
fn go() {
    LATER.with(|later| later.borrow_mut().take().unwrap().send(()).unwrap());
    thread::sleep(Duration::from_millis(40));
}

fn given_away(mut out: StdoutLock<'static>) {
    out.write_all(b"given away: still locked\n").unwrap();
}

fn main() {
    // taken while there is one thread only, and used when there are several
    let early = io::stdout();
    let early_error = io::stderr();

    against("after the variable", || {
        let mut out = io::stdout().lock();
        out.write_all(b"one, ").unwrap();
        go();
        out.write_all(b"two, ").unwrap();
        writeln!(out, "three").unwrap();
    });
    against("after the field", || {
        let mut ledger = Ledger {
            page: 0,
            out: io::stdout().lock(),
        };
        ledger.line("first");
        go();
        ledger.line("second");
    });
    against("after the box", || {
        let mut out: Box<dyn Write> = Box::new(io::stdout().lock());
        out.write_all(b"boxed: ").unwrap();
        go();
        out.write_all(b"and still boxed\n").unwrap();
    });
    against("after the buffer", || {
        let mut out = BufWriter::new(io::stdout().lock());
        out.write_all(b"buffered: ").unwrap();
        go();
        out.write_all(b"and still buffered\n").unwrap();
    });
    against("after the two of them", || {
        let outer = io::stdout().lock();
        {
            let mut inner = io::stdout().lock();
            inner.write_all(b"locked twice\n").unwrap();
            go();
        }
        println!("locked once");
        drop(outer);
    });
    against("after it was given away", || {
        let out = io::stdout().lock();
        go();
        given_away(out);
        thread::sleep(Duration::from_millis(40));
    });
    against("before the end of the block", || {
        let out = io::stdout().lock();
        drop(out);
        go();
        println!("dropped early");
    });
    against("before the next statement", || {
        io::stdout()
            .lock()
            .write_all(b"for one statement\n")
            .unwrap();
        go();
        println!("the next statement");
    });
    against("after a panic that was caught", || {
        let caught = std::panic::catch_unwind(|| {
            let _out = io::stdout().lock();
            go();
            std::panic::resume_unwind(Box::new("down"));
        });
        thread::sleep(Duration::from_millis(40));
        println!("caught: {}", caught.is_err());
    });

    // the same line from every thread, in pieces: none is lost, and none is
    // mixed up with another
    thread::scope(|all| {
        for _ in 0..6 {
            all.spawn(|| crowd(&early));
        }
    });
    early.lock().flush().unwrap();
    thread::scope(|all| {
        for _ in 0..4 {
            all.spawn(|| {
                for _ in 0..5 {
                    let mut out = early_error.lock();
                    out.write_all(b"a warning").unwrap();
                    out.write_all(b", in two pieces\n").unwrap();
                }
            });
        }
    });

    // standard input is at its end, and can be locked again once it is let go
    let mut all = String::new();
    io::stdin().lock().read_to_string(&mut all).unwrap();
    println!("{}", io::stdin().lock().lines().count());
    let mut lines = io::stdin().lock().lines();
    println!("{:?}", lines.next().map(|line| line.unwrap()));
    drop(lines);
    let other = thread::spawn(|| io::stdin().read_line(&mut String::new()).unwrap());
    println!("{} {}", all.len(), other.join().unwrap());
}

fn crowd(early: &Stdout) {
    for turn in 0..40 {
        if turn % 2 == 0 {
            let mut out = early.lock();
            out.write_all(b"a line ").unwrap();
            out.write_all(b"in pieces\n").unwrap();
        } else {
            let mut out: &Stdout = early;
            out.write_all(b"a line in pieces\n").unwrap();
        }
    }
}
