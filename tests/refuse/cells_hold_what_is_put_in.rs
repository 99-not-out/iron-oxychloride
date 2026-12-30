// What is put in a cell is held by the cell from then on, though `set` takes
// no more than a `&self`: what a Cell<T> holds is a T and nothing that lives
// less long. And a LazyCell holds the closure that it is to be made by.

use std::cell::{Cell, LazyCell, OnceCell, RefCell};

fn set() {
    let cell = Cell::new("");
    {
        let text = String::from("ebb");
        cell.set(&text);
    }
    println!("{}", cell.get());
}

fn replaced() {
    let cell = RefCell::new("");
    {
        let text = String::from("ebb");
        cell.replace(&text);
    }
    println!("{:?}", cell);
}

fn set_once() {
    let cell = OnceCell::new();
    {
        let text = String::from("ebb");
        cell.set(&text[..]).unwrap();
    }
    println!("{:?}", cell.get());
}

fn made_by_a_closure() {
    let lazy;
    {
        let text = String::from("ebb");
        lazy = LazyCell::new(|| text.len());
    }
    println!("{}", *lazy);
}

fn main() {}
