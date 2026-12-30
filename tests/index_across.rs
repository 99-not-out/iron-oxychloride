// `base[index]` wherever it has a meaning: rows by a place and by each kind
// of range, text by ranges, maps by a reference to what the key lends, a
// queue by a place, and the types of the program that say how they are
// indexed.
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::ffi::{OsStr, OsString};
use std::ops::{Index, IndexMut};
use std::rc::Rc;

struct Shelf {
    books: Vec<u32>,
}

impl Index<usize> for Shelf {
    type Output = u32;
    fn index(&self, at: usize) -> &u32 {
        &self.books[at]
    }
}

impl IndexMut<usize> for Shelf {
    fn index_mut(&mut self, at: usize) -> &mut u32 {
        &mut self.books[at]
    }
}

// by a place, and by the letter that a page begins with
struct Atlas {
    pages: Vec<String>,
}

impl Index<usize> for Atlas {
    type Output = String;
    fn index(&self, at: usize) -> &String {
        &self.pages[at]
    }
}

impl Index<char> for Atlas {
    type Output = String;
    fn index(&self, letter: char) -> &String {
        self.pages.iter().find(|page| page.starts_with(letter)).unwrap()
    }
}

// by anything that says which place it is
trait Place {
    fn place(&self) -> usize;
}

impl Place for char {
    fn place(&self) -> usize {
        (*self as u8 - b'a') as usize
    }
}

impl Place for u8 {
    fn place(&self) -> usize {
        *self as usize
    }
}

struct Grid {
    cells: Vec<u32>,
}

impl<I: Place> Index<I> for Grid {
    type Output = u32;
    fn index(&self, at: I) -> &u32 {
        &self.cells[at.place()]
    }
}

struct Slot {
    count: u32,
    tags: Vec<u32>,
}

fn rows() {
    let mut row = vec![10u8, 20, 30, 40, 50];
    let fixed = [1u16, 2, 3, 4];
    let part: &[u16] = &fixed;
    println!("{} {} {}", row[0], fixed[3], part[1]);
    println!("{:?} {:?} {:?}", &row[1..3], &row[..2], &row[3..]);
    println!("{:?} {:?} {:?}", &row[1..=3], &row[..=1], &row[..]);
    println!("{:?} {:?} {:?}", &fixed[1..], &part[..=2], &part[1..2]);

    // a range that is a value of its own
    let span = 1..4;
    let closed = 2..=3;
    println!("{:?} {:?}", &row[span.clone()], &row[closed.clone()]);
    println!("{:?} {:?}", &part[span], &fixed[closed]);

    // a place that only its use says the type of
    let at = 2;
    let end = row.len() - 1;
    println!("{} {}", row[at], row[end]);
    let places = [4, 0, 2];
    let picked: Vec<u8> = places.iter().map(|&p| row[p]).collect();
    println!("{:?}", picked);
    let mut sum = 0u32;
    for i in 0..row.len() {
        sum += row[i] as u32;
    }
    println!("{}", sum);

    // through what leads to a row
    let lent = &row;
    let twice = &lent;
    let boxed = Box::new([7u8, 8, 9]);
    let shared = Rc::new(vec![5u8, 6]);
    println!("{} {} {} {}", lent[1], twice[2], boxed[0], shared[1]);
    println!("{:?} {:?} {:?}", &lent[..2], &shared[1..], &boxed[1..=2]);

    // written to
    row[0] = 11;
    row[1] += 5;
    row[end] -= 1;
    {
        let third = &mut row[2];
        *third *= 2;
    }
    row[3..].reverse();
    println!("{:?}", row);
    let mut nested = vec![vec![0u8; 3]; 2];
    nested[1][2] = 9;
    nested[0][0] += 1;
    nested[1].push(4);
    println!("{:?}", nested);
    let mut cells = [[0u8; 2]; 2];
    cells[1][0] = 3;
    cells[0][1] += 2;
    println!("{:?}", cells);
}

fn text() {
    let name = String::from("hawthorn");
    let word = "juniper";
    println!("{} {} {} {}", &name[..3], &name[3..], &word[2..5], &word[..=1]);
    println!("{} {} {}", &name[..], &word[1..=2], &name[4..][..2]);
    let cut = 3..6;
    println!("{}", &name[cut]);
    let lent = &name;
    println!("{}", &lent[1..4]);
    // the whole of an OsString, which is all that one is indexed by
    let held = OsString::from("larch");
    let whole: &OsStr = &held[..];
    println!("{:?} {}", whole, whole.len());
}

fn maps() {
    let mut stock: HashMap<String, u32> = HashMap::new();
    stock.insert(String::from("oak"), 4);
    stock.insert(String::from("elm"), 9);
    let key = String::from("elm");
    println!("{} {} {}", stock["oak"], stock[&key], stock[key.as_str()]);

    let mut ranks: BTreeMap<u32, &str> = BTreeMap::new();
    ranks.insert(1, "first");
    ranks.insert(2, "second");
    let two = 2;
    println!("{} {}", ranks[&1], ranks[&two]);

    let mut by_pair: HashMap<(u8, u8), char> = HashMap::new();
    by_pair.insert((1, 2), 'x');
    println!("{}", by_pair[&(1, 2)]);

    let mut lists: HashMap<&str, Vec<u32>> = HashMap::new();
    lists.insert("odd", vec![1, 3, 5]);
    println!("{} {:?}", lists["odd"][1], &lists["odd"][1..]);

    let mut slots: BTreeMap<String, Slot> = BTreeMap::new();
    slots.insert(String::from("a"), Slot { count: 2, tags: vec![7, 8] });
    println!("{} {} {}", slots["a"].count, slots["a"].tags[1], slots["a"].tags.len());
    let lent = &stock;
    println!("{}", lent["oak"] + stock["elm"]);
}

fn queues() {
    let mut line: VecDeque<u8> = VecDeque::new();
    line.push_back(3);
    line.push_back(4);
    line.push_front(2);
    line[1] += 10;
    line[0] = 1;
    let at = 2;
    println!("{} {} {}", line[0], line[1], line[at]);
}

fn of_the_program() {
    let mut shelf = Shelf { books: vec![3, 1, 4] };
    shelf[1] = 5;
    shelf[2] += 1;
    {
        let first = &mut shelf[0];
        *first += 10;
    }
    println!("{} {} {}", shelf[0], shelf[1], shelf[2]);

    let atlas = Atlas { pages: vec![String::from("alps"), String::from("black forest")] };
    println!("{} / {} / {}", atlas[1], atlas['a'], &atlas['b'][..5]);

    let grid = Grid { cells: vec![6, 7, 8] };
    println!("{} {}", grid['c'], grid[1u8]);
    let lent = &shelf;
    println!("{}", lent[2] + grid['a']);
}

fn main() {
    rows();
    text();
    maps();
    queues();
    of_the_program();
}
