// A function that takes an `impl Trait` is handed over as any other is: for
// each place, it is the function of the type that is given there.
use std::fmt::{Debug, Display};

trait Source {
    type Error: Debug;
    fn read(&self) -> Result<u8, Self::Error>;
}

struct Tap(u8);

impl Source for Tap {
    type Error = (u8, char);
    fn read(&self) -> Result<u8, (u8, char)> {
        if self.0 > 1 {
            Err((self.0, 'x'))
        } else {
            Ok(self.0)
        }
    }
}

struct Quiet<S>(S);

impl<S: Source> Quiet<S> {
    fn read(&self) -> Result<u8, String> {
        self.0.read().map_err(shown)
    }
}

fn shown(what: impl Debug) -> String {
    format!("<{what:?}>")
}

fn wide(what: &impl Display) -> String {
    format!("{what:>4}")
}

fn joined(all: impl Iterator<Item = u8>) -> String {
    all.map(|n| n.to_string()).collect::<Vec<_>>().join("+")
}

struct Marks;

impl Marks {
    fn mark(what: impl Display) -> String {
        format!("*{what}*")
    }
}

fn apply<A, B>(a: A, f: fn(A) -> B) -> B {
    f(a)
}

fn main() {
    println!("{:?} {:?}", Quiet(Tap(1)).read(), Quiet(Tap(2)).read());
    let all: Vec<String> = [1, 2].into_iter().map(shown).collect();
    println!("{all:?} {:?}", Some("a").map(shown));
    let failed: Result<u8, char> = Err('c');
    println!("{:?}", failed.map_err(shown));
    println!("{:?}", [1.5, 2.0].iter().map(wide).collect::<Vec<_>>());
    println!(
        "{:?}",
        ["a", "b"].iter().map(Marks::mark).collect::<String>()
    );
    println!("{:?}", Some(vec![1, 2, 3].into_iter()).map(joined));
    println!("{} {}", apply(Some(3), shown), apply('m', Marks::mark));
}
