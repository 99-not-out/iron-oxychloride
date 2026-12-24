// What is only borrowed is not dropped with the thing that borrowed it,
// even when that thing owns something else which is.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

struct Anchor(&'static str);

impl Drop for Anchor {
    fn drop(&mut self) {
        println!("  the {} anchor is weighed", self.0);
    }
}

// one field borrowed, one owned
struct Mooring<'a> {
    anchor: &'a Anchor,
    line: Rc<String>,
}

enum Tackle<'a> {
    Lent(&'a Anchor, Anchor),
    Spare { of: &'a Rc<String>, own: Rc<String> },
    Stowed,
}

fn fathoms(pair: &(&Anchor, Rc<String>)) -> usize {
    (pair.0).0.len() + pair.1.len()
}

fn letters(mooring: Mooring) -> usize {
    mooring.anchor.0.len() + mooring.line.len()
}

fn main() {
    let bower = Anchor("bower");
    let kedge = Anchor("kedge");
    let cable = Rc::new(String::from("cable"));

    println!("in a struct");
    {
        let mooring = Mooring { anchor: &bower, line: Rc::clone(&cable) };
        println!("  held by the {} on a {}, {} holders", mooring.anchor.0, mooring.line, Rc::strong_count(&cable));
        let n = letters(Mooring { anchor: &kedge, line: Rc::clone(&cable) });
        println!("  {} letters, {} holders", n, Rc::strong_count(&cable));
    }
    println!("  {} holder", Rc::strong_count(&cable));

    println!("in a tuple");
    {
        let pair = (&bower, Anchor("stream"));
        println!("  {} and {}", (pair.0).0, (pair.1).0);
        let both = (&cable, Rc::clone(&cable));
        println!("  {} holders", Rc::strong_count(both.0));
        drop(both);
        println!("  {} holder", Rc::strong_count(&cable));
    }

    println!("in a vector, an option, a result");
    {
        let row = vec![(&bower, Anchor("grapnel")), (&kedge, Anchor("killick"))];
        println!("  {} pairs", row.len());
        let maybe = Some((&cable, Rc::clone(&cable)));
        println!("  {} holders", Rc::strong_count(&cable));
        drop(maybe);
        println!("  {} holder", Rc::strong_count(&cable));
        let outcome: Result<(&Anchor, Rc<String>), &Anchor> = Ok((&bower, Rc::clone(&cable)));
        println!("  ok: {}", outcome.is_ok());
        let refusal: Result<Rc<String>, (&Anchor, Rc<String>)> = Err((&kedge, Rc::clone(&cable)));
        println!("  err: {}, {} holders", refusal.is_err(), Rc::strong_count(&cable));
    }
    println!("  {} holder", Rc::strong_count(&cable));

    println!("side by side in a loop");
    {
        let lent = vec![Rc::clone(&cable), Rc::clone(&cable)];
        let given = vec![Rc::new(1), Rc::new(2)];
        for (borrowed, owned) in lent.iter().zip(given) {
            println!("  {} with {}, {} holders", borrowed, owned, Rc::strong_count(borrowed));
        }
        println!("  {} holders after the loop", Rc::strong_count(&cable));
        let labelled: Vec<(&Rc<String>, Rc<String>)> = lent.iter().map(|line| (line, Rc::clone(line))).collect();
        println!("  {} holders while labelled", Rc::strong_count(&cable));
        drop(labelled);
        println!("  {} holders", Rc::strong_count(&cable));
    }

    println!("in a map");
    {
        let mut by_anchor: HashMap<&str, (&Anchor, Rc<String>)> = HashMap::new();
        by_anchor.insert("fore", (&bower, Rc::clone(&cable)));
        by_anchor.insert("aft", (&kedge, Rc::clone(&cable)));
        by_anchor.insert("fore", (&kedge, Rc::clone(&cable)));
        println!("  {} holders", Rc::strong_count(&cable));
        by_anchor.remove("aft");
        println!("  {} holders", Rc::strong_count(&cable));
        let mut lines: HashMap<&Rc<String>, Anchor> = HashMap::new();
        lines.insert(&cable, Anchor("mushroom"));
        lines.insert(&cable, Anchor("sea"));
        println!("  {} holder, {} entry", Rc::strong_count(&cable), lines.len());
        lines.clear();
        println!("  cleared");
    }

    println!("in an enum");
    {
        let lent = Tackle::Lent(&bower, Anchor("sheet"));
        let spare = Tackle::Spare { of: &cable, own: Rc::clone(&cable) };
        let stowed = Tackle::Stowed;
        for tackle in [lent, spare, stowed] {
            match &tackle {
                Tackle::Lent(theirs, ours) => println!("  the {} and the {}", theirs.0, ours.0),
                Tackle::Spare { of, own } => println!("  {} and {}, {} holders", of, own, Rc::strong_count(of)),
                Tackle::Stowed => println!("  nothing"),
            }
        }
        println!("  {} holder", Rc::strong_count(&cable));
    }

    println!("behind a pointer, in a cell");
    {
        let shared = Rc::new((&bower, Anchor("best bower")));
        let other = Rc::clone(&shared);
        println!("  {} and {}", (shared.0).0, (other.1).0);
        drop(shared);
        println!("  one owner left");
        drop(other);
        println!("  none");
        let log: RefCell<Vec<(&Anchor, Rc<String>)>> = RefCell::new(Vec::new());
        log.borrow_mut().push((&bower, Rc::clone(&cable)));
        log.borrow_mut().push((&kedge, Rc::clone(&cable)));
        println!("  {} holders", Rc::strong_count(&cable));
        log.borrow_mut().pop();
        println!("  {} holders", Rc::strong_count(&cable));
        log.borrow_mut().clear();
        println!("  {} holder", Rc::strong_count(&cable));
        // a cell that still holds something when it goes
        let pinned = RefCell::new((&bower, Rc::clone(&cable)));
        let racked = RefCell::new(vec![(&kedge, Anchor("stream"))]);
        println!("  {} and {}, {} holders", (pinned.borrow().0).0, racked.borrow().len(), Rc::strong_count(&cable));
    }
    println!("  {} holder", Rc::strong_count(&cable));

    println!("taken by a closure");
    {
        let pair = (&bower, Rc::clone(&cable));
        let look = move || (pair.0).0.len() + pair.1.len();
        println!("  {}, {} holders", look(), Rc::strong_count(&cable));
        drop(look);
        println!("  {} holder", Rc::strong_count(&cable));
        // the pair as a whole, and not its parts one by one
        let whole = (&kedge, Rc::clone(&cable));
        let weigh = move || fathoms(&whole);
        println!("  {}, {} holders", weigh(), Rc::strong_count(&cable));
        drop(weigh);
        println!("  {} holder", Rc::strong_count(&cable));
        let none = vec![&bower; 0];
        let some = vec![&kedge; 2];
        println!("  {} and {}", none.len(), some.len());
        let mut slots = vec![Some(&bower), None];
        slots.truncate(1);
        slots.clear();
        let mut pairs = vec![(&bower, Rc::clone(&cable)), (&kedge, Rc::clone(&cable))];
        pairs.truncate(1);
        println!("  {} holders", Rc::strong_count(&cable));
        pairs.retain(|pair| (pair.0).0 != "bower");
        println!("  {} holder", Rc::strong_count(&cable));
    }

    println!("in a box");
    {
        let boxed: Box<(&Anchor, Anchor)> = Box::new((&bower, Anchor("grapnel")));
        let list: Vec<Box<(&Anchor, Rc<String>)>> = vec![Box::new((&kedge, Rc::clone(&cable)))];
        println!("  {} and {}, {} holders", (boxed.1).0, list.len(), Rc::strong_count(&cable));
    }
    println!("  {} holder", Rc::strong_count(&cable));
    println!("done");
}
