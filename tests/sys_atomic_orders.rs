// The orderings of std::sync::atomic are looked at. Each operation takes the ones that
// Rust allows it, written at the call or arriving in a variable; one that it does not
// allow, arriving in a variable, is a panic. And `SeqCst` keeps what it promises: see
// `overlooked`.

use std::panic;
use std::sync::atomic::{AtomicBool, AtomicI8, AtomicU64, AtomicUsize, Ordering};
use std::thread;

static GAUGE: AtomicU64 = AtomicU64::new(0);
static LATCH: AtomicBool = AtomicBool::new(false);

const STRICT: Ordering = Ordering::SeqCst;

fn look(how: Ordering) -> u64 {
    GAUGE.load(how)
}

fn put(to: u64, how: Ordering) {
    GAUGE.store(to, how);
}

fn settle(from: u64, to: u64, won: Ordering, lost: Ordering) -> Result<u64, u64> {
    GAUGE.compare_exchange(from, to, won, lost)
}

fn halve(set: Ordering, fetch: Ordering) -> Result<u64, u64> {
    GAUGE.fetch_update(set, fetch, |now| if now % 2 == 0 { Some(now / 2) } else { None })
}

// Two threads go along a row of places. At each place a thread raises its own flag and
// then looks for the other's. With `SeqCst` there is one order in which all of that
// happened, so at every place the thread that raised its flag second saw the first one's.
// => at how many places neither saw the other
fn overlooked(rounds: usize, places: usize) -> usize {
    let mut blind = 0;
    for _ in 0..rounds {
        let north: Vec<AtomicUsize> = (0..places).map(|_| AtomicUsize::new(0)).collect();
        let south: Vec<AtomicUsize> = (0..places).map(|_| AtomicUsize::new(0)).collect();
        let waiting = AtomicUsize::new(0);
        let off = AtomicBool::new(false);
        let (from_north, from_south) = thread::scope(|scope| {
            let one = scope.spawn(|| {
                let mut saw = vec![0; places];
                waiting.fetch_add(1, Ordering::SeqCst);
                while !off.load(Ordering::SeqCst) {}
                for at in 0..places {
                    north[at].store(1, Ordering::SeqCst);
                    saw[at] = south[at].load(Ordering::SeqCst);
                }
                saw
            });
            let other = scope.spawn(|| {
                let mut saw = vec![0; places];
                waiting.fetch_add(1, Ordering::SeqCst);
                while !off.load(Ordering::SeqCst) {}
                for at in 0..places {
                    south[at].store(1, Ordering::SeqCst);
                    saw[at] = north[at].load(Ordering::SeqCst);
                }
                saw
            });
            while waiting.load(Ordering::SeqCst) != 2 {}
            off.store(true, Ordering::SeqCst);
            (one.join().unwrap(), other.join().unwrap())
        });
        for at in 0..places {
            if from_north[at] == 0 && from_south[at] == 0 {
                blind += 1;
            }
        }
    }
    blind
}

fn main() {
    // every ordering that each operation takes, written where it is used
    GAUGE.store(7, Ordering::Relaxed);
    println!("{}", GAUGE.load(Ordering::Relaxed));
    GAUGE.store(8, Ordering::Release);
    println!("{}", GAUGE.load(Ordering::Acquire));
    GAUGE.store(9, Ordering::SeqCst);
    println!("{}", GAUGE.load(Ordering::SeqCst));
    for how in [Ordering::Relaxed, Ordering::Release, Ordering::Acquire, Ordering::AcqRel, Ordering::SeqCst] {
        let before = GAUGE.swap(20, how);
        let then = GAUGE.fetch_add(u64::MAX - 30, how);
        let last = GAUGE.fetch_sub(u64::MAX - 40, how);
        println!("{:?}: {} {} {} {}", how, before, then, last, GAUGE.load(Ordering::SeqCst));
    }

    // a number too wide for one machine word less a few bits, there and back
    let wide = u64::MAX - 5;
    for how in [Ordering::Relaxed, Ordering::Release, Ordering::SeqCst] {
        put(wide, how);
        println!("{:?}: {}", how, look(Ordering::Acquire) == wide);
        println!("{:?}", settle(wide, 3, Ordering::AcqRel, Ordering::Acquire));
        println!("{:?}", settle(wide, 4, STRICT, Ordering::Relaxed) == Err(3));
    }

    // the orderings as values: handed over, kept in a constant, compared
    put(48, STRICT);
    println!("{} {}", look(STRICT), look(Ordering::Relaxed));
    println!("{:?} {:?}", halve(Ordering::SeqCst, Ordering::SeqCst), halve(Ordering::Release, Ordering::Relaxed));
    println!("{:?} {:?}", halve(Ordering::AcqRel, Ordering::Acquire), halve(Ordering::Relaxed, Ordering::Relaxed));
    println!("{:?} {}", halve(STRICT, Ordering::Acquire), STRICT == Ordering::SeqCst);

    let small = AtomicI8::new(120);
    println!("{} {}", small.fetch_add(10, Ordering::AcqRel), small.load(Ordering::Acquire));
    LATCH.store(true, Ordering::Release);
    println!("{} {}", LATCH.swap(false, Ordering::AcqRel), LATCH.load(Ordering::SeqCst));
    println!("{:?}", LATCH.compare_exchange(false, true, Ordering::Release, Ordering::Relaxed));
    println!("{:?}", LATCH.compare_exchange_weak(false, true, Ordering::Acquire, Ordering::SeqCst));

    // what no operation takes, found out when it arrives
    println!("{}", panic::catch_unwind(|| look(Ordering::Release)).is_err());
    println!("{}", panic::catch_unwind(|| look(Ordering::AcqRel)).is_err());
    println!("{}", panic::catch_unwind(|| put(1, Ordering::Acquire)).is_err());
    println!("{}", panic::catch_unwind(|| put(1, Ordering::AcqRel)).is_err());
    println!("{}", panic::catch_unwind(|| settle(1, 2, Ordering::SeqCst, Ordering::Release)).is_err());
    println!("{}", panic::catch_unwind(|| settle(1, 2, Ordering::Relaxed, Ordering::AcqRel)).is_err());
    println!("{}", panic::catch_unwind(|| halve(Ordering::SeqCst, Ordering::Release)).is_err());
    println!("{}", look(Ordering::SeqCst));

    println!("places where neither thread saw the other: {}", overlooked(1000, 64));
}
