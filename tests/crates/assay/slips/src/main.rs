use acid::{Mistaken, Summed};

#[derive(Mistaken)]
struct A;

mod inner {
    acid::mistaken!(some of "these" words);
}

#[derive(Summed)]
struct Whole {
    a: u32,
    b: String,
}

acid::same! {
    fn twice(x: u32) -> u32 { x * "two" }
}

#[acid::same_item]
fn half(x: u32) -> u32 {
    x / 2.5
}

fn called() {
    let _ = acid::same!(halved(7));
}

fn doubled(whole: Whole) {
    let _ = acid::twice!(grouped whole);
}

fn main() {}
