// The order of a type that says for itself what it is, wherever a value of
// the type is held: in a struct that derives its order, generic or not,
// behind an Rc, a Box or a RefCell, and in whatever of the library keeps
// things in order or picks the greatest. And what has no order of all its
// values: a float that is no number, wherever it is.

use std::cell::RefCell;
use std::cmp::{self, Ordering, Reverse};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, VecDeque};
use std::rc::Rc;

// Rungs of a ladder, numbered from the foot: their order is that of the numbers.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Rung {
    Top = 9,
    Middle = 5,
    Foot = 1,
}

// The same words as the library's Ordering, the other way about.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Swell {
    Greater,
    Equal,
    Less,
}

// A sounding may be no number, and then it has no place among the others.
#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
enum Depth {
    Shoal,
    Sounded(f64),
    Deep,
}

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
struct Fix {
    north: f64,
    east: f64,
}

// How far off the line a mark lies, in cables: to port of it, to starboard,
// or on it. Which side is no part of the order, and a mark that is on the
// line comes before every other, though it is written last.
#[derive(Debug, Clone, Copy)]
enum Offset {
    Port(u8),
    Starboard(u8),
    On,
}

impl Offset {
    fn cables(&self) -> u8 {
        match self {
            Offset::Port(n) | Offset::Starboard(n) => *n,
            Offset::On => 0,
        }
    }
}

fn off(cables: i32) -> Offset {
    if cables < 0 {
        Offset::Port(-cables as u8)
    } else if cables > 0 {
        Offset::Starboard(cables as u8)
    } else {
        Offset::On
    }
}

impl PartialEq for Offset {
    fn eq(&self, other: &Offset) -> bool {
        self.cables() == other.cables()
    }
}

impl Eq for Offset {}

impl Ord for Offset {
    fn cmp(&self, other: &Offset) -> Ordering {
        self.cables().cmp(&other.cables())
    }
}

