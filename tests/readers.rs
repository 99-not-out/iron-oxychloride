// Readers: lines and bytes from files, from memory, and from whatever a
// function is handed.

use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Cursor, Read};

// Tide tables: "port,high,low" on each line.
fn range_of(line: &str) -> Option<(String, f64)> {
    let mut parts = line.split(',');
    let port = parts.next()?.trim().to_string();
    let high: f64 = parts.next()?.trim().parse().ok()?;
    let low: f64 = parts.next()?.trim().parse().ok()?;
    Some((port, high - low))
}

// generic over what is read
fn widest<R: BufRead>(reader: R) -> io::Result<Option<(String, f64)>> {
    let mut best: Option<(String, f64)> = None;
    for line in reader.lines() {
        let line = line?;
        if let Some((port, range)) = range_of(&line) {
            if best.as_ref().map_or(true, |(_, r)| range > *r) {
                best = Some((port, range));
            }
        }
    }
    Ok(best)
}

// by `impl Trait`
fn count_lines(reader: impl BufRead) -> usize {
    reader.lines().count()
}

// through a trait object
fn first_line(reader: &mut dyn BufRead) -> io::Result<String> {
    let mut line = String::new();
    reader.read_line(&mut line)?;
    Ok(line.trim_end().to_string())
}

// any reader at all, a few bytes at a time
fn checksum<R: Read>(mut source: R) -> io::Result<(usize, u32)> {
    let mut chunk = [0u8; 7];
    let mut total = 0;
    let mut sum = 0u32;
    loop {
        let n = source.read(&mut chunk)?;
        if n == 0 {
            return Ok((total, sum));
        }
        total += n;
        for b in &chunk[..n] {
            sum = (sum * 31 + *b as u32) % 65521;
        }
    }
}

fn lines_of(path: &str) -> io::Result<io::Lines<BufReader<File>>> {
    let file = File::open(path)?;
    Ok(BufReader::new(file).lines())
}

fn open(name: &str) -> io::Result<Box<dyn Read>> {
    if name == "-" {
        Ok(Box::new("from memory".as_bytes()))
    } else {
        Ok(Box::new(File::open(name)?))
    }
}

