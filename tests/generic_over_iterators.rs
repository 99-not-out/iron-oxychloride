// Structs, impls and traits that are generic over whatever iterator they are
// given: one of the library's, a range as it stands, or one of the program's.

use std::fmt::{Debug, Display};
use std::iter::Peekable;

struct Countdown(u32);

impl Iterator for Countdown {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.0 == 0 {
            return None;
        }
        self.0 -= 1;
        Some(self.0)
    }
}

// How many times each thing comes in a row.
struct Runs<I: Iterator> {
    ahead: Peekable<I>,
}

impl<I> Iterator for Runs<I>
where
    I: Iterator,
    I::Item: PartialEq,
{
    type Item = (I::Item, usize);

    fn next(&mut self) -> Option<Self::Item> {
        let first = self.ahead.next()?;
        let mut times = 1;
        while self.ahead.next_if(|next| *next == first).is_some() {
            times += 1;
        }
        Some((first, times))
    }
}

struct Pairs<I: Iterator> {
    of: I,
    held: Option<I::Item>,
}

impl<I: Iterator> Iterator for Pairs<I> {
    type Item = (I::Item, I::Item);

    fn next(&mut self) -> Option<Self::Item> {
        let first = self.held.take().or_else(|| self.of.next())?;
        Some((first, self.of.next()?))
    }
}

struct Through<I, P> {
    of: I,
    done: bool,
    last: P,
}

impl<I: Iterator, P: FnMut(&I::Item) -> bool> Iterator for Through<I, P> {
    type Item = I::Item;

    fn next(&mut self) -> Option<I::Item> {
        if self.done {
            return None;
        }
        let item = self.of.next()?;
        self.done = (self.last)(&item);
        Some(item)
    }
}

// A trait that gives every iterator more methods.
trait More: Iterator {
    fn runs(self) -> Runs<Self>
    where
        Self: Sized,
    {
        Runs {
            ahead: self.peekable(),
        }
    }

    fn pairs(self) -> Pairs<Self>
    where
        Self: Sized,
    {
        Pairs {
            of: self,
            held: None,
        }
    }

    fn through<P: FnMut(&Self::Item) -> bool>(self, last: P) -> Through<Self, P>
    where
        Self: Sized,
    {
        Through {
            of: self,
            done: false,
            last,
        }
    }

    fn every(self, n: usize) -> Vec<Self::Item>
    where
        Self: Sized,
    {
        self.enumerate()
            .filter(|(at, _)| at % n == 0)
            .map(|(_, item)| item)
            .collect()
    }

    fn first_two(&mut self) -> Option<(Self::Item, Self::Item)> {
        let first = self.next()?;
        Some((first, self.next()?))
    }

    fn listed(&mut self, between: &str) -> String
    where
        Self::Item: Display,
    {
        let mut out = String::new();
        if let Some(first) = self.next() {
            out += &first.to_string();
            for item in self {
                out.push_str(between);
                out += &format!("{item}");
            }
        }
        out
    }
}

impl<I: Iterator> More for I {}

// One that is for the iterators of one thing alone.
trait Average: Iterator<Item = f64> + Sized {
    fn average(self) -> Option<f64> {
        let (n, sum) = self.fold((0, 0.0), |(n, sum), x| (n + 1, sum + x));
        if n == 0 {
            None
        } else {
            Some(sum / n as f64)
        }
    }
}

impl<I: Iterator<Item = f64>> Average for I {}

// What reads chars from wherever they come.
struct Reader<I: Iterator<Item = char>> {
    chars: Peekable<I>,
    line: usize,
}

impl<I: Iterator<Item = char>> Reader<I> {
    fn new<T: IntoIterator<Item = char, IntoIter = I>>(from: T) -> Self {
        Reader {
            chars: from.into_iter().peekable(),
            line: 1,
        }
    }

    fn number(&mut self) -> Option<u32> {
        let mut read = None;
        while let Some(digit) = self.chars.peek().and_then(|c| c.to_digit(10)) {
            self.chars.next();
            read = Some(read.unwrap_or(0) * 10 + digit);
        }
        read
    }

    fn blanks(&mut self) {
        while let Some(c) = self.chars.next_if(|c| c.is_whitespace()) {
            if c == '\n' {
                self.line += 1;
            }
        }
    }
}

// What can be gone through, and be lent to be gone through.
struct Bag<C> {
    held: C,
}

impl<C> Bag<C>
where
    C: IntoIterator,
    C::Item: Debug,
{
    fn shown(self) -> String {
        self.held
            .into_iter()
            .map(|item| format!("<{item:?}>"))
            .collect()
    }
}

impl<C> Bag<C>
where
    for<'a> &'a C: IntoIterator<Item = &'a i32>,
{
    fn sum(&self) -> i32 {
        let mut sum = 0;
        for n in &self.held {
            sum += n;
        }
        sum
    }
}

fn main() {
    println!(
        "{:?}",
        Runs {
            ahead: [1, 1, 2, 3, 3].into_iter().peekable()
        }
        .collect::<Vec<_>>()
    );
    println!(
        "{}",
        "aabccc"
            .chars()
            .runs()
            .map(|(c, n)| format!("{c}{n}"))
            .collect::<String>()
    );
    println!(
        "{:?} {:?}",
        (0..5).pairs().collect::<Vec<_>>(),
        Countdown(4).pairs().last()
    );
    println!("{:?}", (1..100).through(|n| n % 7 == 0).collect::<Vec<_>>());
    println!(
        "{}",
        "one, two three"
            .split(' ')
            .through(|word| word.ends_with(','))
            .count()
    );

    let range = 2..9;
    println!("{:?} {:?}", range.clone().every(3), range);
    println!(
        "{:?} {:?}",
        Countdown(7).every(2),
        vec!["a", "b", "c"].iter().rev().every(2)
    );
    let mut down = Countdown(5);
    println!("{:?} {:?}", down.first_two(), down.next());
    let mut some = 5..=9;
    println!("{:?} {some:?}", some.first_two());
    println!(
        "{} {} {:?}",
        (1..5).listed("-"),
        ["a", "b"].iter().listed("+"),
        Countdown(0).listed(" ")
    );
    let boxed: Box<dyn Iterator<Item = i32>> = Box::new((0..9).map(|n| n * n));
    println!("{:?}", boxed.every(4));

    println!(
        "{:?} {:?}",
        [1.0, 2.0, 6.0].into_iter().average(),
        std::iter::empty::<f64>().average()
    );
    println!("{:?}", vec![1.5, 2.5].iter().copied().average());

    let mut reader = Reader::new("12 \n 7".chars());
    let first = reader.number();
    reader.blanks();
    println!("{first:?} {:?} on line {}", reader.number(), reader.line);

    println!(
        "{} {}",
        Bag { held: vec![1, 2] }.sum(),
        Bag { held: vec![1, 2] }.shown()
    );
    println!(
        "{} {}",
        Bag { held: "ab".chars() }.shown(),
        Bag { held: Some('x') }.shown()
    );
    // one of these on another
    println!(
        "{:?} {}",
        "aabccc".chars().runs().pairs().next(),
        Countdown(6).pairs().pairs().count()
    );
}
