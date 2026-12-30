// The order that a derive writes, over whatever the fields are: a type with
// an order of its own behind an Rc, a Box, a RefCell or a Cell, in a tuple, an
// Option, a set or a row; the variants of an enum with their fields; a float
// that may be no number. And such types as the keys of maps and sets that
// are themselves keys, in a heap, and behind a `&mut`.

use std::cell::{Cell, RefCell};
use std::cmp::{Ordering, Reverse};
use std::collections::{BTreeMap, BTreeSet, BinaryHeap, HashMap, VecDeque, LinkedList};
use std::rc::Rc;

// Ordered by weight alone; the label is no part of it.
#[derive(Debug, Clone)]
struct Crate {
    label: String,
    weight: u32,
}

impl PartialEq for Crate {
    fn eq(&self, other: &Crate) -> bool {
        self.weight == other.weight
    }
}
impl Eq for Crate {}
impl PartialOrd for Crate {
    fn partial_cmp(&self, other: &Crate) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Crate {
    fn cmp(&self, other: &Crate) -> Ordering {
        self.weight.cmp(&other.weight)
    }
}

// Compared with a bare number as well.
impl PartialEq<u32> for Crate {
    fn eq(&self, other: &u32) -> bool {
        self.weight == *other
    }
}
impl PartialOrd<u32> for Crate {
    fn partial_cmp(&self, other: &u32) -> Option<Ordering> {
        self.weight.partial_cmp(other)
    }
}

fn crate_of(label: &str, weight: u32) -> Crate {
    Crate { label: label.to_string(), weight }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
enum Hold {
    Aft(Crate),
    Mid { low: Crate, high: Crate },
    Empty,
    Fore(Vec<Crate>, char),
}

#[derive(Debug, Clone, PartialEq, PartialOrd)]
enum Reading<T> {
    Missing,
    One(T),
    Span(T, T),
}

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord, Clone, Copy)]
struct Stamp(u16, u8);

#[derive(Debug, PartialEq, PartialOrd)]
struct Sample {
    at: Stamp,
    level: Option<f64>,
    notes: Vec<f32>,
}

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord)]
struct Manifest {
    shared: Rc<Crate>,
    boxed: Box<Crate>,
    cell: RefCell<Crate>,
    small: Cell<Stamp>,
    pair: (Crate, u8),
    maybe: Option<Box<Crate>>,
    kept: BTreeSet<Crate>,
    row: VecDeque<Crate>,
}

fn manifest(w: u32) -> Manifest {
    Manifest {
        shared: Rc::new(crate_of("s", 1)),
        boxed: Box::new(crate_of("b", 2)),
        cell: RefCell::new(crate_of("c", 3)),
        small: Cell::new(Stamp(4, 4)),
        pair: (crate_of("p", 5), 5),
        maybe: Some(Box::new(crate_of("m", 6))),
        kept: [crate_of("k", 7)].into_iter().collect(),
        row: VecDeque::from(vec![crate_of("r", w)]),
    }
}

fn through_places(a: &mut Crate, b: &mut Crate, n: &mut u32, held: &mut Option<Crate>) {
    println!("{:?} {} {}", (*a).cmp(b), *a < *b, a.weight < *n);
    println!("{:?} {:?}", (*a).partial_cmp(b), (*n).cmp(&mut 3));
    println!("{:?} {}", (*held).cmp(&mut Some(crate_of("x", 2))), *held > None);
    println!("{:?} {:?}", (*a).clone().max(b.clone()).label, (*a).clone().min(b.clone()).label);
}

