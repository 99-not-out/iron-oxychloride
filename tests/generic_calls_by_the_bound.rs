// What a generic body calls is what its bounds name, whatever the type that
// it is used with has of its own by the same name.
use std::collections::hash_map::DefaultHasher;
use std::fmt::Display;
use std::hash::{Hash, Hasher};

trait Area {
    const SIDES: u32;
    fn area(&self) -> i32;
    fn unit() -> Self;
    fn doubled(&self) -> i32 {
        self.area() * 2
    }
    fn against(&self, other: &Plot) -> (i32, i32) {
        (self.area(), other.area())
    }
    fn sides_twice() -> u32 {
        Self::SIDES * 2
    }
    fn fresh_area() -> i32
    where
        Self: Sized,
    {
        Self::unit().area()
    }
}

#[derive(Debug, Clone, PartialEq)]
struct Plot(i32);

// Each of these is the type's own, and not the trait's.
impl Plot {
    const SIDES: u32 = 100;
    fn area(&self) -> i32 {
        -self.0
    }
    fn unit() -> Plot {
        Plot(-1)
    }
    fn doubled(&self) -> i32 {
        -2
    }
}

impl Area for Plot {
    const SIDES: u32 = 4;
    fn area(&self) -> i32 {
        self.0 * self.0
    }
    fn unit() -> Plot {
        Plot(1)
    }
}

fn measured<T: Area>(plot: &T) -> i32 {
    plot.area()
}

fn by_value<T: Area>(plot: T) -> i32 {
    plot.area() + plot.doubled()
}

fn made<T: Area>() -> T {
    T::unit()
}

fn sides<T: Area>() -> u32 {
    T::SIDES
}

fn sides_of<T: Area>(_plot: &T) -> u32 {
    T::SIDES + <T as Area>::SIDES
}

// One of the two came as the parameter, and the other is a Plot by name.
fn both<T: Area>(given: &T, named: &Plot) -> (i32, i32) {
    (given.area(), named.area())
}

fn through<T>(plot: &T) -> i32
where
    T: Area,
{
    let again = plot;
    let inner = || again.area();
    inner() + [plot].iter().map(|p| p.area()).sum::<i32>()
}

struct Fenced<T>(T, T);

impl<T: Area> Fenced<T> {
    fn total(&self) -> i32 {
        self.0.area() + self.1.area()
    }
    fn corners() -> u32 {
        T::SIDES * 2
    }
}

impl<T: Area> Area for Fenced<T> {
    const SIDES: u32 = T::SIDES + 1;
    fn area(&self) -> i32 {
        self.0.area() - self.1.area()
    }
    fn unit() -> Fenced<T> {
        Fenced(T::unit(), T::unit())
    }
}

// A type with a `hash` and a `to_string` of its own beside the traits'.
#[derive(Hash)]
struct Block(u8);

impl Block {
    fn hash(&self) -> u64 {
        7
    }
    fn to_string(&self) -> String {
        String::from("mine")
    }
}

impl Display for Block {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "block {}", self.0)
    }
}

fn number<T: Hash>(value: &T) -> u64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

fn written<T: Display>(value: &T) -> String {
    value.to_string()
}

// What is above a bound's trait is promised with it.
trait Solid: Area {
    fn height(&self) -> i32;
    fn volume(&self) -> i32 {
        self.area() * self.height()
    }
}

impl Solid for Plot {
    fn height(&self) -> i32 {
        2
    }
}

fn filled<T: Solid>(solid: &T) -> i32 {
    solid.area() + solid.volume()
}

// A bound on what a parameter's trait names.
trait Maker {
    type Made;
    fn make(&self) -> Self::Made;
}

struct Spade;

impl Maker for Spade {
    type Made = Plot;
    fn make(&self) -> Plot {
        Plot(4)
    }
}

fn dug<M>(maker: &M) -> i32
where
    M: Maker,
    M::Made: Area,
{
    maker.make().area()
}

// A method with a parameter of its own, of a type that has none; and one
// that a trait provides.
struct Surveyor;

impl Surveyor {
    fn survey<T: Area>(&self, plot: &T) -> i32 {
        plot.area() + 1
    }
}

trait Weigher {
    fn weigh<T: Area>(&self, plot: &T) -> i32 {
        plot.area() * 10
    }
}

impl Weigher for Surveyor {}

// A `len` and a `default` of the type's own, beside the traits'.
trait Measured {
    fn len(&self) -> usize;
}

#[derive(Debug)]
struct Hedge(Vec<u8>);

impl Hedge {
    fn len(&self) -> usize {
        1000
    }
    fn default() -> Hedge {
        Hedge(vec![9, 9, 9])
    }
}

impl Measured for Hedge {
    fn len(&self) -> usize {
        self.0.len()
    }
}

impl Default for Hedge {
    fn default() -> Hedge {
        Hedge(Vec::new())
    }
}

impl Measured for Vec<u8> {
    fn len(&self) -> usize {
        77
    }
}

fn length<T: Measured>(of: &T) -> usize {
    of.len()
}

fn empty<T: Default>() -> T {
    T::default()
}

fn lengths<T: Measured + Default>(of: &[T]) -> Vec<usize> {
    let mut all: Vec<usize> = of.iter().map(|each| each.len()).collect();
    all.push(T::default().len());
    all
}

fn boxed_length<T: Measured>(of: Box<T>) -> usize {
    of.len()
}

fn main() {
    let plot = Plot(3);
    println!("{} {}", plot.area(), measured(&plot));
    println!("{} {}", plot.doubled(), by_value(plot.clone()));
    println!("{:?} {:?}", Plot::unit(), made::<Plot>());
    println!("{} {} {}", Plot::SIDES, sides::<Plot>(), sides_of(&plot));
    println!("{:?}", both(&plot, &plot));
    println!("{}", through(&plot));
    println!("{:?} {}", Area::against(&plot, &Plot(5)), <Plot as Area>::doubled(&plot));
    println!("{} {}", <Plot as Area>::sides_twice(), <Plot as Area>::fresh_area());

    let fenced = Fenced(Plot(2), Plot(3));
    println!("{} {} {}", fenced.total(), Fenced::<Plot>::corners(), measured(&fenced));
    println!("{} {}", sides::<Fenced<Plot>>(), made::<Fenced<Plot>>().total());

    let block = Block(9);
    println!("{} {}", block.hash(), number(&block) == number(&9u8));
    println!("{} {}", block.to_string(), written(&block));

    println!("{} {}", filled(&plot), plot.volume());
    println!("{}", dug(&Spade));
    println!("{} {}", Surveyor.survey(&plot), Surveyor.weigh(&plot));

    let hedge = Hedge(vec![1, 2]);
    println!("{} {}", hedge.len(), length(&hedge));
    println!("{:?} {:?}", Hedge::default(), empty::<Hedge>());
    println!("{:?}", lengths(&[Hedge(vec![5]), Hedge(vec![])]));
    println!("{} {}", vec![1u8, 2, 3].len(), length(&vec![1u8, 2, 3]));
    println!("{}", boxed_length(Box::new(hedge)));
}
