// Weak: a pointer that does not keep its value alive.

use std::cell::RefCell;
use std::rc::{Rc, Weak};

#[derive(Debug)]
struct Harbour {
    name: String,
    berths: RefCell<Vec<Weak<Vessel>>>,
}

#[derive(Debug)]
struct Vessel {
    name: String,
    tons: u32,
    home: Weak<Harbour>,
}

impl Drop for Vessel {
    fn drop(&mut self) {
        println!("  {} is broken up", self.name);
    }
}

#[derive(Clone)]
struct Mooring {
    boat: Weak<String>,
    fathoms: u32,
}

fn launch(name: &str, tons: u32, home: &Rc<Harbour>) -> Rc<Vessel> {
    let vessel = Rc::new(Vessel { name: name.to_string(), tons, home: Rc::downgrade(home) });
    home.berths.borrow_mut().push(Rc::downgrade(&vessel));
    vessel
}

fn afloat(harbour: &Harbour) -> Vec<String> {
    let berths = harbour.berths.borrow();
    berths.iter().filter_map(|berth| berth.upgrade()).map(|vessel| vessel.name.clone()).collect()
}

fn home_of(vessel: &Vessel) -> String {
    match vessel.home.upgrade() {
        Some(harbour) => harbour.name.clone(),
        None => String::from("nowhere"),
    }
}

