// A struct that implements a trait, and owns a trait object of that very
// trait: a convoy of vessels is a vessel, an expression is made of
// expressions, an error wraps the error under it. Whether such a thing needs
// dropping is asked of what it owns, which may be one of its own kind: and
// what it owns is dropped when it is, in the order that it holds it.

use std::error::Error;
use std::fmt;

trait Vessel {
    fn tonnage(&self) -> u32;
    fn name(&self) -> String;
}

struct Tug {
    name: &'static str,
}

impl Vessel for Tug {
    fn tonnage(&self) -> u32 {
        90
    }
    fn name(&self) -> String {
        self.name.to_string()
    }
}

impl Drop for Tug {
    fn drop(&mut self) {
        println!("  the tug {} is laid up", self.name);
    }
}

struct Barge {
    load: u32,
}

impl Vessel for Barge {
    fn tonnage(&self) -> u32 {
        self.load
    }
    fn name(&self) -> String {
        format!("a barge of {}", self.load)
    }
}

// the composite: a convoy is a vessel
struct Convoy {
    flag: &'static str,
    ships: Vec<Box<dyn Vessel>>,
}

impl Vessel for Convoy {
    fn tonnage(&self) -> u32 {
        self.ships.iter().map(|ship| ship.tonnage()).sum()
    }
    fn name(&self) -> String {
        let names: Vec<String> = self.ships.iter().map(|ship| ship.name()).collect();
        format!("{} [{}]", self.flag, names.join(", "))
    }
}

impl Drop for Convoy {
    fn drop(&mut self) {
        println!("  the convoy {} breaks up, {} ships", self.flag, self.ships.len());
    }
}

// the decorator: a vessel under escort is a vessel
struct Escorted {
    inner: Box<dyn Vessel>,
    guns: u32,
}

impl Vessel for Escorted {
    fn tonnage(&self) -> u32 {
        self.inner.tonnage() + self.guns * 10
    }
    fn name(&self) -> String {
        format!("{} under escort", self.inner.name())
    }
}

// one that is handed on from link to link
trait Lock {
    fn pass(&self, draught: u32) -> String;
}

struct Gate {
    depth: u32,
    next: Option<Box<dyn Lock>>,
    keeper: Keeper,
}

struct Keeper(&'static str);

impl Drop for Keeper {
    fn drop(&mut self) {
        println!("  {} goes home", self.0);
    }
}

impl Lock for Gate {
    fn pass(&self, draught: u32) -> String {
        if draught > self.depth {
            format!("stopped by {}", self.keeper.0)
        } else {
            match &self.next {
                Some(next) => next.pass(draught),
                None => String::from("through"),
            }
        }
    }
}

// a tree of expressions, each a trait object of what the tree itself is
trait Reckon {
    fn reckon(&self) -> i64;
}

enum Sum {
    Fixed(i64),
    Less(Box<dyn Reckon>),
    Plus(Box<dyn Reckon>, Box<dyn Reckon>),
    Noted(Note, Box<dyn Reckon>),
}

struct Note(&'static str);

impl Drop for Note {
    fn drop(&mut self) {
        println!("  the note '{}' is struck out", self.0);
    }
}

impl Reckon for Sum {
    fn reckon(&self) -> i64 {
        match self {
            Sum::Fixed(n) => *n,
            Sum::Less(of) => -of.reckon(),
            Sum::Plus(left, right) => left.reckon() + right.reckon(),
            Sum::Noted(_, of) => of.reckon(),
        }
    }
}

// an error that wraps the error under it
#[derive(Debug)]
struct Aground {
    at: &'static str,
    cause: Option<Box<dyn Error>>,
}

impl fmt::Display for Aground {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "aground at {}", self.at)
    }
}

impl Error for Aground {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        self.cause.as_deref()
    }
}

impl Drop for Aground {
    fn drop(&mut self) {
        println!("  the report from {} is filed", self.at);
    }
}

// and a trait that a row of its own objects implements: no struct between
trait Signal {
    fn flags(&self) -> u32;
}

struct Pennant(u32);

