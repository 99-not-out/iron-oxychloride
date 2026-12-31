// What has no LowerHex, Binary or LowerExp is not put in the braces that ask
// for it; nor is a type parameter that nobody promised it of.

struct Peg;

fn in_capitals<T: std::fmt::Display>(value: T) -> String {
    format!("{:X}", value)
}

fn main() {
    println!("{:x}", Peg);
    println!("{:b} {:e}", 1.5f32, "a");
    println!("{}", in_capitals(1));
}
