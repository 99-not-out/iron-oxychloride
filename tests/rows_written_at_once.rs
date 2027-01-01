// IoSlice: several rows of bytes written by one call; and how many threads
// the machine has room for.

use std::io::{self, Cursor, IoSlice, Write};
use std::thread;

/// Takes at most so many bytes each time, and says what it was given.
struct Hatch {
    most: usize,
    stowed: Vec<u8>,
    calls: Vec<usize>,
}

impl Hatch {
    fn new(most: usize) -> Hatch {
        Hatch {
            most,
            stowed: vec![],
            calls: vec![],
        }
    }
}

impl Write for Hatch {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let taken = bytes.len().min(self.most);
        self.stowed.extend_from_slice(&bytes[..taken]);
        self.calls.push(bytes.len());
        Ok(taken)
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// One that has a way of its own to write several.
struct Derrick(Vec<String>);

impl Write for Derrick {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0.push(String::from_utf8_lossy(bytes).into_owned());
        Ok(bytes.len())
    }

    fn write_vectored(&mut self, rows: &[IoSlice<'_>]) -> io::Result<usize> {
        let lengths: Vec<usize> = rows.iter().map(|row| row.len()).collect();
        self.0.push(format!("{lengths:?}"));
        Ok(lengths.iter().sum())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn rows<'a>(parts: &[&'a str]) -> Vec<IoSlice<'a>> {
    parts
        .iter()
        .map(|part| IoSlice::new(part.as_bytes()))
        .collect()
}

fn whole(rows: &[IoSlice<'_>]) -> usize {
    rows.iter().map(|row| row.len()).sum()
}

fn lade(to: &mut dyn Write, parts: &[&str]) -> io::Result<usize> {
    to.write_vectored(&rows(parts))
}

fn main() -> io::Result<()> {
    let bytes = [3u8, 1, 4, 1, 5];
    let row = IoSlice::new(&bytes);
    println!("{} {:?} {:?} {}", row.len(), row, &row[1..3], row[2]);
    println!("{:?} {:?}", row.iter().max(), row.first());
    let copy = row;
    println!("{} {}", copy.starts_with(&[3, 1]), *row == bytes[..]);

    let several = rows(&["sugar", "", "tea"]);
    println!("{} {}", several.len(), whole(&several));
    println!("{:?}", several[2]);

    let mut to = Vec::new();
    println!(
        "{:?} {:?}",
        to.write_vectored(&several)?,
        String::from_utf8_lossy(&to)
    );
    let mut at = Cursor::new(vec![b'.'; 10]);
    println!(
        "{:?} {:?}",
        at.write_vectored(&several)?,
        String::from_utf8_lossy(at.get_ref())
    );

    // what has only a `write` is given the first that is not empty
    let mut hatch = Hatch::new(4);
    println!("{:?}", hatch.write_vectored(&rows(&["", "copra", "jute"]))?);
    println!("{:?}", hatch.write_vectored(&rows(&["", ""]))?);
    println!("{:?}", hatch.write_vectored(&[])?);
    println!(
        "{:?} {:?}",
        hatch.calls,
        String::from_utf8_lossy(&hatch.stowed)
    );

    let mut derrick = Derrick(vec![]);
    println!("{:?}", lade(&mut derrick, &["rum", "salt"])?);
    derrick.write_all(b"alone")?;
    println!("{:?}", derrick.0);
    println!("{:?}", lade(&mut hatch, &["hides"])?);

    println!("{}", thread::available_parallelism()?.get() > 0);
    Ok(())
}
