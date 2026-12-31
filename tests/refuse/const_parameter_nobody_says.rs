// Nothing in a call may say what a const parameter is: then the call has to.

fn zeros<const N: usize>() -> [u8; N] {
    [0; N]
}

fn reads<const MORE: bool>(from: &str) -> usize {
    if MORE { from.len() } else { 0 }
}

fn handed_on() -> usize {
    zeros().len()
}

fn not_told() -> usize {
    reads("shelf")
}

fn main() {
    println!("{} {}", handed_on(), not_told());
    println!("{} {}", zeros::<2>().len(), reads::<true>("shelf"));
}
