// Trait objects of traits that are given types: `dyn Listener<Knock>` and
// `dyn Feed<Item = u8>`.
use std::cell::RefCell;
use std::fmt::Debug;
use std::rc::Rc;

// ---- a type parameter ----

#[derive(Debug, Clone, PartialEq)]
struct Knock {
    door: String,
    times: u32,
}

trait Listener<E> {
    fn hear(&mut self, event: &E) -> bool;
    fn name(&self) -> String {
        "somebody".to_string()
    }
}

struct Counter {
    heard: u32,
}

// one struct listens for two kinds of thing
impl Listener<Knock> for Counter {
    fn hear(&mut self, event: &Knock) -> bool {
        self.heard += event.times;
        self.heard > 3
    }
}

impl Listener<u8> for Counter {
    fn hear(&mut self, event: &u8) -> bool {
        self.heard += u32::from(*event) * 100;
        false
    }
    fn name(&self) -> String {
        format!("a counter of bytes at {}", self.heard)
    }
}

// an enum, and a number: neither is a struct
enum Mood {
    Calm,
    Cross(u32),
}

impl Listener<Knock> for Mood {
    fn hear(&mut self, event: &Knock) -> bool {
        *self = match self {
            Mood::Calm => Mood::Cross(event.times),
            Mood::Cross(n) => Mood::Cross(*n + event.times),
        };
        matches!(self, Mood::Cross(n) if *n > 2)
    }
    fn name(&self) -> String {
        match self {
            Mood::Calm => "calm".to_string(),
            Mood::Cross(n) => format!("cross {n}"),
        }
    }
}

impl Listener<Knock> for i64 {
    fn hear(&mut self, event: &Knock) -> bool {
        *self -= i64::from(event.times);
        *self < 0
    }
}

// whatever takes the event is a listener
struct Told<F>(F);

impl<E, F: FnMut(&E) -> bool> Listener<E> for Told<F> {
    fn hear(&mut self, event: &E) -> bool {
        (self.0)(event)
    }
}

struct Porch<E> {
    all: Vec<Box<dyn Listener<E>>>,
}

impl<E: Debug> Porch<E> {
    fn new() -> Self {
        Porch { all: Vec::new() }
    }
    fn add(&mut self, listener: Box<dyn Listener<E>>) -> &mut Self {
        self.all.push(listener);
        self
    }
    fn add_any<L: Listener<E> + 'static>(&mut self, listener: L) -> &mut Self {
        self.all.push(Box::new(listener));
        self
    }
    fn send(&mut self, event: E) -> usize {
        self.all
            .iter_mut()
            .filter_map(|l| l.hear(&event).then(|| ()))
            .count()
    }
    fn names(&self) -> Vec<String> {
        self.all.iter().map(|l| l.name()).collect()
    }
}

fn type_parameters() {
    let mut porch = Porch::new();
    porch
        .add(Box::new(Counter { heard: 0 }))
        .add(Box::new(Mood::Calm))
        .add_any(3i64)
        .add_any(Told(|k: &Knock| k.door == "back"));
    for (door, times) in [("front", 2), ("back", 2), ("front", 1)] {
        let door = door.to_string();
        let heard = porch.send(Knock {
            door: door.clone(),
            times,
        });
        println!("{door}: {heard}");
    }
    println!("{:?}", porch.names());

    let mut bytes: Porch<u8> = Porch::new();
    bytes.add_any(Counter { heard: 5 });
    println!("{} {:?}", bytes.send(7), bytes.names());

    // lent, and shared
    let mut c = Counter { heard: 1 };
    let lent: &mut dyn Listener<Knock> = &mut c;
    println!(
        "{} {}",
        lent.hear(&Knock {
            door: "side".into(),
            times: 9
        }),
        lent.name()
    );
    let lent: &mut dyn Listener<u8> = &mut c;
    println!("{} {}", lent.hear(&2), lent.name());
    let shared: Rc<RefCell<dyn Listener<u8>>> = Rc::new(RefCell::new(c));
    let other = Rc::clone(&shared);
    other.borrow_mut().hear(&1);
    println!("{} {}", shared.borrow().name(), Rc::strong_count(&shared));
}

// ---- a parameter with a default ----

trait Scale<By = i32> {
    fn scaled(&self, by: By) -> Self::Out;
    type Out: Debug;
}

impl Scale for i32 {
    type Out = i32;
    fn scaled(&self, by: i32) -> i32 {
        self * by
    }
}

impl Scale<&str> for i32 {
    type Out = String;
    fn scaled(&self, by: &str) -> String {
        format!("{self}{by}")
    }
}

