// A Mutex: what it holds is had by one thread at a time, through a guard
// that gives it back when it is dropped.

use std::sync::{Arc, Mutex, MutexGuard};
use std::thread;

struct Till {
    coins: Mutex<Vec<u32>>,
    opened: Mutex<u32>,
}

impl Till {
    fn new() -> Till {
        Till { coins: Mutex::new(Vec::new()), opened: Mutex::new(0) }
    }

    // Both locks are had for no longer than the line that asks for them.
    fn pay(&self, coin: u32) {
        *self.opened.lock().unwrap() += 1;
        self.coins.lock().unwrap().push(coin);
    }

    fn total(&self) -> u32 {
        let coins = self.coins.lock().unwrap();
        coins.iter().sum()
    }
}

// A guard does where a `&mut` to what it guards is wanted.
fn top_up(level: &mut u32, by: u32) {
    *level += by;
}

struct Seal(&'static str);

impl Drop for Seal {
    fn drop(&mut self) {
        println!("the {} seal is broken", self.0);
    }
}

fn doubled(mut guard: MutexGuard<Vec<i32>>) -> usize {
    for n in guard.iter_mut() {
        *n *= 2;
    }
    guard.len()
}

fn main() {
    // had through a guard, changed through it, and given back where the guard goes
    let tide = Mutex::new(String::from("ebb"));
    {
        let mut state = tide.lock().unwrap();
        state.clear();
        state.push_str("flood");
        println!("while it is held: {} letters, {:?}", state.len(), tide);
    }
    println!("and after: {tide:?}");
    println!("a guard shows what it guards: {:?}", tide.lock().unwrap());

    // eight pickers at one tally: nothing that any of them adds is lost
    let tally = Arc::new(Mutex::new(0u64));
    let pickers: Vec<thread::JoinHandle<()>> = (1..=8u64)
        .map(|rows| {
            let tally = Arc::clone(&tally);
            thread::spawn(move || {
                for _ in 0..rows * 50 {
                    *tally.lock().unwrap() += rows;
                }
            })
        })
        .collect();
    let back = pickers.into_iter().map(|picker| picker.join()).filter(|came| came.is_ok()).count();
    println!("{back} pickers came back with {}", tally.lock().unwrap());
    println!("owners of the tally: {}", Arc::strong_count(&tally));

    // a guard is the value, wherever more is asked of it than a guard can do
    let till = Arc::new(Till::new());
    let mut clerks = Vec::new();
    for clerk in 1..=4u32 {
        let till = Arc::clone(&till);
        clerks.push(thread::spawn(move || {
            for coin in 0..clerk {
                till.pay(coin + clerk * 10);
            }
        }));
    }
    for clerk in clerks {
        clerk.join().unwrap();
    }
    let mut coins = till.coins.lock().unwrap().clone();
    coins.sort();
    println!("{} coins, {} in all: {:?}", coins.len(), till.total(), coins);
    println!("opened {} times", till.opened.lock().unwrap());

    // a guard that is dropped early, and one that is handed to a function
    let list = Mutex::new(vec![1, 2, 3]);
    let guard = list.lock().unwrap();
    println!("the first is {}", guard[0]);
    drop(guard);
    println!("{} doubled: {:?}", doubled(list.lock().unwrap()), list.lock().unwrap());

    let cistern = Mutex::new(10u32);
    let mut tap = cistern.lock().unwrap();
    top_up(&mut tap, 5);
    drop(tap);
    println!("topped up to {}", cistern.lock().unwrap());

    // try_lock does not wait
    let door = Mutex::new("shut");
    {
        let held = door.try_lock();
        println!("had at once: {}", held.is_ok());
        println!("and by another meanwhile: {}", door.try_lock().is_ok());
        println!("{:?}", door);
        if let Err(busy) = door.try_lock() {
            println!("{busy}: {busy:?}");
        }
    }
    if let Ok(mut state) = door.try_lock() {
        *state = "open";
    }
    println!("the door is {}", door.lock().unwrap());

    // what is in it, without locking: for whoever has the Mutex to themselves
    let mut own = Mutex::new(String::from("ink"));
    own.get_mut().unwrap().push_str(" and paper");
    println!("{:?}", own);
    let text = own.into_inner().unwrap();
    println!("{text}");

    // what a Mutex holds is dropped with it
    {
        let sealed = Mutex::new(Seal("wax"));
        println!("sealed with {}", sealed.lock().unwrap().0);
    }
    let lead = Arc::new(Mutex::new(Seal("lead")));
    let other = Arc::clone(&lead);
    thread::spawn(move || println!("a thread has the {} seal", other.lock().unwrap().0))
        .join()
        .unwrap();
    drop(lead);
    println!("both seals are gone");

    // a thread that panics with the lock in its hand poisons the Mutex
    let ledger = Arc::new(Mutex::new(vec![10, 20]));
    let clumsy = {
        let ledger = Arc::clone(&ledger);
        thread::spawn(move || {
            let mut lines = ledger.lock().unwrap();
            lines.push(30);
            if lines.len() > 2 {
                panic!("ink on the ledger");
            }
        })
    };
    println!("the clumsy clerk failed: {}", clumsy.join().is_err());
    println!("poisoned: {} {:?}", ledger.is_poisoned(), ledger);
    if let Err(spoilt) = ledger.try_lock() {
        println!("{spoilt}: {spoilt:?}");
    }
    match ledger.lock() {
        Ok(lines) => println!("clean: {:?}", *lines),
        Err(poisoned) => {
            println!("{poisoned}; {poisoned:?}");
            let mut lines = poisoned.into_inner();
            lines.pop();
            println!("put right: {:?}", *lines);
        }
    }
    let lines = ledger.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    println!("still poisoned: {} {:?}", ledger.is_poisoned(), *lines);
    drop(lines);
    ledger.clear_poison();
    println!("and now: {} {:?}", ledger.is_poisoned(), ledger.lock().unwrap());

    // one that is poisoned says so when it is taken apart, too
    let jar = Mutex::new(vec!["plum"]);
    thread::scope(|s| {
        let spilt = s.spawn(|| {
            let mut jam = jar.lock().unwrap();
            jam.push("quince");
            panic!("the jar slipped");
        });
        println!("spilt: {}", spilt.join().is_err());
    });
    match jar.into_inner() {
        Ok(jam) => println!("whole: {:?}", jam),
        Err(poisoned) => println!("in pieces: {:?}", poisoned.into_inner()),
    }
}
