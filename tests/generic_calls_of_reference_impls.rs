// A trait that is implemented for references as well: what a generic body calls is the
// impl for the type that its parameter stands for, a reference included, and a method that
// the trait provides calls the impl that it was made for.

trait Count {
    fn count(&self) -> usize;
    fn twice(&self) -> usize {
        self.count() * 2
    }
    fn with(&self, more: usize) -> usize {
        self.twice() + more
    }
}

struct Crate(usize);

impl Count for Crate {
    fn count(&self) -> usize {
        self.0
    }
}

// each reference on the way adds a hundred
impl<T: Count + ?Sized> Count for &T {
    fn count(&self) -> usize {
        (**self).count() + 100
    }
}

fn tallied<T: Count>(of: T) -> usize {
    of.twice()
}

fn lent<T: Count + ?Sized>(of: &T) -> usize {
    of.with(1)
}

// A trait whose method takes what it is called on: for a reference, the reference.
trait Weigh {
    fn weigh(self) -> u32;
}

#[derive(Clone, Copy)]
struct Sack(u32);

impl Weigh for &Sack {
    fn weigh(self) -> u32 {
        self.0 * 10
    }
}

impl Weigh for Sack {
    fn weigh(self) -> u32 {
        self.0 * 100
    }
}

fn of_the_reference<'a, T>(of: &'a T) -> u32
where
    &'a T: Weigh,
{
    of.weigh()
}

fn of_the_value<T: Weigh>(of: T) -> u32 {
    of.weigh()
}

fn of_both<'a, T>(of: &'a T) -> (u32, u32)
where
    T: Weigh + Copy,
    &'a T: Weigh,
{
    ((*of).weigh(), of.weigh())
}

fn main() {
    let held = Crate(4);
    println!("{} {}", held.twice(), (&held).twice());
    println!("{} {}", tallied(&held), tallied(&&held));
    println!("{} {} {}", lent(&held), lent(&&held), held.with(5));
    println!("{}", tallied(held));

    let sack = Sack(3);
    println!("{} {}", of_the_reference(&sack), of_the_value(&sack));
    println!("{} {:?}", of_the_value(sack), of_both(&sack));
}
