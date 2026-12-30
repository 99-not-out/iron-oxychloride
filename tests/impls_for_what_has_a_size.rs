// `impl<T: Laden> Laden for Box<T>` is for a T that has a size, which a trait
// object, a `str` and a slice have not: for those an impl says `?Sized`.

use std::fmt::Debug;
use std::rc::Rc;

trait Laden {
    fn weight(&self) -> u32;
}

impl Laden for u8 {
    fn weight(&self) -> u32 {
        *self as u32
    }
}

impl Laden for str {
    fn weight(&self) -> u32 {
        self.len() as u32
    }
}

impl<T: Laden> Laden for [T] {
    fn weight(&self) -> u32 {
        self.iter().map(|crate_| crate_.weight()).sum()
    }
}

impl<T: Laden> Laden for Box<T> {
    fn weight(&self) -> u32 {
        (**self).weight() + 100
    }
}

impl<T: Laden + ?Sized> Laden for Rc<T> {
    fn weight(&self) -> u32 {
        (**self).weight() + 1000
    }
}

trait Named {
    fn named(&self) -> String;
}

// either way of writing it
impl<T> Named for &T
where
    T: ?Sized + Debug,
{
    fn named(&self) -> String {
        format!("<{self:?}>")
    }
}

fn all(cargo: &[Box<dyn Laden>]) -> Vec<u32> {
    cargo.iter().map(|one| one.weight()).collect()
}

fn main() {
    let cargo: Vec<Box<dyn Laden>> = vec![Box::new(1), Box::new(2), Box::new(Rc::new(3u8))];
    println!("{:?}", all(&cargo));
    println!("{} {}", cargo[0].weight(), Box::new(2u8).weight());
    let one: Box<dyn Laden> = Box::new(4);
    println!("{} {}", one.weight(), Box::new(5).weight());

    let text: Box<str> = "tea".into();
    let shared: Rc<str> = "salt".into();
    println!("{} {}", text.weight(), shared.weight());
    let row: Box<[u8]> = vec![1, 2].into();
    println!("{} {}", row.weight(), Rc::new(7).weight());
    println!("{} {}", (&"rum").named(), (&[1, 2][..]).named());
}
