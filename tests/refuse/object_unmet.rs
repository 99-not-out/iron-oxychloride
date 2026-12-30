// A value passes as a trait object, or as an `impl Trait`, where its type
// implements the trait. Where it does not, rustc says E0277 at the value:
// and so it does of what a function of the trait is called on, or is to make.

use std::fmt::Debug;
use std::rc::Rc;

struct Pebble;

#[derive(Debug)]
struct Slate(u8);

trait Shape {
    fn area(&self) -> f64;
    fn unit() -> Self
    where
        Self: Sized;
}

impl Shape for Slate {
    fn area(&self) -> f64 {
        self.0 as f64
    }
    fn unit() -> Slate {
        Slate(1)
    }
}

impl<T: Shape> Shape for Option<T> {
    fn area(&self) -> f64 {
        match self {
            Some(it) => it.area(),
            None => 0.0,
        }
    }
    fn unit() -> Option<T> {
        None
    }
}

fn drawn(_it: &dyn Shape) {}
fn shown(_it: impl Shape) {}
fn boxed(_it: Box<dyn Shape>) {}
fn listed(_it: &dyn Debug) {}

fn as_objects() {
    let _b: Box<dyn Shape> = Box::new(Pebble);
    boxed(Box::new(Pebble));
    let _all: Vec<Box<dyn Shape>> = vec![Box::new(Slate(1)), Box::new(Pebble)];
    let _d: Box<dyn Debug> = Box::new(Pebble);
    let held = Rc::new(Slate(1));
    drawn(&held);
    let inner: Option<Pebble> = None;
    drawn(&inner);
    let _o: Box<dyn Shape> = Box::new(Some(Pebble));
    let _c = &Pebble as &dyn Shape;
}

fn lent() {
    let _r: &dyn Shape = &Pebble;
}

fn lent_to_a_function() {
    drawn(&Pebble);
}

fn lent_to_be_listed() {
    listed(&Pebble);
}

fn as_impls() {
    shown(Pebble);
    shown(&Slate(1));
    shown(Some(Pebble));
    let spare: Option<Pebble> = None;
    shown(spare);
}

fn by_the_trait() {
    let _a = Shape::area(&Pebble);
    let _u: Pebble = Shape::unit();
    let _b = <Pebble as Shape>::area(&Pebble);
    let _v = <Pebble as Shape>::unit();
    let _w = <Option<Pebble> as Shape>::unit();
}

fn main() {
    as_objects();
    lent();
    lent_to_a_function();
    lent_to_be_listed();
    as_impls();
    by_the_trait();
}
