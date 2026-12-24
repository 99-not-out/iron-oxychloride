// Readers and writers of the program's own: an `impl Read` or an
// `impl Write` gets everything the standard library builds on them.

use std::io::{self, BufRead, BufReader, BufWriter, ErrorKind, Read, Write};

// A writer that shouts, and takes only so much at a time.
struct Hailer {
    heard: Vec<u8>,
    most: usize,
    calls: usize,
    flushes: usize,
}

impl Hailer {
    fn new(most: usize) -> Hailer {
        Hailer { heard: Vec::new(), most, calls: 0, flushes: 0 }
    }

    fn said(&self) -> String {
        String::from_utf8_lossy(&self.heard).to_string()
    }
}

impl Write for Hailer {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.calls += 1;
        let n = buf.len().min(self.most);
        for b in &buf[..n] {
            self.heard.push(b.to_ascii_uppercase());
        }
        Ok(n)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.flushes += 1;
        Ok(())
    }
}

// A writer with room for only so many bytes.
struct Cask {
    room: usize,
    held: Vec<u8>,
}

impl Write for Cask {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        if self.room == 0 {
            return Err(io::Error::new(ErrorKind::StorageFull, "the cask is full"));
        }
        let n = buf.len().min(self.room);
        self.held.extend_from_slice(&buf[..n]);
        self.room -= n;
        Ok(n)
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

// One that takes nothing at all, and says so.
struct Stopped;

impl Write for Stopped {
    fn write(&mut self, _buf: &[u8]) -> io::Result<usize> {
        Ok(0)
    }

    fn flush(&mut self) -> io::Result<()> {
        Err(io::Error::from(ErrorKind::BrokenPipe))
    }
}

// A reader that hands out its text a few bytes at a time, and may fail.
struct Signal {
    text: Vec<u8>,
    at: usize,
    step: usize,
    reads: usize,
    fail_at: Option<usize>,
}

impl Signal {
    fn new(text: &str, step: usize) -> Signal {
        Signal { text: text.as_bytes().to_vec(), at: 0, step, reads: 0, fail_at: None }
    }
}

impl Read for Signal {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        self.reads += 1;
        if let Some(limit) = self.fail_at {
            if self.at >= limit {
                return Err(io::Error::new(ErrorKind::ConnectionReset, "the lamp went out"));
            }
        }
        let n = (self.text.len() - self.at).min(buf.len()).min(self.step);
        for i in 0..n {
            buf[i] = self.text[self.at + i];
        }
        self.at += n;
        Ok(n)
    }
}

fn spell<W: Write>(out: &mut W, words: &[&str]) -> io::Result<()> {
    for (i, word) in words.iter().enumerate() {
        if i > 0 {
            out.write_all(b", ")?;
        }
        write!(out, "{}:{}", i + 1, word)?;
    }
    writeln!(out)
}

fn underline(out: &mut dyn Write, n: usize) -> io::Result<()> {
    out.write_all("=".repeat(n).as_bytes())?;
    out.flush()
}

fn gather<R: Read>(mut from: R) -> io::Result<String> {
    let mut text = String::new();
    from.read_to_string(&mut text)?;
    Ok(text)
}

fn count_bytes(from: &mut dyn Read) -> io::Result<usize> {
    let mut chunk = [0u8; 5];
    let mut total = 0;
    loop {
        let n = from.read(&mut chunk)?;
        if n == 0 {
            return Ok(total);
        }
        total += n;
    }
}

