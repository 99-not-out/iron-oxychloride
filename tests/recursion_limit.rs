// A macro may call itself 128 deep, and no deeper unless the crate says so:
// this one says so, and pays out a cable of 150 links one link at a time.

#![recursion_limit = "200"]

macro_rules! links {
    () => {
        0u32
    };
    ($link:tt $($rest:tt)*) => {
        1u32 + links!($($rest)*)
    };
}

fn main() {
    let cable = links!(o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o o);
    println!("{} links paid out", cable);
}
