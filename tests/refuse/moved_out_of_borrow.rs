// What is only borrowed cannot be given away, and nor can a part of it:
// there would be nothing left for the owner. The same goes for what an Rc
// shares, for an element taken out of a vector by its index, and for a
// field of a type that has a `drop` to run on the whole. Every function
// here is refused for one of those; rustc's errors are in
// moved_out_of_borrow.expected.

use std::rc::Rc;

#[derive(Debug)]
struct Locker {
    owner: String,
    keys: Vec<u32>,
    spare: Option<String>,
}

#[derive(Debug)]
enum Shelf {
    Books(Vec<String>),
    Bare,
}

struct Sealed {
    label: String,
    weight: u32,
}

impl Drop for Sealed {
    fn drop(&mut self) {
        println!("unsealing {} ({})", self.label, self.weight);
    }
}

static LEDGER: Vec<u32> = Vec::new();

impl Locker {
    fn empty(self) -> usize {
        self.keys.len()
    }

    fn owner(&self) -> String {
        self.owner
    }

    fn give_up_keys(&mut self) -> Vec<u32> {
        self.keys
    }
}

fn a_field(locker: &Locker) -> Vec<u32> {
    locker.keys
}

fn a_field_of_a_mutable_one(locker: &mut Locker) -> String {
    locker.owner
}

fn the_whole(name: &String) -> String {
    let taken = *name;
    taken
}

fn by_a_method(locker: &Locker) -> usize {
    locker.empty()
}

fn out_of_its_option(locker: &Locker) -> String {
    locker.spare.unwrap()
}

fn what_is_shared(shared: Rc<String>) -> String {
    let inside = *shared;
    inside
}

fn a_field_of_what_is_shared(shared: Rc<Locker>) -> Vec<u32> {
    shared.keys
}

fn by_index(names: Vec<String>) -> String {
    let first = names[0];
    first
}

fn by_index_into_an_array(names: [String; 2]) -> String {
    let last = names[1];
    last
}

fn by_index_into_a_slice(names: &[String]) -> String {
    names[0]
}

fn by_index_then_a_method(names: Vec<String>) -> Vec<u8> {
    names[0].into_bytes()
}

fn out_of_a_static() -> usize {
    let ledger = LEDGER;
    ledger.len()
}

fn matched_where_it_is(shelf: &Shelf) -> usize {
    match *shelf {
        Shelf::Books(books) => books.len(),
        Shelf::Bare => 0,
    }
}

fn taken_apart_where_it_is(locker: &Locker) -> usize {
    let Locker { owner, .. } = *locker;
    owner.len()
}

fn a_field_of_something_dropped(sealed: Sealed) -> String {
    sealed.label
}

fn a_dropped_thing_taken_apart(sealed: Sealed) -> u32 {
    let Sealed { label, weight } = sealed;
    weight + label.len() as u32
}

fn in_a_loop(lockers: &Vec<Locker>) -> usize {
    let mut total = 0;
    for locker in lockers {
        let keys = locker.keys;
        total += keys.len();
    }
    total
}

// What could not be taken is there still: to look at it afterwards is no
// second mistake.

fn a_field_and_then_a_look(locker: &Locker) -> usize {
    let keys = locker.keys;
    keys.len() + locker.keys.len() + locker.owner.len()
}

fn by_index_and_then_a_look(names: Vec<String>) -> usize {
    let first = names[0];
    first.len() + names.len()
}

// A closure that would take a field of what is shared has only borrowed it.
fn a_field_of_what_is_shared_in_a_closure(shared: Rc<Locker>) -> usize {
    let take = || shared.keys;
    take().len() + shared.owner.len()
}

// A pattern cannot take the first of a row that is only lent, either.

fn the_first_of_a_slice(names: &[String]) -> usize {
    if let [first, ..] = *names {
        return first.len();
    }
    0
}

fn the_first_of_a_vector(names: Vec<String>) -> usize {
    if let [first, ..] = names[..] {
        return first.len();
    }
    0
}

// (Never called: nothing here makes one.) Nor the first of a boxed row,
// though the box owns the row: a row of no known length has no telling what
// would be left of it.
fn the_first_of_a_boxed_row(names: Box<[String]>) -> usize {
    if let [first, ..] = *names {
        return first.len();
    }
    0
}

fn main() {
    let locker = Locker { owner: String::from("Ines"), keys: vec![1], spare: None };
    println!("{:?} {}", a_field(&locker), by_a_method(&locker));
    println!("{} {}", out_of_its_option(&locker), locker.owner());
    println!("{}", taken_apart_where_it_is(&locker));
    let mut other = Locker { owner: String::from("Otto"), keys: vec![], spare: None };
    println!("{} {:?}", a_field_of_a_mutable_one(&mut other), other.give_up_keys());
    println!("{}", the_whole(&String::from("x")));
    println!("{}", what_is_shared(Rc::new(String::from("y"))));
    println!("{:?}", a_field_of_what_is_shared(Rc::new(other)));
    println!("{}", by_index(vec![String::from("z")]));
    println!("{}", by_index_into_an_array([String::from("p"), String::from("q")]));
    println!("{}", by_index_into_a_slice(&[String::from("r")]));
    println!("{:?}", by_index_then_a_method(vec![String::from("s")]));
    println!("{}", out_of_a_static());
    println!("{}", matched_where_it_is(&Shelf::Bare));
    println!("{}", a_field_of_something_dropped(Sealed { label: String::from("t"), weight: 1 }));
    println!("{}", a_dropped_thing_taken_apart(Sealed { label: String::from("u"), weight: 2 }));
    println!("{} {}", a_field_and_then_a_look(&locker), by_index_and_then_a_look(vec![String::from("v")]));
    let third = Locker { owner: String::from("Uma"), keys: vec![2], spare: None };
    println!("{}", a_field_of_what_is_shared_in_a_closure(Rc::new(third)));
    println!("{}", the_first_of_a_slice(&[String::from("w")]));
    println!("{}", the_first_of_a_vector(vec![String::from("x")]));
    println!("{}", in_a_loop(&vec![locker]));
}
