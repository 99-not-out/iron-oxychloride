// What is given to a thread has to be safe to give it: `Send`, to be moved
// there, and `Sync`, to be borrowed from there.

use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread;

struct Hive {
    queen: Rc<String>,
    combs: u32,
}

// A static is every thread's to borrow: so it has to be safe to share.
static SMOKER: RefCell<Vec<u8>> = RefCell::new(Vec::new());
static STUNG: Cell<u32> = Cell::new(0);
static OLD_QUEEN: Option<Rc<Hive>> = None;
static LOCKED_UP: Mutex<Option<Rc<u8>>> = Mutex::new(None);
// (These are as Rust wants them: one that only `unsafe` code can touch, one
// behind a lock, and a constant, which is nobody's to share.)
static mut SPARE: Cell<u32> = Cell::new(0);
static COMBS: Mutex<Vec<Cell<u8>>> = Mutex::new(Vec::new());
const WAX: Cell<u8> = Cell::new(1);

fn an_rc_is_moved() {
    let swarm = Rc::new(40);
    let keeper = thread::spawn(move || println!("{swarm} bees"));
    keeper.join().unwrap();
}

fn an_rc_of_a_mutex() {
    let honey = Rc::new(Mutex::new(0));
    let mut bees = Vec::new();
    for _ in 0..3 {
        let honey = Rc::clone(&honey);
        bees.push(thread::spawn(move || {
            *honey.lock().unwrap() += 1;
        }));
    }
    for bee in bees {
        bee.join().unwrap();
    }
}

fn two_of_them() {
    let hive = Rc::new(1u8);
    let field = Rc::new(String::from("clover"));
    thread::spawn(move || println!("{hive} {field}")).join().unwrap();
}

fn an_arc_does_not_make_it_safe() {
    let cell = Arc::new(RefCell::new(1));
    let other = Arc::clone(&cell);
    thread::spawn(move || *other.borrow_mut() += 1).join().unwrap();
    println!("{}", cell.borrow());
}

fn an_arc_of_an_rc() {
    let both = Arc::new(Rc::new(1i64));
    thread::spawn(move || println!("{both}")).join().unwrap();
}

fn a_refcell_is_borrowed() {
    let smoke = RefCell::new(0);
    thread::scope(|s| {
        s.spawn(|| *smoke.borrow_mut() += 1);
    });
}

fn a_cell_is_borrowed() {
    let stings = Cell::new(0u32);
    thread::scope(|s| {
        s.spawn(|| stings.set(1));
    });
}

fn a_reference_to_one_is_moved() {
    let smoke = RefCell::new(0u8);
    let puff = &smoke;
    thread::scope(|s| {
        s.spawn(move || *puff.borrow_mut() += 1);
    });
}

fn a_guard_is_moved() {
    let jar = Mutex::new(3);
    let open = jar.lock().unwrap();
    thread::scope(|s| {
        s.spawn(move || println!("{}", *open));
    });
}

fn a_borrow_of_a_refcell_is_moved() {
    let comb = RefCell::new(6u16);
    let lent = comb.borrow();
    thread::scope(|s| {
        s.spawn(move || println!("{}", *lent));
    });
}

fn a_weak_is_moved() {
    let queen = Rc::new(1u64);
    let follower = Rc::downgrade(&queen);
    thread::spawn(move || println!("{}", follower.upgrade().is_some())).join().unwrap();
}

fn a_receiver_is_shared() {
    let (tx, rx) = mpsc::channel::<i32>();
    thread::scope(|s| {
        s.spawn(|| println!("{:?}", rx.try_recv()));
    });
    drop(tx);
}

fn a_sender_of_rcs() {
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || tx.send(Rc::new(1u8)).unwrap()).join().unwrap();
    println!("{}", rx.recv().unwrap());
}

fn in_a_struct() {
    let hive = Hive { queen: Rc::new(String::from("Mab")), combs: 8 };
    thread::spawn(move || println!("{} {}", hive.queen, hive.combs)).join().unwrap();
}

fn changed_from_a_thread() {
    let mut swarm = Rc::new(1usize);
    thread::scope(|s| {
        s.spawn(|| swarm = Rc::new(2));
    });
    println!("{swarm}");
}

fn in_a_vec_and_an_option() {
    let frames = vec![Rc::new(1i8)];
    let spare = Some(Rc::new('x'));
    thread::spawn(move || println!("{} {:?}", frames.len(), spare)).join().unwrap();
}

fn by_a_builder() {
    let swarm = Rc::new(40u32);
    let spawned = thread::Builder::new().spawn(move || println!("{swarm}"));
    spawned.unwrap().join().unwrap();
}

fn it_hands_back_an_rc() {
    let maker = thread::spawn(|| Rc::new(String::from("wax")));
    drop(maker);
}

