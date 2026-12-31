// A program's own `Deref` and `DerefMut`: every step that rustc takes through one is a call.
use std::cell::{Cell, RefCell, RefMut};
use std::collections::HashMap;
use std::fmt::{self, Debug, Display};
use std::ops::{Deref, DerefMut};
use std::rc::Rc;
use std::sync::OnceLock;

// a newtype over a text
#[derive(Debug, Clone, PartialEq)]
struct Name(String);

impl Deref for Name {
    type Target = String;
    fn deref(&self) -> &String {
        &self.0
    }
}

impl Name {
    // the type's own comes before what it points at
    fn len(&self) -> usize {
        1000 + self.0.len()
    }
}

// one that counts how it is gone through
struct Counted<T> {
    held: T,
    read: Cell<u32>,
    written: u32,
}

impl<T> Counted<T> {
    fn new(held: T) -> Self {
        Counted {
            held,
            read: Cell::new(0),
            written: 0,
        }
    }
    fn tally(this: &Self) -> (u32, u32) {
        (this.read.get(), this.written)
    }
}

impl<T> Deref for Counted<T> {
    type Target = T;
    fn deref(&self) -> &T {
        self.read.set(self.read.get() + 1);
        &self.held
    }
}

impl<T> DerefMut for Counted<T> {
    fn deref_mut(&mut self) -> &mut T {
        self.written += 1;
        &mut self.held
    }
}

#[derive(Debug, Default)]
struct Gauge {
    depth: i32,
    marks: Vec<u8>,
    pair: (u8, char),
}

impl Gauge {
    fn sound(&self) -> i32 {
        self.depth * 2
    }
    fn sink(&mut self, by: i32) -> &mut i32 {
        self.depth += by;
        &mut self.depth
    }
}

// a guard over a guard
struct Lease<'a> {
    rows: RefMut<'a, Vec<i32>>,
    log: &'a RefCell<Vec<String>>,
}

impl<'a> Deref for Lease<'a> {
    type Target = Vec<i32>;
    fn deref(&self) -> &Self::Target {
        &self.rows
    }
}

impl DerefMut for Lease<'_> {
    fn deref_mut(&mut self) -> &mut Self::Target {
        &mut self.rows
    }
}

impl Drop for Lease<'_> {
    fn drop(&mut self) {
        let said = format!("gave back {} rows", self.rows.len());
        self.log.borrow_mut().push(said);
    }
}

// one that borrows what it points at
struct Word<'a> {
    text: &'a str,
    gap: &'a str,
}

impl Deref for Word<'_> {
    type Target = str;
    fn deref(&self) -> &str {
        self.text
    }
}

// a static that is made when it is first gone through
struct Primes;

impl Deref for Primes {
    type Target = Vec<u32>;
    fn deref(&self) -> &Vec<u32> {
        static MADE: OnceLock<Vec<u32>> = OnceLock::new();
        MADE.get_or_init(|| {
            println!("(sieving)");
            (2..30).filter(|n| (2..*n).all(|d| n % d != 0)).collect()
        })
    }
}

static PRIMES: Primes = Primes;

// two in a row, with an Rc between them
struct Outer(Rc<Counted<Name>>);

impl Deref for Outer {
    type Target = Rc<Counted<Name>>;
    fn deref(&self) -> &Rc<Counted<Name>> {
        &self.0
    }
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Flag {
    Up,
    Down,
}

struct Mast {
    flag: Flag,
}

impl Deref for Mast {
    type Target = Flag;
    fn deref(&self) -> &Flag {
        &self.flag
    }
}

impl DerefMut for Mast {
    fn deref_mut(&mut self) -> &mut Flag {
        &mut self.flag
    }
}

impl Flag {
    fn turn(&mut self) {
        *self = match self {
            Flag::Up => Flag::Down,
            Flag::Down => Flag::Up,
        };
    }
}

// a trait object behind one
struct Shown(Box<dyn Display>);

impl Deref for Shown {
    type Target = dyn Display;
    fn deref(&self) -> &(dyn Display + 'static) {
        &*self.0
    }
}

fn letters(text: &str) -> usize {
    text.chars().count()
}

fn total(row: &[i32]) -> i32 {
    row.iter().sum()
}

fn double(n: &mut i32) {
    *n *= 2;
}

fn grow(row: &mut Vec<i32>, by: i32) -> &i32 {
    row.push(by);
    row.last().unwrap()
}

fn first_of(word: &Word) -> char {
    word.chars().next().unwrap_or('-')
}

// in generic code: by a bound, and through a type that is known
fn shout<P: Deref<Target = str>>(text: P) -> String {
    let n = letters(&text);
    format!("{}{}", text.to_uppercase(), n)
}

fn show_all<T: Debug>(row: &Counted<Vec<T>>) -> String {
    let mut out = String::new();
    for one in row.iter() {
        out += &format!("<{one:?}>");
    }
    out + &row.len().to_string()
}

fn add_to<D>(mut to: D, n: i32) -> usize
where
    D: DerefMut<Target = Vec<i32>>,
{
    to.push(n);
    to[0] += n;
    to.len()
}

impl fmt::Display for Name {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str(self)
    }
}

