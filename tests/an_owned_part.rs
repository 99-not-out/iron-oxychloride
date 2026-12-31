//! What a variant holds is known as soon as the pattern says what the enum is
//! of: a row of `T::Owned` is no `Vec<Step>`, whatever a trait gives that.

use std::borrow::Borrow;

#[derive(Debug, Clone, Copy, PartialEq)]
enum Step {
    Up,
    Down(u8),
}

trait Steps {
    fn get(&self, at: usize) -> Option<&Step>;
    fn first(&self) -> Step;
}

impl Steps for Vec<Step> {
    fn get(&self, at: usize) -> Option<&Step> {
        self.as_slice().get(at + 1)
    }
    fn first(&self) -> Step {
        self[0]
    }
}

enum Side<'a, T: ToOwned + ?Sized> {
    Lent(Vec<&'a T>),
    Kept(Vec<<T as ToOwned>::Owned>),
}

impl<T: ToOwned + ?Sized> Side<'_, T> {
    fn get(&self, at: usize) -> Option<&T> {
        match self {
            Side::Lent(rows) => rows.get(at).copied(),
            Side::Kept(rows) => rows.get(at).map(Borrow::borrow),
        }
    }

    fn front(&self) -> Option<&T> {
        if let Side::Kept(rows) = self {
            return rows.first().map(|row| row.borrow());
        }
        None
    }
}

fn main() {
    let steps = vec![Step::Up, Step::Down(2)];
    println!("{:?} {:?}", steps.get(0), Steps::get(&steps, 0));
    println!("{:?} {:?}", steps.first(), Steps::first(&steps));
    let lent = Side::Lent(vec!["a", "b"]);
    println!("{:?} {:?}", lent.get(1), lent.front());
    let kept: Side<str> = Side::Kept(vec![String::from("c")]);
    println!("{:?} {:?} {:?}", kept.get(0), kept.get(1), kept.front());
}
