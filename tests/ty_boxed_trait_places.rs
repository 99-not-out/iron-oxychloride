// More places that hold a `Box<dyn Trait>`, each given a value of another
// type through a `&mut` to it: what a method hands back, a slice, a generic
// function's parameter, what the library's cells and collections lend.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::error::Error;
use std::fmt::Display;
use std::rc::Rc;
use std::sync::Mutex;

trait Lamp {
    fn glow(&self) -> String;
    fn trim(&mut self);
    fn next(&self) -> Box<dyn Lamp>;
}

struct Oil(u8);

struct Gas {
    jets: u8,
    lit: bool,
}

struct Carbon;

impl Lamp for Oil {
    fn glow(&self) -> String {
        format!("oil{}", self.0)
    }
    fn trim(&mut self) {
        self.0 += 1;
    }
    fn next(&self) -> Box<dyn Lamp> {
        Box::new(Gas { jets: self.0, lit: true })
    }
}

impl Lamp for Gas {
    fn glow(&self) -> String {
        format!("gas{}{}", self.jets, if self.lit { "+" } else { "-" })
    }
    fn trim(&mut self) {
        self.lit = !self.lit;
    }
    fn next(&self) -> Box<dyn Lamp> {
        Box::new(Carbon)
    }
}

impl Lamp for Carbon {
    fn glow(&self) -> String {
        "carbon".to_string()
    }
    fn trim(&mut self) {}
    fn next(&self) -> Box<dyn Lamp> {
        Box::new(Oil(0))
    }
}

struct Street {
    lamps: Vec<Box<dyn Lamp>>,
}

impl Street {
    fn post(&mut self, at: usize) -> &mut Box<dyn Lamp> {
        &mut self.lamps[at]
    }

    fn far_end(&mut self) -> Option<&mut Box<dyn Lamp>> {
        self.lamps.last_mut()
    }

    fn show(&self) -> String {
        self.lamps.iter().map(|lamp| lamp.glow()).collect::<Vec<_>>().join(" ")
    }
}

fn put<T>(slot: &mut T, new: T) -> T {
    std::mem::replace(slot, new)
}

fn relight(all: &mut [Box<dyn Lamp>]) {
    for lamp in all {
        *lamp = lamp.next();
    }
}

struct Bracket<T> {
    held: T,
}

impl<T> Bracket<T> {
    fn held_mut(&mut self) -> &mut T {
        &mut self.held
    }
}

