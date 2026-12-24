// A File behind a shared reference reads and writes as the File itself
// does: `&File` is a reader and a writer, so one handle that nobody owns
// mutably can serve several of them in turn.

use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};

struct Ledger<'a> {
    page: &'a File,
    entries: u32,
}

impl<'a> Ledger<'a> {
    fn enter(&mut self, what: &str, count: u32) -> io::Result<()> {
        self.entries += 1;
        writeln!(self.page, "{}: {}", what, count)
    }
}

fn total(source: impl Read) -> io::Result<u32> {
    let mut sum = 0;
    for line in BufReader::new(source).lines() {
        if let Some((_, count)) = line?.split_once(": ") {
            sum += count.parse::<u32>().unwrap_or(0);
        }
    }
    Ok(sum)
}

fn stamp(mut sink: impl Write, mark: &str) -> io::Result<()> {
    writeln!(sink, "-- {} --", mark)
}

fn through(sink: &mut dyn Write, word: &str) -> io::Result<()> {
    sink.write_all(word.as_bytes())?;
    sink.flush()
}

fn first_bytes<R: Read>(mut from: R, how_many: usize) -> io::Result<Vec<u8>> {
    let mut taken = vec![0; how_many];
    from.read_exact(&mut taken)?;
    Ok(taken)
}

fn main() -> io::Result<()> {
    let tally = File::create("tally.txt")?;
    // `tally` is not `mut`, and is written to all the same
    (&tally).write_all(b"oats: 12\n")?;
    {
        let mut buffered = BufWriter::new(&tally);
        writeln!(buffered, "rye: {}", 7)?;
        writeln!(buffered, "barley: {}", 30)?;
        buffered.flush()?;
    }
    stamp(&tally, "counted")?;
    let mut handle = &tally;
    handle.write_all(b"hops: 1\n")?;
    write!(handle, "malt: {}\n", 4)?;
    through(&mut handle, "yeast: 2\n")?;
    through(&mut &tally, "salt: 9\n")?;
    handle.flush()?;
    let mut ledger = Ledger { page: &tally, entries: 0 };
    ledger.enter("spelt", 5)?;
    ledger.enter("millet", 3)?;
    println!("{} entries, {} bytes", ledger.entries, tally.metadata()?.len());
    tally.sync_all()?;
    print!("{}", fs::read_to_string("tally.txt")?);

    // read through a shared reference, by one reader after another
    let stock = File::open("tally.txt")?;
    println!("{:?}", String::from_utf8_lossy(&first_bytes(&stock, 4)?));
    let mut reader = &stock;
    let mut word = [0u8; 5];
    let got = reader.read(&mut word)?;
    println!("{} {:?}", got, String::from_utf8_lossy(&word[..got]));
    println!("total {}", total(&stock)?);
    let mut rest = String::new();
    println!("{} more", (&stock).read_to_string(&mut rest)?);

    // bytes() takes the reference, and leaves the File where it was
    let again = File::open("tally.txt")?;
    let colons = (&again).bytes().filter(|byte| *byte.as_ref().unwrap() == b':').count();
    println!("{} colons in {} bytes", colons, again.metadata()?.len());
    let mut after = &again;
    let mut none = Vec::new();
    println!("{} left", after.read_to_end(&mut none)?);

    // from one shared handle to another
    let from = File::open("tally.txt")?;
    let to = File::create("copy.txt")?;
    let copied = io::copy(&mut &from, &mut &to)?;
    println!("copied {} of {}", copied, to.metadata()?.len());

    // one handle read from and written to, each time through a `&`
    let both = OpenOptions::new().read(true).write(true).open("copy.txt")?;
    let mut start = [0u8; 4];
    (&both).read_exact(&mut start)?;
    (&both).write_all(b" = ")?;
    let mut tail = String::new();
    BufReader::new(&both).read_line(&mut tail)?;
    println!("{:?} {:?}", String::from_utf8_lossy(&start), tail);
    println!("{:?}", fs::read_to_string("copy.txt")?.lines().next());

    // the standard streams, shared
    let out = io::stdout();
    stamp(&out, "shown")?;
    let mut shared = &out;
    shared.write_all(b"written through a shared Stdout\n")?;
    shared.flush()?;
    stamp(&io::stderr(), "and through a shared Stderr")?;
    Ok(())
}
