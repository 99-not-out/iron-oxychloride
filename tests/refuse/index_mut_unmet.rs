// What is found by `map[key]`, or by the `[]` of a type that has Index and
// not IndexMut, is there to be read: nothing is written through it.
use std::collections::{BTreeMap, HashMap};
use std::ops::Index;

struct Shelf {
    books: Vec<u32>,
}

impl Index<usize> for Shelf {
    type Output = u32;
    fn index(&self, at: usize) -> &u32 {
        &self.books[at]
    }
}

struct Slot {
    count: u32,
    tags: Vec<u32>,
}

fn bump(n: &mut u32) {
    *n += 1;
}

fn main() {
    let mut slots: HashMap<String, Slot> = HashMap::new();
    let mut chart: BTreeMap<u32, Vec<u32>> = BTreeMap::new();
    let mut tally: HashMap<u32, u32> = HashMap::new();
    let mut shelf = Shelf { books: vec![1] };
    slots.insert(String::from("a"), Slot { count: 0, tags: vec![0] });
    chart.insert(1, vec![0]);
    tally.insert(1, 0);
    shelf.books.push(2);

    // assigned to
    tally[&1] = 7;
    tally[&1] += 1;
    slots["a"].count = 5;
    slots["a"].count += 1;
    shelf[0] = 4;
    shelf[0] += 1;

    // borrowed to be changed
    bump(&mut tally[&1]);
    bump(&mut shelf[0]);
    slots["a"].tags.push(1);
    slots["a"].tags[0] = 2;
    chart[&1].push(3);
    chart[&1][0] += 1;
    for n in &mut chart[&1] {
        *n += 1;
    }
    let held = &mut slots["a"];
    held.count = 9;

    let total = tally[&1] + shelf[0] + slots["a"].count + chart[&1][0];
    println!("{}", total);
}
