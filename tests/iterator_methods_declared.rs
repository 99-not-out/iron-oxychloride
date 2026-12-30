// Everything that an iterator is asked here, as a method and by its path.
use std::collections::{BTreeMap, BTreeSet, HashSet, VecDeque};
use std::cmp::Ordering;

struct Tide {
    level: i32,
    turns: u32,
}

impl Iterator for Tide {
    type Item = i32;
    fn next(&mut self) -> Option<i32> {
        if self.turns == 0 {
            return None;
        }
        self.turns -= 1;
        self.level = -self.level * 2;
        Some(self.level)
    }
}

fn tide() -> Tide {
    Tide { level: 1, turns: 5 }
}

#[derive(Debug, Clone, PartialEq, PartialOrd)]
struct Buoy {
    name: String,
    depth: f64,
}

fn buoys() -> Vec<Buoy> {
    vec![
        Buoy { name: "north".to_string(), depth: 4.5 },
        Buoy { name: "east".to_string(), depth: 2.25 },
        Buoy { name: "reef".to_string(), depth: 9.0 },
    ]
}

fn adaptors() {
    let v = vec![3, 8, 1, 6];
    println!("{:?}", v.iter().map(|x| x * 2).collect::<Vec<i32>>());
    println!("{:?}", v.iter().filter(|x| **x > 2).collect::<Vec<_>>());
    println!("{:?}", v.iter().filter_map(|x| if x % 2 == 0 { Some(x / 2) } else { None }).collect::<Vec<_>>());
    println!("{:?}", v.iter().inspect(|x| print!("<{x}>")).count());
    println!("{:?}", v.iter().enumerate().collect::<Vec<_>>());
    println!("{:?}", v.iter().rev().collect::<Vec<_>>());
    println!("{:?}", v.iter().zip("wxyz".chars()).collect::<Vec<_>>());
    println!("{:?}", v.iter().zip(&v).collect::<Vec<_>>());
    println!("{:?}", v.iter().zip(1..).last());
    println!("{:?}", v.iter().chain(&[9, 9]).collect::<Vec<_>>());
    println!("{:?}", v.clone().into_iter().chain(vec![7]).chain(Some(5)).collect::<Vec<_>>());
    println!("{:?}", v.iter().take(2).collect::<Vec<_>>());
    println!("{:?}", v.iter().skip(2).collect::<Vec<_>>());
    println!("{:?}", v.iter().step_by(3).collect::<Vec<_>>());
    println!("{:?}", v.iter().take_while(|x| **x != 1).collect::<Vec<_>>());
    println!("{:?}", v.iter().skip_while(|x| **x != 1).collect::<Vec<_>>());
    println!("{:?}", v.iter().cloned().collect::<Vec<i32>>());
    println!("{:?}", v.iter().copied().collect::<VecDeque<i32>>());
    println!("{:?}", v.iter().fuse().count());
    println!("{:?}", v.iter().scan(0, |sum, x| { *sum += x; Some(*sum) }).collect::<Vec<_>>());
    println!("{:?}", v.iter().scan(String::new(), |s, x| { s.push_str(&x.to_string()); Some(s.len()) }).collect::<Vec<_>>());
    println!("{:?}", v.iter().map_while(|x| if *x > 2 { Some(x + 1) } else { None }).collect::<Vec<_>>());
    println!("{:?}", v.iter().flat_map(|x| vec![*x; 2]).collect::<Vec<_>>());
    println!("{:?}", v.iter().flat_map(|x| 0..*x).sum::<i32>());
    println!("{:?}", v.iter().flat_map(|x| x.checked_sub(5)).collect::<Vec<_>>());
    println!("{:?}", vec![vec![1, 2], vec![], vec![3]].into_iter().flatten().collect::<Vec<_>>());
    println!("{:?}", vec![vec![1, 2], vec![], vec![3]].iter().flatten().collect::<Vec<_>>());
    println!("{:?}", [Some(1), None, Some(3)].iter().flatten().sum::<i32>());
    println!("{:?}", v.iter().cycle().take(6).collect::<Vec<_>>());
    let mut p = v.iter().peekable();
    while let Some(x) = p.next() {
        if let Some(y) = p.peek() {
            print!("{} ", *y - x);
        }
    }
    println!();
}