impl Signal for Pennant {
    fn flags(&self) -> u32 {
        self.0
    }
}

impl Signal for Vec<Box<dyn Signal>> {
    fn flags(&self) -> u32 {
        self.iter().map(|signal| signal.flags()).sum()
    }
}

fn convoy() -> Convoy {
    let inner = Convoy {
        flag: "blue",
        ships: vec![Box::new(Tug { name: "Otter" }), Box::new(Barge { load: 400 })],
    };
    Convoy {
        flag: "red",
        ships: vec![
            Box::new(Tug { name: "Heron" }),
            Box::new(inner),
            Box::new(Escorted { inner: Box::new(Tug { name: "Coot" }), guns: 2 }),
        ],
    }
}

fn scrapped(ship: Box<dyn Vessel>) -> u32 {
    println!(" scrapping {}", ship.name());
    ship.tonnage()
}

fn main() {
    println!("a convoy of convoys");
    let fleet = convoy();
    println!(" {}: {}", fleet.name(), fleet.tonnage());
    {
        let boxed: Box<dyn Vessel> = Box::new(fleet);
        println!(" boxed: {}", boxed.tonnage());
        println!(" leaving the block");
    }
    println!(" left");

    println!("one given away, and one put in the place of another");
    let weight = scrapped(Box::new(Escorted { inner: Box::new(Tug { name: "Grebe" }), guns: 1 }));
    println!(" {}", weight);
    let mut berth: Box<dyn Vessel> = Box::new(Tug { name: "Smew" });
    println!(" in the berth: {}", berth.name());
    berth = Box::new(Convoy { flag: "green", ships: vec![Box::new(Tug { name: "Teal" })] });
    println!(" in the berth: {}", berth.name());
    let mut slip: Option<Box<dyn Vessel>> = Some(Box::new(Convoy {
        flag: "white",
        ships: vec![Box::new(Tug { name: "Scaup" }), Box::new(Barge { load: 30 })],
    }));
    let old = slip.replace(Box::new(Barge { load: 5 }));
    println!(" taken out: {}", old.as_ref().map(|ship| ship.name()).unwrap_or_default());
    drop(old);
    println!(" on the slip: {}", slip.as_ref().map(|ship| ship.name()).unwrap_or_default());
    let last = slip.take().map(|ship| ship.tonnage());
    println!(" {:?} {}", last, slip.is_none());

    println!("a flight of locks");
    let flight = Gate {
        depth: 9,
        keeper: Keeper("Wren"),
        next: Some(Box::new(Gate {
            depth: 6,
            keeper: Keeper("Rook"),
            next: Some(Box::new(Gate { depth: 3, keeper: Keeper("Lark"), next: None })),
        })),
    };
    println!(" {} / {} / {}", flight.pass(2), flight.pass(5), flight.pass(12));
    drop(flight);

    println!("a reckoning");
    let sum = Sum::Plus(
        Box::new(Sum::Noted(Note("dues"), Box::new(Sum::Fixed(40)))),
        Box::new(Sum::Less(Box::new(Sum::Noted(Note("rebate"), Box::new(Sum::Fixed(15)))))),
    );
    println!(" {}", sum.reckon());
    let boxed: Box<dyn Reckon> = Box::new(sum);
    println!(" {}", Sum::Less(boxed).reckon());

    println!("an error, and the one under it");
    let report: Box<dyn Error> = Box::new(Aground {
        at: "the bar",
        cause: Some(Box::new(Aground { at: "the shoal", cause: None })),
    });
    let under = report.source().map(|cause| cause.to_string());
    println!(" {} ({:?})", report, under);
    drop(report);

    println!("signals");
    let hoist: Vec<Box<dyn Signal>> = vec![Box::new(Pennant(3)), Box::new(Pennant(4))];
    let lower: Vec<Box<dyn Signal>> = vec![Box::new(Pennant(1)), Box::new(hoist)];
    let boxed: Box<dyn Signal> = Box::new(lower);
    println!(" {}", boxed.flags());

    println!("the end: the berth is cleared last");
}