fn scales(plain: &dyn Scale<Out = i32>, unit: &dyn Scale<&'static str, Out = String>) {
    println!("{:?} {:?}", plain.scaled(4), unit.scaled("kg"));
}

// ---- associated types ----

trait Feed {
    type Item;
    fn pull(&mut self) -> Option<Self::Item>;
    fn skip_one(&mut self) -> bool {
        self.pull().is_some()
    }
}

struct Upto(u8, u8);

impl Feed for Upto {
    type Item = u8;
    fn pull(&mut self) -> Option<u8> {
        (self.0 < self.1).then(|| {
            self.0 += 1;
            self.0
        })
    }
}

struct Words(Vec<&'static str>);

impl Feed for Words {
    type Item = &'static str;
    fn pull(&mut self) -> Option<&'static str> {
        self.0.pop()
    }
    fn skip_one(&mut self) -> bool {
        self.0.clear();
        false
    }
}

// a feed of what another gives, twice
struct Doubled<T> {
    from: Box<dyn Feed<Item = T>>,
    held: Option<T>,
}

impl<T: Clone> Feed for Doubled<T> {
    type Item = T;
    fn pull(&mut self) -> Option<T> {
        match self.held.take() {
            Some(t) => Some(t),
            None => {
                self.held = self.from.pull();
                self.held.clone()
            }
        }
    }
}

fn drain<T>(feed: &mut dyn Feed<Item = T>) -> Vec<T> {
    let mut all = vec![];
    while let Some(x) = feed.pull() {
        all.push(x);
    }
    all
}

fn drain_any<F: Feed + ?Sized>(feed: &mut F) -> Vec<F::Item> {
    let mut all = vec![];
    while let Some(x) = feed.pull() {
        all.push(x);
    }
    all
}

fn associated_types() {
    println!("{:?}", drain(&mut Upto(0, 3)));
    let mut boxed: Box<dyn Feed<Item = u8>> = Box::new(Upto(4, 9));
    println!("{} {:?}", boxed.skip_one(), boxed.pull());
    println!("{:?}", drain_any(&mut *boxed));
    let mut words: Box<dyn Feed<Item = &str>> = Box::new(Words(vec!["one", "two", "three"]));
    println!("{:?} {} {:?}", words.pull(), words.skip_one(), words.pull());
    let mut twice = Doubled {
        from: Box::new(Upto(1, 3)),
        held: None,
    };
    println!("{:?}", drain(&mut twice));
    let nested = Doubled {
        from: Box::new(Upto(0, 2)),
        held: None,
    };
    let mut four = Doubled {
        from: Box::new(nested),
        held: None,
    };
    println!("{:?}", drain_any(&mut four));
}

// ---- traits above and below ----

trait Named: Debug {
    fn title(&self) -> String {
        format!("<{self:?}>")
    }
}

trait Tray<T>: Named {
    fn put(&mut self, item: T) -> usize;
}

trait ByteTray: Tray<u8> + Feed<Item = u8> {
    fn both(&mut self, item: u8) -> Option<u8> {
        self.put(item);
        self.put(item + 1);
        self.pull()
    }
}

#[derive(Debug, Default)]
struct Pile(Vec<u8>);

impl Named for Pile {}

impl Tray<u8> for Pile {
    fn put(&mut self, item: u8) -> usize {
        self.0.push(item);
        self.0.len()
    }
}

impl Tray<String> for Pile {
    fn put(&mut self, item: String) -> usize {
        self.0.extend(item.bytes());
        self.0.len()
    }
}

impl Feed for Pile {
    type Item = u8;
    fn pull(&mut self) -> Option<u8> {
        self.0.pop()
    }
}

impl ByteTray for Pile {}

fn fill(tray: &mut dyn Tray<u8>) -> usize {
    tray.put(1) + tray.put(2)
}

fn above_and_below() {
    let mut trays: Vec<Box<dyn Tray<String>>> =
        vec![Box::new(Pile::default()), Box::new(Pile(vec![9]))];
    for tray in trays.iter_mut() {
        println!("{} {} {:?}", tray.put("ab".to_string()), tray.title(), tray);
    }
    let mut pile: Box<dyn ByteTray> = Box::<Pile>::default();
    println!("{:?} {:?}", pile.both(40), pile.pull());
    println!("{} {}", fill(&mut *pile), pile.title());
    let feed: &mut dyn Feed<Item = u8> = &mut *pile;
    println!("{:?}", drain(feed));
}

fn main() {
    type_parameters();
    scales(&6, &7);
    associated_types();
    above_and_below();
}
