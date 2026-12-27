// A VecDeque is turned by no more places than it has.

use std::collections::VecDeque;

fn main() {
    let mut queue: VecDeque<u8> = (1..=4).collect();
    queue.rotate_left(4);
    queue.rotate_right(1);
    println!("{:?}", queue);
    let turns = queue.len() + 1;
    queue.rotate_left(turns);
    println!("{:?}", queue);
}
