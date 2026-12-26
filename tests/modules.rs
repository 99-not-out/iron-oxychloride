// Modules: an orchard, the press that its fruit goes to, and the cellar where
// the cider is kept. What a name means depends on where it is written; what
// may be named at all depends on who is asking.

use std::fmt;

use cellar::ledger::{self, Entry};
use cellar::Stored;
use orchard::Fruit::{self, Pear};
use orchard::{Tree, MAX_AGE};
use press::{crush as squeeze, Litres};

fn weigh() -> u32 {
    println!("weighed at the gate");
    1
}

mod orchard {
    use std::collections::HashMap;

    pub const MAX_AGE: u32 = 80;
    pub static ROWS: [&str; 3] = ["north", "middle", "south"];

    #[derive(Debug, Clone, PartialEq)]
    pub enum Fruit {
        Apple,
        Pear,
        Graded(u8),
        Windfall { bruised: bool },
    }

    #[derive(Debug)]
    pub struct Tree {
        pub row: &'static str,
        pub age: u32,
        yield_kg: u32,
    }

    impl Tree {
        pub const SAPLING: u32 = 3;

        pub fn planted(row: &'static str, age: u32) -> Tree {
            Tree { row, age, yield_kg: Self::guess(age) }
        }

        fn guess(age: u32) -> u32 {
            if age < Self::SAPLING { 0 } else { age.min(MAX_AGE) * 2 }
        }

        pub fn harvest(&self) -> u32 {
            self.yield_kg + self.gleanings()
        }

        fn gleanings(&self) -> u32 {
            self.age % 4
        }
    }

    pub fn weigh() -> u32 {
        println!("weighed under the trees");
        2
    }

    pub fn census(trees: &[Tree]) -> Vec<(&'static str, usize)> {
        let mut by_row: HashMap<&'static str, usize> = HashMap::new();
        for tree in trees {
            *by_row.entry(tree.row).or_insert(0) += 1;
        }
        ROWS.iter().map(|row| (*row, by_row.get(row).copied().unwrap_or(0))).collect()
    }

    pub fn oldest(trees: &[Tree]) -> Option<&Tree> {
        // (a private method, of a type of this module: nobody else may call it)
        trees.iter().max_by_key(|tree| tree.age + tree.gleanings())
    }

    pub mod nursery {
        use super::Tree;

        pub fn graft(row: &'static str) -> Tree {
            // (a child may use what is private to the module it is in)
            let mut tree = Tree::planted(row, 1);
            tree.yield_kg = super::Tree::guess(super::Tree::SAPLING) + self::bonus();
            tree
        }

        fn bonus() -> u32 {
            super::super::weigh() + super::weigh() + crate::press::weigh()
        }

        pub(super) fn beds() -> u32 {
            12
        }

        pub(in crate::orchard) fn frames() -> u32 {
            beds() / 4
        }

        pub(crate) fn labels() -> Vec<String> {
            (1..=frames()).map(|n| format!("frame {n}")).collect()
        }
    }

    pub fn nursery_size() -> (u32, u32) {
        (nursery::beds(), nursery::frames())
    }
}

mod press {
    use crate::orchard::Fruit;

    pub type Litres = f64;

    pub(crate) const BATCH: usize = 4;

    #[derive(Debug)]
    pub struct Label {
        pub text: String,
    }

    pub fn weigh() -> u32 {
        println!("weighed at the press");
        3
    }

    pub fn crush(fruit: &[Fruit]) -> Litres {
        fruit.iter().map(juice).sum()
    }

    fn juice(fruit: &Fruit) -> Litres {
        match fruit {
            Fruit::Apple => 0.5,
            Fruit::Pear => 0.25,
            Fruit::Graded(grade) => 0.5 + f64::from(*grade) / 10.0,
            Fruit::Windfall { bruised: true } => 0.125,
            Fruit::Windfall { .. } => 0.375,
        }
    }

