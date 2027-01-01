// A 0 ends the text, and is not written in it: as it is, or by an escape.
fn main() {
    println!("{:?}", c"cast\0off");
    println!("{:?}", c"cast\x00off");
}