impl PartialOrd for Offset {
    fn partial_cmp(&self, other: &Offset) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Pair<T> {
    first: T,
    second: T,
}

#[derive(Debug, Default)]
struct Chart {
    seen: BTreeSet<Offset>,
    named: BTreeMap<Offset, &'static str>,
}

fn offsets(numbers: &[i32]) -> Vec<Offset> {
    numbers.iter().map(|&n| off(n)).collect()
}

fn greatest<T: Ord>(row: &[T]) -> Option<&T> {
    row.iter().max()
}

fn in_order<T: Ord + Clone>(row: &[T]) -> Vec<T> {
    let mut sorted = row.to_vec();
    sorted.sort();
    sorted
}

fn distinct<T: Ord + Clone>(row: &[T]) -> usize {
    row.iter().cloned().collect::<BTreeSet<T>>().len()
}

fn written_numbers() {
    let mut rungs = vec![Rung::Top, Rung::Foot, Rung::Middle];
    rungs.sort();
    println!("{:?} {} {:?}", rungs, Rung::Top < Rung::Foot, Rung::Top.cmp(&Rung::Middle));
    println!("{:?} {:?}", rungs.iter().max(), Rung::Foot.max(Rung::Top));
    let ladder: BTreeSet<Rung> = [Rung::Top, Rung::Foot, Rung::Middle].into_iter().collect();
    println!("{:?} {:?}", ladder, ladder.first());
    println!("{:?}", [Rung::Top as u8, Rung::Middle as u8, Rung::Foot as u8]);
}

fn shared_words() {
    let mut swells = vec![Swell::Less, Swell::Greater, Swell::Equal];
    swells.sort();
    println!("{:?} {}", swells, Swell::Greater < Swell::Less);
    let mut orders = vec![Ordering::Greater, Ordering::Less, Ordering::Equal];
    orders.sort();
    println!("{:?} {} {:?}", orders, Ordering::Less < Ordering::Greater, Ordering::Less.cmp(&Ordering::Greater));
    println!("{:?} {:?}", orders.iter().max(), (Ordering::Less, 1).cmp(&(Ordering::Greater, 0)));
    println!("{} {}", Some(Ordering::Greater) > Some(Ordering::Less), vec![Ordering::Less] < vec![Ordering::Equal]);
    let kept: BTreeSet<Ordering> = orders.iter().rev().copied().collect();
    println!("{:?} {:?}", kept, cmp::max(Ordering::Less, Ordering::Equal));
    let mut heap = BinaryHeap::from(vec![Ordering::Equal, Ordering::Greater, Ordering::Less]);
    println!("{:?} {:?}", heap.pop(), heap.pop());
    println!("{:?} {:?}", (Swell::Less, Ordering::Less).max((Swell::Less, Ordering::Greater)), swells.iter().min());
}

fn no_order() {
    let nan = f64::NAN;
    println!(
        "{:?} {:?} {:?}",
        Depth::Sounded(2.0).partial_cmp(&Depth::Sounded(nan)),
        Depth::Shoal.partial_cmp(&Depth::Sounded(nan)),
        Depth::Sounded(3.5).partial_cmp(&Depth::Sounded(1.0))
    );
    println!("{} {}", Depth::Sounded(1.0) < Depth::Deep, Depth::Sounded(nan) <= Depth::Sounded(nan));
    let here = Fix { north: 1.0, east: 2.0 };
    println!(
        "{:?} {:?} {:?}",
        here.partial_cmp(&Fix { north: 1.0, east: nan }),
        here.partial_cmp(&Fix { north: 0.5, east: nan }),
        here.partial_cmp(&Fix { north: nan, east: 0.0 })
    );
    println!("{} {} {}", here < Fix { north: 1.0, east: 2.5 }, here >= here, here > Fix { north: 1.0, east: nan });
    println!("{:?} {:?}", (1.0, 2).partial_cmp(&(nan, 1)), (1.0, 2).partial_cmp(&(1.0, 1)));
    println!("{:?} {:?}", vec![1.0, nan].partial_cmp(&vec![1.0, 2.0]), vec![0.5, nan].partial_cmp(&vec![1.0, 2.0]));
    println!("{:?} {:?}", Some(nan).partial_cmp(&Some(1.0)), Some(nan).partial_cmp(&None));
    println!("{} {} {}", vec![1.0, nan] <= vec![1.0, 2.0], (1.0, nan) >= (1.0, nan), vec![0.5, nan] < vec![1.0, 2.0]);
    println!("{} {}", [nan, 1.0] < [nan, 2.0], Some((2.0, nan)) > Some((1.0, nan)));
    let fixes = vec![here, Fix { north: 0.0, east: 9.0 }];
    println!("{:?}", fixes.iter().copied().fold(here, |least, fix| if fix < least { fix } else { least }));
    println!("{:?}", vec![Depth::Deep, Depth::Shoal].iter().partial_cmp(vec![Depth::Deep, Depth::Sounded(nan)].iter()));
}

fn held() {
    let (near, far, port, on) = (off(1), off(-7), off(-1), off(0));
    println!("{} {} {:?}", near < far, near == port, far.cmp(&near));
    println!("{} {} {:?} {:?}", on < near, on >= port, on.cmp(&far), far.partial_cmp(&on));
    let pair = Pair { first: near, second: far };
    let other = Pair { first: port, second: off(4) };
    println!("{:?} {} {:?}", pair.cmp(&other), pair > other, pair.partial_cmp(&other));
    let third = Pair { first: on, second: far };
    println!("{:?} {}", in_order(&[pair.clone(), other.clone(), third.clone()]), third < other);
    println!("{:?} {}", Rc::new(far).cmp(&Rc::new(near)), Rc::new(on) < Rc::new(far));
    println!("{:?} {:?}", Rc::new(far).max(Rc::new(near)), Box::new(far).min(Box::new(near)));
    println!("{:?}", RefCell::new(far).partial_cmp(&RefCell::new(near)));
    println!("{:?} {:?} {:?}", Some(on).max(Some(near)), Some(far).cmp(&None), Some(on).cmp(&Some(port)));
    let mut pairs = vec![(far, 1u8), (port, 2), (near, 1), (off(3), 0), (on, 3)];
    pairs.sort();
    println!("{:?}", pairs);
    let mut rows = vec![offsets(&[2, 9]), offsets(&[-2, 3]), offsets(&[1]), offsets(&[0, 5])];
    rows.sort();
    println!("{:?} {}", rows, [far, near] > [far, port]);
    let deque: VecDeque<Offset> = offsets(&[0, -5]).into();
    println!("{} {:?}", deque < VecDeque::from(offsets(&[-1, 6])), deque.iter().max());
    println!("{:?} {:?}", greatest(&offsets(&[2, -8, 5])), greatest(&[(near, 2), (port, 3)]));
    println!("{} {}", distinct(&offsets(&[1, -1, 0, 2, -2, 0])), distinct(&[Some(far), None, Some(off(7))]));
}

fn turned_round() {
    let mut turned = vec![Reverse(off(2)), Reverse(off(-9)), Reverse(off(0)), Reverse(off(4))];
    turned.sort();
    println!("{:?}", turned);
    println!("{} {:?}", Reverse(off(2)) < Reverse(off(-9)), Reverse(off(2)).cmp(&Reverse(off(-9))));
    let mut nearest = BinaryHeap::new();
    for n in [5, -2, 0, 8, -1] {
        nearest.push(Reverse(off(n)));
    }
    println!("{:?} {:?}", nearest.peek(), nearest.len());
    print!("popped:");
    while let Some(Reverse(next)) = nearest.pop() {
        print!(" {:?}", next);
    }
    println!();
    let mut row = offsets(&[3, -8, 0, 1, 5]);
    row.sort_by_key(|&offset| Reverse(offset));
    println!("{:?} {:?}", row, row.iter().map(|&o| Reverse(o)).max());
    let turned: BTreeSet<Reverse<Offset>> = row.iter().map(|&o| Reverse(o)).collect();
    println!("{:?}", turned.iter().map(|r| r.0).collect::<Vec<_>>());
}

fn picked() {
    let row = offsets(&[4, -9, 0, 2, 9, -2]);
    println!("{:?} {:?}", row.iter().max(), row.iter().min());
    println!("{:?} {:?}", row.iter().copied().max(), row.iter().rev().min());
    println!("{:?} {:?} {:?}", cmp::max(off(3), off(-5)), cmp::min(off(3), off(-5)), cmp::min(off(-5), off(0)));
    println!("{:?} {:?}", off(-12).clamp(off(1), off(6)), off(0).clamp(off(1), off(6)));
    println!("{:?} {:?}", off(3).max(off(-3)), off(3).min(off(-3)));
    let pairs = vec![(off(1), 'a'), (off(-6), 'b'), (off(0), 'd'), (off(6), 'c')];
    println!("{:?} {:?}", pairs.iter().max_by_key(|pair| pair.0), pairs.iter().min_by_key(|pair| pair.0));
    println!("{:?} {:?}", pairs.iter().max(), pairs.iter().map(|pair| pair.0).min());
    let mut sorted = row.clone();
    sorted.sort_unstable();
    println!("{:?} {:?} {:?}", sorted, sorted.binary_search(&off(-4)), sorted.binary_search(&off(5)));
    println!("{:?} {:?}", sorted.binary_search(&off(0)), offsets(&[1, 3]).binary_search(&off(0)));
    let mut by_key = pairs.clone();
    by_key.sort_by_key(|pair| Reverse(pair.0));
    println!("{:?}", by_key);
    by_key.sort_unstable_by_key(|pair| (pair.0, Reverse(pair.1)));
    println!("{:?}", by_key);
    println!(
        "{:?} {} {:?}",
        row.iter().cmp(sorted.iter()),
        row.iter().lt(sorted.iter()),
        row.iter().partial_cmp(row.iter().rev())
    );
    println!("{} {}", row.iter().ge(row.iter()), offsets(&[1, 2]).iter().le(offsets(&[-1, -3]).iter()));
}

fn kept_in_order() {
    let mut named: BTreeMap<Offset, &str> = BTreeMap::new();
    for (n, name) in [(4, "four"), (-1, "one"), (-4, "four again"), (9, "nine"), (0, "none")] {
        named.insert(off(n), name);
    }
    println!("{:?}", named);
    println!("{:?} {:?} {}", named.get(&off(-9)), named.get(&off(2)), named.contains_key(&off(1)));
    println!("{:?} {:?}", named.first_key_value(), named.last_key_value());
    println!("{:?}", named.range(off(-1)..off(9)).collect::<Vec<_>>());
    println!("{:?}", named.range(off(2)..).map(|(key, _)| key).collect::<Vec<_>>());
    *named.entry(off(-9)).or_insert("new") = "nine again";
    named.entry(off(6)).or_insert("six");
    println!("{:?} {:?}", named.keys().collect::<Vec<_>>(), named.values().collect::<Vec<_>>());
    let mut copy = named.clone();
    copy.insert(off(-6), "six again");
    copy.insert(off(5), "five");
    println!("{:?} {}", copy.keys().collect::<Vec<_>>(), copy == named);
    let far = copy.split_off(&off(-5));
    println!("{:?} {:?}", copy.len(), far.keys().collect::<Vec<_>>());
    println!("{:?} {:?}", copy.pop_first(), copy.pop_last());
    println!("{:?} {:?}", copy.remove(&off(-1)), copy);
    let made: BTreeMap<Offset, u8> = [(off(3), 1), (off(-2), 2), (off(0), 4), (off(-3), 3)].into_iter().collect();
    let from = BTreeMap::from([(off(3), 1), (off(0), 4), (off(-2), 2), (off(-3), 3)]);
    println!("{:?} {} {:?}", made, made == from, made.cmp(&from));
    let mut grown = made.clone();
    grown.extend([(off(2), 9), (off(1), 0)]);
    println!("{:?} {}", grown, grown < made);

    let low: BTreeSet<Offset> = offsets(&[3, -1, 1, 0, 2]).into_iter().collect();
    let high = BTreeSet::from([off(-2), off(5), off(0), off(-3)]);
    println!("{:?} {:?} {:?}", low, low.first(), high.last());
    println!("{:?}", low.union(&high).collect::<Vec<_>>());
    println!("{:?}", low.intersection(&high).collect::<Vec<_>>());
    println!("{:?}", high.difference(&low).collect::<Vec<_>>());
    println!("{:?}", low.symmetric_difference(&high).collect::<Vec<_>>());
    println!("{:?} {:?}", &low | &high, &low - &high);
    println!("{} {}", low.is_subset(&high), low.contains(&off(-3)));
    println!("{:?} {:?}", low.iter().rev().collect::<Vec<_>>(), low.range(off(2)..).collect::<Vec<_>>());
    let pairs: BTreeSet<(Offset, u8)> = [(off(2), 1), (off(-2), 0), (off(0), 7), (off(1), 5)].into_iter().collect();
    println!("{:?} {:?}", pairs, low.cmp(&high));

    let mut chart = Chart::default();
    for n in [5, -5, 0, -2] {
        chart.seen.insert(off(n));
        chart.named.insert(off(n), "seen");
    }
    println!("{:?}", chart);
}

fn greatest_first() {
    let mut heap: BinaryHeap<Offset> = BinaryHeap::new();
    for n in [2, -7, 0, 4, -1] {
        heap.push(off(n));
    }
    println!("{:?} {}", heap.peek(), heap.len());
    println!("{:?} {:?}", heap.pop(), heap.pop());
    heap.extend(offsets(&[-9, 0, 3]));
    let mut more = BinaryHeap::from(offsets(&[6, -5]));
    heap.append(&mut more);
    println!("{:?} {}", heap.peek(), more.is_empty());
    heap.retain(|offset| offset.cables() != 6);
    println!("{:?}", heap.clone().into_sorted_vec());
    let collected: BinaryHeap<(Offset, char)> =
        [(off(1), 'a'), (off(-3), 'b'), (off(0), 'd'), (off(3), 'c')].into_iter().collect();
    println!("{:?}", collected.into_sorted_vec());
    print!("drained:");
    while let Some(next) = heap.pop() {
        print!(" {:?}", next);
    }
    println!();
}

fn main() {
    written_numbers();
    shared_words();
    no_order();
    held();
    turned_round();
    picked();
    kept_in_order();
    greatest_first();
}
