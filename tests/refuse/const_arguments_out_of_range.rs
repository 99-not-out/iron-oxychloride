// What a const parameter is given has to fit its type, and so does each step
// on the way there.

struct Rack<const SLOTS: usize>;

fn half<const N: u8>() -> u8 {
    N / 2
}

fn more_than_a_byte() -> u8 {
    half::<{ 200 + 100 }>()
}

fn less_than_none() -> usize {
    [0u8; 2 - 3].len()
}

fn shared_among_none() {
    let _rack = Rack::<{ 12 / 0 }>;
}

fn main() {
    println!("{} {}", more_than_a_byte(), less_than_none());
    shared_among_none();
}
