// A Default of a type that has none. Where the type is written out where
// `default` is named, rustc says that there is no such function for it, by
// what it asks of what it holds (E0599): of the types of the library that
// have a Default where what they hold has one. Where the type is found out
// from what is wanted, it is the trait that is not implemented (E0277), and
// that is said of the type that is the reason.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

struct Lamp;

#[derive(Debug)]
struct Wick(u8);

fn found_out() {
    let _a: Lamp = Default::default();
    let _b: Rc<Lamp> = Rc::default();
    let _c: Box<Lamp> = Box::default();
    let _d: RefCell<Lamp> = Default::default();
    let _e: [Lamp; 2] = Default::default();
    let _f: (u8, Lamp) = Default::default();
    let _g: Rc<RefCell<Lamp>> = Rc::default();
    let _h: Rc<Lamp> = Default::default();
    let _i: Wick = Default::default();
}

fn written_out() {
    let _a = Rc::<Lamp>::default();
    let _b = <(Lamp, u8)>::default();
    let _c = Cell::<Lamp>::default();
    let _d = Box::<Wick>::default();
    let _e = <[Lamp; 2]>::default();
    let _f = Rc::<RefCell<Lamp>>::default();
    let _g = <Rc<Lamp>>::default();
    let _h = <Lamp as Default>::default();
    let _i = <Rc<Wick> as Default>::default();
}

// whatever is in them, these have one
fn empty() {
    let _a = Option::<Lamp>::default();
    let _b = Vec::<Lamp>::default();
    let _c: Vec<Lamp> = Vec::default();
    let _d: Option<Lamp> = Default::default();
}

fn main() {
    found_out();
    written_out();
    empty();
}
