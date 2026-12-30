// What a thread that panicked hands to whoever joins it, and what
// catch_unwind gives for a panic, is a `Box<dyn Any + Send>`: a program may
// write that type where it takes one.

use std::any::Any;
use std::panic::catch_unwind;
use std::thread;

fn told(outcome: Result<u32, Box<dyn Any + Send>>) -> String {
    match outcome {
        Ok(count) => format!("{} fired", count),
        Err(why) => format!("the firing failed: {:?}", why),
    }
}

fn kept(outcomes: Vec<Result<u32, Box<dyn Any + Send>>>) -> Vec<Box<dyn Any + Send>> {
    let mut failures = Vec::new();
    for outcome in outcomes {
        if let Err(why) = outcome {
            failures.push(why);
        }
    }
    failures
}

fn fire(pots: u32) -> u32 {
    if pots > 40 {
        panic!("{} pots will not fit the kiln", pots);
    }
    pots * 2
}

fn main() {
    let small: Result<u32, Box<dyn Any + Send>> = thread::spawn(|| fire(12)).join();
    println!("{}", told(small));
    let large: Result<u32, Box<dyn Any + Send>> = thread::spawn(|| fire(50)).join();
    println!("{}", told(large));

    let caught: Result<u32, Box<dyn std::any::Any + Send>> = catch_unwind(|| fire(41));
    let why: Box<dyn Any + Send> = caught.unwrap_err();
    println!("{:?}", why);

    let failures = kept(vec![catch_unwind(|| fire(3)), catch_unwind(|| fire(99)), catch_unwind(|| fire(77))]);
    println!("{} of three failed: {:?}", failures.len(), failures);
}
