// A struct that is assigned to cannot take the rest of its fields from a value.

struct Mooring {
    chain: u32,
    depth: u32,
}

fn main() {
    let laid = Mooring { chain: 40, depth: 9 };
    let other = Mooring { chain: 1, depth: 2 };
    let chain;
    Mooring { chain, ..other } = laid;
    println!("{chain}");
}
