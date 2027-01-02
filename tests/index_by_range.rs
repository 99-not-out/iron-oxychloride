// A type of the program's that is indexed by ranges: what is written between
// the brackets, `1..3` or `..=b`, is a value that its `index` is handed.

use std::fmt::Debug;
use std::ops::{Index, IndexMut, Range, RangeBounds, RangeFrom, RangeFull, RangeInclusive};
use std::ops::{RangeTo, RangeToInclusive};
use std::slice::SliceIndex;

#[derive(Debug)]
struct Quay(Vec<u8>);

macro_rules! by_range {
    ($($range:ty),*) => { $(
        impl Index<$range> for Quay {
            type Output = [u8];
            fn index(&self, part: $range) -> &[u8] {
                &self.0[part]
            }
        }
        impl IndexMut<$range> for Quay {
            fn index_mut(&mut self, part: $range) -> &mut [u8] {
                &mut self.0[part]
            }
        }
    )* };
}

by_range!(
    Range<usize>,
    RangeFrom<usize>,
    RangeTo<usize>,
    RangeInclusive<usize>,
    RangeToInclusive<usize>,
    RangeFull
);

impl Index<usize> for Quay {
    type Output = u8;
    fn index(&self, at: usize) -> &u8 {
        &self.0[at]
    }
}

impl Index<&str> for Quay {
    type Output = u8;
    fn index(&self, name: &str) -> &u8 {
        &self.0[name.len()]
    }
}

// by letters
struct Alphabet(&'static str);

impl Index<RangeInclusive<char>> for Alphabet {
    type Output = str;
    fn index(&self, letters: RangeInclusive<char>) -> &str {
        let from = self.0.find(*letters.start()).unwrap();
        let to = self.0.find(*letters.end()).unwrap();
        &self.0[from..=to]
    }
}

// by whatever has two ends
struct Told;

impl<R: RangeBounds<i64> + Debug> Index<R> for Told {
    type Output = str;
    fn index(&self, range: R) -> &str {
        println!("asked for {range:?}");
        if range.contains(&3) {
            "with a 3"
        } else {
            "without"
        }
    }
}

// by whatever a row is indexed by
#[derive(Debug)]
struct Row<T>(Vec<T>);

impl<T, I: SliceIndex<[T]>> Index<I> for Row<T> {
    type Output = I::Output;
    fn index(&self, at: I) -> &I::Output {
        &self.0[at]
    }
}

impl<T, I: SliceIndex<[T]>> IndexMut<I> for Row<T> {
    fn index_mut(&mut self, at: I) -> &mut Self::Output {
        &mut self.0[at]
    }
}

fn main() {
    let mut quay = Quay(vec![1, 2, 3, 4, 5]);
    let (a, b) = (1, 3);
    println!("{:?} {:?} {:?}", &quay[a..b], &quay[2..], &quay[..b - 1]);
    println!("{:?} {:?} {:?}", &quay[a..=b], &quay[..=0], &quay[..]);
    println!("{} {}", quay[4], quay["ab"]);

    quay[1..3][0] = 9;
    quay[..2].reverse();
    for load in &mut quay[3..] {
        *load *= 2;
    }
    println!("{quay:?}");
    quay[a + 1..].sort();
    let kept = 1..2;
    let one: &mut [u8] = &mut quay[kept.clone()];
    one[0] = 0;
    println!("{quay:?} {:?} {}", &quay[kept], quay[..].iter().sum::<u8>());

    println!("{}", &Alphabet("abcdefg")['b'..='d']);
    println!("{} {}", &Told[1..3], &Told[..=3]);

    let mut row = Row(vec!["a", "b", "c", "d"]);
    row[0] = "z";
    row[1..].reverse();
    row[..2][1] = "y";
    println!("{row:?} {} {:?}", row[3], &row[1..=2]);
}
