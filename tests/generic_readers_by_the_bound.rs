// A reader or a writer may have methods of its own that are called what Read or Write
// calls its: generic code knows the type by its bound, and calls the trait's, whether the
// type stands there itself, behind a `&mut`, in a Box, or under a trait above the bound.

use std::io::{self, BufRead, BufReader, Cursor, Read, Write};

struct Tape {
    left: Vec<u8>,
}

impl Tape {
    fn of(text: &str) -> Tape {
        Tape { left: text.as_bytes().to_vec() }
    }
    fn read_to_string(&mut self, into: &mut String) -> io::Result<usize> {
        into.push_str("the tape's own");
        Ok(0)
    }
}

impl Read for Tape {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = buf.len().min(self.left.len());
        for (slot, byte) in buf.iter_mut().zip(self.left.drain(..n)) {
            *slot = byte;
        }
        Ok(n)
    }
}

struct Slip {
    marks: Vec<u8>,
}

impl Slip {
    fn write(&mut self, _bytes: &[u8]) -> u8 {
        self.marks.push(b'?');
        9
    }
    fn write_all(&mut self, _bytes: &[u8]) -> io::Result<()> {
        self.marks.push(b'!');
        Ok(())
    }
    fn flush(&mut self) -> u8 {
        self.marks.push(b'~');
        8
    }
}

impl Write for Slip {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.marks.extend_from_slice(bytes);
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        self.marks.push(b'.');
        Ok(())
    }
}

fn all_of<R: Read>(mut from: R) -> String {
    let mut text = String::new();
    from.read_to_string(&mut text).unwrap();
    text
}

fn some_of<R: Read>(from: &mut R) -> Vec<u8> {
    let mut buf = [0u8; 4];
    let n = from.read(&mut buf).unwrap();
    buf[..n].to_vec()
}

fn noted<W: Write>(on: &mut W, what: &str) -> usize {
    let n = on.write(what.as_bytes()).unwrap();
    on.write_all(b"+").unwrap();
    on.flush().unwrap();
    n
}

fn noted_by_value<W: Write>(mut on: W, what: &str) {
    write!(on, "<{}>", what).unwrap();
    on.write_all(what.as_bytes()).unwrap();
    on.flush().unwrap();
}

fn lines_of<B: BufRead>(from: B) -> Vec<String> {
    from.lines().map(|line| line.unwrap()).collect()
}

trait Source: Read {
    fn whole(&mut self) -> String {
        let mut text = String::new();
        self.read_to_string(&mut text).unwrap();
        text
    }
}

impl Source for Tape {}

fn boxed(from: Box<dyn Read>) -> String {
    all_of(from)
}

fn main() {
    println!("{}", all_of(Tape::of("by value")));
    let mut tape = Tape::of("by a reference");
    println!("{}", all_of(&mut tape));
    let mut tape = Tape::of("some of it");
    println!("{:?} {:?}", some_of(&mut tape), some_of(&mut &mut tape));
    println!("{}", Tape::of("a supertrait").whole());
    println!("{}", boxed(Box::new(Tape::of("in a box"))));
    println!("{} {}", all_of(Cursor::new(b"a cursor".to_vec())), all_of(&b"a slice"[..]));
    println!("{:?}", lines_of(BufReader::new(Tape::of("one\ntwo"))));
    println!("{:?}", lines_of(Cursor::new("three\nfour")));

    let mut slip = Slip { marks: Vec::new() };
    println!("{} {}", slip.write(b"x"), slip.flush());
    println!("{}", noted(&mut slip, "seen"));
    println!("{}", noted(&mut &mut slip, "twice"));
    noted_by_value(&mut slip, "lent");
    println!("{}", String::from_utf8(slip.marks).unwrap());
    let mut bytes: Vec<u8> = Vec::new();
    noted(&mut bytes, "vec");
    noted_by_value(&mut bytes, "v");
    println!("{}", String::from_utf8(bytes).unwrap());
}
