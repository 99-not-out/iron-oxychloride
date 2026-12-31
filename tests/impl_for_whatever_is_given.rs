// `impl<T: Default> Mint<T> for Press`: one impl, of the trait with whatever
// it is given. In a function that asks for a `Mint<T>`, what the bound says is
// what the impl is of, whether a method is called, a function of the type
// named, or a constant.

use std::fmt::Debug;

trait Mint<T> {
    const DIES: usize;

    fn strike(&self) -> T;

    fn sample() -> T;
}

struct Press;

impl<T: Default> Mint<T> for Press {
    const DIES: usize = 2;

    fn strike(&self) -> T {
        T::default()
    }

    fn sample() -> T {
        T::default()
    }
}

struct Engraver(i64);

impl<T: From<u8>> Mint<Option<T>> for Engraver {
    const DIES: usize = std::mem::size_of::<u8>();

    fn strike(&self) -> Option<T> {
        u8::try_from(self.0).ok().map(T::from)
    }

    fn sample() -> Option<T> {
        Some(T::from(7))
    }
}

fn struck<T: Debug, M: Mint<T>>(by: &M) -> String {
    format!("{:?}", by.strike())
}

fn sampled<T: Debug, M: Mint<T>>() -> String {
    let first = M::sample();
    let make = M::sample;
    format!(
        "{:?} {:?} {:?} {}",
        first,
        <M as Mint<T>>::sample(),
        make(),
        M::DIES
    )
}

trait Stack<T> {
    fn put(&mut self, item: T) -> usize;
}

#[derive(Default)]
struct Ledger {
    lines: Vec<String>,
}

impl<T: ToString> Stack<T> for Ledger {
    fn put(&mut self, item: T) -> usize {
        self.lines.push(item.to_string());
        self.lines.len()
    }
}

fn put_all<T, S: Stack<T>>(on: &mut S, items: Vec<T>) -> usize {
    items
        .into_iter()
        .map(|item| on.put(item))
        .last()
        .unwrap_or(0)
}

trait Cut<const N: usize> {
    fn cut(&self) -> [u8; N];

    fn blank() -> [u8; N];
}

impl<const N: usize> Cut<N> for Press {
    fn cut(&self) -> [u8; N] {
        [1; N]
    }

    fn blank() -> [u8; N] {
        [0; N]
    }
}

fn both<const N: usize, C: Cut<N>>(by: &C) -> String {
    format!(
        "{:?} {:?} {}",
        by.cut(),
        <C as Cut<N>>::blank(),
        C::blank().len()
    )
}

fn main() {
    println!(
        "{} {}",
        struck::<u8, _>(&Press),
        struck::<String, _>(&Press)
    );
    println!(
        "{} | {}",
        sampled::<bool, Press>(),
        sampled::<Vec<u8>, Press>()
    );
    println!(
        "{} {}",
        struck::<Option<u32>, _>(&Engraver(40)),
        struck::<Option<i64>, _>(&Engraver(-1))
    );
    println!("{}", sampled::<Option<f64>, Engraver>());

    let mut ledger = Ledger::default();
    println!(
        "{} {}",
        put_all(&mut ledger, vec![3, 4]),
        put_all(&mut ledger, vec!["five"])
    );
    println!("{:?}", ledger.lines);

    println!("{} | {}", both::<1, _>(&Press), both::<3, _>(&Press));
}
