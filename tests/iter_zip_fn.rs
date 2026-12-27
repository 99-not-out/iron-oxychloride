// std::iter::zip takes anything that can be gone through, on both sides.

use std::iter::zip;

fn main() {
    let names = vec!["ash", "birch", "cedar"];
    let heights = [12, 30, 25];
    for (name, height) in zip(&names, heights) {
        println!("{name}: {height}");
    }
    let numbered: Vec<(usize, char)> = std::iter::zip(1.., "xyz".chars()).collect();
    println!("{:?}", numbered);
    let short: Vec<(i32, i32)> = zip(0..10, vec![7, 8]).collect();
    println!("{:?}", short);
    let kept = 3..6;
    let total: i32 = zip(kept, names.iter().map(|name| name.len() as i32)).map(|(a, b)| a * b).sum();
    println!("{total}");
    let mut backwards = zip(0..3, 5..8).rev();
    println!("{:?} {:?}", backwards.next(), backwards.len());
}