    pub fn double<T: Clone>(one: T) -> (T, T) {
        (one.clone(), one)
    }

    pub fn batches(fruit: usize) -> usize {
        fn whole(n: usize) -> usize {
            // (an item inside a function sees the module the function is in)
            n / BATCH + extra(n)
        }
        fn extra(n: usize) -> usize {
            usize::from(n % BATCH != 0)
        }
        whole(fruit)
    }
}

mod cellar {
    use super::orchard::Tree;
    use std::fmt;

    pub trait Stored {
        fn label(&self) -> String;
        fn shelf(&self) -> u32 {
            1
        }
        fn kind() -> &'static str
        where
            Self: Sized;
    }

    #[derive(Debug)]
    pub struct Label {
        pub shelf: u32,
        pub year: u16,
    }

    #[derive(Debug)]
    pub struct Cask<T> {
        pub holds: Vec<T>,
        tapped: bool,
    }

    impl<T> Cask<T> {
        pub fn sealed(holds: Vec<T>) -> Cask<T> {
            Cask { holds, tapped: false }
        }

        pub fn tap(&mut self) -> Option<T> {
            self.tapped = true;
            self.holds.pop()
        }

        pub fn is_tapped(&self) -> bool {
            self.tapped
        }
    }

    impl<T: fmt::Debug> fmt::Display for Cask<T> {
        fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
            write!(f, "a cask of {:?}{}", self.holds, if self.tapped { ", tapped" } else { "" })
        }
    }

    impl Stored for Tree {
        fn label(&self) -> String {
            format!("timber from the {} row", self.row)
        }
        fn kind() -> &'static str {
            "tree"
        }
    }

    impl Stored for Label {
        fn label(&self) -> String {
            format!("shelf {} of {}", self.shelf, self.year)
        }
        fn shelf(&self) -> u32 {
            self.shelf
        }
        fn kind() -> &'static str {
            "label"
        }
    }

    pub fn stock<S: Stored>(thing: &S) -> String {
        format!("{} ({}, shelf {})", thing.label(), S::kind(), thing.shelf())
    }

    pub fn shelve(things: &[&dyn Stored]) -> u32 {
        things.iter().map(|thing| thing.shelf()).sum()
    }

    pub mod ledger {
        use super::super::press::Litres;
        use std::sync::atomic::{AtomicUsize, Ordering};

        static WRITTEN: AtomicUsize = AtomicUsize::new(0);

        #[derive(Debug, PartialEq)]
        pub struct Entry(pub &'static str, pub Litres);

        pub fn enter(what: &'static str, litres: Litres) -> Entry {
            WRITTEN.fetch_add(1, Ordering::SeqCst);
            Entry(what, litres)
        }

        pub fn written() -> usize {
            WRITTEN.load(Ordering::SeqCst)
        }

        pub fn total(entries: &[Entry]) -> Litres {
            entries.iter().map(|Entry(_, litres)| litres).sum()
        }
    }
}

mod shop {
    // what the shop sells is made elsewhere
    pub use crate::cellar::ledger::enter as sell;
    pub use crate::cellar::Label as Ticket;
    pub use crate::press::{batches, Label};

    pub mod window {
        pub use super::super::orchard::Fruit::*;
        pub use crate::orchard::*;

        // (what is written here hides what a `*` brought in)
        pub fn weigh() -> u32 {
            println!("weighed in the shop window");
            4
        }
    }
}

impl fmt::Display for Tree {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "a tree of {} in the {} row", self.age, self.row)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_gate_weighs_one() {
        assert_eq!(weigh(), 1);
    }
}

#[test]
fn nothing_is_weighed_here() {
    assert_eq!(nowhere::weigh(), 0);
}

