// Two are asked for, of an array that has as many as a parameter says.

fn both<const N: usize>(row: [u8; N]) -> u8 {
    let [a, b] = row;
    a + b
}

fn main() {
    println!("{}", both([1, 2]));
}
