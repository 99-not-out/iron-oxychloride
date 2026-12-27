// Two iterators compared: item by item, and then by which runs out first.

use std::cmp::Ordering;

#[derive(Debug, PartialEq, PartialOrd, Clone, Copy)]
struct Grade(u8);

fn same_letters(a: &str, b: &str) -> bool {
    a.chars().map(|c| c.to_ascii_lowercase()).eq(b.chars().map(|c| c.to_ascii_lowercase()))
}

fn main() {
    let low = vec![1, 2, 3];
    let high = vec![1, 2, 4];
    let short = [1, 2];

    println!("{} {}", low.iter().eq(low.iter()), low.iter().eq(high.iter()));
    println!("{} {}", low.iter().eq(short.iter()), short.iter().eq(low.iter()));
    println!("{} {}", low.iter().ne(high.iter()), low.iter().ne(low.clone().iter()));
    println!("{} {}", low.iter().eq(&[1, 2, 3]), low.iter().copied().eq(1..4));
    println!("{} {}", low.clone().into_iter().eq(vec![1, 2, 3]), (0..0).eq(Vec::<i32>::new()));

    println!("{:?} {:?} {:?}", low.iter().cmp(high.iter()), high.iter().cmp(low.iter()), low.iter().cmp(low.iter()));
    println!("{:?} {:?}", low.iter().cmp(short.iter()), short.iter().cmp(low.iter()));
    println!("{} {} {} {}", low.iter().lt(high.iter()), low.iter().le(high.iter()), low.iter().gt(high.iter()), low.iter().ge(high.iter()));
    println!("{} {} {} {}", low.iter().lt(low.iter()), low.iter().le(low.iter()), low.iter().gt(low.iter()), low.iter().ge(low.iter()));
    println!("{} {}", short.iter().lt(low.iter()), low.iter().lt(short.iter()));

    let cold = [0.5, 1.5];
    let warm = [0.5, 2.5];
    let odd = [0.5, f64::NAN];
    println!("{:?} {:?}", cold.iter().partial_cmp(warm.iter()), warm.iter().partial_cmp(cold.iter()));
    println!("{:?} {:?}", cold.iter().partial_cmp(odd.iter()), odd.iter().partial_cmp(odd.iter()));
    println!("{} {} {}", cold.iter().lt(odd.iter()), cold.iter().ge(odd.iter()), odd.iter().eq(odd.iter()));
    println!("{:?}", [Grade(3), Grade(9)].iter().partial_cmp([Grade(3), Grade(7)].iter()));

    println!("{} {}", same_letters("Lisp", "lISP"), same_letters("Lisp", "Lips"));
    println!("{} {}", "abc".chars().lt("abd".chars()), "abc".bytes().rev().eq("cba".bytes()));
    println!("{:?}", "pear".chars().cmp("peach".chars()));
    let words = ["fig", "date"];
    println!("{}", words.iter().map(|w| w.len()).eq([3, 4]));
    let first = match low.iter().cmp(high.iter()) {
        Ordering::Less => "low",
        Ordering::Equal => "neither",
        Ordering::Greater => "high",
    };
    println!("{}", first);
}
