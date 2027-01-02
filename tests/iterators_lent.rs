// A `&mut` to an iterator is an iterator: given where one is taken by value,
// it is gone on with afterwards.
use std::iter::Peekable;
use std::str::Chars;

struct Countdown(u32);

impl Iterator for Countdown {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        self.0 = self.0.checked_sub(1)?;
        Some(self.0)
    }
}

fn first_of<I: Iterator<Item = u32>>(mut from: I) -> u32 {
    from.next().unwrap_or(99)
}

fn two_of(from: impl Iterator<Item = u32>) -> Vec<u32> {
    from.take(2).collect()
}

fn sum_of_two<I>(from: I) -> u32
where
    I: IntoIterator<Item = u32>,
{
    from.into_iter().take(2).sum()
}

/// What is given is known here by what it can do, and no more.
fn by_halves<T: IntoIterator<Item = u32>>(all: T) -> (u32, Vec<u32>, u32) {
    let mut left = all.into_iter();
    let one = first_of(&mut left);
    let more = two_of(&mut left);
    (one, more, sum_of_two(&mut left))
}

fn word<I: Iterator<Item = char>>(letters: &mut Peekable<I>) -> String {
    let mut out = String::new();
    while let Some(c) = letters.next_if(|c| c.is_alphabetic()) {
        out.push(c);
    }
    out
}

fn up_to<I: Iterator<Item = char>>(letters: I, stop: char) -> String {
    letters.take_while(|&c| c != stop).collect()
}

fn behind_an_object(from: &mut dyn Iterator<Item = u32>) -> Vec<u32> {
    let mut out = two_of(&mut *from);
    out.push(first_of(from));
    out
}

trait Shelf {
    fn fill<I: Iterator<Item = u32>>(&mut self, from: I) -> bool;
}

struct Pair(Vec<u32>);

impl Shelf for Pair {
    fn fill<I: Iterator<Item = u32>>(&mut self, from: I) -> bool {
        for n in from {
            self.0.push(n);
            if self.0.len() == 2 {
                return true;
            }
        }
        false
    }
}

struct Every<I> {
    from: I,
    step: usize,
}

impl<I: Iterator<Item = u32>> Every<I> {
    fn new(from: I, step: usize) -> Self {
        Every { from, step }
    }
    fn go(&mut self) -> Option<u32> {
        self.from.nth(self.step - 1)
    }
}

fn main() {
    // one of the library's, of a Vec
    let mut stock = vec![1, 2, 3, 4, 5, 6, 7, 8, 9].into_iter();
    println!("{} {:?}", first_of(&mut stock), two_of(&mut stock));
    println!("{} {:?}", sum_of_two(&mut stock), stock.next());
    let mut every = Every::new(&mut stock, 2);
    println!("{:?} {:?}", every.go(), every.go());
    println!("{:?}", stock.next());

    // one of the program's
    let mut down = Countdown(8);
    println!("{} {:?} {}", first_of(&mut down), two_of(&mut down), down.0);
    println!("{} {}", sum_of_two(&mut down), down.0);
    println!("{:?}", by_halves(&mut down));

    // a range
    let mut numbers = 10..20;
    println!("{} {:?}", first_of(&mut numbers), two_of(&mut numbers));
    println!("{} {:?}", sum_of_two(&mut numbers), numbers);

    println!("{:?}", by_halves(vec![1, 2, 3, 4, 5, 6]));
    println!("{:?}", behind_an_object(&mut (1..9).map(|n| n * n)));

    // text, a part at a time
    let mut letters: Peekable<Chars> = "key=value;rest".chars().peekable();
    let key = word(&mut letters);
    letters.next();
    println!("{key} {} {:?}", up_to(&mut letters, ';'), letters.peek());

    // shelves filled from what the one before left
    let mut from = 1..6;
    loop {
        let mut shelf = Pair(Vec::new());
        let full = shelf.fill(&mut from);
        println!("{:?} {full}", shelf.0);
        if !full {
            break;
        }
    }

    // what the library takes
    let mut rest = 1..12;
    let mut all = vec![0];
    all.extend((&mut rest).take(2));
    let named: Vec<(char, i32)> = "ab".chars().zip(&mut rest).collect();
    println!("{all:?} {named:?} {rest:?}");
    let chained: Vec<i32> = [0].into_iter().chain((&mut rest).take(2)).collect();
    println!("{chained:?} {rest:?}");
    all.extend(&mut rest);
    println!("{all:?} {rest:?}");
    let mut down = Countdown(5);
    let named: Vec<(char, u32)> = "xy".chars().zip(&mut down).collect();
    println!("{named:?} {}", down.0);
}
