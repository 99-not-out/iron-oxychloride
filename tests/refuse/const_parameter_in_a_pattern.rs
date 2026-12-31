// A const parameter is no pattern, though a constant is one: a `match` is
// worked out before it is known what the parameter stands for.

fn is_full<const N: usize>(n: usize) -> bool {
    match n {
        N => true,
        _ => false,
    }
}

fn is_within<const N: usize>(n: usize) -> bool {
    matches!(n, 0..=N)
}

fn named_again<const N: usize>() -> usize {
    let N = 3;
    2
}

fn main() {
    println!("{} {} {}", is_full::<3>(3), is_within::<3>(3), named_again::<1>());
}
