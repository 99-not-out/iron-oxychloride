// What `Default` gives of the library's types, and not only that it gives
// something: each is used.

use std::cell::LazyCell;
use std::fmt;
use std::io::{Cursor, Write};
use std::process::ExitStatus;
use std::sync::{Condvar, LazyLock, Mutex, Once};
use std::time::Duration;

#[derive(Default)]
struct Gate {
    open: Mutex<bool>,
    moved: Condvar,
    oiled: Once,
}

#[derive(Default, Debug)]
struct Later {
    here: LazyCell<u32>,
    anywhere: LazyLock<String>,
}

fn main() {
    let gate = Gate::default();
    std::thread::scope(|threads| {
        threads.spawn(|| {
            *gate.open.lock().unwrap() = true;
            gate.moved.notify_all();
        });
        let open = gate
            .moved
            .wait_while(gate.open.lock().unwrap(), |open| !*open)
            .unwrap();
        println!("{}", *open);
    });
    gate.oiled.call_once(|| println!("oiled"));
    gate.oiled.call_once(|| println!("oiled again"));
    println!("{}", gate.oiled.is_completed());

    let moved: Condvar = Default::default();
    let shut = Mutex::new(());
    let waited = moved
        .wait_timeout(shut.lock().unwrap(), Duration::from_millis(1))
        .unwrap();
    println!("{:?} {:?}", waited.1.timed_out(), moved);

    let mut log: Cursor<Vec<u8>> = Cursor::default();
    log.write_all(b"in at dawn").unwrap();
    println!("{} {:?}", log.position(), fmt::Error::default());
    println!("{}", ExitStatus::default().success());

    let later = Later::default();
    println!("{later:?}");
    println!("{} {:?}", *later.here + 1, later.anywhere.len());
    println!("{later:?}");
}
