// Each function that the locks, the channels, the atomic numbers and the
// threads have, called as a method, by its path, and as a value.

use std::sync::atomic::{AtomicBool, AtomicI8, AtomicU32, AtomicUsize, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender, SyncSender, TryRecvError};
use std::sync::{Arc, Barrier, Condvar, Mutex, RwLock};
use std::thread;
use std::time::Duration;

fn locks() {
    let mut lock = Mutex::new(vec![1, 2]);
    lock.lock().unwrap().push(3);
    println!("{:?} {}", lock.lock().unwrap(), lock.is_poisoned());
    {
        let held = lock.try_lock().unwrap();
        println!("{} {}", held.len(), lock.try_lock().is_err());
    }
    lock.get_mut().unwrap().push(4);
    println!("{:?}", lock.into_inner().unwrap());
    let mut number = Mutex::new(5);
    *number.get_mut().unwrap() += 1;
    *number.lock().unwrap() *= 2;
    println!("{:?}", number);

    let mut shared = RwLock::new(String::from("ebb"));
    {
        let one = shared.read().unwrap();
        let two = shared.try_read().unwrap();
        println!("{} {} {}", one, two.len(), shared.try_write().is_err());
    }
    shared.write().unwrap().push_str(" tide");
    shared.try_write().unwrap().push('!');
    shared.get_mut().unwrap().insert(0, '>');
    println!("{} {}", shared.is_poisoned(), shared.into_inner().unwrap());
    let locks: Vec<Mutex<u8>> = vec![1, 2].into_iter().map(Mutex::new).collect();
    println!("{}", locks.iter().map(|lock| *lock.lock().unwrap()).sum::<u8>());
}

fn poisoned() {
    let lock = Arc::new(Mutex::new(1));
    let theirs = Arc::clone(&lock);
    let ended = thread::spawn(move || {
        let _held = theirs.lock().unwrap();
        panic!("dropped it");
    })
    .join();
    println!("{} {}", ended.is_err(), lock.is_poisoned());
    match lock.lock() {
        Ok(_) => println!("sound"),
        Err(poison) => {
            println!("{} {}", poison, *poison.get_ref());
            let mut held = poison.into_inner();
            *held += 1;
        }
    }
    println!("{}", lock.lock().unwrap_or_else(|poison| poison.into_inner()));
    lock.clear_poison();
    println!("{} {:?}", lock.is_poisoned(), lock.lock());
}

fn waiting() {
    let pair = Arc::new((Mutex::new(0u32), Condvar::new()));
    let theirs = Arc::clone(&pair);
    let other = thread::spawn(move || {
        *theirs.0.lock().unwrap() = 3;
        theirs.1.notify_one();
        theirs.1.notify_all();
    });
    let mut held = pair.0.lock().unwrap();
    while *held == 0 {
        held = pair.1.wait(held).unwrap();
    }
    println!("{}", held);
    let held = pair.1.wait_while(held, |n| *n != 3).unwrap();
    let (held, out) = pair.1.wait_timeout(held, Duration::from_millis(1)).unwrap();
    println!("{} {}", held, out.timed_out());
    drop(held);
    other.join().unwrap();

    let gate = Barrier::new(1);
    println!("{}", gate.wait().is_leader());
}

fn numbers() {
    let mut count = AtomicU32::new(5);
    println!("{} {}", count.load(Ordering::SeqCst), count.swap(6, Ordering::SeqCst));
    count.store(7, Ordering::Release);
    println!("{:?}", count.compare_exchange(7, 8, Ordering::SeqCst, Ordering::Relaxed));
    println!("{:?}", count.compare_exchange(7, 9, Ordering::SeqCst, Ordering::Relaxed));
    println!("{}", count.fetch_add(u32::MAX, Ordering::SeqCst));
    println!("{}", count.fetch_sub(9, Ordering::SeqCst));
    println!("{}", count.fetch_max(3, Ordering::SeqCst));
    println!("{}", count.fetch_min(12, Ordering::SeqCst));
    println!("{}", count.fetch_and(10, Ordering::SeqCst));
    println!("{}", count.fetch_or(1, Ordering::SeqCst));
    println!("{}", count.fetch_xor(3, Ordering::SeqCst));
    println!("{}", count.fetch_nand(2, Ordering::SeqCst));
    println!("{:?}", count.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_add(9)));
    println!("{:?}", count.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| Some(n / 2)));
    *count.get_mut() = 40;
    println!("{:?}", count);
    println!("{}", count.into_inner());
    let small = AtomicI8::new(127);
    small.fetch_add(1, Ordering::Relaxed);
    println!("{} {}", small.load(Ordering::Relaxed), small.fetch_nand(1, Ordering::Relaxed));
    let flag = AtomicBool::new(true);
    println!("{} {}", flag.fetch_and(false, Ordering::SeqCst), flag.fetch_or(true, Ordering::SeqCst));
    println!("{} {}", flag.fetch_xor(true, Ordering::SeqCst), flag.fetch_nand(true, Ordering::SeqCst));
    println!("{} {}", flag.fetch_not(Ordering::SeqCst), flag.into_inner());
    println!("{:?} {:?}", AtomicUsize::default(), [1usize, 2].map(AtomicUsize::new));
}

fn channels() {
    let (tx, rx): (Sender<u8>, Receiver<u8>) = mpsc::channel();
    let second = tx.clone();
    tx.send(1).unwrap();
    second.send(2).unwrap();
    println!("{:?} {:?} {:?}", rx.recv(), rx.try_recv(), rx.try_recv() == Err(TryRecvError::Empty));
    println!("{:?}", rx.recv_timeout(Duration::from_millis(1)) == Err(RecvTimeoutError::Timeout));
    tx.send(3).unwrap();
    tx.send(4).unwrap();
    println!("{:?}", rx.try_iter().collect::<Vec<_>>());
    tx.send(5).unwrap();
    drop(tx);
    drop(second);
    println!("{:?} {:?}", rx.iter().collect::<Vec<_>>(), rx.recv());
    println!("{:?}", rx.into_iter().next());
    let (tx, rx): (SyncSender<String>, Receiver<String>) = mpsc::sync_channel(1);
    println!("{:?}", tx.try_send("a".to_string()));
    println!("{:?}", tx.try_send("b".to_string()).is_err());
    drop(rx);
    println!("{:?}", tx.send("c".to_string()).is_err());
}

fn threads() {
    let handle = thread::Builder::new()
        .name("pilot".to_string())
        .stack_size(1 << 20)
        .spawn(|| thread::current().name().map(str::to_string))
        .unwrap();
    println!("{:?} {}", handle.thread().name(), handle.thread().id() == thread::current().id());
    println!("{:?}", handle.join().unwrap());
    let parked = thread::spawn(|| {
        thread::park();
        thread::park_timeout(Duration::from_millis(1));
        thread::yield_now();
        thread::panicking()
    });
    parked.thread().unpark();
    println!("{:?}", parked.join().unwrap());
    let done = thread::spawn(|| ());
    while !done.is_finished() {
        thread::sleep(Duration::from_millis(1));
    }
    let lines = vec!["ebb", "flood"];
    let lengths = thread::scope(|scope| {
        let hands: Vec<_> = lines.iter().map(|line| scope.spawn(|| line.len())).collect();
        println!("{}", hands[0].thread().name().is_none());
        hands.into_iter().map(|hand| hand.join().unwrap()).sum::<usize>()
    });
    println!("{} {:?}", lengths, lines);
}

fn main() {
    locks();
    poisoned();
    waiting();
    numbers();
    channels();
    threads();
}
