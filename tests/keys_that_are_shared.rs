// What a map gives back is the key that it has, and not the one that it was
// asked with: of a key that is shared, the program can tell.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::rc::Rc;
use std::sync::Arc;

struct Moorings {
    boats: HashMap<Arc<str>, u32>,
    due: HashSet<Arc<str>>,
}

impl Moorings {
    // the name as the map has it, if it does
    fn shared(&self, name: &str) -> Arc<str> {
        self.boats
            .get_key_value(name)
            .map(|(known, _)| Arc::clone(known))
            .unwrap_or_else(|| Arc::from(name))
    }

    fn expect(&mut self, name: &str) -> usize {
        let name = self.shared(name);
        self.due.insert(Arc::clone(&name));
        Arc::strong_count(&name)
    }
}

fn main() {
    let mut moorings = Moorings {
        boats: HashMap::new(),
        due: HashSet::new(),
    };
    for (i, name) in ["skua", "tern", "gannet"].into_iter().enumerate() {
        moorings.boats.insert(Arc::from(name), i as u32);
    }
    println!("{} {}", moorings.expect("tern"), moorings.expect("petrel"));
    println!("{:?}", moorings.boats.get_key_value("wren"));

    // taken out, it is the map's own
    let held = moorings.shared("gannet");
    let (name, berth) = moorings.boats.remove_entry("gannet").unwrap();
    println!("{name} {berth} {}", Arc::ptr_eq(&name, &held));
    drop(held);
    println!("{}", Arc::strong_count(&name));
    println!("{:?}", moorings.boats.remove_entry("gannet"));

    // and where there is none to take out, nothing is let go of
    let mut left: HashMap<Arc<str>, u32> = HashMap::new();
    println!("{:?} {:?}", left.remove("skua"), left.remove(&name));
    left.insert(Arc::clone(&name), 1);
    println!("{:?} {:?}", left.remove("skua"), left.remove(&name));
    println!("{}", Arc::strong_count(&name));
    println!(
        "{} {}",
        moorings.due.remove("skua"),
        moorings.due.remove("tern")
    );
    println!("{}", Arc::strong_count(&moorings.shared("tern")));

    // asked with an equal one, or with what is in it
    let mut depths: BTreeMap<Rc<String>, i32> = BTreeMap::new();
    let sound = Rc::new("sound".to_string());
    depths.insert(Rc::clone(&sound), 40);
    depths.insert(Rc::new("bight".to_string()), 12);
    let same = Rc::new("sound".to_string());
    let (by_equal, _) = depths.get_key_value(&same).unwrap();
    let (by_text, depth) = depths.get_key_value(&*same).unwrap();
    println!(
        "{} {} {} {depth}",
        Rc::ptr_eq(by_equal, &sound),
        Rc::ptr_eq(by_text, &sound),
        Rc::ptr_eq(by_text, &same),
    );
    let (out, _) = depths.remove_entry(&*same).unwrap();
    println!("{} {}", Rc::ptr_eq(&out, &sound), depths.len());

    // a set gives its own as well
    let marks: BTreeSet<Arc<str>> = ["buoy", "perch"].into_iter().map(Arc::from).collect();
    let buoy = marks.get("buoy").cloned().unwrap();
    println!("{buoy} {} {}", Arc::strong_count(&buoy), marks.len());

    // and an enum of which some are shared
    #[derive(PartialEq, Eq, Hash, Debug)]
    enum Cargo {
        Ballast,
        Named(Rc<str>),
    }
    let salt: Rc<str> = Rc::from("salt");
    let holds = HashMap::from([(Cargo::Named(salt.clone()), 3), (Cargo::Ballast, 9)]);
    let asked = Cargo::Named(Rc::from("salt"));
    for cargo in [&asked, &Cargo::Ballast] {
        match holds.get_key_value(cargo) {
            Some((Cargo::Named(name), tons)) => println!("{} {tons}", Rc::ptr_eq(name, &salt)),
            other => println!("{other:?}"),
        }
    }
}
