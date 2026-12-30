// A reader or a writer is handed on by a function that is generic over it: as
// itself, lent, and lent again (`&mut R`, where R is a `&mut File` already). What
// was only lent is its owner's still, to use and to drop.

use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};
use std::rc::Rc;
struct Tap { left: usize, mark: Rc<String> }
impl Drop for Tap { fn drop(&mut self) { println!("drop {}", self.mark); } }
impl Read for Tap {
    fn read(&mut self, to: &mut [u8]) -> io::Result<usize> {
        let n = self.left.min(to.len()).min(3);
        for at in 0..n { to[at] = b'a'; }
        self.left -= n;
        Ok(n)
    }
}
struct Sink(Vec<u8>);
impl Drop for Sink { fn drop(&mut self) { println!("sink {:?}", self.0); } }
impl Write for Sink {
    fn write(&mut self, from: &[u8]) -> io::Result<usize> { self.0.extend_from_slice(from); Ok(from.len()) }
    fn flush(&mut self) -> io::Result<()> { Ok(()) }
}
fn through(r: &mut dyn Read) -> usize { let mut s = String::new(); r.read_to_string(&mut s).unwrap(); s.len() }
fn copied<R: Read, W: Write>(mut r: R, mut w: W) -> u64 { io::copy(&mut r, &mut w).unwrap() }
fn main() -> io::Result<()> {
    let mark = Rc::new(String::from("m"));
    let mut tap = Tap { left: 7, mark: Rc::clone(&mark) };
    let mut out = Sink(Vec::new());
    println!("{}", io::copy(&mut tap, &mut out)?);
    println!("still {} {}", tap.left, Rc::strong_count(&mark));
    tap.left = 4;
    println!("{}", through(&mut tap));
    tap.left = 4;
    println!("{:?}", io::read_to_string(&mut tap)?);
    tap.left = 4;
    { let mut lines = BufReader::new(&mut tap); let mut s = String::new(); lines.read_line(&mut s)?; println!("{s}"); }
    println!("after {}", Rc::strong_count(&mark));
    { let mut w = BufWriter::new(&mut out); w.write_all(b"xy")?; w.flush()?; }
    println!("{}", copied(&mut tap, &mut out));
    println!("{}", copied("abc".as_bytes(), Vec::new()));
    let mut boxed: Box<dyn Read> = Box::new(Tap { left: 2, mark: Rc::new("boxed".to_string()) });
    println!("{}", io::copy(&mut boxed, &mut Vec::new())?);
    println!("{:?}", io::read_to_string(boxed)?);
    println!("{:?}", io::read_to_string(Tap { left: 5, mark: Rc::new("gone".into()) })?);
    let mut b = "left over".as_bytes();
    { let mut r = BufReader::new(&mut b); let mut s = String::new(); r.read_to_string(&mut s)?; println!("{:?}", s); }
    println!("{}", b.len());
    let mut bytes = "one\ntwo".as_bytes();
    println!("{}", through(&mut bytes));
    println!("{}", bytes.len());
    let inner = BufWriter::new(Sink(vec![1])).into_inner().map_err(|_| io::Error::other("x"))?;
    println!("{:?}", inner.0);
    let held = BufReader::new(Tap { left: 5, mark: Rc::new("held".into()) }).into_inner();
    println!("{}", held.left);

    let at = std::env::temp_dir().join(format!("clrust-lent-twice-{}", std::process::id()));
    let mut file = File::create(&at)?;
    println!("{}", copied("on disk".as_bytes(), &mut file));
    println!("{}", copied(&mut " and on".as_bytes(), &file));
    println!("{}", copied(&mut File::open(&at)?, &mut Vec::new()));
    println!("{:?}", io::read_to_string(&mut &mut File::open(&at)?)?);
    fs::remove_file(&at)?;
    Ok(())
}
