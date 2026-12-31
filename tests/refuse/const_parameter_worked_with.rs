// Nothing can be made of a const parameter where a value stands among types.

struct Rack<const SLOTS: usize>;

fn longer<const N: usize>(from: [u8; N]) -> usize {
    let row = [0u8; N + 1];
    row.len() + from.len()
}

fn twice<const N: usize>() {
    let _rack = Rack::<{ N * 2 }>;
}

fn main() {
    println!("{}", longer([1, 2]));
    twice::<2>();
}
