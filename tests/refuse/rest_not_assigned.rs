// `..` with nothing after it, in a struct that is not assigned to.

struct Mooring {
    chain: u32,
    depth: u32,
}

fn main() {
    let laid = Mooring { chain: 40, .. };
    println!("{}", laid.chain + laid.depth);
}
