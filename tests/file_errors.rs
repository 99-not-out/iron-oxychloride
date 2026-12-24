// What goes wrong with files, and what an io::Error says about it.

use std::error::Error;
use std::fmt;
use std::fs::{self, File, OpenOptions};
use std::io::{self, ErrorKind, Read, Write};

fn describe(what: &str, e: &io::Error) {
    println!("{}: {}", what, e);
    println!("    {:?}", e);
    println!("    kind {:?}, os error {:?}", e.kind(), e.raw_os_error());
}

fn first_line(path: &str) -> Result<String, io::Error> {
    let text = fs::read_to_string(path)?;
    match text.lines().next() {
        Some(line) => Ok(line.to_string()),
        None => Err(io::Error::new(ErrorKind::UnexpectedEof, format!("{} is empty", path))),
    }
}

// an error of the program's own, with an io::Error inside it
#[derive(Debug)]
enum LogError {
    Io(io::Error),
    Blank(usize),
}

impl fmt::Display for LogError {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            LogError::Io(e) => write!(f, "log unreadable: {}", e),
            LogError::Blank(n) => write!(f, "line {} is blank", n),
        }
    }
}

impl Error for LogError {}

impl From<io::Error> for LogError {
    fn from(e: io::Error) -> Self {
        LogError::Io(e)
    }
}

fn count_entries(path: &str) -> Result<usize, LogError> {
    let text = fs::read_to_string(path)?;
    for (i, line) in text.lines().enumerate() {
        if line.trim().is_empty() {
            return Err(LogError::Blank(i + 1));
        }
    }
    Ok(text.lines().count())
}

fn boxed(path: &str) -> Result<usize, Box<dyn Error>> {
    let mut file = File::open(path)?;
    let mut text = String::new();
    file.read_to_string(&mut text)?;
    let n: usize = text.trim().parse()?;
    Ok(n)
}

fn sort_out(kind: ErrorKind) -> &'static str {
    match kind {
        ErrorKind::NotFound => "nothing there",
        ErrorKind::AlreadyExists | ErrorKind::PermissionDenied => "in the way",
        ErrorKind::InvalidInput | ErrorKind::InvalidData => "nonsense",
        _ => "something else",
    }
}

