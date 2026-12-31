// A type that derefs to itself is gone through for ever: rustc gives up.
use std::ops::Deref;

struct Mirror;

impl Mirror {
    fn look(&self) -> u8 {
        1
    }
}

impl Deref for Mirror {
    type Target = Mirror;
    fn deref(&self) -> &Mirror {
        self
    }
}

fn main() {
    let mirror = Mirror;
    println!("{}", mirror.look());
}
