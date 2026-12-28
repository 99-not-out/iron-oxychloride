// A literal that is cast is of the type that it is cast to, and has to fit
// it: rustc refuses each of these, and none is an i32 that is cut down to
// size when the program runs.

fn byte() -> u8 {
    256 as u8
}

fn signed() -> i8 {
    255 as i8
}

fn hex() -> u16 {
    0x1_0000 as u16
}

fn wide() -> u64 {
    18_446_744_073_709_551_616 as u64
}

// a number that is made a char is a u8
fn letter() -> char {
    300 as char
}

// and one that is made a float is an i32 first
fn float() -> f64 {
    5_000_000_000 as f64
}

fn main() {
    println!("{} {} {}", byte(), signed(), hex());
    println!("{} {} {}", wide(), letter(), float());
}
