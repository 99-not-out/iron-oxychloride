// Readers and writers of a program's own that are enums, that have a way of
// their own to do what the traits provide, or that lend their buffer.

use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Read, Write};

/// One of two readers, or none: a variant with no fields is one as well.
enum Source<A, B> {
    Near(A),
    Far(B),
    Dry,
}

use Source::{Dry, Far, Near};

impl<A: Read, B: Read> Read for Source<A, B> {
    fn read(&mut self, to: &mut [u8]) -> io::Result<usize> {
        match self {
            Near(one) => one.read(to),
            Far(other) => other.read(to),
            Dry => Ok(0),
        }
    }

    fn read_to_string(&mut self, to: &mut String) -> io::Result<usize> {
        match self {
            Near(one) => one.read_to_string(to),
            Far(other) => other.read_to_string(to),
            Dry => {
                to.push_str("(dry)");
                Ok(5)
            }
        }
    }
}

impl<A: BufRead, B: BufRead> BufRead for Source<A, B> {
    fn fill_buf(&mut self) -> io::Result<&[u8]> {
        match self {
            Near(one) => one.fill_buf(),
            Far(other) => other.fill_buf(),
            Dry => Ok(&[]),
        }
    }

    fn consume(&mut self, count: usize) {
        match self {
            Near(one) => one.consume(count),
            Far(other) => other.consume(count),
            Dry => {}
        }
    }
}

type Either = Source<Cursor<Vec<u8>>, &'static [u8]>;

fn near(text: &str) -> Either {
    Near(Cursor::new(text.as_bytes().to_vec()))
}

/// Where what is written goes, until it is shut.
enum Sluice {
    Open { level: Vec<u8> },
    Shut,
}

impl Write for Sluice {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        match self {
            Sluice::Open { level } if level.len() + bytes.len() > 12 => {
                println!("  shut after {:?}", String::from_utf8_lossy(level));
                *self = Sluice::Shut;
                Ok(bytes.len())
            }
            Sluice::Open { level } => level.write(bytes),
            Sluice::Shut => Err(io::Error::new(
                io::ErrorKind::BrokenPipe,
                "the sluice is shut",
            )),
        }
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// A writer that says by which of its functions it was written to.
#[derive(Default)]
struct Ledger {
    calls: Vec<String>,
}

impl Write for Ledger {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.calls.push(format!("write {}", bytes.len()));
        Ok(bytes.len())
    }

    fn write_all(&mut self, bytes: &[u8]) -> io::Result<()> {
        self.calls
            .push(format!("all {}", String::from_utf8_lossy(bytes)));
        Ok(())
    }

    fn flush(&mut self) -> io::Result<()> {
        self.calls.push("flush".to_string());
        Ok(())
    }
}

/// A reader that says the same.
struct Spring {
    calls: Vec<&'static str>,
}

impl Read for Spring {
    fn read(&mut self, to: &mut [u8]) -> io::Result<usize> {
        self.calls.push("read");
        to.fill(b'.');
        Ok(to.len())
    }

    fn read_exact(&mut self, to: &mut [u8]) -> io::Result<()> {
        self.calls.push("exact");
        to.fill(b'!');
        Ok(())
    }

    fn read_to_end(&mut self, to: &mut Vec<u8>) -> io::Result<usize> {
        self.calls.push("to_end");
        to.extend(b"end");
        Ok(3)
    }
}

/// Lends its bytes a few at a time, and logs how it is asked.
struct Drip {
    left: Vec<u8>,
    log: Vec<String>,
}

impl Drip {
    fn new(text: &str) -> Drip {
        Drip {
            left: text.as_bytes().to_vec(),
            log: vec![],
        }
    }
}

impl Read for Drip {
    fn read(&mut self, to: &mut [u8]) -> io::Result<usize> {
        let count = self.fill_buf()?.read(to)?;
        self.consume(count);
        Ok(count)
    }
}

impl BufRead for Drip {
    fn fill_buf(&mut self) -> io::Result<&[u8]> {
        let size = self.left.len().min(4);
        self.log.push(format!("fill {size}"));
        Ok(&self.left[..size])
    }

    fn consume(&mut self, count: usize) {
        self.log.push(format!("consume {count}"));
        self.left.drain(..count);
    }
}

fn all(from: &mut dyn Read) -> io::Result<String> {
    let mut text = String::new();
    from.read_to_string(&mut text)?;
    Ok(text)
}

fn first_line<R: BufRead>(mut from: R) -> io::Result<String> {
    let mut line = String::new();
    from.read_line(&mut line)?;
    Ok(line)
}

fn stamp<W: Write>(mut to: W) -> io::Result<()> {
    to.write_all(b"stamp")?;
    write!(to, "{}", 7)?;
    to.flush()
}

