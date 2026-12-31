// A number that is written for a const parameter has to be one of its type.

fn half<const N: u8>() -> u8 {
    N / 2
}

fn below<const N: i8>() -> i8 {
    N
}

fn more_than_a_byte() -> u8 {
    half::<256>()
}

fn less_than_a_byte() -> i8 {
    below::<-129>()
}

fn main() {
    println!("{} {}", more_than_a_byte(), less_than_a_byte());
    println!("{} {}", half::<255>(), below::<-128>());
}
