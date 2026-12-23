// Errors the way Rust programs write them: aliases for Result, `?` converting
// with From, Box<dyn Error>, and enum variants brought into scope with `use`.

use std::error;
use std::error::Error;
use std::fmt;
use std::num::ParseIntError;
use std::str::FromStr;

// ------------------------------------------------------------ aliases

type Result<T> = std::result::Result<T, Box<dyn error::Error>>;
type Pair<A, B = A> = (A, B);
type Grid<T> = Vec<Vec<T>>;
type Lookup<'a, T> = Option<&'a T>;
type Parsed = std::result::Result<i32, ParseIntError>;

fn first_cell(grid: &Grid<i32>) -> Lookup<'_, i32> {
    grid.first().and_then(|row| row.first())
}

fn aliases() {
    let p: Pair<i32, &str> = (1, "one");
    let twins: Pair<u8> = (7, 7);
    let grid: Grid<i32> = vec![vec![1, 2], vec![3]];
    let nothing: Grid<i32> = Vec::new();
    println!("{:?} {:?} {:?} {:?} {:?}", p, twins, grid, first_cell(&grid), first_cell(&nothing));
    let parsed: Parsed = "12".parse();
    println!("{:?}", parsed);
}

// ------------------------------------------------------------ use Enum::*

#[derive(Debug, Clone, Copy, PartialEq)]
enum Stage {
    Beginner,
    Advanced,
}

#[derive(Debug)]
enum Role {
    Student,
    Teacher(u32),
    Guest { days: u32 },
}

use crate::Stage::{Advanced, Beginner};
use Role::*;

fn introduce(stage: Stage, role: &Role) -> String {
    let level = match stage {
        Beginner => "starting out",
        Advanced => "well on the way",
    };
    let what = match role {
        Student => String::from("a student"),
        Teacher(years) => format!("a teacher of {} years", years),
        Guest { days } => format!("a guest for {} days", days),
    };
    format!("{}, {}", what, level)
}

fn imports() {
    let roles = vec![Student, Teacher(12), Guest { days: 3 }];
    for role in &roles {
        println!("{}", introduce(Beginner, role));
    }
    println!("{}", introduce(Advanced, &Teacher(1)));
    println!("{:?} {:?} {}", Advanced, Stage::Beginner, Beginner == Stage::Beginner);
    let make: fn(u32) -> Role = Teacher;
    println!("{:?}", make(4));
}

// ------------------------------------------------------------ Into

#[derive(Debug)]
struct Celsius(f64);

struct Fahrenheit(f64);

impl Into<Celsius> for Fahrenheit {
    fn into(self) -> Celsius {
        Celsius((self.0 - 32.0) * 5.0 / 9.0)
    }
}

impl Into<Celsius> for i32 {
    fn into(self) -> Celsius {
        Celsius(self as f64)
    }
}

#[derive(Debug)]
struct Name(String);

impl From<&str> for Name {
    fn from(s: &str) -> Self {
        Name(s.to_uppercase())
    }
}

#[derive(Debug)]
struct Len(usize);

// one conversion that borrows, one that consumes: Rust picks by the argument
impl From<&Name> for Len {
    fn from(n: &Name) -> Self {
        Len(n.0.len())
    }
}

impl From<Name> for Len {
    fn from(n: Name) -> Self {
        Len(n.0.len() * 100)
    }
}

fn conversions() {
    let boiling: Celsius = Fahrenheit(212.0).into();
    let cold: Celsius = (-5).into();
    println!("{:?} {:?} {:.1}", boiling, cold, boiling.0 + cold.0);

    let a: Name = "ada".into();
    let b = Name::from("bob");
    let c: Name = From::from("cy");
    let l1: Len = (&a).into();
    let l2 = Len::from(&b);
    let l3: Len = From::from(&c);
    let l4: Len = c.into();
    println!("{:?} {:?} {:?} {:?} {:?} {:?}", a, b, l1, l2, l3, l4);
    println!("{}", l1.0 + l2.0 + l3.0 + l4.0);

    let s: String = From::from("text");
    let n: i64 = From::from(7i32);
    let f: f64 = From::from(2.5f32);
    println!("{} {} {}", s, n, f);
    let words: Vec<String> = vec!["a", "b"].into_iter().map(From::from).collect();
    let names: Vec<Name> = vec!["x", "y"].into_iter().map(Name::from).collect();
    println!("{:?} {:?}", words, names);
}

// ------------------------------------------------------------ errors of your own

// Dice, written the way players write them: "2d6" is two six-sided dice.

#[derive(Debug)]
struct Nothing;

impl fmt::Display for Nothing {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "nothing to roll")
    }
}

// an error with no more to it than its message
impl error::Error for Nothing {}

#[derive(Debug)]
enum DiceError {
    NoDie,
    Count(ParseIntError),
    Sides(ParseIntError),
    Loaded { sides: u32 },
}

impl fmt::Display for DiceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DiceError::NoDie => write!(f, "expected something like 2d6"),
            DiceError::Count(..) => write!(f, "how many dice?"),
            DiceError::Sides(_) => f.write_str("how many sides?"),
            DiceError::Loaded { sides } => write!(f, "no die has {} sides", sides),
        }
    }
}

// an error that can say what was underneath it
impl Error for DiceError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match *self {
            DiceError::Count(ref inner) | DiceError::Sides(ref inner) => Some(inner),
            _ => None,
        }
    }
}

