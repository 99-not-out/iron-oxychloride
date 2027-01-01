// A struct that is the last of what it holds may lose sight of what that is: a
// `Box<Crated<Tin>>` is a `Box<Crated<dyn Stowed>>` where one is wanted.

use std::mem::ManuallyDrop;
use std::ops::{Deref, DerefMut};

trait Stowed {
    fn weight(&self) -> u32;
    fn soak(&mut self) {}
}

#[derive(Clone)]
struct Tin(u32);

impl Stowed for Tin {
    fn weight(&self) -> u32 {
        self.0
    }
}

impl Stowed for u32 {
    fn weight(&self) -> u32 {
        *self
    }
    fn soak(&mut self) {
        *self *= 2
    }
}

impl Drop for Tin {
    fn drop(&mut self) {
        println!("the tin of {} is opened", self.0);
    }
}

struct Crated<T: ?Sized> {
    mark: char,
    slats: u32,
    inside: T,
}

impl<T: Stowed + ?Sized> Stowed for Crated<T> {
    fn weight(&self) -> u32 {
        self.slats + self.inside.weight()
    }
    fn soak(&mut self) {
        self.slats += 1;
        self.inside.soak();
    }
}

impl<T: ?Sized> Drop for Crated<T> {
    fn drop(&mut self) {
        println!("crate {} is broken up", self.mark);
    }
}

fn crated<T>(mark: char, inside: T) -> Crated<T> {
    Crated {
        mark,
        slats: 3,
        inside,
    }
}

// what is in one of these is never dropped, and is found through a Deref
struct Kept<T: ?Sized>(ManuallyDrop<T>);

impl<T> Kept<T> {
    fn new(value: T) -> Self {
        Kept(ManuallyDrop::new(value))
    }
}

impl<T: ?Sized> Deref for Kept<T> {
    type Target = T;
    fn deref(&self) -> &T {
        &self.0
    }
}

impl<T: ?Sized> DerefMut for Kept<T> {
    fn deref_mut(&mut self) -> &mut T {
        &mut self.0
    }
}

// the iterators of a crate that gives out one type for several of them
trait Walk<'a, T: 'a>: DoubleEndedIterator<Item = &'a T> + ExactSizeIterator {
    fn twin(&self) -> Box<Kept<dyn Walk<'a, T> + 'a>>;
}

impl<'a, T: 'a, I> Walk<'a, T> for I
where
    I: DoubleEndedIterator<Item = &'a T> + ExactSizeIterator + Clone + 'a,
{
    fn twin(&self) -> Box<Kept<dyn Walk<'a, T> + 'a>> {
        Box::new(Kept::new(self.clone()))
    }
}

struct Each<'a, T> {
    inner: Box<Kept<dyn Walk<'a, T> + 'a>>,
}

impl<'a, T> Clone for Each<'a, T> {
    fn clone(&self) -> Self {
        Each {
            inner: self.inner.twin(),
        }
    }
}

impl<'a, T> Iterator for Each<'a, T> {
    type Item = &'a T;
    fn next(&mut self) -> Option<&'a T> {
        self.inner.next()
    }
}

impl<T> DoubleEndedIterator for Each<'_, T> {
    fn next_back(&mut self) -> Option<Self::Item> {
        self.inner.next_back()
    }
}

fn each(names: &[String]) -> Each<'_, String> {
    Each {
        inner: Box::new(Kept::new(names.iter())),
    }
}

fn nothing<'a>() -> Each<'a, String> {
    Each {
        inner: Box::new(Kept::new([].iter())),
    }
}

fn heavier(one: &Crated<dyn Stowed>, other: &Crated<dyn Stowed>) -> char {
    if one.weight() > other.weight() {
        one.mark
    } else {
        other.mark
    }
}

fn total(row: &Crated<[u32]>) -> u32 {
    row.inside.iter().sum::<u32>() + row.slats
}

fn lent(what: &dyn Stowed) -> u32 {
    what.weight()
}

fn main() {
    let mut hold: Vec<Box<Crated<dyn Stowed>>> =
        vec![Box::new(crated('a', Tin(40))), Box::new(crated('b', 7u32))];
    for each in &mut hold {
        each.soak();
        each.inside.soak();
        each.slats += 10;
    }
    for each in &hold {
        println!("{} {} {}", each.mark, each.slats, each.weight());
    }
    hold.remove(0);
    println!("one is gone");
    drop(hold);

    // a crate in a crate, and one that is only lent
    let nested: Box<Crated<Crated<dyn Stowed>>> = Box::new(crated('c', crated('d', 5u32)));
    println!("{} {}", nested.weight(), nested.inside.mark);
    println!("{}", heavier(&crated('e', 1u32), &crated('f', 2u32)));
    println!("{}", total(&crated('g', [1, 2, 3])));

    let kept: Box<Kept<dyn Stowed>> = Box::new(Kept::new(Tin(9)));
    println!("{} {}", kept.weight(), lent(&**kept));

    let names = ["Ada".to_string(), "Bee".to_string(), "Cob".to_string()];
    let mut walk = each(&names);
    println!("{:?} {:?}", walk.next(), walk.inner.len());
    let twin = walk.clone();
    println!("{:?} {:?}", walk.next_back(), walk.next_back());
    println!("{:?} {:?}", walk.next(), twin.collect::<Vec<_>>());
    println!("{}", nothing().count());
}
