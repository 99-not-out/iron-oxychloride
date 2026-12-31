// `Rc<dyn Trait>` and `Arc<dyn Trait>`: a trait object with several owners.
use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::fmt::{self, Debug, Display};
use std::rc::{Rc, Weak};
use std::sync::{Arc, Mutex};
use std::thread;

trait Light {
    fn name(&self) -> String;
    fn range(&self) -> u32 {
        5
    }
}

struct Tower {
    name: String,
    seen: Cell<u32>,
}

impl Light for Tower {
    fn name(&self) -> String {
        self.seen.set(self.seen.get() + 1);
        format!("{} ({})", self.name, self.seen.get())
    }
    fn range(&self) -> u32 {
        20
    }
}

impl Drop for Tower {
    fn drop(&mut self) {
        println!("{} is dark", self.name);
    }
}

#[derive(Clone, Copy)]
enum Buoy {
    Bell,
    Lit(u32),
}

impl Light for Buoy {
    fn name(&self) -> String {
        "buoy".to_string()
    }
    fn range(&self) -> u32 {
        match self {
            Buoy::Bell => 0,
            Buoy::Lit(n) => *n,
        }
    }
}

impl Light for u8 {
    fn name(&self) -> String {
        format!("no. {self}")
    }
}

fn tower(name: &str) -> Rc<dyn Light> {
    Rc::new(Tower {
        name: name.to_string(),
        seen: Cell::new(0),
    })
}

fn farthest(lights: &[Rc<dyn Light>]) -> Option<Rc<dyn Light>> {
    lights.iter().max_by_key(|light| light.range()).cloned()
}

fn shown(light: &dyn Light) -> String {
    format!("{}: {}", light.name(), light.range())
}

fn any_light<L: Light + ?Sized>(light: &L) -> u32 {
    light.range() + 1
}

trait Watcher {
    fn told(&mut self, news: &str);
    fn count(&self) -> usize;
}

struct Log(Vec<String>);

impl Watcher for Log {
    fn told(&mut self, news: &str) {
        self.0.push(news.to_uppercase());
    }
    fn count(&self) -> usize {
        self.0.len()
    }
}

struct Bell(usize);

impl Watcher for Bell {
    fn told(&mut self, news: &str) {
        self.0 += news.len();
    }
    fn count(&self) -> usize {
        self.0
    }
}

#[derive(Default)]
struct Harbour {
    watchers: Vec<Weak<RefCell<dyn Watcher>>>,
}

impl Harbour {
    fn tell(&self, news: &str) -> usize {
        let mut told = 0;
        for watcher in &self.watchers {
            if let Some(watcher) = watcher.upgrade() {
                watcher.borrow_mut().told(news);
                told += 1;
            }
        }
        told
    }
}

trait Shift: Send + Sync {
    fn hours(&self, day: usize) -> usize;
}

struct Fixed(usize);

impl Shift for Fixed {
    fn hours(&self, _day: usize) -> usize {
        self.0
    }
}

struct Turns(Mutex<Vec<usize>>);

impl Shift for Turns {
    fn hours(&self, day: usize) -> usize {
        let mut turns = self.0.lock().unwrap();
        turns.push(day);
        day * 2
    }
}

struct Place(i32, i32);

impl Display for Place {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{}N {}W", self.0, self.1)
    }
}

fn main() {
    let start: Rc<dyn Light> = tower("Start");
    let lit = Rc::new(Buoy::Lit(30));
    let lights: Vec<Rc<dyn Light>> = vec![
        start.clone(),
        Rc::new(Buoy::Bell),
        lit.clone(),
        Rc::new(7u8),
    ];
    for light in &lights {
        println!("{} {}", light.name(), light.range());
    }
    println!(
        "{} {}",
        Rc::strong_count(&start),
        Rc::ptr_eq(&start, &lights[0])
    );
    println!("{:?}", farthest(&lights).map(|light| shown(&*light)));
    println!(
        "{} {} {}",
        shown(start.as_ref()),
        any_light(&*start),
        any_light(&*lit)
    );
    drop(lights);
    println!("{}", Rc::strong_count(&start));
    let kept = Rc::new(Tower {
        name: "Lizard".into(),
        seen: Cell::new(6),
    });
    let as_light = kept.clone() as Rc<dyn Light>;
    println!(
        "{} {} {}",
        as_light.name(),
        kept.seen.get(),
        Rc::strong_count(&kept)
    );
    drop(kept);
    println!("still lit");
    drop(as_light);
    drop(start);

    let log = Rc::new(RefCell::new(Log(vec![])));
    let bell: Rc<RefCell<dyn Watcher>> = Rc::new(RefCell::new(Bell(0)));
    let mut harbour = Harbour::default();
    let log_too: Rc<RefCell<dyn Watcher>> = log.clone();
    harbour.watchers.push(Rc::downgrade(&log_too));
    harbour.watchers.push(Rc::downgrade(&bell));
    println!("{} {}", harbour.tell("gale"), harbour.tell("fog"));
    println!("{:?} {}", log.borrow().0, bell.borrow().count());
    drop(bell);
    println!("{} {}", harbour.tell("calm"), log.borrow().count());

    let shifts: Vec<Arc<dyn Shift>> = vec![Arc::new(Fixed(8)), Arc::new(Turns(Mutex::new(vec![])))];
    let hands: Vec<_> = (1..4)
        .map(|day| {
            let shifts = shifts.clone();
            thread::spawn(move || shifts.iter().map(|shift| shift.hours(day)).sum::<usize>())
        })
        .collect();
    println!(
        "{:?}",
        hands
            .into_iter()
            .map(|hand| hand.join().unwrap())
            .collect::<Vec<_>>()
    );

    let mut places: BTreeMap<&str, Rc<dyn Display>> = BTreeMap::new();
    places.insert("Rockall", Rc::new(Place(57, 13)));
    places.insert("depth", Rc::new(3.5));
    places.insert("note", Rc::new("none"));
    for (name, place) in &places {
        println!("{name} = {place}");
    }
    let debugged: Rc<dyn Debug> = Rc::new(vec![Some(1), None]);
    println!("{debugged:?}");
    let boxed: Box<dyn Light> = Box::new(9u8);
    let shared: Rc<dyn Light> = Rc::from(boxed);
    println!("{}", shared.name());
}
