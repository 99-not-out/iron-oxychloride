use std::collections::HashMap;

// Asking a map for what it does not hold, with [ ], stops the program.
fn main() {
    let mut depths: HashMap<&str, u32> = HashMap::new();
    depths.insert("bar", 3);
    depths.insert("spit", 7);
    for mark in ["spit", "bar", "wreck", "spit"] {
        println!("{} {}", mark, depths[mark]);
    }
}
