// A BinaryHeap hands back the greatest of what it holds. What order it keeps the rest in
// shows in `iter`, `into_vec` and `{:?}`, and in which of two equals comes out first.

use std::cmp::{Ordering, Reverse};
use std::collections::BinaryHeap;

// urgency alone decides: two jobs as urgent as each other are equal to the heap
#[derive(Debug, Clone)]
struct Job {
    name: &'static str,
    urgency: u8,
}

impl Ord for Job {
    fn cmp(&self, other: &Self) -> Ordering {
        self.urgency.cmp(&other.urgency)
    }
}

impl PartialOrd for Job {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl PartialEq for Job {
    fn eq(&self, other: &Self) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}

impl Eq for Job {}

fn job(urgency: u8, name: &'static str) -> Job {
    Job { urgency, name }
}

#[derive(Debug, Clone, Default)]
struct Yard {
    waiting: BinaryHeap<u16>,
    name: String,
}

#[derive(PartialEq, Eq, PartialOrd, Ord)]
struct Crate(u8);

impl Drop for Crate {
    fn drop(&mut self) {
        println!("    crate {} gone", self.0);
    }
}

fn names(heap: &BinaryHeap<Job>) -> Vec<&'static str> {
    heap.iter().map(|job| job.name).collect()
}

fn main() {
    println!("numbers");
    let mut heap = BinaryHeap::new();
    println!("{:?} {} {}", heap.peek(), heap.len(), heap.is_empty());
    for n in [5, 1, 8, 3, 9, 2, 8, 7] {
        heap.push(n);
    }
    println!("{:?} {} {}", heap.peek(), heap.len(), heap.is_empty());
    println!("{:?}", heap);
    println!("{:?}", heap.iter().collect::<Vec<_>>());
    println!("{:?}", heap.as_slice());
    let mut seen = Vec::new();
    for n in &heap {
        seen.push(*n * 2);
    }
    println!("{:?}", seen);
    let copy = heap.clone();
    println!("{:?} {:?} {:?}", heap.pop(), heap.pop(), heap.pop());
    println!("{:?}", heap);
    println!("{:?} {:?}", copy.into_vec(), heap.clone().into_sorted_vec());
    let mut out = Vec::new();
    while let Some(top) = heap.pop() {
        out.push(top);
    }
    println!("{:?} {:?} {:?}", out, heap.pop(), heap);

    println!("made of what there is");
    let from_vec = BinaryHeap::from(vec![4, 9, 1, 7, 3, 8, 2, 6, 5]);
    println!("{:?}", from_vec);
    let from_array = BinaryHeap::from([3, 1, 4, 1, 5, 9, 2, 6]);
    println!("{:?}", from_array);
    let collected: BinaryHeap<char> = "heapsort".chars().collect();
    println!("{:?}", collected);
    let gathered = BinaryHeap::from_iter((1..=10).map(|n| n * n % 11));
    println!("{:?} {:?}", gathered, gathered.iter().max());
    let back: Vec<i32> = from_vec.into();
    println!("{:?} {:?}", back, Vec::from(from_array));
    println!("{:?}", collected.into_iter().rev().collect::<String>());
    println!("{:?}", gathered.into_sorted_vec());

    println!("equals");
    let mut jobs = BinaryHeap::new();
    for (urgency, name) in [(2, "caulk"), (5, "pump"), (2, "paint"), (5, "splice"), (1, "sweep"), (5, "reef"), (2, "scrub")] {
        jobs.push(job(urgency, name));
    }
    println!("{:?}", names(&jobs));
    println!("{:?}", jobs.peek().map(|job| job.name));
    let mut order = Vec::new();
    while let Some(next) = jobs.pop() {
        order.push(next.name);
    }
    println!("{:?}", order);
    let rebuilt = BinaryHeap::from(vec![job(3, "a"), job(3, "b"), job(3, "c"), job(4, "d"), job(3, "e"), job(4, "f")]);
    println!("{:?}", names(&rebuilt));
    println!("{:?}", rebuilt.into_sorted_vec().iter().map(|job| job.name).collect::<Vec<_>>());

    println!("more at once");
    let mut few = BinaryHeap::from(vec![job(6, "a"), job(2, "b")]);
    few.extend([job(4, "c"), job(6, "d"), job(1, "e"), job(6, "f"), job(9, "g")]);
    println!("{:?}", names(&few));
    let mut many: BinaryHeap<Job> = (0..12).map(|n| job(n % 4, "m")).collect();
    many.extend([job(3, "x"), job(0, "y")]);
    println!("{:?}", many.iter().map(|job| (job.urgency, job.name)).collect::<Vec<_>>());
    let mut short = BinaryHeap::from(vec![job(1, "s")]);
    let mut long = BinaryHeap::from(vec![job(7, "p"), job(3, "q"), job(7, "r"), job(5, "t")]);
    short.append(&mut long);
    println!("{:?} {}", names(&short), long.len());
    long.push(job(2, "u"));
    short.append(&mut long);
    println!("{:?} {:?}", names(&short), long);
    // a short tail is sifted up, one of it at a time: here the 6 goes up before the 7 is looked at
    let mut slack = BinaryHeap::from(vec![9, 5, 8]);
    slack.extend([6, 7]);
    println!("{:?}", slack.into_vec());
    // a long tail on a long heap: a heap is made of the lot again, and it shows
    let mut seed = 7u32;
    let mut numbers = move || {
        seed = (seed * 1103 + 12347) % 65521;
        seed % 1000
    };
    let mut big: BinaryHeap<u32> = (0..32).map(|_| numbers()).collect();
    big.extend((0..32).map(|_| numbers()));
    println!("{:?}", big.into_vec());
    let mut huge: BinaryHeap<u32> = (0..2000).map(|_| numbers()).collect();
    huge.extend((0..470).map(|_| numbers()));
    let order = huge.into_vec();
    println!("{:?} {}", &order[..8], order.iter().fold(0u64, |sum, n| (sum * 31 + *n as u64) % 1_000_000_007));
    short.retain(|job| job.name != "p" && job.urgency != 5);
    println!("{:?}", names(&short));
    short.retain(|_| true);
    println!("{:?}", names(&short));
    let drained: Vec<&str> = short.drain().map(|job| job.name).collect();
    println!("{:?} {}", drained, short.is_empty());

    println!("the least first");
    let mut tides = BinaryHeap::new();
    for height in [41u32, 7, 23, 7, 58] {
        tides.push(Reverse(height));
    }
    println!("{:?}", tides.peek());
    println!("{:?}", tides);
    let mut rising = Vec::new();
    while let Some(Reverse(height)) = tides.pop() {
        rising.push(height);
    }
    println!("{:?}", rising);
    let mut calls: BinaryHeap<(Reverse<u8>, &str)> = BinaryHeap::new();
    calls.push((Reverse(3), "Lerwick"));
    calls.push((Reverse(1), "Wick"));
    calls.push((Reverse(3), "Stromness"));
    calls.push((Reverse(2), "Thurso"));
    while let Some((Reverse(day), port)) = calls.pop() {
        print!("{}:{} ", day, port);
    }
    println!();
    let mut routes: BinaryHeap<(u32, Vec<&str>)> = BinaryHeap::new();
    routes.push((30, vec!["a", "b"]));
    routes.push((30, vec!["a", "c"]));
    routes.push((12, vec!["z"]));
    println!("{:?}", routes.pop());
    println!("{:?}", routes.into_sorted_vec());

    println!("held in a struct");
    let mut yard = Yard::default();
    yard.name.push_str("north");
    yard.waiting.extend([30, 10, 20]);
    yard.waiting.push(25);
    let other = yard.clone();
    yard.waiting.pop();
    yard.waiting.clear();
    println!("{:?} {:?}", yard, other);
    let mut roomy: BinaryHeap<u8> = BinaryHeap::with_capacity(16);
    roomy.reserve(4);
    roomy.push(1);
    roomy.shrink_to_fit();
    println!("{:?} {}", roomy, roomy.capacity() >= 1);

    println!("what it owns");
    let mut hold = BinaryHeap::new();
    for n in [2, 9, 4, 7] {
        hold.push(Crate(n));
    }
    println!("  pop");
    let top = hold.pop();
    println!("  {}", top.map(|c| c.0).unwrap_or(0));
    println!("  retain");
    hold.retain(|c| c.0 != 4);
    println!("  push");
    hold.push(Crate(1));
    hold.push(Crate(8));
    println!("  clear");
    hold.clear();
    hold.push(Crate(3));
    hold.push(Crate(6));
    hold.push(Crate(5));
    println!("  end");

    println!("many");
    let mut state = 12345u32;
    let mut bulk = BinaryHeap::new();
    for _ in 0..600 {
        state = state.wrapping_mul(1103515245).wrapping_add(12345);
        bulk.push((state >> 16) % 97);
        if state % 5 == 0 {
            bulk.pop();
        }
    }
    let laid_out = bulk.iter().enumerate().fold(0u64, |sum, (at, n)| (sum * 31 + at as u64 * *n as u64) % 1_000_003);
    println!("{} {:?} {}", bulk.len(), bulk.peek(), laid_out);
    let sorted = bulk.clone().into_sorted_vec();
    println!("{} {:?} {:?}", sorted.windows(2).all(|pair| pair[0] <= pair[1]), sorted.first(), sorted.last());
    let mut falling = Vec::new();
    while let Some(n) = bulk.pop() {
        falling.push(n);
    }
    println!("{} {}", falling.windows(2).all(|pair| pair[0] >= pair[1]), falling.len());
}
