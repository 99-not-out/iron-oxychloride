// Atomics: a number, or a flag, that threads change without a lock.

use std::sync::atomic::{AtomicBool, AtomicI32, AtomicI64, AtomicU64, AtomicU8, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;

static VISITS: AtomicUsize = AtomicUsize::new(0);
static ROUNDS: AtomicU64 = AtomicU64::new(0);
static OPEN: AtomicBool = AtomicBool::new(true);

fn visit() -> usize {
    VISITS.fetch_add(1, Ordering::SeqCst) + 1
}

struct Turnstile {
    through: AtomicU64,
    jammed: AtomicBool,
}

impl Turnstile {
    fn push(&self) -> bool {
        if self.jammed.load(Ordering::Acquire) {
            return false;
        }
        self.through.fetch_add(1, Ordering::Relaxed);
        true
    }
}

fn main() {
    // load and store, and the operations that give back what was there
    let n = AtomicI32::new(5);
    println!("{} {:?}", n.load(Ordering::SeqCst), n);
    n.store(8, Ordering::SeqCst);
    println!("{} then {}", n.fetch_add(4, Ordering::SeqCst), n.load(Ordering::SeqCst));
    println!("{} then {}", n.fetch_sub(20, Ordering::SeqCst), n.load(Ordering::SeqCst));
    println!("{} then {}", n.swap(7, Ordering::SeqCst), n.load(Ordering::SeqCst));
    println!("{} {}", n.fetch_max(3, Ordering::SeqCst), n.fetch_max(30, Ordering::SeqCst));
    println!("{} {}", n.fetch_min(40, Ordering::SeqCst), n.fetch_min(-4, Ordering::SeqCst));
    println!("{}", n.into_inner());

    // only if it is what it is thought to be
    let level = AtomicUsize::new(10);
    println!("{:?}", level.compare_exchange(10, 11, Ordering::SeqCst, Ordering::SeqCst));
    println!("{:?}", level.compare_exchange(10, 12, Ordering::SeqCst, Ordering::Relaxed));
    loop {
        let seen = level.load(Ordering::Relaxed);
        if level.compare_exchange_weak(seen, seen * 2, Ordering::AcqRel, Ordering::Relaxed).is_ok() {
            break;
        }
    }
    println!("{}", level.load(Ordering::SeqCst));
    let grown = level.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |v| if v < 100 { Some(v + 1) } else { None });
    let reset = level.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |v| if v > 100 { Some(0) } else { None });
    println!("{:?} {:?} {}", grown, reset, level.load(Ordering::SeqCst));

    // a number that goes round, and does not panic
    let small = AtomicU8::new(250);
    small.fetch_add(10, Ordering::SeqCst);
    println!("{}", small.load(Ordering::SeqCst));
    small.fetch_sub(5, Ordering::SeqCst);
    println!("{}", small.load(Ordering::SeqCst));
    let big = AtomicI64::new(i64::MAX);
    big.fetch_add(1, Ordering::SeqCst);
    println!("{}", big.load(Ordering::SeqCst) == i64::MIN);
    let bits = AtomicU8::new(0b1100);
    let was = (
        bits.fetch_and(0b0110, Ordering::SeqCst),
        bits.fetch_or(0b0001, Ordering::SeqCst),
        bits.fetch_xor(0b1111, Ordering::SeqCst),
        bits.fetch_nand(0b0011, Ordering::SeqCst),
    );
    println!("{:?} {}", was, bits.load(Ordering::SeqCst));

    // a flag
    let flag = AtomicBool::new(false);
    println!("{} {:?}", flag.load(Ordering::SeqCst), flag);
    println!("{} {}", flag.swap(true, Ordering::SeqCst), flag.fetch_and(false, Ordering::SeqCst));
    println!("{} {}", flag.fetch_or(true, Ordering::SeqCst), flag.fetch_xor(true, Ordering::SeqCst));
    // (nand: not both)
    let both = (flag.fetch_nand(true, Ordering::SeqCst), flag.fetch_nand(true, Ordering::SeqCst));
    println!("{:?} and then {}", both, flag.fetch_nand(false, Ordering::SeqCst));
    println!("{:?}", flag);
    let first = flag.compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst);
    let second = flag.compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst);
    println!("{:?} {:?}", first, second);
    println!("{} {}", flag.fetch_not(Ordering::SeqCst), flag.load(Ordering::SeqCst));
    flag.store(true, Ordering::SeqCst);
    println!("{}", flag.into_inner());

    // one that a whole program shares
    for _ in 0..3 {
        visit();
    }
    println!("visit number {}", visit());

    // many threads, one counter, and no lock
    let mut crowd = Vec::new();
    for _ in 0..8 {
        crowd.push(thread::spawn(|| {
            for _ in 0..250 {
                visit();
            }
        }));
    }
    for one in crowd {
        one.join().unwrap();
    }
    println!("visits: {}", VISITS.load(Ordering::SeqCst));

    let gate = Arc::new(Turnstile { through: AtomicU64::new(0), jammed: AtomicBool::new(false) });
    let mut pushers = Vec::new();
    for _ in 0..4 {
        let gate = Arc::clone(&gate);
        pushers.push(thread::spawn(move || {
            let mut got_through = 0u64;
            for _ in 0..100 {
                if gate.push() {
                    got_through += 1;
                }
            }
            got_through
        }));
    }
    let through: u64 = pushers.into_iter().map(|pusher| pusher.join().unwrap()).sum();
    println!("{} {}", through, gate.through.load(Ordering::SeqCst));
    gate.jammed.store(true, Ordering::Release);
    println!("{} {}", gate.push(), gate.through.load(Ordering::SeqCst));

    // a flag that tells a worker to stop
    let worker = thread::spawn(|| {
        while OPEN.load(Ordering::Relaxed) {
            ROUNDS.fetch_add(1, Ordering::Relaxed);
            thread::yield_now();
        }
        ROUNDS.load(Ordering::Relaxed) > 0
    });
    while ROUNDS.load(Ordering::Relaxed) == 0 {
        thread::yield_now();
    }
    OPEN.store(false, Ordering::Relaxed);
    println!("the worker went round before it was stopped: {}", worker.join().unwrap());

    // for whoever has it to themselves
    let mut own = AtomicUsize::new(1);
    *own.get_mut() += 41;
    println!("{}", own.load(Ordering::SeqCst));
    let (zero, off) = (AtomicI32::default(), AtomicBool::default());
    println!("{:?} {:?}", zero, off);
}
