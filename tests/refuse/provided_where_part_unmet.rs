// A method that a trait provides to those whose associated type meets a `where` of its own
// is not there for an impl that does not: to call it is E0277, for each thing that is asked.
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

    fn pair(&self) -> usize
    where
        Self::Item: Clone + Debug,
    {
        let both = (self.item().clone(), self.item().clone());
        format!("{:?}", both).len()
    }

    fn wide(&self) -> u64
    where
        Self::Item: Copy,
        u64: From<Self::Item>,
    {
        u64::from(*self.item())
    }
}

struct Plain;
struct Has(Plain);

impl Holder for Has {
    type Item = Plain;
    fn item(&self) -> &Plain {
        &self.0
    }
}

fn generic<H: Holder>(h: &H) -> String
where
    H::Item: Display,
{
    h.shown()
}

fn unasked<H: Holder>(h: &H) -> String {
    h.shown()
}

fn main() {
    let h = Has(Plain);
    println!("{}", h.shown());
    println!("{}", h.pair());
    println!("{}", h.wide());
    println!("{}", Holder::shown(&h));
    println!("{}", <Has as Holder>::wide(&h));
    println!("{}", generic(&h));
}
