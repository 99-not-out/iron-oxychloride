// What an error says of itself by the two methods that came before `source`
// and `Display`: programs still write them, and call them.

#![allow(deprecated)]

use std::error::Error;
use std::fmt;
use std::io;

#[derive(Debug)]
enum Fault {
    Read(io::Error),
    Loop { from: String },
}

impl fmt::Display for Fault {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Fault::Read(error) => write!(f, "reading: {error}"),
            Fault::Loop { from } => write!(f, "a loop from {from}"),
        }
    }
}

impl Error for Fault {
    fn description(&self) -> &str {
        match *self {
            Fault::Read(ref error) => error.description(),
            Fault::Loop { .. } => "a loop was found",
        }
    }
    fn cause(&self) -> Option<&dyn Error> {
        self.source()
    }
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Fault::Read(error) => Some(error),
            Fault::Loop { .. } => None,
        }
    }
}

// One that says nothing of itself.
#[derive(Debug)]
struct Plain;

impl fmt::Display for Plain {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("plain")
    }
}

impl Error for Plain {}

// One that has a cause, and no source.
#[derive(Debug)]
struct Older(Plain);

impl fmt::Display for Older {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("older")
    }
}

impl Error for Older {
    fn cause(&self) -> Option<&dyn Error> {
        Some(&self.0)
    }
}

fn told(error: &dyn Error) -> String {
    format!(
        "{error} / {} / {:?} / {:?}",
        error.description(),
        error.cause().map(|cause| cause.to_string()),
        error.source().map(|source| source.to_string())
    )
}

fn main() {
    let read = Fault::Read(io::Error::new(io::ErrorKind::NotFound, "no such thing"));
    println!("{}", read.description());
    println!("{}", told(&read));
    println!(
        "{}",
        told(&Fault::Loop {
            from: "a".to_string()
        })
    );
    println!("{} {}", Plain.description(), Plain.cause().is_none());
    println!("{}", told(&Plain));
    println!("{}", told(&Older(Plain)));
    println!("{}", told(&"x".parse::<u8>().unwrap_err()));
    println!("{}", io::Error::from(io::ErrorKind::Other).description());
    let boxed: Box<dyn Error> = Box::new(Older(Plain));
    println!("{} {}", boxed.description(), boxed.cause().unwrap());
}
