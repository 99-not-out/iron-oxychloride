// Trees grown, weighed and thrown away: allocation, and a walk through
// boxes.

const DEPTH: u32 = 18;
const ROUNDS: u32 = 40;

struct Branch {
    left: Option<Box<Branch>>,
    right: Option<Box<Branch>>,
    weight: u32,
}

fn grow(depth: u32, weight: u32) -> Option<Box<Branch>> {
    if depth == 0 {
        return None;
    }
    Some(Box::new(Branch {
        left: grow(depth - 1, (weight * 2) % 1009),
        right: grow(depth - 1, (weight * 2 + 1) % 1009),
        weight,
    }))
}

fn weigh(branch: &Option<Box<Branch>>) -> u64 {
    match branch {
        None => 0,
        Some(b) => b.weight as u64 + weigh(&b.left) + weigh(&b.right),
    }
}

fn main() {
    let old = grow(DEPTH, 1);
    let mut total = 0u64;
    for round in 0..ROUNDS {
        let tree = grow(DEPTH, round + 2);
        total += weigh(&tree);
    }
    println!("{} {}", total, weigh(&old));
}
