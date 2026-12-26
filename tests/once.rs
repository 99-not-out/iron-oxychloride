// What is made once, when it is first wanted: a OnceLock and a LazyLock, which
// every thread may share, a OnceCell and a LazyCell, which one thread keeps,
// and a Once, which only remembers that a thing was done.

use std::cell::{Cell, LazyCell, OnceCell};
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, LazyLock, Mutex, Once, OnceLock};
use std::thread;
use std::time::Duration;

static MOTTO: OnceLock<String> = OnceLock::new();
static OPENED: Once = Once::new();
static TOLLS: LazyLock<HashMap<&'static str, u32>> = LazyLock::new(|| {
    println!("(the tolls are looked up)");
    let mut tolls = HashMap::new();
    tolls.insert("cart", 12);
    tolls.insert("drover", 3);
    tolls
});
static CEILING: LazyLock<u32> = LazyLock::new(|| 40 + 2);
static WORKED: AtomicUsize = AtomicUsize::new(0);
static SQUARES: LazyLock<Vec<usize>> = LazyLock::new(|| {
    // (slow enough for every thread to have come before it is done)
    thread::sleep(Duration::from_millis(60));
    WORKED.fetch_add(1, Ordering::SeqCst);
    (0..6).map(|n| n * n).collect()
});

// made by a function that has a name, and one that never can be made
static KEEPERS: LazyLock<Vec<&'static str>> = LazyLock::new(roster);
static LEDGER: LazyLock<Arc<Mutex<Vec<u32>>>> = LazyLock::new(|| Arc::new(Mutex::new(Vec::new())));
static WASHED_OUT: LazyLock<u32> = LazyLock::new(|| panic!("the ford is washed out"));

fn roster() -> Vec<&'static str> {
    println!("(the roster is read)");
    vec!["Odile", "Bram", "Tessaly"]
}

#[derive(Debug)]
struct Lantern(&'static str);

impl Drop for Lantern {
    fn drop(&mut self) {
        println!("the {} lantern is put out", self.0);
    }
}

fn motto() -> &'static str {
    MOTTO.get_or_init(|| {
        println!("(the motto is composed)");
        String::from("pay at the gate")
    })
}

struct Survey {
    depths: Vec<f64>,
    mean: OnceCell<f64>,
}

impl Survey {
    fn mean(&self) -> f64 {
        *self.mean.get_or_init(|| {
            println!("(the mean is taken)");
            self.depths.iter().sum::<f64>() / self.depths.len() as f64
        })
    }
}

fn dearest(tolls: &HashMap<&str, u32>) -> u32 {
    tolls.values().copied().max().unwrap_or(0)
}

