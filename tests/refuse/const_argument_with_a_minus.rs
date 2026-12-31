// A number that is never less than none takes no minus.

fn zeros<const N: usize>() -> [u8; N] {
    [0; N]
}

fn main() {
    println!("{:?}", zeros::<-3>());
}
