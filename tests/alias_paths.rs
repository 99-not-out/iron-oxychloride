// A type alias stands for its type in a path too: `Chart::new()`, `Word::MAX`. And the shared
// types have a Default where what they hold has one.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::rc::Rc;

type Chart<K> = BTreeMap<K, Vec<K>>;
type Word = u64;
type Names = Vec<String>;
type Seen = HashSet<u32>;
type Text = String;
type Queue = VecDeque<u8>;
type Tally = HashMap<String, usize>;

#[derive(Debug, Default)]
struct Buoy { lit: bool, depth: u16 }

type Shared = Rc<RefCell<Buoy>>;
type Mark = Buoy;

impl Buoy {
    fn sunk(depth: u16) -> Self { Buoy { lit: false, depth } }
}

fn main() {
    let mut chart: Chart<u8> = Chart::new();
    chart.entry(3).or_default().push(4);
    chart.entry(1).or_default().push(2);
    println!("{:?}", chart);
    let other = Chart::<char>::new();
    println!("{:?} {}", other, other.is_empty());

    println!("{} {} {}", Word::from_le_bytes([1, 2, 0, 0, 0, 0, 0, 0]), Word::MAX, Word::from(7u8));
    println!("{:?}", Word::from_str_radix("ff", 16));
    let mut names = Names::new();
    names.push(Text::from("reef"));
    names.push(Text::new());
    let more = Names::with_capacity(4);
    println!("{:?} {:?} {}", names, more, more.capacity() >= 4);
    let seen = Seen::default();
    let from = Seen::from([4, 4, 5]);
    println!("{} {}", seen.len(), from.len());
    let mut queue = Queue::from(vec![1, 2]);
    queue.push_front(0);
    println!("{:?}", queue);
    let mut tally = Tally::new();
    *tally.entry(Text::from("a")).or_insert(0) += 2;
    println!("{:?}", tally);

    let mark = Mark::sunk(40);
    let lit = Mark { lit: true, depth: 2 };
    let plain = Mark::default();
    println!("{:?} {:?} {:?}", mark, lit, plain);

    let shared = Shared::default();
    shared.borrow_mut().depth = 9;
    let again = Rc::clone(&shared);
    println!("{:?} {}", again, Rc::strong_count(&shared));

    let mut moored: HashMap<u8, Rc<RefCell<Buoy>>> = HashMap::new();
    moored.entry(1).or_default().borrow_mut().lit = true;
    moored.entry(1).or_default().borrow_mut().depth = 6;
    println!("{:?}", moored);

    let cell: Cell<u8> = Cell::default();
    let boxed: Box<Buoy> = Box::default();
    let held: Rc<Vec<u8>> = Rc::default();
    let inner: RefCell<String> = RefCell::default();
    let maybe: Option<Buoy> = Option::default();
    println!("{} {:?} {:?} {:?} {:?}", cell.get(), boxed, held, inner, maybe);
    let both: (Rc<u8>, RefCell<bool>) = Default::default();
    println!("{:?}", both);
}
