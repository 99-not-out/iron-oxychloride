// A range of each of the six kinds, as a value: kept, shown, compared, asked
// what is in it, gone through where it has a start; saying which part of a row
// is meant; and handed to a function that takes any of them.

use std::collections::{BTreeMap, BTreeSet};
use std::ops::{
    Bound, Range, RangeBounds, RangeFrom, RangeFull, RangeInclusive, RangeTo, RangeToInclusive,
};

#[derive(Debug, Clone, PartialEq)]
struct Shelf {
    books: Range<usize>,
    from: RangeFrom<usize>,
    below: RangeTo<u8>,
    upto: RangeToInclusive<u8>,
    all: RangeFull,
}

fn ends<T: std::fmt::Debug>(range: impl RangeBounds<T>) -> String {
    let low = match range.start_bound() {
        Bound::Included(at) => format!("[{at:?}"),
        Bound::Excluded(at) => format!("({at:?}"),
        Bound::Unbounded => "(-".to_string(),
    };
    let high = match range.end_bound() {
        Bound::Included(at) => format!("{at:?}]"),
        Bound::Excluded(at) => format!("{at:?})"),
        Bound::Unbounded => "-)".to_string(),
    };
    format!("{low}, {high}")
}

fn indices<R>(range: &R, len: usize) -> (usize, usize)
where
    R: RangeBounds<usize>,
{
    let start = match range.start_bound() {
        Bound::Included(&at) => at,
        Bound::Excluded(&at) => at + 1,
        Bound::Unbounded => 0,
    };
    let end = match range.end_bound() {
        Bound::Included(&at) => at + 1,
        Bound::Excluded(&at) => at,
        Bound::Unbounded => len,
    };
    (start, end)
}

fn cut_out<T, R: RangeBounds<usize>>(row: &mut Vec<T>, range: R) -> Vec<T> {
    row.drain(range).collect()
}

fn count_in<R: RangeBounds<i32>>(range: R, among: &[i32]) -> usize {
    among.iter().filter(|n| range.contains(n)).count()
}

