// A place that is named as a statement is moved out of, and what was in it
// is dropped there and then: not when its variable would have gone.

use std::cell::RefCell;
use std::rc::Rc;

struct Kite(&'static str);

impl Drop for Kite {
    fn drop(&mut self) {
        println!("  the {} kite comes down", self.0);
    }
}

struct Pair {
    high: Kite,
    low: Kite,
}

fn flown(name: &'static str) -> Kite {
    println!("  the {} kite goes up", name);
    Kite(name)
}

fn let_go<T>(held: T) {
    held;
    println!("  let go");
}

fn main() {
    println!("a variable:");
    let red = flown("red");
    red;
    println!("  after it");

    println!("a field:");
    let pair = Pair { high: flown("high"), low: flown("low") };
    pair.high;
    println!("  after it: the {} one is still up", pair.low.0);

    println!("what a Box holds:");
    let boxed = Box::new(flown("boxed"));
    *boxed;
    println!("  after it");

    println!("a part of something that is in no variable:");
    (flown("first"), flown("second")).1;
    println!("  after it");

    println!("in a branch, and in a loop:");
    let green = flown("green");
    let mut rest = vec![flown("one"), flown("two")];
    if rest.len() == 2 {
        green;
        println!("  the branch goes on");
    }
    while let Some(next) = rest.pop() {
        next;
        println!("  the loop goes on");
    }

    println!("in a function that takes anything:");
    let_go(flown("blue"));
    let_go(7);

    println!("a count:");
    let shared = Rc::new(flown("shared"));
    let other = Rc::clone(&shared);
    println!("  {} hold it", Rc::strong_count(&shared));
    other;
    println!("  {} holds it", Rc::strong_count(&shared));

    println!("a guard:");
    let line = RefCell::new(10);
    let guard = line.borrow_mut();
    guard;
    *line.borrow_mut() += 5;
    println!("  the line is {} long", line.borrow());

    println!("and `let _ =` takes nothing:");
    let kept = flown("kept");
    let _ = kept;
    println!("  the {} kite is still up", kept.0);
    println!("the end");
}
