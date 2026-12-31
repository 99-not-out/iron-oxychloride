// `impl Span<i32> { const ALL: Self = ..; }`: a constant of one instantiation.
use std::fmt::{self, Display};

#[derive(Debug, Clone, Copy, PartialEq)]
enum End<T> {
    At(T),
    Open,
}

#[derive(Debug, Clone, PartialEq)]
struct Span<T> {
    from: End<T>,
    to: End<T>,
}

impl<T> Span<T> {
    const ENDS: usize = 2;

    fn new(from: T, to: T) -> Self {
        Span {
            from: End::At(from),
            to: End::At(to),
        }
    }
}

impl Span<i32> {
    const NOT_NEGATIVE: Self = Self {
        from: End::At(0),
        to: End::Open,
    };
    const STEP: i32 = 1;

    fn steps(&self) -> Option<i32> {
        match (self.from, self.to) {
            (End::At(a), End::At(b)) => Some((b - a) / Self::STEP),
            _ => None,
        }
    }
}

impl Span<char> {
    const STEP: u32 = 'b' as u32 - 'a' as u32;
    const LETTERS: Span<char> = Span {
        from: End::At('a'),
        to: End::At('z'),
    };
}

impl Span<f64> {
    const STEP: f64 = 0.5;
}

impl<T: Display> Display for Span<T> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match &self.from {
            End::At(from) => write!(f, "[{from}, ")?,
            End::Open => write!(f, "(, ")?,
        }
        match &self.to {
            End::At(to) => write!(f, "{to}]"),
            End::Open => write!(f, ")"),
        }
    }
}

fn outside(n: i32, span: Span<i32>) -> String {
    format!("{n} is not in {span}")
}

fn main() {
    println!("{} {}", Span::NOT_NEGATIVE, Span::LETTERS);
    println!("{}", outside(-4, Span::NOT_NEGATIVE));
    println!("{:?}", Span::<i32>::NOT_NEGATIVE.steps());
    println!("{:?}", Span::new(3, 9).steps());
    println!(
        "{} {} {}",
        Span::<i32>::STEP,
        Span::<char>::STEP,
        Span::<f64>::STEP
    );
    println!("{} {}", Span::<i32>::ENDS, Span::<String>::ENDS);
    let all = Span {
        to: End::At(7),
        ..Span::NOT_NEGATIVE
    };
    println!("{all} {}", all == Span::new(0, 7));
}
