// The program's own File, Error, Cursor and Write do not get in the way of
// the standard library's, which are still there under their full names.

use std::fmt;

#[derive(Debug)]
struct File {
    name: String,
    pages: u32,
}

impl File {
    fn open(name: &str) -> File {
        File { name: name.to_string(), pages: 0 }
    }

    fn create(name: &str, pages: u32) -> File {
        File { name: name.to_uppercase(), pages }
    }

    fn metadata(&self) -> Metadata {
        Metadata(self.pages * 2)
    }
}

#[derive(Debug, PartialEq)]
struct Metadata(u32);

#[derive(Debug)]
enum Error {
    Torn(u32),
    Io(std::io::Error),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Error::Torn(page) => write!(f, "page {} is torn", page),
            Error::Io(e) => write!(f, "cabinet: {}", e),
        }
    }
}

impl From<std::io::Error> for Error {
    fn from(e: std::io::Error) -> Error {
        Error::Io(e)
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum ErrorKind {
    Mild,
    NotFound,
}

struct Cursor {
    at: usize,
}

impl Cursor {
    fn new(at: usize) -> Cursor {
        Cursor { at }
    }

    fn position(&self) -> String {
        format!("line {}", self.at)
    }
}

// a trait of the program's own, named as the library's is
trait Write {
    fn write(&self, what: &str) -> String;
}

impl Write for File {
    fn write(&self, what: &str) -> String {
        format!("{} <- {}", self.name, what)
    }
}

fn shelve(name: &str) -> Result<usize, Error> {
    let text = std::fs::read_to_string(name)?;
    if text.is_empty() {
        return Err(Error::Torn(1));
    }
    Ok(text.len())
}

fn main() {
    // the program's own
    let draft = File::open("draft");
    let fair = File::create("fair copy", 12);
    println!("{:?} {:?}", draft, fair);
    println!("{:?} {}", fair.metadata(), draft.metadata() == Metadata(0));
    println!("{}", fair.write("a line"));
    println!("{} {}", Error::Torn(3), Cursor::new(7).position());
    let kind = ErrorKind::NotFound;
    println!("{:?} {}", kind, kind == ErrorKind::Mild);

    // the library's, by their full names
    std::fs::write("ledger.txt", "ink").unwrap();
    let mut real = std::fs::File::open("ledger.txt").unwrap();
    let mut text = String::new();
    std::io::Read::read_to_string(&mut real, &mut text).unwrap();
    let meta: std::fs::Metadata = real.metadata().unwrap();
    println!("{:?} {}", text, meta.len());
    let missing = std::fs::File::open("lost.txt").unwrap_err();
    println!("{:?} {}", missing.kind(), missing.kind() == std::io::ErrorKind::NotFound);
    let made = std::io::Error::new(std::io::ErrorKind::InvalidInput, "smudged");
    println!("{} {:?}", made, made.kind());
    let mut bytes = std::io::Cursor::new(vec![1u8, 2, 3]);
    bytes.set_position(2);
    let rest: std::io::Result<Vec<u8>> = std::io::Read::bytes(bytes).collect();
    println!("{:?}", rest);
    let mut out: Vec<u8> = Vec::new();
    std::io::Write::write_all(&mut out, b"both kinds of Write").unwrap();
    println!("{}", out.len());

    // and the two together
    println!("{:?}", shelve("ledger.txt").map_err(|e| e.to_string()));
    std::fs::write("blank.txt", "").unwrap();
    println!("{:?}", shelve("blank.txt").map_err(|e| e.to_string()));
    match shelve("lost.txt") {
        Err(Error::Io(e)) => println!("{} / {:?}", Error::Io(std::io::Error::from(e.kind())), e.kind()),
        other => println!("{:?}", other),
    }
}
