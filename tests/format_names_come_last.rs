// The arguments that are written after a format string are worked out before
// the variables that the string itself names are looked at, wherever in the
// string either is.

use std::mem;

fn turned(n: &mut i32) -> i32 {
    *n += 10;
    *n
}

fn main() {
    let mut depth = 4;
    println!("{depth} {}", mem::replace(&mut depth, 9));
    println!("{depth} {} {depth}", turned(&mut depth));
    let mut name = String::from("ebb");
    println!("{name} {:?} {name:>6}", name.pop());
    let mut tick = || {
        depth += 1;
        depth
    };
    let line = format!("{depth} {}", tick());
    println!("{line}");
    let mut left = vec![1, 2, 3];
    println!("{left:?} {:?} {}", left.pop(), left.len());
    let width = 5;
    println!("[{depth:width$}] {}", turned(&mut depth));
    println!("{depth} {depth}");
}
