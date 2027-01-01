// Seek: going to another place in a file, in bytes in memory, and in what a
// program says can be gone about in.

use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Read, Seek, SeekFrom, Write};

/// A tape that goes forward at once, and back only from its start.
struct Tape {
    at: u64,
    length: u64,
    wound: u64,
}

impl Seek for Tape {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let to = match to {
            SeekFrom::Start(at) => at as i64,
            SeekFrom::End(by) => self.length as i64 + by,
            SeekFrom::Current(by) => self.at as i64 + by,
        };
        if to < 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "before the tape begins",
            ));
        }
        let to = to as u64;
        self.wound += if to < self.at {
            self.at + to
        } else {
            to - self.at
        };
        self.at = to;
        Ok(to)
    }
}

/// Either of two things to go about in.
enum Medium {
    Tape(Tape),
    Page(Cursor<String>),
}

impl Seek for Medium {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        match self {
            Medium::Tape(tape) => tape.seek(to),
            Medium::Page(page) => page.seek(to),
        }
    }
}

fn length<S: Seek + ?Sized>(of: &mut S) -> io::Result<u64> {
    let before = of.stream_position()?;
    let end = of.seek(SeekFrom::End(0))?;
    of.seek(SeekFrom::Start(before))?;
    Ok(end)
}

fn rest(of: &mut impl Read) -> io::Result<String> {
    let mut text = String::new();
    of.read_to_string(&mut text)?;
    Ok(text)
}

fn in_memory() -> io::Result<()> {
    let mut page = Cursor::new("the quick brown fox");
    println!("{} {:?}", page.seek(SeekFrom::Start(4))?, rest(&mut page)?);
    println!("{} {:?}", page.seek(SeekFrom::End(-3))?, rest(&mut page)?);
    println!("{} {}", page.seek(SeekFrom::Current(-9))?, page.position());
    println!("{} {:?}", page.stream_position()?, length(&mut page)?);
    println!(
        "{:?}",
        page.seek(SeekFrom::Current(-90))
            .map_err(|e| (e.kind(), e.to_string()))
    );
    println!("{} {:?}", page.seek(SeekFrom::End(5))?, rest(&mut page)?);
    page.rewind()?;
    page.seek_relative(10)?;
    println!("{:?}", rest(&mut page)?);

    let mut out = Cursor::new(vec![]);
    out.write_all(b"length: ?, body")?;
    out.seek(SeekFrom::Start(8))?;
    out.write_all(b"4")?;
    out.seek(SeekFrom::End(2))?;
    out.write_all(b"!")?;
    println!("{:?}", String::from_utf8_lossy(out.get_ref()));
    Ok(())
}

fn of_ones_own() -> io::Result<()> {
    let mut tape = Tape {
        at: 0,
        length: 90,
        wound: 0,
    };
    println!("{} {}", length(&mut tape)?, tape.wound);
    tape.seek(SeekFrom::Current(7))?;
    tape.rewind()?;
    tape.seek_relative(5)?;
    println!("{} {}", tape.at, tape.wound);
    println!("{}", tape.stream_position()?);
    println!("{}", tape.seek(SeekFrom::Current(-6)).unwrap_err());

    let mut media = [
        Medium::Tape(tape),
        Medium::Page(Cursor::new("folio".to_string())),
    ];
    for medium in &mut media {
        println!("{} {}", length(medium)?, medium.seek(SeekFrom::End(-1))?);
    }
    let lent: &mut dyn Seek = &mut media[1];
    println!("{} {}", lent.stream_position()?, length(lent)?);
    Ok(())
}

fn on_disk() -> io::Result<()> {
    let path = std::env::temp_dir().join(format!("clrust-places-{}", std::process::id()));
    let mut file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(true)
        .open(&path)?;
    file.write_all(b"alpha\nbeta\ngamma\n")?;
    println!("{}", file.stream_position()?);
    file.rewind()?;
    println!("{:?}", rest(&mut file)?);
    println!("{}", file.seek(SeekFrom::Start(6))?);
    file.write_all(b"BETA")?;
    println!("{} {:?}", file.stream_position()?, rest(&mut file)?);
    println!("{} {:?}", file.seek(SeekFrom::End(-6))?, rest(&mut file)?);
    println!(
        "{:?}",
        file.seek(SeekFrom::Current(-60)).map_err(|e| e.kind())
    );
    println!("{} {}", length(&mut file)?, (&file).stream_position()?);

    let mut lines = BufReader::new(File::open(&path)?);
    let mut line = String::new();
    lines.read_line(&mut line)?;
    println!("{:?} {}", line, lines.stream_position()?);
    lines.seek_relative(5)?;
    println!("{:?}", rest(&mut lines)?);
    println!("{}", lines.seek(SeekFrom::Start(1))?);
    line.clear();
    lines.read_line(&mut line)?;
    println!("{:?} {:?}", line, lines.fill_buf()?.first());
    println!("{}", lines.seek(SeekFrom::Current(1))?);
    line.clear();
    lines.read_line(&mut line)?;
    println!("{:?}", line);

    let mut out = BufWriter::new(OpenOptions::new().write(true).open(&path)?);
    out.write_all(b"ALP")?;
    out.seek(SeekFrom::End(0))?;
    out.write_all(b"delta")?;
    println!("{}", out.stream_position()?);
    drop(out);
    println!("{:?}", fs::read_to_string(&path)?);
    fs::remove_file(&path)
}

fn main() -> io::Result<()> {
    let places = [SeekFrom::Start(3), SeekFrom::End(-3), SeekFrom::Current(0)];
    println!("{:?} {}", places, places[0] == SeekFrom::Start(3));
    in_memory()?;
    of_ones_own()?;
    on_disk()
}
