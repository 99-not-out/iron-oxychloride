// What the system's error numbers mean to std::io, number by number. These
// are the numbers of macOS, where the expected output was recorded: another
// system numbers its errors differently.

use std::io::{self, ErrorKind};

fn main() {
    let mut unsorted = Vec::new();
    for code in 1..=110 {
        let kind = io::Error::from_raw_os_error(code).kind();
        if kind.to_string() == "uncategorized error" {
            unsorted.push(code);
        } else {
            println!("{:3} {:?}: {}", code, kind, kind);
        }
    }
    println!("of no kind in particular: {:?}", unsorted);
    println!("{:?}", io::Error::from_raw_os_error(unsorted[0]).kind());

    // the kinds that no number stands for
    for kind in [ErrorKind::InvalidData, ErrorKind::WriteZero, ErrorKind::UnexpectedEof, ErrorKind::Other] {
        println!("{:?}: {}", kind, kind);
        println!("    {:?}", io::Error::from(kind));
    }

    // a number says what happened in the system's own words
    for code in [1, 9, 28, 62, 0, 107, 5000] {
        let e = io::Error::from_raw_os_error(code);
        println!("{} / {:?}", e, e.raw_os_error());
    }
}