fn main() {
    // one name, four meanings: the module says which
    println!("{} {} {} {}", weigh(), orchard::weigh(), press::weigh(), shop::window::weigh());
    println!("{} {}", crate::weigh(), self::orchard::weigh());

    // a struct of another module: its public fields, and what it lets be called
    let trees = vec![
        Tree::planted("north", 30),
        orchard::Tree::planted("south", 90),
        orchard::nursery::graft("north"),
        crate::orchard::Tree::planted("middle", 2),
    ];
    for tree in &trees {
        println!("{tree}: {} kg", tree.harvest());
    }
    println!("{:?}", orchard::census(&trees));
    println!("{:?}", orchard::oldest(&trees).map(|tree| tree.age));
    println!("{:?} {:?}", orchard::nursery_size(), orchard::nursery::labels());
    println!("{} {} {}", MAX_AGE, orchard::MAX_AGE, Tree::SAPLING + orchard::Tree::SAPLING);
    println!("{:?}", orchard::ROWS);
    let orchard::Tree { row, age, .. } = &trees[1];
    println!("{row} {age}");

    // variants by every road
    let basket = vec![Fruit::Apple, Pear, orchard::Fruit::Graded(3), Fruit::Windfall { bruised: true }];
    let juice: Litres = squeeze(&basket);
    println!("{juice} {}", press::crush(&basket[..1]));
    let graded: Vec<Fruit> = (1..3).map(orchard::Fruit::Graded).collect();
    println!("{graded:?}");
    for fruit in &basket {
        let said = match fruit {
            orchard::Fruit::Apple => "an apple",
            Pear => "a pear",
            Fruit::Graded(grade) if *grade > 2 => "a good one",
            Fruit::Graded(_) => "a graded one",
            crate::orchard::Fruit::Windfall { bruised } => {
                if *bruised { "a bruised windfall" } else { "a windfall" }
            }
        };
        println!("{said}");
    }

    // two structs called Label, and each prints as Label
    let ticket = shop::Ticket { shelf: 3, year: 1987 };
    let sticker = press::Label { text: String::from("dry") };
    let other = shop::Label { text: String::from("sweet") };
    println!("{ticket:?} {sticker:?} {}", other.text);

    // a trait of one module, kept by the types of two others
    println!("{}", cellar::stock(&trees[0]));
    println!("{}", cellar::stock(&ticket));
    println!("{}", cellar::shelve(&[&trees[1], &ticket, &cellar::Label { shelf: 9, year: 2001 }]));
    println!("{} {}", Stored::label(&ticket), <Tree as cellar::Stored>::kind());
    println!("{}", <cellar::Label as Stored>::kind());

    // something generic, used from outside the module it is in
    let mut cask = cellar::Cask::sealed(vec![1.5, 2.5]);
    println!("{cask} {}", cask.is_tapped());
    println!("{:?} {cask} {}", cask.tap(), cask.holds.len());
    let words: cellar::Cask<&str> = cellar::Cask::sealed(vec!["must"]);
    println!("{words} {:?}", press::double::<u8>(7));
    println!("{:?} {}", press::double(String::from("lees")), press::batches(9) + shop::batches(8));
    println!("{}", press::BATCH);

    // a `use` in a block is over at the end of the block
    {
        use press::weigh;
        println!("{}", weigh());
        {
            use crate::orchard::weigh as under_the_trees;
            use shop::window::*;
            println!("{} {}", under_the_trees(), weigh());
            println!("{:?} {:?} {}", Graded(9), Apple, ROWS.len());
        }
        let weigh = || 40;
        println!("{}", weigh());
    }
    println!("{}", weigh());

    // the ledger counts for whoever writes in it
    let first: Entry = ledger::enter("scrumpy", 12.5);
    let second = shop::sell("perry", 7.25);
    let third = cellar::ledger::Entry("vinegar", 0.25);
    println!("{:?} {:?} {}", first, second, ledger::written());
    println!("{} {}", ledger::total(&[first, second, third]), cellar::ledger::written());
    let ledger::Entry(what, _) = ledger::enter("mead", 1.0);
    println!("{what} {}", ledger::written());
}