fn main() {
    // ---- kept, shown and compared
    let shelf = Shelf {
        books: 1..3,
        from: 2..,
        below: ..4,
        upto: ..=5,
        all: ..,
    };
    println!("{shelf:?}");
    println!("{}", shelf.clone() == shelf);
    println!(
        "{} {} {}",
        shelf.from.start, shelf.below.end, shelf.upto.end
    );
    let (a, b, c) = (3.., ..'x', ..=1.5);
    println!("{a:?} {b:?} {c:?} {:?}", RangeFull);
    println!(
        "{} {} {}",
        (..4) == RangeTo { end: 4 },
        (1..) == RangeFrom { start: 2 },
        (..) == RangeFull
    );

    // ---- what is in it
    println!("{} {}", a.contains(&3), a.contains(&2));
    println!("{} {}", b.contains(&'w'), b.contains(&'x'));
    println!("{} {}", c.contains(&1.5), c.contains(&1.6));
    println!("{}", (..).contains(&"anything"));

    // ---- gone through, where it has a start
    let mut ids = 7..;
    println!("{:?} {:?} {ids:?}", ids.next(), ids.next());
    println!("{:?}", ids.by_ref().take(2).collect::<Vec<u32>>());
    println!("{:?} {ids:?}", ids.nth(3));
    let letters = 'y'..;
    println!("{:?}", letters.take(3).collect::<String>());
    for (at, name) in (10..).step_by(5).zip(["a", "b"]) {
        print!("{at}{name} ");
    }
    println!();

    // ---- a part of a row or of text, by a range that was kept
    let row = [10, 11, 12, 13, 14];
    let (from, below, upto) = (3.., ..2, ..=2);
    println!(
        "{:?} {:?} {:?} {:?}",
        &row[from.clone()],
        &row[below],
        &row[upto],
        &row[..]
    );
    let text = String::from("naïve");
    println!("{} {} {}", &text[4..], &text[..=1], &text[RangeFull]);

    // ---- and if it has that part
    println!("{:?} {:?} {:?}", row.get(1..3), row.get(4..9), row.get(5..));
    println!("{:?} {:?} {:?}", row.get(..2), row.get(..=4), row.get(..=5));
    println!(
        "{:?} {:?} {:?}",
        row.get(3),
        row.get(5),
        row.get(..).map(<[i32]>::len)
    );
    println!(
        "{:?} {:?} {:?}",
        text.get(..2),
        text.get(..3),
        text.get(4..)
    );
    let within = (Bound::Excluded(0), Bound::Included(2));
    println!(
        "{:?} {:?} {:?}",
        &row[within],
        row.get(within),
        text.get(within)
    );
    let far = (Bound::Unbounded, Bound::Included(5));
    println!("{:?} {:?}", row.get(far), &text[far]);
    #[allow(clippy::reversed_empty_ranges)]
    let back = 3..1;
    println!("{:?} {:?}", row.get(back.clone()), text.get(back));
    let mut names = vec![String::from("a"), String::from("b"), String::from("c")];
    if let Some(part) = names.get_mut(1..) {
        part[0].push('!');
        part.swap(0, 1);
    }
    if let Some(name) = names.get_mut(0) {
        name.push('?');
    }
    println!("{names:?}");
    println!("{:?}", names.get_mut(2..5));
    let mut numbers = vec![1, 2, 3];
    if let Some([first, .., last]) = numbers.get_mut(..) {
        std::mem::swap(first, last);
    }
    println!("{numbers:?}");
    let mut word = String::from("shout it");
    if let Some(part) = word.get_mut(..5) {
        part.make_ascii_uppercase();
    }
    println!("{word}");

    // ---- handed on as any range
    println!("{} {} {}", ends(1..4), ends(1..=4), ends('a'..));
    println!("{} {} {}", ends(..2.5), ends(..="z"), ends::<u8>(..));
    println!("{}", ends((Bound::Excluded(3), Bound::Included(8))));
    println!(
        "{:?} {:?} {:?}",
        indices(&(2..5), 9),
        indices(&(..=5), 9),
        indices(&(4..), 9)
    );
    println!(
        "{:?} {:?}",
        indices(&.., 9),
        indices(&(Bound::Excluded(1), Bound::Unbounded), 9)
    );
    let mut left: Vec<u8> = (0..10).collect();
    println!("{:?} {left:?}", cut_out(&mut left, 1..=2));
    println!("{:?} {left:?}", cut_out(&mut left, 6..));
    println!(
        "{:?} {left:?}",
        cut_out(&mut left, (Bound::Excluded(0), Bound::Excluded(3)))
    );
    println!("{:?} {left:?}", cut_out(&mut left, ..));
    println!(
        "{} {} {}",
        count_in(2..4, &row),
        count_in(11.., &row),
        count_in(..=12, &row)
    );

    // ---- the keys of a map, by bounds
    let map: BTreeMap<i32, &str> = [(1, "one"), (3, "three"), (5, "five"), (7, "seven")].into();
    println!(
        "{:?}",
        map.range((Bound::Excluded(1), Bound::Included(5)))
            .collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        map.range((Bound::Excluded(3), Bound::Unbounded)).next()
    );
    let kept: RangeInclusive<i32> = 3..=5;
    println!(
        "{:?} {}",
        map.range(kept).next_back(),
        map.range(..).count()
    );
    let set: BTreeSet<char> = "tidewater".chars().collect();
    println!(
        "{:?}",
        set.range((Bound::Unbounded, Bound::Excluded('i')))
            .collect::<String>()
    );

    // ---- a bound by itself
    let low: Bound<i32> = Bound::Included(4);
    println!(
        "{low:?} {:?} {:?}",
        low.map(|n| n * 2),
        Bound::<u8>::Unbounded
    );
    println!("{:?} {}", low.as_ref(), low == Bound::Excluded(4));
    let lent = 9;
    println!("{:?}", Bound::Excluded(&lent).cloned());
}
