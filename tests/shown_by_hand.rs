// An `impl Debug` that is written by hand with what a Formatter has for it:
// `debug_struct` and the others, laid out over lines and not. A `fmt` that
// hands on to the `fmt` of what it holds. And the traits of `{:x}`, `{:b}`,
// `{:o}` and `{:e}`, of a type of the program's and in a bound.

use std::collections::BTreeMap;
use std::fmt::{self, Binary, Debug, Display, LowerExp, LowerHex, Octal, UpperHex};

struct Point {
    x: i32,
    y: f64,
    name: String,
    hidden: u8,
}

impl Debug for Point {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Point")
            .field("x", &self.x)
            .field("y", &self.y)
            .field("name", &self.name)
            .finish()
    }
}

struct Partly<'a>(&'a Point);
impl Debug for Partly<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let mut out = f.debug_struct("Partly");
        if self.0.hidden > 0 {
            out.field("hidden", &format_args!("<{} bits>", self.0.hidden));
        }
        out.finish_non_exhaustive()
    }
}

struct Pair(i32, Option<Point>);
impl Debug for Pair {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let mut tuple = f.debug_tuple("Pair");
        tuple.field(&self.0);
        if let Some(point) = &self.1 {
            tuple.field(point);
        }
        tuple.finish()
    }
}

struct Row(Vec<u8>);
impl Debug for Row {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.debug_list().entries(self.0.iter()).entry(&"end").finish()
    }
}

struct Bag(Vec<&'static str>);
impl Debug for Bag {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.debug_set().entries(&self.0).finish()
    }
}

struct Table(BTreeMap<String, Vec<i32>>);
impl Debug for Table {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.debug_map()
            .entries(self.0.iter().map(|(name, row)| (name, row)))
            .key(&"total")
            .value(&self.0.values().map(|row| row.len()).sum::<usize>())
            .entry(&'c', &())
            .finish()
    }
}

struct Nothing;
impl Debug for Nothing {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.debug_struct("Nothing").finish()?;
        f.write_str(" ")?;
        f.debug_struct("Nothing").finish_non_exhaustive()?;
        f.write_str(" ")?;
        f.debug_tuple("Nothing").finish()?;
        f.write_str(" ")?;
        f.debug_tuple("").field(&1).finish()?;
        f.write_str(" ")?;
        f.debug_list().entries([0u8; 0]).finish()?;
        f.debug_set().entries(None::<i32>).finish()?;
        f.debug_map().entries(Vec::<(i32, i32)>::new()).finish()
    }
}

// ---- handing on

struct Metres(f64);
impl Display for Metres {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        Display::fmt(&self.0, f)?;
        f.write_str("m")
    }
}
impl Debug for Metres {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::Debug::fmt(&self.0, f)
    }
}

// (with `Display` alone in scope, `x.fmt(f)` is Display's)
mod handed_on {
    use std::fmt::{self, Display};

    pub struct Name<T>(pub T);
    impl<T: Display> Display for Name<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            self.0.fmt(f)
        }
    }

    pub enum Shape {
        Dot,
        Line(u8),
        Text(&'static str),
    }
    impl Display for Shape {
        fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
            match self {
                Shape::Dot => ".".fmt(f),
                Shape::Line(n) => n.fmt(f),
                Shape::Text(text) => f.pad(text),
            }
        }
    }
}
use handed_on::{Name, Shape};

// ---- the other traits

#[derive(Clone, Copy)]
struct Colour(u8, u8, u8);
impl LowerHex for Colour {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if f.alternate() {
            f.write_str("#")?;
        }
        write!(f, "{:02x}{:02x}{:02x}", self.0, self.1, self.2)
    }
}
impl UpperHex for Colour {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        UpperHex::fmt(
            &(((self.0 as u32) << 16) | ((self.1 as u32) << 8) | self.2 as u32),
            f,
        )
    }
}

struct Bits(u8);
impl Binary for Bits {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::Binary::fmt(&self.0, f)
    }
}
impl Octal for Bits {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::Octal::fmt(&self.0, f)
    }
}
impl LowerExp for Bits {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "[{:e}]", self.0 as f64)
    }
}

fn in_hex<T: LowerHex>(all: &[T]) -> String {
    all.iter()
        .map(|one| format!("{one:x}"))
        .collect::<Vec<_>>()
        .join(":")
}

fn in_bits<T: Binary + ?Sized>(one: &T) -> String {
    format!("{one:b}|{one:#b}|{one:012b}")
}

fn main() {
    let point = || Point {
        x: 1,
        y: 2.0,
        name: "a \"b\"".into(),
        hidden: 3,
    };
    println!("{:?}", point());
    println!("{:#?}", point());
    println!("{:6.1?}", point());
    println!(
        "{:?} {:?}",
        Partly(&point()),
        Partly(&Point {
            hidden: 0,
            ..point()
        })
    );
    println!("{:#?}", Partly(&point()));
    println!("{:?} {:?}", Pair(1, None), Pair(2, Some(point())));
    println!("{:#?}", Some(Pair(2, Some(point()))));
    println!("{:?} {:#?}", Row(vec![1, 2]), Row(vec![3]));
    println!("{:?} {:#?}", Bag(vec!["x", "y"]), Bag(vec!["z"]));
    let table = Table(BTreeMap::from([
        ("one".to_string(), vec![1]),
        ("two".to_string(), vec![2, 3]),
    ]));
    println!("{table:?}");
    println!("{table:#?}");
    println!("{:?}", Nothing);
    println!("{:#?}", Nothing);

    println!(
        "{} {:.2} {:8.1}|{:+} {:?} {:.3?}",
        Metres(1.5),
        Metres(2.0),
        Metres(3.25),
        Metres(1.0),
        Metres(4.0),
        Metres(5.0)
    );
    println!(
        "[{:>5}] [{:<5}] [{:^5}] [{:*^7}]",
        Name("ab"),
        Name(12),
        Name('c'),
        Name(true)
    );
    println!(
        "[{:3}] [{:3}] [{:>4}] [{:05}]",
        Shape::Dot,
        Shape::Line(7),
        Shape::Text("t"),
        Shape::Line(9)
    );

    let colour = Colour(255, 0, 10);
    println!("{colour:x} {colour:#x} {colour:X} {colour:#010X}");
    println!(
        "{:b} {:#b} {:010b} {:o} {:#o} {:e}",
        Bits(5),
        Bits(6),
        Bits(7),
        Bits(8),
        Bits(9),
        Bits(10)
    );
    println!(
        "{} {}",
        in_hex(&[10, 255]),
        in_hex(&[colour, Colour(1, 2, 3)])
    );
    println!("{} {}", in_bits(&Bits(3)), in_bits(&-2i8));
}
