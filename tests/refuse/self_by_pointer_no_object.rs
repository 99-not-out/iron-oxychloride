// There is no object of a trait with a `self: &Rc<Self>`.
use std::rc::Rc;

trait Seen {
    fn seen(self: &Rc<Self>) -> usize;
}

fn count(seen: &Rc<dyn Seen>) -> usize {
    3
}

fn main() {}
