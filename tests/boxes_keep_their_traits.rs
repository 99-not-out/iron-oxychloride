// What a trait's function is called on by the trait's own name is the value as
// it is, a Box too; what a trait object gives says what a number in it is; and
// what a trait says of `Self` it says by the traits above it.

use std::fmt::Display;
use std::pin::Pin;
use std::rc::Rc;

trait Framed {
    fn framed(self) -> String;
    fn width(&self) -> usize;
}

impl<T: Display> Framed for T {
    fn framed(self) -> String {
        format!("[{self}]")
    }

    fn width(&self) -> usize {
        self.to_string().len()
    }
}

fn boxed() -> Box<dyn Display> {
    Box::new(345)
}

fn pinned() -> Pin<Box<dyn Display>> {
    Box::pin("pinned")
}

trait Gives {
    type Output;
    fn give(&self) -> Self::Output;
}

struct Has<T>(T);

impl<T: Copy> Gives for Has<T> {
    type Output = T;

    fn give(&self) -> T {
        self.0
    }
}

fn wide() -> Box<dyn Gives<Output = u64>> {
    Box::new(Has(3))
}

// `Self::Output` is that of Gives, whatever else has one
trait GivesMore: Gives + Sized {
    fn changed<T, G: Fn(Self::Output) -> T>(&self, change: G) -> T {
        change(self.give())
    }

    fn kept<'a>(self) -> Rc<dyn Gives<Output = Self::Output> + 'a>
    where
        Self: 'a,
    {
        Rc::new(self)
    }
}

impl<G: Gives> GivesMore for G {}

// what is in a Box that a `&mut` leads to, as a whole
struct Dial {
    at: u32,
}

fn turn(dial: &mut Box<Dial>, by: u32) {
    **dial = Dial { at: dial.at + by };
}

// a part of what a bound says of a bound
trait Pointer {
    type Target: ?Sized;
    fn target(&self) -> &Self::Target;
}

trait Handle: Pointer {}

struct Boxed<T>(Box<T>);

impl<T> Pointer for Boxed<T> {
    type Target = T;

    fn target(&self) -> &T {
        &self.0
    }
}

impl<T> Handle for Boxed<T> {}

fn said<H: Handle>(handle: &H) -> String
where
    H::Target: Display,
{
    format!("to {}", handle.target())
}

// what a trait says of a type that it has is what a bound says of the trait
trait Store {
    type Error;
    type Table: Lookup<Error = Self::Error>;
    fn open(self) -> Self::Table;
}

trait Lookup {
    type Error;
    fn look(&self, key: u32) -> Result<u32, Self::Error>;
}

struct Upto(u32);

impl Store for Upto {
    type Error = String;
    type Table = Upto;

    fn open(self) -> Upto {
        self
    }
}

impl Lookup for Upto {
    type Error = String;

    fn look(&self, key: u32) -> Result<u32, String> {
        if key < self.0 {
            Ok(key * 10)
        } else {
            Err(format!("no {key}"))
        }
    }
}

fn why_not<S: Store<Error = String>>(store: S, key: u32) -> String {
    match store.open().look(key) {
        Ok(n) => n.to_string(),
        Err(why) => why + "!",
    }
}

fn main() {
    println!("{} {}", why_not(Upto(3), 2), why_not(Upto(3), 3));
    println!("{} {}", Framed::framed(boxed()), Framed::width(&boxed()));
    println!("{} {}", Framed::framed(pinned()), pinned().framed());
    println!(
        "{} {}",
        Framed::framed(Box::new(4)),
        Framed::width(&Box::new("four"))
    );

    println!("{}", wide().give() + (1 << 40));
    let small: &dyn Gives<Output = u8> = &Has(255);
    println!("{}", small.give().wrapping_add(1));
    println!("{}", Has(4i8).changed(|n| n - 5));
    println!("{}", Has("rc").kept().give());

    let mut dial = Box::new(Dial { at: 3 });
    turn(&mut dial, 4);
    println!("{}", dial.at);
    println!("{}", said(&Boxed(Box::new(2.5))));
}
