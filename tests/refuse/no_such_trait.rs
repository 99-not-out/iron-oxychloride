// A trait that nothing can be found for, wherever one is named: in the
// `impl` of one for a type, in a bound of a function, of a type or of an
// `impl`, after `where`, above another trait, behind `dyn` and `impl`. Each
// is said, and the rest of the program is gone over.

struct Lamp;

impl Signalling for Lamp {}

fn trimmed<T: Wicked>(lamp: T) -> T {
    lamp
}

fn lit<T>(lamp: T) -> T
where
    T: Burning,
{
    lamp
}

fn carried(lamp: &dyn Portable) {}

fn hung(lamp: impl Hooked) {}

trait Kept: Polished {
    fn kept(&self) -> bool {
        true
    }
}

impl Kept for Lamp {}

trait Shown {
    fn shown(&self) -> bool;
}

impl<T: Glazed> Shown for T {
    fn shown(&self) -> bool {
        true
    }
}

struct Rack<T: Racked> {
    lamps: Vec<T>,
}

enum Stowed<T>
where
    T: Crated,
{
    One(T),
    Nothing,
}

// (a trait of the library's that nothing has brought in is no trait here)
struct Shade<T: Display> {
    glass: T,
}

fn boxed() -> Box<dyn Lidded> {
    Box::new(Lamp)
}

fn lent(lamp: Lamp) -> impl Returned {
    lamp
}

fn main() {
    let rack = Rack { lamps: vec![Lamp] };
    let stowed = Stowed::One(Lamp);
    println!("{} {}", Lamp.kept(), Lamp.shown());
}
