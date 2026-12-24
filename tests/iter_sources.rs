// Iterators made from nothing but a value or a closure: std::iter's once, repeat,
// repeat_with, empty, from_fn and successors.
use std::iter;
use std::iter::{from_fn, successors};

fn hailstones(start: u64) -> impl Iterator<Item = u64> {
    successors(Some(start), |&n| match n {
        1 => None,
        n if n % 2 == 0 => Some(n / 2),
        n => Some(3 * n + 1),
    })
}

fn countdown(from: u32) -> impl Iterator<Item = u32> {
    let mut left = from;
    iter::from_fn(move || {
        if left == 0 {
            None
        } else {
            left -= 1;
            Some(left + 1)
        }
    })
}

fn main() {
    // once: a single item, to chain with others
    let framed: Vec<i32> = iter::once(0).chain(vec![4, 5]).chain(iter::once(9)).collect();
    println!("{:?}", framed);
    let mut lone = std::iter::once("mast");
    println!("{:?} {:?}", lone.next(), lone.next());
    println!("{:?}", iter::once('x').rev().collect::<String>());

    // repeat: the same item for ever, so something else has to say when to stop
    let dashes: String = iter::repeat('-').take(6).collect();
    println!("{}", dashes);
    let padded: Vec<(u8, &str)> = [1u8, 2, 3].into_iter().zip(iter::repeat("knot")).collect();
    println!("{:?}", padded);
    // each one is a clone: changing one leaves the others alone
    let mut bins: Vec<Vec<u32>> = iter::repeat(vec![1]).take(3).collect();
    bins[1].push(7);
    bins[2].clear();
    println!("{:?}", bins);
    let mut row: Vec<String> = iter::repeat(String::from("ab")).take(2).collect();
    row[0].push('c');
    println!("{:?}", row);

    // repeat_with: a closure makes each item afresh
    let mut seed = 1u32;
    let doubling: Vec<u32> = iter::repeat_with(|| {
        seed *= 2;
        seed
    })
    .take(5)
    .collect();
    println!("{:?} {}", doubling, seed);

    // empty: no items, of whatever type is wanted
    let none: Vec<f64> = iter::empty().collect();
    println!("{:?} {}", none, iter::empty::<u8>().count());
    let extra: Box<dyn Iterator<Item = u32>> =
        if seed > 100 { Box::new(iter::once(seed)) } else { Box::new(iter::empty()) };
    println!("{:?}", doubling.iter().copied().chain(extra).last());

    // from_fn: the closure is asked for each item, until it says None
    println!("{:?}", countdown(4).collect::<Vec<_>>());
    let mut words = "tar pitch oakum".split(' ');
    let lengths: Vec<usize> = from_fn(|| words.next().map(|w| w.len())).collect();
    println!("{:?}", lengths);
    let mut state = (0u32, 1u32);
    let fib = iter::from_fn(|| {
        let now = state.0;
        state = (state.1, state.0 + state.1);
        Some(now)
    });
    println!("{:?}", fib.skip(5).step_by(2).take(4).collect::<Vec<_>>());

    // successors: each item is worked out from the one before
    println!("{:?}", hailstones(6).collect::<Vec<_>>());
    let powers: Vec<u32> = successors(Some(1u32), |n| n.checked_mul(10)).collect();
    println!("{:?}", powers);
    println!("{}", successors(None::<i32>, |n| Some(n + 1)).count());
    let halves = successors(Some(String::from("mainsail")), |s| {
        let half = &s[..s.len() / 2];
        if half.is_empty() {
            None
        } else {
            Some(half.to_string())
        }
    });
    println!("{:?}", halves.collect::<Vec<_>>());
    // the closure is called as an item is handed out, to have the next one ready
    let mut calls = 0;
    {
        let mut steps = successors(Some(1), |n| {
            calls += 1;
            Some(n + 1)
        });
        steps.next();
        steps.next();
    }
    println!("{}", calls);
}
