// A guard writes to a log it was lent when it goes. What it was lent is not
// its own: the log, and the mate, are still there afterwards.

use std::cell::RefCell;
use std::rc::Rc;

struct Watch<'a> {
    name: &'static str,
    log: &'a RefCell<Vec<String>>,
    relief: &'a Rc<String>,
    own: Rc<String>,
}

impl Drop for Watch<'_> {
    fn drop(&mut self) {
        let line = format!("the {} watch ends, relieved by {}", self.name, self.relief);
        self.log.borrow_mut().push(line);
    }
}

struct Bell<'a>(&'a RefCell<Vec<String>>, u32);

impl Drop for Bell<'_> {
    fn drop(&mut self) {
        self.0.borrow_mut().push(format!("{} bells", self.1));
    }
}

enum Duty<'a> {
    Lookout(Watch<'a>),
    Helm { watch: Watch<'a>, bell: Bell<'a> },
    Below(&'a Watch<'a>),
}

fn stand<'a>(log: &'a RefCell<Vec<String>>, relief: &'a Rc<String>, name: &'static str) -> Watch<'a> {
    Watch { name, log, relief, own: Rc::clone(relief) }
}

fn main() {
    let log = RefCell::new(Vec::new());
    let mate = Rc::new(String::from("the mate"));

    println!("one guard");
    {
        let first = stand(&log, &mate, "first");
        println!("  {} hold the mate, {} lines", Rc::strong_count(&mate), log.borrow().len());
        println!("  {} is his own", Rc::ptr_eq(&first.own, first.relief));
    }
    println!("  {} holds the mate, {:?}", Rc::strong_count(&mate), log.borrow());

    println!("guards in a vector");
    {
        let watches = vec![stand(&log, &mate, "middle"), stand(&log, &mate, "morning")];
        println!("  {} hold the mate", Rc::strong_count(&mate));
        let lent: Vec<&Watch> = watches.iter().collect();
        println!("  {} lent", lent.len());
        drop(lent);
        println!("  {} line", log.borrow().len());
    }
    println!("  {} holds the mate, {} lines", Rc::strong_count(&mate), log.borrow().len());

    println!("guards in an enum");
    {
        let dog = stand(&log, &mate, "dog");
        let duties = vec![
            Duty::Lookout(stand(&log, &mate, "forenoon")),
            Duty::Helm { watch: stand(&log, &mate, "afternoon"), bell: Bell(&log, 8) },
            Duty::Below(&dog),
        ];
        let below = duties.iter().filter(|duty| matches!(duty, Duty::Below(_))).count();
        println!("  {} duties, {} below, {} hold the mate", duties.len(), below, Rc::strong_count(&mate));
        drop(duties);
        println!("  {} hold the mate, {} lines", Rc::strong_count(&mate), log.borrow().len());
    }
    println!("  {} holds the mate, {} lines", Rc::strong_count(&mate), log.borrow().len());

    println!("a guard that nothing holds");
    let letters = stand(&log, &mate, "passing").name.len();
    println!("  {} letters, {} lines", letters, log.borrow().len());
    let pair = (Bell(&log, 2), &mate);
    let (bell, whom) = pair;
    println!("  {} bells for {}, {} lines", bell.1, whom, log.borrow().len());
    drop(bell);
    println!("  {} lines", log.borrow().len());

    println!("a guard that is passed on");
    let last = stand(&log, &mate, "last");
    let moved = last;
    let boxed: Box<Watch> = Box::new(moved);
    let kept = Some(boxed);
    println!("  {} lines", log.borrow().len());
    let ring = move || kept.as_ref().map(|watch| watch.name.len());
    println!("  {:?}, {} lines", ring(), log.borrow().len());
    drop(ring);
    println!("  {} lines, {} holds the mate", log.borrow().len(), Rc::strong_count(&mate));

    println!("the log");
    for line in log.borrow().iter() {
        println!("  {}", line);
    }
}
