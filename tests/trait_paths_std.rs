// What the library's own types do, asked for by the name of the trait that it belongs to:
// `Iterator::collect(it)` is `it.collect()`, the long way round.

use std::collections::HashMap;
use std::convert::TryInto;

#[derive(Debug, Clone, PartialEq, PartialOrd)]
struct Hive {
    frames: u8,
    honey: f32,
}

// the lines of a ledger, one after another, for whatever is to be made of them
macro_rules! entries {
    ($($who:literal owes $sum:expr;)+) => {
        IntoIterator::into_iter([$(($who, $sum)),+])
    };
}

fn owed() -> HashMap<&'static str, i32> {
    std::iter::Iterator::collect(entries! {
        "miller" owes 12;
        "cooper" owes -3;
        "smith" owes 40;
    })
}

fn two_to_the(power: u64) -> usize {
    2_usize.pow(std::convert::TryInto::try_into(power).unwrap())
}

fn main() {
    let book = owed();
    let mut names: Vec<&&str> = Iterator::collect(book.keys());
    names.sort();
    println!("{:?} {}", names, book["smith"]);
    let pairs: Vec<(char, u32)> = Iterator::collect(entries! { 'x' owes 1; 'y' owes 2; });
    println!("{:?}", pairs);
    println!("{} {}", two_to_the(5), two_to_the(0));

    let small: Result<u8, _> = TryInto::try_into(300i32);
    let fits: u8 = TryInto::try_into(200i32).unwrap();
    println!("{} {}", small.is_err(), fits);

    let combs = vec![3u32, 9, 4];
    let mut it = IntoIterator::into_iter(combs.clone());
    println!("{:?} {:?}", Iterator::next(&mut it), Iterator::count(it));
    let by_ref = IntoIterator::into_iter(&combs);
    let doubled: Vec<u32> = Iterator::collect(Iterator::map(by_ref, |n| n * 2));
    println!("{:?}", doubled);
    let total: u32 = Iterator::sum(combs.iter());
    println!("{} {:?} {:?}", total, Iterator::max(combs.iter()), Iterator::min(combs.iter().copied()));
    let back: Vec<&u32> = Iterator::collect(Iterator::rev(combs.iter()));
    println!("{:?}", back);
    let mut ends = combs.iter();
    println!("{:?} {}", DoubleEndedIterator::next_back(&mut ends), ExactSizeIterator::len(&ends));
    let zipped: Vec<(u32, char)> = Iterator::collect(Iterator::zip(combs.iter().copied(), "abc".chars()));
    println!("{:?}", zipped);

    let hive = Hive { frames: 10, honey: 18.5 };
    let other = Clone::clone(&hive);
    println!("{:?} {}", other, PartialEq::eq(&hive, &other));
    println!("{:?}", PartialOrd::partial_cmp(&hive, &Hive { frames: 10, honey: 20.0 }));
    println!("{:?} {} {}", Ord::cmp(&3, &8), Ord::max(3, 8), Ord::min("wax", "comb"));
    println!("{} {}", ToString::to_string(&42), ToString::to_string("skep").len());
    let owned: String = ToOwned::to_owned("drone");
    let wide: f64 = Into::into(7u8);
    let text: String = From::from("queen");
    println!("{} {} {}", owned, wide, text);
    let nothing: Vec<u8> = Default::default();
    let zero: i64 = Default::default();
    println!("{:?} {}", nothing, zero);
    let mut swarm = vec![1u8];
    Extend::extend(&mut swarm, [2u8, 3]);
    Extend::extend(&mut swarm, vec![4u8].iter());
    println!("{:?}", swarm);
    let gathered: Vec<char> = FromIterator::from_iter("bee".chars());
    let word: String = std::iter::FromIterator::from_iter(gathered.iter().rev());
    println!("{:?} {}", gathered, word);
    let parsed: Result<u16, _> = std::str::FromStr::from_str("612");
    println!("{:?}", parsed);
    println!("{} {}", std::ops::Add::add(2, 3), std::ops::Neg::neg(4.5f32));
    println!("{}", AsRef::<str>::as_ref(&text).len());
}
