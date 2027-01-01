// Two impls of one trait for one type, of which one is for every type that is
// something: what is on the right of an operator, or given to a call, and is
// not that, is the other's.

#[derive(Clone)]
struct Label(String);

impl<T: ?Sized + AsRef<str>> PartialEq<T> for Label {
    fn eq(&self, other: &T) -> bool {
        self.0 == other.as_ref()
    }
}

enum Wind {
    North,
    South,
}

impl PartialEq<Wind> for Label {
    fn eq(&self, other: &Wind) -> bool {
        // (and this is the other one again)
        self == match other {
            Wind::North => "north",
            Wind::South => "south",
        }
    }
}

// (one that is asked for by a bound)
fn first_is<I: ?Sized>(labels: &[Label], what: &I) -> bool
where
    Label: PartialEq<I>,
{
    match labels.first() {
        Some(label) => label == what,
        None => false,
    }
}

fn same<A: PartialEq<B>, B>(a: A, b: B) -> bool {
    a == b
}

// by the arguments of a call, and not of an operator
trait Load<T> {
    fn load(&mut self, what: T) -> String;
}

struct Cart;

impl<T: Into<u32>> Load<T> for Cart {
    fn load(&mut self, what: T) -> String {
        format!("{} by number", what.into())
    }
}

impl Load<Wind> for Cart {
    fn load(&mut self, _: Wind) -> String {
        String::from("wind")
    }
}

// a struct without fields is a value by its name, which may be changed
struct Tally;

impl Tally {
    fn bump(&mut self, n: &mut u32) {
        *n += 1;
    }
}

fn main() {
    let label = Label(String::from("north"));
    println!("{} {}", label == *"north", label == String::from("south"));
    println!("{} {}", label == Wind::North, label == Wind::South);
    println!("{} {}", label.eq(&Wind::North), label.eq("west"));
    println!("{} {}", label != Wind::North, label != *"west");

    let labels = [label.clone()];
    println!(
        "{} {}",
        first_is(&labels, "north"),
        first_is(&labels, &Wind::South)
    );
    println!(
        "{} {}",
        same(label.clone(), "north"),
        same(label, Wind::North)
    );

    println!(
        "{}, {}, {}",
        Cart.load(7u8),
        Cart.load(Wind::South),
        Cart.load('a')
    );

    let mut n = 0;
    Tally.bump(&mut n);
    Tally.bump(&mut n);
    println!("{n}");
}
