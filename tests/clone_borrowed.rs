// A clone of a reference refers to the same thing: only what is owned is
// cloned, wherever in a value it sits.

use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

#[derive(Debug)]
struct Lamp {
    name: &'static str,
    lit: Cell<bool>,
}

impl Lamp {
    fn new(name: &'static str) -> Lamp {
        Lamp { name, lit: Cell::new(false) }
    }
}

impl Clone for Lamp {
    fn clone(&self) -> Lamp {
        println!("  (another {} lamp)", self.name);
        Lamp { name: self.name, lit: Cell::new(self.lit.get()) }
    }
}

#[derive(Clone)]
struct Mast<'a> {
    top: &'a Lamp,
    deck: Lamp,
    tally: &'a RefCell<Vec<&'static str>>,
    rigging: Vec<&'a Lamp>,
    flag: Option<&'a Rc<String>>,
}

#[derive(Clone)]
enum Signal<'a> {
    Shown(&'a Lamp),
    Kept(Lamp),
    Paired { seen: &'a Lamp, held: Lamp },
    Dark,
}

struct Wick(u32);

impl Clone for Wick {
    fn clone(&self) -> Wick {
        Wick(self.0 + 1)
    }
}

fn how_many_lit(lamps: &[&Lamp]) -> usize {
    lamps.iter().filter(|lamp| lamp.lit.get()).count()
}

fn main() {
    let port = Lamp::new("port");
    let stern = Lamp::new("stern");
    let tally = RefCell::new(Vec::new());
    let ensign = Rc::new(String::from("ensign"));

    println!("a struct that borrows");
    let mast = Mast {
        top: &port,
        deck: Lamp::new("deck"),
        tally: &tally,
        rigging: vec![&port, &stern],
        flag: Some(&ensign),
    };
    let mut twin = mast.clone();
    twin.rigging.push(&port);
    println!("  {} and {} in the rigging", mast.rigging.len(), twin.rigging.len());
    twin.top.lit.set(true);
    twin.deck.lit.set(true);
    twin.tally.borrow_mut().push("twin");
    twin.rigging[1].lit.set(true);
    println!("  {} {} {} {}", port.lit.get(), mast.deck.lit.get(), stern.lit.get(), twin.deck.lit.get());
    println!("  {:?}, {} hold the ensign", tally.borrow(), Rc::strong_count(&ensign));
    println!("  {} and {} lit", Rc::ptr_eq(twin.flag.unwrap(), &ensign), how_many_lit(&mast.rigging));

    println!("an enum that borrows");
    let signals = [
        Signal::Shown(&port),
        Signal::Kept(Lamp::new("masthead")),
        Signal::Paired { seen: &stern, held: Lamp::new("anchor") },
        Signal::Dark,
    ];
    for signal in &signals {
        match signal.clone() {
            Signal::Shown(lamp) => println!("  shown: {}", lamp.name),
            Signal::Kept(lamp) => println!("  kept: {}", lamp.name),
            Signal::Paired { seen, held } => println!("  paired: {} and {}", seen.name, held.name),
            Signal::Dark => println!("  dark"),
        }
    }
    let again = signals.clone();
    println!("  {} signals again", again.len());

    println!("pairs, in a vector");
    port.lit.set(false);
    stern.lit.set(false);
    let pairs: Vec<(&Lamp, Lamp)> = vec![(&port, Lamp::new("bow")), (&stern, Lamp::new("quarter"))];
    let copies = pairs.clone();
    copies[0].0.lit.set(true);
    copies[0].1.lit.set(true);
    println!("  {} {} {}", port.lit.get(), pairs[0].1.lit.get(), copies.len());
    let front = pairs[..1].to_vec();
    let mut grown = Vec::new();
    grown.extend_from_slice(&pairs);
    grown.resize(5, (&port, Lamp::new("spare")));
    println!("  {} {}", front.len(), grown.len());
    let gathered: Vec<(&Lamp, Lamp)> = pairs.iter().cloned().collect();
    println!("  {}", gathered.len());
    let repeated = vec![(&stern, Lamp::new("riding")); 3];
    repeated[2].0.lit.set(true);
    println!("  {} {}", stern.lit.get(), repeated.len());

    println!("options, results, maps, sets, cells");
    let maybe: Option<(&Lamp, Rc<String>)> = Some((&port, Rc::clone(&ensign)));
    let also = maybe.clone();
    println!("  {} hold the ensign", Rc::strong_count(&ensign));
    let seen: Result<&Lamp, Lamp> = Ok(&stern);
    let lost: Result<&Lamp, Lamp> = Err(Lamp::new("lost"));
    let seen_again = seen.clone();
    let lost_again = lost.clone();
    println!("  {} {}", seen_again.is_ok(), lost_again.is_err());
    let found: Result<(&Lamp, Lamp), &Lamp> = Ok((&port, Lamp::new("found")));
    let found_again = found.clone();
    println!("  {}", found_again.is_ok());
    let by_flag: HashMap<Rc<String>, &Lamp> = HashMap::from([(Rc::clone(&ensign), &port)]);
    let recounted = by_flag.clone();
    println!("  {} hold the ensign, {} flown", Rc::strong_count(&ensign), recounted.len());
    drop(by_flag);
    drop(recounted);
    let mut berths: HashMap<&str, (&Lamp, Lamp)> = HashMap::new();
    berths.insert("north", (&port, Lamp::new("quay")));
    let chart = berths.clone();
    chart["north"].0.lit.set(false);
    println!("  {} {}", port.lit.get(), chart.len());
    let flags: HashSet<&Rc<String>> = HashSet::from([&ensign]);
    let hoisted = flags.clone();
    println!("  {} hold the ensign, {} hoisted", Rc::strong_count(&ensign), hoisted.len());
    let boxed = RefCell::new((&stern, Lamp::new("binnacle")));
    let reboxed = boxed.clone();
    reboxed.borrow().0.lit.set(false);
    println!("  {}", stern.lit.get());
    let nested: Option<&(&Lamp, Lamp)> = pairs.first();
    let owned: Option<(&Lamp, Lamp)> = nested.cloned();
    println!("  {}", owned.is_some());
    drop(also);
    drop(maybe);
    println!("  {} holds the ensign", Rc::strong_count(&ensign));

    println!("behind a counted pointer");
    let mut shared = Rc::new((&port, Lamp::new("lantern")));
    let other = Rc::clone(&shared);
    Rc::make_mut(&mut shared).1.lit.set(true);
    println!("  {} {}", other.1.lit.get(), shared.1.lit.get());
    let kept = Rc::clone(&other);
    let unwrapped = Rc::unwrap_or_clone(other);
    unwrapped.0.lit.set(true);
    println!("  {} {}", port.lit.get(), Rc::strong_count(&kept));

    println!("arrays, boxes, sets joined");
    let two = [(&port, Lamp::new("fore")), (&stern, Lamp::new("aft"))];
    let two_more = two.clone();
    let crated: Box<(&Lamp, Lamp)> = Box::new((&port, Lamp::new("hold")));
    let crated_again = crated.clone();
    println!("  {} {}", two_more.len(), crated_again.1.name);
    let crates: Vec<Box<(&Lamp, Lamp)>> = vec![Box::new((&stern, Lamp::new("crate")))];
    let crates_again = crates.clone();
    println!("  {} {}", crates_again.len(), crates_again[0].0.name);
    let these: HashSet<&Rc<String>> = HashSet::from([&ensign]);
    let those: HashSet<&Rc<String>> = HashSet::new();
    let either: HashSet<&Rc<String>> = &these | &those;
    let neither: HashSet<&Rc<String>> = &these - &these;
    println!("  {} {} {}", either.len(), neither.len(), Rc::strong_count(&ensign));

    println!("which of them is the first");
    let wicks = vec![Wick(0); 3];
    let mut more = vec![Wick(5)];
    more.resize(4, Wick(0));
    let ages: Vec<u32> = wicks.iter().chain(more.iter()).map(|wick| wick.0).collect();
    println!("  {:?}", ages);
    println!("done");
}
