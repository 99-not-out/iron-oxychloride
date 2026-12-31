//! Functions that make a parser of parsers and say no more of it than that it
//! is one: `-> impl Parser<char>`. The trait takes a type, is implemented for
//! every closure of the right kind, and provides methods with type parameters
//! of their own, which wrap the parser that they are called on.

use std::fmt::Debug;

trait Parser<T> {
    fn parse<'a>(&self, text: &'a str) -> Option<(T, &'a str)>;

    fn map<U, F: Fn(T) -> U>(self, f: F) -> Mapped<Self, T, F>
    where
        Self: Sized,
    {
        Mapped {
            of: self,
            f,
            was: None,
        }
    }

    fn or<P: Parser<T>>(self, other: P) -> Either<Self, P>
    where
        Self: Sized,
    {
        Either {
            first: self,
            second: other,
        }
    }

    fn whole(&self, text: &str) -> Result<T, String> {
        match self.parse(text) {
            Some((value, "")) => Ok(value),
            Some((_, rest)) => Err(format!("left over: {:?}", rest)),
            None => Err(format!("cannot read {:?}", text)),
        }
    }
}

struct Mapped<P, T, F> {
    of: P,
    f: F,
    was: Option<T>,
}

impl<T, U, P: Parser<T>, F: Fn(T) -> U> Parser<U> for Mapped<P, T, F> {
    fn parse<'a>(&self, text: &'a str) -> Option<(U, &'a str)> {
        debug_assert!(self.was.is_none());
        let (value, rest) = self.of.parse(text)?;
        Some(((self.f)(value), rest))
    }
}

struct Either<A, B> {
    first: A,
    second: B,
}

impl<T, A: Parser<T>, B: Parser<T>> Parser<T> for Either<A, B> {
    fn parse<'a>(&self, text: &'a str) -> Option<(T, &'a str)> {
        self.first.parse(text).or_else(|| self.second.parse(text))
    }
}

/// Any function that takes a text and gives a value with what is left.
struct By<F>(F);

impl<T, F> Parser<T> for By<F>
where
    F: for<'a> Fn(&'a str) -> Option<(T, &'a str)>,
{
    fn parse<'a>(&self, text: &'a str) -> Option<(T, &'a str)> {
        (self.0)(text)
    }
}

fn by<T, F: for<'a> Fn(&'a str) -> Option<(T, &'a str)>>(f: F) -> By<F> {
    By(f)
}

fn sign(wanted: char) -> impl Parser<char> {
    by(move |text| {
        let mut signs = text.chars();
        match signs.next() {
            Some(found) if found == wanted => Some((found, signs.as_str())),
            _ => None,
        }
    })
}

fn number() -> impl Parser<u32> {
    by(|text| {
        let end = text
            .find(|c: char| !c.is_ascii_digit())
            .unwrap_or(text.len());
        let value = text[..end].parse().ok()?;
        Some((value, &text[end..]))
    })
}

fn both<A, B>(a: impl Parser<A>, b: impl Parser<B>) -> impl Parser<(A, B)> {
    by(move |text| {
        let (first, rest) = a.parse(text)?;
        let (second, rest) = b.parse(rest)?;
        Some(((first, second), rest))
    })
}

fn many<T>(of: impl Parser<T>) -> impl Parser<Vec<T>> {
    by(move |mut text| {
        let mut all = Vec::new();
        while let Some((value, rest)) = of.parse(text) {
            all.push(value);
            text = rest;
        }
        Some((all, text))
    })
}

fn listed<T>(of: impl Parser<T>, between: char) -> impl Parser<Vec<T>> {
    many(both(of, sign(between).or(sign(';'))).map(|(value, _)| value))
}

fn sum() -> impl Parser<u32> {
    let added = both(sign('+'), number()).map(|(_, n)| n as i64);
    let taken = both(sign('-'), number()).map(|(_, n)| -(n as i64));
    both(number(), many(added.or(taken)))
        .map(|(first, rest)| rest.iter().fold(first as i64, |sum, n| sum + n) as u32)
}

fn show<T: Debug>(parser: &impl Parser<T>, texts: &[&str]) {
    for text in texts {
        match parser.parse(text) {
            Some((value, rest)) => println!("{:>8} -> {:?}, {:?}", text, value, rest),
            None => println!("{:>8} -> nothing", text),
        }
    }
}

/// The same with a type that the trait declares, and with a trait above it.
trait Named {
    fn name(&self) -> String;
}

trait Step: Named {
    type Out;
    fn step(&mut self) -> Option<Self::Out>;
    fn twice(self) -> Twice<Self>
    where
        Self: Sized,
    {
        Twice(self)
    }
    fn all(mut self) -> Vec<Self::Out>
    where
        Self: Sized,
    {
        let mut out = vec![];
        while let Some(one) = self.step() {
            out.push(one);
        }
        out
    }
}

struct Down(u8);

impl Named for Down {
    fn name(&self) -> String {
        format!("down from {}", self.0)
    }
}

impl Step for Down {
    type Out = u8;
    fn step(&mut self) -> Option<u8> {
        self.0 = self.0.checked_sub(1)?;
        Some(self.0)
    }
}

struct Twice<S>(S);

impl<S: Named> Named for Twice<S> {
    fn name(&self) -> String {
        format!("{} by two", self.0.name())
    }
}

impl<S: Step> Step for Twice<S> {
    type Out = (S::Out, Option<S::Out>);
    fn step(&mut self) -> Option<Self::Out> {
        let first = self.0.step()?;
        Some((first, self.0.step()))
    }
}

fn down(from: u8) -> impl Step<Out = u8> {
    Down(from)
}

fn pairs(from: u8) -> impl Step<Out = (u8, Option<u8>)> + Named {
    down(from).twice()
}

fn main() {
    show(&sign('a'), &["abc", "bc", ""]);
    show(&number(), &["12px", "px"]);
    show(&both(number(), sign('%')), &["40%", "40"]);
    show(&listed(number(), ','), &["1,2;3,", "1,2", ""]);
    show(&listed(sign('x').or(sign('y')), ' '), &["x y x ", "z"]);
    println!("{:?} {:?}", sum().whole("10-4+7"), sum().whole("10-"));
    println!(
        "{:?}",
        number()
            .map(|n| n * 2)
            .map(|n| format!("<{}>", n))
            .whole("21")
    );

    let several: Vec<Box<dyn Parser<u32>>> = vec![
        Box::new(number()),
        Box::new(sign('#').map(|_| 0)),
        Box::new(both(sign('~'), sum()).map(|(_, n)| n + 1000)),
    ];
    for text in ["7", "#", "~1+1", "?"] {
        let read = several.iter().find_map(|parser| parser.whole(text).ok());
        println!("{} {:?}", text, read);
    }

    let mut pair = pairs(5);
    println!("{} {:?} {}", pair.name(), pair.step(), pair.name());
    println!("{:?}", pair.all());
    println!("{:?}", down(4).twice().twice().all());
}
