// A trait object says all that its traits are given: each type parameter that
// has no default, and each associated type, those of the traits above it too.
// A bound says the type parameters, and so does an impl. And what is made an
// object has to be one of what is said.

trait Listener<E> {
    fn hear(&mut self, event: &E) -> bool;
}

trait Route<From, To = From> {
    fn lead(&self, from: From) -> To;
}

trait Feed {
    type Item;
    fn pull(&mut self) -> Option<Self::Item>;
}

trait Tray: Feed {
    type Mark;
    fn mark(&self) -> Self::Mark;
}

trait Blend<Other = Self> {
    fn blend(&self, other: &Other) -> u8;
}

trait Plain {
    fn plain(&self) -> u8;
}

struct Porch(u8);

impl Listener<u8> for Porch {
    fn hear(&mut self, event: &u8) -> bool {
        self.0 == *event
    }
}

impl Feed for Porch {
    type Item = u8;
    fn pull(&mut self) -> Option<u8> {
        Some(self.0)
    }
}

fn no_event(_: &dyn Listener) {}
fn one_of_two(_: &dyn Route) {}
fn too_many(_: Box<dyn Listener<u8, u16>>) {}
fn none_wanted(_: &dyn Plain<u8>) {}
fn no_item(_: &mut dyn Feed) {}
fn no_item_above(_: &dyn Tray<Mark = u8>) {}
fn no_such_item(_: &dyn Feed<Item = u8, Weight = u8>) {}
fn of_itself(_: &dyn Blend) {}
fn in_a_bound<L: Listener>(_: L) {}
fn in_an_impl_trait(_: impl Listener<u8, u8>) {}

fn main() {}
