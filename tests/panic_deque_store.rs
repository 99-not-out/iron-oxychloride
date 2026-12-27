// Nor one to write to.

use std::collections::VecDeque;

fn main() {
    let mut queue: VecDeque<char> = "abc".chars().collect();
    queue[2] = 'z';
    println!("{:?}", queue);
    let past = queue.len();
    queue[past] = 'q';
    println!("{:?}", queue);
}
