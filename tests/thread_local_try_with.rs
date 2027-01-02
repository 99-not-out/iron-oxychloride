// What a thread has of its own, asked for in the way that may be refused.
use std::cell::{Cell, RefCell};
use std::thread::{self, AccessError};

thread_local! {
    static DEPTH: Cell<u32> = const { Cell::new(3) };
    static LOG: RefCell<Vec<String>> = RefCell::new(Vec::new());
}

fn noted(what: &str) -> Result<usize, AccessError> {
    LOG.try_with(|log| {
        log.borrow_mut().push(what.to_string());
        log.borrow().len()
    })
}

fn deeper(by: u32) -> Result<u32, Box<dyn std::error::Error>> {
    let depth = DEPTH.try_with(|depth| {
        depth.set(depth.get() + by);
        depth.get()
    })?;
    Ok(depth)
}

fn main() {
    println!("{:?} {:?}", noted("cast off"), noted("hove to"));
    println!("{:?} {}", deeper(4).unwrap(), DEPTH.get());
    let theirs = thread::spawn(|| (noted("below").unwrap(), deeper(1).unwrap()));
    println!("{:?}", theirs.join().unwrap());
    println!(
        "{}",
        LOG.try_with(|log| log.borrow().join(", "))
            .unwrap_or_default()
    );
}
