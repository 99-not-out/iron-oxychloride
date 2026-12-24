// How the standard library calls a reader or a writer of the program's own:
// how often, and with how much room each time. A reader that keeps a log of
// its calls shows what a BufReader saves, and what reading to the end costs.

use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Cursor, ErrorKind, Read, Write};

// Gives out the alphabet, over and over: so many bytes in all, at most so
// many at a time. Each call is logged as (room offered, bytes given).
#[derive(Debug)]
struct Spring {
    given: usize,
    left: usize,
    most: usize,
    stalls: u32,
    dry_at: Option<usize>,
    calls: Vec<(usize, usize)>,
}

impl Spring {
    fn new(total: usize, most: usize) -> Spring {
        Spring { given: 0, left: total, most, stalls: 0, dry_at: None, calls: Vec::new() }
    }

    // one that fails, and goes on failing, once it has given so many bytes
    fn drying(total: usize, most: usize, dry_at: usize) -> Spring {
        Spring { dry_at: Some(dry_at), ..Spring::new(total, most) }
    }

    fn stalling(total: usize, most: usize, stalls: u32) -> Spring {
        Spring { stalls, ..Spring::new(total, most) }
    }
}

impl Read for Spring {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.stalls > 0 {
            self.stalls -= 1;
            return Err(io::Error::new(ErrorKind::Interrupted, "try again"));
        }
        if self.dry_at.is_some_and(|at| self.given >= at) {
            return Err(io::Error::new(ErrorKind::BrokenPipe, "the spring ran dry"));
        }
        let n = self.left.min(buf.len()).min(self.most);
        for slot in buf[..n].iter_mut() {
            *slot = b'a' + (self.given % 26) as u8;
            self.given += 1;
        }
        self.left -= n;
        self.calls.push((buf.len(), n));
        Ok(n)
    }
}

// Takes at most so many bytes at a time, and logs how many it was offered.
struct Trough {
    most: usize,
    offered: Vec<usize>,
    taken: usize,
    sum: u64,
}

impl Trough {
    fn new(most: usize) -> Trough {
        Trough { most, offered: Vec::new(), taken: 0, sum: 0 }
    }
}

