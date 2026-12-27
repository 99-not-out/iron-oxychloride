// Something can be put into a VecDeque at its end, and no further on.

use std::collections::VecDeque;

fn main() {
    let mut queue = VecDeque::from([1.5, 2.5]);
    queue.insert(2, 3.5);
    println!("{:?}", queue);
    queue.insert(5, 9.5);
    println!("{:?}", queue);
}
