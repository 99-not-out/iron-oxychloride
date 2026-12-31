// What is wanted of a call of something generic says what its arguments are to
// be: a `RefCell<Box<dyn Hull>>` is wanted, so what `RefCell::new` is handed
// is to be a `Box<dyn Hull>`, and a `Box<Skiff>` becomes one there.

use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::rc::Rc;
use std::sync::{Arc, Mutex, RwLock};

trait Hull {
    fn draught(&self) -> u32;
}

struct Skiff(u32);

struct Barge;

impl Hull for Skiff {
    fn draught(&self) -> u32 {
        self.0
    }
}

impl Hull for Barge {
    fn draught(&self) -> u32 {
        9
    }
}

struct Berth<T> {
    holds: T,
}

impl<T> Berth<T> {
    fn new(holds: T) -> Self {
        Berth { holds }
    }

    fn with<U>(self, more: U) -> Berth<(T, U)> {
        Berth {
            holds: (self.holds, more),
        }
    }
}

trait Moor<T> {
    fn moor(what: T) -> Self;
}

impl<T> Moor<T> for Berth<T> {
    fn moor(what: T) -> Self {
        Berth { holds: what }
    }
}

fn same<T>(x: T) -> T {
    x
}

fn pair<A, B>(a: A, b: B) -> (A, B) {
    (a, b)
}

fn perhaps<T>(there: bool, x: T) -> Option<T> {
    if there {
        Some(x)
    } else {
        None
    }
}

fn doubled(x: u32) -> u32 {
    x * 2
}

fn deepest() -> RefCell<Box<dyn Hull>> {
    RefCell::new(Box::new(Barge))
}

struct Harbour {
    first: Rc<RefCell<Box<dyn Hull>>>,
    rule: Cell<fn(u32) -> u32>,
}

fn total(of: &RwLock<Vec<Box<dyn Hull>>>) -> u32 {
    of.read().unwrap().iter().map(|hull| hull.draught()).sum()
}

fn main() {
    // ---- the library's
    let kept: Rc<Box<dyn Hull>> = Rc::new(Box::new(Skiff(3)));
    let changing: RefCell<Box<dyn Hull>> = RefCell::new(Box::new(Skiff(4)));
    println!("{} {}", kept.draught(), changing.borrow().draught());
    *changing.borrow_mut() = Box::new(Barge);
    println!(
        "{} {}",
        changing.borrow().draught(),
        deepest().borrow().draught()
    );
    let locked: Mutex<Option<Box<dyn Hull>>> = Mutex::new(Some(Box::new(Skiff(5))));
    println!(
        "{:?}",
        locked.lock().unwrap().as_ref().map(|hull| hull.draught())
    );
    let shared: Arc<Mutex<Box<dyn Hull>>> = Arc::new(Mutex::new(Box::new(Skiff(6))));
    println!("{}", shared.lock().unwrap().draught());
    println!(
        "{}",
        total(&RwLock::new(vec![Box::new(Skiff(1)), Box::new(Barge)]))
    );

    // ---- in a struct
    let harbour = Harbour {
        first: Rc::new(RefCell::new(Box::new(Skiff(7)))),
        rule: Cell::new(doubled),
    };
    let rule = harbour.rule.replace(|x| x + 1);
    println!(
        "{} {} {}",
        harbour.first.borrow().draught(),
        rule(5),
        harbour.rule.get()(5)
    );

    // ---- the program's own
    let berth: Berth<Box<dyn Hull>> = Berth::new(Box::new(Skiff(8)));
    println!("{}", berth.holds.draught());
    let two: Berth<(Box<dyn Hull>, Box<dyn Hull>)> = berth.with(Box::new(Barge));
    println!("{} {}", two.holds.0.draught(), two.holds.1.draught());
    let again: Berth<Box<dyn Hull>> = Berth::moor(Box::new(Skiff(1)));
    println!("{}", again.holds.draught());
    let one: Box<dyn Hull> = same(Box::new(Skiff(10)));
    let (a, b): (Box<dyn Hull>, u64) = pair(Box::new(Barge), 7);
    println!("{} {} {}", one.draught(), a.draught(), b);
    let there: Option<Box<dyn Hull>> = perhaps(true, Box::new(Skiff(11)));
    println!("{:?}", there.map(|hull| hull.draught()));

    // ---- what is lent, and rows
    let depths = vec![3, 1, 2];
    let lent: Option<&[i32]> = perhaps(true, &depths);
    let hull: Option<&dyn Hull> = perhaps(true, &Barge);
    println!("{:?} {:?}", lent, hull.map(|hull| hull.draught()));
    let queue: VecDeque<Box<dyn Hull>> =
        VecDeque::from([Box::new(Skiff(1)) as Box<dyn Hull>, Box::new(Barge)]);
    println!(
        "{}",
        queue.iter().map(|hull| hull.draught()).max().unwrap_or(0)
    );

    // ---- and of a method
    let known: Option<u32> = Some(12);
    let made: Box<dyn Hull> = known.map_or(Box::new(Barge), |depth| Box::new(Skiff(depth)));
    let not_made: Box<dyn Hull> = None.map_or(Box::new(Barge), |depth| Box::new(Skiff(depth)));
    println!("{} {}", made.draught(), not_made.draught());
    let last: Box<dyn Hull> = (1..4).fold(Box::new(Barge), |before, more| {
        Box::new(Skiff(before.draught() + more))
    });
    println!("{}", last.draught());

    // ---- numbers too
    let big: u64 = same(5_000_000_000);
    let each: [u8; 2] = same([1, 2]);
    println!("{} {:?} {:?}", big, each, perhaps::<f32>(true, 1.5));
}
