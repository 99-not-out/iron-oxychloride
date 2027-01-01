// What an error is, and what an io::Error was made of.

use std::error::Error;
use std::fmt;
use std::io::{self, ErrorKind};

#[derive(Debug, PartialEq)]
struct Leak {
    litres: u32,
}
impl fmt::Display for Leak {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} litres", self.litres)
    }
}
impl Error for Leak {}

#[derive(Debug, PartialEq, Clone, Copy)]
enum Fault {
    Stuck,
    Worn(u8),
}
impl fmt::Display for Fault {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}
impl Error for Fault {}

fn leak(e: &io::Error) -> Option<&Leak> {
    e.get_ref().and_then(|inner| inner.downcast_ref::<Leak>())
}

fn told(e: &(dyn Error + 'static)) -> String {
    if let Some(leak) = e.downcast_ref::<Leak>() {
        format!("a leak of {}", leak.litres)
    } else if let Some(Fault::Worn(by)) = e.downcast_ref() {
        format!("worn by {by}")
    } else {
        format!("{e}, a leak: {}", e.is::<Leak>())
    }
}

fn main() {
    let mut e = io::Error::new(ErrorKind::Other, Leak { litres: 3 });
    println!(
        "{:?} {}",
        leak(&e),
        e.get_ref().is_some_and(|inner| inner.is::<Fault>())
    );
    if let Some(leak) = e.get_mut().and_then(|inner| inner.downcast_mut::<Leak>()) {
        leak.litres += 1;
    }
    println!("{e} {e:?}");
    println!("{:?}", e.into_inner().map(|inner| inner.to_string()));

    let mut worn = io::Error::other(Fault::Worn(1));
    if let Some(fault) = worn
        .get_mut()
        .and_then(|inner| inner.downcast_mut::<Fault>())
    {
        *fault = Fault::Worn(2);
    }
    println!("{worn:?}");
    println!("{:?}", worn.downcast::<Fault>().ok());
    let back = io::Error::other(Fault::Stuck).downcast::<Leak>();
    println!("{:?}", back.map_err(|e| e.kind()));

    for e in [
        io::Error::from(ErrorKind::NotFound),
        io::Error::from_raw_os_error(2),
    ] {
        println!("{} {}", leak(&e).is_none(), e.get_ref().is_none());
        println!("{}", e.into_inner().is_none());
    }
    println!(
        "{:?}",
        io::Error::new(ErrorKind::InvalidData, "salt")
            .get_ref()
            .map(|e| e.to_string())
    );
    let full: io::Error = Vec::<u8>::new().try_reserve(usize::MAX).unwrap_err().into();
    println!("{full} {:?}", full.kind());

    println!(
        "{} / {} / {}",
        told(&Leak { litres: 9 }),
        told(&Fault::Worn(4)),
        told(&Fault::Stuck)
    );
    let mut boxed: Box<dyn Error + Send + Sync> = Box::new(Leak { litres: 5 });
    boxed.downcast_mut::<Leak>().unwrap().litres *= 2;
    match boxed.downcast::<Fault>() {
        Ok(fault) => println!("a fault: {fault}"),
        Err(other) => println!("{:?}", other.downcast::<Leak>().map(|leak| *leak)),
    }
    let text: Box<dyn Error> = "only words".into();
    println!("{} {text:?}", told(&*text));
}
