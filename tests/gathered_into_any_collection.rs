// `partition` and `unzip` make whatever can be extended with the items, and
// `chain` and `zip` take whatever can be gone through.
use std::collections::{BTreeMap, BTreeSet, HashSet, VecDeque};

#[derive(Debug, Default, PartialEq)]
struct Ledger {
    entries: Vec<u32>,
    total: u32,
}

impl Extend<u32> for Ledger {
    fn extend<I: IntoIterator<Item = u32>>(&mut self, items: I) {
        for item in items {
            self.entries.push(item);
            self.total += item;
        }
    }
}

struct Steps(u32);

impl Iterator for Steps {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        if self.0 == 0 {
            return None;
        }
        self.0 -= 1;
        Some(self.0)
    }
}

fn sorted_out<T, C>(items: Vec<T>, keep: fn(&T) -> bool) -> (C, C)
where
    C: Default + Extend<T>,
{
    items.into_iter().partition(keep)
}

fn main() {
    let (big, small): (BTreeSet<i32>, BTreeSet<i32>) = vec![9, 2, 7, 2, 1].into_iter().partition(|n| *n > 4);
    println!("{big:?} {small:?}");
    let (even, odd): (HashSet<u32>, HashSet<u32>) = Steps(5).partition(|n| n % 2 == 0);
    println!("{} {}", even.len(), odd.contains(&3));
    let (long, short): (VecDeque<&str>, VecDeque<&str>) = "a bold new tide".split(' ').partition(|w| w.len() > 2);
    println!("{long:?} {short:?}");
    let (upper, lower): (String, String) = "aBcD".chars().partition(|c| c.is_uppercase());
    println!("{upper} {lower}");
    let (kept, rest): (Ledger, Ledger) = vec![1, 20, 3, 40].into_iter().partition(|n| *n > 9);
    println!("{kept:?} {rest:?}");
    let (a, b): (Vec<char>, Vec<char>) = sorted_out(vec!['x', '1', 'y'], |c| c.is_alphabetic());
    println!("{a:?} {b:?}");

    let (numbers, letters): (Vec<i32>, String) = vec![(1, 'a'), (2, 'b')].into_iter().unzip();
    println!("{numbers:?} {letters}");
    let (keys, sizes): (BTreeSet<&str>, VecDeque<usize>) = ["ebb", "flow", "ebb"].iter().map(|w| (*w, w.len())).unzip();
    println!("{keys:?} {sizes:?}");
    let (ledger, names): (Ledger, Vec<String>) = vec![(5, "five"), (6, "six")].into_iter().map(|(n, s)| (n, s.to_string())).unzip();
    println!("{ledger:?} {names:?}");
    let (index, ends): (BTreeMap<u8, char>, Vec<bool>) = vec![((2, 'b'), true), ((1, 'a'), false)].into_iter().unzip();
    println!("{index:?} {ends:?}");

    println!("{:?}", vec![1, 2].into_iter().chain(Some(5)).chain(None).collect::<Vec<_>>());
    println!("{:?}", [1, 2, 3].iter().zip(Some("only")).collect::<Vec<_>>());
    println!("{:?}", (0..2).chain(Steps(3).map(|n| n as i32)).chain(Ok::<i32, String>(9)).collect::<Vec<i32>>());
}
