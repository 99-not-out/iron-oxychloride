// A BinaryHeap that is lent cannot be changed while the loan is in use, and what is pushed
// onto one is gone from where it was.

use std::collections::BinaryHeap;

fn main() {
    let mut swell: BinaryHeap<String> = BinaryHeap::new();
    swell.push(String::from("long"));

    let top = swell.peek();
    swell.push(String::from("short"));
    println!("{:?}", top);

    let all = swell.iter();
    swell.pop();
    println!("{}", all.count());

    let gust = String::from("gust");
    swell.push(gust);
    println!("{}", gust);

    let seen = swell.as_slice();
    swell.clear();
    println!("{:?}", seen);

    let mut more = BinaryHeap::new();
    more.push(String::from("chop"));
    let first = more.peek();
    swell.append(&mut more);
    println!("{:?}", first);

    let sorted = swell.into_sorted_vec();
    println!("{} {}", sorted.len(), swell.len());

    let mut lulls: BinaryHeap<u8> = BinaryHeap::from([1, 2]);
    let draining = lulls.drain();
    lulls.push(3);
    println!("{}", draining.count());

    let mut calms: BinaryHeap<u8> = BinaryHeap::from([4, 5]);
    let longest = calms.iter().max();
    calms.retain(|n| *n > 4);
    println!("{:?}", longest);
    let kept = calms.into_vec();
    calms.push(6);
    println!("{:?}", kept);
}
