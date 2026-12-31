// edition:2024
// A `let` that stands where a condition cannot have one.
fn main() {
    let depth = Some(3);
    if (let Some(n) = depth) && true {
        println!("in brackets");
    }
}
