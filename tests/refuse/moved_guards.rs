// What a RefCell lends is behind the guard that `borrow()` gave: a Ref or a
// RefMut. Nothing is moved out from behind one. The guard itself is a value
// like any other, and is gone once it has been given away or dropped; what
// it had borrowed cannot be reached through it after that.

use std::cell::{Ref, RefCell, RefMut};
use std::rc::Rc;

struct Crate {
    label: String,
    weight: u32,
}

fn weigh(load: Vec<String>) -> usize {
    load.len()
}

fn read(label: String) -> usize {
    label.len()
}

fn keep(page: Ref<'_, Vec<String>>) -> usize {
    page.len()
}

fn out_of_a_look(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow();
    weigh(*page)
}

fn out_of_a_change(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow_mut();
    weigh(*page)
}

fn out_of_one_with_no_name(hold: &RefCell<Vec<String>>) -> usize {
    weigh(*hold.borrow())
}

fn a_field_through_a_look(hold: &RefCell<Crate>) -> usize {
    let found = hold.borrow();
    read(found.label) + found.weight as usize
}

fn a_field_through_a_change(hold: &RefCell<Crate>) -> usize {
    let found = hold.borrow_mut();
    read(found.label)
}

fn a_field_through_one_with_no_name(hold: &RefCell<Crate>) -> usize {
    read(hold.borrow().label)
}

fn by_index_through_a_look(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow();
    read(page[0])
}

fn by_index_through_a_change(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow_mut();
    read(page[0])
}

fn by_a_pattern(hold: &RefCell<Option<String>>) -> usize {
    let found = hold.borrow();
    match *found {
        Some(label) => read(label),
        None => 0,
    }
}

fn by_a_pattern_of_its_fields(hold: &RefCell<Crate>) -> usize {
    let found = hold.borrow();
    let Crate { label, weight } = *found;
    read(label) + weight as usize
}

fn the_guard_twice(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow();
    keep(page) + keep(page)
}

fn the_guard_after_a_drop(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow();
    drop(page);
    page.len()
}

fn the_change_after_a_drop(hold: &RefCell<Vec<String>>) {
    let mut page = hold.borrow_mut();
    drop(page);
    page.push(String::new());
}

fn a_field_after_a_drop(hold: &RefCell<Crate>) -> u32 {
    let found = hold.borrow();
    drop(found);
    found.weight
}

fn a_field_given_after_a_drop(hold: &RefCell<Crate>) {
    let mut found = hold.borrow_mut();
    drop(found);
    found.weight = 4;
}

fn in_a_closure_and_after(hold: &RefCell<Vec<String>>) -> usize {
    let page = hold.borrow();
    let count = move || page.len();
    count() + page.len()
}

// Where a `*` is written, it is the guard after it that is asked for what it
// had borrowed, and the guard that is found gone.

fn looked_through_after_a_drop(hold: &RefCell<u32>) -> u32 {
    let level: RefMut<'_, u32> = hold.borrow_mut();
    drop(level);
    *level + 1
}

fn a_field_looked_through_after_a_drop(hold: &RefCell<Crate>) -> u32 {
    let found = hold.borrow();
    drop(found);
    (*found).weight
}

fn given_through_after_a_drop(hold: &RefCell<u32>) {
    let mut level = hold.borrow_mut();
    drop(level);
    *level = 4;
}

fn added_to_through_after_a_drop(hold: &RefCell<u32>) {
    let mut level = hold.borrow_mut();
    drop(level);
    *level += 4;
}

fn compared_through_after_a_drop(hold: &RefCell<String>, with: &String) -> bool {
    let found = hold.borrow();
    drop(found);
    *found == *with
}

fn lent_through_after_a_drop(hold: &RefCell<String>) -> usize {
    let found = hold.borrow();
    drop(found);
    let seen = &*found;
    seen.len()
}

// An Rc is asked the same way.

fn looked_through_an_rc_after_a_drop(level: Rc<u32>) -> u32 {
    drop(level);
    *level + 1
}

fn a_field_looked_through_an_rc_after_a_drop(found: Rc<Crate>) -> u32 {
    drop(found);
    (*found).weight
}

// A Box is not asked: it is the language that looks into one.

fn looked_through_a_box_after_a_drop(level: Box<u32>) -> u32 {
    drop(level);
    *level + 1
}

fn main() {}
