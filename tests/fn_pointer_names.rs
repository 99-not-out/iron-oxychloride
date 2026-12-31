//! The type of a function pointer may name what the function takes, and name
//! the lifetimes that it is for: neither says anything of the type.

use std::collections::BTreeMap;

struct Rule {
    name: &'static str,
    cost: fn(line: &str, width: usize) -> usize,
}

enum Split {
    Whole,
    Own(fn(word: &str) -> Vec<usize>),
    Last(for<'a> fn(words: &'a [&'a str]) -> &'a str),
}

type Pick = for<'a, 'b> fn(&'a str, _: &'b str) -> &'a str;

fn over(line: &str, width: usize) -> usize {
    line.len().saturating_sub(width)
}

fn halves(word: &str) -> Vec<usize> {
    vec![word.len() / 2, word.len()]
}

fn last<'a>(words: &'a [&'a str]) -> &'a str {
    words[words.len() - 1]
}

fn first<'a, 'b>(one: &'a str, _other: &'b str) -> &'a str {
    one
}

fn trimmed(text: &str, by: impl for<'x> Fn(&'x str) -> &'x str) -> String {
    by(text).to_string()
}

fn chosen(name: &str) -> Option<fn(x: i64, y: i64) -> i64> {
    let mut known: BTreeMap<&str, fn(x: i64, y: i64) -> i64> = BTreeMap::new();
    known.insert("plus", |x, y| x + y);
    known.insert("times", |x, y| x * y);
    known.get(name).copied()
}

unsafe fn raw(n: u8) -> u8 {
    n ^ 0xFF
}

fn main() {
    let rules = [
        Rule {
            name: "over",
            cost: over,
        },
        Rule {
            name: "none",
            cost: |_, _| 0,
        },
    ];
    for rule in &rules {
        println!("{} {}", rule.name, (rule.cost)("a long line", 4));
    }
    for split in [Split::Whole, Split::Own(halves), Split::Last(last)] {
        match split {
            Split::Whole => println!("whole"),
            Split::Own(cut) => println!("{:?}", cut("splitting")),
            Split::Last(of) => println!("{}", of(&["a", "z"])),
        }
    }
    let pick: Pick = first;
    println!("{} {:?}", pick("x", "y"), trimmed("  q ", |s| s.trim()));
    println!(
        "{:?} {:?} {}",
        chosen("plus").map(|f| f(3, 4)),
        chosen("times").map(|f| f(3, 4)),
        chosen("over").is_none()
    );
    let flip: unsafe fn(n: u8) -> u8 = raw;
    println!("{}", unsafe { flip(1) });
}
