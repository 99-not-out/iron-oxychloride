// Things that are left for the compiler to work out from what is around them.
use std::convert::TryFrom;
use std::error::Error;
use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Metres(f64);

#[derive(Debug, Default)]
struct Marker;

impl Metres {
    fn all(lengths: &[f64]) -> Vec<Self> {
        lengths.iter().copied().map(Self).collect()
    }

    fn half(self) -> Self {
        let Self(length) = self;
        Self(length / 2.0)
    }
}

impl Marker {
    fn some() -> Option<Self> {
        Some(Self)
    }
}

#[derive(Debug, PartialEq)]
struct Port(u16);

#[derive(Debug)]
struct NoPort(i64);

impl fmt::Display for NoPort {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{} is no port", self.0)
    }
}

impl Error for NoPort {}

impl TryFrom<i64> for Port {
    type Error = NoPort;

    fn try_from(number: i64) -> Result<Self, Self::Error> {
        match u16::try_from(number) {
            Ok(number) if number > 0 => Ok(Port(number)),
            _ => Err(NoPort(number)),
        }
    }
}

// The iterator that what is given turns into, held by its own name.
struct Paired<I: IntoIterator> {
    left: I::IntoIter,
    held: Option<I::Item>,
}

impl<I: IntoIterator> Paired<I> {
    fn new(items: I) -> Self {
        let mut left = items.into_iter();
        let held = left.next();
        Paired { left, held }
    }
}

impl<I: IntoIterator> Iterator for Paired<I>
where
    I::Item: Clone,
{
    type Item = (I::Item, I::Item);

    fn next(&mut self) -> Option<Self::Item> {
        let second = self.left.next()?;
        let first = self.held.replace(second.clone())?;
        Some((first, second))
    }
}

fn find(numbers: &[i64]) -> Result<Vec<Port>, Box<dyn Error>> {
    let mut wrong = None;
    let mut ports = Vec::new();
    for &number in numbers {
        match Port::try_from(number) {
            Ok(port) => ports.push(port),
            Err(e) => wrong = Some(e),
        }
    }
    match wrong {
        Some(e) => Err(Box::new(e)),
        None => Ok(ports),
    }
}

trait Soundings {
    type Depth;
    fn next_depth(&mut self) -> Option<Self::Depth>;
}

struct Lead(u64);

impl Soundings for Lead {
    type Depth = u64;
    fn next_depth(&mut self) -> Option<u64> {
        self.0 += 1;
        (self.0 < 9).then_some(self.0)
    }
}

// what KEEP is handed is known only once S is: `n % 2` is of a `&u64` then
fn kept<S: Soundings, F: Fn(&S::Depth) -> bool>(mut from: S, keep: F) -> Vec<S::Depth> {
    let mut all = Vec::new();
    while let Some(depth) = from.next_depth() {
        if keep(&depth) {
            all.push(depth);
        }
    }
    all
}

fn an_operand_behind_a_reference() {
    println!("{:?}", kept(Lead(1), |n| n % 2 == 1));
    println!("{:?}", kept(Lead(1), |n| 3 * n > 14 && n - 1 != 6));
}

fn main() {
    an_operand_behind_a_reference();
    println!("{:?} {:?}", Metres::all(&[1.5, 3.0]), Metres(5.0).half());
    println!("{:?}", Marker::some());

    println!(
        "{:?} {}",
        Port::try_from(80),
        Port::try_from(-1).unwrap_err()
    );
    let typed: Result<Port, _> = 70_000.try_into();
    println!("{:?}", typed.is_err());
    println!("{:?}", find(&[22, 443]).unwrap());
    println!("{}", find(&[22, 0]).unwrap_err());

    println!(
        "{:?}",
        Paired::new(vec![1, 2, 4])
            .map(|(a, b)| b - a)
            .collect::<Vec<_>>()
    );
    println!("{:?}", Paired::new("abc".chars()).last());

    // (a `&str` can be added to a String, and to a Cow)
    let join = |a, b: &str| a + b;
    let joined: String = join(String::from("left"), "right");
    println!("{joined}");

    let numbers: Result<Vec<i32>, _> = "4 8 15".split(' ').map(str::parse).collect();
    println!("{numbers:?}");
    let words = ["fig", "banana"];
    let widest = words.iter().map(|word| word.len()).max();
    if let Some(width) = &widest {
        for (word, places) in words.iter().zip([1usize, 3].iter()) {
            println!("[{word:>width$}] [{:<1$}]", word, width);
            println!("{:.1$}", 2.0 / 3.0, places);
        }
    }
}
