// Bytes as they are written in a program; and the bytes of the system's text.

use std::ffi::{OsStr, OsString};

fn main() {
    for byte in [
        b'a', b'\n', b'\t', b'\r', b'\'', b'"', b'\\', 0, 0x1b, 0x7f, 0x80, 0xff,
    ] {
        println!("{} {}", byte.escape_ascii(), byte.escape_ascii().count());
    }
    let mut written = b'\n'.escape_ascii();
    println!(
        "{:?} {:?} {:?}",
        written.next(),
        written.len(),
        written.next_back()
    );
    println!("{}", b"tab\there\xffand \"quotes\"".escape_ascii());
    let row = [0u8, 65, 200];
    println!("{}", row[..2].escape_ascii().to_string());
    println!("{:?}", b"a\n".escape_ascii().collect::<Vec<u8>>());
    println!("{}", std::ascii::escape_default(b'\0'));

    let name = OsStr::new("h\u{e9}llo");
    println!(
        "{:?} {}",
        name.as_encoded_bytes(),
        name.as_encoded_bytes().starts_with(b"h")
    );
    println!("{:?}", OsString::from("ab").into_encoded_bytes());
    println!("{:?}", unsafe {
        OsStr::from_encoded_bytes_unchecked(b"cd")
    });
    println!("{:?}", unsafe {
        OsString::from_encoded_bytes_unchecked(vec![101, 102])
    });

    // what is empty, in a box
    let none: Box<[u8]> = Box::default();
    let nothing = Box::<str>::default();
    let held: Holding = Default::default();
    println!("{none:?} {nothing:?} {:?} {}", held.names, held.count);
}

#[derive(Default)]
struct Holding {
    names: Box<[String]>,
    count: u8,
}