fn main() {
    // a file that is not there
    match File::open("ghost.txt") {
        Ok(_) => println!("opened a ghost"),
        Err(e) => describe("open", &e),
    }
    let e = fs::read_to_string("ghost.txt").unwrap_err();
    println!("{}", e.kind() == ErrorKind::NotFound);
    println!("{}", sort_out(e.kind()));
    println!("{}", e.to_string());

    // one that is in the way
    fs::write("taken.txt", "x").unwrap();
    let e = File::create_new("taken.txt").unwrap_err();
    describe("create_new", &e);
    println!("{}", sort_out(e.kind()));
    if let Err(e) = OpenOptions::new().write(true).create_new(true).open("taken.txt") {
        println!("{:?}", e.kind());
    }

    // a directory is not a file
    fs::create_dir("hold").unwrap();
    describe("read a directory", &fs::read_to_string("hold").unwrap_err());
    describe("write a directory", &fs::write("hold", "x").unwrap_err());
    describe("a file as a directory", &File::open("taken.txt/inside").unwrap_err());
    describe("no such directory", &File::create("nowhere/new.txt").unwrap_err());

    // the wrong way round
    let mut reading = File::open("taken.txt").unwrap();
    describe("write to a file open for reading", &reading.write_all(b"y").unwrap_err());
    let mut writing = File::create("taken.txt").unwrap();
    let mut text = String::new();
    describe("read a file open for writing", &writing.read_to_string(&mut text).unwrap_err());

    // options that make no sense
    describe("no access", &OpenOptions::new().open("taken.txt").unwrap_err());
    describe("create without write", &OpenOptions::new().read(true).create(true).open("x").unwrap_err());
    describe("truncate without write", &OpenOptions::new().truncate(true).open("x").unwrap_err());
    describe(
        "append and truncate",
        &OpenOptions::new().append(true).truncate(true).open("x").unwrap_err(),
    );

    // copying what is not a file, or onto what is not one
    fs::create_dir("berth").unwrap();
    describe("copy a directory", &fs::copy("berth", "berth-too").unwrap_err());
    println!("{}", fs::metadata("berth-too").is_ok());
    describe("copy onto a directory", &fs::copy("taken.txt", "berth").unwrap_err());
    describe("copy what is not there", &fs::copy("gone.txt", "anywhere").unwrap_err());

    // a name that no file can have
    describe("a NUL in the name", &File::open("ta\0ken.txt").unwrap_err());
    describe("and in a directory's", &fs::create_dir("lo\0ft").unwrap_err());

    // text that is not text
    fs::write("bad.txt", [b'o', b'k', 0xff, b'\n']).unwrap();
    describe("not UTF-8", &fs::read_to_string("bad.txt").unwrap_err());
    let mut text = String::from("kept");
    let e = File::open("bad.txt").unwrap().read_to_string(&mut text).unwrap_err();
    println!("{:?} {:?}", e.kind(), text);
    println!("{:?}", fs::read("bad.txt").unwrap());

    // too little to read
    fs::write("short.bin", [1u8, 2, 3]).unwrap();
    let mut five = [0u8; 5];
    describe("read_exact", &File::open("short.bin").unwrap().read_exact(&mut five).unwrap_err());

    // errors the program makes itself
    describe("made", &io::Error::new(ErrorKind::InvalidData, "checksum is off by 3"));
    describe("other", &io::Error::other(String::from("the tide went out")));
    describe("from a kind", &io::Error::from(ErrorKind::TimedOut));
    describe("from a number", &io::Error::from_raw_os_error(13));
    let converted: io::Error = ErrorKind::Interrupted.into();
    describe("into", &converted);
    describe("wrapping", &io::Error::new(ErrorKind::Other, LogError::Blank(4)));
    println!("{:#?}", io::Error::from_raw_os_error(2));
    println!("{:#?}", io::Error::new(ErrorKind::WriteZero, "nothing went in"));

    // kinds are values like any other
    let kinds = [ErrorKind::NotFound, ErrorKind::AlreadyExists, ErrorKind::UnexpectedEof, ErrorKind::Other];
    for kind in kinds {
        println!("{:?}: {} / {}", kind, kind, sort_out(kind));
    }
    println!("{}", kinds[0] == ErrorKind::NotFound && kinds[1] != kinds[2]);
    let copy = kinds[2];
    println!("{:?} {:?}", copy, kinds[2]);

    // `?` on the way out
    println!("{:?}", first_line("taken.txt").map_err(|e| e.to_string()));
    fs::write("one.txt", "42 fathoms\nmore\n").unwrap();
    println!("{:?}", first_line("one.txt").map_err(|e| e.kind()));
    println!("{:?}", first_line("ghost.txt").map_err(|e| e.kind()));
    match count_entries("ghost.txt") {
        Err(e) => println!("{} / {:?}", e, e),
        Ok(n) => println!("{} entries", n),
    }
    fs::write("gaps.txt", "a\n\nb\n").unwrap();
    match count_entries("gaps.txt") {
        Err(e) => println!("{} / {:?}", e, e),
        Ok(n) => println!("{} entries", n),
    }
    println!("{:?}", count_entries("one.txt").map_err(|e| e.to_string()));
    for path in ["ghost.txt", "one.txt", "num.txt"] {
        if path == "num.txt" {
            fs::write(path, " 17\n").unwrap();
        }
        match boxed(path) {
            Ok(n) => println!("{} holds {}", path, n),
            Err(e) => println!("{}: {} / {:?}", path, e, e),
        }
    }
    let unwrapped = File::open("ghost.txt").map(|_| "there").unwrap_or_else(|e| {
        if e.kind() == ErrorKind::NotFound { "not there" } else { "broken" }
    });
    println!("{}", unwrapped);
}
