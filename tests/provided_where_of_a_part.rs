// A method that a trait provides to those whose associated type meets a `where` of the
// method's own: it is there for the impls that meet it, and the others are still impls.
use std::fmt::{Debug, Display};

trait Holder {
    type Item;
    fn item(&self) -> &Self::Item;

    fn shown(&self) -> String
    where
        Self::Item: Display,
    {
        self.item().to_string()
    }

    fn pair(&self) -> (Self::Item, Self::Item)
    where
        Self::Item: Clone + Debug,
    {
        (self.item().clone(), self.item().clone())
    }

    fn wide(&self) -> u64
    where
        Self::Item: Copy,
        u64: From<Self::Item>,
    {
        u64::from(*self.item()) + 1
    }

    // one with a parameter of its own beside
    fn beside<T: Display>(&self, other: T) -> String
    where
        Self::Item: Display,
    {
        format!("{}/{}", self.item(), other)
    }
}

struct Plain;
struct Has(Plain);
struct Count(u8);
struct Named(String);
struct Boxed<T>(T);

impl Holder for Has {
    type Item = Plain;
    fn item(&self) -> &Plain {
        &self.0
    }
}

impl Holder for Count {
    type Item = u8;
    fn item(&self) -> &u8 {
        &self.0
    }
}

impl Holder for Named {
    type Item = String;
    fn item(&self) -> &String {
        &self.0
    }
    fn shown(&self) -> String {
        format!("named {}", self.0)
    }
}

impl<T> Holder for Boxed<T> {
    type Item = T;
    fn item(&self) -> &T {
        &self.0
    }
}

fn told<H: Holder>(h: &H) -> String
where
    H::Item: Display,
{
    format!("{} {}", h.shown(), h.beside(1))
}

fn kept<H: Holder>(h: &H) -> usize {
    std::mem::size_of_val(h.item())
}

fn main() {
    let has = Has(Plain);
    let count = Count(7);
    let named = Named(String::from("brig"));
    println!("{} {:?} {} {}", count.shown(), count.pair(), count.wide(), count.beside('x'));
    println!("{} {:?} {}", named.shown(), named.pair(), named.beside(2.5));
    println!("{} {}", told(&count), told(&named));
    println!("{} {} {}", kept(&has), kept(&count), kept(&Boxed(1u32)));
    println!("{} {:?} {}", Boxed(2.5).shown(), Boxed('c').pair(), Boxed(9u16).wide());
    let _ = Boxed(Plain).item();
    let _ = has.item();
}
