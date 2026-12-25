// What a thread is given is looked into: a value is safe to send, or to
// share, when everything that it is made of is.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::mpsc;
use std::sync::{Arc, Mutex, RwLock};
use std::thread::{self, JoinHandle};

struct Basket {
    apples: Rc<Vec<u8>>,
    row: u8,
}

enum Graft {
    Scion(Rc<String>),
    Bare,
}

struct Slate {
    sold: Cell<u32>,
}

struct Cart {
    load: Vec<String>,
    wheels: u8,
}

enum Road {
    Lane(String),
    Field,
}

fn weigh(basket: Basket) -> usize {
    basket.apples.len() + basket.row as usize
}

fn name_of(graft: Graft) -> String {
    match graft {
        Graft::Scion(name) => name.to_string(),
        Graft::Bare => String::from("bare"),
    }
}

fn haul(cart: Cart, by: Road) -> String {
    let way = match by {
        Road::Lane(name) => name,
        Road::Field => String::from("the field"),
    };
    format!("{} sacks on {} wheels by {way}", cart.load.len(), cart.wheels)
}

fn a_struct_goes_whole() {
    let picked = Basket { apples: Rc::new(vec![1, 2]), row: 3 };
    thread::spawn(move || println!("{}", weigh(picked))).join().unwrap();
}

fn an_enum_goes_whole() {
    let graft = Graft::Scion(Rc::new(String::from("russet")));
    let stock = Graft::Bare;
    thread::spawn(move || println!("{} on {}", name_of(graft), name_of(stock)));
}

fn in_a_result() {
    let pressed: Result<Rc<u8>, String> = Ok(Rc::new(1));
    thread::spawn(move || println!("{}", pressed.is_ok()));
}

fn in_a_tuple() {
    let pair = (Rc::new(1u16), 2u8);
    thread::spawn(move || drop(pair));
}

fn in_a_box_and_an_array() {
    let boxed = Box::new(Rc::new(1u32));
    let row = [Rc::new(1i8), Rc::new(2i8)];
    thread::spawn(move || println!("{boxed} {}", row.len()));
}

fn in_a_slice() {
    let trees = vec![Rc::new(1i32)];
    let some: &[Rc<i32>] = &trees;
    thread::scope(|s| {
        s.spawn(move || println!("{}", some.len()));
    });
}

fn in_a_refcell() {
    let vat = RefCell::new(Rc::new(1u8));
    thread::spawn(move || println!("{}", vat.borrow()));
}

fn in_a_mutex() {
    let vat = Mutex::new(Rc::new(1i64));
    thread::spawn(move || println!("{}", vat.lock().unwrap()));
}

fn in_an_rwlock() {
    let vat = RwLock::new(Rc::new(1usize));
    thread::spawn(move || println!("{}", vat.read().unwrap()));
}

fn an_rwlock_of_a_cell_is_shared() {
    let gauge = RwLock::new(Cell::new(1i16));
    thread::scope(|s| {
        s.spawn(|| gauge.read().unwrap().set(2));
    });
}

fn a_receiver_of_rcs() {
    let (tx, rx) = mpsc::channel::<Rc<u8>>();
    thread::spawn(move || println!("{}", rx.try_recv().is_ok()));
    drop(tx);
}

fn a_guard_of_a_cell_is_shared() {
    let tap = Mutex::new(Cell::new(1u64));
    let open = tap.lock().unwrap();
    thread::scope(|s| {
        s.spawn(|| open.set(2));
    });
}

fn in_a_map() {
    let mut labels = HashMap::new();
    labels.insert("pippin", Rc::new(4u8));
    thread::spawn(move || println!("{}", labels.len()));
}

fn an_arc_of_a_struct_with_a_cell() {
    let slate = Arc::new(Slate { sold: Cell::new(0) });
    let other = Arc::clone(&slate);
    thread::spawn(move || other.sold.set(1));
    println!("{}", slate.sold.get());
}

// These are all as Rust wants them.

fn a_cell_is_lent_to_be_written_to() {
    let mut sold = Cell::new(1u8);
    let till = &mut sold;
    thread::scope(|s| {
        s.spawn(move || till.set(2));
    });
    println!("{}", sold.get());
}

fn a_handle_is_shared() {
    let press: JoinHandle<Cell<u16>> = thread::spawn(|| Cell::new(5));
    thread::scope(|s| {
        s.spawn(|| println!("{}", press.thread().name().is_none()));
    });
    println!("{}", press.join().unwrap().get());
}

fn a_guard_is_shared() {
    let vat = Mutex::new(40u32);
    let open = vat.lock().unwrap();
    thread::scope(|s| {
        s.spawn(|| println!("{}", *open + 2));
    });
}

fn sound_in_all_its_parts() {
    let cart = Cart { load: vec![String::from("windfalls")], wheels: 2 };
    let toll: Result<u8, String> = Ok(2);
    let lane = Road::Lane(String::from("the low lane"));
    let carter = thread::spawn(move || (haul(cart, lane), toll));
    println!("{:?} {}", carter.join().unwrap(), haul(Cart { load: Vec::new(), wheels: 4 }, Road::Field));
}

fn main() {
    a_struct_goes_whole();
    an_enum_goes_whole();
    in_a_result();
    in_a_tuple();
    in_a_box_and_an_array();
    in_a_slice();
    in_a_refcell();
    in_a_mutex();
    in_an_rwlock();
    an_rwlock_of_a_cell_is_shared();
    a_receiver_of_rcs();
    a_guard_of_a_cell_is_shared();
    in_a_map();
    an_arc_of_a_struct_with_a_cell();
    a_cell_is_lent_to_be_written_to();
    a_handle_is_shared();
    a_guard_is_shared();
    sound_in_all_its_parts();
}
