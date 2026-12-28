// A `for` over the places of a row: `for x in row.iter_mut()` and
// `for x in &mut row`, where each `x` says where an item is kept. What the
// body does through `x` is done to the item where it lies, and a place that
// the body hands on, or keeps, is a place still.

use std::collections::{BTreeMap, VecDeque};
use std::rc::Rc;

#[derive(Debug, Clone, Copy, PartialEq)]
enum Temper {
    Raw,
    Cast(u8),
    Tuned { cents: i8 },
}

impl Temper {
    fn work(&mut self) {
        *self = match *self {
            Temper::Raw => Temper::Cast(1),
            Temper::Cast(times) if times < 2 => Temper::Cast(times + 1),
            Temper::Cast(_) => Temper::Tuned { cents: -3 },
            Temper::Tuned { cents } => Temper::Tuned { cents: cents + 1 },
        };
    }
}

trait Voice {
    fn name(&self) -> String;
    fn strike(&mut self) -> u32;
}

struct Treble {
    rung: u32,
}

struct Tenor {
    rung: u32,
    weight: u32,
}

impl Voice for Treble {
    fn name(&self) -> String {
        format!("treble({})", self.rung)
    }
    fn strike(&mut self) -> u32 {
        self.rung += 1;
        self.rung
    }
}

impl Voice for Tenor {
    fn name(&self) -> String {
        format!("tenor({} of {})", self.rung, self.weight)
    }
    fn strike(&mut self) -> u32 {
        self.rung += 2;
        self.rung * self.weight
    }
}

fn recast(slot: &mut Box<dyn Voice>) {
    *slot = Box::new(Tenor { rung: 0, weight: 2 });
}

struct Ring {
    weights: Vec<u32>,
    cracked: [bool; 4],
}

impl Ring {
    fn lighten(&mut self, by: u32) -> u32 {
        let mut shed = 0;
        for weight in self.weights.iter_mut() {
            if *weight > by {
                *weight -= by;
                shed += by;
            }
        }
        for flaw in &mut self.cracked {
            *flaw = !*flaw;
        }
        shed
    }
}

fn raise(weight: &mut u32) {
    *weight += 100;
}

fn raise_all<T: Copy + std::ops::AddAssign>(row: &mut [T], by: T) {
    for item in row.iter_mut() {
        *item += by;
    }
}

fn first_over(row: &mut Vec<i64>, limit: i64) -> Option<usize> {
    let mut at = 0;
    for n in row.iter_mut() {
        *n *= 2;
        if *n > limit {
            return Some(at);
        }
        at += 1;
    }
    None
}