fn main() {
    // `*`, methods, and the type's own first
    let name = Name("Ada".to_string());
    println!("{} {} {}", *name, name.len(), (*name).len());
    println!("{} {:?}", name.to_uppercase(), name.find('d'));
    println!("{} {}", letters(&name), name.as_str() == "Ada");
    println!("{name} {:?}", name.clone());

    // which of the two is called hangs on what is done
    let mut gauge = Counted::new(Gauge::default());
    let _ = gauge.depth;
    println!("{:?}", Counted::tally(&gauge));
    gauge.depth = 4;
    gauge.depth += 1;
    println!("{} {:?}", gauge.sound(), Counted::tally(&gauge));
    *gauge.sink(2) += 10;
    gauge.marks.push(7);
    gauge.marks[0] += 1;
    gauge.pair.1 = 'x';
    let marks = &mut gauge.marks;
    marks.extend([1, 2]);
    println!("{:?} {:?}", *gauge, Counted::tally(&gauge));
    double(&mut gauge.depth);
    let Gauge {
        depth, ref marks, ..
    } = *gauge;
    println!("{depth} {}", marks.len());

    // a number behind one
    let mut count = Counted::new(5);
    *count += 1;
    *count = *count * *count;
    double(&mut count);
    println!("{} {:?}", *count, Counted::tally(&count));
    let n: i32 = *count;
    println!("{}", n + 1);

    // a guard of the program's, over one of the library's
    let rows = RefCell::new(vec![3, 1, 2]);
    let log = RefCell::new(Vec::new());
    {
        let mut lease = Lease {
            rows: rows.borrow_mut(),
            log: &log,
        };
        lease.push(9);
        lease.sort();
        lease[0] = 7;
        for row in lease.iter_mut() {
            *row += 1;
        }
        println!("{} {:?} {}", lease[1], &lease[2..], total(&lease));
        println!("{}", grow(&mut lease, 5));
        lease.retain(|n| n % 2 == 0);
        println!("{}", add_to(lease, 6));
    }
    println!("{:?} {:?}", rows.borrow(), log.borrow());

    // what is borrowed through one lives as long as what was lent
    let line = String::from("over and out");
    let words: Vec<Word> = line
        .split(' ')
        .map(|text| Word { text, gap: " " })
        .collect();
    let longest = words.iter().max_by_key(|word| word.len()).unwrap();
    println!("{} {}{}", &**longest, first_of(longest), longest.gap.len());
    println!(
        "{}",
        words
            .iter()
            .map(|w| w.trim_start_matches('o'))
            .collect::<Vec<_>>()
            .join("+")
    );
    println!(
        "{} {}",
        shout(Word {
            text: "ahoy",
            gap: ""
        }),
        shout("hey")
    );

    // a static
    println!("{} {} {:?}", PRIMES[3], PRIMES.len(), PRIMES.first());
    println!("{}", PRIMES.iter().filter(|&&p| p > 10).count());

    // several steps
    let outer = Outer(Rc::new(Counted::new(Name("Grace".into()))));
    println!(
        "{} {} {}",
        outer.len(),
        outer.starts_with("Gr"),
        letters(&outer)
    );
    println!("{} {:?}", Rc::strong_count(&outer), Counted::tally(&outer));
    println!("{}", outer.0.held.0);

    // something that is copied out, and changed in its place
    let mut mast = Mast { flag: Flag::Up };
    let was = *mast;
    mast.turn();
    println!("{was:?} {:?} {}", *mast, *mast == Flag::Down);
    *mast = Flag::Up;
    match *mast {
        Flag::Up => println!("up"),
        Flag::Down => println!("down"),
    }

    println!(
        "{} {}",
        Shown(Box::new(4.5)).to_string(),
        show_all(&Counted::new(vec!['a', 'b']))
    );

    let mut stock: Counted<HashMap<&str, Vec<u8>>> = Counted::new(HashMap::new());
    stock.entry("rope").or_default().push(3);
    stock.get_mut("rope").unwrap().push(4);
    println!("{:?} {}", stock["rope"], stock.contains_key("sail"));

    // from a closure, and from what was just made
    let reads = || name.chars().rev().collect::<String>();
    println!("{} {}", reads(), Name("temporary".into()).to_uppercase());
    let mut push = |n| rows.borrow_mut().push(n);
    push(1);
    let boxed: Box<Name> = Box::new(Name("boxed".into()));
    println!("{} {}", boxed.len(), boxed.ends_with("xed"));
}
