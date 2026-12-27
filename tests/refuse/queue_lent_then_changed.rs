// What a queue lends is on loan like anything else, and a queue is moved like anything else.

use std::collections::{LinkedList, VecDeque};

fn drained(queue: VecDeque<String>) -> usize {
    queue.len()
}

fn main() {
    let mut line: VecDeque<String> = VecDeque::new();
    line.push_back(String::from("first"));
    let head = line.front();
    line.push_back(String::from("second"));
    println!("{:?}", head);

    let all = line.iter();
    line.clear();
    println!("{}", all.count());

    let n = drained(line);
    println!("{} {}", n, line.len());

    let mut chain = LinkedList::from([1, 2, 3]);
    let last = chain.back_mut();
    chain.push_front(0);
    println!("{:?}", last);

    let other = chain;
    for link in &chain {
        println!("{}", link);
    }
    println!("{}", other.len());

    let mut line: VecDeque<String> = VecDeque::from(vec![String::from("third")]);
    let slot = &line[0];
    line[0] = String::new();
    println!("{}", slot);
}
