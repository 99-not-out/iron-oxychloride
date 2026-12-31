// `impl<T: Trait> Trait for &mut T`: what is lent to be changed does what the
// thing itself does.
use std::cell::RefCell;

trait Tally {
    type Refusal;
    const KIND: &'static str;

    fn count(&mut self, n: u32) -> Result<u32, Self::Refusal>;
    fn total(&self) -> u32;

    fn twice(&mut self, n: u32) -> Result<u32, Self::Refusal> {
        self.count(n)?;
        self.count(n)
    }
}

#[derive(Debug, Default)]
struct Sheet {
    rows: Vec<u32>,
    most: usize,
}

impl Tally for Sheet {
    type Refusal = String;
    const KIND: &'static str = "sheet";

    fn count(&mut self, n: u32) -> Result<u32, String> {
        if self.rows.len() == self.most {
            return Err(format!("no room for {n}"));
        }
        self.rows.push(n);
        Ok(self.total())
    }

    fn total(&self) -> u32 {
        self.rows.iter().sum()
    }
}

impl Tally for u32 {
    type Refusal = ();
    const KIND: &'static str = "number";

    fn count(&mut self, n: u32) -> Result<u32, ()> {
        *self += n;
        Ok(*self)
    }

    fn total(&self) -> u32 {
        *self
    }
}

impl<'a, T: Tally + 'a> Tally for &'a mut T {
    type Refusal = T::Refusal;
    const KIND: &'static str = T::KIND;

    fn count(&mut self, n: u32) -> Result<u32, Self::Refusal> {
        (**self).count(n)
    }

    fn total(&self) -> u32 {
        (**self).total()
    }
}

fn fill<T: Tally>(mut tally: T, with: &[u32]) -> Result<u32, T::Refusal> {
    for n in with {
        tally.count(*n)?;
    }
    tally.twice(1)
}

// Handed on for as long as it takes, and there again afterwards.
fn in_turns<T: Tally>(tally: &mut T, rounds: u32) -> u32 {
    if rounds == 0 {
        return tally.total();
    }
    let _ = fill(&mut *tally, &[rounds]);
    in_turns(tally, rounds - 1)
}

trait Step {
    fn step(&mut self);
}

impl Step for i32 {
    fn step(&mut self) {
        *self += 1;
    }
}

impl<S: Step + ?Sized> Step for &mut S {
    fn step(&mut self) {
        (**self).step();
        (**self).step();
    }
}

fn walk(mut feet: impl Step) {
    feet.step();
}

fn walk_all(feet: &mut [&mut dyn Step]) {
    for foot in feet.iter_mut() {
        foot.step();
    }
}

trait Note {
    fn note(&mut self, text: &str);
}

struct Board(RefCell<Vec<String>>);

// A `&Board` is enough to write on it; and which board it is can be changed.
impl Note for &Board {
    fn note(&mut self, text: &str) {
        self.0.borrow_mut().push(text.to_string());
    }
}

struct Basket(Vec<i32>);

impl<'a> IntoIterator for &'a mut Basket {
    type Item = &'a mut i32;
    type IntoIter = std::slice::IterMut<'a, i32>;

    fn into_iter(self) -> Self::IntoIter {
        self.0.iter_mut()
    }
}

fn main() {
    let mut sheet = Sheet {
        most: 6,
        ..Sheet::default()
    };
    println!("{:?}", fill(&mut sheet, &[4, 5]));
    println!("{:?}", fill(&mut sheet, &[7]));
    println!("{sheet:?}");
    println!("{:?}", fill(sheet, &[]));
    let mut n = 10u32;
    println!("{:?} {n}", fill(&mut n, &[1, 2]).map(|total| total * 2));
    println!("{} {n}", in_turns(&mut n, 3));
    println!("{} {}", <&mut Sheet>::KIND, <&mut u32 as Tally>::KIND);

    let (mut a, mut b) = (5, 50);
    walk(&mut a);
    walk(b);
    println!("{a} {b}");
    walk_all(&mut [&mut a, &mut b]);
    println!("{a} {b}");

    let board = Board(RefCell::new(vec![]));
    let mut writer = &board;
    writer.note("first");
    (&board).note("second");
    println!("{:?}", board.0.borrow());

    let mut basket = Basket(vec![1, 2, 3]);
    for apples in &mut basket {
        *apples *= 10;
    }
    println!("{:?}", basket.0);
}
