// Structs with a field whose type an impl or a bound says, wherever in the
// file that is: `<Tides as Iterator>::Item`, `S::Thing`, `Peekable<Tides>`.

use std::iter::{Peekable, Rev, Skip};
use std::ops::{Range, RangeInclusive};

struct Seen {
    first: <Tides as Iterator>::Item,
    all: Vec<<Tides as Iterator>::Item>,
    ahead: Peekable<Tides>,
    later: Skip<Tides>,
}

struct Tides(u8);

impl Iterator for Tides {
    type Item = (u8, &'static str);

    fn next(&mut self) -> Option<Self::Item> {
        self.0 += 1;
        Some((self.0, if self.0 % 2 == 0 { "low" } else { "high" }))
    }
}

trait Shelf {
    type Thing;
    type Item;
    fn take(&mut self) -> Option<Self::Thing>;
}

struct Clerk<S: Shelf> {
    shelf: S,
    held: Option<S::Thing>,
    label: S::Item,
}

impl<S: Shelf<Thing = u32>> Clerk<S> {
    fn total(&mut self) -> u32 {
        let mut total = self.held.take().unwrap_or(0) + 1;
        while let Some(n) = self.shelf.take() {
            total += n;
        }
        total
    }
}

struct Jars(Vec<u32>);

impl Shelf for Jars {
    type Thing = u32;
    type Item = &'static str;

    fn take(&mut self) -> Option<u32> {
        self.0.pop()
    }
}

struct Rows {
    down: Rev<Range<u32>>,
    pages: RangeInclusive<u32>,
    at: <Range<u32> as Iterator>::Item,
}

// An `impl Copy` and an `impl Drop` of types that are declared after them.
impl Copy for Mark {}
impl Clone for Mark {
    fn clone(&self) -> Self {
        *self
    }
}

struct Mark {
    at: <Range<usize> as Iterator>::Item,
}

impl Drop for Guard {
    fn drop(&mut self) {
        println!("guard {} goes", self.of.at);
    }
}

struct Guard {
    of: Mark,
}

fn main() {
    let mut seen = Seen {
        first: (0, "slack"),
        all: Tides(3).take(2).collect(),
        ahead: Tides(0).peekable(),
        later: Tides(5).skip(2),
    };
    println!(
        "{:?} {:?} {:?} {:?}",
        seen.first,
        seen.all,
        seen.ahead.peek(),
        seen.later.next()
    );

    let mut clerk = Clerk {
        shelf: Jars(vec![4, 5]),
        held: Some(30),
        label: "jars",
    };
    let total = clerk.total();
    println!("{} {} {}", clerk.label, total, clerk.held.is_none());

    let mut rows = Rows {
        down: (1..5).rev(),
        pages: 3..=4,
        at: 7,
    };
    println!("{:?} {:?} {}", rows.down.next(), rows.pages.next(), rows.at);

    let mark = Mark { at: 2 };
    let other = mark;
    let guard = Guard { of: mark };
    println!("{} {}", other.at, guard.of.at);
}
