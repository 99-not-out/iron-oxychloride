// A pattern may name a constant by a path: a number type's own (`i32::MAX`),
// a struct's (`Gauge::FULL`, and `Self::FULL` inside its impl), a trait's as
// one type has it (`<Gauge as Limits>::TOP`), a module's (`tides::SLACK`).
// Each stands for its value, in a pattern by itself and at the end of a
// range: and the patterns of a match cover every case, or not, by what those
// values are.

mod tides {
    pub const SLACK: i32 = 0;
    pub const SPRING: i32 = 9;
    pub const WORD: &str = "slack";

    pub mod neap {
        pub const LEAST: i32 = -3;
    }
}

trait Limits {
    const TOP: u8;
    const BOTTOM: u8 = 2;
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
struct Gauge {
    level: u8,
}

impl Gauge {
    const EMPTY: u8 = 0;
    const FULL: u8 = 200;
    const HALF: u8 = Gauge::FULL / 2;
    const DRY: Gauge = Gauge { level: 0 };

    fn reading(&self) -> &'static str {
        match self.level {
            Self::EMPTY => "empty",
            Self::FULL => "full",
            1..=Self::HALF => "low",
            _ => "high",
        }
    }

    fn is_dry(self) -> bool {
        match self {
            Self::DRY => true,
            _ => false,
        }
    }
}

impl Limits for Gauge {
    const TOP: u8 = 250;
}

struct Float;

impl Limits for Float {
    const TOP: u8 = 9;
    const BOTTOM: u8 = 1;
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
enum Tide {
    Ebb,
    Flood,
}

impl Tide {
    const FIRST: Tide = Tide::Ebb;
    const SECOND: Tide = Tide::Flood;
}

fn edge(n: i32) -> &'static str {
    match n {
        i32::MIN => "least",
        i32::MAX => "most",
        _ => "between",
    }
}

// no arm for the rest: the three ranges are every i64 there is
fn sign(n: i64) -> i8 {
    match n {
        i64::MIN..=-1 => -1,
        0 => 0,
        1..=i64::MAX => 1,
    }
}

fn byte(b: u8) -> u8 {
    match b {
        u8::MIN => 0,
        u8::MAX => 2,
        1..=254 => 1,
    }
}

fn letter(c: char) -> u8 {
    match c {
        char::MAX => 2,
        'a'..='z' => 1,
        _ => 0,
    }
}

fn of_gauge(level: u8) -> &'static str {
    match level {
        Gauge::EMPTY => "empty",
        Gauge::FULL => "full",
        <Gauge as Limits>::TOP => "top",
        <Gauge as Limits>::BOTTOM => "bottom",
        _ => "other",
    }
}

fn of_float(level: u8) -> &'static str {
    match level {
        <Float as Limits>::BOTTOM => "bottom",
        <Float as Limits>::TOP => "top",
        <Float>::TOP | 10..=u8::MAX => "over",
        _ => "afloat",
    }
}

fn by_type_alone(level: u8) -> u8 {
    match level {
        Gauge::TOP => 1,
        Float::TOP | Float::BOTTOM => 2,
        _ => 0,
    }
}

// both ends of a range, and every u8 between the ranges
fn band(level: u8) -> u8 {
    match level {
        Gauge::EMPTY..=Gauge::HALF => 0,
        101..=Gauge::FULL => 1,
        201..=u8::MAX => 2,
    }
}

fn of_tide(height: i32) -> &'static str {
    match height {
        tides::SLACK => "slack",
        tides::SPRING => "spring",
        tides::neap::LEAST => "neap",
        i32::MIN..=-1 => "below",
        _ => "above",
    }
}

fn word(said: &str) -> u8 {
    match said {
        tides::WORD => 1,
        _ => 0,
    }
}

// the two constants are the two variants: nothing is left
fn turn(tide: Tide) -> u8 {
    match tide {
        Tide::FIRST => 1,
        Tide::SECOND => 2,
    }
}

fn nested(found: Option<(u32, bool)>) -> u32 {
    match found {
        Some((u32::MAX, _)) => 1,
        Some((0 | 1, true)) => 2,
        Some((n, _)) => n,
        None => 0,
    }
}

fn lent(n: &u16) -> u8 {
    match n {
        &u16::MAX => 2,
        &u16::MIN => 0,
        _ => 1,
    }
}

fn wide(n: u128) -> u8 {
    match n {
        u128::MAX => 2,
        0..=9 => 0,
        _ => 1,
    }
}

fn main() {
    println!("{} {} {} {}", edge(i32::MIN), edge(i32::MAX), edge(0), edge(-7));
    println!("{} {} {} {}", sign(i64::MIN), sign(-1), sign(0), sign(i64::MAX));
    println!("{} {} {} {}", byte(0), byte(1), byte(254), byte(255));
    println!("{} {} {}", letter(char::MAX), letter('q'), letter('Q'));
    println!(
        "{} {} {} {} {}",
        of_gauge(0),
        of_gauge(200),
        of_gauge(250),
        of_gauge(2),
        of_gauge(100)
    );
    println!("{} {} {} {}", of_float(1), of_float(9), of_float(77), of_float(5));
    println!("{} {} {} {}", by_type_alone(250), by_type_alone(9), by_type_alone(1), by_type_alone(3));
    println!("{} {} {} {} {}", band(0), band(100), band(101), band(200), band(201));
    println!(
        "{} {} {} {} {}",
        of_tide(0),
        of_tide(9),
        of_tide(-3),
        of_tide(-40),
        of_tide(4)
    );
    println!("{} {}", word("slack"), word("spring"));
    println!("{} {}", turn(Tide::Ebb), turn(Tide::Flood));
    println!(
        "{} {} {} {}",
        nested(Some((u32::MAX, false))),
        nested(Some((1, true))),
        nested(Some((1, false))),
        nested(None)
    );
    println!("{} {} {}", lent(&u16::MAX), lent(&0), lent(&40));
    println!("{} {} {}", wide(u128::MAX), wide(4), wide(40));
    for level in [0, 50, 150, 200] {
        let gauge = Gauge { level };
        println!("{:?} {} {}", gauge, gauge.reading(), gauge.is_dry());
    }
}
