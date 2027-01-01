// An object of a trait that has Iterator above it is an iterator: it is gone
// through, and has what every iterator has. One of a trait with Write above it
// is written to, whatever is in it.

use std::io::{self, Write};

// A tide table, read from either end.
trait Tides: Iterator<Item = u8> + DoubleEndedIterator + ExactSizeIterator {
    fn port(&self) -> String;

    fn skip_one(&mut self) -> Option<u8> {
        self.next();
        self.next()
    }
}

struct Table<'a> {
    left: &'a [u8],
}

impl Iterator for Table<'_> {
    type Item = u8;

    fn next(&mut self) -> Option<u8> {
        let (first, rest) = self.left.split_first()?;
        self.left = rest;
        Some(*first)
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        (self.left.len(), Some(self.left.len()))
    }
}

impl DoubleEndedIterator for Table<'_> {
    fn next_back(&mut self) -> Option<u8> {
        let (last, rest) = self.left.split_last()?;
        self.left = rest;
        Some(*last)
    }
}

impl ExactSizeIterator for Table<'_> {}

impl Tides for Table<'_> {
    fn port(&self) -> String {
        format!("{} left", self.left.len())
    }
}

// A trait that does not say what its objects give, for a generic struct.
trait Sounding: Iterator {
    fn unit(&self) -> &str;
}

struct Doubling<T> {
    at: T,
    times: u32,
}

impl<T: Copy + std::ops::Add<Output = T>> Iterator for Doubling<T> {
    type Item = T;

    fn next(&mut self) -> Option<T> {
        self.times = self.times.checked_sub(1)?;
        self.at = self.at + self.at;
        Some(self.at)
    }
}

impl Sounding for Doubling<u8> {
    fn unit(&self) -> &str {
        "fathoms"
    }
}

impl Sounding for Doubling<f64> {
    fn unit(&self) -> &str {
        "metres"
    }
}

fn show<T: std::fmt::Debug>(sounding: &mut dyn Sounding<Item = T>) {
    let first = sounding.next();
    println!("{}: {first:?}", sounding.unit());
    for depth in sounding.take(1) {
        println!("  {depth:?}");
    }
}

// And one that every iterator of characters has.
trait Signals: Iterator<Item = char> {
    fn flags(&self) -> u8 {
        26
    }
}

impl<I: Iterator<Item = char>> Signals for I {}

fn signals<'a>(text: &'a str) -> Box<dyn Signals + 'a> {
    Box::new(text.chars().filter(|c| c.is_alphabetic()))
}

fn total(depths: impl IntoIterator<Item = u8>) -> u32 {
    depths.into_iter().map(u32::from).sum()
}

trait Log: Write {
    fn name(&self) -> &str {
        "a log"
    }
}

struct Ledger {
    pages: Vec<Vec<u8>>,
}

impl Write for Ledger {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.pages.push(bytes.to_vec());
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

impl Log for Ledger {}
impl Log for Vec<u8> {}
impl Log for io::Stdout {
    fn name(&self) -> &str {
        "what is printed"
    }
}

fn enter(log: &mut dyn Log) -> io::Result<()> {
    log.write_all(b"cast off\n")?;
    writeln!(log, "{} fathoms", 6)?;
    log.flush()
}

fn main() {
    let heights = [3, 9, 2, 8, 4, 7];
    let mut tides: Box<dyn Tides + '_> = Box::new(Table { left: &heights });
    println!("{:?} {:?} {}", tides.next(), tides.next_back(), tides.len());
    println!("{:?} {}", tides.skip_one(), tides.port());
    println!(
        "{:?}",
        tides.rev().map(|height| height * 2).collect::<Vec<_>>()
    );

    show(&mut Doubling { at: 1u8, times: 3 });
    let mut metres: Box<dyn Sounding<Item = f64>> = Box::new(Doubling { at: 0.75, times: 3 });
    show(&mut *metres);
    println!("{:?} {:?}", metres.next(), metres.next());

    let depths: Vec<Box<dyn Sounding<Item = u8>>> = vec![
        Box::new(Doubling { at: 1, times: 2 }),
        Box::new(Doubling { at: 5, times: 1 }),
    ];
    println!("{:?}", depths.into_iter().flatten().collect::<Vec<_>>());
    let plain: Box<dyn Iterator<Item = u8>> = {
        let sounding: Box<dyn Sounding<Item = u8>> = Box::new(Doubling { at: 2, times: 3 });
        sounding
    };
    println!("{}", total(plain));
    let mut lent = Doubling { at: 1u8, times: 4 };
    println!("{} {}", total((&mut lent).take(2)), total(&mut lent));
    println!("{}", total(Box::new(Doubling { at: 3u8, times: 2 })));

    let mut flags = signals("a1 b2, c3");
    println!("{} {:?}", flags.flags(), flags.next());
    println!("{}", flags.collect::<String>());

    let mut ledger = Ledger { pages: vec![] };
    enter(&mut ledger).unwrap();
    let mut bytes = Vec::new();
    enter(&mut bytes).unwrap();
    println!("{} {}", ledger.pages.concat() == bytes, bytes.len());
    let mut logs: Vec<Box<dyn Log>> = vec![Box::new(io::stdout()), Box::new(ledger)];
    for log in &mut logs {
        enter(log.as_mut()).unwrap();
        println!("{}", log.name());
    }
}
