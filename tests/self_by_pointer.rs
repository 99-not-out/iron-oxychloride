// Methods that are called on a pointer to what they are methods of:
// `self: Box<Self>`, `self: Rc<Self>`, `self: &Arc<Self>`.

use std::rc::Rc;
use std::sync::{Arc, Mutex};

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        println!("  {} is gone", self.0);
    }
}

// --- of a type's own

struct Kite {
    name: Loud,
    metres: u32,
}

impl Kite {
    fn new(name: &'static str, metres: u32) -> Kite {
        Kite {
            name: Loud(name),
            metres,
        }
    }
    fn land(self: Box<Self>) -> u32 {
        println!("  {} lands", self.name.0);
        self.metres
    }
    fn let_out(self: &mut Box<Self>, metres: u32) {
        self.metres += metres;
    }
    fn hold(mut self: Rc<Self>) -> usize {
        let hands = Rc::strong_count(&self);
        if let Some(kite) = Rc::get_mut(&mut self) {
            kite.metres = 0;
        }
        hands + self.metres as usize
    }
    fn share(self: &Arc<Self>) -> Arc<Self> {
        Arc::clone(self)
    }
    fn length(&self) -> u32 {
        self.metres
    }
}

// (the type may be written out, and one that is generic is no other matter)
struct Knot<T> {
    here: T,
    next: Option<Rc<Knot<T>>>,
}

impl<T: Clone> Knot<T> {
    fn tie(self: &Rc<Knot<T>>, here: T) -> Rc<Self> {
        Rc::new(Knot {
            here,
            next: Some(self.clone()),
        })
    }
    fn all(self: Rc<Self>) -> Vec<T> {
        let mut found = vec![self.here.clone()];
        let mut at = self.next.clone();
        while let Some(knot) = at {
            found.push(knot.here.clone());
            at = knot.next.clone();
        }
        found
    }
}

// --- of a trait, and of its objects

trait Errand {
    fn run(self: Box<Self>, times: u32) -> u32;
    fn name(&self) -> String;
    fn twice(self: Box<Self>) -> u32 {
        println!("  {} twice", self.name());
        self.run(2)
    }
}

impl Errand for Kite {
    fn run(self: Box<Self>, times: u32) -> u32 {
        self.length() * times
    }
    fn name(&self) -> String {
        self.name.0.to_string()
    }
}

enum Trip {
    Out(Loud),
    Back,
}

impl Errand for Trip {
    fn run(self: Box<Self>, times: u32) -> u32 {
        match *self {
            Trip::Out(loud) => loud.0.len() as u32 * times,
            Trip::Back => 0,
        }
    }
    fn name(&self) -> String {
        String::from("a trip")
    }
}

impl<F: FnOnce(u32) -> u32> Errand for F {
    fn run(self: Box<Self>, times: u32) -> u32 {
        (*self)(times)
    }
    fn name(&self) -> String {
        String::from("a closure")
    }
}

trait Shared {
    fn pass(self: Rc<Self>) -> usize;
    fn round(self: Rc<Self>) -> usize {
        println!("  round");
        Rc::clone(&self).pass()
    }
    fn look(self: &Rc<Self>) -> usize
    where
        Self: Sized,
    {
        Rc::strong_count(self)
    }
}

impl Shared for Kite {
    fn pass(self: Rc<Self>) -> usize {
        println!("  {} is passed on", self.name.0);
        self.look()
    }
}

impl Shared for Trip {
    fn pass(self: Rc<Self>) -> usize {
        match &*self {
            Trip::Out(loud) => println!("  {} is passed on", loud.0),
            Trip::Back => println!("  back is passed on"),
        }
        1
    }
}

impl Shared for u8 {
    fn pass(self: Rc<Self>) -> usize {
        *self as usize + 1
    }
}

fn twice_over<S: Shared>(shared: S) -> usize {
    let shared = Rc::new(shared);
    shared.clone().pass() + shared.round()
}

// --- of a trait that is given a type

type Told<T> = Box<dyn FnOnce(&T) + Send>;

trait Promise<T>: Send + Sync {
    fn when_kept(self: Arc<Self>, told: Told<T>);
    fn both(self: Arc<Self>, a: Told<T>, b: Told<T>) {
        Arc::clone(&self).when_kept(a);
        self.when_kept(b);
    }
}

struct Slot<T> {
    value: Mutex<T>,
}

impl<T: Send> Promise<T> for Slot<T> {
    fn when_kept(self: Arc<Self>, told: Told<T>) {
        told(&self.value.lock().unwrap());
    }
}

struct Made<T, R> {
    from: Arc<dyn Promise<T>>,
    with: fn(&T) -> R,
}

impl<T: 'static, R: 'static> Promise<R> for Made<T, R> {
    fn when_kept(self: Arc<Self>, told: Told<R>) {
        let with = self.with;
        let from = Arc::clone(&self.from);
        from.when_kept(Box::new(move |value| told(&with(value))));
    }
}

fn main() {
    println!("own");
    let mut kite = Box::new(Kite::new("red", 10));
    kite.let_out(5);
    println!("{}", kite.length());
    println!("{}", kite.land());
    println!("{}", Kite::land(Box::new(Kite::new("blue", 7))));
    let kite = Rc::new(Kite::new("green", 3));
    println!("{}", kite.clone().hold());
    println!("{}", kite.hold());
    let kite = Arc::new(Kite::new("white", 4));
    let other = kite.share();
    println!("{} {}", Arc::strong_count(&kite), other.length());
    drop((kite, other));
    let knots = Rc::new(Knot {
        here: 1,
        next: None,
    });
    println!("{:?}", knots.tie(2).tie(3).all());

    println!("boxed objects");
    let end = Loud("end");
    let errands: Vec<Box<dyn Errand>> = vec![
        Box::new(Kite::new("grey", 20)),
        Box::new(Trip::Out(Loud("out"))),
        Box::new(Trip::Back),
        Box::new(move |times| times + end.0.len() as u32),
    ];
    for errand in errands {
        let name = errand.name();
        println!("{name}: {}", errand.twice());
    }

    println!("shared objects");
    let trip = Rc::new(Trip::Out(Loud("far")));
    let objects: Vec<Rc<dyn Shared>> = vec![
        Rc::new(Kite::new("black", 1)),
        trip.clone(),
        Rc::new(Trip::Back),
        Rc::new(6u8),
    ];
    for object in &objects {
        println!("{} {}", object.clone().pass(), Rc::clone(object).round());
    }
    println!("{}", Rc::strong_count(&trip));
    drop(objects);
    println!("{}", trip.look());
    drop(trip);
    println!("{} {}", twice_over(Kite::new("last", 1)), twice_over(8u8));

    println!("promises");
    let slot: Arc<dyn Promise<u32>> = Arc::new(Slot {
        value: Mutex::new(4),
    });
    let made: Arc<dyn Promise<String>> = Arc::new(Made {
        from: slot.clone(),
        with: |n: &u32| format!("<{n}>"),
    });
    slot.when_kept(Box::new(|n| println!("{n}")));
    made.both(
        Box::new(|text| println!("a {text}")),
        Box::new(|text| println!("b {text}")),
    );
}