fn in_a_scope_it_does() {
    thread::scope(|s| {
        s.spawn(|| Rc::new(String::from("comb")));
    });
}

fn by_a_builder_it_does() {
    let maker = thread::Builder::new().spawn(|| Some(Rc::new('w')));
    drop(maker);
}

// (rustc has not settled what kind of number it is, when it says so.)
fn it_hands_back_one_of_a_number() {
    let maker = thread::spawn(|| Rc::new(3));
    drop(maker);
    let other = thread::spawn(|| (Rc::new(1.5), 2u8));
    drop(other);
}

// Of what a thread hands back rustc speaks first, and then of nothing else
// in the function.
fn it_takes_one_and_hands_one_back() {
    let seed = Rc::new(1u8);
    let grower = thread::spawn(move || Rc::new(u32::from(*seed)));
    drop(grower);
    let other = Rc::new(2u16);
    thread::spawn(move || println!("{other}"));
}

// The same thing is said once in a function.
fn the_same_twice() {
    let one = Rc::new(1i16);
    let two = Rc::new(2i16);
    thread::spawn(move || println!("{one}"));
    thread::spawn(move || println!("{two}"));
    let smoke = RefCell::new(0i64);
    thread::scope(|s| {
        s.spawn(|| println!("{:?}", smoke));
        s.spawn(|| println!("{:?}", smoke));
    });
}

// Where the types of a function are wrong, rustc does not go on to its
// moves and its borrows: nothing is said of the two mistakes before the last.
fn nothing_more_is_said() {
    let swarm = Rc::new(3u64);
    let mut cells = vec![1];
    let first = &cells[0];
    cells.push(2);
    println!("{first}");
    let label = String::from("hive");
    let moved = label;
    println!("{label} {moved}");
    thread::spawn(move || println!("{swarm}"));
}

// A closure that waits in a variable is looked at where it is handed over.
fn a_closure_in_a_variable() {
    let drones = Rc::new(12u32);
    let count = move || println!("{drones}");
    let counter = thread::spawn(count);
    counter.join().unwrap();
    let wax = RefCell::new(0i16);
    let melt = || *wax.borrow_mut() += 1;
    thread::scope(|s| {
        s.spawn(melt);
    });
}

// These are all as Rust wants them.

fn an_arc_of_a_mutex() {
    let honey = Arc::new(Mutex::new(vec![1u8]));
    let other = Arc::clone(&honey);
    thread::spawn(move || other.lock().unwrap().push(2)).join().unwrap();
    println!("{:?}", honey.lock().unwrap());
}

fn only_the_part_that_is_safe() {
    let hive = Hive { queen: Rc::new(String::from("Mab")), combs: 8 };
    thread::spawn(move || println!("{}", hive.combs)).join().unwrap();
    println!("{}", hive.queen);
}

fn a_cell_is_moved() {
    let stings = Cell::new(0u32);
    let smoke = RefCell::new(vec![1]);
    thread::spawn(move || {
        stings.set(1);
        smoke.borrow_mut().push(2);
    })
    .join()
    .unwrap();
}

fn a_refcell_in_a_mutex() {
    let jar = Arc::new(Mutex::new(RefCell::new(1)));
    let other = Arc::clone(&jar);
    thread::spawn(move || *other.lock().unwrap().borrow_mut() += 1).join().unwrap();
    println!("{:?}", jar);
}

fn an_rc_made_there() {
    let sum = thread::spawn(|| {
        let own = Rc::new(20);
        let twin = Rc::clone(&own);
        *own + *twin
    });
    println!("{}", sum.join().unwrap());
}

fn main() {
    an_rc_is_moved();
    an_rc_of_a_mutex();
    two_of_them();
    an_arc_does_not_make_it_safe();
    an_arc_of_an_rc();
    a_refcell_is_borrowed();
    a_cell_is_borrowed();
    a_reference_to_one_is_moved();
    a_guard_is_moved();
    a_borrow_of_a_refcell_is_moved();
    a_weak_is_moved();
    a_receiver_is_shared();
    a_sender_of_rcs();
    in_a_struct();
    changed_from_a_thread();
    in_a_vec_and_an_option();
    by_a_builder();
    it_hands_back_an_rc();
    in_a_scope_it_does();
    by_a_builder_it_does();
    it_hands_back_one_of_a_number();
    it_takes_one_and_hands_one_back();
    the_same_twice();
    nothing_more_is_said();
    a_closure_in_a_variable();
    COMBS.lock().unwrap().push(WAX);
    println!("{}", SMOKER.borrow().len() + STUNG.get() as usize + OLD_QUEEN.is_some() as usize);
    println!("{}", LOCKED_UP.lock().unwrap().is_none());
    an_arc_of_a_mutex();
    only_the_part_that_is_safe();
    a_cell_is_moved();
    a_refcell_in_a_mutex();
    an_rc_made_there();
}