fn main() {
    // what a method hands back, a slice, a closure's parameter
    let mut street = Street {
        lamps: vec![Box::new(Oil(1)), Box::new(Gas { jets: 2, lit: false }), Box::new(Carbon)],
    };
    *street.post(0) = Box::new(Carbon);
    street.post(1).trim();
    if let Some(lamp) = street.far_end() {
        *lamp = Box::new(Oil(9));
        lamp.trim();
    }
    println!("{}", street.show());
    relight(&mut street.lamps);
    println!("{}", street.show());
    street.lamps.iter_mut().for_each(|lamp| *lamp = lamp.next());
    println!("{}", street.show());

    // a generic function, and two halves of one Vec
    let old = put(&mut street.lamps[2], Box::new(Carbon));
    println!("{} and no more {}", street.show(), old.glow());
    street.lamps.swap(0, 2);
    let (near, far) = street.lamps.split_at_mut(1);
    std::mem::swap(&mut near[0], &mut far[0]);
    println!("{}", street.show());

    // the other collections
    let mut quay: VecDeque<Box<dyn Lamp>> = VecDeque::new();
    quay.push_back(Box::new(Oil(3)));
    quay.push_back(Box::new(Carbon));
    if let Some(front) = quay.front_mut() {
        *front = front.next();
    }
    if let Some(back) = quay.back_mut() {
        *back = Box::new(Oil(4));
    }
    for lamp in quay.iter_mut() {
        lamp.trim();
    }
    println!("{}", quay.iter().map(|lamp| lamp.glow()).collect::<Vec<_>>().join(" "));
    *quay.get_mut(0).unwrap() = Box::new(Carbon);
    println!("{}", quay[0].glow());

    let mut by_number: BTreeMap<u8, Box<dyn Lamp>> = BTreeMap::new();
    by_number.insert(1, Box::new(Oil(1)));
    by_number.insert(2, Box::new(Carbon));
    for (_, lamp) in by_number.iter_mut() {
        *lamp = lamp.next();
    }
    if let Some(lamp) = by_number.get_mut(&2) {
        *lamp = Box::new(Gas { jets: 7, lit: true });
    }
    for lamp in by_number.values_mut() {
        lamp.trim();
    }
    println!("{}", by_number.values().map(|lamp| lamp.glow()).collect::<Vec<_>>().join(" "));

    let mut by_name: HashMap<&str, Box<dyn Lamp>> = HashMap::new();
    by_name.insert("gate", Box::new(Oil(1)));
    for (_, lamp) in by_name.iter_mut() {
        *lamp = lamp.next();
    }
    for (_, lamp) in &mut by_name {
        lamp.trim();
    }
    println!("{}", by_name["gate"].glow());

    // a RefCell and a Mutex
    let shared = Rc::new(RefCell::new(Box::new(Oil(5)) as Box<dyn Lamp>));
    *shared.borrow_mut() = Box::new(Carbon);
    {
        let mut lent = shared.borrow_mut();
        *lent = lent.next();
        lent.trim();
    }
    let was = shared.replace(Box::new(Gas { jets: 1, lit: false }));
    println!("{} was {}", shared.borrow().glow(), was.glow());
    let locked = Mutex::new(Box::new(Oil(2)) as Box<dyn Lamp>);
    *locked.lock().unwrap() = Box::new(Carbon);
    {
        let mut lent = locked.lock().unwrap();
        let next = lent.next();
        *lent = next;
        lent.trim();
    }
    println!("{}", locked.lock().unwrap().glow());

    // an array, a tuple, an Option, a struct that is made for a type
    let mut pair: [Box<dyn Lamp>; 2] = [Box::new(Oil(1)), Box::new(Carbon)];
    for lamp in pair.iter_mut() {
        *lamp = lamp.next();
    }
    let first = &mut pair[0];
    *first = first.next();
    println!("{} {}", pair[0].glow(), pair[1].glow());
    let mut numbered: (Box<dyn Lamp>, u8) = (Box::new(Oil(1)), 2);
    {
        let (ref mut lamp, _) = numbered;
        *lamp = lamp.next();
    }
    let lamp = &mut numbered.0;
    lamp.trim();
    *lamp = lamp.next();
    println!("{} {}", numbered.0.glow(), numbered.1);
    let mut porch: Option<Box<dyn Lamp>> = None;
    let lamp = porch.insert(Box::new(Oil(1)));
    *lamp = lamp.next();
    let lamp = porch.get_or_insert_with(|| Box::new(Carbon));
    lamp.trim();
    println!("{}", porch.as_ref().unwrap().glow());
    match &mut porch {
        Some(lamp) => *lamp = Box::new(Oil(8)),
        None => {}
    }
    if let Some(lamp) = porch.as_deref_mut() {
        lamp.trim();
    }
    println!("{}", porch.take().unwrap().glow());
    let mut bracket = Bracket { held: Box::new(Oil(1)) as Box<dyn Lamp> };
    *bracket.held_mut() = Box::new(Carbon);
    let held = bracket.held_mut();
    *held = held.next();
    held.trim();
    println!("{}", bracket.held.glow());

    // traits of the library
    let mut shown: Box<dyn Display> = Box::new(5);
    let slot = &mut shown;
    *slot = Box::new("five");
    println!("{}", shown);
    let mut wrong: Box<dyn Error> = "no oil".into();
    let slot = &mut wrong;
    *slot = "no wick".into();
    println!("{}", wrong);
}