fn main() {
    // empty until something is put in it, and then that for good
    println!("{:?} {:?}", MOTTO.get(), MOTTO);
    println!("{} | {}", motto(), motto());
    println!("{:?} {:?}", MOTTO.get(), MOTTO.set(String::from("free on Sundays")));
    println!("{:?}", MOTTO);

    let mut slot: OnceLock<u32> = OnceLock::new();
    println!("{:?} {:?} {:?}", slot.set(7), slot.set(8), slot.get());
    println!("{} {}", slot.get_or_init(|| 9), slot.get().is_some());
    if let Some(n) = slot.get_mut() {
        *n += 1;
    }
    println!("{:?} {:?}", slot.take(), slot.get());
    println!("{:?} {:?}", slot.set(11), slot.into_inner());

    // made by its closure, the first time it is looked at
    println!("before any toll is asked for");
    println!("{}", TOLLS["cart"] + TOLLS.get("drover").copied().unwrap_or(0));
    println!("{} {} {}", TOLLS.len(), dearest(&TOLLS), *CEILING + 1);
    let all: &HashMap<&str, u32> = &TOLLS;
    let ceiling: &u32 = LazyLock::force(&CEILING);
    println!("{} {} {:?}", all.contains_key("ferry"), ceiling, CEILING);

    // by whichever thread comes to it first, and by no other
    let workers: Vec<_> = (1..5).map(|n| thread::spawn(move || SQUARES[n] + SQUARES.len())).collect();
    let total: usize = workers.into_iter().map(|w| w.join().unwrap()).sum();
    println!("{total} {}", WORKED.load(Ordering::SeqCst));
    static WEIGHED: OnceLock<usize> = OnceLock::new();
    static RUNG: Once = Once::new();
    let callers: Vec<_> = (0..4)
        .map(|_| {
            thread::spawn(|| {
                RUNG.call_once(|| {
                    thread::sleep(Duration::from_millis(60));
                    WORKED.fetch_add(10, Ordering::SeqCst);
                });
                *WEIGHED.get_or_init(|| {
                    thread::sleep(Duration::from_millis(60));
                    WORKED.fetch_add(100, Ordering::SeqCst)
                })
            })
        })
        .collect();
    let weighed: Vec<usize> = callers.into_iter().map(|c| c.join().unwrap()).collect();
    println!("{weighed:?} {}", WORKED.load(Ordering::SeqCst));

    // done once, however often it is asked for
    println!("{} {:?}", OPENED.is_completed(), OPENED);
    for day in 1..=3 {
        OPENED.call_once(|| println!("the gate is opened on day {day}"));
    }
    println!("{}", OPENED.is_completed());

    // the same, for one thread to keep: here in a struct
    let survey = Survey { depths: vec![2.0, 4.5, 8.5], mean: OnceCell::new() };
    println!("{:?}", survey.mean);
    println!("{} {}", survey.mean(), survey.mean());
    println!("{:?} {:?}", survey.mean, survey.mean.get());
    let cell: OnceCell<&str> = OnceCell::new();
    println!("{:?} {:?} {:?}", cell.set("first"), cell.set("second"), cell.into_inner());

    // and in a variable, with a closure that looks about it
    let asked = Cell::new(0);
    let reckoning = LazyCell::new(|| {
        asked.set(asked.get() + 1);
        format!("{} gates", 2 + 3)
    });
    println!("{} {:?}", asked.get(), reckoning);
    println!("{} {} {}", *reckoning, reckoning.len(), asked.get());
    println!("{:?} {}", reckoning, LazyCell::force(&reckoning).to_uppercase());

    // one that is the function's own
    static VISITS: LazyLock<AtomicUsize> = LazyLock::new(|| AtomicUsize::new(100));
    VISITS.fetch_add(1, Ordering::Relaxed);
    println!("{}", VISITS.load(Ordering::Relaxed));

    // what a function made is gone over, and what is shared is shared
    for keeper in KEEPERS.iter().rev() {
        print!("{keeper} ");
    }
    println!("{}", KEEPERS.join("+"));
    let theirs = Arc::clone(&LEDGER);
    thread::spawn(move || theirs.lock().unwrap().push(12)).join().unwrap();
    LEDGER.lock().unwrap().push(3);
    println!("{:?} {}", LEDGER.lock().unwrap(), Arc::strong_count(&LEDGER));

    // what was made is dropped with it; and if nothing was, what the closure held
    {
        let wick = Rc::new(Lantern("gate"));
        let unlit = Lantern("spare");
        let spare = LazyCell::new(move || {
            println!("never lit");
            unlit
        });
        let held = Rc::clone(&wick);
        let lit = LazyCell::new(move || {
            println!("lit from the {} lantern", held.0);
            Lantern("bridge")
        });
        println!("{} {}", lit.0, Rc::strong_count(&wick));
        let kept: OnceCell<Lantern> = OnceCell::new();
        kept.set(Lantern("tower")).ok();
        let bare: OnceCell<Lantern> = OnceCell::new();
        println!("{:?} {} {:?}", kept.get().map(|l| l.0), bare.get().is_none(), spare);
        println!("{:?} {:?}", kept, lit);
        println!("the watch ends");
    }

    // a closure that panicked leaves nothing, for whoever looks next either
    let first = thread::spawn(|| *WASHED_OUT).join();
    let second = thread::spawn(|| *WASHED_OUT + 1).join();
    println!("{} {}", first.is_err(), second.is_err());
}
