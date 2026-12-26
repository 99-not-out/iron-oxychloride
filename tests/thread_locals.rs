// What every thread has one of, of its own: a `thread_local!`. It is made the
// first time the thread asks for it, and dropped as the thread ends.

use std::cell::{Cell, RefCell};
use std::thread;

thread_local! {
    // which loom this thread is working
    static LOOM: Cell<&'static str> = Cell::new("the pattern loom");
    static PICKS: Cell<u32> = Cell::new(0);
    static CLOTH: RefCell<Vec<String>> = RefCell::new(Vec::new());
    pub static GAUGE: u32 = {
        println!("(the gauge is read at {})", LOOM.get());
        12
    };
}

thread_local!(static SPOOLS: RefCell<u32> = const { RefCell::new(4) });

thread_local! {
    static BOBBIN: Cell<u32> = {
        println!("(a bobbin is wound)");
        Cell::new(1)
    };
}

// A shuttle counts how often it has crossed, and says so when it is put away.
struct Shuttle {
    wood: &'static str,
    crossings: Cell<u32>,
}

impl Shuttle {
    fn of(wood: &'static str) -> Shuttle {
        Shuttle { wood, crossings: Cell::new(0) }
    }

    fn cross(&self) -> &'static str {
        self.crossings.set(self.crossings.get() + 1);
        self.wood
    }
}

impl Drop for Shuttle {
    fn drop(&mut self) {
        let crossings = self.crossings.get();
        if crossings == 0 {
            println!("the {} shuttle is laid by unused", self.wood);
        } else {
            println!("the {} shuttle is laid by after {crossings}", self.wood);
        }
    }
}

thread_local! {
    static SHUTTLE: Shuttle = Shuttle::of("pear");
    static SPARE: RefCell<Option<Shuttle>> = RefCell::new(None);
}

fn throw(times: u32) -> u32 {
    PICKS.set(PICKS.get() + times);
    CLOTH.with_borrow_mut(|cloth| cloth.push(format!("{times} at {}", LOOM.get())));
    PICKS.get()
}

fn weave(loom: &'static str, rows: u32) -> (u32, usize) {
    LOOM.set(loom);
    for row in 1..=rows {
        throw(row);
    }
    (PICKS.get(), CLOTH.with_borrow(|cloth| cloth.len()))
}

fn ticket() -> u32 {
    // one that is a function's own
    thread_local!(static LAST: Cell<u32> = Cell::new(100));
    LAST.set(LAST.get() + 1);
    LAST.get()
}

fn main() {
    // one for this thread, made when it is first asked for
    println!("{} {} {:?}", PICKS.get(), LOOM.get(), PICKS);
    println!("{}", throw(2) + throw(3));
    println!("{:?}", CLOTH.with_borrow(|cloth| cloth.clone()));
    println!("{}", GAUGE.with(|gauge| gauge * 2) + GAUGE.with(|gauge| *gauge));

    // and one for each thread besides: none sees another's
    let first = thread::spawn(|| weave("the long loom", 3)).join().unwrap();
    let second = thread::spawn(|| weave("the narrow loom", 1)).join().unwrap();
    println!("{first:?} {second:?} {} {}", PICKS.get(), CLOTH.with(|cloth| cloth.borrow().len()));
    thread::spawn(|| println!("{}", GAUGE.with(|gauge| gauge + 1))).join().unwrap();
    println!("{} {} {}", LOOM.get(), ticket(), ticket());
    println!("{}", thread::spawn(ticket).join().unwrap());

    // what a Cell and a RefCell can do, without the closure
    println!("{} {} {}", PICKS.replace(40), PICKS.take(), PICKS.get());
    SPOOLS.set(9);
    println!("{} {} {}", SPOOLS.replace(2), SPOOLS.take(), SPOOLS.with_borrow(|spools| *spools));
    SPOOLS.with_borrow_mut(|spools| *spools += 6);
    println!("{}", SPOOLS.with(|spools| *spools.borrow() + 1));
    CLOTH.set(vec![String::from("a remnant")]);
    println!("{:?} {:?}", CLOTH.take(), CLOTH.take());

    // one that is given a value before it is asked for one is never made
    thread::spawn(|| {
        BOBBIN.set(5);
        println!("{}", BOBBIN.get());
    })
    .join()
    .unwrap();
    println!("{}", BOBBIN.get());

    // while a RefCell is lent out, it is not to be had again
    let tangled = thread::spawn(|| CLOTH.with_borrow(|_| CLOTH.with_borrow_mut(|cloth| cloth.clear())));
    println!("{}", tangled.join().is_err());

    // a thread that borrows what is here has its own all the same
    let bolts = vec![3, 5];
    let woven = thread::scope(|mill| {
        mill.spawn(|| bolts.iter().map(|&bolt| throw(bolt)).last().unwrap()).join().unwrap()
    });
    println!("{woven} {}", PICKS.get());

    // what a thread had is dropped as it ends, before whoever waits for it goes on
    let hand = thread::spawn(|| {
        SPARE.set(Some(Shuttle::of("yew")));
        SPARE.set(Some(Shuttle::of("ash")));
        SHUTTLE.with(|shuttle| println!("thrown with {} and {}", shuttle.cross(), shuttle.cross()));
        SPARE.with_borrow(|spare| println!("{}", spare.is_some()));
        println!("the shift ends");
    });
    hand.join().unwrap();
    println!("the loom stands idle");

    // and so it is, if the thread ends in a panic
    let broken = thread::spawn(|| {
        SHUTTLE.with(|shuttle| println!("thrown with {}", shuttle.cross()));
        panic!("the warp has snapped");
    });
    println!("{}", broken.join().is_err());

    // the first thread's own go when the program does, after all that `main` had
    let _held = Shuttle::of("holly");
    SPARE.set(Some(Shuttle::of("elm")));
    SHUTTLE.with(|shuttle| println!("the last pick is thrown with {}", shuttle.cross()));
    println!("the mill is shut");
}
