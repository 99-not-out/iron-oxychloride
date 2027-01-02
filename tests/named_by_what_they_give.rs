// A bound that says what type an associated type is, by a parameter of the
// impl: what the method gives is then of that parameter.

use std::collections::BTreeMap;
use std::ops::{Index, IndexMut};

#[derive(Debug, Clone)]
struct Doubled<I> {
    from: I,
    waiting: Option<char>,
}

impl<I: Iterator<Item = char>> Doubled<I> {
    fn new<T: IntoIterator<IntoIter = I>>(from: T) -> Doubled<I> {
        Doubled {
            from: from.into_iter(),
            waiting: None,
        }
    }
}

impl<I: Iterator<Item = char>> Iterator for Doubled<I> {
    type Item = char;
    fn next(&mut self) -> Option<char> {
        if let Some(again) = self.waiting.take() {
            return Some(again);
        }
        self.waiting = self.from.next();
        self.waiting
    }
}

// The same with a trait of the program's.
trait Opens {
    type Door;
    fn open(self) -> Self::Door;
}

struct House(u8);

impl Opens for House {
    type Door = String;
    fn open(self) -> String {
        format!("door {}", self.0)
    }
}

struct Held<D>(D);

impl<D: AsRef<str>> Held<D> {
    fn of<H: Opens<Door = D>>(house: H) -> Held<D> {
        Held(house.open())
    }
    fn size(&self) -> usize {
        self.0.as_ref().len()
    }
}

// What a table has is asked for by the trait's own function.
struct Shelf {
    books: BTreeMap<String, u32>,
}

impl Index<&str> for Shelf {
    type Output = u32;
    fn index(&self, name: &str) -> &u32 {
        self.books.index(name)
    }
}

fn at<C: Index<usize, Output = i32>>(all: &C, place: usize) -> i32 {
    *all.index(place)
}

fn main() {
    println!("{}", Doubled::new(vec!['a', 'b']).collect::<String>());
    println!("{}", Doubled::new("xyz".chars()).collect::<String>());
    println!("{}", Held::of(House(7)).size());

    let mut shelf = Shelf {
        books: BTreeMap::new(),
    };
    shelf.books.insert("ants".to_string(), 120);
    println!("{}", shelf["ants"]);

    let mut row = vec![1, 2, 3];
    *row.index_mut(1) += 40;
    println!("{} {:?} {:?}", row.index(1), row.index(1..), at(&row, 2));
    row.index_mut(..2).reverse();
    println!("{row:?} {} {}", at(&[5, 6], 1), "text".index(1..3));
    println!("{}", Index::index(&row, 0));
}