fn enders() {
    let v = vec![3, 8, 1, 6];
    let (even, odd): (Vec<i32>, Vec<i32>) = v.iter().partition(|x| *x % 2 == 0);
    println!("{even:?} {odd:?}");
    let (a, b): (Vec<&i32>, Vec<i32>) = v.iter().map(|x| (x, x * x)).unzip();
    println!("{a:?} {b:?}");
    println!("{:?}", v.iter().find_map(|x| if *x > 3 { Some(x * 10) } else { None }));
    println!("{:?}", v.iter().copied().reduce(|a, b| a * 2 + b));
    println!("{:?}", buoys().iter().min_by(|a, b| a.depth.total_cmp(&b.depth)));
    println!("{:?}", buoys().into_iter().max_by(|a, b| a.depth.partial_cmp(&b.depth).unwrap()));
    println!("{} {}", v.iter().eq([3, 8, 1, 6].iter()), v.iter().ne(&[3, 8]));
    println!("{:?} {:?}", v.iter().cmp(&[3, 9]), v.iter().map(|x| *x as f64).partial_cmp([3.0, 8.0]));
    println!("{} {} {} {}", v.iter().lt(&[4]), v.iter().le(&v), v.iter().gt(&[4]), v.iter().ge(&v));
    let mut it = v.iter();
    println!("{:?} {:?} {} {:?}", it.next(), it.next_back(), it.len(), it.nth(1));
    println!("{:?} {:?}", v.iter().nth_back(1), v.iter().count());
    println!("{} {}", v.iter().sum::<i32>(), v.iter().product::<i32>());
    println!("{:?}", v.iter().map(|x| *x as f64 / 2.0).sum::<f64>());
    println!("{:?}", v.iter().fold(String::new(), |s, x| format!("{s}{x}.")));
    println!("{:?}", v.iter().rfold(100, |s, x| s - x));
    v.iter().for_each(|x| print!("{x},"));
    println!();
    println!("{} {}", v.iter().any(|x| *x == 1), v.iter().all(|x| *x == 1));
    println!("{:?} {:?}", v.iter().find(|x| **x > 3), v.iter().rfind(|x| **x > 3));
    println!("{:?} {:?}", v.iter().position(|x| *x == 6), v.iter().rposition(|x| *x > 3));
    println!("{:?} {:?}", v.iter().min(), v.iter().max());
    println!("{:?} {:?}", buoys().iter().min_by_key(|b| b.name.len()), buoys().iter().max_by_key(|b| b.name.clone()));
    println!("{:?}", v.iter().last());
    println!("{:?}", v.iter().rev().skip(1).map(|x| x + 1).rev().collect::<Vec<_>>());
}

fn made_into() {
    let words = ["ebb", "flow", "slack"];
    println!("{}", words.iter().flat_map(|w| w.chars().rev()).collect::<String>());
    println!("{}", words.iter().copied().collect::<String>());
    let set: BTreeSet<usize> = words.iter().map(|w| w.len()).collect();
    println!("{set:?}");
    let map: BTreeMap<&str, usize> = words.iter().map(|w| (*w, w.len())).collect();
    println!("{map:?}");
    let some: Option<Vec<u32>> = "123".chars().map(|c| c.to_digit(10)).collect();
    println!("{some:?}");
    let bad: Result<Vec<i32>, std::num::ParseIntError> = "1 x 3".split(' ').map(|w| w.parse::<i32>()).collect();
    println!("{bad:?}");
    let sum: Option<u32> = "123".chars().map(|c| c.to_digit(10)).sum();
    println!("{sum:?}");
    let product: Result<i32, String> = vec![Ok(2), Err("no".to_string()), Ok(3)].into_iter().product();
    println!("{product:?}");
    let boxed: Box<[i32]> = (1..4).collect();
    println!("{boxed:?}");
    let unique: HashSet<char> = "abca".chars().collect();
    println!("{}", unique.len());
}

