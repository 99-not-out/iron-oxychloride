// The standard library's iterators by their own names: as the fields of
// structs, and as what functions take and give.

use std::collections::{
    btree_map, hash_map, BTreeMap, BTreeSet, BinaryHeap, HashMap, HashSet, VecDeque,
};
use std::iter::{self, Peekable};
use std::str::{Bytes, CharIndices, Lines, Split, SplitWhitespace};

// A reader of numbers and words, which keeps where it is in the text.
struct Words<'a> {
    text: &'a str,
    ahead: Peekable<CharIndices<'a>>,
}

impl<'a> Words<'a> {
    fn new(text: &'a str) -> Self {
        Words {
            text,
            ahead: text.char_indices().peekable(),
        }
    }

    fn while_so(&mut self, from: usize, so: fn(char) -> bool) -> &'a str {
        let mut end = from;
        while let Some((at, c)) = self.ahead.next_if(|&(_, c)| so(c)) {
            end = at + c.len_utf8();
        }
        &self.text[from..end]
    }
}

impl<'a> Iterator for Words<'a> {
    type Item = &'a str;

    fn next(&mut self) -> Option<&'a str> {
        while self.ahead.next_if(|(_, c)| c.is_whitespace()).is_some() {}
        let &(at, c) = self.ahead.peek()?;
        if c.is_ascii_digit() {
            Some(self.while_so(at, |c| c.is_ascii_digit()))
        } else if c.is_alphabetic() {
            Some(self.while_so(at, char::is_alphanumeric))
        } else {
            self.ahead.next();
            Some(&self.text[at..at + c.len_utf8()])
        }
    }
}

struct Script<'a> {
    lines: Lines<'a>,
    line: SplitWhitespace<'a>,
}

impl<'a> Script<'a> {
    fn word(&mut self) -> Option<&'a str> {
        loop {
            if let Some(word) = self.line.next() {
                return Some(word);
            }
            self.line = self.lines.next()?.split_whitespace();
        }
    }
}

struct Stock {
    held: BTreeMap<String, u32>,
    prices: HashMap<&'static str, u32>,
}

impl Stock {
    fn iter(&self) -> btree_map::Iter<'_, String, u32> {
        self.held.iter()
    }
    fn names(&self) -> btree_map::Keys<'_, String, u32> {
        self.held.keys()
    }
    fn counts(&mut self) -> btree_map::ValuesMut<'_, String, u32> {
        self.held.values_mut()
    }
    fn from(&self, first: &str) -> btree_map::Range<'_, String, u32> {
        self.held.range(first.to_string()..)
    }
    fn prices(&self) -> hash_map::Values<'_, &'static str, u32> {
        self.prices.values()
    }
}

impl<'a> IntoIterator for &'a Stock {
    type Item = (&'a String, &'a u32);
    type IntoIter = btree_map::Iter<'a, String, u32>;
    fn into_iter(self) -> Self::IntoIter {
        self.held.iter()
    }
}

impl IntoIterator for Stock {
    type Item = (String, u32);
    type IntoIter = btree_map::IntoIter<String, u32>;
    fn into_iter(self) -> Self::IntoIter {
        self.held.into_iter()
    }
}

fn sum(bytes: Bytes) -> u32 {
    bytes.map(u32::from).sum()
}

fn fields(line: &str) -> Split<'_, char> {
    line.split(',')
}

fn lengths<'a>(
    words: &'a [&'a str],
) -> iter::Map<std::slice::Iter<'a, &'a str>, fn(&&str) -> usize> {
    words.iter().map(|word| word.len())
}

fn odd(of: std::ops::Range<u32>) -> iter::Filter<std::ops::Range<u32>, fn(&u32) -> bool> {
    of.filter(|n| n % 2 == 1)
}

struct Pairs<'a> {
    rows: std::slice::Windows<'a, i32>,
    pieces: std::slice::Chunks<'a, i32>,
    whole: std::slice::ChunksExact<'a, i32>,
}

fn main() {
    let words: Vec<&str> = Words::new("let x1 = 42+(é7 * 9);").collect();
    println!("{words:?}");

    let text = "push 3\n\n  add 4 5\nstop";
    let mut script = Script {
        lines: text.lines(),
        line: "".split_whitespace(),
    };
    while let Some(word) = script.word() {
        print!("[{word}]");
    }
    println!();

    let mut stock = Stock {
        held: BTreeMap::new(),
        prices: HashMap::from([("pin", 4), ("nut", 9)]),
    };
    for (name, n) in [("pin", 30), ("bolt", 5), ("nut", 12)] {
        stock.held.insert(name.to_string(), n);
    }
    for n in stock.counts() {
        *n += 1;
    }
    println!(
        "{:?} {:?}",
        stock.names().collect::<Vec<_>>(),
        stock.iter().next_back()
    );
    println!(
        "{:?} {}",
        stock.from("c").collect::<Vec<_>>(),
        stock.prices().sum::<u32>()
    );
    for (name, n) in &stock {
        print!("{name}={n} ");
    }
    println!();
    let owned: Vec<(String, u32)> = stock.into_iter().rev().collect();
    println!("{owned:?}");

    println!(
        "{} {:?}",
        sum("abc".bytes()),
        fields("a,b,,c").rev().collect::<Vec<_>>()
    );
    println!(
        "{:?} {:?}",
        lengths(&["one", "three"]).collect::<Vec<_>>(),
        odd(3..10).collect::<Vec<_>>()
    );

    let numbers = [1, 2, 3, 4, 5];
    let mut pairs = Pairs {
        rows: numbers.windows(2),
        pieces: numbers.chunks(2),
        whole: numbers.chunks_exact(2),
    };
    println!(
        "{:?} {:?} {:?}",
        pairs.rows.next(),
        pairs.pieces.next_back(),
        pairs.whole.len()
    );

    let mut deque: VecDeque<i32> = numbers.into_iter().collect();
    let taken: std::collections::vec_deque::Drain<'_, i32> = deque.drain(1..3);
    println!("{:?}", taken.collect::<Vec<_>>());
    let left: HashSet<i32> = HashSet::from([1, 2, 3]);
    let right: HashSet<i32> = HashSet::from([3]);
    let both: std::collections::hash_set::Intersection<'_, i32, _> = left.intersection(&right);
    println!("{:?} {deque:?}", both.collect::<Vec<_>>());
    let tree = BTreeSet::from([4, 1, 8]);
    let some: std::collections::btree_set::Range<'_, i32> = tree.range(2..);
    println!("{:?}", some.collect::<Vec<_>>());
    let heap = BinaryHeap::from([4, 1, 8]);
    let given: std::collections::binary_heap::IntoIter<i32> = heap.into_iter();
    println!("{}", given.sum::<i32>());

    let mut once = iter::once_with(|| {
        println!("made");
        7
    });
    println!("waiting");
    println!("{:?} {:?}", once.next(), once.next());
    println!("{:?}", iter::chain([1, 2], Some(3)).collect::<Vec<_>>());
    let mut ahead = [1, 2, 3].iter().peekable();
    println!(
        "{:?} {:?} {:?}",
        ahead.next_if(|n| **n > 1),
        ahead.next_if(|n| **n == 1),
        ahead.next()
    );
}
