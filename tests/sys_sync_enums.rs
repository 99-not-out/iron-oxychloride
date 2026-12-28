// The enums of std::sync are values like any others: a function takes one, hands one
// back, keeps one in a struct.

use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError, TryRecvError};
use std::time::Duration;

struct Dial {
    level: AtomicI32,
    how: Ordering,
}

impl Dial {
    fn turn(&self, by: i32) -> i32 {
        self.level.fetch_add(by, self.how) + by
    }
}

fn why(error: TryRecvError) -> &'static str {
    match error {
        TryRecvError::Empty => "nothing yet",
        TryRecvError::Disconnected => "nobody left to send",
    }
}

fn gave_up(error: RecvTimeoutError) -> bool {
    error == RecvTimeoutError::Timeout
}

fn stricter(one: Ordering, other: Ordering) -> Ordering {
    if one == Ordering::SeqCst || other == Ordering::SeqCst {
        Ordering::SeqCst
    } else {
        one
    }
}

fn main() {
    let (sender, receiver) = mpsc::channel::<u8>();
    println!("{}", why(receiver.try_recv().unwrap_err()));
    println!("{}", gave_up(receiver.recv_timeout(Duration::from_millis(5)).unwrap_err()));
    sender.send(4).unwrap();
    println!("{:?}", receiver.try_recv());
    drop(sender);
    let last = receiver.try_recv().unwrap_err();
    println!("{} {:?}", why(last), last);
    println!("{}", gave_up(receiver.recv_timeout(Duration::from_millis(5)).unwrap_err()));

    let dial = Dial { level: AtomicI32::new(10), how: stricter(Ordering::Relaxed, Ordering::Release) };
    println!("{} {} {:?}", dial.turn(5), dial.turn(-20), dial.how);
    println!("{:?}", stricter(Ordering::Acquire, Ordering::SeqCst));
    let all = [Ordering::Relaxed, Ordering::SeqCst];
    println!("{:?}", all.iter().map(|&how| dial.level.swap(1, how)).collect::<Vec<i32>>());
}
