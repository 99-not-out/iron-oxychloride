// Associated types that are given a lifetime, `type Item<'a>`: what is lent by
// the thing itself, for as long as that is borrowed and no longer.

use std::collections::BTreeMap;
use std::fmt::{Debug, Display};

// an iterator whose items are lent by the iterator
trait Lender {
    type Item<'a>
    where
        Self: 'a;

    fn next<'a>(&'a mut self) -> Option<Self::Item<'a>>;

    fn count(mut self) -> usize
    where
        Self: Sized,
    {
        let mut n = 0;
        while self.next().is_some() {
            n += 1;
        }
        n
    }

    fn each<F>(&mut self, mut f: F)
    where
        F: for<'a> FnMut(Self::Item<'a>),
    {
        while let Some(item) = self.next() {
            f(item);
        }
    }
}

// two at a time, each of them twice
struct Windows<'s, T> {
    row: &'s mut [T],
    at: usize,
}

impl<'s, T> Lender for Windows<'s, T> {
    type Item<'a>
        = &'a mut [T]
    where
        Self: 'a;

    fn next<'a>(&'a mut self) -> Option<&'a mut [T]> {
        let at = self.at;
        self.at += 1;
        self.row.get_mut(at..at + 2)
    }
}

// a line at a time, in one buffer
struct Lines {
    left: Vec<&'static str>,
    buffer: String,
}

impl Lender for Lines {
    type Item<'a> = (usize, &'a str);

    fn next(&mut self) -> Option<Self::Item<'_>> {
        let line = self.left.pop()?;
        self.buffer.clear();
        self.buffer.push_str(line);
        self.buffer.push('!');
        Some((self.left.len(), &self.buffer))
    }
}

fn longest<L>(mut lines: L) -> usize
where
    L: for<'a> Lender<Item<'a> = (usize, &'a str)>,
{
    let mut most = 0;
    while let Some((_, line)) = lines.next() {
        most = most.max(line.len());
    }
    most
}

// what a shelf shows of itself, which for some is a copy
trait Shelf {
    type Seen<'a>: Display + Copy
    where
        Self: 'a;

    fn seen(&self) -> Self::Seen<'_>;
}

struct Dial(u8);
struct Label(String);

impl Shelf for Dial {
    type Seen<'a> = u8;
    fn seen(&self) -> Self::Seen<'_> {
        self.0
    }
}

impl Shelf for Label {
    type Seen<'a> = &'a str;
    fn seen(&self) -> &str {
        &self.0
    }
}

fn twice<S: Shelf>(shelf: &S) -> String {
    let seen = shelf.seen();
    format!("{seen}{seen}")
}

// a store by its keys, whose iterator is named by the trait
trait Store {
    type Key;
    type Value;
    type Entries<'a>: Iterator<Item = (&'a Self::Key, &'a Self::Value)>
    where
        Self: 'a;

    fn entries<'a>(&'a self) -> Self::Entries<'a>;
}

impl<K, V> Store for BTreeMap<K, V> {
    type Key = K;
    type Value = V;
    type Entries<'a>
        = std::collections::btree_map::Iter<'a, K, V>
    where
        K: 'a,
        V: 'a;

    fn entries<'a>(&'a self) -> Self::Entries<'a> {
        self.iter()
    }
}

fn listed<S: Store>(store: &S) -> Vec<String>
where
    S::Key: Debug,
    S::Value: Debug,
{
    store
        .entries()
        .map(|(key, value)| format!("{key:?}={value:?}"))
        .collect()
}

// a struct that is lent
trait Table {
    type Row<'t>
    where
        Self: 't;
    fn row<'t>(&'t self, at: usize) -> Option<Self::Row<'t>>;
}

struct Crew(Vec<(u8, String)>);

#[derive(Debug, Clone, Copy)]
struct Sailor<'t> {
    berth: u8,
    name: &'t str,
}

impl Table for Crew {
    type Row<'t> = Sailor<'t>;
    fn row<'t>(&'t self, at: usize) -> Option<Sailor<'t>> {
        self.0.get(at).map(|(berth, name)| Sailor {
            berth: *berth,
            name,
        })
    }
}

fn first_row<'t, T: Table>(table: &'t T) -> Option<<T as Table>::Row<'t>> {
    table.row(0)
}

fn main() {
    let mut row = [1, 2, 3, 4];
    let mut windows = Windows {
        row: &mut row,
        at: 0,
    };
    while let Some(pair) = windows.next() {
        pair[1] += pair[0];
    }
    println!("{row:?}");
    println!(
        "{}",
        Windows {
            row: &mut row,
            at: 1
        }
        .count()
    );

    let lines = || Lines {
        left: vec!["one", "three", "four"],
        buffer: String::new(),
    };
    let mut all = lines();
    while let Some((left, line)) = all.next() {
        print!("{left} {line} ");
    }
    println!("{} {}", longest(lines()), lines().count());
    lines().each(|(left, line)| print!("[{left}: {line}]"));
    println!();

    let mut dial = Dial(4);
    let seen = dial.seen();
    dial.0 = 5;
    println!(
        "{seen} {} {}",
        twice(&dial),
        twice(&Label("ab".to_string()))
    );

    let store = BTreeMap::from([('b', 2.5), ('a', 1.0)]);
    println!("{:?} {}", listed(&store), store.entries().count());

    let crew = Crew(vec![(7, "Ann".to_string()), (2, "Bo".to_string())]);
    let ann = first_row(&crew).unwrap();
    println!(
        "{ann:?} {} {:?}",
        ann.berth,
        crew.row(1).map(|sailor| sailor.name)
    );
    println!("{}", crew.row(2).is_none());
}