impl From<ParseIntError> for DiceError {
    fn from(inner: ParseIntError) -> Self {
        DiceError::Count(inner)
    }
}

// The most a roll can come to. The first `?` turns a ParseIntError into a
// DiceError through `From`; the second is told which variant to use.
fn dice(spec: &str) -> std::result::Result<u32, DiceError> {
    let Some((count, sides)) = spec.split_once('d') else {
        return Err(DiceError::NoDie);
    };
    let count: u32 = count.parse()?;
    let sides: u32 = sides.parse().map_err(DiceError::Sides)?;
    if sides < 2 {
        return Err(DiceError::Loaded { sides });
    }
    Ok(count * sides)
}

// `?` turns any error at all into a Box<dyn Error>
fn roll(line: &str) -> Result<u32> {
    let mut words = line.split_whitespace();
    let spec = words.next().ok_or(Nothing)?;
    let most = dice(spec)?;
    let bonus = match words.next() {
        Some(word) => word.parse::<u32>()?,
        None => 0,
    };
    if words.next().is_some() {
        return Err("one roll to a line".into());
    }
    if most == 0 {
        return Err(Box::new(Nothing));
    }
    if most + bonus > 100 {
        return Err(format!("{} is more than the table goes up to", most + bonus).into());
    }
    Ok(most + bonus)
}

// the same conversions, asked for by name
fn bonus(word: &str) -> Result<u32> {
    word.trim_start_matches('+').parse::<u32>().map_err(From::from)
}

fn first_bonus(words: &[&str]) -> Result<u32> {
    let word = words.iter().find(|w| w.starts_with('+')).ok_or_else(|| Nothing.into());
    word.and_then(|w| w.trim_start_matches('+').parse::<u32>().map_err(|e| e.into()))
}

// an error and everything underneath it, on one line
fn explain(e: &dyn Error) -> String {
    let mut text = e.to_string();
    let mut cause = e.source();
    while let Some(inner) = cause {
        text = format!("{} <- {}", text, inner);
        cause = inner.source();
    }
    text
}

fn show(what: &str, result: Result<u32>) {
    match result {
        Ok(n) => println!("{:>12} = {}", what, n),
        Err(e) => match e.source() {
            Some(cause) => println!("{:>12} ! {} ({})", what, e, cause),
            None => println!("{:>12} ! {}", what, e),
        },
    }
}

fn errors() {
    println!("{:?} {:?}", dice("2d6"), dice("10d10"));
    println!("{:?} {:?}", dice("six"), dice("xd6"));
    for spec in ["xd6", "2dx", "3d1", "d"] {
        match dice(spec) {
            Ok(most) => println!("{} comes to {}", spec, most),
            Err(e) => match e.source() {
                Some(cause) => println!("{}: {} because: {}", spec, e, cause),
                None => println!("{}: {} and that is all", spec, e),
            },
        }
    }
    println!("{}", DiceError::NoDie.source().is_none());
    println!("{}", explain(&DiceError::NoDie));
    if let Err(e) = dice("2d") {
        println!("{}", explain(&e));
    }

    for line in ["2d6", "3d8 4", "", "pair", "2d6 x", "1d20 5 more", "0d6", "9d12 1", "d4"] {
        show(line, roll(line));
    }
    show("+3", bonus("+3"));
    show("three", bonus("three"));
    show("first", first_bonus(&["2d6", "+2", "+9"]));
    show("none", first_bonus(&["2d6"]));
    show("bad", first_bonus(&["+much"]));
    if let Err(e) = roll("3dd") {
        println!("{}", explain(e.as_ref()));
    }

    let e: Box<dyn Error> = From::from("a message is an error too");
    println!("{} / {:?}", e, e);
    let e: Box<dyn Error> = Box::new(DiceError::NoDie);
    println!("{} / {:?} / {}", e, e, e.to_string().len());
    let e: Box<dyn Error> = From::from(String::from("owned"));
    let sendable: Box<dyn Error + Send + Sync> = "sendable".into();
    println!("{} / {}", e, sendable);
}

// ------------------------------------------------------------ FromStr

// file permissions: "750" is everything for the owner, read and execute for
// the group, nothing for anyone else
#[derive(Debug, PartialEq)]
struct Perms(u8, u8, u8);

impl FromStr for Perms {
    type Err = ParseIntError;

    fn from_str(text: &str) -> std::result::Result<Self, Self::Err> {
        let bits = u16::from_str_radix(text.trim_start_matches("0o"), 8)?;
        Ok(Perms((bits >> 6) as u8 & 7, (bits >> 3) as u8 & 7, bits as u8 & 7))
    }
}

fn from_str() {
    println!("{:?} {:?}", u64::from_str("42"), i8::from_str("300").is_err());
    println!("{:?} {:?}", f64::from_str("2.5"), f32::from_str("x").is_err());
    println!("{:?} {:?}", Perms::from_str("0o750"), "644".parse::<Perms>());
    println!("{:?} {}", Perms::from_str("rwx"), "7".parse::<Perms>() == Ok(Perms(0, 0, 7)));
    let Ok(n) = u16::from_str("77") else {
        panic!("not a number");
    };
    println!("{}", n + 1);
}

fn main() {
    aliases();
    imports();
    conversions();
    errors();
    from_str();
}