fn main() {
    let (light, heavy, also) = (crate_of("light", 2), crate_of("heavy", 9), crate_of("also", 2));
    println!("{} {} {} {}", light < heavy, light >= also, light < 3, heavy > 3u32);
    println!("{:?} {:?}", light.partial_cmp(&9), light.cmp(&also));
    println!("{:?}", light.cmp(&also).then(heavy.cmp(&light)).reverse());
    println!("{:?}", light.cmp(&also).then_with(|| also.label.cmp(&light.label)));
    println!("{:?} {:?}", light.clone().max(also.clone()).label, light.clone().min(also.clone()).label);
    println!("{:?} {:?}", std::cmp::max(&light, &also).label, std::cmp::min(&light, &also).label);

    let holds = vec![
        Hold::Aft(crate_of("a", 1)),
        Hold::Mid { low: crate_of("b", 1), high: crate_of("c", 4) },
        Hold::Empty,
        Hold::Fore(vec![crate_of("d", 3)], 'q'),
        Hold::Mid { low: crate_of("e", 1), high: crate_of("f", 2) },
        Hold::Fore(vec![crate_of("g", 3)], 'b'),
        Hold::Fore(vec![], 'z'),
    ];
    let mut sorted = holds.clone();
    sorted.sort();
    println!("{:?}", sorted);
    println!("{:?} {:?}", holds.iter().max(), holds.iter().min());
    println!("{} {} {:?}", holds[0] > holds[2], holds[1] < holds[4], holds[3].cmp(&holds[5]));
    println!("{:?}", holds[1].partial_cmp(&holds[4]));

    let nan = f32::NAN;
    println!("{:?} {:?}", Reading::One(1.5).partial_cmp(&Reading::One(nan)), Reading::Missing.partial_cmp(&Reading::One(nan)));
    println!("{:?} {}", Reading::Span(1.0, nan).partial_cmp(&Reading::Span(0.5, nan)), Reading::Span(1.0, nan) < Reading::Span(1.0, nan));
    println!("{:?} {}", Reading::One("b").partial_cmp(&Reading::Span("a", "z")), Reading::One(light.clone()) <= Reading::One(also.clone()));
    let first = Sample { at: Stamp(1, 2), level: Some(0.5), notes: vec![1.0, 2.0] };
    let second = Sample { at: Stamp(1, 2), level: Some(0.5), notes: vec![1.0, nan] };
    let third = Sample { at: Stamp(1, 2), level: None, notes: vec![nan] };
    println!("{:?} {:?} {:?}", first.partial_cmp(&second), first.partial_cmp(&third), second.partial_cmp(&second));
    println!("{} {} {}", first < second, first > third, Stamp(2, 0) > Stamp(1, 200));
    println!("{:?} {:?}", vec![vec![1.0, nan]].partial_cmp(&vec![vec![1.0, 2.0]]), vec![vec![0.0, nan]] < vec![vec![1.0, 2.0]]);

    let (one, two) = (manifest(1), manifest(2));
    println!("{:?} {} {:?}", one.cmp(&two), one < two, one.partial_cmp(&one));
    let mut a = light.clone();
    let mut b = heavy.clone();
    let mut n = 4;
    let mut held = Some(crate_of("held", 2));
    through_places(&mut a, &mut b, &mut n, &mut held);

    let shared = Rc::new(heavy.clone());
    println!("{} {:?} {:?}", Rc::new(light.clone()) < shared, shared.cmp(&Rc::new(also.clone())), Some(&light).cmp(&Some(&heavy)));
    println!("{:?}", Rc::new(RefCell::new(light.clone())).partial_cmp(&Rc::new(RefCell::new(heavy.clone()))));

    let mut keyed: BTreeMap<(Crate, String), u8> = BTreeMap::new();
    keyed.insert((crate_of("x", 3), "b".into()), 1);
    keyed.insert((crate_of("y", 3), "a".into()), 2);
    keyed.insert((crate_of("z", 1), "c".into()), 3);
    keyed.insert((crate_of("w", 3), "b".into()), 4);
    println!("{:?}", keyed.iter().map(|((c, s), v)| (c.label.as_str(), s.as_str(), *v)).collect::<Vec<_>>());
    let nested: BTreeMap<Option<Crate>, BTreeSet<Reverse<Crate>>> = [
        (Some(crate_of("n", 5)), [Reverse(crate_of("a", 1)), Reverse(crate_of("b", 8))].into_iter().collect()),
        (None, BTreeSet::new()),
        (Some(crate_of("m", 5)), [Reverse(crate_of("c", 2))].into_iter().collect()),
    ]
    .into_iter()
    .collect();
    println!("{:?}", nested.iter().map(|(k, v)| (k.as_ref().map(|c| c.label.clone()), v.iter().map(|r| r.0.weight).collect::<Vec<_>>())).collect::<Vec<_>>());
    let by_set: BTreeSet<BTreeSet<Crate>> = [
        [crate_of("a", 3), crate_of("b", 1)].into_iter().collect(),
        [crate_of("c", 2)].into_iter().collect::<BTreeSet<Crate>>(),
        [crate_of("d", 1), crate_of("e", 3), crate_of("f", 3)].into_iter().collect(),
    ]
    .into_iter()
    .collect();
    println!("{:?}", by_set.iter().map(|s| s.iter().map(|c| c.weight).collect::<Vec<_>>()).collect::<Vec<_>>());
    let mut counts: HashMap<&str, Vec<Crate>> = HashMap::new();
    counts.entry("k").or_default().extend([heavy.clone(), light.clone()]);
    counts.get_mut("k").unwrap().sort_by(|a, b| b.cmp(a));
    println!("{:?}", counts["k"].iter().map(|c| c.weight).collect::<Vec<_>>());

    let mut frontier = BinaryHeap::new();
    for (cost, node) in [(7, 'a'), (2, 'b'), (2, 'c'), (9, 'd')] {
        frontier.push(Reverse((crate_of("", cost), node)));
    }
    print!("frontier:");
    while let Some(Reverse((c, node))) = frontier.pop() {
        print!(" {}{}", c.weight, node);
    }
    println!();
    let mut list: LinkedList<Crate> = LinkedList::new();
    list.push_back(heavy.clone());
    list.push_front(light.clone());
    let other: LinkedList<Crate> = [also.clone(), heavy.clone()].into_iter().collect();
    println!("{:?} {} {:?}", list.cmp(&other), list < other, list.iter().max().map(|c| &c.label));
    let mut rows = vec![vec![heavy.clone()], vec![light.clone(), heavy.clone()], vec![also.clone()]];
    rows.sort_by(|a, b| a.partial_cmp(b).unwrap());
    println!("{:?}", rows.iter().map(|r| r.iter().map(|c| c.label.as_str()).collect::<Vec<_>>()).collect::<Vec<_>>());
    rows.sort_by_key(|row| Reverse(row.len()));
    println!("{:?}", rows.iter().map(|r| r.len()).collect::<Vec<_>>());
    println!("{:?}", rows.iter().flatten().max_by(|a, b| a.partial_cmp(b).unwrap()).map(|c| &c.label));
    println!("{:?}", rows.iter().flatten().min_by_key(|c| (Reverse(c.weight), c.label.len())).map(|c| &c.label));
    let words = ["pear", "fig", "apple"];
    println!("{:?} {:?}", words.iter().max_by_key(|w| w.len()), words.iter().map(|w| (w.len(), *w)).min());
    println!("{} {}", ("a", Hold::Empty) < ("a", Hold::Aft(light.clone())), [Some(Hold::Empty)] > [None]);
    println!("{:?}", Ok::<Crate, Hold>(light.clone()).partial_cmp(&Err(Hold::Empty)));
    println!("{:?}", Err::<u8, Hold>(Hold::Empty).cmp(&Err(Hold::Aft(heavy.clone()))));
    println!("{}", matches!(light.partial_cmp(&heavy), Some(Ordering::Less)));
}
