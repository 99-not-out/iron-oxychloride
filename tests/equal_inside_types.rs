// `==` of a type that says for itself what it is, wherever a value of the
// type is held: in a struct or an enum that derives its own `==`, generic or
// not, behind a reference, a Box, an Rc or a RefCell, and in the library's
// collections. And `eq` and `ne` given a `&mut` to what they compare with.

use std::cell::{Cell, RefCell};
use std::cmp::Reverse;
use std::collections::{BTreeMap, LinkedList, VecDeque};
use std::marker::PhantomData;
use std::rc::Rc;

#[derive(Debug, Clone, Copy)]
enum Tone {
    Flat,
    Sharp,
    Natural,
}

// Equal when both are altered, or both are not.
impl PartialEq for Tone {
    fn eq(&self, other: &Tone) -> bool {
        matches!(self, Tone::Natural) == matches!(other, Tone::Natural)
    }
}

#[derive(Debug, Clone, PartialEq)]
struct Pair<T> {
    left: T,
    right: T,
}

#[derive(Debug, PartialEq)]
struct Tagged<T, U> {
    value: T,
    tag: PhantomData<U>,
}

#[derive(Debug, PartialEq)]
struct Seen<'a>(&'a Tone, &'a [Tone]);

#[derive(Debug, PartialEq)]
enum Chord {
    Rest,
    One(Tone),
    Two { low: Tone, high: Tone },
    Run(Vec<Tone>),
    Weighted(Tone, f64),
}

#[derive(Debug, PartialEq, Clone, Copy)]
struct Level(f64);

#[derive(Debug, PartialEq)]
struct Held {
    shared: Rc<Tone>,
    boxed: Box<Tone>,
    cell: RefCell<Tone>,
    small: Cell<Tone>,
    pair: (Tone, u8),
    maybe: Option<Box<Tone>>,
}

fn held(tone: Tone) -> Held {
    Held {
        shared: Rc::new(tone),
        boxed: Box::new(tone),
        cell: RefCell::new(tone),
        small: Cell::new(tone),
        pair: (tone, 1),
        maybe: Some(Box::new(tone)),
    }
}

fn same(a: &mut Tone, b: &mut Tone) -> bool {
    (*a).eq(b)
}

#[derive(Debug, PartialEq, Clone)]
struct Peg(u8);

#[derive(Debug, PartialEq, Clone, Copy)]
enum Slot {
    Empty,
    Full(u8),
}

fn same_peg(a: &mut Peg, b: &mut Peg) -> bool {
    (*a).eq(b)
}

fn other_slot(a: &mut Slot, b: &mut Slot) -> bool {
    (*a).ne(b)
}

fn same_number(a: &mut u8, b: &mut u8) -> bool {
    (*a).eq(b)
}

fn same_rows(a: &mut Vec<Peg>, b: &mut Vec<Peg>) -> bool {
    (*a).eq(b)
}

fn same_inside(a: &mut Option<Slot>, b: &mut Option<Slot>) -> bool {
    (*a).eq(b)
}

fn through_places() {
    let (mut p, mut q) = (Peg(1), Peg(1));
    println!("{}", same_peg(&mut p, &mut q));
    q.0 = 2;
    println!("{}", same_peg(&mut p, &mut q));
    let (mut s, mut t) = (Slot::Empty, Slot::Full(3));
    println!("{} {}", other_slot(&mut s, &mut t), other_slot(&mut t, &mut Slot::Full(3)));
    let (mut m, mut n) = (4u8, 4u8);
    println!("{}", same_number(&mut m, &mut n));
    let (mut v, mut w) = (vec![Peg(1)], vec![Peg(1)]);
    println!("{}", same_rows(&mut v, &mut w));
    let (mut x, mut y) = (Some(Slot::Full(1)), Some(Slot::Full(1)));
    println!("{}", same_inside(&mut x, &mut y));
    y = None;
    println!("{}", same_inside(&mut x, &mut y));
}

fn same_through(a: &mut Tone, b: &mut Tone) -> bool {
    *a == *b && a == b
}

fn alike<T: PartialEq>(a: &T, b: &T) -> bool {
    a == b
}

fn all_alike<T: PartialEq>(row: &[T], with: &T) -> bool {
    row.iter().all(|each| each == with) && row.contains(with)
}