impl Write for Trough {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.offered.push(buf.len());
        let n = buf.len().min(self.most);
        self.taken += n;
        self.sum += buf[..n].iter().map(|b| *b as u64).sum::<u64>();
        Ok(n)
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn to_the_end() {
    for (total, most) in [(0, 9999), (5, 9999), (32, 9999), (33, 9999), (100, 9999), (1000, 9999), (28, 4), (1000, 100)] {
        let mut spring = Spring::new(total, most);
        let mut bytes = Vec::new();
        let n = spring.read_to_end(&mut bytes).unwrap();
        println!("{} of {} by {}: {:?}", n, total, most, spring.calls);
        let as_bytes = spring.calls;
        let mut spring = Spring::new(total, most);
        let mut text = String::new();
        spring.read_to_string(&mut text).unwrap();
        println!("  as text the same: {}", spring.calls == as_bytes && text.as_bytes() == &bytes[..]);
    }
    let mut spring = Spring::new(20000, 99999);
    let mut bytes = Vec::new();
    spring.read_to_end(&mut bytes).unwrap();
    println!("20000: {:?}", spring.calls);
    println!("{} {:?}", bytes.len(), &bytes[19996..]);

    // onto something that is there already, or that has room
    let mut spring = Spring::new(100, 9999);
    let mut text = String::from("> ");
    spring.read_to_string(&mut text).unwrap();
    println!("onto two bytes of text: {:?} {}", spring.calls, text.len());
    let mut spring = Spring::new(100, 9999);
    let mut bytes = vec![7u8, 8, 9];
    spring.read_to_end(&mut bytes).unwrap();
    println!("onto three bytes: {:?} {}", spring.calls, bytes.len());
    let mut spring = Spring::new(100, 9999);
    let mut roomy = Vec::with_capacity(50);
    spring.read_to_end(&mut roomy).unwrap();
    println!("with room for 50: {:?}", spring.calls);
    let mut spring = Spring::new(100, 30);
    let mut roomy = Vec::with_capacity(500);
    spring.read_to_end(&mut roomy).unwrap();
    println!("with room for 500: {:?}", spring.calls);
    let mut spring = Spring::new(100, 30);
    let mut vast = Vec::with_capacity(20000);
    spring.read_to_end(&mut vast).unwrap();
    println!("with room for 20000: {:?}", spring.calls);
    let mut spring = Spring::new(40, 9999);
    let mut exact = Vec::with_capacity(40);
    spring.read_to_end(&mut exact).unwrap();
    println!("with room for just 40: {:?}", spring.calls);

    // onto what has grown a byte at a time, and has whatever room that left it
    for grown in [1usize, 5, 8, 9, 17, 33, 70, 200] {
        let mut bytes = Vec::new();
        for i in 0..grown {
            bytes.push(i as u8);
        }
        let mut spring = Spring::new(100, 40);
        spring.read_to_end(&mut bytes).unwrap();
        println!("onto {} pushed: {:?}", grown, spring.calls);
    }
    for grown in [3usize, 17, 40] {
        let mut text = String::new();
        for _ in 0..grown {
            text.push('~');
        }
        let mut spring = Spring::new(100, 40);
        spring.read_to_string(&mut text).unwrap();
        println!("onto {} pushed, as text: {:?}", grown, spring.calls);
    }
    let mut bytes = vec![1u8, 2, 3];
    bytes.extend_from_slice(&[4, 5, 6, 7, 8, 9, 10]);
    let mut spring = Spring::new(100, 40);
    spring.read_to_end(&mut bytes).unwrap();
    println!("onto 3 and 7 more: {:?}", spring.calls);

    let mut spring = Spring::new(60, 9999);
    println!("{:?} {:?}", io::read_to_string(&mut spring).map(|s| s.len()), spring.calls);
}

fn one_at_a_time() {
    let mut spring = Spring::new(4, 9999);
    let letters: Vec<u8> = spring.by_ref().bytes().map(|b| b.unwrap()).collect();
    println!("{:?} {:?}", String::from_utf8(letters), spring.calls);
    let mut spring = Spring::new(30, 7);
    let mut some = [0u8; 20];
    spring.read_exact(&mut some).unwrap();
    println!("{:?}", spring.calls);
    let mut small = [0u8; 3];
    println!("{:?} {:?}", spring.read(&mut small), spring.calls.last());
}

fn buffered() {
    let mut reader = BufReader::new(Spring::new(100, 9999));
    let mut line = String::new();
    reader.read_line(&mut line).unwrap();
    println!("a line: {:?} left {}", reader.get_ref().calls, reader.get_ref().left);

    let mut reader = BufReader::new(Spring::new(20000, 99999));
    let mut small = [0u8; 10];
    reader.read(&mut small).unwrap();
    reader.read_exact(&mut small).unwrap();
    println!("two small reads: {:?} left {} {:?}", reader.get_ref().calls, reader.get_ref().left, &small[..3]);
    let mut big = vec![0u8; 9000];
    let n = reader.read(&mut big).unwrap();
    println!("a big read, with bytes waiting: {} {:?}", n, reader.get_ref().calls);
    let n = reader.read(&mut big).unwrap();
    println!("a big read, with none: {} {:?}", n, reader.get_ref().calls);
    let mut rest = Vec::new();
    let n = reader.read_to_end(&mut rest).unwrap();
    println!("the rest: {} {:?}", n, &reader.get_ref().calls[2..]);
    println!("{:?}", &rest[2800..]);

    let mut reader = BufReader::with_capacity(16, Spring::new(50, 9999));
    let count = reader.by_ref().bytes().take(20).count();
    println!("{} bytes, one by one: {:?}", count, reader.get_ref().calls);
    println!("{:?}", reader);
    let mut exact = [0u8; 25];
    reader.read_exact(&mut exact).unwrap();
    println!("25 exactly: {:?} {:?}", reader.get_ref().calls, &exact[22..]);
    let mut text = String::new();
    let n = reader.read_to_string(&mut text).unwrap();
    println!("what is left: {} {:?} {:?}", n, text, reader.get_ref().calls);
    let mut reader = BufReader::with_capacity(16, Spring::new(60, 9999));
    let mut exact = [0u8; 40];
    reader.read_exact(&mut exact).unwrap();
    println!("40 exactly, with nothing waiting: {:?}", reader.get_ref().calls);
    reader.read_exact(&mut exact[..18]).unwrap();
    println!("then 18: {:?} {:?}", reader.get_ref().calls, &exact[16..18]);

    let mut reader = BufReader::new(Spring::new(30, 7));
    let lines = reader.by_ref().lines().count();
    println!("{} line: {:?}", lines, reader.get_ref().calls);
    let mut reader = BufReader::new(Spring::new(30, 7));
    let mut until = Vec::new();
    reader.read_until(b'j', &mut until).unwrap();
    println!("up to j: {:?} {:?}", String::from_utf8_lossy(&until), reader.get_ref().calls);
    let mut text = String::from("+");
    reader.read_to_string(&mut text).unwrap();
    println!("then the rest: {:?} {:?}", text, reader.get_ref().calls);
    let mut reader = BufReader::new(Spring::new(30, 7));
    let mut text = String::new();
    reader.read_to_string(&mut text).unwrap();
    println!("all of it as text: {:?}", reader.get_ref().calls);
    let inner: Spring = reader.into_inner();
    println!("{}", inner.given);
}

fn interrupted() {
    // read itself says what the reader said
    let mut spring = Spring::stalling(6, 4, 1);
    let mut buf = [0u8; 4];
    println!("{:?}", spring.read(&mut buf).map_err(|e| (e.kind(), e.to_string())));
    println!("{:?} {:?}", spring.read(&mut buf), spring.calls);
    // everything built on it tries again
    let mut spring = Spring::stalling(6, 4, 2);
    let mut exact = [0u8; 5];
    println!("{:?} {:?}", spring.read_exact(&mut exact), spring.calls);
    let mut spring = Spring::stalling(6, 4, 3);
    let mut all = Vec::new();
    println!("{:?} {:?}", spring.read_to_end(&mut all), spring.calls);
    let mut spring = Spring::stalling(2, 4, 2);
    println!("{:?} {:?}", spring.by_ref().bytes().next().map(|b| b.ok()), spring.calls);
    let mut reader = BufReader::new(Spring::stalling(6, 4, 2));
    let mut line = String::new();
    println!("{:?} {:?}", reader.read_line(&mut line), reader.get_ref().calls);
    let mut reader = BufReader::new(Spring::stalling(6, 4, 1));
    println!("{:?}", reader.read(&mut exact).map_err(|e| e.kind()));
    println!("{:?} {:?}", reader.read(&mut exact), reader.get_ref().calls);
    let mut reader = BufReader::new(Spring::stalling(6, 4, 1));
    println!("{:?} {:?}", io::copy(&mut reader, &mut Trough::new(9)), reader.get_ref().calls);
}

// A reader that fails part of the way: what it gave before that is not lost.
fn run_dry() {
    let dry = || Spring::drying(30, 7, 14);
    let mut reader = BufReader::new(dry());
    let mut until = Vec::new();
    let outcome = reader.read_until(b'z', &mut until);
    println!("{:?} {:?}", outcome.map_err(|e| e.kind()), String::from_utf8_lossy(&until));
    let mut reader = BufReader::new(dry());
    let mut line = String::from("so far: ");
    let outcome = reader.read_line(&mut line);
    println!("{:?} {:?}", outcome.map_err(|e| e.to_string()), line);
    let mut reader = BufReader::new(dry());
    let mut lines = reader.by_ref().lines();
    println!("{:?}", lines.next().map(|l| l.map_err(|e| e.kind())));
    println!("{:?}", lines.next().map(|l| l.map_err(|e| e.kind())));
    println!("{:?}", reader.get_ref().calls);
    let mut reader = BufReader::new(dry());
    let mut pieces = reader.by_ref().split(b'e');
    println!("{:?}", pieces.next().map(|p| p.map_err(|e| e.kind())));
    println!("{:?}", pieces.next().map(|p| p.map_err(|e| e.kind())));

    let mut reader = BufReader::new(dry());
    let mut text = String::new();
    println!("{:?} {:?}", reader.read_to_string(&mut text).map_err(|e| e.kind()), text);
    let mut reader = BufReader::new(dry());
    let mut text = String::from("kept: ");
    println!("{:?} {:?}", reader.read_to_string(&mut text).map_err(|e| e.kind()), text);
    let mut reader = BufReader::new(dry());
    let mut bytes = vec![b'>'];
    println!("{:?} {:?}", reader.read_to_end(&mut bytes).map_err(|e| e.kind()), String::from_utf8_lossy(&bytes));
    let mut spring = dry();
    let mut text = String::from("kept: ");
    println!("{:?} {:?}", spring.read_to_string(&mut text).map_err(|e| e.kind()), text);
    let mut spring = dry();
    let mut exact = [b'-'; 20];
    println!("{:?} {:?}", spring.read_exact(&mut exact).map_err(|e| e.kind()), String::from_utf8_lossy(&exact));
    let mut reader = BufReader::with_capacity(4, dry());
    let mut exact = [b'-'; 20];
    println!("{:?} {:?}", reader.read_exact(&mut exact).map_err(|e| e.kind()), String::from_utf8_lossy(&exact));
    println!("{:?}", reader.get_ref().calls);
    let mut spring = dry();
    println!("{:?}", spring.by_ref().bytes().skip(13).take(2).map(|b| b.map_err(|e| e.kind())).collect::<Vec<_>>());

    // copying: what was read before the failure has been written
    let mut spring = dry();
    let mut trough = Trough::new(99);
    println!("{:?} {:?}", io::copy(&mut spring, &mut trough).map_err(|e| e.kind()), trough.offered);
    let mut reader = BufReader::new(dry());
    let mut trough = Trough::new(99);
    println!("{:?} {:?}", io::copy(&mut reader, &mut trough).map_err(|e| e.kind()), trough.offered);
    let mut spring = dry();
    let mut bytes = Vec::new();
    println!("{:?} {:?}", io::copy(&mut spring, &mut bytes).map_err(|e| e.kind()), bytes.len());
}

fn copied() -> io::Result<()> {
    // from a reader to a writer, a buffer's worth at a time
    let mut spring = Spring::new(20000, 5000);
    let mut trough = Trough::new(3000);
    println!("{}", io::copy(&mut spring, &mut trough)?);
    println!("{:?}", spring.calls);
    println!("{:?} {} {}", trough.offered, trough.taken, trough.sum);

    // a Vec<u8> is read into as if to the end
    let mut spring = Spring::new(100, 9999);
    let mut bytes = Vec::new();
    println!("{} {:?}", io::copy(&mut spring, &mut bytes)?, spring.calls);

    // a BufReader hands over its buffer each time it is filled
    let mut reader = BufReader::new(Spring::new(20000, 99999));
    let mut first = [0u8; 100];
    reader.read_exact(&mut first)?;
    let mut trough = Trough::new(99999);
    println!("{} {:?} {:?}", io::copy(&mut reader, &mut trough)?, reader.get_ref().calls, trough.offered);
    let mut reader = BufReader::new(Spring::new(300, 99999));
    let mut bytes = Vec::new();
    println!("{} {:?}", io::copy(&mut reader, &mut bytes)?, reader.get_ref().calls);
    let mut reader = BufReader::with_capacity(64, Spring::new(300, 99999));
    let mut trough = Trough::new(99999);
    println!("{} {:?} {:?}", io::copy(&mut reader, &mut trough)?, reader.get_ref().calls, trough.offered);

    // bytes in memory go over in one piece; through a Cursor, or from a file, in buffers
    let block: Vec<u8> = (0..20000).map(|i| (i % 251) as u8).collect();
    let mut slice: &[u8] = &block;
    let mut trough = Trough::new(99999);
    println!("{} {:?} {}", io::copy(&mut slice, &mut trough)?, trough.offered, slice.len());
    let mut trough = Trough::new(99999);
    println!("{} {:?}", io::copy(&mut Cursor::new(&block), &mut trough)?, trough.offered);
    fs::write("block.bin", &block)?;
    let mut trough = Trough::new(6000);
    println!("{} {:?} {}", io::copy(&mut File::open("block.bin")?, &mut trough)?, trough.offered, trough.sum);

    // write_all goes on offering what was not taken
    let mut trough = Trough::new(7);
    trough.write_all(&block[..30])?;
    println!("{:?}", trough.offered);
    Ok(())
}

fn main() -> io::Result<()> {
    to_the_end();
    one_at_a_time();
    buffered();
    interrupted();
    run_dry();
    copied()
}
