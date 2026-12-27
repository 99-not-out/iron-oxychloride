// A type of the program's can say how it is gone through: `IntoIterator`,
// for the type itself and for a reference to it. A `for` loop asks it, and
// so does whatever else takes something to go through.
use std::slice::Iter;
use std::str::Chars;

/// A hoist of signal flags, a letter or a figure each.
struct Hoist<'a>(&'a str);

impl<'a, 'b> IntoIterator for &'a Hoist<'b> {
    type Item = char;
    type IntoIter = Chars<'b>;

    fn into_iter(self) -> Self::IntoIter {
        self.0.chars()
    }
}

struct Locker {
    flags: Vec<String>,
}

impl IntoIterator for Locker {
    type Item = String;
    type IntoIter = std::vec::IntoIter<String>;

    fn into_iter(self) -> Self::IntoIter {
        self.flags.into_iter()
    }
}

impl<'a> IntoIterator for &'a Locker {
    type Item = &'a String;
    type IntoIter = Iter<'a, String>;

    fn into_iter(self) -> Self::IntoIter {
        self.flags.iter()
    }
}

/// What a countdown is gone through with is an iterator of the program's.
struct Countdown(u32);

struct Ticks {
    left: u32,
}

impl Iterator for Ticks {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.left == 0 {
            None
        } else {
            self.left -= 1;
            Some(self.left + 1)
        }
    }
}

impl IntoIterator for Countdown {
    type Item = u32;
    type IntoIter = Ticks;

    fn into_iter(self) -> Ticks {
        Ticks { left: self.0 }
    }
}

fn letters<I: IntoIterator<Item = char>>(flags: I) -> usize {
    flags.into_iter().filter(|flag| flag.is_alphabetic()).count()
}

fn main() {
    let hoist = Hoist("PQ7");
    for flag in &hoist {
        print!("{flag} ");
    }
    println!();
    println!("{} flags, {} of them letters", (&hoist).into_iter().count(), letters(&hoist));
    let doubled: String = hoist.into_iter().flat_map(|flag| [flag, flag]).collect();
    println!("{doubled}");

    let locker = Locker { flags: vec!["alpha".to_string(), "bravo".to_string(), "x-ray".to_string()] };
    for flag in &locker {
        print!("{} ", flag.len());
    }
    println!();
    let longest = (&locker).into_iter().map(|flag| flag.len()).max();
    println!("{longest:?}");
    let mut kept = vec![String::from("zulu")];
    kept.extend(locker);
    println!("{kept:?}");

    for tick in Countdown(3) {
        print!("{tick} ");
    }
    println!();
    let sum: u32 = Countdown(4).into_iter().sum();
    let pairs: Vec<(u32, char)> = Countdown(2).into_iter().zip(&Hoist("AB")).collect();
    println!("{sum} {pairs:?}");
    let all: Vec<u32> = Vec::from_iter(Countdown(3));
    println!("{all:?}");
}
