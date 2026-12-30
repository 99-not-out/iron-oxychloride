// Every method that a VecDeque, a LinkedList and a BinaryHeap have of their
// own, each called as a method; and what they do with what has a destructor,
// or an order of its own.

use std::cmp::Ordering;
use std::collections::{BinaryHeap, LinkedList, VecDeque};

#[derive(Debug, Clone, PartialEq)]
struct Pail(u8);

impl Drop for Pail {
    fn drop(&mut self) {
        println!("  emptied {}", self.0);
    }
}

// the least is the greatest
#[derive(Debug, Clone, PartialEq, Eq)]
struct Draught(u32, &'static str);

impl Ord for Draught {
    fn cmp(&self, other: &Self) -> Ordering {
        other.0.cmp(&self.0)
    }
}

impl PartialOrd for Draught {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

fn queues() {
    let mut q: VecDeque<i32> = VecDeque::new();
    println!("{} {:?}", q.is_empty(), q.front());
    println!("{:?}", q.pop_back());
    q.push_back(3);
    q.push_back(4);
    q.push_front(2);
    q.push_front(1);
    println!("{:?} {} {:?} {:?}", q, q.len(), q.front(), q.back());
    if let Some(x) = q.front_mut() {
        *x = 10;
    }
    if let Some(x) = q.back_mut() {
        *x += 36;
    }
    if let Some(x) = q.get_mut(1) {
        *x *= 10;
    }
    println!("{:?} {:?} {:?} {:?}", q, q.get(2), q.get(9), q.contains(&20));
    q.insert(1, 15);
    q.insert(5, 50);
    println!("{:?} {:?} {:?}", q.remove(0), q.remove(40), q);
    q.swap(0, 4);
    q.rotate_left(2);
    println!("{:?}", q);
    q.rotate_right(1);
    println!("{:?}", q);
    println!("{:?} {:?}", q.swap_remove_front(3), q);
    println!("{:?} {:?}", q.swap_remove_back(0), q);
    println!("{:?} {:?}", q.swap_remove_back(7), q.swap_remove_front(7));
    q.resize(5, 7);
    println!("{:?}", q);
    q.resize(4, 0);
    q.retain(|x| *x != 7);
    println!("{:?}", q);

    let mut more: VecDeque<i32> = (1..=6).collect();
    q.append(&mut more);
    println!("{:?} {:?}", q, more);
    let tail = q.split_off(4);
    println!("{:?} {:?}", q, tail);
    let mut tail = tail;
    println!("{:?}", tail.range(1..).collect::<Vec<_>>());
    for x in tail.range_mut(..2) {
        *x += 100;
    }
    println!("{:?} {:?}", tail, tail.iter().rev().collect::<Vec<_>>());
    for x in tail.iter_mut() {
        *x -= 1;
    }
    println!("{:?}", tail.drain(1..3).collect::<Vec<_>>());
    println!("{:?}", tail);
    tail.extend([9, 8, 7]);
    tail.extend(&[6, 5]);
    tail.make_contiguous().sort();
    println!("{:?} {:?} {:?}", tail, tail.binary_search(&8), tail.binary_search(&100));
    let (one, two) = tail.as_slices();
    println!("{}", one.len() + two.len());
    let (one, _) = tail.as_mut_slices();
    one[0] = 0;
    tail.truncate(3);
    println!("{:?} {:?}", tail, tail.clone().into_iter().map(|x| x * 2).collect::<Vec<_>>());

    let mut roomy: VecDeque<u8> = VecDeque::with_capacity(10);
    println!("{}", roomy.capacity() >= 10);
    roomy.reserve(20);
    roomy.reserve_exact(20);
    println!("{}", roomy.capacity() >= 20);
    roomy.shrink_to(1);
    roomy.shrink_to_fit();
    roomy.push_back(1);
    roomy.clear();
    println!("{:?} {:?}", roomy, roomy.len());
}

fn lists() {
    let mut l: LinkedList<String> = LinkedList::new();
    println!("{} {:?}", l.is_empty(), l.front());
    println!("{:?}", l.pop_front());
    l.push_back("neap".to_string());
    l.push_back("ebb".to_string());
    l.push_front("spring".to_string());
    println!("{:?} {} {:?} {:?}", l, l.len(), l.front(), l.back());
    if let Some(s) = l.front_mut() {
        s.push('!');
    }
    if let Some(s) = l.back_mut() {
        s.insert(0, '~');
    }
    for s in l.iter_mut() {
        s.push('.');
    }
    println!("{:?} {}", l, l.contains(&"neap.".to_string()));
    let mut tail = l.split_off(1);
    println!("{:?} {:?}", l, tail);
    l.append(&mut tail);
    println!("{:?} {:?}", l, tail);
    l.extend(vec!["slack".to_string()]);
    println!("{:?} {:?}", l.pop_back(), l.iter().map(|s| s.len()).collect::<Vec<_>>());
    println!("{:?}", l.into_iter().collect::<Vec<_>>());
    let mut gone = LinkedList::from([1, 2]);
    gone.clear();
    println!("{:?}", gone);
}

fn heaps() {
    let mut h: BinaryHeap<i32> = BinaryHeap::new();
    println!("{} {:?}", h.is_empty(), h.peek());
    println!("{:?}", h.pop());
    for x in [5, 1, 8, 3] {
        h.push(x);
    }
    println!("{} {:?}", h.len(), h.peek());
    println!("{:?}", h.pop());
    let mut other = BinaryHeap::from(vec![9, 2]);
    h.append(&mut other);
    println!("{} {:?}", other.len(), h.peek());
    h.retain(|x| x % 2 == 1);
    let mut row = h.as_slice().to_vec();
    row.sort();
    println!("{:?} {}", row, h.iter().sum::<i32>());
    h.extend([4, 4]);
    println!("{:?}", h.clone().into_sorted_vec());
    let mut all = h.clone().into_vec();
    all.sort();
    println!("{:?}", all);
    let mut out: Vec<i32> = h.drain().collect();
    out.sort();
    println!("{:?} {}", out, h.len());
    let mut roomy: BinaryHeap<u8> = BinaryHeap::with_capacity(4);
    println!("{}", roomy.capacity() >= 4);
    roomy.reserve(9);
    roomy.reserve_exact(9);
    roomy.shrink_to(2);
    roomy.shrink_to_fit();
    roomy.push(1);
    roomy.clear();
    println!("{:?}", roomy.into_iter().next());

    let mut order = BinaryHeap::new();
    order.push(Draught(4, "four"));
    order.push(Draught(2, "two"));
    order.push(Draught(3, "three"));
    println!("{:?}", order.peek());
    order.append(&mut BinaryHeap::from([Draught(1, "one")]));
    order.retain(|d| d.0 != 2);
    println!("{:?}", order.pop());
    println!("{:?}", order.into_sorted_vec());
}

fn destructors() {
    let mut q: VecDeque<Pail> = (1..=8).map(Pail).collect();
    println!("truncate");
    q.truncate(6);
    println!("retain");
    q.retain(|p| p.0 % 3 != 0);
    println!("resize {:?}", q);
    q.resize(3, Pail(90));
    println!("remove");
    q.remove(0);
    println!("clear");
    q.clear();
    println!("list");
    let mut l: LinkedList<Pail> = LinkedList::new();
    l.push_back(Pail(20));
    l.push_back(Pail(21));
    l.pop_front();
    println!("clear");
    l.clear();
    println!("over");
}

fn first_of(q: &VecDeque<String>) -> &str {
    q.front().map(|s| s.as_str()).unwrap_or("none")
}

fn next_of<T: Ord + Clone>(h: &mut BinaryHeap<T>, x: T) -> Option<T> {
    h.push(x);
    h.peek().cloned()
}

fn main() {
    queues();
    lists();
    heaps();
    destructors();
    println!("{}", first_of(&VecDeque::from(["lead".to_string()])));
    println!("{:?}", next_of(&mut BinaryHeap::from([1, 2]), 7));
}
