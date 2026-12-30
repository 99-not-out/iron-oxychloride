// What `base[index]` is refused for: a base that nothing indexes, an index
// that the base is not indexed by, and what an impl asks of the index.
use std::collections::{BTreeMap, BinaryHeap, HashMap, HashSet, LinkedList, VecDeque};
use std::ops::Index;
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

struct Atlas {
    pages: Vec<u32>,
}

impl Index<usize> for Atlas {
    type Output = u32;
    fn index(&self, at: usize) -> &u32 {
        &self.pages[at]
    }
}

impl Index<char> for Atlas {
    type Output = u32;
    fn index(&self, _at: char) -> &u32 {
        &self.pages[0]
    }
}

trait Marked {}
impl Marked for char {}

struct Grid {
    cells: Vec<u32>,
}

impl<I: Marked> Index<I> for Grid {
    type Output = u32;
    fn index(&self, _at: I) -> &u32 {
        &self.cells[0]
    }
}

struct Crate {
    load: u32,
}

fn weigh(of: &mut HashMap<String, u32>) -> u32 {
    of.get_mut("a").unwrap()[0]
}

fn nothing_indexes() {
    let chain: LinkedList<u8> = LinkedList::new();
    let heap: BinaryHeap<u8> = BinaryHeap::new();
    let seen: HashSet<u8> = HashSet::new();
    let load = Crate { load: 1 };
    let pair = (1u8, 2u8);
    let maybe = Some(vec![1u8]);
    let small = 1u8;

    let a = chain[0];
    let b = heap[0];
    let c = seen[0];
    let d = load[0];
    let e = pair[0];
    let f = maybe[0];
    let g = small[0];
    let h = 5[0];
    let i = load.load[1];
    let j = (&load)[0];
}

fn rows() {
    let mut row = vec![1u8, 2, 3];
    let mut nested = vec![vec![1u8], vec![2]];
    let fixed = [1u8, 2, 3];
    let part: &[u8] = &fixed;
    let shared = Rc::new(vec![1u8, 2]);
    let boxed = Box::new([1u8, 2]);
    let small = 1u8;
    let signed = 1i32;
    let name = String::from("ash");

    // by what is not a place
    let a = row[small];
    let b = row[signed];
    let c = fixed["one"];
    let d = part[1.5];
    let e = row['a'];
    let f = shared[small];
    let g = boxed[signed];
    let h = (&&row)[name];
    let i = nested[0][small];

    // by a range of what is not a place
    let j = &row[small..];
    let k = &part[..signed];
    let l = &row[small..=small];
    let m = &row[..=small];
    let n = &fixed[small..small];
    let o = &row[0..small];
    let p = &part[1.5..];

    // and where it is written to
    row[small] = 1;
    row["a"] += 1;
    nested[small].push(4);
    nested[small][0] = 1;
    let q = &mut row[signed];
}

fn text() {
    let name = String::from("ash");
    let word = "elm";
    let small = 1u8;

    let a = name[0];
    let b = word[1];
    let c = name[small];
    let d = &word[small..];
    let e = &name[small..small];
    let f = &name[..1.5];
    let g = &word['a'..];
}

fn maps() {
    let table: HashMap<String, u32> = HashMap::new();
    let chart: BTreeMap<u32, u32> = BTreeMap::new();
    let ledger: BTreeMap<String, u32> = BTreeMap::new();
    let name = String::from("ash");

    // what is not a reference
    let a = table[5];
    let b = chart[5];
    let c = table[name];
    // a reference to what the key does not lend
    let d = table[&5];
    let e = ledger[&'a'];
    let f = chart[&"oak"];
}

fn queues() {
    let mut line: VecDeque<u8> = VecDeque::new();
    let small = 1u8;

    let a = line[small];
    let b = line[1..];
    let c = line["first"];
    line[small] = 1;
}

fn of_the_program() {
    let shelf = Shelf { books: vec![1] };
    let atlas = Atlas { pages: vec![1] };
    let grid = Grid { cells: vec![1] };
    let small = 1u8;

    // one impl: its index is what is expected
    let a = shelf["one"];
    let b = shelf[small];
    // two: neither is for this
    let c = atlas["one"];
    let d = atlas[small];
    // one for any index that is marked
    let e = grid[5u8];
    let f = grid["one"];
}

fn main() {
    nothing_indexes();
    rows();
    text();
    maps();
    queues();
    of_the_program();
    let mut of = HashMap::new();
    weigh(&mut of);
}
