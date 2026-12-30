// A bound that asks an associated type to be one type, of a type that makes
// it another: each is an error of its own, where the type came from.

use std::fmt::Debug;

struct Ingot;

struct Mould {
    depth: u8,
}

trait Cast {
    type Metal;
    fn pour(&self) -> Self::Metal;
}

impl Cast for Mould {
    type Metal = u8;
    fn pour(&self) -> u8 {
        self.depth
    }
}

struct Foundry;

impl Foundry {
    fn fill<T: Cast<Metal = String>>(&self, _mould: T) {}
}

fn lent<T: ToOwned<Owned = String> + ?Sized>(_t: &T) {}
fn poured<T: Cast<Metal = String>>(_t: &T) {}
fn ordered<T: Cast<Metal = String>>() {}
fn matched<T: Cast<Metal = String>>(_a: &T, _b: &T) {}
fn stamped<T: Cast<Metal = u16> + Debug>(_t: T) {}

fn main() {
    // the one argument that is of the type
    poured(&Mould { depth: 1 });
    lent(&7u8);
    // and it is the argument that is pointed at, whatever the turbofish says
    poured::<Mould>(&Mould { depth: 2 });
    lent::<[u8]>(&[1u8][..]);
    // no argument: the type that the turbofish gives
    ordered::<Mould>();
    // two arguments of the type: the type of the turbofish, or what is called
    matched::<Mould>(&Mould { depth: 3 }, &Mould { depth: 4 });
    matched(&Mould { depth: 5 }, &Mould { depth: 6 });
    // a method's own parameter
    Foundry.fill(Mould { depth: 7 });
    Foundry.fill::<Mould>(Mould { depth: 8 });
    // with another bound that is not met either
    stamped(Mould { depth: 9 });
    // the trait is not implemented at all, and what is asked of it is not so either
    lent(&Ingot);
}
