//! A reader or a writer that is lent, and lent on by whoever it was lent to,
//! and only then made a trait object: what the last of them reads is read from
//! the first.

use std::io::{self, BufRead, BufReader, Read, Write};
fn of_dyn(r: &mut dyn Read) -> String {
    let mut t = String::new();
    r.take(5).read_to_string(&mut t).unwrap();
    let mut b = [0u8; 2];
    let n = r.read(&mut b).unwrap();
    format!("{t:?} then {:?}", &b[..n])
}
fn by<R: Read>(mut r: R) -> String {
    of_dyn(&mut r)
}
fn lines_dyn(r: &mut dyn BufRead) -> usize {
    let mut s = String::new();
    r.read_line(&mut s).unwrap()
}
fn lines<R: BufRead>(mut r: R) -> usize {
    lines_dyn(&mut r)
}
fn say_dyn(w: &mut dyn Write) {
    w.write_all(b"hello").unwrap();
    write!(w, " {}", 5).unwrap();
    w.flush().unwrap();
}
fn say<W: Write>(mut w: W) {
    say_dyn(&mut w)
}
struct Own(u8);
impl Drop for Own {
    fn drop(&mut self) {
        println!("dropped at {}", self.0);
    }
}
impl Read for Own {
    fn read(&mut self, b: &mut [u8]) -> io::Result<usize> {
        if self.0 == 0 || b.is_empty() {
            return Ok(0);
        }
        self.0 -= 1;
        b[0] = b'a' + self.0;
        Ok(1)
    }
}
impl Write for Own {
    fn write(&mut self, b: &[u8]) -> io::Result<usize> {
        self.0 += b.len() as u8;
        Ok(b.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}
enum Either {
    A(Own),
    B,
}
impl Read for Either {
    fn read(&mut self, b: &mut [u8]) -> io::Result<usize> {
        match self {
            Either::A(o) => {
                let n = o.read(b)?;
                if n == 0 {
                    *self = Either::B
                }
                Ok(n)
            }
            Either::B => Ok(0),
        }
    }
}
fn main() {
    let mut c = io::Cursor::new(b"hello there\nyou".to_vec());
    println!("{}", by(&mut c));
    println!("{}", lines(&mut c));
    let mut f = BufReader::new(io::Cursor::new(b"HELLO THERE\nYOU".to_vec()));
    println!("{}", by(&mut f));
    println!("{}", lines(&mut &mut f));
    let mut s = &b"some bytes"[..];
    println!("{}", by(&mut s));
    println!("{:?}", s);
    let mut o = Own(9);
    println!("{}", by(&mut o));
    println!("{}", o.0);
    let mut b = Box::new(Own(8));
    println!("{}", by(&mut b));
    println!("{}", b.0);
    let mut e = Either::A(Own(6));
    println!("{}", by(&mut e));
    println!("{}", matches!(e, Either::B));
    println!("{}", by(&mut e));
    println!("{}", matches!(e, Either::B));
    let mut v = vec![];
    say(&mut v);
    say(&mut &mut v);
    println!("{:?}", String::from_utf8_lossy(&v));
    say(&mut o);
    println!("{}", o.0);
    let mut room = [0u8; 12];
    {
        let mut r = &mut room[..];
        say(&mut r);
        println!("{}", r.len());
    }
    println!("{:?}", room);
    println!("{:?}", by(&mut io::stdin()));
    println!("{:?}", by(&mut io::stdin().lock()));
}
