// A VecDeque has no element past its end to read.

use std::collections::VecDeque;

fn main() {
    let mut queue: VecDeque<u16> = VecDeque::from(vec![4, 5, 6]);
    queue.push_front(3);
    println!("{} {}", queue[0], queue[3]);
    let past = queue.len();
    println!("{}", queue[past]);
}
