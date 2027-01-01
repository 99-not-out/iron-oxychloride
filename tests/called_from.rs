// Where a call was, to a function that is marked `#[track_caller]`.
use std::panic::Location;

#[track_caller]
fn here() -> &'static Location<'static> {
    Location::caller()
}

// (one that is marked itself asks for its own caller, and so does what it calls)
#[track_caller]
fn through() -> (u32, u32) {
    let at = here();
    (at.line(), at.column())
}

fn plain() -> u32 {
    here().line()
}

// (a closure in one is not marked)
#[track_caller]
fn from_a_closure() -> u32 {
    let ask = || Location::caller().line();
    ask()
}

struct Gauge {
    low: u32,
}

impl Gauge {
    #[track_caller]
    fn read(&self, level: u32) -> Result<u32, String> {
        if level < self.low {
            let at = Location::caller();
            return Err(format!(
                "{level} is too low, at {}:{}",
                at.line(),
                at.column()
            ));
        }
        Ok(level)
    }
}

// what the trait says holds for its impls
trait Seen {
    #[track_caller]
    fn seen(&self) -> u32;
    #[track_caller]
    fn provided(&self) -> u32 {
        Location::caller().line()
    }
}

impl Seen for Gauge {
    fn seen(&self) -> u32 {
        Location::caller().line()
    }
}

#[track_caller]
fn shown<T: std::fmt::Debug>(value: T) -> String {
    format!("{value:?} at {}", Location::caller().line())
}

#[track_caller]
fn sum(a: u32, b: u32) -> u32 {
    a + b + Location::caller().column()
}

// what a macro wrote is where the macro was called
macro_rules! spot {
    () => {
        here()
    };
}

macro_rules! twice_removed {
    () => {{
        let at = spot!();
        (at.line(), at.column())
    }};
}

fn main() {
    let at = Location::caller();
    println!("{} {}", at.line(), at.column());
    println!("{:?} {}", through(), plain());
    println!("{}", from_a_closure());

    let gauge = Gauge { low: 3 };
    println!("{:?} {:?}", gauge.read(4), gauge.read(here().line() / 100));
    println!("{} {}", gauge.seen(), gauge.provided());
    println!("{} {}", shown(1u8), shown("a"));
    println!("{}", sum(sum(1, 2), 3));
    println!("{} {:?}", spot!().line(), twice_removed!());

    let all: Vec<u32> = (0..3).map(|_| here().line()).collect();
    println!("{all:?}");
    println!("{} {}", here() == here(), *at == *at);
    println!("{}", here().file().ends_with("called_from.rs"));
    let text = here().to_string();
    println!("{}", text.rsplit('/').next().unwrap());
    let text = format!("{:?}", here());
    println!("{}", text.split_once(", ").unwrap().1);
}
