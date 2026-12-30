// What an Rc, an Arc and a Weak hand back has on loan what the signature says,
// and holds what they held.

use std::rc::Rc;
use std::sync::Arc;

fn counted_while_it_is_changed() {
    let mut rock = Rc::new(1);
    let inside = Rc::get_mut(&mut rock);
    let again = Rc::clone(&rock);
    println!("{:?} {}", inside, again);
}

fn changed_after_it_is_gone() {
    let mut rock = Arc::new(1);
    let inside = Arc::make_mut(&mut rock);
    drop(rock);
    *inside += 1;
}

fn lent_by_what_goes_first() {
    let inside;
    {
        let mut rock = Rc::new(1);
        inside = Rc::get_mut(&mut rock);
    }
    println!("{:?}", inside);
}

fn taken_out_of_one() {
    let inside;
    {
        let text = String::from("ebb");
        inside = Rc::try_unwrap(Rc::new(&text));
    }
    println!("{:?}", inside);
}

fn taken_out_of_the_last() {
    let inside;
    {
        let text = String::from("ebb");
        inside = Arc::into_inner(Arc::new(&text));
    }
    println!("{:?}", inside);
}

fn by_its_weak_half(rock: Rc<u8>) {
    let half;
    {
        let text = String::from("ebb");
        let whole = Rc::new(&text);
        half = Rc::downgrade(&whole);
    }
    println!("{:?} {}", half.upgrade(), rock);
}

fn main() {}
