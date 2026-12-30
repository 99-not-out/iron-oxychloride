// What a queue, a list and a heap have, named by the path of the type: handed
// over as a value, and called with what it is a method of first.

use std::collections::{BinaryHeap, LinkedList, VecDeque};

fn main() {
    let lines = vec![VecDeque::from([1, 2]), VecDeque::new()];
    println!("{:?}", lines.iter().map(VecDeque::len).collect::<Vec<_>>());
    println!("{:?}", lines.iter().map(VecDeque::front).collect::<Vec<_>>());
    println!("{}", lines.iter().filter(|q| !VecDeque::is_empty(q)).count());
    let mut line = lines.into_iter().next().unwrap();
    VecDeque::push_front(&mut line, 0);
    VecDeque::<i32>::rotate_left(&mut line, 1);
    println!("{:?}", line);
    println!("{:?}", VecDeque::pop_back(&mut line));

    let mut chain = LinkedList::from(['a', 'b']);
    let take: fn(&mut LinkedList<char>) -> Option<char> = LinkedList::pop_front;
    println!("{:?} {:?}", take(&mut chain), LinkedList::back(&chain));

    let heaps = vec![BinaryHeap::from([2, 3, 1]), BinaryHeap::from([5])];
    println!("{:?}", heaps.iter().filter_map(BinaryHeap::peek).max());
    let rows: Vec<Vec<i32>> = heaps.into_iter().map(BinaryHeap::into_sorted_vec).collect();
    println!("{:?}", rows);
    let make: fn() -> BinaryHeap<u8> = BinaryHeap::new;
    println!("{}", make().len());
    println!("{}", BinaryHeap::<f64>::new().is_empty());
}
