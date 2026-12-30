// What a method of an iterator makes has to be said, and what it asks of the
// items has to be so.
use std::collections::HashMap;

fn gathered() {
    let depths = vec![4, 2];
    let made = depths.iter().map(|d| d + 1).collect();
}

fn summed() {
    let depths = vec![4, 2];
    let made = depths.iter().sum();
}

fn parted() {
    let depths = vec![4, 2];
    let (deep, shallow): (Vec<_>, Vec<_>) = depths.iter().partition(|d| **d > 2);
    let count: usize = deep.len();
}

fn not_pairs() {
    let depths = vec![4, 2];
    let made: HashMap<i32, i32> = depths.into_iter().collect();
}

fn flattened() {
    let depths = vec![4, 2];
    let made = depths.into_iter().flatten();
}

fn flat_mapped() {
    let depths = vec![4, 2];
    let made = depths.iter().flat_map(|d| d + 1);
}

fn main() {}
