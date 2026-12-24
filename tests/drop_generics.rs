// What a generic struct, enum or function is given may be lent to it or its
// own: each use of it is compiled for the type it has there.

use std::cell::Cell;
use std::rc::Rc;

struct Buoy<'a>(&'static str, &'a Cell<u32>);

impl Drop for Buoy<'_> {
    fn drop(&mut self) {
        self.1.set(self.1.get() + 1);
        println!("  the {} buoy is lifted", self.0);
    }
}

struct Holder<T> {
    item: T,
    tag: Rc<String>,
}

enum Slot<T> {
    Full(T),
    Pair { left: T, right: T },
    Empty,
}

#[derive(Clone)]
struct Twice<T: Clone> {
    one: T,
    two: T,
}

fn hold<T>(item: T, tag: &Rc<String>) -> Holder<T> {
    Holder { item, tag: Rc::clone(tag) }
}

fn pass<T>(value: T) -> (T, u8) {
    (value, 1)
}

fn main() {
    let lifted = Cell::new(0);
    let tag = Rc::new(String::from("tag"));
    let red = Buoy("red", &lifted);
    println!("lent to a generic struct");
    {
        let lent = hold(&red, &tag);
        let owned = hold(Buoy("green", &lifted), &tag);
        println!("  {} and {}, {} hold the tag", lent.item.0, owned.item.0, Rc::strong_count(&tag));
    }
    println!("  {} lifted, {} holds the tag", lifted.get(), Rc::strong_count(&tag));
    println!("lent to a generic enum");
    {
        let slots = vec![Slot::Full(&red), Slot::Pair { left: &red, right: &red }, Slot::Empty];
        let own = vec![Slot::Full(Buoy("yellow", &lifted)), Slot::Empty];
        println!("  {} and {}", slots.len(), own.len());
    }
    println!("  {} lifted", lifted.get());
    println!("through a generic function");
    {
        let (same, n) = pass(&red);
        let (other, m) = pass(Buoy("black", &lifted));
        println!("  {} {} {} {}", same.0, n, other.0, m);
        let both = pass((&red, Rc::clone(&tag)));
        println!("  {} hold the tag, {}", Rc::strong_count(&tag), (both.0).0 .0);
    }
    println!("  {} lifted, {} holds the tag", lifted.get(), Rc::strong_count(&tag));
    println!("a generic clone");
    let twice = Twice { one: &tag, two: &tag };
    let more = twice.clone();
    let owned = Twice { one: Rc::clone(&tag), two: Rc::clone(&tag) };
    let again = owned.clone();
    println!("  {} hold the tag, {}", Rc::strong_count(&tag), Rc::ptr_eq(more.one, &again.two));
}
