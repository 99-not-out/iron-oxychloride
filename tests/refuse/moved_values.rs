// A value is used after it was moved somewhere else. Rust refuses each of these functions.

#[derive(Debug)]
struct Crate {
    label: String,
    kilos: u32,
}

fn stow(c: Crate) -> u32 {
    c.kilos
}

fn weigh(c: &Crate) -> u32 {
    c.kilos
}

// moved into another variable
fn by_let() {
    let first = String::from("anchor");
    let second = first;
    println!("{} {}", first, second);
}

// moved into a function
fn by_call() {
    let c = Crate { label: String::from("rope"), kilos: 40 };
    let heavy = stow(c);
    println!("{} {}", heavy, weigh(&c));
}

// moved into a method that takes `self`
fn by_method() {
    let names = vec![String::from("bow"), String::from("stern")];
    let count = names.into_iter().count();
    println!("{} {}", count, names.len());
}

// moved into a struct
fn into_struct() {
    let label = String::from("tar");
    let c = Crate { label, kilos: 5 };
    println!("{} {:?}", label, c);
}

// moved into a vector
fn into_vec() {
    let line = String::from("halyard");
    let lines = vec![line];
    println!("{} {:?}", line.len(), lines);
}

// moved out as the value of a block
fn by_block() {
    let chart = vec![1, 2, 3];
    let kept = { chart };
    println!("{:?} {:?}", chart, kept);
}

// moved twice
fn twice() {
    let c = Crate { label: String::from("salt"), kilos: 12 };
    let a = stow(c);
    let b = stow(c);
    println!("{}", a + b);
}

// moved out as what the function returns, on one path
fn by_return(early: bool) -> Vec<u8> {
    let cargo = vec![7u8, 8];
    let copy = cargo;
    if early {
        return cargo;
    }
    copy
}

// moved into a tuple, then into a closure's argument
fn into_tuple() {
    let mast = String::from("mizzen");
    let pair = (mast, 3);
    let shout = |s: String| s.to_uppercase();
    println!("{} {:?}", shout(mast), pair);
}

fn main() {
    by_let();
    by_call();
    by_method();
    into_struct();
    into_vec();
    by_block();
    twice();
    println!("{:?}", by_return(true));
    into_tuple();
}
