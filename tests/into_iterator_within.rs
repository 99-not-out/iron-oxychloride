// A type that is `IntoIterator` may be handed over within another, or come
// from a closure; or be kept, and given back as it was.

use std::collections::BTreeSet;
use std::fmt::Debug;

fn flat<C: IntoIterator>(rows: Vec<C>) -> Vec<C::Item> {
    let mut all = Vec::new();
    for row in rows {
        all.extend(row);
    }
    all
}

fn summed<C>(rows: &[C]) -> Vec<u32>
where
    C: IntoIterator<Item = u32> + Clone,
{
    rows.iter()
        .map(|row| row.clone().into_iter().sum())
        .collect()
}

fn either<C: IntoIterator<Item = char>>(first: Option<C>, other: C) -> String {
    match first {
        Some(first) => first.into_iter().collect(),
        None => other.into_iter().rev_text(),
    }
}

trait RevText {
    fn rev_text(self) -> String;
}

impl<I: Iterator<Item = char>> RevText for I {
    fn rev_text(self) -> String {
        let mut all: Vec<char> = self.collect();
        all.reverse();
        all.into_iter().collect()
    }
}

fn grown<C: IntoIterator<Item = u8>>(grow: impl Fn(u8) -> C, up_to: u8) -> Vec<u8> {
    let mut all = vec![];
    for n in 0..up_to {
        for made in grow(n) {
            all.push(made);
        }
    }
    all
}

fn in_lines(pages: impl IntoIterator<Item = impl IntoIterator<Item = impl Debug>>) -> String {
    let mut text = String::new();
    for page in pages {
        for line in page {
            text += &format!("{line:?};");
        }
        text.push('/');
    }
    text
}

fn second<C: IntoIterator>((_, things): (u8, C)) -> Option<C::Item> {
    things.into_iter().nth(1)
}

#[derive(Debug)]
struct Kept<C> {
    things: C,
    times: u8,
}

fn kept<C: IntoIterator + Clone>(things: C) -> Kept<C> {
    let times = things.clone().into_iter().count() as u8;
    Kept { things, times }
}

fn run<C: IntoIterator>(things: C) -> C::IntoIter {
    things.into_iter()
}

fn main() {
    println!("{:?}", flat(vec![vec![1, 2], vec![], vec![3]]));
    println!("{:?}", flat(vec![Some("a"), None, Some("b")]));
    println!("{:?}", flat(vec![0..2, 7..9]));
    println!("{:?}", summed(&[vec![1, 2], vec![3]]));
    println!("{:?}", summed(&[[4, 5], [6, 7]]));
    println!("{}", either(Some(vec!['a', 'b']), vec!['c']));
    println!("{}", either(None, "xyz".chars()));
    println!("{:?}", grown(|n| vec![n; n as usize], 4));
    println!("{:?}", grown(|n| Some(n * 2).filter(|n| *n > 2), 4));
    println!("{}", in_lines([[1, 2], [3, 4]]));
    println!("{}", in_lines(vec![BTreeSet::from(["z", "y"])]));
    println!("{:?} {:?}", second((1, [5, 6])), second((1, "q".chars())));
    println!("{:?}", kept(vec![1, 2]));
    println!("{:?}", kept(Some('k')).things);
    println!("{}", kept([0; 3]).times);
    println!("{:?}", run(vec![3, 4]).rev().collect::<Vec<i32>>());
}