fn main() -> io::Result<()> {
    fs::write(
        "tides.csv",
        "Dover, 6.7, 0.8\nOban,4.0,0.7\r\n\nnot a line\nAvonmouth, 13.2, 0.6\nLeith,5.6,0.9",
    )?;

    // line by line, the endings taken off
    let reader = BufReader::new(File::open("tides.csv")?);
    for (i, line) in reader.lines().enumerate() {
        let line = line?;
        println!("{} {:?} {:?}", i + 1, line, range_of(&line).map(|(port, _)| port));
    }

    // read_line keeps the ending, adds to what is there, and says 0 at the end
    let mut reader = BufReader::new(File::open("tides.csv")?);
    let mut line = String::new();
    let mut sizes = Vec::new();
    loop {
        line.clear();
        let n = reader.read_line(&mut line)?;
        if n == 0 {
            break;
        }
        sizes.push(n);
        if line.ends_with("\r\n") {
            println!("a line from another system: {:?}", line);
        }
    }
    println!("{:?} then {}", sizes, reader.read_line(&mut line)?);
    let mut two = String::from("> ");
    let mut again = BufReader::new(File::open("tides.csv")?);
    again.read_line(&mut two)?;
    again.read_line(&mut two)?;
    println!("{:?}", two);

    // the same functions, whatever they read from
    println!("{:?}", widest(BufReader::new(File::open("tides.csv")?))?);
    println!("{:?}", widest("Wick,3.5,0.8\nHull,7.3,0.9\n".as_bytes())?);
    println!("{:?}", widest(Cursor::new("Cobh,4.1,0.4\n"))?);
    println!("{:?}", widest(&b"no tides here\n"[..])?);
    println!("{}", count_lines(BufReader::new(File::open("tides.csv")?)));
    println!("{}", count_lines("one\ntwo\n\nfour".as_bytes()));
    println!("{}", count_lines(Cursor::new(String::new())));
    let mut from_file = BufReader::new(File::open("tides.csv")?);
    println!("{:?}", first_line(&mut from_file)?);
    println!("{:?}", first_line(&mut from_file)?);
    let mut in_memory = Cursor::new(vec![b'h', b'i', b'\n', b'x']);
    println!("{:?}", first_line(&mut in_memory)?);
    println!("{:?}", first_line(&mut "borrowed\nbytes".as_bytes())?);
    println!("{:?}", checksum(File::open("tides.csv")?)?);
    println!("{:?}", checksum(BufReader::new(File::open("tides.csv")?))?);
    println!("{:?}", checksum(&fs::read("tides.csv")?[..])?);
    println!("{:?}", checksum(Cursor::new(fs::read("tides.csv")?))?);
    println!("{:?}", checksum("".as_bytes())?);
    let mut file = File::open("tides.csv")?;
    println!("{:?}", checksum(&mut file)?);
    println!("{:?}", checksum(&mut file)?);

    // a function that hands back the lines themselves
    let ports: Vec<String> = lines_of("tides.csv")?
        .map_while(Result::ok)
        .filter_map(|line| range_of(&line))
        .map(|(port, _)| port)
        .collect();
    println!("{:?}", ports);
    println!("{}", lines_of("nowhere.csv").is_err());
    let all: io::Result<Vec<String>> = lines_of("tides.csv")?.collect();
    println!("{}", all?.len());

    // a slice of bytes is a reader, and reading moves it along
    let mut data: &[u8] = b"keel\nmast\nsail";
    let mut word = String::new();
    println!("{} {:?} {}", data.read_line(&mut word)?, word, data.len());
    let mut three = [0u8; 3];
    data.read_exact(&mut three)?;
    println!("{:?} {:?}", three, data);
    let mut rest = Vec::new();
    println!("{} {:?} {:?}", data.read_to_end(&mut rest)?, rest, data);
    println!("{} {}", data.read(&mut three)?, data.is_empty());
    let mut text = String::from("was: ");
    let mut more: &[u8] = "caf\u{e9} au lait".as_bytes();
    println!("{} {:?}", more.read_to_string(&mut text)?, text);
    let short: &[u8] = b"ab";
    println!("{:?}", short.lines().collect::<Vec<_>>());

    // up to a byte of your choosing
    let mut fields = BufReader::new("alpha;beta;;gamma".as_bytes());
    let mut field = Vec::new();
    loop {
        field.clear();
        let n = fields.read_until(b';', &mut field)?;
        if n == 0 {
            break;
        }
        println!("{} {:?}", n, String::from_utf8_lossy(&field));
    }
    for piece in Cursor::new("1|22||333|").split(b'|') {
        print!("{:?} ", piece?);
    }
    println!();

    // byte by byte
    let mut vowels = 0;
    for byte in BufReader::new(File::open("tides.csv")?).bytes() {
        if b"aeiou".contains(&byte?) {
            vowels += 1;
        }
    }
    println!("{} vowels", vowels);
    let codes: Vec<u8> = "h\u{e9}!".as_bytes().bytes().map(|b| b.unwrap()).collect();
    println!("{:?}", codes);

    // a cursor keeps its place, and can be put somewhere else
    let mut cursor = Cursor::new(b"0123456789".to_vec());
    let mut four = [0u8; 4];
    cursor.read_exact(&mut four)?;
    println!("{:?} at {}", four, cursor.position());
    cursor.set_position(8);
    let mut tail = String::new();
    println!("{} {:?} at {}", cursor.read_to_string(&mut tail)?, tail, cursor.position());
    cursor.set_position(20);
    println!("{} at {}", cursor.read(&mut four)?, cursor.position());
    println!("{} {:?}", cursor.get_ref().len(), cursor);
    let back: Vec<u8> = cursor.into_inner();
    println!("{}", back.len());
    let mut words = Cursor::new("one two");
    let mut buf = String::new();
    words.read_to_string(&mut buf)?;
    println!("{:?} {:?} {}", buf, words.into_inner(), buf.len());

    // by_ref: part of the way with one adaptor, the rest another way
    let mut reader = BufReader::new(File::open("tides.csv")?);
    let head: Vec<String> = reader.by_ref().lines().take(2).map(|l| l.unwrap()).collect();
    let mut remaining = String::new();
    reader.read_to_string(&mut remaining)?;
    println!("{:?} then {} more bytes", head, remaining.len());

    // chosen while running
    for name in ["-", "tides.csv", "ghost.csv"] {
        match open(name) {
            Ok(mut source) => {
                let mut text = String::new();
                source.read_to_string(&mut text)?;
                println!("{}: {} bytes, {:?}", name, text.len(), text.lines().next());
            }
            Err(e) => println!("{}: {}", name, e),
        }
    }
    println!("{:?}", io::read_to_string(File::open("tides.csv")?)?.lines().last());

    // bytes that are not text
    fs::write("mixed.txt", [b'o', b'k', b'\n', 0xc3, 0x28, b'\n', b'e', b'n', b'd', b'\n'])?;
    for line in BufReader::new(File::open("mixed.txt")?).lines() {
        match line {
            Ok(text) => println!("{:?}", text),
            Err(e) => println!("{:?}: {}", e.kind(), e),
        }
    }
    let mut partial = String::from("so far: ");
    let mut mixed = BufReader::new(File::open("mixed.txt")?);
    println!("{:?}", mixed.read_line(&mut partial)?);
    println!("{} {:?}", mixed.read_line(&mut partial).is_err(), partial);
    println!("{:?} {:?}", mixed.read_line(&mut partial)?, partial);

    // the reader a BufReader was made around
    let wrapped = BufReader::new(File::open("tides.csv")?);
    println!("{}", wrapped.get_ref().metadata()?.len());
    let mut inner: File = wrapped.into_inner();
    let mut start = [0u8; 5];
    inner.read_exact(&mut start)?;
    println!("{:?}", String::from_utf8_lossy(&start));
    Ok(())
}
