// An array whose length is a parameter has no first element to speak of.

fn first<const N: usize>(row: &[u8; N]) -> u8 {
    let [first, ..] = row;
    *first
}

fn main() {
    println!("{}", first(&[1, 2]));
}
