// Files: making them, writing to them, reading them back.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

// What a file holds, with the bytes that are not plain text shown as numbers.
fn show(path: &Path) -> io::Result<String> {
    let bytes = fs::read(path)?;
    let mut out = String::new();
    for b in &bytes {
        match *b {
            b'\n' => out.push_str("\\n"),
            b' '..=b'~' => out.push(*b as char),
            other => out.push_str(&format!("<{}>", other)),
        }
    }
    Ok(format!("{} [{}] {}", path.display(), bytes.len(), out))
}

fn write_log(path: &Path, entries: &[(&str, u32)]) -> io::Result<usize> {
    let mut file = File::create(path)?;
    let mut written = 0;
    for (what, depth) in entries {
        let line = format!("{} at {} fathoms\n", what, depth);
        file.write_all(line.as_bytes())?;
        written += line.len();
    }
    file.flush()?;
    Ok(written)
}

fn slurp(path: &Path) -> io::Result<String> {
    let mut file = File::open(path)?;
    let mut text = String::from("> ");
    let n = file.read_to_string(&mut text)?;
    assert_eq!(n + 2, text.len());
    Ok(text)
}

fn append(path: &Path, line: &str) -> io::Result<()> {
    let mut file = OpenOptions::new().append(true).open(path)?;
    file.write_all(line.as_bytes())?;
    file.write_all(b"\n")
}

fn main() -> io::Result<()> {
    let log = PathBuf::from("soundings.log");

    // create, write, read back
    let n = write_log(&log, &[("sand", 4), ("shell", 11), ("mud", 23)])?;
    println!("wrote {} bytes", n);
    println!("{}", show(&log)?);
    print!("{}", slurp(&log)?);

    // File::create on a file that is there empties it
    {
        let mut again = File::create(&log)?;
        let took = again.write(b"rock at 2 fathoms\n")?;
        println!("write took {}", took);
    }
    println!("{}", show(&log)?);

    // appending
    append(&log, "weed at 7 fathoms")?;
    append(&log, "")?;
    append(&log, "wreck at 31 fathoms")?;
    println!("{}", show(&log)?);
    println!("{}", fs::metadata(&log)?.len());

    // the whole-file functions take text or bytes, and any kind of path
    fs::write("chart.txt", "N 50\u{b0} 06'\n")?;
    fs::write(String::from("empty.txt"), "")?;
    fs::write(Path::new("raw.bin"), [0u8, 255, 16, 10])?;
    fs::write("owned.txt", String::from("owned text"))?;
    fs::write("vec.bin", vec![7u8; 3])?;
    fs::write("lit.bin", b"lit\x01")?;
    for name in ["chart.txt", "empty.txt", "raw.bin", "owned.txt", "vec.bin", "lit.bin"] {
        println!("{}", show(Path::new(name))?);
    }
    let chart = fs::read_to_string("chart.txt")?;
    println!("{:?} {} chars, {} bytes", chart, chart.chars().count(), chart.len());
    println!("{:?}", fs::read("raw.bin")?);
    println!("{:?}", fs::read_to_string("empty.txt")?);

    // reading in pieces
    let mut file = File::open("owned.txt")?;
    let mut first = [0u8; 5];
    file.read_exact(&mut first)?;
    let mut rest = Vec::new();
    let got = file.read_to_end(&mut rest)?;
    println!("{:?} then {} more: {:?}", first, got, rest);
    let mut nothing = [9u8; 4];
    println!("at the end: {} {:?}", file.read(&mut nothing)?, nothing);
    let mut small = [0u8; 4];
    let mut file = File::open("owned.txt")?;
    let mut pieces = Vec::new();
    loop {
        let n = file.read(&mut small)?;
        if n == 0 {
            break;
        }
        pieces.push(small[..n].to_vec());
    }
    println!("{:?}", pieces);

    // options: write without truncating, then with
    {
        let mut over = OpenOptions::new().write(true).open("owned.txt")?;
        over.write_all(b"OWN")?;
    }
    println!("{}", show(Path::new("owned.txt"))?);
    {
        let mut cut = OpenOptions::new().write(true).truncate(true).open("owned.txt")?;
        cut.write_all(b"cut")?;
    }
    println!("{}", show(Path::new("owned.txt"))?);
    {
        let mut made = OpenOptions::new().write(true).create(true).open("made.txt")?;
        made.write_all(b"made")?;
        let mut kept = File::options().create(true).append(true).open("made.txt")?;
        kept.write_all(b" and kept")?;
    }
    println!("{}", show(Path::new("made.txt"))?);
    {
        let mut fresh = OpenOptions::new().write(true).create_new(true).open("fresh.txt")?;
        fresh.write_all(b"fresh")?;
        let mut newer = File::create_new("newer.txt")?;
        newer.write_all(b"newer")?;
    }
    println!("{}", show(Path::new("fresh.txt"))?);
    println!("{}", show(Path::new("newer.txt"))?);

    // made if it is not there, and emptied if it is
    for round in ["first", "2nd"] {
        let mut anew = OpenOptions::new().write(true).create(true).truncate(true).open("anew.txt")?;
        anew.write_all(round.as_bytes())?;
        println!("{}", show(Path::new("anew.txt"))?);
    }
    // appending to a file that this very call makes: nothing to truncate
    let begun = OpenOptions::new().append(true).truncate(true).create_new(true).open("begun.txt");
    println!("{} {}", begun.is_ok(), fs::metadata("begun.txt")?.len());
    // fs::write leaves nothing of what was there
    fs::write("anew.txt", "a good deal longer than before")?;
    fs::write("anew.txt", [b'o', b'k'])?;
    println!("{}", show(Path::new("anew.txt"))?);

    // one handle, read from and then written to
    {
        let mut both = OpenOptions::new().read(true).write(true).open("made.txt")?;
        let mut word = [0u8; 4];
        both.read_exact(&mut word)?;
        both.write_all(b"!!!!")?;
        let mut tail = String::new();
        both.read_to_string(&mut tail)?;
        println!("{:?} {:?}", word, tail);
    }
    println!("{}", show(Path::new("made.txt"))?);

    // what is known about a file
    let meta = fs::metadata("made.txt")?;
    println!("{} {} {}", meta.len(), meta.is_file(), meta.is_dir());
    let open = File::open("made.txt")?;
    println!("{}", open.metadata()?.len());
    let shrunk = OpenOptions::new().write(true).open("made.txt")?;
    shrunk.set_len(4)?;
    println!("{}", show(Path::new("made.txt"))?);
    shrunk.set_len(6)?;
    shrunk.sync_all()?;
    println!("{}", show(Path::new("made.txt"))?);

    // a String already holding something is added to
    let mut gathered = String::from("log: ");
    for name in ["made.txt", "fresh.txt"] {
        File::open(name)?.read_to_string(&mut gathered)?;
        gathered.push('|');
    }
    println!("{:?}", gathered);
    Ok(())
}
