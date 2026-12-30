// What a trait asks of its associated types, `type Item: Display`, is known of them wherever
// the trait is a bound: in generic functions, and in the methods that the trait provides.
use std::collections::BTreeMap;
use std::fmt::{Debug, Display};
use std::ops::Add;

trait Shelf {
    type Item: Display + Clone;
    type Key: Ord + Debug;

    fn first(&self) -> Self::Item;
    fn key(&self) -> Self::Key;

    fn label(&self) -> String {
        format!("{:?}={}", self.key(), self.first())
    }
}

// a trait above, and something more asked of what that one declares
trait Sorted: Shelf
where
    Self::Item: PartialOrd,
{
    fn low(&self, other: &Self) -> bool {
        self.first() < other.first()
    }
}

#[derive(Clone)]
struct Rack(Vec<u32>);

impl Shelf for Rack {
    type Item = u32;
    type Key = String;
    fn first(&self) -> u32 {
        self.0[0]
    }
    fn key(&self) -> String {
        format!("rack{}", self.0.len())
    }
}

impl Sorted for Rack {}

fn shown<S: Shelf>(s: &S) -> String {
    let item = s.first();
    let again = item.clone();
    format!("{} {} {}", item, again, s.label())
}

fn indexed<S: Shelf>(shelves: &[S]) -> BTreeMap<S::Key, String> {
    let mut map = BTreeMap::new();
    for s in shelves {
        map.insert(s.key(), s.first().to_string());
    }
    map
}

fn lower<S: Sorted>(a: &S, b: &S) -> bool
where
    S::Item: PartialOrd,
{
    a.low(b)
}

// a method of the type that the trait gives, called on what a method hands back
trait Weighed {
    fn weight(&self) -> u32;
}

impl Weighed for u8 {
    fn weight(&self) -> u32 {
        *self as u32
    }
}

impl Weighed for String {
    fn weight(&self) -> u32 {
        self.len() as u32 * 10
    }
}

trait Crate {
    type Part: Weighed;
    fn part(&self) -> Self::Part;
    fn doubled(&self) -> u32 {
        self.part().weight() * 2
    }
}

struct Tin;
struct Chest(&'static str);

impl Crate for Tin {
    type Part = u8;
    fn part(&self) -> u8 {
        7
    }
}

impl Crate for Chest {
    type Part = String;
    fn part(&self) -> String {
        self.0.to_string()
    }
    fn doubled(&self) -> u32 {
        1
    }
}

fn heavy<C: Crate>(c: &C) -> u32 {
    c.part().weight() + c.doubled()
}

fn heaviest<C: Crate>(crates: &[C]) -> u32 {
    crates.iter().map(|c| c.part().weight()).max().unwrap_or(0)
}

// a function with no `self`, a constant, and a type that can be added, all by the bound
trait Unit {
    const SIDES: u8;
    type Whole: Add<Output = Self::Whole> + Copy + Debug + PartialEq;
    fn one() -> Self::Whole;
    fn twice() -> Self::Whole {
        Self::one() + Self::one()
    }
}

struct Square;

impl Unit for Square {
    const SIDES: u8 = 4;
    type Whole = f32;
    fn one() -> f32 {
        1.5
    }
}

fn units<U: Unit>() -> String {
    let both = U::one() + U::twice();
    format!("{} {:?} {:?} {}", U::SIDES, both, <U as Unit>::twice(), U::one() == U::one())
}

// an associated type whose own associated type is asked of
trait Train {
    type Car: Crate;
    fn car(&self) -> Self::Car;
    fn load(&self) -> u32 {
        self.car().part().weight()
    }
}

struct Goods;

impl Train for Goods {
    type Car = Chest;
    fn car(&self) -> Chest {
        Chest("coal")
    }
}

fn hauled<T: Train>(t: &T) -> u32 {
    t.load() + t.car().doubled() + heavy(&t.car())
}

fn main() {
    let a = Rack(vec![3, 9]);
    let b = Rack(vec![5]);
    println!("{}", shown(&a));
    println!("{:?}", indexed(&[a.clone(), b.clone()]));
    println!("{} {}", lower(&a, &b), lower(&b, &a));
    println!("{} {} {}", heavy(&Tin), heavy(&Chest("oak")), heaviest(&[Chest("a"), Chest("teak")]));
    println!("{}", units::<Square>());
    println!("{}", hauled(&Goods));
}
