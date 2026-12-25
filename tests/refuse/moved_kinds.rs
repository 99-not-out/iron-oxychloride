// Whether a value is moved or copied hangs on its type, and most of what the
// library makes is moved: a map, a set, an `Rc`, a cell, a path. So is
// whatever holds one of those, or holds a `&mut`; and so is a struct of your
// own that was not said to be `Copy`, whatever it is a struct of. Every
// function here is refused once; moved_kinds.expected says where, and with
// what words. (An `Rc` in a variable of its own, used after it went, gets
// words of its own from rustc.)

use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::rc::Rc;

trait Glaze {
    fn name(&self) -> String;
}

struct Ash;

impl Glaze for Ash {
    fn name(&self) -> String {
        String::from("ash")
    }
}

impl Glaze for u8 {
    fn name(&self) -> String {
        format!("glaze no. {}", self)
    }
}

struct Shelf<T> {
    pot: T,
}

#[derive(Clone, Copy)]
struct Stamp<T> {
    mark: T,
}

struct Kiln {
    fuel: Rc<String>,
    heat: u32,
}

fn fire<T>(_pot: T) {}

fn look<T>(_pot: &T) {}

fn clay() -> String {
    String::from("red clay")
}

fn some_glaze() -> impl Glaze {
    7u8
}

// what the library makes

fn a_map() {
    let tally: HashMap<String, u32> = HashMap::new();
    fire(tally);
    fire(tally);
}

fn a_set() {
    let seen: HashSet<u32> = HashSet::new();
    fire(seen);
    look(&seen);
}

fn a_cell() {
    let count = Cell::new(3);
    fire(count);
    fire(count);
}

fn a_ref_cell() {
    let notes = RefCell::new(clay());
    fire(notes);
    look(&notes);
}

fn a_path() {
    let shed = PathBuf::from("shed");
    fire(shed);
    fire(shed);
}

fn a_weak() {
    let pot = Rc::new(clay());
    let seen = Rc::downgrade(&pot);
    fire(seen);
    fire(seen);
}

// what holds something that is moved

fn what_went_well() {
    let fired: Result<String, u8> = Ok(clay());
    fire(fired);
    fire(fired);
}

fn what_went_wrong() {
    let fired: Result<u8, String> = Err(clay());
    fire(fired);
    fire(fired);
}

fn a_pair_that_can_write(heat: &mut u32) {
    let dial = (1u8, heat);
    fire(dial);
    fire(dial);
}

fn maybe_something_that_can_write(heat: &mut u32) {
    let dial = Some(heat);
    fire(dial);
    fire(dial);
}

// a struct of your own

fn a_shelf_of_some_glaze() {
    let shelf: Shelf<Box<dyn Glaze>> = Shelf { pot: Box::new(Ash) };
    fire(shelf);
    fire(shelf);
}

fn a_shelf_of_a_glaze_that_was_lent(glaze: &dyn Glaze) {
    let shelf = Shelf { pot: glaze };
    fire(shelf);
    fire(shelf);
}

fn a_stamp_of_what_is_moved() {
    let stamp = Stamp { mark: clay() };
    fire(stamp);
    fire(stamp);
}

// what is only known to be a glaze: that it is a number is not said

fn something_that_is_a_glaze() {
    let glaze = some_glaze();
    fire(glaze);
    fire(glaze);
}

fn a_stamp_of_something_that_is_a_glaze() {
    let stamp = Stamp { mark: some_glaze() };
    fire(stamp);
    fire(stamp);
}

// what a Box holds

fn part_of_what_a_box_holds() {
    let boxed = Box::new((clay(), clay()));
    fire(boxed.0);
    fire(boxed.0);
}

fn what_a_box_in_a_box_holds() {
    let boxed = Box::new(Box::new(clay()));
    fire(**boxed);
    fire(**boxed);
}

fn part_of_what_a_box_in_a_box_holds() {
    let boxed = Box::new(Box::new((clay(), 1)));
    fire(boxed.0);
    fire(boxed.0);
}

// `dbg!` takes what it shows

fn shown_by_dbg() {
    let pot = clay();
    dbg!(pot);
    look(&pot);
}

// an `Rc` in a variable of its own

fn an_rc() {
    let pot = Rc::new(clay());
    fire(pot);
    fire(pot);
}

fn an_rc_lent() {
    let pot = Rc::new(clay());
    fire(pot);
    look(&pot);
}

fn an_rc_asked() -> usize {
    let pot = Rc::new(clay());
    fire(pot);
    pot.len()
}

fn an_rc_on_every_turn() {
    let pot = Rc::new(clay());
    loop {
        fire(pot);
    }
}

fn an_rc_in_a_closure() {
    let pot = Rc::new(clay());
    let later = move || fire(pot);
    look(&pot);
    later();
}

// an `Rc` that is a part of something is a part like any other

fn an_rc_in_a_kiln(kiln: Kiln) {
    fire(kiln.fuel);
    fire(kiln.fuel);
}

fn a_kiln_without_its_rc(kiln: Kiln) {
    fire(kiln.fuel);
    fire(kiln);
}

fn an_rc_in_a_pair() {
    let pair = (Rc::new(clay()), 2);
    fire(pair);
    fire(pair);
}

fn maybe_an_rc() {
    let held = Some(Rc::new(clay()));
    fire(held);
    fire(held);
}

fn main() {
    let mut heat = 900;
    a_map();
    a_set();
    a_cell();
    a_ref_cell();
    a_path();
    a_weak();
    what_went_well();
    what_went_wrong();
    a_pair_that_can_write(&mut heat);
    maybe_something_that_can_write(&mut heat);
    a_shelf_of_some_glaze();
    a_shelf_of_a_glaze_that_was_lent(&Ash);
    a_stamp_of_what_is_moved();
    something_that_is_a_glaze();
    a_stamp_of_something_that_is_a_glaze();
    part_of_what_a_box_holds();
    what_a_box_in_a_box_holds();
    part_of_what_a_box_in_a_box_holds();
    shown_by_dbg();
    an_rc();
    an_rc_lent();
    println!("{}", an_rc_asked());
    an_rc_in_a_closure();
    an_rc_in_a_kiln(Kiln { fuel: Rc::new(clay()), heat });
    a_kiln_without_its_rc(Kiln { fuel: Rc::new(clay()), heat });
    an_rc_in_a_pair();
    maybe_an_rc();
    an_rc_on_every_turn();
}