fn main() {
    // numbers, in each kind of row
    let mut weights = vec![3u32, 5, 8];
    for w in weights.iter_mut() {
        *w += 1;
    }
    for w in &mut weights {
        *w *= 2;
    }
    let mut fixed = [1.5f64, 2.5, 4.0];
    for f in fixed.iter_mut() {
        *f = *f * *f;
    }
    for f in &mut fixed {
        *f -= 0.25;
    }
    for w in weights[1..].iter_mut() {
        *w -= 1;
    }
    for w in &mut weights[..2] {
        *w += 1000;
    }
    let mut shown = String::new();
    for w in weights.iter_mut() {
        shown.push_str(&format!("{} {:?} {:>5}|", w, w, *w));
    }
    println!("{:?} {:?} {}", weights, fixed, shown);

    // through a function's `&mut`, and in something generic
    raise_all(&mut weights, 7);
    raise_all(&mut fixed, 0.5);
    let mut longs = vec![1i64, 5, 9, 2];
    println!("{:?} {:?} {:?} {:?}", weights, fixed, first_over(&mut longs, 15), longs);

    // an enum is put in the place of another
    let mut tempers = vec![Temper::Raw, Temper::Cast(2), Temper::Tuned { cents: 4 }];
    for t in tempers.iter_mut() {
        t.work();
    }
    for t in &mut tempers {
        if let Temper::Cast(times) = t {
            *times += 10;
        }
        if *t == (Temper::Tuned { cents: 5 }) {
            *t = Temper::Raw;
        }
    }
    println!("{:?}", tempers);

    // a box of one type, in the place of a box of another
    let mut voices: Vec<Box<dyn Voice>> =
        vec![Box::new(Treble { rung: 0 }), Box::new(Tenor { rung: 1, weight: 3 })];
    let mut heard = 0;
    for v in voices.iter_mut() {
        heard += v.strike();
    }
    for v in voices.iter_mut() {
        if v.strike() > 5 {
            *v = Box::new(Treble { rung: 40 });
        }
    }
    for v in &mut voices {
        heard += v.strike();
    }
    let before: Vec<String> = voices.iter().map(|v| v.name()).collect();
    for v in voices.iter_mut() {
        if v.name().starts_with("treble(4") {
            recast(v);
        }
    }
    let after: Vec<String> = voices.iter().map(|v| v.name()).collect();
    println!("{} {:?} {:?}", heard, before, after);

    // an Option, looked into and emptied
    let mut slots = vec![Some(4u16), None, Some(9)];
    let mut taken = Vec::new();
    for slot in slots.iter_mut() {
        if let Some(n) = slot {
            *n += 1;
        }
        let full = match slot {
            Some(n) => *n > 6,
            None => false,
        };
        if full {
            taken.push(slot.take());
        } else if slot.is_none() {
            *slot = Some(0);
        }
    }
    println!("{:?} {:?}", slots, taken);

    // a place that is handed on, and places that are kept
    let mut rung = vec![10u32, 20, 30];
    for r in rung.iter_mut() {
        *r += 1;
        raise(r);
        std::mem::swap(r, &mut heard);
    }
    let mut kept: Vec<&mut u32> = Vec::new();
    for r in rung.iter_mut() {
        kept.push(r);
    }
    for k in kept.iter_mut() {
        **k += 5;
    }
    for k in kept {
        *k *= 2;
    }
    println!("{:?} {}", rung, heard);

    // a name that is taken again in the body is another variable
    let mut spare = 1000u32;
    for r in rung.iter_mut() {
        *r += 1;
        let r = &mut spare;
        *r += 1;
    }
    for r in rung.iter_mut() {
        let r = *r / 2;
        spare += r;
    }
    // (nor is one that takes the row's name the row)
    for r in rung.iter_mut() {
        let rung = [4u32, 6];
        *r += rung[1] - rung[0];
        let weights = *r;
        spare += weights % 10;
    }
    println!("{:?} {}", rung, spare);

    // closures: one that is called in its turn, and ones that are kept
    for r in rung.iter_mut() {
        let mut add = |by: u32| *r += by;
        add(1);
        add(2);
    }
    let mut later: Vec<Box<dyn FnMut() -> u32>> = Vec::new();
    for r in rung.iter_mut() {
        later.push(Box::new(move || {
            *r -= 10;
            *r
        }));
    }
    let mut seen = Vec::new();
    for call in later.iter_mut() {
        seen.push(call());
    }
    for call in later.iter_mut().rev() {
        seen.push(call());
    }
    drop(later);
    println!("{:?} {:?}", rung, seen);

    // a `mut` name can be given another place
    let mut odd = 7u32;
    let mut even = 8u32;
    let mut pool: Vec<&mut u32> = vec![&mut odd, &mut even];
    for mut r in rung.iter_mut() {
        *r += 1;
        if let Some(other) = pool.pop() {
            r = other;
        }
        *r += 50;
    }
    println!("{:?} {} {}", rung, odd, even);

    // loops within loops, left early
    let mut tens = vec![10i32, 20, 30];
    let mut ones = vec![1i32, 2, 3, 4];
    'rows: for t in tens.iter_mut() {
        for o in ones.iter_mut() {
            if *o == 3 {
                *o = 0;
                continue 'rows;
            }
            if *t > 25 {
                break 'rows;
            }
            *t += *o;
            *o += 1;
        }
    }
    let mut grid = vec![vec![1u8, 2], vec![3], vec![]];
    for row in grid.iter_mut() {
        for cell in row.iter_mut() {
            *cell *= 3;
        }
        row.push(0);
    }
    println!("{:?} {:?} {:?}", tens, ones, grid);

    // other rows that hand out places: the loop takes them as they come
    let mut ringers: BTreeMap<&str, u32> = BTreeMap::new();
    ringers.insert("ada", 3);
    ringers.insert("bede", 4);
    for pulls in ringers.values_mut() {
        *pulls *= 10;
    }
    let mut queue: VecDeque<u32> = VecDeque::new();
    queue.push_back(2);
    queue.push_front(1);
    for q in queue.iter_mut() {
        *q += 5;
    }
    for q in &mut queue {
        *q *= 2;
    }
    for w in weights.iter_mut().rev() {
        *w += heard;
        heard += 1;
    }
    for (at, w) in weights.iter_mut().enumerate() {
        *w += at as u32;
    }
    for w in weights.iter_mut().skip(1).step_by(2) {
        *w = 0;
    }
    println!("{:?} {:?} {:?}", ringers, queue, weights);

    // rows of things that are not numbers
    let mut marks: Vec<&str> = vec!["flat", "sharp"];
    for m in marks.iter_mut() {
        if *m == "flat" {
            *m = "true";
        }
    }
    let mut shared = vec![Rc::new(1u8), Rc::new(2)];
    let first = Rc::clone(&shared[0]);
    for s in shared.iter_mut() {
        *s = Rc::new(**s + 10);
    }
    let mut flags = vec![true, false];
    let mut letters = vec!['a', 'z'];
    for f in flags.iter_mut() {
        *f ^= true;
    }
    for c in &mut letters {
        *c = c.to_ascii_uppercase();
    }
    println!("{:?} {:?} {} {:?} {:?}", marks, shared, first, flags, letters);

    // in a struct's method, and what is taken out of a place
    let mut ring = Ring { weights: vec![5, 50, 500], cracked: [true, false, false, true] };
    let shed = ring.lighten(20);
    let mut total = 0;
    for w in ring.weights.iter_mut() {
        total += std::mem::replace(w, 1);
        total += std::mem::take(w);
        let again: &mut u32 = &mut *w;
        *again += 2;
        let moved = w;
        *moved += 3;
    }
    println!("{} {:?} {:?} {}", shed, ring.weights, ring.cracked, total);

    // places that the body makes and that are kept: of an item, and of what
    // is in one
    let mut again: Vec<&mut u32> = Vec::new();
    for r in rung.iter_mut() {
        *r += 1;
        again.push(&mut *r);
    }
    for a in again {
        *a += 1000;
    }
    let mut inside: Vec<&mut u16> = Vec::new();
    for slot in slots.iter_mut() {
        if let Some(n) = slot {
            inside.push(n);
        }
    }
    for n in inside {
        *n += 500;
    }
    println!("{:?} {:?}", rung, slots);
}
