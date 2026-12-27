// A range that is kept is an iterator too. What it is asked with `eq`, `lt`
// and `cmp` it is asked as one: item by item, against anything that can be
// gone through, and it is used up by the asking. `==` asks about the range
// itself: where it starts and where it ends.

use std::cmp::Ordering;
use std::ops::{Range, RangeInclusive};

struct Quay {
    berths: Range<u32>,
}

impl Quay {
    fn taken_by(&self, ships: &[u32]) -> bool {
        self.berths.clone().eq(ships.iter().copied())
    }
}

fn alike<I: Iterator<Item = u32>>(a: I, b: I) -> bool {
    a.eq(b)
}

fn sooner(a: Range<i32>, b: RangeInclusive<i32>) -> Ordering {
    a.cmp(b)
}

fn main() {
    // two ranges with nothing in them are not one range, and run alike
    let slack = 3..3;
    let ebb = 5..5;
    println!("{} {}", slack == ebb, slack.eq(ebb));

    let berths = 0..4;
    println!("{} {}", berths.clone().eq(vec![0, 1, 2, 3]), berths.clone().eq([0, 1, 2]));
    println!("{} {}", berths.clone().ne(0..5), berths.clone().ne(0..=3));
    println!("{}", berths.eq((0..8).filter(|n| *n < 4)));

    let near = 0..4;
    let far = 0..5;
    println!(
        "{} {} {} {}",
        near.clone().lt(far.clone()),
        near.clone().le(far.clone()),
        near.clone().gt(far.clone()),
        near.clone().ge(far.clone())
    );
    println!("{} {}", near.clone().le(0..4), near.clone().ge(vec![0, 1]));
    println!("{:?} {:?}", near.clone().cmp(1..2), far.clone().cmp(near.clone()));
    println!("{:?} {:?}", near.clone().partial_cmp(0..4), near.partial_cmp(far));
    println!("{:?} {:?}", sooner(2..6, 2..=5), sooner(2..6, 2..=6));

    // one that has been gone through is empty, wherever it stopped
    let mut done = 1..=3;
    for _ in done.by_ref() {}
    let never = 6..=5;
    println!("{:?} {:?} {}", done, never, done == never);
    println!("{}", done.eq(never));
    let mut half = 1..=4;
    half.next();
    half.next_back();
    println!("{:?} {}", half, half.clone().eq(2..4));
    println!("{}", half.eq([2, 3, 4]));

    let letters = 'a'..'e';
    println!("{} {}", letters.clone().eq("abcd".chars()), letters.lt("abd".chars()));

    println!("{} {} {}", alike(3..3, 5..5), alike(1..4, 1..4), alike(1..4, 1..5));

    let quay = Quay { berths: 7..10 };
    println!("{} {}", quay.taken_by(&[7, 8, 9]), quay.taken_by(&[7, 8]));

    // a range of what cannot be stepped through is no iterator: it is asked
    // as the two ends that it is
    let draught = 0.5..4.5;
    let same = 0.5..4.5;
    println!("{} {}", draught.eq(&same), draught.ne(&(0.5..4.0)));
    let names = "ash".."elm";
    println!("{}", names.eq(&("ash".."elm")));
}
