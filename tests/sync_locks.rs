// An RwLock, which any number may read at once; a Condvar, to wait for word
// from another thread; and a Barrier, to set off together.

use std::sync::mpsc;
use std::sync::{Arc, Barrier, Condvar, Mutex, RwLock};
use std::thread;
use std::time::Duration;

struct Gate {
    open: Mutex<bool>,
    bell: Condvar,
}

struct Court {
    turn: Mutex<u32>,
    called: Condvar,
}

struct Dock {
    // how many are waiting for the whistle, and whether it has gone
    shift: Mutex<(u32, bool)>,
    whistle: Condvar,
}

// A guard that may write does where a `&mut` to what it guards is wanted.
fn raise(level: &mut i32, by: i32) {
    *level += by;
}

// One player of two: plays when the turn is theirs, and calls the other.
fn play(court: Arc<Court>, me: u32, strokes: u32) -> Vec<String> {
    let mut said = Vec::new();
    for stroke in 0..strokes {
        let mut turn = court.turn.lock().unwrap();
        while *turn % 2 != me {
            turn = court.called.wait(turn).unwrap();
        }
        said.push(format!("{}{}", if me == 0 { "ping" } else { "pong" }, stroke));
        *turn += 1;
        court.called.notify_all();
    }
    said
}

fn main() {
    // readers do not wait for each other, and a writer waits for them all
    let tide = RwLock::new(12);
    {
        let one = tide.read().unwrap();
        let two = tide.read().unwrap();
        println!("read twice at once: {} {}", *one, *two);
        println!("and written meanwhile? {}", tide.try_write().is_ok());
        println!("{:?}", tide);
        let third = tide.try_read();
        let fourth = tide.try_read();
        println!("and two more that only tried: {} {}", third.is_ok(), fourth.is_ok());
    }
    {
        let mut high = tide.write().unwrap();
        raise(&mut high, 3);
        println!("while it is written: read? {} {:?}", tide.try_read().is_ok(), tide);
    }
    println!("{:?} {}", tide, *tide.read().unwrap());
    if let Ok(mut level) = tide.try_write() {
        *level *= 2;
    }
    println!("doubled: {}", tide.read().unwrap());

    // one writer and several readers, in threads
    let log = Arc::new(RwLock::new(Vec::new()));
    let writer = {
        let log = Arc::clone(&log);
        thread::spawn(move || {
            for n in 1..=5 {
                log.write().unwrap().push(n * n);
            }
        })
    };
    writer.join().unwrap();
    let mut readers = Vec::new();
    for skip in 0..3 {
        let log = Arc::clone(&log);
        readers.push(thread::spawn(move || {
            let lines = log.read().unwrap();
            lines.iter().skip(skip).sum::<i32>()
        }));
    }
    let sums: Vec<i32> = readers.into_iter().map(|reader| reader.join().unwrap()).collect();
    println!("{:?} of {:?}", sums, log.read().unwrap());

    // only a writer that panics poisons it
    let chart = Arc::new(RwLock::new(String::from("shoal")));
    let reader = Arc::clone(&chart);
    let lost = thread::spawn(move || {
        let seen = reader.read().unwrap();
        if seen.len() == 5 {
            panic!("the reader ran aground");
        }
    });
    println!("{} {}", lost.join().is_err(), chart.is_poisoned());
    let writer = Arc::clone(&chart);
    let sunk = thread::spawn(move || {
        let mut marked = writer.write().unwrap();
        marked.push_str(" and wreck");
        panic!("the writer ran aground");
    });
    println!("{} {}", sunk.join().is_err(), chart.is_poisoned());
    match chart.read() {
        Ok(text) => println!("clean: {text}"),
        Err(poisoned) => println!("poisoned, but it says: {}", poisoned.into_inner()),
    }
    let mut own = RwLock::new(vec![1u8]);
    own.get_mut().unwrap().push(2);
    println!("{:?}", own.into_inner().unwrap());

    // whoever wrote last does not have it still: a writer waits for a reader
    let slate = Arc::new(RwLock::new(1));
    *slate.write().unwrap() += 1;
    let (looking, seen) = mpsc::channel();
    let pupil = {
        let slate = Arc::clone(&slate);
        thread::spawn(move || {
            let read = slate.read().unwrap();
            looking.send(*read).unwrap();
            thread::sleep(Duration::from_millis(100));
            *read
        })
    };
    println!("the pupil reads {}", seen.recv().unwrap());
    *slate.write().unwrap() += 1;
    println!("{} was read, and now it says {}", pupil.join().unwrap(), slate.read().unwrap());

    // waiting for word
    let gate = Arc::new(Gate { open: Mutex::new(false), bell: Condvar::new() });
    let keeper = {
        let gate = Arc::clone(&gate);
        thread::spawn(move || {
            let mut open = gate.open.lock().unwrap();
            *open = true;
            println!("the keeper opens the gate");
            gate.bell.notify_one();
        })
    };
    {
        let mut open = gate.open.lock().unwrap();
        while !*open {
            open = gate.bell.wait(open).unwrap();
        }
        println!("through the gate: {}", *open);
    }
    keeper.join().unwrap();

    // ... for as long as something is so, or for so long and no longer
    let closer = {
        let gate = Arc::clone(&gate);
        thread::spawn(move || {
            *gate.open.lock().unwrap() = false;
            gate.bell.notify_all();
        })
    };
    let shut = gate.bell.wait_while(gate.open.lock().unwrap(), |open| *open).unwrap();
    println!("shut again: {}", !*shut);
    drop(shut);
    closer.join().unwrap();
    let waiting = gate.open.lock().unwrap();
    let (still, result) = gate.bell.wait_timeout(waiting, Duration::from_millis(30)).unwrap();
    println!("nobody rang: {} {}", result.timed_out(), *still);
    drop(still);

    // turn and turn about
    let court = Arc::new(Court { turn: Mutex::new(0), called: Condvar::new() });
    let ping = {
        let court = Arc::clone(&court);
        thread::spawn(move || play(court, 0, 3))
    };
    let pong = {
        let court = Arc::clone(&court);
        thread::spawn(move || play(court, 1, 3))
    };
    println!("{:?} {:?}", ping.join().unwrap(), pong.join().unwrap());
    println!("{} strokes", court.turn.lock().unwrap());

    // word for all who wait
    let dock = Arc::new(Dock { shift: Mutex::new((0, false)), whistle: Condvar::new() });
    let mut dockers = Vec::new();
    for docker in 0..3u32 {
        let dock = Arc::clone(&dock);
        dockers.push(thread::spawn(move || {
            let mut shift = dock.shift.lock().unwrap();
            shift.0 += 1;
            while !shift.1 {
                shift = dock.whistle.wait(shift).unwrap();
            }
            docker * 2
        }));
    }
    // (not before all three are waiting for it)
    loop {
        let mut shift = dock.shift.lock().unwrap();
        if shift.0 == 3 {
            shift.1 = true;
            break;
        }
        drop(shift);
        thread::yield_now();
    }
    dock.whistle.notify_all();
    let carried: Vec<u32> = dockers.into_iter().map(|docker| docker.join().unwrap()).collect();
    println!("all three heard the whistle: {:?}", carried);

    // how they are shown
    let knell = Condvar::new();
    let stile = Barrier::new(1);
    println!("{:?}, {:?}, {:?}", knell, stile, stile.wait());
    let nobody = Mutex::new(0u8);
    let (_idle, rang) = knell.wait_timeout(nobody.lock().unwrap(), Duration::from_millis(5)).unwrap();
    println!("{:?}", rang);

    // all together
    let line = Arc::new(Barrier::new(4));
    let tally = Arc::new(Mutex::new((0, 0)));
    let mut runners = Vec::new();
    for _ in 0..4 {
        let line = Arc::clone(&line);
        let tally = Arc::clone(&tally);
        runners.push(thread::spawn(move || {
            let away = line.wait();
            let mut tally = tally.lock().unwrap();
            tally.0 += 1;
            if away.is_leader() {
                tally.1 += 1;
            }
        }));
    }
    let home = runners.into_iter().filter_map(|runner| runner.join().ok()).count();
    let (away, led) = *tally.lock().unwrap();
    println!("{away} got away, {led} led them, {home} came home");

    // and again, as often as there is a start: one leads each time
    // (this thread is one of the two who run)
    let tape = Barrier::new(2);
    let led = thread::scope(|s| {
        let other = s.spawn(|| (0..3).filter(|_| tape.wait().is_leader()).count());
        let mine = (0..3).filter(|_| tape.wait().is_leader()).count();
        mine + other.join().unwrap()
    });
    println!("three starts, and {led} led");
}
