// The ranges that lack an end, made by their names: they are kept, compared
// and shown as any struct is.

use std::ops::{RangeFrom, RangeTo, RangeToInclusive};

#[derive(Debug, Clone, PartialEq)]
struct Shelf {
    after: RangeFrom<char>,
    before: RangeTo<usize>,
    upto: RangeToInclusive<i32>,
}

fn main() {
    let shelf = Shelf {
        after: RangeFrom { start: 'k' },
        before: RangeTo { end: 40 },
        upto: RangeToInclusive { end: -1 },
    };
    println!("{:?}", shelf);
    println!("{:#?}", shelf);
    println!("{:?} {:?} {:?}", shelf.after, shelf.before, shelf.upto);
    println!(
        "{} {} {}",
        shelf.after.start, shelf.before.end, shelf.upto.end
    );
    println!("{}", shelf == shelf.clone());
    println!("{}", shelf.before == RangeTo { end: 41 });
    println!("{:?}", RangeFrom { start: "a" });
}
