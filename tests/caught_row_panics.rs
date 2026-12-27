// What is said when a row is asked for a part that it has not got: by a
// range written where it is asked, by one that is a value, and by a method
// that takes a range.

use std::ops::{Range, RangeInclusive};
use std::panic::catch_unwind;

fn main() {
    let row = vec![10, 20, 30];
    let (from, to) = (2, 1);

    let mut failed = Vec::new();
    failed.push(catch_unwind(|| row[1..9].len()).is_err());
    failed.push(catch_unwind(|| row[7..].len()).is_err());
    failed.push(catch_unwind(|| row[..6].len()).is_err());
    failed.push(catch_unwind(|| row[from..to].len()).is_err());
    failed.push(catch_unwind(|| row[1..=8].len()).is_err());
    failed.push(catch_unwind(|| row[..=3].len()).is_err());
    failed.push(catch_unwind(|| row[5..=11].len()).is_err());
    failed.push(catch_unwind(|| row[from + 1..=to].len()).is_err());
    println!("{:?}", failed);

    // a range that is a value
    let mut failed = Vec::new();
    failed.push(
        catch_unwind(|| {
            let part: Range<usize> = 4..12;
            row[part].len()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let part: RangeInclusive<usize> = 0..=4;
            row[part].len()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut part: RangeInclusive<usize> = 13..=13;
            part.next();
            row[part].len()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            // it has given its last, and its last is one more than the row has
            let long = [0u8; 6];
            let mut part: RangeInclusive<usize> = 2..=6;
            part.find(|_| false);
            long[part].len()
        })
        .is_err(),
    );
    println!("{:?}", failed);

    // one that has given its last is the nothing after its end
    let mut spent: RangeInclusive<usize> = 0..=1;
    spent.find(|_| false);
    println!("{:?} {:?}", spent, &row[spent.clone()]);

    // what a method is given
    let mut failed = Vec::new();
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            crate_of.drain(1..=9).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            crate_of.drain(5..).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            crate_of.drain(17..19).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            crate_of.drain(to + 3..to).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            crate_of.drain(..=4).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            let part: Range<usize> = 2..7;
            crate_of.drain(part).count()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut crate_of = vec![1, 2, 3, 4];
            let part: RangeInclusive<usize> = 1..=14;
            crate_of.drain(part).count()
        })
        .is_err(),
    );
    println!("{:?}", failed);

    // and what does fit
    let mut crate_of = vec![1, 2, 3, 4];
    let lot: Vec<i32> = crate_of.drain(..=1).collect();
    let rest: Vec<i32> = crate_of.drain(spent).collect();
    println!("{:?} {:?} {:?} {:?}", lot, rest, crate_of, &row[3..]);
}
