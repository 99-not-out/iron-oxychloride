// `write!(w, ..)` is `w.write_fmt(format_args!(..))`: of whatever has a
// `write_fmt`, be it of its own or by a trait that is none of the library's.

use std::fmt;

// has one of its own, which answers with what it likes
struct Log(Vec<String>);

impl Log {
    fn write_fmt(&mut self, line: fmt::Arguments) -> usize {
        self.0.push(line.to_string());
        self.0.len()
    }
}

// what can be written to until it is full
trait Sheet {
    type Error: fmt::Debug;
    fn put(&mut self, text: &str) -> Result<(), Self::Error>;
    fn write_fmt(&mut self, text: fmt::Arguments<'_>) -> Result<(), Self::Error> {
        self.put(&text.to_string())
    }
    fn heading(&mut self, number: u8) -> Result<(), Self::Error> {
        writeln!(self, "== {number} ==")
    }
}

#[derive(Debug, PartialEq)]
struct Full(usize);

struct Card {
    text: String,
    room: usize,
}

impl Sheet for Card {
    type Error = Full;
    fn put(&mut self, text: &str) -> Result<(), Full> {
        if text.len() > self.room {
            return Err(Full(text.len() - self.room));
        }
        self.room -= text.len();
        self.text += text;
        Ok(())
    }
}

// (and a String, which the library writes into as well)
impl Sheet for String {
    type Error = ();
    fn put(&mut self, text: &str) -> Result<(), ()> {
        self.push_str(&text.to_uppercase());
        Ok(())
    }
}

fn two_lines<S: Sheet>(sheet: &mut S, what: &str) -> Result<(), S::Error> {
    writeln!(sheet, "1. {what}")?;
    writeln!(sheet)?;
    write!(sheet, "{:>3}. {what:?}", 2)
}

fn of_any_size<S: Sheet + ?Sized>(sheet: &mut S) -> Result<(), S::Error> {
    write!(sheet, "({})", 'x')
}

fn by_object(sheet: &mut dyn Sheet<Error = Full>) -> Result<(), Full> {
    write!(sheet, "<")?;
    of_any_size(sheet)?;
    write!(sheet, ">")
}

fn owned<S: Sheet>(mut sheet: S) -> S {
    write!(sheet, "mine").unwrap();
    sheet
}

struct Clerk<'a, S> {
    sheet: &'a mut S,
    lines: u32,
}

impl<'a, S: Sheet> Clerk<'a, S> {
    fn line(&mut self) -> Result<u32, S::Error> {
        self.lines += 1;
        writeln!(self.sheet, "line {}", self.lines)?;
        Ok(self.lines)
    }
}

// where the library's trait is in scope and the program's is not
mod plain {
    use std::fmt::Write;

    pub fn note(text: &mut String) -> std::fmt::Result {
        write!(text, "low{}", 1)
    }

    pub fn by_bound<W: Write>(to: &mut W) -> std::fmt::Result {
        write!(to, "bound")
    }

    pub fn by_its_bound<S: super::Sheet>(to: &mut S) -> Result<(), S::Error> {
        write!(to, "bound")
    }
}

fn main() {
    let mut log = Log(vec![]);
    let first = write!(log, "a{}", 1);
    println!("{first} {} {:?}", writeln!(&mut log, "b"), log.0);

    let mut card = Card {
        text: String::new(),
        room: 40,
    };
    println!("{:?}", two_lines(&mut card, "tea"));
    println!("{:?} {:?}", card.heading(7), by_object(&mut card));
    println!("{:?} {}", card.text, card.room);
    let full: Result<(), Full> = write!(card, "{:>30}", "much");
    println!("{full:?} {}", owned(card).text.len());

    let mut text = String::new();
    write!(text, "loud ").unwrap();
    plain::note(&mut text).unwrap();
    plain::by_bound(&mut text).unwrap();
    plain::by_its_bound(&mut text).unwrap();
    println!("{text}");

    let mut clerk = Clerk {
        sheet: &mut text,
        lines: 0,
    };
    println!("{:?} {:?}", clerk.line(), clerk.line());
    println!("{text:?}");
}
