// A reader that never ends, and one reader after another.
use std::io::{self, BufRead, BufReader, Cursor, Read};

fn main() -> io::Result<()> {
    let mut row = [0_u8; 5];
    io::repeat(b'~').read_exact(&mut row)?;
    println!("{}", String::from_utf8_lossy(&row));
    let mut few = Vec::new();
    println!("{} {:?}", io::repeat(7).take(3).read_to_end(&mut few)?, few);

    let mut both = Cursor::new("fore ").chain(&b"and aft"[..]);
    let mut first = [0; 3];
    both.read_exact(&mut first)?;
    let mut rest = String::new();
    both.read_to_string(&mut rest)?;
    println!("{first:?} {rest}");

    let pages = BufReader::new("one\ntw".as_bytes()).chain("o\nthree".as_bytes());
    for line in pages.lines() {
        println!("{}", line?);
    }
    let (left, right) = Cursor::new([1, 2]).chain(io::empty()).into_inner();
    println!("{} {right:?}", left.position());

    let mut out = Vec::new();
    let dashes = io::repeat(b'-').take(4);
    io::copy(&mut b"xy".chain(dashes), &mut out)?;
    println!("{}", String::from_utf8_lossy(&out));
    let nested: Box<dyn Read> = Box::new(io::empty().chain(b"a".chain(Cursor::new("b"))));
    println!("{}", io::read_to_string(nested)?);
    println!("{:?}", io::repeat(1).chain(io::empty()));
    Ok(())
}
