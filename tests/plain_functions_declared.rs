// Each function of std::mem, std::hint, std::iter and std::cmp, called by its
// path and as a value, of numbers, of what is held in place and of what has
// something done to it when it is dropped.

use std::cell::Cell;
use std::cmp::{self, Ordering, Reverse};
use std::collections::{BTreeMap, HashMap};
use std::hint::{self, black_box};
use std::iter;
use std::mem::{self, size_of, size_of_val};
use std::rc::Rc;

struct Buoy {
    name: String,
    log: Rc<Cell<u32>>,
}

impl Drop for Buoy {
    fn drop(&mut self) {
        self.log.set(self.log.get() + 1);
        println!("sunk: {}", self.name);
    }
}

#[derive(Debug, Default, Clone, PartialEq)]
struct Berth {
    ship: Option<String>,
    depth: f32,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Knot {
    turns: u8,
    name: &'static str,
}

#[repr(C)]
struct Packed {
    a: u8,
    b: u32,
}

fn buoy(name: &str, log: &Rc<Cell<u32>>) -> Buoy {
    Buoy { name: name.to_string(), log: Rc::clone(log) }
}

fn places() {
    let (mut a, mut b) = (3, 4);
    mem::swap(&mut a, &mut b);
    println!("{a} {b} {}", mem::replace(&mut a, 9));
    println!("{}", mem::take(&mut a));
    println!("{a}");
    let mut names = vec!["ebb".to_string(), "neap".to_string()];
    let first = mem::take(&mut names[0]);
    println!("{first:?} {names:?}");
    println!("{:?} {:?}", mem::replace(&mut names[1], "flow".into()), names);
    let (left, right) = names.split_at_mut(1);
    mem::swap(&mut left[0], &mut right[0]);
    println!("{names:?} {:?} {names:?}", names.len());
    let taken = mem::take(&mut names);
    println!("{} {}", taken.len(), names.len());
    let mut berth = Berth { ship: Some("Ida".to_string()), depth: 2.5 };
    println!("{:?} {:?}", mem::take(&mut berth.ship), berth);
    println!("{:?} {:?}", mem::replace(&mut berth, Berth { ship: None, depth: 1.0 }), berth.depth);
    println!("{:?} {:?}", mem::take(&mut berth), berth);
    let mut counts = HashMap::from([("a", 1)]);
    println!("{} {}", mem::take(&mut counts).len(), counts.len());
    let mut slot = Some(5);
    println!("{:?} {:?}", mem::replace(&mut slot, None), slot);
    let mut flags = [true, false];
    let (x, y) = flags.split_at_mut(1);
    mem::swap(&mut x[0], &mut y[0]);
    println!("{flags:?}");
}

fn dropped() {
    let log = Rc::new(Cell::new(0));
    let mut one = buoy("one", &log);
    mem::drop(buoy("two", &log));
    drop(mem::replace(&mut one, buoy("three", &log)));
    println!("{} {}", one.name, log.get());
    let mut four = buoy("four", &log);
    mem::swap(&mut one, &mut four);
    drop(one);
    println!("{} {}", four.name, log.get());
    let many = vec![buoy("five", &log), buoy("six", &log)];
    many.into_iter().for_each(drop);
    println!("{}", log.get());
    drop(7);
    let line: Vec<Buoy> = iter::once(buoy("seven", &log)).chain(iter::empty()).collect();
    println!("{} {}", line.len(), log.get());
    let shared = black_box(four);
    println!("{}", shared.name);
}

fn sizes() {
    println!("{} {} {}", size_of::<u8>(), size_of::<u64>(), mem::size_of::<char>());
    println!("{} {}", mem::align_of::<u16>(), mem::align_of_val(&1.5f64));
    println!("{} {}", size_of_val(&7u16), size_of_val(&[1u32, 2, 3]));
    println!("{} {}", size_of_val("tide"), size_of_val(&[1u16, 2, 3][1..]));
    println!("{} {}", size_of::<Packed>(), size_of::<(u8, u32)>());
    println!("{} {}", size_of::<&u8>(), size_of::<Option<Box<u8>>>());
    println!("{}", size_of::<[u16; 4]>() / size_of::<u16>());
    println!("{:?}", [size_of::<u8>, size_of::<u32>].map(|size| size()));
}

fn made() {
    println!("{:?}", iter::once(3).chain(iter::once(4)).collect::<Vec<i32>>());
    println!("{:?} {}", iter::empty::<u8>().next(), iter::empty::<String>().count());
    println!("{:?}", iter::repeat("ha").take(3).collect::<String>());
    println!("{:?}", iter::repeat(vec![1]).take(2).collect::<Vec<_>>());
    println!("{:?}", iter::repeat_n(String::from("ho"), 3).collect::<Vec<_>>().concat());
    let mut next = 1;
    let doubled = iter::repeat_with(|| {
        next *= 2;
        next
    });
    println!("{:?}", doubled.take(4).collect::<Vec<u32>>());
    let mut left = 3;
    let down = iter::from_fn(move || {
        left -= 1;
        (left >= 0).then_some(left)
    });
    println!("{:?}", down.collect::<Vec<_>>());
    println!("{:?}", iter::successors(Some(1u8), |n| n.checked_mul(6)).collect::<Vec<_>>());
    let text = iter::successors(Some("abc"), |s| s.strip_prefix(char::is_alphabetic).filter(|s| !s.is_empty()));
    println!("{:?}", text.collect::<Vec<_>>());
    println!("{:?}", iter::zip([1, 2, 3], ["a", "b"]).collect::<Vec<_>>());
    println!("{:?}", iter::zip(&[1, 2], vec!["a", "b"]).rev().collect::<BTreeMap<_, _>>());
    println!("{:?}", [1, 2].map(iter::once).map(|mut it| it.next()));
}

fn ordered() {
    println!("{} {} {}", cmp::max(3, 8), cmp::min(3u8, 8), cmp::max('a', 'b'));
    println!("{} {}", cmp::max("ebb", "flow"), cmp::min("ebb".to_string(), "flow".to_string()));
    let (a, b) = (Knot { turns: 1, name: "reef" }, Knot { turns: 2, name: "bend" });
    println!("{:?} {:?}", cmp::max(&a, &b).name, cmp::min(&a, &b).name);
    println!("{:?}", cmp::max(a.clone(), b.clone()));
    println!("{:?}", cmp::max(Reverse(1), Reverse(2)).0);
    println!("{:?} {:?}", cmp::max((1, "b"), (1, "a")), cmp::min([2, 1], [1, 9]));
    println!("{:?} {:?}", [4, 9, 2].into_iter().reduce(cmp::max), [4, 9, 2].into_iter().fold(5, cmp::min));
    println!("{:?}", cmp::max_by(1.5, 0.5, |a: &f64, b| a.total_cmp(b)));
    println!("{:?}", cmp::max(Ordering::Less, Ordering::Greater));
    println!("{:?} {}", cmp::max(Some(1), None), cmp::max(true, false));
}

fn main() {
    places();
    dropped();
    sizes();
    made();
    ordered();
    println!("{} {}", black_box(5) + 1, hint::black_box("as it was"));
    hint::spin_loop();
    println!("{:?}", [1, 2].map(black_box));
}