fn by_path() {
    let v = vec![3, 8, 1, 6];
    println!("{:?}", Iterator::map(v.iter(), |x| x + 1).collect::<Vec<_>>());
    println!("{:?}", Iterator::collect::<Vec<_>>(Iterator::filter(v.iter(), |x| **x > 2)));
    println!("{:?}", Iterator::sum::<i32>(v.iter()));
    println!("{:?}", Iterator::max(v.iter()));
    println!("{:?}", Iterator::count(tide()));
    println!("{:?}", Iterator::rev(v.iter()).collect::<Vec<_>>());
    let mut it = v.iter();
    println!("{:?} {:?}", Iterator::next(&mut it), Iterator::nth(&mut it, 1));
}

fn of_ones_own() {
    println!("{:?}", tide().map(|x| x + 1).collect::<Vec<_>>());
    println!("{:?}", tide().filter(|x| *x > 0).zip(tide()).collect::<Vec<_>>());
    println!("{:?} {:?} {:?}", tide().sum::<i32>(), tide().max(), tide().min_by_key(|x| x.abs()));
    println!("{:?}", tide().take(2).chain(tide().skip(3)).collect::<Vec<_>>());
    let mut t = tide();
    println!("{:?} {:?}", t.by_ref().take(2).collect::<Vec<_>>(), t.next());
    println!("{:?} {}", t.nth(0), t.count());
    println!("{:?}", tide().cmp(tide()) == Ordering::Equal);
    let mut p = tide().peekable();
    println!("{:?}", p.peek());
    println!("{:?}", p.next());
}

fn ranges() {
    let r = 2..9;
    println!("{:?}", r.clone().step_by(3).collect::<Vec<_>>());
    println!("{:?} {:?} {}", r.clone().rev().next(), r.clone().max(), r.clone().sum::<i32>());
    let mut s = 'a'..='e';
    println!("{:?} {:?} {:?}", s.next(), s.nth(1), s.next_back());
    println!("{:?}", s.collect::<String>());
    println!("{}", (1..=5).map(|x| x * x).filter(|x| x % 2 == 1).fold(0, |a, b| a + b));
    println!("{:?}", (0..5).zip((0..5).rev()).filter(|(a, b)| a < b).collect::<Vec<_>>());
}

fn total<I: Iterator<Item = i32>>(it: I) -> i32 {
    it.map(|x| x + 1).filter(|x| *x > 1).sum()
}

fn first_two<I>(it: &mut I) -> Vec<I::Item>
where
    I: Iterator,
{
    it.take(2).collect()
}

fn longest<'a>(it: impl Iterator<Item = &'a str>) -> Option<&'a str> {
    it.max_by_key(|s| s.len())
}

fn boxed(n: i32) -> Box<dyn Iterator<Item = i32>> {
    if n > 2 { Box::new((0..n).rev()) } else { Box::new(std::iter::once(n)) }
}

fn handed() {
    println!("{} {}", total(tide()), total(vec![1, 2].into_iter()));
    let mut it = 1..6;
    println!("{:?} {:?}", first_two(&mut it), it.next());
    println!("{:?}", longest(["a", "abc", "ab"].iter().copied()));
    println!("{:?} {:?}", boxed(4).map(|x| x * 3).collect::<Vec<_>>(), boxed(1).collect::<Vec<_>>());
    let mut b = boxed(5);
    println!("{:?} {:?}", b.next(), b.by_ref().take(2).collect::<Vec<_>>());
    println!("{:?}", b.last());
}

fn main() {
    adaptors();
    enders();
    made_into();
    by_path();
    of_ones_own();
    ranges();
    handed();
}
