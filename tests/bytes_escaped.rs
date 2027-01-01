// std::ascii::escape_default: bytes as they may be written in a program.

use std::ascii::{self, escape_default};

fn written(bytes: &[u8]) -> String {
    bytes
        .iter()
        .flat_map(|byte| escape_default(*byte))
        .map(char::from)
        .collect()
}

fn main() {
    println!("{}", written(b"tide 4\tknots\r\n"));
    println!("{}", written(b"\"it's\" a \\"));
    println!("{}", written(&[0, 7, 0x1f, 0x20, 0x7e, 0x7f, 0x80, 0xff]));
    println!("{}", written("caf\u{e9}".as_bytes()));

    // (which can be taken from either end, and says how many are left)
    let mut escape: ascii::EscapeDefault = escape_default(0x9a);
    println!("{}", escape.len());
    println!("{:?} {:?}", escape.next(), escape.next_back());
    println!("{:?}", escape.collect::<Vec<u8>>());
}
