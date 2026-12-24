// Writers: formatted text and raw bytes, into files, into memory, and to
// whatever a function is handed.

use std::fs::{self, File, OpenOptions};
use std::io::{self, BufWriter, Cursor, Read, Write};

struct Catch {
    species: &'static str,
    boxes: u32,
    price: f64,
}

const LANDED: [Catch; 3] = [
    Catch { species: "herring", boxes: 40, price: 12.5 },
    Catch { species: "mackerel", boxes: 7, price: 30.0 },
    Catch { species: "sprat", boxes: 112, price: 4.25 },
];

// generic over what is written to
fn tally<W: Write>(out: &mut W, catches: &[Catch]) -> io::Result<f64> {
    let mut total = 0.0;
    writeln!(out, "{:<10}{:>6}{:>10}", "species", "boxes", "value")?;
    for c in catches {
        let value = c.boxes as f64 * c.price;
        writeln!(out, "{:<10}{:>6}{:>10.2}", c.species, c.boxes, value)?;
        total += value;
    }
    writeln!(out)?;
    write!(out, "total {:.2}", total)?;
    out.write_all(b"\n")?;
    Ok(total)
}

// through a trait object
fn rule(out: &mut dyn Write, width: usize) -> io::Result<()> {
    out.write_all("-".repeat(width).as_bytes())?;
    out.write_all(b"\n")
}

// by `impl Trait`, taking the writer for itself and handing it back
fn stamp(mut out: impl Write, text: &str) -> io::Result<impl Write> {
    write!(out, "[{}]", text)?;
    Ok(out)
}

fn sink(to_file: bool) -> io::Result<Box<dyn Write>> {
    if to_file {
        Ok(Box::new(File::create("boxed.txt")?))
    } else {
        Ok(Box::new(Vec::new()))
    }
}

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).replace('\n', "|")
}

fn main() -> io::Result<()> {
    // into a file
    let mut file = File::create("landed.txt")?;
    let total = tally(&mut file, &LANDED)?;
    rule(&mut file, 26)?;
    file.flush()?;
    println!("{}", total);
    print!("{}", fs::read_to_string("landed.txt")?);

    // into memory: a Vec<u8> grows as it is written to
    let mut buffer = Vec::new();
    tally(&mut buffer, &LANDED[..1])?;
    rule(&mut buffer, 4)?;
    println!("{} bytes: {}", buffer.len(), text(&buffer));
    let mut bytes: Vec<u8> = vec![b'>'];
    println!("{}", bytes.write(b" three")?);
    write!(bytes, " {}+{}", 1, 2)?;
    write!(&mut bytes, "={}", 1 + 2)?;
    bytes.flush()?;
    println!("{:?}", String::from_utf8(bytes));
    let mut wide = Vec::new();
    write!(wide, "{}", "fj\u{f8}rd \u{2248} \u{1f41f}")?;
    println!("{} {:?}", wide.len(), wide);

    // a BufWriter, around a file or around anything else
    let mut log = BufWriter::new(File::create("log.txt")?);
    for (i, c) in LANDED.iter().enumerate() {
        writeln!(log, "{}: {} x{}", i + 1, c.species, c.boxes)?;
    }
    log.flush()?;
    println!("{}", log.get_ref().metadata()?.len());
    let inner: File = log.into_inner()?;
    println!("{}", inner.metadata()?.is_file());
    println!("{:?}", fs::read_to_string("log.txt")?);
    let mut held = BufWriter::new(Vec::new());
    tally(&mut held, &LANDED[1..2])?;
    let made: Vec<u8> = held.into_inner()?;
    println!("{}", text(&made));
    let mut capped = BufWriter::with_capacity(16, Vec::new());
    write!(capped, "{:?}", (1, "two", 3.0))?;
    println!("{:?}", capped.get_ref().len() <= 15);
    println!("{}", text(&capped.into_inner()?));

    // handed over whole, and got back
    let stamped = stamp(Vec::new(), "weighed")?;
    let mut again = stamp(stamped, "sold")?;
    again.write_all(b"!")?;
    let mut out = File::create("stamped.txt")?;
    out = {
        let mut returned = stamp(out, "iced")?;
        returned.flush()?;
        File::open("stamped.txt")?
    };
    let mut seen = String::new();
    out.read_to_string(&mut seen)?;
    println!("{}", seen);

    // chosen while running
    for to_file in [true, false] {
        let mut out = sink(to_file)?;
        writeln!(out, "to a file: {}", to_file)?;
        rule(&mut *out, 3)?;
        rule(out.as_mut(), 2)?;
    }
    println!("{:?}", fs::read_to_string("boxed.txt")?);

    // a cursor writes over what is there, and on past the end
    let mut cursor = Cursor::new(Vec::new());
    write!(cursor, "0123456789")?;
    cursor.set_position(3);
    cursor.write_all(b"abc")?;
    println!("{} {}", cursor.position(), text(cursor.get_ref()));
    cursor.set_position(8);
    write!(cursor, "XYZ!")?;
    println!("{} {}", cursor.position(), text(cursor.get_ref()));
    cursor.set_position(14);
    cursor.write_all(&[b'#'])?;
    println!("{:?}", cursor.into_inner());
    let mut backing = vec![b'-'; 4];
    {
        let mut over = Cursor::new(&mut backing);
        over.write_all(b"ab")?;
        over.write_all(b"cdef")?;
    }
    println!("{}", text(&backing));

    // appending to what a file has already
    {
        let mut more = BufWriter::new(OpenOptions::new().append(true).open("log.txt")?);
        writeln!(more, "4: {} x{}", "cod", 3)?;
        let same = more.by_ref();
        write!(same, "5: ")?;
        more.write_all(b"none\n")?;
    }
    println!("{:?}", fs::read_to_string("log.txt")?.lines().skip(2).collect::<Vec<_>>());

    // bytes that are no text at all
    let mut raw = File::create("raw.bin")?;
    raw.write_all(&[0, 159, 146, 150, 255])?;
    raw.write_all(&[10])?;
    println!("{:?}", fs::read("raw.bin")?);

    // from a reader straight into a writer
    let mut source = File::open("log.txt")?;
    let mut copy = Vec::new();
    println!("{} copied", io::copy(&mut source, &mut copy)?);
    println!("{}", copy == fs::read("log.txt")?);
    let mut joined = File::create("joined.txt")?;
    let mut first: &[u8] = b"head\n";
    let moved = io::copy(&mut first, &mut joined)? + io::copy(&mut File::open("boxed.txt")?, &mut joined)?;
    println!("{} {:?} {:?}", moved, first, fs::read_to_string("joined.txt")?);

    // standard output is a writer too, and keeps its place among the println!s
    println!("one");
    let mut stdout = io::stdout();
    stdout.write_all(b"two\n")?;
    writeln!(stdout, "{}", "three")?;
    print!("four ");
    {
        let mut locked = stdout.lock();
        locked.write_all("five\n".as_bytes())?;
        writeln!(locked, "six")?;
    }
    tally(&mut io::stdout(), &LANDED[2..])?;
    rule(&mut io::stdout().lock(), 5)?;
    writeln!(io::stdout(), "seven")?;
    io::stdout().flush()?;
    writeln!(io::stderr(), "this goes to the other stream")?;
    io::stderr().write_all(b"and so does this\n")?;
    let mut err = io::stderr().lock();
    writeln!(err, "{}", "and this")?;

    // a file that cannot be written to says so
    let mut shut = File::open("log.txt")?;
    println!("{}", writeln!(shut, "no").is_err());
    println!("{}", write!(shut, "").is_ok());
    Ok(())
}
