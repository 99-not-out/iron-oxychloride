// A `clone` that the program wrote is the one that is called, wherever the
// value is: in a Vec, an Option, a tuple, a map, behind a Box or an Rc, in a
// struct or an enum that derives `Clone`, and where the library makes the
// copies itself (`vec![x; n]`, `resize`, `to_vec`, `cloned`). A reference is
// cloned by referring to the same thing, which calls nothing.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::rc::Rc;

// A seal cannot be copied as it is: a copy of one is cast again, whatever
// state the first was in.
#[derive(Debug, PartialEq)]
enum Seal {
    Whole,
    Cracked,
    Recast,
}

impl Clone for Seal {
    fn clone(&self) -> Seal {
        Seal::Recast
    }
}

// A deed knows how many copyings stand between it and the one first written.
#[derive(Debug, PartialEq)]
struct Deed {
    holder: String,
    removes: u32,
}

impl Clone for Deed {
    fn clone(&self) -> Deed {
        Deed { holder: self.holder.clone(), removes: self.removes + 1 }
    }
}

fn deed(holder: &str) -> Deed {
    Deed { holder: holder.to_string(), removes: 0 }
}

#[derive(Debug, Clone, PartialEq)]
enum Wax {
    Bare,
    Pressed(Seal),
    Dated { seal: Seal, year: u16 },
}

#[derive(Debug, Clone)]
struct Chest {
    seal: Seal,
    deeds: Vec<Deed>,
    spare: Option<Deed>,
    pair: (Seal, Deed),
    boxed: Box<Deed>,
    wax: [Wax; 2],
    shelf: HashMap<u8, Seal>,
    shared: Rc<Seal>,
    open: RefCell<Seal>,
}

#[derive(Debug, Clone)]
struct Labelled<T> {
    label: &'static str,
    held: T,
}

#[derive(Debug, Clone)]
struct Borrowed<'a> {
    seal: &'a Seal,
    deeds: Vec<&'a Deed>,
    own: Seal,
}

fn twice<T: Clone>(thing: &T) -> (T, T) {
    (thing.clone(), thing.clone())
}

fn removes(deeds: &[Deed]) -> Vec<u32> {
    deeds.iter().map(|d| d.removes).collect()
}

fn the_library() {
    let seals = vec![Seal::Whole, Seal::Cracked];
    println!("{:?} {:?}", seals.clone(), seals);
    println!("{:?} {:?}", seals.to_vec(), seals[..1].to_owned());
    println!("{:?}", seals.iter().cloned().collect::<Vec<_>>());
    println!("{:?} {:?}", seals.first().cloned(), Some(&Seal::Whole).cloned());
    println!("{:?} {:?}", Some(Seal::Whole).clone(), None::<Seal>.clone());
    println!("{:?} {:?}", Ok::<Seal, Deed>(Seal::Cracked).clone(), Err::<Seal, Deed>(deed("ann")).clone());
    println!("{:?} {:?}", (Seal::Whole, 3u8, Seal::Cracked).clone(), [Seal::Whole, Seal::Cracked].clone());
    println!("{:?} {:?}", Box::new(Seal::Whole).clone(), Seal::Whole.to_owned());
    println!("{:?}", vec![Seal::Whole; 3]);
    println!("{:?}", removes(&vec![deed("bea"); 4]));
    let mut grown = vec![Seal::Cracked];
    grown.resize(3, Seal::Whole);
    grown.extend_from_slice(&seals);
    grown.extend(seals.iter().cloned());
    println!("{:?}", grown);
    let mut written = vec![deed("cy")];
    written.resize(3, deed("dot"));
    written.extend_from_slice(&[deed("eve")]);
    println!("{:?}", removes(&written));
    println!("{:?}", removes(&[vec![deed("fay")], vec![deed("gil"), deed("hal")]].concat()));
    println!("{:?}", std::iter::repeat(Seal::Whole).take(2).collect::<Vec<_>>());
    println!("{:?}", Vec::from(&seals[..]));
    let row: VecDeque<Seal> = VecDeque::from(vec![Seal::Whole, Seal::Cracked]);
    println!("{:?} {:?}", row.clone(), row);
    let mut by_number: BTreeMap<u8, Seal> = BTreeMap::new();
    by_number.insert(2, Seal::Whole);
    by_number.insert(1, Seal::Cracked);
    println!("{:?} {:?}", by_number.clone(), by_number);
    let by_name: HashMap<&str, Deed> = [("ida", deed("ida"))].into_iter().collect();
    println!("{:?} {:?}", by_name.clone()["ida"].removes, by_name["ida"].removes);
    println!("{:?}", by_number.values().cloned().collect::<Vec<_>>());
    println!("{:?}", twice(&seals));
    println!("{:?} {:?}", twice(&Seal::Whole), twice(&deed("jo")).1.removes);
}

