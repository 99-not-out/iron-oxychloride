// A reader or a writer with a Drop: lent to whatever reads from it or writes to it, it stays
// open; given, it is shut when that is done with it.

use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};
use std::rc::Rc;

struct Tap {
    left: usize,
    mark: Rc<String>,
}

impl Drop for Tap {
    fn drop(&mut self) {
        println!("  the tap is shut with {} left", self.left);
    }
}

impl Read for Tap {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = self.left.min(buf.len()).min(4);
        for slot in buf.iter_mut().take(n) {
            *slot = b'w';
        }
        self.left -= n;
        Ok(n)
    }
}

// a reader that says what it is asked for: a buffer that is lent has to ask as the buffer would
struct Gauge {
    left: usize,
    mark: Rc<String>,
}

impl Read for Gauge {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = self.left.min(buf.len()).min(6);
        println!("    asked for {}, gives {}", buf.len(), n);
        for (i, slot) in buf.iter_mut().take(n).enumerate() {
            *slot = if (self.left - i) % 5 == 0 { b'\n' } else { b'g' };
        }
        self.left -= n;
        Ok(n)
    }
}

struct Butt {
    held: Vec<u8>,
}

impl Drop for Butt {
    fn drop(&mut self) {
        println!("  the butt is emptied of {}", self.held.len());
    }
}

impl Write for Butt {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.held.extend_from_slice(buf);
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        println!("    flushed with {} in it", self.held.len());
        Ok(())
    }
}

fn drain(mut from: impl Read) -> usize {
    let mut all = Vec::new();
    from.read_to_end(&mut all).unwrap();
    all.len()
}

fn pour(mut into: impl Write, what: &str) -> usize {
    into.write_all(what.as_bytes()).unwrap();
    into.flush().unwrap();
    what.len()
}

fn onto(mut from: impl Read, start: &str) -> String {
    let mut text = String::from(start);
    from.read_to_string(&mut text).unwrap();
    text
}

fn first_line(from: impl BufRead) -> String {
    let mut line = String::new();
    let mut from = from;
    from.read_line(&mut line).unwrap();
    line
}

fn through_a_buffer(from: impl Read) -> usize {
    let mut lines = BufReader::new(from);
    let mut text = String::new();
    lines.read_to_string(&mut text).unwrap();
    text.len()
}

fn boxed(left: usize, mark: &Rc<String>) -> Box<dyn Read> {
    Box::new(Tap { left, mark: Rc::clone(mark) })
}

fn main() {
    let mark = Rc::new(String::from("brass"));

    println!("lent to one that reads");
    let mut tap = Tap { left: 10, mark: Rc::clone(&mark) };
    println!("  {}", drain(&mut tap));
    println!("  {} left, {} hold the mark", tap.left, Rc::strong_count(&mark));
    tap.left = 7;
    println!("  {}", through_a_buffer(&mut tap));
    println!("  {} left, {} hold the mark", tap.left, Rc::strong_count(&mark));

    println!("given to one that reads");
    tap.left = 6;
    println!("  {}", drain(tap));
    println!("  {} holds the mark", Rc::strong_count(&mark));
    println!("  {}", through_a_buffer(Tap { left: 9, mark: Rc::clone(&mark) }));
    println!("  {} holds the mark", Rc::strong_count(&mark));

    println!("in a box");
    {
        let mut reader = boxed(3, &mark);
        let mut text = String::new();
        reader.read_to_string(&mut text).unwrap();
        println!("  {} and {} hold the mark", text, Rc::strong_count(&mark));
        let mut spare = Tap { left: 3, mark: Rc::clone(&mark) };
        let mut lent: Box<dyn Read + '_> = Box::new(&mut spare);
        let mut more = [0u8; 1];
        lent.read_exact(&mut more).unwrap();
        // a box of a reader is a reader, and can be given where one is wanted
        println!("  {} more", drain(lent));
        println!("  the spare has {} left", spare.left);
    }
    println!("  {} holds the mark", Rc::strong_count(&mark));

    println!("behind a buffer");
    {
        let mut lines = BufReader::new(Tap { left: 5, mark: Rc::clone(&mark) });
        let mut text = String::new();
        lines.read_to_string(&mut text).unwrap();
        println!("  {} read, {} hold the mark", text.len(), Rc::strong_count(&mark));
    }
    println!("  {} holds the mark", Rc::strong_count(&mark));
    {
        let mut own = Tap { left: 8, mark: Rc::clone(&mark) };
        let mut lines = BufReader::new(&mut own);
        println!("  {:?}", first_line(&mut lines));
        println!("  {:?}", first_line(lines));
        println!("  the buffer is gone, and {} hold the mark", Rc::strong_count(&mark));
        let back = BufReader::new(Tap { left: 1, mark: Rc::clone(&mark) }).into_inner();
        println!("  {} left in the one that came back", back.left);
    }
    println!("  {} holds the mark", Rc::strong_count(&mark));

    println!("a buffer that is lent reads as it would itself");
    {
        let mut lines = BufReader::new(Gauge { left: 20, mark: Rc::clone(&mark) });
        println!("  {:?}", first_line(&mut lines));
        println!("  {}", drain(&mut lines));
        let mut small = BufReader::with_capacity(4, Gauge { left: 9, mark: Rc::clone(&mark) });
        println!("  {:?}", onto(&mut small, "so far: "));
        println!("  {} hold the mark", Rc::strong_count(&mark));
    }
    println!("  {} holds the mark", Rc::strong_count(&mark));

    println!("a writer");
    let mut butt = Butt { held: Vec::new() };
    println!("  {}", pour(&mut butt, "rain"));
    println!("  {}", pour(&mut butt, "water"));
    println!("  {}", pour(BufWriter::new(&mut butt), "mist"));
    println!("  {} held", butt.held.len());
    println!("  {}", pour(butt, "dew"));
    let sink: Box<dyn Write> = Box::new(Butt { held: vec![1] });
    drop(sink);
    {
        let mut lined = BufWriter::new(Butt { held: Vec::new() });
        lined.write_all(b"spring").unwrap();
        lined.flush().unwrap();
        println!("  written");
        let mut kept = Butt { held: Vec::new() };
        let mut lent = BufWriter::new(&mut kept);
        writeln!(lent, "well").unwrap();
        lent.flush().unwrap();
        drop(lent);
        println!("  {} kept", kept.held.len());
    }
    println!("done");
}