fn main() -> io::Result<()> {
    // what Write provides, on top of the two methods the impl gives
    let mut hailer = Hailer::new(4);
    hailer.write_all(b"sail ho, two points off the bow")?;
    println!("{:?} in {} calls", hailer.said(), hailer.calls);
    println!("{}", hailer.write(b"and closing")?);
    hailer.flush()?;
    println!("{:?} {} {}", hailer.said(), hailer.calls, hailer.flushes);

    // write! and writeln!
    let mut hailer = Hailer::new(100);
    write!(hailer, "{} ships, {:.1} miles", 3, 2.25)?;
    writeln!(hailer)?;
    writeln!(hailer, "{:>6}|{:<6}|", "port", "stbd")?;
    println!("{:?}", hailer.said());

    // handed to functions that take any writer
    let mut hailer = Hailer::new(3);
    spell(&mut hailer, &["alfa", "bravo", "charlie"])?;
    underline(&mut hailer, 5)?;
    println!("{:?} {}", hailer.said(), hailer.flushes);
    let mut boxed: Box<dyn Write> = Box::new(Hailer::new(2));
    spell(&mut boxed, &["delta"])?;
    boxed.flush()?;

    // inside the standard library's own wrappers
    let mut wrapped = BufWriter::new(Hailer::new(7));
    spell(&mut wrapped, &["echo", "foxtrot"])?;
    wrapped.flush()?;
    println!("{:?}", wrapped.get_ref().said());
    let back: Hailer = wrapped.into_inner()?;
    println!("{}", back.heard.len());

    // a writer that runs out of room: what fitted is kept, and the error comes back
    let mut cask = Cask { room: 10, held: Vec::new() };
    let outcome = cask.write_all(b"salt pork and biscuit");
    println!("{:?}", outcome.map_err(|e| (e.kind(), e.to_string())));
    println!("{:?}", String::from_utf8_lossy(&cask.held));
    println!("{:?}", writeln!(cask, "more").map_err(|e| e.kind()));
    let mut cask = Cask { room: 3, held: Vec::new() };
    println!("{:?} {:?}", spell(&mut cask, &["x"]).is_err(), cask.held);

    // one that takes nothing
    let mut stopped = Stopped;
    let refused = stopped.write_all(b"anything").unwrap_err();
    println!("{:?}: {}", refused.kind(), refused);
    println!("{:?}", stopped.write_all(b"").is_ok());
    println!("{:?}", stopped.flush().unwrap_err().kind());
    println!("{:?}", write!(stopped, "{}", 1).map_err(|e| e.kind()));

    // what Read provides, on top of the one method the impl gives
    let mut signal = Signal::new("dot dash dot\ndash dash\ndot", 4);
    let mut text = String::from("> ");
    println!("{} {:?}", signal.read_to_string(&mut text)?, text);
    let mut signal = Signal::new("dot dash dot", 5);
    let mut bytes = Vec::new();
    println!("{} {:?}", signal.read_to_end(&mut bytes)?, String::from_utf8_lossy(&bytes));
    let mut signal = Signal::new("0123456789", 3);
    let mut seven = [0u8; 7];
    signal.read_exact(&mut seven)?;
    println!("{:?} after {} reads", String::from_utf8_lossy(&seven), signal.reads);
    let mut five = [0u8; 5];
    println!("{:?}", signal.read_exact(&mut five).map_err(|e| e.kind()));
    let mut signal = Signal::new("abc", 2);
    let mut one = [0u8; 8];
    println!("{} {} {}", signal.read(&mut one)?, signal.read(&mut one)?, signal.read(&mut one)?);
    let letters: Vec<char> = Signal::new("xyz", 2).bytes().map(|b| b.unwrap() as char).collect();
    println!("{:?}", letters);

    // handed to functions that take any reader
    println!("{:?}", gather(Signal::new("by value", 3))?);
    let mut signal = Signal::new("by reference", 5);
    println!("{:?} {}", gather(&mut signal)?, signal.at);
    println!("{}", count_bytes(&mut Signal::new("sixteen bytes ok", 3))?);
    let mut boxed: Box<dyn Read> = Box::new(Signal::new("in a box", 2));
    println!("{}", count_bytes(&mut boxed)?);
    println!("{}", count_bytes(boxed.as_mut())?);

    // buffered, it can be read line by line
    let lines: Vec<String> = BufReader::new(Signal::new("one\ntwo\r\n\nfour", 3))
        .lines()
        .map(|line| line.unwrap())
        .collect();
    println!("{:?}", lines);
    let mut reader = BufReader::new(Signal::new("first;second;third", 4));
    let mut field = Vec::new();
    reader.read_until(b';', &mut field)?;
    let mut rest = String::new();
    reader.read_line(&mut rest)?;
    println!("{:?} {:?} {}", String::from_utf8_lossy(&field), rest, reader.get_ref().at);

    // a reader that fails part of the way through
    let mut failing = Signal::new("lost at sea", 4);
    failing.fail_at = Some(8);
    let mut partial = Vec::new();
    let error = failing.read_to_end(&mut partial).unwrap_err();
    println!("{:?} {} {:?}", error.kind(), error, String::from_utf8_lossy(&partial));
    let mut failing = Signal::new("lost at sea", 4);
    failing.fail_at = Some(0);
    println!("{:?}", gather(failing).map_err(|e| e.to_string()));
    let mut failing = Signal::new("ab", 1);
    failing.fail_at = Some(1);
    let results: Vec<Result<u8, ErrorKind>> =
        failing.bytes().take(3).map(|b| b.map_err(|e| e.kind())).collect();
    println!("{:?}", results);

    // from one of the program's own into another
    let mut signal = Signal::new("relay this message", 5);
    let mut hailer = Hailer::new(6);
    println!("{} {:?}", io::copy(&mut signal, &mut hailer)?, hailer.said());
    Ok(())
}
