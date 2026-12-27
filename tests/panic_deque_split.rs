// And is split no further along than its end.

use std::collections::VecDeque;

fn main() {
    let mut queue: VecDeque<i8> = (-2..3).collect();
    let tail = queue.split_off(5);
    println!("{:?} {:?}", queue, tail);
    let tail = queue.split_off(6);
    println!("{:?} {:?}", queue, tail);
}
