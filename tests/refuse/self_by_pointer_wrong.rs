// What a `self` may not be, and what a method that takes a pointer is not
// called on.
use std::rc::Rc;
use std::sync::Arc;

struct Kite;

impl Kite {
    fn listed(self: Vec<Self>) {}
    fn counted(self: u32) {}
    fn land(self: Box<Self>) {}
    fn hold(self: Rc<Self>) {}
}

trait Errand {
    fn run(self: Box<Self>);
}

impl Errand for Kite {
    fn run(self: Arc<Self>) {}
}

trait Held {
    fn held(self: Rc<Self>);
}

impl Held for Kite {
    fn held(self: Rc<Self>) {}
}

fn main() {
    Kite.land();
    Box::new(Kite).hold();
    Kite.held();
    let kite = Rc::new(Kite);
    kite.hold();
    kite.hold();
}