fn sources() -> io::Result<()> {
    println!("{:?}", all(&mut near("weir"))?);
    let mut far: Either = Far(b"lock\ngate\n");
    println!("{:?}", first_line(&mut far)?);
    println!("{:?}", all(&mut far)?);
    let mut dry: Either = Dry;
    println!("{:?} {:?}", all(&mut dry)?, first_line(&mut dry)?);

    let mut four = [0; 4];
    let mut race = near("millrace");
    race.read_exact(&mut four)?;
    println!("{:?} {:?}", four, race.fill_buf()?);
    race.consume(2);
    println!("{:?}", race.bytes().collect::<Result<Vec<u8>, _>>()?);
    println!("{:?}", dry.read_exact(&mut four).map_err(|e| e.kind()));
    println!(
        "{:?}",
        near("a b  c")
            .split(b' ')
            .map(|part| part.unwrap().len())
            .collect::<Vec<_>>()
    );

    let mut boxed: Vec<Box<dyn BufRead>> = vec![Box::new(near("x\r\ny")), Box::new(Dry as Either)];
    for reader in &mut boxed {
        println!("{:?}", reader.lines().collect::<Result<Vec<_>, _>>()?);
    }
    let mut within = BufReader::with_capacity(3, near("tailrace"));
    println!("{:?}", within.fill_buf()?);
    within.consume(1);
    println!(
        "{:?} {:?}",
        first_line(&mut within)?,
        matches!(within.get_ref(), Near(_))
    );
    let mut out = vec![];
    println!("{:?}", io::copy(&mut near("headrace").take(4), &mut out)?);
    println!("{:?}", String::from_utf8_lossy(&out));
    Ok(())
}

fn sluices() -> io::Result<()> {
    let mut sluice = Sluice::Open { level: vec![] };
    write!(sluice, "{}-{}", 10, 20)?;
    sluice.write_all(b"abc")?;
    {
        let to: &mut dyn Write = &mut sluice;
        writeln!(to, "{}", "overflow")?;
        println!("{:?}", to.write_all(b"more").map_err(|e| e.to_string()));
    }
    println!("{:?}", write!(sluice, "more").map_err(|e| e.kind()));
    println!("{}", matches!(sluice, Sluice::Shut));
    let mut behind = BufWriter::new(Sluice::Shut);
    println!(
        "{:?}",
        behind
            .write_all(b"z")
            .and_then(|()| behind.flush())
            .is_err()
    );
    Ok(())
}

fn ledgers() -> io::Result<()> {
    let mut ledger = Ledger::default();
    stamp(&mut ledger)?;
    write!(&mut ledger, "{}{}", "a", "b")?;
    (&mut ledger as &mut dyn Write).write_all(b"c")?;
    io::copy(&mut &b"copied"[..], &mut ledger)?;
    println!("{:?}", ledger.calls);

    let mut spring = Spring { calls: vec![] };
    let mut two = [0; 2];
    let lent: &mut dyn Read = &mut spring;
    lent.read_exact(&mut two)?;
    let mut rest = vec![];
    lent.read_to_end(&mut rest)?;
    println!("{two:?} {rest:?}");
    (&mut spring).take(3).read_to_end(&mut rest)?;
    println!("{:?} {:?}", rest.len(), spring.calls.first());
    Ok(())
}

fn drips() -> io::Result<()> {
    let mut drip = Drip::new("one two\nthree\n\nfour");
    println!("{:?}", first_line(&mut drip)?);
    println!("{:?}", drip.log);
    drip.log.clear();
    let mut upto = vec![];
    println!("{:?} {:?}", drip.read_until(b'e', &mut upto)?, upto);
    println!("{:?}", drip.skip_until(b'\n')?);
    println!("{:?}", drip.log);
    drip.log.clear();
    for line in drip.by_ref().lines() {
        println!("{:?}", line?);
    }
    println!("{:?}", drip.log);

    let mut short = Drip::new("abcdefgh").take(6);
    println!("{:?}", short.fill_buf()?);
    println!("{:?}", short.limit());
    short.consume(3);
    println!("{:?}", short.fill_buf()?);
    println!("{:?}", short.limit());
    println!("{:?}", all(&mut short)?);
    println!("{:?}", short.into_inner().left);
    Ok(())
}

fn of_the_library() -> io::Result<()> {
    let mut bytes: &[u8] = b"portage";
    println!("{:?}", bytes.fill_buf()?.len());
    bytes.consume(4);
    println!("{:?}", bytes);

    let path = std::env::temp_dir().join(format!("clrust-readers-{}", std::process::id()));
    fs::write(&path, "first\nsecond\nthird")?;
    let mut file = BufReader::new(fs::File::open(&path)?);
    println!("{:?}", file.fill_buf()?.starts_with(b"first\ns"));
    file.consume(3);
    println!("{:?}", first_line(&mut file)?);
    println!("{:?}", file.fill_buf()?.first());
    file.consume(1);
    let mut three = [0; 3];
    file.read_exact(&mut three)?;
    println!("{:?}", three);
    println!("{:?}", file.fill_buf()?.len());
    println!("{:?}", all(&mut file)?);
    println!("{:?}", file.fill_buf()?);
    fs::remove_file(&path)
}

/// Text that is written to one of two places.
enum Notice {
    Long(String),
    Short(usize),
}

impl std::fmt::Write for Notice {
    fn write_str(&mut self, text: &str) -> std::fmt::Result {
        match self {
            Notice::Long(all) => all.push_str(text),
            Notice::Short(count) => *count += text.len(),
        }
        Ok(())
    }
}

fn notices() -> std::fmt::Result {
    for mut notice in [Notice::Long("-".to_string()), Notice::Short(0)] {
        write!(notice, "{}:{:>3}", "draught", 9)?;
        notice.write_char('m')?;
        match notice {
            Notice::Long(all) => println!("{all:?}"),
            Notice::Short(count) => println!("{count}"),
        }
    }
    Ok(())
}

fn main() -> io::Result<()> {
    sources()?;
    sluices()?;
    ledgers()?;
    drips()?;
    of_the_library()?;
    notices().map_err(io::Error::other)
}
