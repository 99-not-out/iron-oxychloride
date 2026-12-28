// How many lifetimes a type has is said where it is declared, and a name
// means the type that is in sight where the name is written. Nothing here
// leaves out a lifetime that it had to write.

mod ring {
    // an iterator that owns what it goes over: no lifetime
    pub struct Iter {
        pub left: Vec<u32>,
    }

    impl Iterator for Iter {
        type Item = u32;

        fn next(&mut self) -> Option<u32> {
            self.left.pop()
        }
    }

    pub fn turns(of: &[u32]) -> Iter {
        Iter { left: of.to_vec() }
    }
}

// The standard library's `Iter` has one, which need not be written: what
// comes out of it was lent to it.
fn longest(words: std::slice::Iter<String>) -> &str {
    let mut best = "";
    for word in words {
        if word.len() > best.len() {
            best = word;
        }
    }
    best
}

mod glossary {
    use std::slice::Iter;

    pub fn first(mut words: Iter<String>) -> &String {
        words.next().unwrap()
    }
}

mod index {
    use std::slice;

    pub fn last(words: slice::Iter<String>) -> &String {
        words.last().unwrap()
    }
}

// Two of a name, and each is meant where it is in sight.
mod ledger {
    pub struct Entry<'l> {
        pub line: &'l str,
    }

    pub fn read(line: &str) -> Entry {
        Entry { line }
    }

    pub fn longer(one: Entry, _width: usize) -> &str {
        one.line
    }
}

mod hall {
    pub struct Entry {
        pub doors: u8,
    }

    pub fn widest(one: &Entry, other: &Entry) -> u8 {
        one.doors.max(other.doors)
    }

    pub struct Plan {
        pub front: Entry,
        pub back: Entry,
    }
}

// A module's own `Option` is not the one that the rest of the program means.
mod command {
    pub struct Option<'a> {
        pub flag: &'a str,
        pub takes: usize,
    }

    pub fn parse(word: &str) -> Option {
        Option { flag: word.trim_start_matches('-'), takes: 0 }
    }
}

fn width() -> Option<usize> {
    Some(80)
}

fn nothing() -> Option<Vec<String>> {
    None
}

// A module that a `use` gives another name is the one that the `use` says,
// whatever module has that name elsewhere.
mod atlas {
    pub struct Sheet<'s> {
        pub title: &'s str,
    }
}

mod archive {
    pub mod flat {
        pub struct Sheet {
            pub number: u16,
        }
    }
}

mod reading_room {
    use crate::archive::flat as atlas;

    pub fn fetch() -> atlas::Sheet {
        atlas::Sheet { number: 12 }
    }
}

// A type parameter's name is its own, whatever type has it too.
struct Label<'l> {
    text: &'l str,
}

struct Shelf<Label> {
    front: Label,
    spare: Vec<Label>,
}

enum Slot<Label> {
    Full(Label),
    Empty,
}

// And inside a fn, a name means what the block says it does.
fn tally(text: &str) -> usize {
    struct Entry<'t> {
        word: &'t str,
    }

    fn first(text: &str) -> Entry {
        Entry { word: text.split(' ').next().unwrap_or("") }
    }

    first(text).word.len()
}

fn main() {
    println!("{:?}", ring::turns(&[1, 2, 3]).collect::<Vec<u32>>());
    let option = command::parse("--wide");
    println!("{} {} {:?} {:?}", option.flag, option.takes, width(), nothing());
    println!("{}", tally("ledger of the hall"));

    let words = vec![String::from("ox"), String::from("heron"), String::from("wren")];
    println!("{} {} {}", longest(words.iter()), glossary::first(words.iter()), index::last(words.iter()));

    let sheet = atlas::Sheet { title: "the northern coast" };
    println!("{} {}", sheet.title, reading_room::fetch().number);

    let shelf = Shelf { front: Label { text: "atlases" }, spare: vec![Label { text: "charts" }] };
    let slots = [Slot::Full(7u8), Slot::Empty];
    let full = slots.iter().filter(|slot| matches!(slot, Slot::Full(_))).count();
    println!("{} {} {}", shelf.front.text, shelf.spare[0].text, full);

    let line = String::from("carried forward");
    let entry = ledger::read(&line);
    println!("{}", ledger::longer(entry, 80));

    let plan = hall::Plan { front: hall::Entry { doors: 2 }, back: hall::Entry { doors: 1 } };
    println!("{}", hall::widest(&plan.front, &plan.back));
}
