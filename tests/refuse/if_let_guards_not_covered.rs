// edition:2024
// An arm with a condition may not be taken, whatever it asks: so it covers
// nothing. And what its condition binds is there in no other arm.

fn always(n: Option<u8>) -> u8 {
    match n {
        Some(n) if let m = n => m,
        None => 0,
    }
}

fn either(flag: bool) -> u8 {
    match flag {
        true if let Some(n) = Some(1) => n,
        false if let Some(n) = Some(2) => n,
    }
}

fn main() {
    println!("{} {}", always(None), either(true));
}