fn shared_and_borrowed() {
    let shared = Rc::new(Seal::Whole);
    let other = Rc::clone(&shared);
    println!("{:?} {:?} {:?}", other, shared.clone(), (*shared).clone());
    let mut mine = Rc::clone(&shared);
    *Rc::make_mut(&mut mine) == Seal::Recast;
    println!("{:?} {:?} {}", mine, shared, Rc::strong_count(&shared));
    let cell = RefCell::new(Seal::Whole);
    println!("{:?} {:?}", cell.clone(), cell);
    let whole = Seal::Whole;
    let first = deed("kit");
    let lent = Borrowed { seal: &whole, deeds: vec![&first, &first], own: Seal::Whole };
    let again = lent.clone();
    println!("{:?} {:?} {:?}", again.seal, removes(&[again.deeds[0].clone()]), again.own);
    println!("{:?}", again.deeds.iter().map(|d| d.removes).collect::<Vec<_>>());
    let refs = vec![&whole, &whole];
    println!("{:?} {:?}", refs.clone(), refs.iter().map(|s| (*s).clone()).collect::<Vec<_>>());
    let mut target = Seal::Cracked;
    target.clone_from(&whole);
    let mut deeds = vec![deed("lou")];
    deeds.clone_from(&vec![deed("max"), deed("nan")]);
    println!("{:?} {:?}", target, removes(&deeds));
}

fn the_derives() {
    println!("{:?} {:?}", Wax::Pressed(Seal::Whole).clone(), Wax::Bare.clone());
    println!("{:?}", Wax::Dated { seal: Seal::Cracked, year: 1703 }.clone());
    println!("{:?}", vec![Wax::Pressed(Seal::Whole), Wax::Bare].clone());
    let chest = Chest {
        seal: Seal::Whole,
        deeds: vec![deed("ora"), deed("pip")],
        spare: Some(deed("quin")),
        pair: (Seal::Cracked, deed("rae")),
        boxed: Box::new(deed("sol")),
        wax: [Wax::Pressed(Seal::Whole), Wax::Dated { seal: Seal::Whole, year: 1688 }],
        shelf: [(1, Seal::Whole)].into_iter().collect(),
        shared: Rc::new(Seal::Whole),
        open: RefCell::new(Seal::Cracked),
    };
    let copy = chest.clone();
    println!("{:?} {:?} {:?}", copy.seal, removes(&copy.deeds), copy.spare.as_ref().map(|d| d.removes));
    println!("{:?} {:?} {:?}", copy.pair.0, copy.pair.1.removes, copy.boxed.removes);
    println!("{:?} {:?} {:?} {:?}", copy.wax, copy.shelf, copy.shared, copy.open);
    println!("{:?} {:?}", chest.seal, removes(&chest.deeds));
    let second = copy.clone();
    println!("{:?} {:?}", removes(&second.deeds), second.boxed.removes);
    let labelled = Labelled { label: "north", held: Seal::Whole };
    let pile = Labelled { label: "south", held: vec![deed("tam"), deed("una")] };
    let deep = Labelled { label: "east", held: Labelled { label: "inner", held: Some(Seal::Cracked) } };
    println!("{:?} {:?}", labelled.clone(), removes(&pile.clone().held));
    println!("{:?} {:?}", deep.clone(), twice(&labelled).1);
    println!("{:?}", vec![labelled.clone(), labelled].clone());
}

fn main() {
    the_library();
    shared_and_borrowed();
    the_derives();
}