fn main() {
    let (flat, sharp, natural) = (Tone::Flat, Tone::Sharp, Tone::Natural);
    println!("{} {}", flat == sharp, flat == natural);
    println!(
        "{} {}",
        Pair { left: flat, right: sharp } == Pair { left: sharp, right: flat },
        Pair { left: flat, right: natural } == Pair { left: sharp, right: flat }
    );
    println!(
        "{}",
        Pair { left: vec![flat], right: vec![] } == Pair { left: vec![sharp], right: vec![] }
    );
    let tagged: Tagged<Tone, String> = Tagged { value: flat, tag: PhantomData };
    println!("{}", tagged == Tagged { value: sharp, tag: PhantomData });
    println!("{}", tagged.tag == PhantomData);
    let run = [flat, natural];
    println!("{} {}", Seen(&flat, &run) == Seen(&sharp, &[sharp, natural]), Seen(&flat, &run) == Seen(&natural, &run));
    println!(
        "{} {} {} {}",
        Chord::Rest == Chord::Rest,
        Chord::One(flat) == Chord::One(sharp),
        Chord::One(flat) == Chord::Rest,
        Chord::Two { low: flat, high: natural } == Chord::Two { low: sharp, high: natural }
    );
    println!(
        "{} {} {}",
        Chord::Run(vec![flat, sharp]) == Chord::Run(vec![sharp, flat]),
        Chord::Run(vec![flat]) == Chord::Run(vec![natural]),
        Chord::Weighted(flat, 0.5) == Chord::Weighted(sharp, 0.5)
    );
    println!(
        "{} {}",
        Chord::Weighted(flat, f64::NAN) == Chord::Weighted(flat, f64::NAN),
        Chord::Weighted(flat, 0.0) == Chord::Weighted(flat, -0.0)
    );
    println!("{} {}", Level(f64::NAN) == Level(f64::NAN), Level(1.5) == Level(1.5));
    println!("{} {}", vec![Level(f64::NAN)] == vec![Level(f64::NAN)], Some(Level(2.0)) == Some(Level(2.0)));
    println!("{} {}", held(flat) == held(sharp), held(flat) == held(natural));
    println!("{} {}", Rc::new(flat) == Rc::new(sharp), Rc::new(vec![flat]) == Rc::new(vec![natural]));
    println!("{} {}", Box::new(flat) == Box::new(sharp), RefCell::new(flat) == RefCell::new(sharp));
    println!("{}", Rc::new(RefCell::new(vec![flat])) == Rc::new(RefCell::new(vec![sharp])));
    println!("{} {}", Reverse(flat) == Reverse(sharp), Reverse(flat) == Reverse(natural));
    let (mut a, mut b) = (flat, sharp);
    println!("{} {}", same(&mut a, &mut b), same_through(&mut a, &mut b));
    println!("{} {}", alike(&flat, &sharp), alike(&vec![Some(flat)], &vec![Some(natural)]));
    println!("{} {}", all_alike(&run, &sharp), all_alike(&[flat, sharp], &sharp));
    let deque: VecDeque<Tone> = VecDeque::from(vec![flat, natural]);
    println!("{} {}", deque == vec![sharp, natural], deque == [natural, natural]);
    let mut list = LinkedList::new();
    list.push_back(flat);
    let mut other = LinkedList::new();
    other.push_back(sharp);
    println!("{}", list == other);
    println!("{} {}", run.first() == Some(&sharp), run.iter().next() == Some(&natural));
    println!("{}", run.iter().collect::<Vec<&Tone>>() == vec![&sharp, &natural]);
    println!("{}", &run[..1] == &[sharp][..]);
    println!("{}", [[flat, natural], [natural, flat]] == [[sharp, natural], [natural, sharp]]);
    let mut by_name: BTreeMap<&str, Vec<Tone>> = BTreeMap::new();
    by_name.insert("a", vec![flat]);
    let mut again = BTreeMap::new();
    again.insert("a", vec![sharp]);
    println!("{}", by_name == again);
    println!("{} {}", flat.eq(&sharp), Pair { left: flat, right: flat }.eq(&Pair { left: sharp, right: sharp }));
    println!("{}", vec![flat].ne(&vec![sharp]));
    println!("{}", (flat, "x", 1.0) == (sharp, "x", 1.0));
    println!("{}", Some(Ok::<Tone, String>(flat)) == Some(Ok(sharp)));
    let nested: Vec<Option<(Tone, Pair<Tone>)>> = vec![Some((flat, Pair { left: flat, right: flat }))];
    println!("{}", nested == vec![Some((sharp, Pair { left: sharp, right: sharp }))]);
    assert_eq!(Pair { left: flat, right: flat }, Pair { left: sharp, right: sharp });
    assert_ne!(Chord::One(flat), Chord::One(natural));
    assert_eq!(Some(&flat), run.first());
    through_places();
}
