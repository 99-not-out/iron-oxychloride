//! What a trait object can do beyond what its trait says: `impl dyn Shape`
//! gives it methods of its own, and `impl Display for dyn Shape` and
//! `impl Report for dyn Shape` a trait. And an impl for every type that is a
//! Shape, `T: Shape + ?Sized`, is one for a `dyn Shape` too.

use std::collections::HashSet;
use std::fmt;
use std::hash::{Hash, Hasher};
use std::rc::Rc;

trait Shape {
    fn area(&self) -> u32;
    fn name(&self) -> String {
        "a shape".to_string()
    }
    fn grow(&mut self, by: u32);
}

struct Square(u32);

struct Strip {
    long: u32,
    wide: u32,
}

impl Shape for Square {
    fn area(&self) -> u32 {
        self.0 * self.0
    }
    fn name(&self) -> String {
        format!("square {}", self.0)
    }
    fn grow(&mut self, by: u32) {
        self.0 += by;
    }
}

impl Shape for Strip {
    fn area(&self) -> u32 {
        self.long * self.wide
    }
    fn grow(&mut self, by: u32) {
        self.long += by;
    }
}

impl Shape for u32 {
    fn area(&self) -> u32 {
        *self
    }
    fn grow(&mut self, by: u32) {
        *self += by;
    }
}

impl dyn Shape {
    const LARGE: u32 = 10;

    fn is_large(&self) -> bool {
        self.area() >= Self::LARGE
    }
    fn double(&mut self) -> u32 {
        let by = self.area();
        self.grow(by);
        self.area()
    }
    fn of(side: u32) -> Box<dyn Shape> {
        if side == 0 {
            Box::new(1u32)
        } else {
            Box::new(Square(side))
        }
    }
    fn count_in<I: Iterator<Item = u32>>(&self, areas: I) -> usize {
        areas.filter(|area| *area == self.area()).count()
    }
}

impl<'s> dyn Shape + 's {
    fn larger<'a>(&'a self, other: &'a (dyn Shape + 's)) -> &'a (dyn Shape + 's) {
        if other.area() > self.area() {
            other
        } else {
            self
        }
    }
}

impl fmt::Display for dyn Shape {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "<{} of {}>", self.name(), self.area())
    }
}

impl fmt::Debug for dyn Shape {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Shape").field("area", &self.area()).finish()
    }
}

impl PartialEq for dyn Shape {
    fn eq(&self, other: &dyn Shape) -> bool {
        self.area() == other.area()
    }
}

impl Eq for dyn Shape {}

impl Hash for dyn Shape {
    fn hash<H: Hasher>(&self, state: &mut H) {
        self.area().hash(state);
    }
}

trait Report {
    fn report(&self) -> String;
    fn twice(&self) -> String {
        format!("{0} and {0}", self.report())
    }
}

impl Report for dyn Shape {
    fn report(&self) -> String {
        format!("reported {}", self)
    }
}

impl Report for str {
    fn report(&self) -> String {
        format!("said {}", self)
    }
}

fn read<R: Report + ?Sized>(what: &R) -> String {
    what.twice()
}

/// For every Shape, with a size or without.
trait Halved {
    fn half(&self) -> u32;
}

impl<T: Shape + ?Sized> Halved for T {
    fn half(&self) -> u32 {
        self.area() / 2
    }
}

/// An object of one trait that is made one of another by an impl for it.
trait Named {
    fn title(&self) -> String;
}

impl Named for dyn Shape {
    fn title(&self) -> String {
        self.name().to_uppercase()
    }
}

impl Named for Box<dyn Shape> {
    fn title(&self) -> String {
        format!("boxed {}", (**self).title())
    }
}

trait Event<T> {
    fn at(&self) -> T;
}

struct Bell(u8);

impl Event<u8> for Bell {
    fn at(&self) -> u8 {
        self.0
    }
}

impl Event<String> for Bell {
    fn at(&self) -> String {
        format!("{} bells", self.0)
    }
}

impl dyn Event<u8> {
    fn late(&self) -> bool {
        self.at() > 4
    }
}

impl<'a> dyn Event<String> + 'a {
    fn late(&self) -> String {
        self.at() + ", late"
    }
}

trait Counted {
    fn count(&self) -> u32;
}

/// For an object that may be sent as well, the same is written again.
impl Counted for dyn Shape {
    fn count(&self) -> u32 {
        self.area() / 4
    }
}

impl Counted for dyn Shape + Send {
    fn count(&self) -> u32 {
        self.area() / 4
    }
}

impl dyn Shape + Send {
    fn sent(&self) -> String {
        format!("sent {}", self.count())
    }
}

fn main() {
    let mut shapes: Vec<Box<dyn Shape>> = vec![
        Box::new(Square(3)),
        Box::new(Strip { long: 5, wide: 2 }),
        Box::new(9u32),
    ];
    for shape in &shapes {
        println!(
            "{} {:?} {} {}",
            shape,
            shape,
            shape.is_large(),
            shape.half()
        );
    }
    println!("{:?}", shapes);
    println!("{:>18}|{:#?}", format!("{}", shapes[2]), shapes[0]);
    println!("{} {}", shapes[0].double(), shapes[1].double());
    println!("{}", shapes[0].larger(&*shapes[1]));
    println!("{} {}", <dyn Shape>::of(0), <dyn Shape>::of(2));
    println!("{}", shapes[2].count_in([9, 8, 9].into_iter()));

    println!(
        "{} {}",
        *shapes[2] == *<dyn Shape>::of(3),
        &*shapes[0] == &*shapes[1]
    );
    println!("{}", shapes[2] == <dyn Shape>::of(3));
    let mut seen: HashSet<Rc<dyn Shape>> = HashSet::new();
    println!("{}", seen.insert(Rc::new(Square(2))));
    println!("{}", seen.insert(Rc::new(Strip { long: 4, wide: 1 })));
    println!("{}", seen.insert(Rc::new(5u32)));

    println!("{}", shapes[2].report());
    println!("{}", read(&*shapes[2]));
    println!("{} {}", read("so"), "so".report());
    println!("{} {}", Square(4).half(), 7u32.half());
    println!("{}", (*shapes[1]).title());
    println!("{}", shapes[1].title());

    let bell: Box<dyn Event<u8>> = Box::new(Bell(5));
    let said: &dyn Event<String> = &Bell(6);
    println!("{} {}", bell.late(), said.late());

    let (kept, sent): (&dyn Shape, Box<dyn Shape + Send>) = (&Square(4), Box::new(Square(6)));
    println!("{} {} {}", kept.count(), sent.count(), sent.sent());
}
