// What the number of a variant may not be: what another has, more than there
// is room for, and what is no number of the type that the enum is.

const ONE: isize = 1;
const WIDE: i32 = 5;

enum Twice {
    A = 1,
    B = ONE,
}

#[repr(u8)]
enum Small {
    A = 254,
    B,
    C,
}

#[repr(u8)]
enum Typed {
    A = WIDE,
}

enum Told {
    A = "one",
}

fn main() {}
