// A `const { .. }` knows nothing of the variables around it.
fn main() {
    let width = 3;
    let doubled = const { width * 2 };
    println!("{doubled}");
    let own = const {
        let width = 5;
        width + 1
    };
    println!("{own}");
}
