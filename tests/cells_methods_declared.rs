// The cells that are filled once, and what a thread keeps for itself: each
// function that they have, called as a method, by its path, and as a value.

use std::cell::{Cell, LazyCell, OnceCell, RefCell};
use std::sync::{LazyLock, Once, OnceLock};

static STARTED: Once = Once::new();
static NAME: OnceLock<String> = OnceLock::new();
static SQUARES: LazyLock<Vec<u32>> = LazyLock::new(|| (1..5).map(|n| n * n).collect());

thread_local! {
    static COUNT: Cell<u32> = Cell::new(1);
    static LINES: RefCell<Vec<String>> = RefCell::new(Vec::new());
}

fn filled_once() {
    let mut cell = OnceCell::new();
    println!("{:?} {:?}", cell.get(), cell.set(4));
    println!("{:?} {:?}", cell.get(), cell.set(5));
    println!("{}", cell.get_or_init(|| 6));
    if let Some(n) = cell.get_mut() {
        *n += 1;
    }
    println!("{:?} {:?}", cell.take(), cell.get());
    println!("{} {:?}", cell.get_or_init(|| 8), cell.clone().into_inner());

    let mut names: OnceCell<Vec<&str>> = OnceCell::new();
    names.get_or_init(Vec::new);
    names.get_mut().unwrap().push("ebb");
    println!("{:?}", names);

    println!("{:?}", NAME.get());
    println!("{} {}", NAME.get_or_init(|| "Lundy".to_string()), NAME.get_or_init(String::new));
    println!("{:?}", NAME.set("Fastnet".to_string()));
    println!("{:?}", OnceLock::<u8>::new().into_inner());
}

fn looked_at_once() {
    println!("{} {:?}", SQUARES.len(), LazyLock::force(&SQUARES));
    let tide = String::from("tide");
    let long = LazyCell::new(|| {
        println!("(measured)");
        tide.len()
    });
    println!("before");
    println!("{} {}", *long, LazyCell::force(&long) + 1);
    for _ in 0..2 {
        STARTED.call_once(|| println!("started"));
    }
    println!("{}", STARTED.is_completed());
}

fn of_a_thread() {
    println!("{}", COUNT.get());
    COUNT.set(COUNT.get() + 4);
    println!("{} {}", COUNT.replace(9), COUNT.take());
    println!("{}", COUNT.with(|count| count.get()));
    println!("{}", COUNT.with(Cell::get));
    LINES.with(|lines| lines.borrow_mut().push("one".to_string()));
    LINES.with_borrow_mut(|lines| lines.push("two".to_string()));
    println!("{}", LINES.with_borrow(|lines| lines.join("+")));
    println!("{:?}", LINES.replace(vec!["three".to_string()]));
    println!("{:?}", LINES.take());
    LINES.set(vec!["four".to_string()]);
    println!("{:?}", LINES.with_borrow(Vec::len));
}

fn main() {
    filled_once();
    looked_at_once();
    of_a_thread();
}
