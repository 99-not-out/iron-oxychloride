// A range of chars with no end runs out at the last char there is. Rust works out the
// char after as it hands one out, and after char::MAX there is none: so the last one
// is never handed out.
fn main() {
    let mut tail = '\u{10fffd}'..;
    println!("{:?}", tail.next());
    println!("{:?}", tail.next());
    println!("{:?}", tail.next());
}