fn main() {
    println!("weak pointers are counted apart");
    let harbour = Rc::new(Harbour { name: String::from("Saltmouth"), berths: RefCell::new(Vec::new()) });
    println!("  {} strong, {} weak", Rc::strong_count(&harbour), Rc::weak_count(&harbour));
    let tern = launch("Tern", 40, &harbour);
    let gannet = launch("Gannet", 310, &harbour);
    println!("  {} strong, {} weak", Rc::strong_count(&harbour), Rc::weak_count(&harbour));
    println!("  {} strong, {} weak", Rc::strong_count(&tern), Rc::weak_count(&tern));
    println!("  afloat: {:?}", afloat(&harbour));
    println!("  {} sails from {}", gannet.name, home_of(&gannet));
    println!("  {:?}", gannet);

    println!("a weak pointer does not keep a vessel afloat");
    let watch = Rc::downgrade(&tern);
    println!("  {} strong, {} weak", watch.strong_count(), watch.weak_count());
    println!("  {:?}", watch.upgrade().map(|vessel| vessel.tons));
    drop(tern);
    println!("  {} strong, {} weak", watch.strong_count(), watch.weak_count());
    println!("  {:?}", watch.upgrade().map(|vessel| vessel.tons));
    println!("  afloat: {:?}", afloat(&harbour));
    println!("  {} strong, {} weak", Rc::strong_count(&harbour), Rc::weak_count(&harbour));

    println!("an upgrade is an owner while it lasts");
    {
        let held = harbour.berths.borrow()[1].upgrade();
        println!("  {} strong", Rc::strong_count(&gannet));
        if let Some(vessel) = &held {
            println!("  holding {}", vessel.name);
        }
    }
    println!("  {} strong", Rc::strong_count(&gannet));
    let passing = harbour.berths.borrow()[1].upgrade().map(|vessel| Rc::strong_count(&vessel));
    println!("  {:?} then {}", passing, Rc::strong_count(&gannet));

    println!("the harbour goes, the vessel stays");
    let orphan = Rc::downgrade(&harbour);
    println!("  {} weak on the vessel", Rc::weak_count(&gannet));
    drop(harbour);
    println!("  {} {}", orphan.upgrade().is_none(), orphan.strong_count());
    println!("  {} weak on the vessel", Rc::weak_count(&gannet));
    println!("  {} sails from {}", gannet.name, home_of(&gannet));

    println!("a weak pointer to nothing");
    let nothing: Weak<Vessel> = Weak::new();
    println!("  {} {}", nothing.upgrade().is_none(), nothing.strong_count());
    let copy = nothing.clone();
    println!("  {}", copy.ptr_eq(&nothing));
    let other = Rc::downgrade(&gannet);
    let again = Weak::clone(&other);
    println!("  {} {}", other.ptr_eq(&again), other.ptr_eq(&nothing));
    println!("  {} weak", Rc::weak_count(&gannet));
    drop(other);
    println!("  {} weak", Rc::weak_count(&gannet));
    println!("  {:?}", again);

    println!("the last owner takes the value out");
    let lone = Rc::new(Vessel { name: String::from("Skua"), tons: 12, home: Weak::new() });
    let twin = Rc::clone(&lone);
    let lone = match Rc::try_unwrap(lone) {
        Ok(_) => panic!("there were two owners"),
        Err(still) => still,
    };
    println!("  still shared: {}", Rc::strong_count(&lone));
    drop(twin);
    let vessel = Rc::try_unwrap(lone).ok().unwrap();
    println!("  out: {} of {} tons", vessel.name, vessel.tons);
    let mut solo = Rc::new(5);
    *Rc::get_mut(&mut solo).unwrap() += 1;
    let pair = Rc::clone(&solo);
    let refused = Rc::get_mut(&mut solo).is_none();
    println!("  {} {}", solo, refused);
    *Rc::make_mut(&mut solo) += 10;
    println!("  {} {} {}", solo, pair, Rc::ptr_eq(&solo, &pair));
    println!("  {:?} {:?}", Rc::into_inner(pair), Rc::into_inner(Rc::clone(&solo)));
    println!("  {} strong", Rc::strong_count(&solo));
    // a watcher is enough to stop the owner changing the value where it is
    let watcher = Rc::downgrade(&solo);
    println!("  {} {}", Rc::get_mut(&mut solo).is_none(), watcher.upgrade().is_some());
    // so the owner moves it somewhere new, and the watcher is left with nothing
    *Rc::make_mut(&mut solo) += 100;
    println!("  {} {} {}", solo, watcher.upgrade().is_none(), Rc::weak_count(&solo));
    let shared = Rc::clone(&solo);
    println!("  {}", Rc::unwrap_or_clone(shared) + Rc::strong_count(&solo));
    println!("  {}", Rc::unwrap_or_clone(solo));
    let bell = Rc::new(Vessel { name: String::from("Shag"), tons: 7, home: Weak::new() });
    let rung = Rc::clone(&bell);
    println!("  {}", Rc::try_unwrap(bell).is_err());
    println!("  {} strong", Rc::strong_count(&rung));

    println!("taken out from under its watchers");
    let cutter = Rc::new(String::from("Kittiwake"));
    let lookout = Rc::downgrade(&cutter);
    println!("  {:?}", Rc::try_unwrap(cutter));
    println!("  {} {}", lookout.strong_count(), lookout.upgrade().is_none());
    let ketch = Rc::new(String::from("Fulmar"));
    let lookout = Rc::downgrade(&ketch);
    println!("  {:?}", Rc::into_inner(ketch));
    println!("  {} {}", lookout.strong_count(), lookout.upgrade().is_none());
    let yawl = Rc::new(String::from("Petrel"));
    let lookout = Rc::downgrade(&yawl);
    println!("  {}", Rc::unwrap_or_clone(yawl));
    println!("  {} {}", lookout.strong_count(), lookout.upgrade().is_none());

    println!("a copy of a watcher is one more watcher");
    let skiff = Rc::new(String::from("Dunlin"));
    let lookouts = vec![Rc::downgrade(&skiff), Rc::downgrade(&skiff)];
    println!("  {}", Rc::weak_count(&skiff));
    let reliefs = lookouts.clone();
    println!("  {}", Rc::weak_count(&skiff));
    let mooring = Mooring { boat: Rc::downgrade(&skiff), fathoms: 3 };
    let other = mooring.clone();
    let pair = (Weak::clone(&mooring.boat), other.fathoms);
    let again = pair.clone();
    println!("  {} {}", Rc::weak_count(&skiff), again.1);
    drop(reliefs);
    drop(other);
    println!("  {}", Rc::weak_count(&skiff));
    drop(lookouts);
    drop(mooring);
    drop(pair);
    println!("  {}", Rc::weak_count(&skiff));
    println!("done");
}
