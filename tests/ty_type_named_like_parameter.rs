// A type of the program's may have the name that a trait gives its own type
// parameter: `T`, as in `From<T>`; `Rhs`, as in `Add<Rhs>`; `Idx`, as in
// `Index<Idx>`. In an impl of that trait, the name is the program's type.

use std::ops::{Add, Index};

#[derive(Debug, PartialEq)]
enum T {
    Short(u32),
    Long(String),
}

impl From<u32> for T {
    fn from(n: u32) -> T {
        T::Short(n)
    }
}

impl From<&str> for T {
    fn from(text: &str) -> T {
        let made: T = T::Long(text.to_string());
        made
    }
}

impl From<T> for u32 {
    fn from(t: T) -> u32 {
        match t {
            T::Short(n) => n,
            T::Long(text) => text.len() as u32,
        }
    }
}

#[derive(Debug, Clone, Copy)]
struct Rhs(i32);

#[derive(Debug, Clone, Copy)]
struct Metres(i32);

// the argument is an i32, and `Rhs` is the struct
impl Add<i32> for Metres {
    type Output = Rhs;

    fn add(self, more: i32) -> Rhs {
        let sum: Rhs = Rhs(self.0 + more);
        sum
    }
}

// the argument is the struct
impl Add<Rhs> for Metres {
    type Output = Metres;

    fn add(self, more: Rhs) -> Metres {
        Metres(self.0 + more.0)
    }
}

struct Idx(usize);

struct Row {
    cells: Vec<u8>,
}

impl Index<usize> for Row {
    type Output = u8;

    fn index(&self, at: usize) -> &u8 {
        let place: Idx = Idx(at % self.cells.len());
        &self.cells[place.0]
    }
}

// a trait of the program's, with a parameter of the same name
trait Weigh<T> {
    const LIMIT: T;
    fn weigh(&self) -> T;
    fn within(&self) -> bool;
}

struct Crate {
    kilos: u16,
}

impl Weigh<u16> for Crate {
    const LIMIT: u16 = 500;

    fn weigh(&self) -> u16 {
        self.kilos
    }

    fn within(&self) -> bool {
        let label: T = T::from(u32::from(self.kilos));
        label == T::Short(u32::from(self.kilos)) && self.kilos <= Self::LIMIT
    }
}

// and where the impl has a parameter by that name, that is what it means
struct Stack<T> {
    items: Vec<T>,
}

impl<T> From<Vec<T>> for Stack<T> {
    fn from(items: Vec<T>) -> Stack<T> {
        Stack { items }
    }
}

fn main() {
    let short = T::from(7);
    let long = T::from("seven");
    println!("{:?} {:?}", short, long);
    let seven: u32 = short.into();
    println!("{} {}", seven, u32::from(long));

    let sum = Metres(3) + 4;
    let total = Metres(10) + sum;
    println!("{:?} {:?}", sum, total);

    let row = Row { cells: vec![10, 20, 30] };
    println!("{} {}", row[1], row[5]);

    let load = Crate { kilos: 480 };
    println!("{} {} {}", load.weigh(), load.within(), <Crate as Weigh<u16>>::LIMIT);

    let stack = Stack::from(vec!['a', 'b']);
    println!("{}", stack.items.len());
}
