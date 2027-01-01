// `Index` for the library's own types, by a type of the program's: a slice by
// an Id, a map by a name, text by a span; beside what they are indexed by anyway.

use std::collections::{BTreeMap, HashMap, VecDeque};
use std::ops::{Index, IndexMut};

#[derive(Clone, Copy, Debug)]
struct Id(u32);

impl<T> Index<Id> for [T] {
    type Output = T;
    fn index(&self, id: Id) -> &T {
        &self[id.0 as usize]
    }
}
impl<T> IndexMut<Id> for [T] {
    fn index_mut(&mut self, id: Id) -> &mut T {
        &mut self[id.0 as usize]
    }
}
impl<T> Index<Id> for Vec<T> {
    type Output = T;
    fn index(&self, id: Id) -> &T {
        &self[id.0 as usize]
    }
}
impl<T> IndexMut<Id> for Vec<T> {
    fn index_mut(&mut self, id: Id) -> &mut T {
        &mut self[id.0 as usize]
    }
}
impl<T> Index<Id> for VecDeque<T> {
    type Output = T;
    fn index(&self, id: Id) -> &T {
        &self[id.0 as usize]
    }
}

#[derive(Clone, Copy)]
struct Span {
    from: usize,
    to: usize,
}
impl Index<Span> for str {
    type Output = str;
    fn index(&self, span: Span) -> &str {
        &self[span.from..span.to]
    }
}
impl Index<Span> for [u8] {
    type Output = [u8];
    fn index(&self, span: Span) -> &[u8] {
        &self[span.from..span.to]
    }
}
impl Index<Id> for String {
    type Output = str;
    fn index(&self, id: Id) -> &str {
        &self[id.0 as usize..]
    }
}

struct Called(&'static str);
impl Index<Called> for HashMap<String, i32> {
    type Output = i32;
    fn index(&self, name: Called) -> &i32 {
        &self[name.0]
    }
}
impl Index<Id> for BTreeMap<u32, char> {
    type Output = char;
    fn index(&self, id: Id) -> &char {
        &self[&id.0]
    }
}

struct Ship {
    lamps: [u8; 3],
    holds: [Vec<u8>; 2],
}

fn pick<T: Clone>(rows: &[T], id: Id) -> T {
    rows[id].clone()
}

fn sum<R: ?Sized + Index<Id, Output = u8>>(rows: &R) -> u8 {
    rows[Id(0)] + rows[Id(1)]
}

fn main() {
    let mut words = vec![String::from("bow"), String::from("stern")];
    words[Id(1)].push('!');
    println!("{} {} {}", words[Id(1)], words[0], pick(&words, Id(0)));
    let slice: &mut [String] = &mut words;
    slice[Id(0)] = "prow".into();
    println!("{:?} {}", slice, slice[Id(1)].len());

    let mut ship = Ship {
        lamps: [1, 2, 3],
        holds: [vec![1], vec![]],
    };
    ship.lamps[Id(2)] += 5;
    ship.holds[Id(1)].push(9);
    ship.holds[Id(0)] = vec![4, 4];
    println!("{:?} {:?} {}", ship.lamps, ship.holds, sum(&ship.lamps[..]));

    let numbers = vec![10, 20, 30];
    let i = 1;
    println!(
        "{} {} {:?}",
        numbers[Id(2)] + numbers[i],
        numbers[numbers.len() - 1],
        &numbers[i..]
    );
    let queue = VecDeque::from([5, 6]);
    println!("{} {}", queue[Id(1)], queue[0]);

    let text = "the tern";
    let span = Span { from: 4, to: 8 };
    println!(
        "{} {} {:?}",
        &text[span],
        &text[..3],
        &text.as_bytes()[span]
    );
    println!("{}", &String::from(text)[Id(4)]);
    let ages = HashMap::from([("ada".to_string(), 36)]);
    println!("{} {}", ages[Called("ada")], ages["ada"]);
    println!("{}", BTreeMap::from([(3, 'x')])[Id(3)]);
}
