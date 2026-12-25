// Scoped threads: all of them are joined before the scope is over, and so
// they may borrow what the function that starts them has.

use std::cell::Cell;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
use std::thread;

struct Beam(&'static str);

impl Drop for Beam {
    fn drop(&mut self) {
        println!("the {} beam is taken down", self.0);
    }
}

fn main() {
    // threads that read what this function owns
    let mut rows = vec![vec![1, 2, 3], vec![10, 20], vec![100]];
    let mut sums = Vec::new();
    thread::scope(|s| {
        let handles: Vec<_> = rows.iter().map(|row| s.spawn(move || row.iter().sum::<i32>())).collect();
        for handle in handles {
            sums.push(handle.join().unwrap());
        }
    });
    println!("{:?} of {:?}", sums, rows);

    // each may change what the others do not touch
    let mut total = 0;
    let mut longest = "";
    let names = vec![String::from("ash"), String::from("rowan"), String::from("elm")];
    thread::scope(|s| {
        s.spawn(|| total = rows.iter().flatten().sum());
        s.spawn(|| {
            for name in &names {
                if name.len() > longest.len() {
                    longest = name;
                }
            }
        });
    });
    println!("{total} {longest}");

    // the scope gives what its closure gives
    let counted = thread::scope(|s| {
        let short = s.spawn(|| names.iter().filter(|name| name.len() == 3).count());
        let letters = s.spawn(|| names.iter().map(|name| name.len()).sum::<usize>());
        (short.join().unwrap(), letters.join().unwrap())
    });
    println!("{:?}", counted);

    // a Mutex and an atomic that are this function's own: nothing is counted
    let seen = Mutex::new(Vec::new());
    let hits = AtomicUsize::new(0);
    thread::scope(|s| {
        for (i, row) in rows.iter().enumerate() {
            let seen = &seen;
            let hits = &hits;
            s.spawn(move || {
                hits.fetch_add(row.len(), Ordering::SeqCst);
                seen.lock().unwrap().push(i);
            });
        }
    });
    let mut order = seen.into_inner().unwrap();
    order.sort();
    println!("{:?} {}", order, hits.load(Ordering::SeqCst));

    // what was lent is given back when the scope is over
    rows.push(vec![7]);
    names.iter().for_each(|name| print!("{name} "));
    println!("and {} rows", rows.len());

    // a thread that starts another
    let mut pair = (0, 0);
    thread::scope(|s| {
        let (left, right) = (&mut pair.0, &mut pair.1);
        s.spawn(move || {
            *left = 1;
            s.spawn(move || *right = 2);
        });
    });
    println!("{:?}", pair);

    // one that owns something drops it before the scope is over
    thread::scope(|s| {
        let beam = Beam("oak");
        s.spawn(move || {
            let held = beam;
            println!("a thread holds the {} beam", held.0);
        });
    });
    println!("the scope is over");

    // a scoped thread that panics, and is asked how it went
    let fell = thread::scope(|s| {
        let shaky = s.spawn(|| {
            if rows.len() == 4 {
                panic!("the scaffold fell");
            }
            rows.len()
        });
        shaky.join().is_err()
    });
    println!("{fell}");

    // what may be handed over, though it is not all safe to share: a cell that
    // is lent to one thread alone, a guard that is only read through, and the
    // handle of a thread, whatever that thread hands back
    let mut sold = Cell::new(1u8);
    let till = &mut sold;
    let vat = Mutex::new(40u32);
    let open = vat.lock().unwrap();
    let press: thread::JoinHandle<Cell<u16>> = thread::spawn(|| Cell::new(5));
    let (read, unnamed) = thread::scope(|s| {
        s.spawn(move || till.set(2));
        let reader = s.spawn(|| *open + 2);
        let looker = s.spawn(|| press.thread().name().is_none());
        (reader.join().unwrap(), looker.join().unwrap())
    });
    drop(open);
    println!("{} {read} {unnamed} {}", sold.get(), press.join().unwrap().get());

    // one that panics and is not asked: the scope itself panics, when all are done
    let site = thread::spawn(|| {
        let mut laid = 0;
        thread::scope(|s| {
            s.spawn(|| panic!("the hod was dropped"));
            s.spawn(|| laid += 12);
        });
        laid
    });
    println!("the site closed in disorder: {}", site.join().is_err());
}
