// A type that derives a comparison, and is compared with another type by an
// impl of its own: what a call of `eq` or `partial_cmp` is given says which.
use std::cmp::Ordering;

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
enum Unit {
    Gram,
    Pound,
    Stone,
}

struct Gram;
struct Pound;

impl PartialEq<Gram> for Unit {
    fn eq(&self, _: &Gram) -> bool {
        self.eq(&Unit::Gram)
    }
}

impl PartialOrd<Gram> for Unit {
    fn partial_cmp(&self, _: &Gram) -> Option<Ordering> {
        self.partial_cmp(&Unit::Gram)
    }
}

impl PartialEq<Unit> for Gram {
    fn eq(&self, other: &Unit) -> bool {
        Unit::Gram.eq(other)
    }
}

impl PartialOrd<Unit> for Gram {
    fn partial_cmp(&self, other: &Unit) -> Option<Ordering> {
        Unit::Gram.partial_cmp(other)
    }
}

impl PartialEq<Pound> for Unit {
    fn eq(&self, _: &Pound) -> bool {
        *self == Unit::Pound
    }
}

#[derive(Debug, PartialEq, PartialOrd)]
struct Load<T> {
    of: T,
}

impl<T: PartialEq> PartialEq<T> for Load<T> {
    fn eq(&self, other: &T) -> bool {
        self.of.eq(other)
    }
}

fn lighter(a: &Unit, b: &Unit) -> bool {
    a.lt(b) && !a.eq(b) && a.ne(b)
}

fn main() {
    println!(
        "{:?} {:?}",
        Unit::Stone.partial_cmp(&Gram),
        Unit::Gram.partial_cmp(&Unit::Stone)
    );
    println!(
        "{:?} {:?}",
        Gram.partial_cmp(&Unit::Pound),
        Gram.partial_cmp(&Unit::Gram)
    );
    println!(
        "{} {} {}",
        Unit::Gram.eq(&Gram),
        Unit::Pound.eq(&Pound),
        Unit::Pound.eq(&Gram)
    );
    println!(
        "{} {}",
        lighter(&Unit::Gram, &Unit::Pound),
        lighter(&Unit::Stone, &Unit::Pound)
    );
    println!("{} {}", Unit::Stone > Gram, Gram < Unit::Gram);
    let load = Load { of: 4u8 };
    println!(
        "{} {} {}",
        load.eq(&4),
        load.eq(&Load { of: 5 }),
        load.ne(&Load { of: 5 })
    );
    println!("{:?}", load.partial_cmp(&Load { of: 3 }));
}
