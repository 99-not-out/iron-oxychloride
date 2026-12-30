// `?` where it cannot pass on what went wrong: in a function that returns neither a Result nor
// an Option, on a Result where an Option is returned and the other way about, on what is
// neither, and where the error is not made into the one that the function returns. rustc says
// each at the `?`, and goes on with the function.

use std::error::Error;
use std::num::ParseIntError;

#[derive(Debug)]
struct Spark(String);

#[derive(Debug)]
struct Flint;

impl From<ParseIntError> for Spark {
    fn from(e: ParseIntError) -> Self { Spark(e.to_string()) }
}

fn read(text: &str) -> Result<u8, ParseIntError> { text.parse() }

fn struck() -> Result<u8, Flint> { Err(Flint) }

fn first(text: &str) -> Option<char> { text.chars().next() }

// in a function that returns a number, and in one that returns nothing
fn plain(text: &str) -> u8 {
    let n = read(text)?;
    n + 1
}

fn silent(text: &str) {
    let c = first(text)?;
    println!("{}", c);
}

// in a closure that returns a number, and in one that returns the other kind
fn within(text: &str) -> u8 {
    let twice = |t: &str| -> u8 { read(t)? * 2 };
    twice(text)
}

fn within_crossed(text: &str) -> Option<u8> {
    let half = |t: &str| -> Option<u8> { Some(read(t)? / 2) };
    let initial = |t: &str| -> Result<char, Spark> { Ok(first(t)?) };
    initial(text).ok().and(half(text))
}

// in a method, and in one that a trait gives
struct Lamp { wick: String }

impl Lamp {
    fn trimmed(&self) -> u8 {
        let n = read(&self.wick)?;
        n
    }

    fn held(&self) -> Option<u8> {
        let n = read(&self.wick)?;
        Some(n)
    }

    fn unlit(text: &str) -> Result<char, Spark> {
        let c = first(text)?;
        Ok(c)
    }
}

trait Lit {
    fn wick(&self) -> String;

    fn length(&self) -> usize {
        let c = first(&self.wick())?;
        c.len_utf8()
    }

    fn kept(&self) -> Result<char, Spark> {
        let c = first(&self.wick())?;
        Ok(c)
    }
}

impl Lit for Lamp {
    fn wick(&self) -> String { self.wick.clone() }
}

// one kind where the other is returned
fn crossed(text: &str) -> Option<u8> {
    let n = read(text)?;
    Some(n)
}

fn recrossed(text: &str) -> Result<char, Spark> {
    let c = first(text)?;
    Ok(c)
}

fn chained(text: &str) -> Result<u8, Spark> {
    let n = read(text)?.checked_add(1)?;
    Ok(n)
}

// on what is neither
fn neither(n: u8, text: &str) -> Result<u8, Spark> {
    let a = n?;
    let b = text.len()?;
    Ok(a + b as u8)
}

fn bare(flag: bool) -> bool { flag? }

// an error that is not made into the one returned
fn unconverted() -> Result<u8, Spark> {
    let n = struck()?;
    Ok(n)
}

fn narrowed(text: &str) -> Result<u8, Flint> {
    let n = read(text)?;
    Ok(n)
}

fn worded(text: &str) -> Result<u8, String> {
    let n = read(text)?;
    Ok(n)
}

fn numbered(text: &str) -> Result<u8, u32> {
    let n = read(text)? + struck()?;
    Ok(n)
}

// into a `Box<dyn Error>`, from what is no Error
fn boxed() -> Result<u8, Box<dyn Error>> {
    let n = struck()?;
    Ok(n)
}

fn main() {
    println!("{} {}", plain("7"), within("7"));
    silent("flint");
    println!("{:?} {:?} {:?}", crossed("7"), recrossed("7"), chained("7"));
    println!("{:?} {:?} {:?}", neither(7, "7"), unconverted(), narrowed("7"));
    println!("{:?} {:?} {:?}", worded("7"), numbered("7"), boxed().is_ok());
    let lamp = Lamp { wick: String::from("7") };
    println!("{:?} {} {:?} {:?}", within_crossed("7"), lamp.trimmed(), lamp.held(), Lamp::unlit("7"));
    println!("{} {:?} {}", lamp.length(), lamp.kept(), bare(true));
    let n = read("7")?;
    println!("{}", n);
}
