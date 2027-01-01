// Conversions whose types are told by something further on: by a bound that is
// in scope beside an impl for everything, and by what a value turns out to be
// once it has been handed to an `impl Display`.

use std::fmt::{self, Display};
use std::str::FromStr;

#[derive(Debug, Clone, PartialEq)]
struct Name(String);

impl<'a> From<&'a str> for Name {
    fn from(text: &'a str) -> Name {
        Name(text.to_lowercase())
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Step {
    Named(Name),
    Counted(u32),
}

// Whatever makes a Name makes a Step.
impl<T: Into<Name>> From<T> for Step {
    fn from(name: T) -> Step {
        Step::Named(name.into())
    }
}

#[derive(Debug, Default, PartialEq)]
struct Route {
    steps: Vec<Step>,
}

// And whatever makes a Step makes a Route: a body under `T: Into<Step>` has
// that promise, and the impl above it, to choose from.
impl<T: Into<Step>> From<T> for Route {
    fn from(step: T) -> Route {
        Route {
            steps: vec![step.into()],
        }
    }
}

impl Route {
    fn then<T>(mut self, step: T) -> Route
    where
        T: Into<Step>,
    {
        self.steps.push(step.into());
        self
    }
}

fn complaint(what: impl Display) -> String {
    format!("<{what}>")
}

fn read<N>(text: &str) -> Result<N, String>
where
    N: FromStr,
    N::Err: Display,
{
    match text.parse() {
        Ok(n) => Ok(n),
        Err(e) => Err(complaint(e)),
    }
}

fn complaints(all: &[&str]) -> Vec<String> {
    let mut found = Vec::new();
    for text in all {
        let read = text.parse().map_err(|e| complaint(e));
        let n: u8 = match read {
            Ok(n) => n,
            Err(said) => {
                found.push(said);
                continue;
            }
        };
        found.push(complaint(n));
    }
    found
}

#[derive(Debug)]
struct Depth(f32);

#[derive(Debug)]
struct NoDepth;

impl Display for NoDepth {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("no depth")
    }
}

impl FromStr for Depth {
    type Err = NoDepth;

    fn from_str(text: &str) -> Result<Depth, NoDepth> {
        text.parse().map(Depth).map_err(|_| NoDepth)
    }
}

fn main() {
    let route = Route::from("Quay").then("Buoy").then(Step::Counted(3));
    println!("{route:?}");
    println!("{}", route == Route::from(Name("quay".into())));

    println!("{:?} {:?}", read::<u8>("12"), read::<u8>("1200"));
    println!("{:?} {:?}", read::<bool>("true"), read::<bool>("yes"));
    println!("{:?} {:?}", read::<Depth>("2.5"), read::<Depth>("deep"));
    println!("{:?}", complaints(&["7", "", "-1"]));
}
