// A function that is named by the path of its type or of its trait, and not
// by a value in front of a dot: called, as `Peg::clone(&p)` and
// `ToString::to_string(&n)` are, and handed over to be called by someone
// else, as in `.map(Clone::clone)` and `.unwrap_or_else(Peg::default)`.

use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::fmt;
use std::iter::FromIterator;

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
struct Peg(u8);

impl Peg {
    fn size(&self) -> u8 {
        self.0
    }

    fn grown(self) -> Peg {
        Peg(self.0 + 1)
    }
}

trait Named {
    fn name(&self) -> String;
    fn made() -> Self;
}

impl Named for Peg {
    fn name(&self) -> String {
        format!("peg{}", self.0)
    }

    fn made() -> Self {
        Peg(9)
    }
}

impl fmt::Display for Peg {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "<{}>", self.0)
    }
}

// the trait is named, and the type is whatever the first argument is
fn called_by_the_trait() {
    let peg = Peg(3);
    let text = String::from("ab");
    println!("{:?} {}", Clone::clone(&peg), Clone::clone(&text));
    println!("{} {}", ToString::to_string(&peg), ToString::to_string(&5));
    println!("{} {:?}", PartialEq::eq(&peg, &Peg(3)), Ord::cmp(&peg, &Peg(4)));
    println!("{} {}", Named::name(&peg), ToOwned::to_owned("x"));
    println!("{} {}", <Peg as ToString>::to_string(&peg), <Peg as Named>::name(&peg));
    println!("{:?} {:?}", <Peg as Clone>::clone(&peg), <Peg as Default>::default());
    println!("{} {}", Into::<u64>::into(3u8), AsRef::<str>::as_ref(&text).len());
    println!("{} {}", std::cmp::Ord::max(1, 2), std::string::ToString::to_string(&1.5));
    let mut row = vec![1];
    Extend::extend(&mut row, vec![2, 3]);
    let mut rest = IntoIterator::into_iter(row);
    println!("{:?} {}", Iterator::next(&mut rest), Iterator::count(rest));
}

// the type is named, and the function is one that a trait gives it
fn called_by_the_type() {
    let peg = Peg(3);
    println!("{:?} {}", Peg::clone(&peg), Peg::to_string(&peg));
    println!("{} {:?}", Peg::eq(&peg, &Peg(3)), Peg::cmp(&peg, &Peg(1)));
    println!("{} {:?} {:?}", Peg::name(&peg), Peg::made(), Peg::default());
    println!("{:?} {}", <Peg>::clone(&peg), <Peg>::name(&peg));
    println!("{} {}", Peg::size(&peg), Peg::grown(Peg::clone(&peg)).size());
    println!("{} {}", u8::to_string(&7), i64::clone(&-4));
}

// a type of the library is named
fn called_on_the_library() {
    let text = String::from("ab");
    println!("{} {} {}", String::len(&text), str::len("abc"), <str>::to_uppercase("abc"));
    println!("{} {}", Vec::len(&vec![1, 2]), <[u8]>::len(&[1, 2, 3]));
    println!("{:?} {:?}", Vec::from_iter(1..4), String::from_iter(vec!['a', 'b']));
    println!("{}", HashSet::<u8>::from_iter(vec![1, 2, 2]).len());
    let mut stock = HashMap::new();
    HashMap::insert(&mut stock, "pegs", 4);
    println!("{:?} {}", HashMap::get(&stock, "pegs"), HashMap::len(&stock));
    let mut queue = VecDeque::new();
    VecDeque::push_back(&mut queue, 1);
    VecDeque::push_front(&mut queue, 0);
    let mut shelf = BTreeMap::new();
    BTreeMap::insert(&mut shelf, 2, "b");
    BTreeMap::insert(&mut shelf, 1, "a");
    println!("{:?} {:?}", queue, shelf);
    println!("{} {:?}", Option::unwrap_or(None, 3), Option::map(Some(2), |n| n + 1));
    println!("{} {} {}", u8::max(3, 4), i32::abs(-3), f64::sqrt(4.0));
}

// the trait is named, and the function is handed over
fn handed_over_by_the_trait() {
    let pegs = vec![Peg(2), Peg(1)];
    let copies: Vec<Peg> = pegs.iter().map(Clone::clone).collect();
    let shown: Vec<String> = pegs.iter().map(ToString::to_string).collect();
    let names: Vec<String> = pegs.iter().map(Named::name).collect();
    println!("{:?} {:?} {:?}", copies, shown, names);
    let largest = pegs.iter().max_by(Ord::cmp);
    let numbers: Vec<String> = vec![1, 2].iter().map(ToString::to_string).collect();
    println!("{:?} {:?}", largest, numbers);
    let none: Option<Peg> = None;
    let owned: Option<String> = Some("a").map(ToOwned::to_owned);
    println!("{:?} {:?}", none.unwrap_or_else(Default::default), owned);
    let mut words = vec![String::from("b"), String::from("a"), String::from("b")];
    words.sort_by(Ord::cmp);
    let twice = words.windows(2).filter(|pair| PartialEq::eq(&pair[0], &pair[1])).count();
    println!("{:?} {}", words, twice);
}

// the type is named, and the function is handed over
fn handed_over_by_the_type() {
    let pegs = vec![Peg(2), Peg(1)];
    let copies: Vec<Peg> = pegs.iter().map(Peg::clone).collect();
    let shown: Vec<String> = pegs.iter().map(Peg::to_string).collect();
    let names: Vec<String> = pegs.iter().map(Peg::name).collect();
    println!("{:?} {:?} {:?}", copies, shown, names);
    let mut sizes: Vec<u8> = pegs.iter().map(Peg::size).collect();
    sizes.sort_by(u8::cmp);
    let texts: Vec<String> = sizes.iter().map(u8::to_string).collect();
    println!("{:?} {:?}", sizes, texts);
    let none: Option<Peg> = None;
    let fresh: Vec<Peg> = std::iter::repeat_with(Peg::default).take(2).collect();
    println!("{:?} {:?} {:?}", none.unwrap_or_else(Peg::default), fresh, true.then(Peg::made));
    let mut sorted = pegs.clone();
    sorted.sort_by(Peg::cmp);
    let grown: Vec<Peg> = sorted.into_iter().map(Peg::grown).collect();
    println!("{:?}", grown);
    let mut words = vec![String::from("b"), String::from("a")];
    words.sort_by(String::cmp);
    let flat: Vec<u8> = vec![vec![1u8], vec![], vec![3]].into_iter().flat_map(Vec::into_iter).collect();
    println!("{:?} {:?}", words, flat);
}

// and kept, to be called later
fn kept() {
    let copy: fn(&Peg) -> Peg = Clone::clone;
    let name: fn(&Peg) -> String = Named::name;
    let size = Peg::size;
    let make: fn() -> Peg = Peg::default;
    println!("{:?} {} {} {:?}", copy(&Peg(4)), name(&Peg(5)), size(&Peg(6)), make());
}

fn main() {
    called_by_the_trait();
    called_by_the_type();
    called_on_the_library();
    handed_over_by_the_trait();
    handed_over_by_the_type();
    kept();
}
