// A whole number or a string that is written out as an argument of a message
// is part of its text, which is then known before the program runs: what a
// panic carries is a `&str`, and a String where anything had to be made.

use std::any::Any;
use std::panic::{catch_unwind, set_hook, UnwindSafe};

fn carried(call: impl FnOnce() + UnwindSafe) -> String {
    let payload: Box<dyn Any + Send> = catch_unwind(call).unwrap_err();
    match payload.downcast_ref::<&str>() {
        Some(text) => format!("str    {text}"),
        None => format!("String {}", payload.downcast_ref::<String>().unwrap()),
    }
}

fn main() {
    set_hook(Box::new(|_| {}));
    let berth = 7;
    println!("{}", carried(|| panic!("berth {}", 7)));
    println!("{}", carried(|| panic!("berth {}", 7u8)));
    println!("{}", carried(|| panic!("berth {}", &(0x1f))));
    println!("{}", carried(|| panic!("berth {} of {1}", "A~B", 12)));
    println!("{}", carried(|| panic!("{0} and {0} {{}}", 3)));
    println!("{}", carried(|| panic!("berth {n}", n = 4)));
    println!("{}", carried(|| unreachable!("no berth {}", 1)));
    println!("{}", carried(|| todo!("berth {}", 2)));
    println!("{}", carried(move || assert!(berth == 8, "berth {}", 8)));
    println!("{}", carried(move || panic!("berth {berth}")));
    println!("{}", carried(move || panic!("berth {} {}", 1, berth)));
    println!("{}", carried(|| panic!("berth {:2}", 7)));
    println!("{}", carried(|| panic!("berth {:?}", "A")));
    println!("{}", carried(|| panic!("berth {}", 1.5)));
    println!("{}", carried(|| panic!("berth {}", true)));
    println!("{}", carried(|| panic!("berth {}", 'c')));
    println!("{}", carried(|| panic!("berth {}", -7)));
}
