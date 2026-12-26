// Iterators that can be taken from the back as well as from the front: what a
// string is split into, and the adaptors that keep both ends of what they are
// given.

use std::path::Path;

fn main() {
    let verse = "the tide comes in\nthe tide goes out\n\nand the gulls argue";

    // what a string is split into
    let last_first: Vec<&str> = verse.split_whitespace().rev().take(4).collect();
    println!("{:?}", last_first);
    let lines: Vec<&str> = verse.lines().rev().collect();
    println!("{:?}", lines);
    let fields: Vec<&str> = "salt,,pepper,dill".split(',').rev().collect();
    println!("{:?}", fields);
    let between: Vec<&str> = "one1two22three".split(|c: char| c.is_ascii_digit()).rev().collect();
    println!("{:?}", between);

    let from_the_right: Vec<&str> = "hull-deck-mast".rsplit('-').rev().collect();
    let digits: Vec<&str> = "a1b22c".matches(|c: char| c.is_ascii_digit()).rev().collect();
    println!("{:?} {:?}", from_the_right, digits);
    let shed = Path::new("quay/shed/nets");
    println!("{:?}", shed.iter().rev().collect::<Vec<_>>());
    println!("{:?} {}", 'ß'.to_uppercase().rev().collect::<String>(), 'ß'.to_uppercase().len());
    let berth = Some("north");
    println!("{:?} {} {}", berth.iter().rev().next(), berth.iter().len(), None::<u8>.iter().len());

    // from both ends at once, until they meet
    let mut states = "ebb neap spring flood slack".split_whitespace();
    println!("{:?} {:?} {:?}", states.next(), states.next_back(), states.next_back());
    println!("{:?} {:?} {:?}", states.next(), states.next_back(), states.next());
    println!("{:?}", states.next_back());
    let mut rows = "first\nsecond\nthird".lines();
    let (top, bottom) = (rows.next(), rows.next_back());
    println!("{:?} {:?} and between them {:?}", top, bottom, rows.collect::<Vec<_>>());

    // each character with where it starts, in bytes
    let marked: Vec<(usize, char)> = "aé✓z".char_indices().rev().collect();
    println!("{:?}", marked);
    let mut ends = "né!".char_indices();
    println!("{:?} {:?} {:?} {:?}", ends.next_back(), ends.next(), ends.next_back(), ends.next());

    // numbered from the front, taken from the back
    let depths = [3, 8, 5, 13, 2];
    for (place, depth) in depths.iter().enumerate().rev() {
        print!("{place}:{depth} ");
    }
    println!();
    let mut numbered = depths.iter().enumerate();
    println!("{:?} {:?} {:?}", numbered.next(), numbered.next_back(), numbered.next_back());
    let deepest = depths.iter().enumerate().rev().max_by_key(|&(_, d)| *d);
    println!("{:?}", deepest);

    // two at a time: the longer one loses its end first
    let names = ["quay", "bar", "sound"];
    let paired: Vec<(&i32, &&str)> = depths.iter().zip(names.iter()).rev().collect();
    println!("{:?}", paired);
    let other_way: Vec<(&&str, &i32)> = names.iter().zip(depths.iter()).rev().collect();
    println!("{:?}", other_way);
    let mut two = (1..5).zip(10..20);
    println!("{:?} {:?} {:?}", two.next_back(), two.next(), two.next_back());

    // one after another
    let joined: Vec<i32> = depths.iter().copied().chain(20..23).rev().collect();
    println!("{:?}", joined);
    let mut both = (1..3).chain(7..9);
    println!(
        "{:?} {:?} {:?} {:?} {:?}",
        both.next_back(),
        both.next(),
        both.next_back(),
        both.next_back(),
        both.next_back()
    );

    // some left out at the front, or at the back
    let after: Vec<&i32> = depths.iter().skip(2).rev().collect();
    let before: Vec<&i32> = depths.iter().take(3).rev().collect();
    println!("{:?} {:?}", after, before);
    let none: Vec<&i32> = depths.iter().skip(9).rev().collect();
    let all: Vec<&i32> = depths.iter().take(9).rev().collect();
    println!("{:?} {:?}", none, all);
    let mut middle = depths.iter().skip(1).take(3);
    println!("{:?} {:?} {:?} {:?}", middle.next_back(), middle.next_back(), middle.next(), middle.next());

    // in strides: the last one from the front is the first from the back
    let strides: Vec<u32> = (0..20).step_by(6).rev().collect();
    println!("{:?}", strides);
    let odd: Vec<&i32> = depths.iter().step_by(2).rev().collect();
    println!("{:?}", odd);
    let mut paces = (0..9).step_by(3);
    println!("{:?} {:?} {:?} {:?}", paces.next(), paces.next_back(), paces.next_back(), paces.next_back());

    // how many are left is known, where it can be
    let mut left = depths.iter().skip(1);
    left.next();
    left.next_back();
    println!("{} {} {}", left.len(), depths.iter().enumerate().len(), (0..20).step_by(6).len());
    println!("{} {}", depths.iter().zip(names.iter()).len(), depths.iter().rev().take(2).len());

    let doubled = depths.iter().map(|d| d * 2);
    println!("{} {:?}", doubled.len(), doubled.enumerate().rev().next());
    println!("{} {}", depths.iter().cloned().len(), depths.iter().inspect(|_| ()).skip(4).len());
    let mut shout = 'ß'.to_uppercase();
    println!("{} {:?} {}", shout.len(), shout.next_back(), shout.len());

    // found from the back, numbered from the front
    println!("{:?}", depths.iter().rposition(|&d| d > 4));
    println!("{:?}", depths.iter().rev().position(|&d| d > 4));
    println!("{:?} {:?}", depths.iter().rfind(|&&d| d % 2 == 1), depths.iter().nth_back(1));
    println!("{}", depths.iter().rfold(String::new(), |said, d| said + &d.to_string() + " "));

    // turned round twice
    let again: Vec<&i32> = depths.iter().rev().rev().collect();
    println!("{:?}", again);
    let tail: Vec<(usize, char)> = "tern".chars().rev().enumerate().collect();
    println!("{:?}", tail);
}
