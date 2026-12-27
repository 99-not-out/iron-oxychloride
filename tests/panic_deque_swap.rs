// Two places of a VecDeque change over only if it has both.

use std::collections::VecDeque;

fn main() {
    let mut queue: VecDeque<&str> = VecDeque::from(vec!["a", "b", "c"]);
    queue.swap(0, 2);
    println!("{:?}", queue);
    let past = queue.len();
    queue.swap(1, past);
    println!("{:?}", queue);
}
