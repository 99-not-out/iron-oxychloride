// What a `hash` is handed has to be a hasher, and what is hashed has to be
// something that a `hash` was written for.

use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};

struct Plain(u8);

#[derive(Hash)]
struct Berth(u8);

fn feed(state: &mut impl Hasher) {
    state.write_u8(1);
}

fn main() {
    let mut not_one = 5u8;
    let mut text = String::new();
    let mut state = DefaultHasher::new();
    "tide".hash(&mut not_one);
    Berth(1).hash(&mut text);
    7u8.hash(&mut vec![1u8]);
    Plain(1).hash(&mut state);
    feed(&mut not_one);
    feed(&mut state);
    let boxed: Box<dyn Hasher> = Box::new(text);
    println!("{} {}", state.finish(), boxed.finish());
}
