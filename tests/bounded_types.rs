// What the parameters of a struct or an enum are asked to be: a trait of the
// program's own, by its name or by a path; one of the library's, by its name
// or by a path; one that asks for nothing that can be called; and the same
// again after `where`. Nothing is made of what is asked: but each trait has
// to be one that there is.

use std::fmt::{self, Binary, Debug, Display};

trait Forager {
    fn load(&self) -> u32;
}

mod hive {
    pub trait Sealed {
        fn cells(&self) -> u32;
    }

    pub struct Comb<T: Sealed, U: super::Forager> {
        pub brood: T,
        pub worker: U,
    }

    pub enum Frame<T>
    where
        T: self::Sealed + Clone,
    {
        Drawn(T),
        Bare,
    }
}

struct Worker(u32);

impl Forager for Worker {
    fn load(&self) -> u32 {
        self.0 * 2
    }
}

#[derive(Clone)]
struct Brood(u32);

impl hive::Sealed for Brood {
    fn cells(&self) -> u32 {
        self.0
    }
}

struct Label<T: Display, N: std::fmt::Debug + Send + 'static> {
    name: T,
    count: N,
}

struct Tally<K: AsRef<str>, F>
where
    F: Fn(u32) -> u32,
    K: fmt::Debug + Sized + Sync,
{
    key: K,
    weigh: F,
}

enum Super<T: hive::Sealed + Debug> {
    On(T),
    Off,
}

// (traits of the library's that mean nothing more here than their names)
struct Marked<T: Binary, U: std::fmt::LowerHex> {
    queen: T,
    drones: U,
}

// (and the library's are the library's by whatever way they came)
mod almanac {
    pub use std::fmt::Display as Printed;
    pub use std::ops::Deref;
}

mod shed {
    use super::almanac::*;

    pub struct Jar<T: Printed, P: Deref<Target = u32>> {
        pub label: T,
        pub grams: P,
    }
}

#[derive(Debug)]
struct Capped(u32);

impl hive::Sealed for Capped {
    fn cells(&self) -> u32 {
        self.0 + 1
    }
}

fn main() {
    let comb = hive::Comb { brood: Brood(40), worker: Worker(6) };
    println!("{} {}", hive::Sealed::cells(&comb.brood), comb.worker.load());

    let frames = [hive::Frame::Drawn(Brood(9)), hive::Frame::Bare];
    for frame in &frames {
        match frame {
            hive::Frame::Drawn(brood) => println!("drawn, {} cells", hive::Sealed::cells(&brood.clone())),
            hive::Frame::Bare => println!("bare"),
        }
    }

    let label = Label { name: "heather", count: [3u8, 4] };
    println!("{} {:?}", label.name, label.count);

    let tally = Tally { key: String::from("supers"), weigh: |frames| frames * 12 };
    println!("{:?} {} {}", tally.key, tally.key.len(), (tally.weigh)(3));

    for box_ in [Super::On(Capped(7)), Super::Off] {
        match box_ {
            Super::On(capped) => println!("{:?} holds {}", capped, hive::Sealed::cells(&capped)),
            Super::Off => println!("off"),
        }
    }

    let marked = Marked { queen: 5u8, drones: 255u32 };
    println!("{:b} {:x}", marked.queen, marked.drones);

    let jar = shed::Jar { label: "ling heather", grams: Box::new(340u32) };
    println!("{}, {}g", jar.label, *jar.grams);

    inspected();
}

// Types that are declared in a function, asked to be what is brought in
// there and nowhere else.
fn inspected() {
    use std::fmt::Display as Shown;
    use std::fmt::Write;
    use std::ops::Deref;

    struct Card<T: Shown> {
        hive: T,
    }

    struct Smoker<P: Deref<Target = u32>> {
        puffs: P,
    }

    enum Record<W: Write + Debug> {
        Kept(W),
        Lost,
    }

    let card = Card { hive: "north row, third" };
    let smoker = Smoker { puffs: Box::new(4u32) };
    println!("{} {}", card.hive, *smoker.puffs + 1);

    for record in [Record::Kept(String::from("two frames of honey")), Record::Lost] {
        match record {
            Record::Kept(mut notes) => {
                write!(notes, ", {} of brood", 3).unwrap();
                println!("{:?}", notes);
            }
            Record::Lost => println!("lost"),
        }
    }
}
