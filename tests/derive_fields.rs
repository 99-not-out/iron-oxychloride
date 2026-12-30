// What a `#[derive]` asks of each field is asked of the table: and of all
// these fields it has what is asked.
use std::cell::{Cell, RefCell};
use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::marker::PhantomData;
use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct Knot(u16);

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct Rig {
    name: String,
    knots: Vec<Knot>,
    spare: Option<Box<Rig>>,
    pair: (Knot, u8),
    marks: [u8; 3],
    unit: (),
    letter: char,
    set: bool,
}

#[derive(Debug, Clone, PartialEq, Default)]
struct Chart {
    depths: HashMap<String, f64>,
    ports: BTreeMap<u8, Vec<String>>,
    seen: HashSet<u32>,
    order: BTreeSet<char>,
    queue: VecDeque<f32>,
    shared: Rc<Vec<u8>>,
    across: Arc<String>,
    cell: Cell<u8>,
    log: RefCell<Vec<String>>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Lent<'a> {
    name: &'a str,
    row: &'a [u8],
    knot: &'a Knot,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum Cargo<T> {
    Empty,
    One(T),
    Many(Vec<T>),
    Named { what: String, of: Box<Cargo<T>> },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
struct Tagged<T> {
    value: u32,
    tag: PhantomData<T>,
}

#[derive(Clone, Copy)]
struct Rule {
    apply: fn(u32) -> u32,
    twice: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
struct Reading {
    at: f64,
    how: Ordering,
    maybe: Option<f32>,
    span: (f64, f64),
}

#[derive(Debug, Default, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
enum Tide {
    #[default]
    Slack,
    Flood(Knot),
    Ebb { rate: Knot, hours: u8 },
}

#[derive(Debug, Clone, PartialEq)]
struct Hold<T, U>
where
    U: Clone,
{
    items: Vec<(T, U)>,
    last: Result<T, String>,
}

fn double(n: u32) -> u32 {
    n * 2
}

fn main() {
    let rig = Rig {
        name: String::from("sloop"),
        knots: vec![Knot(3), Knot(1)],
        spare: Some(Box::new(Rig::default())),
        pair: (Knot(2), 7),
        marks: [1, 2, 3],
        unit: (),
        letter: 'k',
        set: true,
    };
    let other = rig.clone();
    println!("{} {:?} {}", rig == other, rig.cmp(&Rig::default()), rig.spare.is_some());
    println!("{:?}", other.knots);

    let chart = Chart::default();
    chart.log.borrow_mut().push(String::from("cast off"));
    chart.cell.set(4);
    let copy = chart.clone();
    println!("{} {:?} {}", chart == copy, copy.log, copy.cell.get());

    let knot = Knot(9);
    let lent = Lent { name: "bowline", row: &[1, 2], knot: &knot };
    let again = lent;
    println!("{:?} {}", lent, lent == again);

    let cargo: Cargo<u8> = Cargo::Named { what: String::from("salt"), of: Box::new(Cargo::Many(vec![1, 2])) };
    println!("{:?} {}", cargo.clone(), cargo > Cargo::One(3));
    println!("{:?}", Cargo::<u8>::Empty);

    let tagged: Tagged<Knot> = Tagged::default();
    let same = tagged;
    println!("{} {}", tagged == same, tagged.value);

    let rule = Rule { apply: double, twice: true };
    let kept = rule;
    println!("{} {}", (rule.apply)(4), kept.twice);

    let reading = Reading { at: 1.5, how: Ordering::Less, maybe: None, span: (0.0, 2.0) };
    println!("{:?} {:?}", reading, reading.partial_cmp(&reading));

    let tide = Tide::default();
    println!("{:?} {} {:?}", tide, tide < Tide::Flood(Knot(1)), Tide::Ebb { rate: Knot(2), hours: 6 });

    let hold: Hold<u8, char> = Hold { items: vec![(1, 'a')], last: Ok(2) };
    println!("{:?} {}", hold.clone(), hold == hold.clone());
}
