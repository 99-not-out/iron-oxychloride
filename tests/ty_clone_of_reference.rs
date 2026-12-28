// `.clone()` of a reference. Where what it refers to is `Clone`, that is what
// is cloned. Where it is not, or is a reference itself, the reference is
// copied: there are then two references to one thing.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

// not Clone
struct Meter {
    reading: Cell<u32>,
}

// not Clone either
struct Journal {
    lines: RefCell<Vec<String>>,
}

struct Clerk<'a> {
    journal: &'a Journal,
}

// Clone, by a derive
#[derive(Clone, Debug)]
struct Seal {
    number: Cell<u32>,
}

// Clone, by an impl
#[derive(Debug)]
struct Stamp(u32);

impl Clone for Stamp {
    fn clone(&self) -> Stamp {
        Stamp(self.0 + 100)
    }
}

// not Clone, and an enum
enum Lamp {
    Lit(Cell<u8>),
    Out,
}

fn brightness(lamp: &Lamp) -> u8 {
    match lamp {
        Lamp::Lit(level) => level.get(),
        Lamp::Out => 0,
    }
}

// Clone by a derive, where what it is made for is Clone
#[derive(Clone)]
struct Cased<T> {
    inside: T,
}

// what is written for any type that is Clone, and is not asked of the others
enum Ledger<T> {
    Line(T),
    Pages(Vec<Ledger<T>>),
}

impl<T: Clone> Clone for Ledger<T> {
    fn clone(&self) -> Ledger<T> {
        match self {
            Ledger::Line(entry) => Ledger::Line(entry.clone()),
            Ledger::Pages(pages) => Ledger::Pages(pages.iter().map(|page| page.clone()).collect()),
        }
    }
}

impl<T> Ledger<T> {
    fn lines(&self) -> usize {
        match self {
            Ledger::Line(_) => 1,
            Ledger::Pages(pages) => pages.iter().map(|page| page.lines()).sum(),
        }
    }
}

trait Gauge {
    fn level(&self) -> u32;

    fn spare(&self) -> Self
    where
        Self: Sized + Clone,
    {
        let this: &Self = self;
        this.clone()
    }
}

impl Gauge for Meter {
    fn level(&self) -> u32 {
        self.reading.get()
    }
}

impl Gauge for Seal {
    fn level(&self) -> u32 {
        self.number.get()
    }
}

fn main() {
    // a reference to what is not Clone: the reference is copied
    let meter = Meter { reading: Cell::new(1) };
    let first = &meter;
    let second = first.clone();
    second.reading.set(5);
    println!("{} {}", meter.reading.get(), first.reading.get());
    let third = first.to_owned();
    third.reading.set(6);
    println!("{}", meter.reading.get());
    let lamp = Lamp::Lit(Cell::new(3));
    let seen = &lamp;
    if let Lamp::Lit(level) = seen.clone() {
        level.set(7);
    }
    println!("{} {}", brightness(&lamp), brightness(&Lamp::Out));

    // through a field that is a reference
    let journal = Journal { lines: RefCell::new(Vec::new()) };
    let clerk = Clerk { journal: &journal };
    let copy = clerk.journal.clone();
    copy.lines.borrow_mut().push(String::from("opened"));
    println!("{}", journal.lines.borrow().len());

    // what is Clone is cloned: by its derive, or by its impl
    let seal = Seal { number: Cell::new(1) };
    let lent = &seal;
    let other = lent.clone();
    other.number.set(9);
    println!("{} {}", seal.number.get(), other.number.get());
    let stamp = Stamp(1);
    let by_ref = &stamp;
    println!("{:?} {:?}", by_ref.clone(), stamp.clone());

    // a reference to a reference: the reference it refers to is what is copied
    let twice = &by_ref;
    let inner: &Stamp = twice.clone();
    println!("{:?} {:?}", inner, (&&stamp).clone());
    let also = &lent;
    let same: &Seal = also.clone();
    same.number.set(2);
    println!("{}", seal.number.get());
    let far = &&first;
    far.clone().reading.set(8);
    println!("{}", meter.reading.get());

    // in a row of references
    let stamps = vec![&stamp, &stamp];
    let again: Vec<&Stamp> = stamps.iter().map(|each| each.clone()).collect();
    println!("{:?}", again);
    let owned: Vec<Stamp> = stamps.iter().map(|each| (*each).clone()).collect();
    println!("{:?}", owned);
    let meters = vec![&meter, &meter];
    for each in meters.iter() {
        let one = each.clone();
        one.reading.set(one.reading.get() + 10);
    }
    println!("{}", meter.reading.get());
    let words = vec!["ink", "pad"];
    let copied: Vec<&str> = words.iter().map(|word| word.clone()).collect();
    println!("{:?}", copied);
    let names = vec![String::from("day"), String::from("night")];
    let lent_names: Vec<&String> = names.iter().collect();
    let again_names: Vec<&String> = lent_names.iter().map(|name| name.clone()).collect();
    println!("{:?} {}", again_names, names.len());
    let as_owned: Vec<&str> = words.iter().map(|word| word.to_owned()).collect();
    println!("{:?}", as_owned);

    // a box, a pair, a row and an option of what is not Clone are not Clone
    let boxed = Box::new(Meter { reading: Cell::new(1) });
    let lent_box = &boxed;
    lent_box.clone().reading.set(2);
    let pair = (Meter { reading: Cell::new(3) }, 'x');
    let lent_pair = &pair;
    lent_pair.clone().0.reading.set(4);
    let row = vec![Meter { reading: Cell::new(5) }];
    let lent_row = &row;
    lent_row.clone()[0].reading.set(6);
    let maybe = Some(Meter { reading: Cell::new(7) });
    let lent_maybe = &maybe;
    if let Some(inside) = lent_maybe.clone() {
        inside.reading.set(8);
    }
    println!(
        "{} {} {} {}",
        boxed.reading.get(),
        pair.0.reading.get(),
        row[0].reading.get(),
        maybe.as_ref().unwrap().reading.get()
    );

    // a struct that derives Clone is Clone where what it is made for is
    let cased = Cased { inside: Meter { reading: Cell::new(1) } };
    let lent_case = &cased;
    lent_case.clone().inside.reading.set(2);
    let sealed = Cased { inside: Seal { number: Cell::new(1) } };
    let lent_sealed = &sealed;
    let apart = lent_sealed.clone();
    apart.inside.number.set(2);
    println!("{} {} {}", cased.inside.reading.get(), sealed.inside.number.get(), apart.inside.number.get());

    // behind a `&mut`, and a counted pointer that a reference refers to
    let mut held = &meter;
    let through = &mut held;
    through.clone().reading.set(90);
    println!("{}", meter.reading.get());
    let counted = Rc::new(Meter { reading: Cell::new(1) });
    let pointers = vec![&counted, &counted];
    let same: Vec<&Rc<Meter>> = pointers.iter().map(|pointer| pointer.clone()).collect();
    println!("{} {}", same.len(), Rc::strong_count(&counted));

    // what is written for any type that is Clone is no trouble to one that is not
    let unread = Ledger::Pages(vec![Ledger::Line(Meter { reading: Cell::new(1) })]);
    let figures = Ledger::Pages(vec![Ledger::Line(4u32), Ledger::Line(5)]);
    println!("{} {}", unread.lines(), figures.clone().lines());
    println!("{} {}", meter.level(), seal.spare().level());
}
