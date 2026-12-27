// What is said when text is asked for a part that it has not got, or one
// that would cut a character in two.

use std::ops::{Range, RangeInclusive};
use std::panic::catch_unwind;

fn main() {
    let word = String::from("héllo"); // 6 bytes: the é is two of them
    let other = "añb";
    let dash = "–x"; // the dash is three bytes
    let mark = "a\u{301}b";
    let (from, to) = (4, 3);

    let mut failed = Vec::new();
    failed.push(catch_unwind(|| word[2..9].len()).is_err());
    failed.push(catch_unwind(|| word[8..].len()).is_err());
    failed.push(catch_unwind(|| word[from..to].len()).is_err());
    failed.push(catch_unwind(|| word[0..2].len()).is_err());
    failed.push(catch_unwind(|| word[2..].len()).is_err());
    failed.push(catch_unwind(|| word[3..=7].len()).is_err());
    failed.push(catch_unwind(|| word[..=6].len()).is_err());
    failed.push(catch_unwind(|| other[0..=1].len()).is_err());
    failed.push(catch_unwind(|| mark[2..].len()).is_err());
    failed.push(catch_unwind(|| dash[1..1].len()).is_err());
    println!("{:?}", failed);

    // a range that is a value
    let mut failed = Vec::new();
    failed.push(
        catch_unwind(|| {
            let part: Range<usize> = 5..12;
            word[part].len()
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let part: RangeInclusive<usize> = 10..=11;
            word[part].len()
        })
        .is_err(),
    );
    println!("{:?}", failed);

    // cut in two, and changed
    let mut failed = Vec::new();
    failed.push(catch_unwind(|| dash.split_at(1).0.len()).is_err());
    failed.push(catch_unwind(|| dash.split_at(15).0.len()).is_err());
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.insert(2, 'x');
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.insert_str(16, "xy");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("añb");
            text.remove(2);
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.remove(17);
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("añb");
            text.remove(4);
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.truncate(2);
        })
        .is_err(),
    );
    println!("{:?}", failed);

    // a part of it replaced
    let mut failed = Vec::new();
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("hello");
            text.replace_range(2..9, "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("hello");
            text.replace_range(from..to - 1, "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("hello");
            text.replace_range(7.., "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("hello");
            text.replace_range(..=5, "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.replace_range(0..2, "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("héllo");
            text.replace_range(2..4, "x");
        })
        .is_err(),
    );
    failed.push(
        catch_unwind(|| {
            let mut text = String::from("hello");
            let cut: Range<usize> = 3..8;
            text.replace_range(cut, "");
        })
        .is_err(),
    );
    println!("{:?}", failed);

    // and what does fit
    let mut text = String::from("héllo");
    text.truncate(9);
    text.truncate(3);
    let mut longer = String::from("préface");
    longer.replace_range(..=3, "sur");
    longer.replace_range(5.., "ing");
    println!("{text} {longer} {:?} {:?} {:?}", &word[..=5], &word[6..], dash.split_at(3));
}
