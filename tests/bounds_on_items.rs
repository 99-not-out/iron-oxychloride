// What is asked of an associated type may be said where its trait is named:
// `impl Iterator<Item: Display>`, which is `I: Iterator, I::Item: Display`
// without a name for either.

use std::collections::BTreeMap;
use std::fmt::{Debug, Display};

fn listed(things: impl Iterator<Item: Display>) -> String {
    let mut text = String::new();
    for thing in things {
        if !text.is_empty() {
            text.push_str(", ");
        }
        text += &thing.to_string();
    }
    text
}

fn largest<I: IntoIterator<Item: Copy + PartialOrd>>(things: I) -> Option<I::Item> {
    let mut things = things.into_iter();
    let mut most = things.next()?;
    for thing in things {
        if thing > most {
            most = thing;
        }
    }
    Some(most)
}

fn tally<I>(words: I) -> BTreeMap<String, usize>
where
    I: Iterator<Item: AsRef<str>>,
{
    let mut counts = BTreeMap::new();
    for word in words {
        *counts.entry(word.as_ref().to_lowercase()).or_insert(0) += 1;
    }
    counts
}

/// One within another.
fn in_rows(rows: impl IntoIterator<Item: IntoIterator<Item: Debug>>) {
    for row in rows {
        for cell in row {
            print!("{cell:?} ");
        }
        print!("| ");
    }
    println!();
}

/// A parameter that is not what the types are counted by.
fn counted<I: Iterator<Item: Clone>, T: Default + Debug>(things: I) -> (usize, T) {
    (things.count(), T::default())
}

/// Handed back, no more is known of the items than that.
fn doubled(up_to: u32) -> impl Iterator<Item: Display + PartialEq> {
    (1..=up_to).map(|n| n * 2)
}

fn named() -> impl Iterator<Item = impl Display> {
    ["ash", "elm"].into_iter().map(|tree| format!("<{tree}>"))
}

struct Tray<I: Iterator<Item: Into<u64>>> {
    parcels: I,
}

impl<I: Iterator<Item: Into<u64>>> Tray<I> {
    fn weight(self) -> u64 {
        self.parcels.map(|parcel| parcel.into()).sum()
    }
}

/// A trait of ours; and what it says of its own types, in the trait above it
/// and in the type itself, is known of them wherever it is asked for.
trait Shelf {
    type Book: Debug;
    type Row: IntoIterator<Item: Display>;

    fn book(&self, at: usize) -> Self::Book;
    fn row(&self) -> Self::Row;

    fn spines(&self) -> String {
        let mut all = String::new();
        for spine in self.row() {
            all += &format!("[{spine}]");
        }
        all
    }
}

struct Low(Vec<char>);

impl Shelf for Low {
    type Book = Option<char>;
    type Row = Vec<char>;

    fn book(&self, at: usize) -> Option<char> {
        self.0.get(at).copied()
    }

    fn row(&self) -> Vec<char> {
        self.0.clone()
    }
}

fn taken(shelf: &impl Shelf<Book: Clone + PartialEq>) -> bool {
    let first = shelf.book(0);
    let again = first.clone();
    first == again && first != shelf.book(9)
}

fn along<S: Shelf>(shelf: &S) -> String {
    shelf.row().into_iter().map(|b| format!("{b}.")).collect()
}

trait Names: Iterator<Item: Display> {
    fn greeted(self) -> String
    where
        Self: Sized,
    {
        let mut all = String::new();
        for name in self {
            all += &format!("hello {name}; ");
        }
        all
    }
}

impl<I: Iterator<Item: Display>> Names for I {}

fn shouted<N: Names>(names: N) -> Vec<String> {
    let mut all = Vec::new();
    for name in names {
        all.push(name.to_string().to_uppercase());
    }
    all
}

fn main() {
    println!("{}", listed([1.5, 2.25].iter()));
    println!("{}", listed("abc".chars().rev()));
    println!("{:?} {:?}", largest([3, 9, 4]), largest(Vec::<char>::new()));
    println!("{:?}", tally("the cat The dog".split(' ')));
    println!("{:?}", tally(vec![String::from("one")].into_iter()));
    in_rows([[1, 2], [3, 4]]);
    in_rows(vec![Some("a"), None]);
    println!("{:?}", counted::<_, String>([1, 2, 3].iter()));
    println!("{:?}", counted::<std::ops::Range<u8>, u8>(0..7));

    let mut doubled = doubled(3);
    let first = doubled.next();
    println!("{} {}", first.is_some(), doubled.next() == first);
    println!("{}", listed(doubled));
    for name in named() {
        print!("{name} ");
    }
    println!();

    let parcels = vec![3u8, 4, 250];
    let tray = Tray {
        parcels: parcels.into_iter(),
    };
    println!("{}", tray.weight());

    let low = Low(vec!['x', 'y']);
    println!("{} {} {}", low.spines(), taken(&low), along(&low));
    println!("{:?}", low.book(1));
    println!("{}", ["Ann", "Bo"].iter().greeted());
    println!("{:?}", shouted(["Ann", "Bo"].into_iter()));
}
