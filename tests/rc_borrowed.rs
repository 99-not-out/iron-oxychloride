// A reference to a pointer or a cell is copied as a reference: there is still
// one pointer, and one cell. And what is moved is moved, not cloned.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::mem;
use std::rc::Rc;

#[derive(Debug)]
struct Gauge {
    name: &'static str,
    level: Cell<u32>,
}

impl Clone for Gauge {
    fn clone(&self) -> Gauge {
        println!("  (a second {} gauge is made)", self.name);
        Gauge { name: self.name, level: Cell::new(self.level.get()) }
    }
}

#[derive(Debug, Clone)]
struct Panel {
    title: String,
    gauges: Vec<Gauge>,
    shared: Rc<RefCell<Vec<u32>>>,
}

fn holders(found: Option<&Rc<String>>) -> usize {
    match found {
        Some(pointer) => Rc::strong_count(pointer),
        None => 0,
    }
}

fn raise(pair: (&Cell<u32>, u32)) -> u32 {
    pair.0.set(pair.0.get() + pair.1);
    pair.0.get()
}

fn fill_both(gauges: [&Gauge; 2], to: u32) {
    for gauge in gauges {
        gauge.level.set(to);
    }
}

fn main() {
    println!("an option of a reference to a pointer");
    let chart = Rc::new(String::from("chart"));
    let found = Some(&chart);
    let again = found;
    let cloned = found.clone();
    println!("  {} {} {}", holders(found), holders(again), holders(cloned));
    let extra = again.map(Rc::clone);
    println!("  {} {}", holders(found), extra.is_some());
    let by_name: HashMap<&str, Rc<String>> = HashMap::from([("chart", Rc::clone(&chart))]);
    let looked_up = by_name.get("chart");
    let passed_on = looked_up;
    println!("  {} {}", holders(looked_up), holders(passed_on));
    println!("  {}", Rc::ptr_eq(passed_on.unwrap(), &chart));

    println!("a pair with a reference to a cell");
    let depth = Cell::new(10);
    let pair = (&depth, 5);
    let copy = pair;
    println!("  {} {}", raise(pair), raise(copy));
    println!("  {} {}", depth.get(), pair.0.get());
    let fuel = Gauge { name: "fuel", level: Cell::new(1) };
    let water = Gauge { name: "water", level: Cell::new(2) };
    let both = [&fuel, &water];
    let same = both;
    fill_both(same, 7);
    fill_both(both.clone(), 8);
    println!("  {} {}", fuel.level.get(), water.level.get());
    let first: Option<&Gauge> = both.first().copied();
    let twice = first;
    twice.unwrap().level.set(9);
    println!("  {:?}", fuel);

    println!("taking, replacing, swapping");
    let mut hold = vec![Rc::clone(&chart), Rc::clone(&chart)];
    println!("  {} holders", Rc::strong_count(&chart));
    let moved = mem::take(&mut hold);
    println!("  {} holders, {} and {}", Rc::strong_count(&chart), hold.len(), moved.len());
    let mut other = vec![Rc::clone(&chart)];
    mem::swap(&mut hold, &mut other);
    println!("  {} holders, {} and {}", Rc::strong_count(&chart), hold.len(), other.len());
    let old = mem::replace(&mut hold, Vec::new());
    println!("  {} holders, {} and {}", Rc::strong_count(&chart), hold.len(), old.len());
    drop(old);
    drop(moved);
    println!("  {} holders", Rc::strong_count(&chart));

    let mut gauges = vec![Gauge { name: "oil", level: Cell::new(3) }];
    let taken = mem::take(&mut gauges);
    println!("  {} and {}", gauges.len(), taken.len());
    let mut one = Gauge { name: "steam", level: Cell::new(4) };
    let mut two = Gauge { name: "vacuum", level: Cell::new(5) };
    mem::swap(&mut one, &mut two);
    let was = mem::replace(&mut one, Gauge { name: "bilge", level: Cell::new(6) });
    println!("  {} {} {}", one.name, two.name, was.name);
    let log = Rc::new(RefCell::new(vec![1]));
    let mut panel = Panel { title: String::from("main"), gauges: taken, shared: Rc::clone(&log) };
    let spare = Panel { title: String::from("spare"), gauges: Vec::new(), shared: Rc::clone(&log) };
    let previous = mem::replace(&mut panel, spare);
    println!("  {} then {}, {} share the log", previous.title, panel.title, Rc::strong_count(&log));
    let mut names: HashMap<u8, Rc<String>> = HashMap::new();
    names.insert(1, Rc::clone(&chart));
    let emptied = mem::take(&mut names);
    println!("  {} holders, {} and {}", Rc::strong_count(&chart), names.len(), emptied.len());
    let mut text = String::from("port");
    let before = mem::replace(&mut text, String::from("starboard"));
    println!("  {} {}", before, text);
    let mut berth = (Rc::clone(&chart), 4);
    let left = mem::replace(&mut berth, (Rc::clone(&chart), 9));
    println!("  {} then {}, {} holders", left.1, berth.1, Rc::strong_count(&chart));
    let mut watches = [Rc::new(String::from("first")), Rc::new(String::from("middle"))];
    let mut reliefs = [Rc::new(String::from("morning")), Rc::new(String::from("forenoon"))];
    mem::swap(&mut watches, &mut reliefs);
    let stood = mem::replace(&mut watches, [Rc::clone(&reliefs[0]), Rc::clone(&reliefs[0])]);
    println!("  {} {} {} {}", stood[0], watches[1], reliefs[1], Rc::strong_count(&reliefs[0]));

    println!("a clone that is asked for");
    let copied = previous.clone();
    copied.shared.borrow_mut().push(2);
    println!("  {} gauges, {:?}, {} share the log", copied.gauges.len(), log.borrow(), Rc::strong_count(&log));
    println!("done");
}
