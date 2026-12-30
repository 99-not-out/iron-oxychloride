// Each function that Ordering, the ranges, DefaultHasher and Formatter have of
// their own, called as a method, by its path and as a value.

use std::cmp::Ordering;
use std::collections::hash_map::DefaultHasher;
use std::fmt;
use std::hash::{Hash, Hasher};
use std::ops::{Range, RangeInclusive};

struct Tide {
    height: f64,
    name: &'static str,
}

impl fmt::Display for Tide {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        if f.alternate() {
            f.write_str("tide ")?;
        }
        match (f.precision(), f.width()) {
            (Some(places), None) => write!(f, "{:.*}", places, self.height),
            (None, Some(_)) => f.pad(self.name),
            (Some(places), Some(width)) => {
                write!(f, "{:>width$.places$}{}", self.height, f.fill(), width = width)
            }
            _ => fmt::Formatter::write_str(f, if f.sign_plus() { "+" } else { "-" }),
        }
    }
}

fn orders() {
    let all = [Ordering::Less, Ordering::Equal, Ordering::Greater];
    for order in all {
        println!(
            "{:?} {} {} {} {} {} {}",
            order.reverse(),
            order.is_eq(),
            order.is_ne(),
            order.is_lt(),
            order.is_gt(),
            order.is_le(),
            order.is_ge()
        );
        println!("{:?} {:?}", order.then(Ordering::Less), order.then_with(|| 3.cmp(&2)));
    }
    println!("{:?}", all.map(Ordering::reverse));
    println!("{:?}", all.into_iter().filter(|order| order.is_le()).count());
    println!("{:?}", all.iter().copied().map(Ordering::is_eq).collect::<Vec<_>>());
    println!("{:?}", Ordering::then(Ordering::Equal, Ordering::Greater));
    let mut words = vec!["reef", "ebb", "bay", "neap"];
    words.sort_by(|a, b| a.len().cmp(&b.len()).then_with(|| b.cmp(a)));
    println!("{:?}", words);
    words.sort_by(|a, b| a.len().cmp(&b.len()).reverse().then(a.cmp(b)));
    println!("{:?}", words);
}

fn ranges() {
    let hours: Range<u8> = 6..18;
    let days: RangeInclusive<i32> = 1..=7;
    println!("{} {} {}", hours.contains(&6), hours.contains(&18), hours.is_empty());
    println!("{} {} {}", days.contains(&7), days.contains(&8), days.is_empty());
    println!("{} {} {:?}", days.start(), days.end(), days.clone().into_inner());
    println!("{} {}", hours.start, hours.end);
    let other = RangeInclusive::new(3, 5);
    println!("{:?} {} {}", other, other.is_empty(), (5..5).is_empty());
    println!("{} {}", (0.5..1.5).contains(&1.0), ('a'..='f').contains(&'g'));
    println!("{} {}", (..5).contains(&4), (3..).contains(&2));
    println!("{}", ("bay".."ebb").contains(&"cove"));
    let mut left = 1..=2;
    left.next();
    left.next();
    println!("{} {}", left.is_empty(), left.contains(&2));
    println!("{:?}", [0..3, 2..5, 9..1].iter().map(Range::is_empty).collect::<Vec<_>>());
    println!("{:?}", [1..=3].iter().map(RangeInclusive::start).collect::<Vec<_>>());
    println!("{} {}", Range::contains(&hours, &7), RangeInclusive::end(&days));
}

fn hashers() {
    let mut one = DefaultHasher::new();
    let mut two = DefaultHasher::default();
    7u32.hash(&mut one);
    two.write_u32(7);
    println!("{}", one.finish() == two.finish());
    "ebb".hash(&mut one);
    println!("{}", one.finish() == two.finish());
    two.write(b"ebb");
    two.write_u8(0xff);
    println!("{}", one.finish() == two.finish());
}

fn main() {
    orders();
    ranges();
    hashers();
    let tide = Tide { height: 2.375, name: "spring" };
    println!("[{}] [{:+}] [{:#}] [{:.1}] [{:>8}] [{:*<9}] [{:_>8.2}]", tide, tide, tide, tide, tide, tide, tide);
}
