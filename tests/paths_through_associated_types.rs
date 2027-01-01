// A function, a constant, a variant or a struct by the path of an associated
// type: `G::Unit::of(3)`, `Self::Unit::TEN`, `Self::Kind::Spring`.

use std::collections::BTreeMap;
use std::fmt::Debug;

trait Unit: Sized {
    const TEN: Self;
    const SHORT: &'static str;

    fn of(n: u32) -> Self;
    fn count(&self) -> u32;

    fn from_text<S: AsRef<str>>(text: S) -> Option<Self> {
        let digits = text.as_ref().strip_suffix(Self::SHORT)?;
        digits.trim().parse().ok().map(Self::of)
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Metre(u32);

#[derive(Debug, Clone, Copy, PartialEq)]
struct Fathom(u32);

impl Unit for Metre {
    const TEN: Metre = Metre(10);
    const SHORT: &'static str = "m";

    fn of(n: u32) -> Metre {
        Metre(n)
    }

    fn count(&self) -> u32 {
        self.0
    }
}

impl Unit for Fathom {
    const TEN: Fathom = Fathom(10);
    const SHORT: &'static str = "ftm";

    fn of(n: u32) -> Fathom {
        Fathom(n)
    }

    fn count(&self) -> u32 {
        self.0
    }
}

// What a type has of its own has the same name as what the trait gives it: a
// bound is a promise of the trait's.
impl Fathom {
    fn of(n: u32) -> Fathom {
        Fathom(n * 100)
    }

    fn rope() -> Fathom {
        Fathom(120)
    }
}

trait Gauge {
    type Unit: Unit + Debug;

    fn read(&self) -> Self::Unit;

    fn ten_more(&self) -> Self::Unit {
        Self::Unit::of(self.read().count() + Self::Unit::TEN.count())
    }
}

struct Staff(u32);
struct Lead(u32);

impl Gauge for Staff {
    type Unit = Metre;

    fn read(&self) -> Metre {
        Self::Unit::of(self.0)
    }
}

impl Gauge for Lead {
    type Unit = Fathom;

    // (here it is known what `Self::Unit` is, and its own function comes first)
    fn read(&self) -> Self::Unit {
        if self.0 == 0 {
            Self::Unit::rope()
        } else {
            Self::Unit::of(self.0)
        }
    }
}

fn readings<G: Gauge>(counts: &[u32]) -> Vec<G::Unit> {
    counts.iter().copied().map(G::Unit::of).collect()
}

fn read_back<G: Gauge>(text: &str) -> String {
    let read = G::Unit::from_text::<&str>(text);
    format!("{read:?} in {}", G::Unit::SHORT)
}

fn either_way<G: Gauge>() -> (u32, u32) {
    (G::Unit::of(7).count(), <G::Unit>::of(7).count())
}

// Of a type parameter, with and without the brackets.
fn both<U: Unit>() -> (u32, u32) {
    (U::of(3).count(), <U>::of(3).count())
}

// What the library's traits give.
fn blank_of<I>(_like: &I) -> I::Item
where
    I: Iterator,
    I::Item: Default,
{
    I::Item::default()
}

fn tallied<I: Iterator>(all: I) -> BTreeMap<String, usize>
where
    I::Item: ToString,
{
    let mut tally = BTreeMap::new();
    for name in all.map(|item| I::Item::to_string(&item)) {
        *tally.entry(name).or_insert(0) += 1;
    }
    tally
}

// The variants of an enum and the fields of a struct.
#[derive(Debug, PartialEq)]
enum Tide {
    Slack,
    Spring(u8),
    Neap { height: u8 },
}

#[derive(Debug)]
struct Page<T> {
    lines: Vec<T>,
    number: u32,
}

trait Almanac {
    type Kind: Debug;
    type Sheet;

    fn week() -> Vec<Self::Kind>;
    fn height(kind: &Self::Kind) -> u8;
    fn sheet(number: u32) -> Self::Sheet;
    fn lines(sheet: Self::Sheet) -> usize;
}

struct Harbour;

impl Almanac for Harbour {
    type Kind = Tide;
    type Sheet = Page<Tide>;

    fn week() -> Vec<Tide> {
        vec![
            Self::Kind::Slack,
            Self::Kind::Spring(5),
            Self::Kind::Neap { height: 2 },
        ]
    }

    fn height(kind: &Tide) -> u8 {
        match kind {
            Self::Kind::Slack => 0,
            Self::Kind::Spring(height) => *height,
            Self::Kind::Neap { height } => *height,
        }
    }

    fn sheet(number: u32) -> Self::Sheet {
        Self::Sheet {
            lines: Self::week(),
            number,
        }
    }

    fn lines(sheet: Self::Sheet) -> usize {
        let Self::Sheet { lines, number } = sheet;
        lines.len() + number as usize
    }
}

fn main() {
    println!("{:?} {:?}", Staff(4).read(), Staff(4).ten_more());
    println!("{:?} {:?} {:?}", Lead(4).read(), Lead(0).read(), Lead(4).ten_more());
    println!("{:?}", readings::<Staff>(&[1, 2, 3]));
    println!("{:?}", readings::<Lead>(&[1, 2, 3]));
    println!("{} / {}", read_back::<Staff>("12 m"), read_back::<Lead>("12 m"));
    println!("{:?} {:?}", either_way::<Staff>(), either_way::<Lead>());
    println!("{:?} {:?}", both::<Metre>(), both::<Fathom>());

    println!("{:?} {:?}", blank_of(&[1u8].into_iter()), blank_of(&["a"].into_iter()));
    println!("{:?}", tallied([3, 1, 3].into_iter()));

    println!("{:?}", Harbour::week());
    let heights: Vec<u8> = Harbour::week().iter().map(Harbour::height).collect();
    println!("{heights:?}");
    let sheet = Harbour::sheet(8);
    println!("{sheet:?}");
    println!("{}", Harbour::lines(sheet));
}
