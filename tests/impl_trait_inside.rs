// `impl Trait` inside the type of a parameter: each is a type parameter.
use std::collections::HashMap;
use std::fmt::{Debug, Display};

trait Priced {
    fn pence(&self) -> u64;
}

impl Priced for u64 {
    fn pence(&self) -> u64 {
        *self
    }
}

#[derive(Debug, Clone)]
struct Loaf {
    name: String,
    seeds: u64,
}

impl Priced for Loaf {
    fn pence(&self) -> u64 {
        180 + self.seeds * 5
    }
}

fn corners(sides: [impl Into<f64>; 2]) -> f64 {
    let [a, b] = sides;
    let (a, b): (f64, f64) = (a.into(), b.into());
    (a * a + b * b).sqrt()
}

fn total(items: &[impl Priced]) -> u64 {
    items.iter().map(|item| item.pence()).sum()
}

fn dearest(items: &Vec<impl Priced + Debug>) -> Option<String> {
    items
        .iter()
        .max_by_key(|item| item.pence())
        .map(|item| format!("{item:?}"))
}

fn label(name: Option<impl Display>, of: (impl Display, u8)) -> String {
    match name {
        Some(name) => format!("{name}: {}{}", of.0, of.1),
        None => format!("{}{}", of.0, of.1),
    }
}

fn joined(items: impl Iterator<Item = impl Display>, by: &str) -> String {
    items
        .map(|item| item.to_string())
        .collect::<Vec<_>>()
        .join(by)
}

fn boxed(it: Box<impl Debug>, or: Result<impl Debug, impl Debug>) -> String {
    format!("{it:?} {or:?}")
}

fn applied(steps: Vec<impl Fn(i32) -> i32>, to: i32) -> i32 {
    steps.iter().fold(to, |n, step| step(n))
}

struct Shelf {
    names: Vec<String>,
}

impl Shelf {
    fn with(mut self, names: [impl Into<String>; 2]) -> Self {
        self.names.extend(names.into_iter().map(Into::into));
        self
    }

    fn counted(&self, by: &HashMap<String, impl Priced>) -> u64 {
        self.names
            .iter()
            .filter_map(|name| by.get(name))
            .map(Priced::pence)
            .sum()
    }
}

fn double(n: i32) -> i32 {
    n * 2
}

fn main() {
    println!("{} {}", corners([3u8, 4]), corners([5.0f32, 12.0]));
    let rye = Loaf {
        name: "rye".into(),
        seeds: 3,
    };
    let plain = Loaf {
        name: "plain".into(),
        seeds: 0,
    };
    println!(
        "{} {}",
        total(&[1u64, 2, 3]),
        total(&[rye.clone(), plain.clone()])
    );
    let loaves = vec![plain, rye];
    println!("{:?}", dearest(&loaves));
    println!("{}", loaves[1].name);
    println!(
        "{} {}",
        label(Some('x'), ("n", 1)),
        label(None::<i32>, (2.5, 2))
    );
    println!(
        "{} {}",
        joined([1, 2, 3].iter(), "+"),
        joined("abc".chars(), ".")
    );
    println!("{}", boxed(Box::new([1]), Ok::<u8, String>(1)));
    println!("{}", applied(vec![double, double], 3));
    let shelf = Shelf { names: vec![] }
        .with(["rye", "oat"])
        .with(['r', 'o']);
    println!("{:?}", shelf.names);
    let prices = HashMap::from([("oat".to_string(), 200u64), ("r".to_string(), 1)]);
    println!("{}", shelf.counted(&prices));
}
