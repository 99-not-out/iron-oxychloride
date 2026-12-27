// What `collect()` makes may be said only afterwards, by what is done with the value: it is
// returned as a String, pushed where Vecs go, handed to a function that takes a set.

use std::collections::{BTreeMap, HashSet, VecDeque};

fn shifted(text: &str, by: u8) -> Result<String, &'static str> {
    if by > 25 {
        return Err("too far");
    }
    let result = text
        .chars()
        .map(|c| if c.is_ascii_lowercase() { (((c as u8 - b'a' + by) % 26) + b'a') as char } else { c })
        .collect();
    Ok(result)
}

fn lengths(words: &[&str]) -> Vec<usize> {
    let found = words.iter().map(|w| w.len()).collect();
    found
}

fn tally(words: &[&str]) -> BTreeMap<usize, usize> {
    let mut counts = BTreeMap::new();
    for w in words {
        *counts.entry(w.len()).or_insert(0) += 1;
    }
    let copy = counts.into_iter().collect();
    copy
}

struct Hold {
    casks: VecDeque<u8>,
    seen: HashSet<u8>,
}

fn takes_set(set: HashSet<u32>) -> usize { set.len() }
fn takes_deque(mut deque: VecDeque<u32>) -> Option<u32> { deque.pop_front() }
fn both<T>(a: T, b: T) -> (T, T) { (a, b) }

fn main() {
    println!("{:?} {:?}", shifted("ebb tide", 3), shifted("x", 30));
    println!("{:?} {:?}", lengths(&["spring", "neap"]), tally(&["a", "bb", "cc"]));

    let letters = "ebb".chars().rev().collect();
    let text: String = letters;
    let seen = [3u8, 3, 4].into_iter().collect();
    let hold = Hold { casks: (1..4).collect(), seen };
    println!("{} {:?} {}", text, hold.casks, hold.seen.len());

    let mut rows = Vec::new();
    rows.push((1..3).collect());
    rows.push(Vec::new());
    let first: &Vec<u8> = &rows[0];
    println!("{:?} {}", first, rows.len());

    println!("{}", takes_set((1..5).chain(2..4).collect()));
    let later = (1..4).map(|n| n * 2).collect();
    println!("{:?}", takes_deque(later));
    let (one, other) = both(vec![9u8], (1..3).collect());
    println!("{:?} {:?}", one, other);

    // nothing at all: the iterator is run for what it does
    let mut log = Vec::new();
    if text.len() > 5 {
        log.push(0)
    } else {
        (1..4).map(|n| log.push(n)).collect()
    }
    let unit: () = (5..7).map(|n| log.push(n * 10)).collect();
    println!("{:?} {:?}", log, unit);

    // a String, of chars or of text, borrowed or not
    let chars = vec!['r', 'i', 'p'];
    let from_refs: String = chars.iter().collect();
    let grid = vec![vec!['a', 'b'], vec!['c']];
    let lines: Vec<String> = grid.iter().map(|row| row.iter().collect()).collect();
    let joined: String = vec!["neap", "tide"].into_iter().collect();
    let owned: String = vec![String::from("a"), String::from("b")].into_iter().collect();
    let pieces = [String::from("x"), String::from("y")];
    let borrowed: String = pieces.iter().map(|s| s.as_str()).collect();
    println!("{} {:?} {} {} {}", from_refs, lines, joined, owned, borrowed);

    // a Result, said later
    let parsed = ["1", "2"].iter().map(|s| s.parse::<u8>()).collect();
    let checked: Result<Vec<u8>, _> = parsed;
    let failed = ["1", "x"].iter().map(|s| s.parse::<u8>()).collect();
    let none: Result<HashSet<u8>, std::num::ParseIntError> = failed;
    println!("{:?} {}", checked, none.is_err());
    let maybe = [Some(1u8), None].into_iter().collect();
    let all: Option<Vec<u8>> = maybe;
    println!("{:?}", all);
}
