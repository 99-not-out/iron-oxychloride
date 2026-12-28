// A `Box<dyn Trait>` in a place, replaced through a `&mut` to the place by a
// value of another type: what is there afterwards is the new value, whatever
// way the `&mut` was come by.

use std::collections::HashMap;

trait Stage {
    fn name(&self) -> String;
    fn next(&self) -> Box<dyn Stage>;
    fn raise(&mut self, by: u32);
    fn level(&self) -> u32;
}

// a lock on a canal: each stage is a type of its own, and no two are alike
struct Low;

struct Filling {
    level: u32,
    sluices: u8,
}

struct High {
    level: u32,
}

struct Draining(u32, String);

impl Stage for Low {
    fn name(&self) -> String {
        "low".to_string()
    }
    fn next(&self) -> Box<dyn Stage> {
        Box::new(Filling { level: 1, sluices: 2 })
    }
    fn raise(&mut self, _by: u32) {}
    fn level(&self) -> u32 {
        0
    }
}

impl Stage for Filling {
    fn name(&self) -> String {
        format!("filling by {} sluices", self.sluices)
    }
    fn next(&self) -> Box<dyn Stage> {
        Box::new(High { level: self.level + 9 })
    }
    fn raise(&mut self, by: u32) {
        self.level += by;
    }
    fn level(&self) -> u32 {
        self.level
    }
}

impl Stage for High {
    fn name(&self) -> String {
        "high".to_string()
    }
    fn next(&self) -> Box<dyn Stage> {
        Box::new(Draining(self.level, "east".to_string()))
    }
    fn raise(&mut self, by: u32) {
        self.level += by;
    }
    fn level(&self) -> u32 {
        self.level
    }
}

impl Stage for Draining {
    fn name(&self) -> String {
        format!("draining to the {}", self.1)
    }
    fn next(&self) -> Box<dyn Stage> {
        Box::new(Low)
    }
    fn raise(&mut self, by: u32) {
        self.0 = self.0.saturating_sub(by);
    }
    fn level(&self) -> u32 {
        self.0
    }
}

// a stage that is no struct at all: the height of the water and no more
impl Stage for u32 {
    fn name(&self) -> String {
        format!("held at {}", self)
    }
    fn next(&self) -> Box<dyn Stage> {
        Box::new(Low)
    }
    fn raise(&mut self, by: u32) {
        *self += by;
    }
    fn level(&self) -> u32 {
        *self
    }
}

struct Lock {
    stage: Box<dyn Stage>,
    turns: u32,
}

impl Lock {
    fn turn(&mut self) {
        self.stage = self.stage.next();
        self.turns += 1;
    }
}

fn show(stage: &dyn Stage) -> String {
    format!("{} ({})", stage.name(), stage.level())
}

// through a `&mut` that a function is given
fn advance(stage: &mut Box<dyn Stage>) {
    *stage = stage.next();
}

fn advance_twice(stage: &mut Box<dyn Stage>) {
    advance(stage);
    advance(stage);
}

// from the `&mut` to the box, one to what is in it
fn top_up(stage: &mut dyn Stage) {
    stage.raise(5);
}

fn settle(stage: &mut Box<dyn Stage>) -> String {
    stage.raise(1);
    top_up(&mut **stage);
    top_up(stage.as_mut());
    show(&**stage)
}

fn main() {
    // a parameter
    let mut stage: Box<dyn Stage> = Box::new(Low);
    advance(&mut stage);
    println!("{}", show(&*stage));
    advance_twice(&mut stage);
    println!("{}", show(stage.as_ref()));
    println!("{}", settle(&mut stage));

    // a variable that holds the `&mut`, to a field
    let mut lock = Lock { stage: Box::new(Low), turns: 0 };
    let slot = &mut lock.stage;
    *slot = Box::new(High { level: 12 });
    slot.raise(3);
    println!("{} after {} turns", show(&*lock.stage), lock.turns);
    lock.turn();
    println!("{} after {} turns", show(&*lock.stage), lock.turns);

    // mem::replace hands back what was there, and mem::swap changes two over
    let was = std::mem::replace(&mut lock.stage, Box::new(Filling { level: 4, sluices: 1 }));
    println!("{} was {}", show(&*lock.stage), show(&*was));
    let mut spare: Box<dyn Stage> = Box::new(7u32);
    std::mem::swap(&mut lock.stage, &mut spare);
    println!("{} and {}", show(&*lock.stage), show(&*spare));
    spare.raise(2);
    lock.stage.raise(2);
    println!("{} and {}", show(&*lock.stage), show(&*spare));

    // each of a Vec, and one of it
    let mut flight: Vec<Box<dyn Stage>> = vec![Box::new(Low), Box::new(High { level: 8 }), Box::new(3u32)];
    for stage in flight.iter_mut() {
        *stage = stage.next();
    }
    for stage in &mut flight {
        stage.raise(1);
    }
    if let Some(first) = flight.first_mut() {
        *first = Box::new(Draining(6, "west".to_string()));
    }
    if let Some(last) = flight.last_mut() {
        advance(last);
    }
    *flight.get_mut(1).unwrap() = Box::new(40u32);
    let names: Vec<String> = flight.iter().map(|stage| show(&**stage)).collect();
    println!("{}", names.join(", "));

    // what a map holds
    let mut reaches: HashMap<&str, Box<dyn Stage>> = HashMap::new();
    reaches.insert("upper", Box::new(Low));
    if let Some(stage) = reaches.get_mut("upper") {
        *stage = Box::new(High { level: 20 });
    }
    *reaches.entry("lower").or_insert(Box::new(Low)) = Box::new(Draining(2, "south".to_string()));
    *reaches.entry("upper").or_insert(Box::new(Low)) = reaches["upper"].next();
    for stage in reaches.values_mut() {
        stage.raise(1);
    }
    println!("{}; {}", show(&*reaches["upper"]), show(&*reaches["lower"]));

    // what an Option holds, and what a pattern lends
    let mut berth: Option<Box<dyn Stage>> = Some(Box::new(Low));
    if let Some(stage) = berth.as_mut() {
        *stage = Box::new(Filling { level: 2, sluices: 4 });
    }
    if let Some(stage) = &mut berth {
        stage.raise(2);
        advance(stage);
    }
    if let Some(ref mut stage) = berth {
        *stage = stage.next();
    }
    println!("{}", berth.as_ref().map(|stage| show(&**stage)).unwrap_or_default());
    let Lock { ref mut stage, .. } = lock;
    *stage = Box::new(Low);
    println!("{}", show(&*lock.stage));

    // a closure that was lent the place
    let mut gate: Box<dyn Stage> = Box::new(Low);
    {
        let mut set = |to: Box<dyn Stage>| gate = to;
        set(Box::new(High { level: 1 }));
        set(Box::new(9u32));
    }
    let lent = &mut gate;
    let mut open = || *lent = lent.next();
    open();
    open();
    println!("{}", show(&*gate));
}
