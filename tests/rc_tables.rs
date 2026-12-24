// A map may hold one pointer as a key and as its value: that is two owners.
// A set holds it once.

use std::collections::{HashMap, HashSet};
use std::mem;
use std::rc::Rc;

#[derive(Clone)]
struct Roster {
    by_name: HashMap<Rc<String>, Rc<String>>,
    aboard: HashSet<Rc<String>>,
}

#[derive(Default, Clone)]
struct Muster {
    present: HashSet<Rc<String>>,
    absent: HashMap<Rc<String>, Rc<String>>,
}

fn main() {
    let pilot = Rc::new(String::from("pilot"));
    let count = |what: &str| println!("  {}: {}", what, Rc::strong_count(&pilot));

    println!("a map of a pointer to itself");
    let mut names: HashMap<Rc<String>, Rc<String>> = HashMap::new();
    names.insert(Rc::clone(&pilot), Rc::clone(&pilot));
    count("in a map, twice");
    let copy = names.clone();
    count("and in its clone");
    drop(copy);
    count("the clone is gone");

    println!("a set of it");
    let mut aboard = HashSet::new();
    aboard.insert(Rc::clone(&pilot));
    count("in a set, once");
    let again = aboard.clone();
    count("and in its clone");

    println!("both, in a struct");
    let roster = Roster { by_name: names, aboard };
    let second = roster.clone();
    count("a second roster");
    drop(roster);
    count("the first is gone");
    let lists = vec![second.clone(), second];
    count("two in a vector");
    let more = lists.clone();
    count("and two more");
    drop(lists);
    drop(more);
    drop(again);
    count("all gone");

    println!("taken and swapped");
    let mut one: HashSet<Rc<String>> = HashSet::from([Rc::clone(&pilot)]);
    let taken = mem::take(&mut one);
    let twin = taken.clone();
    count("a set, taken and cloned");
    let mut other: HashSet<Rc<String>> = [Rc::clone(&pilot)].into_iter().collect();
    mem::swap(&mut one, &mut other);
    let third = one.clone();
    count("swapped and cloned");
    let joined: HashSet<Rc<String>> = &taken | &third;
    let fourth = joined.clone();
    count("joined and cloned");
    let mut map: HashMap<Rc<String>, Rc<String>> = HashMap::from([(Rc::clone(&pilot), Rc::clone(&pilot))]);
    let held = mem::replace(&mut map, HashMap::new());
    let fifth = held.clone();
    count("a map, replaced and cloned");
    let empty: HashSet<Rc<String>> = HashSet::default();
    println!("  {} {} {}", empty.len(), fifth.len(), fourth.len());
    drop((taken, twin, other, one, third));
    drop((joined, fourth, map, held, fifth));
    count("after those");

    println!("made empty");
    let mut muster = Muster::default();
    muster.present.insert(Rc::clone(&pilot));
    muster.absent.insert(Rc::clone(&pilot), Rc::clone(&pilot));
    let mut roomy: HashSet<Rc<String>> = HashSet::with_capacity(4);
    roomy.insert(Rc::clone(&pilot));
    let copies = (muster.clone(), roomy.clone());
    count("a muster, a roomy set, and a clone of each");
    drop(copies);
    drop(muster);
    drop(roomy);
    count("at the end");
}
