// A type parameter of a method has the name of one of whoever calls it: the
// two have nothing to do with each other.
use std::fmt::Debug;

trait Berth: Sized {
    type Mark: Debug;

    fn moored<T: Copy>(line: T) -> Self;
    fn marked<T: Into<u32>>(depth: T) -> Self::Mark;
    fn blank<T: Default>() -> (Self, T);
    fn beside<T: Clone>(self, other: T) -> (Self, T) {
        (self, other.clone())
    }
}

#[derive(Debug, Clone, PartialEq)]
struct Quay(u32);

impl Berth for Quay {
    type Mark = String;

    fn moored<T: Copy>(_: T) -> Self {
        Quay(1)
    }
    fn marked<T: Into<u32>>(depth: T) -> String {
        format!("{} fathoms", depth.into())
    }
    fn blank<T: Default>() -> (Quay, T) {
        (Quay(0), T::default())
    }
}

fn moor<T: Berth>(line: char) -> T {
    T::moored(line)
}

fn mark<T: Berth>(depth: u8) -> T::Mark {
    T::marked(depth)
}

fn blank<T: Berth>() -> (T, u8) {
    T::blank::<u8>()
}

fn beside<T: Berth>(berth: T, n: i64) -> (T, i64) {
    berth.beside(n)
}

// here the two are one, since one is handed to the other
fn twice<T: Berth + Clone>(berth: T) -> (T, T) {
    let other = berth.clone();
    berth.beside(other)
}

// the trait's own parameter is the caller's T
trait Swap<U> {
    fn swap<T: Debug>(&self, given: U, note: T) -> (U, String);
}

struct Desk;

impl<U> Swap<U> for Desk {
    fn swap<T: Debug>(&self, given: U, note: T) -> (U, String) {
        (given, format!("{:?}", note))
    }
}

fn swapped<T, D: Swap<T>>(desk: &D, given: T) -> (T, String) {
    desk.swap(given, [1, 2])
}

// a method of an impl that has parameters
trait Labelled {
    fn labelled<T: Debug>(self, label: T) -> (Self, String)
    where
        Self: Sized;
}

#[derive(Debug)]
struct Crate<C>(C);

impl<C> Labelled for Crate<C> {
    fn labelled<T: Debug>(self, label: T) -> (Self, String) {
        (self, format!("<{:?}>", label))
    }
}

impl<C> Crate<C> {
    fn weighed<T: Into<f64>>(self, by: T) -> (Crate<C>, f64) {
        (self, by.into())
    }
}

fn labelled<T>(what: T) -> (Crate<T>, String) {
    Crate(what).labelled(7u8)
}

fn weighed<T>(what: T) -> (Crate<T>, f64) {
    Crate(what).weighed(2.5f32)
}

// what an associated type is bound by
trait Harbour {
    type Berth: Berth;
    fn first(&self) -> Self::Berth;
}

struct Port;

impl Harbour for Port {
    type Berth = Quay;
    fn first(&self) -> Quay {
        Quay(9)
    }
}

fn first<T: Harbour>(harbour: &T) -> (T::Berth, bool) {
    harbour.first().beside(true)
}

struct Fleet<T>(Vec<T>);

impl<T: Berth + Clone> Fleet<T> {
    fn with(mut self, line: &str) -> Self {
        self.0.push(T::moored(line));
        self
    }
    fn paired(&self) -> Vec<(T, usize)> {
        self.0
            .iter()
            .enumerate()
            .map(|(i, berth)| berth.clone().beside(i))
            .collect()
    }
}

fn main() {
    println!("{:?} {:?}", moor::<Quay>('a'), mark::<Quay>(12));
    println!("{:?} {:?}", blank::<Quay>(), beside(Quay(3), -4));
    println!("{:?}", twice(Quay(5)));
    println!("{:?}", swapped(&Desk, "key"));
    println!("{:?} {:?}", labelled("tea"), weighed(vec![1]));
    println!("{:?}", first(&Port));
    println!("{:?}", Fleet(vec![Quay(8)]).with("bow").paired());
}
