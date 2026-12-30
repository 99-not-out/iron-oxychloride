// The methods that the library's traits give: each is there for a type that
// implements the trait, whether the impl is the library's, a derive's or
// one that is written out.
use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::fmt;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Knot(u8);

#[derive(Debug, Clone, PartialEq)]
struct Reading {
    depth: f64,
    at: String,
}

// (compared by hand: by length alone)
#[derive(Debug, Clone)]
struct Rope(Vec<Knot>);

impl PartialEq for Rope {
    fn eq(&self, other: &Rope) -> bool {
        self.0.len() == other.0.len()
    }
}

impl PartialOrd for Rope {
    fn partial_cmp(&self, other: &Rope) -> Option<Ordering> {
        self.0.len().partial_cmp(&other.0.len())
    }
}

struct Tag(u8);

impl ToString for Tag {
    fn to_string(&self) -> String {
        format!("tag {}", self.0)
    }
}

struct Buoy {
    name: &'static str,
}

impl fmt::Display for Buoy {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "buoy {}", self.name)
    }
}

fn label<T: ToString>(what: T) -> String {
    let mut text = what.to_string();
    text.push('!');
    text
}

fn labels<T: ToString>(all: &[T]) -> Vec<String> {
    all.iter().map(|one| one.to_string()).collect()
}

fn widest<T: PartialOrd + Clone>(a: &T, b: &T) -> T {
    if a.ge(b) { a.clone() } else { b.clone() }
}

fn main() {
    // PartialOrd gives the four comparisons, to whatever has an order
    println!("{} {} {} {}", 1.lt(&2), 2.le(&2), 3u8.gt(&4), 5i64.ge(&5));
    println!("{} {} {}", 1.5f64.lt(&2.5), f64::NAN.le(&1.0), 'a'.gt(&'b'));
    println!("{} {}", "abc".lt("abd"), String::from("b").ge(&String::from("a")));
    let (low, high) = (Knot(1), Knot(9));
    println!("{} {} {} {}", low.lt(&high), low.le(&low), low.gt(&high), high.ge(&low));
    println!("{} {}", (1, 'a').lt(&(1, 'b')), [3, 1].gt(&[2, 9]));
    println!("{} {}", Some(2).lt(&None), vec![1, 2].le(&vec![1, 2, 0]));
    let (short, long) = (Rope(vec![Knot(4)]), Rope(vec![Knot(1), Knot(2)]));
    println!("{} {} {}", short.lt(&long), short.ge(&long), short.ne(&long));
    println!("{:?}", short.partial_cmp(&long));

    // Ord gives the greater, the lesser, and one kept between two others
    println!("{} {} {}", 7.clamp(1, 5), (-3).clamp(-1, 1), 2u8.clamp(0, 9));
    println!("{:?} {:?}", high.clone().clamp(Knot(2), Knot(5)), low.clone().clamp(Knot(2), Knot(5)));
    println!("{:?} {:?}", low.clone().max(high.clone()), low.clone().min(high.clone()));
    println!("{} {:?}", "pear".max("plum"), 'q'.clamp('a', 'f'));
    println!("{:?} {:?}", low.cmp(&high), (2, "b").cmp(&(2, "a")));

    // PartialEq gives `ne`
    let here = Reading { depth: 4.5, at: String::from("bar") };
    let there = Reading { depth: 4.5, at: String::from("spit") };
    println!("{} {} {}", here.ne(&there), here.eq(&here.clone()), 1.ne(&1));

    // Clone gives `clone_from`
    let mut kept = Reading { depth: 0.0, at: String::new() };
    kept.clone_from(&there);
    let mut knot = Knot(0);
    knot.clone_from(&high);
    let mut names = vec![String::from("old")];
    names.clone_from(&vec![String::from("new"), String::from("newer")]);
    println!("{:?} {:?} {:?}", kept, knot, names);

    // ToString is there for what is Display, and for what says so itself
    println!("{} {} {}", label(4), label("four"), label(Tag(4)));
    println!("{} {}", label(Buoy { name: "east" }), Tag(7).to_string());
    println!("{:?}", labels(&[1.5, 2.5]));
    println!("{:?}", labels(&[Tag(1), Tag(2)]));
    let by_name: BTreeMap<String, u8> = [3u8, 1, 2].iter().map(|n| (n.to_string(), *n)).collect();
    println!("{:?}", by_name);
    println!("{:?}", widest(&Knot(3), &Knot(8)));
    println!("{}", widest(&String::from("ebb"), &String::from("flood")));
}
