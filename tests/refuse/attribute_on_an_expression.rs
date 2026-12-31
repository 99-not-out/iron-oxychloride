// An attribute may stand on an element of a list, and on no other expression.
fn main() {
    let lit = #[cfg(all())]
    true;
    println!("{lit}");
}
