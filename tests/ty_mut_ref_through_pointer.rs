// A `&mut` to something that points at a value does where a `&` to the value
// is wanted: it is lent as a `&`, and what it points at is what is seen. So
// does a `&` or a `&mut` to a box with such a pointer in it.

use std::cell::RefCell;
use std::rc::Rc;
use std::sync::{Arc, Mutex};

struct Gate {
    name: String,
    passed: u32,
}

fn next(count: &u32) -> u32 {
    *count + 1
}

fn shout(name: &str) -> String {
    name.to_uppercase()
}

fn total(counts: &[u32]) -> u32 {
    counts.iter().sum()
}

fn notice(gate: &Gate) -> String {
    format!("{}: {}", gate.name, gate.passed)
}

struct Turnstile {
    clicks: u32,
}

impl Turnstile {
    fn ahead_of(&self, other: &u32) -> bool {
        self.clicks > *other
    }
}

fn main() {
    // counted
    let mut counted = Rc::new(41);
    println!("{} {}", next(&counted), next(&mut counted));
    let mut shared = Arc::new(7);
    println!("{} {}", next(&shared), next(&mut shared));

    // borrowed from a RefCell, to change it or to look at it
    let cell = RefCell::new(5);
    {
        let mut held = cell.borrow_mut();
        *held += 1;
        println!("{} {}", next(&held), next(&mut held));
    }
    {
        let mut seen = cell.borrow();
        println!("{} {}", next(&seen), next(&mut seen));
    }

    // locked
    let lock = Mutex::new(9);
    {
        let mut guard = lock.lock().unwrap();
        *guard += 1;
        println!("{} {}", next(&guard), next(&mut guard));
    }

    // text, a row and a struct behind the pointer
    let mut name = Rc::new(String::from("north"));
    println!("{} {}", shout(&name), shout(&mut name));
    let mut row = Rc::new(vec![1, 2, 3]);
    println!("{} {}", total(&row), total(&mut row));
    let mut gate = Rc::new(Gate { name: String::from("east"), passed: 12 });
    println!("{} / {}", notice(&gate), notice(&mut gate));
    let gates = RefCell::new(Gate { name: String::from("west"), passed: 3 });
    {
        let mut open = gates.borrow_mut();
        open.passed += 1;
        println!("{}", notice(&mut open));
    }

    // two pointers deep, and in a box
    let mut nested = Rc::new(Rc::new(1));
    println!("{} {}", next(&nested), next(&mut nested));
    let mut boxed = Box::new(8);
    println!("{} {}", next(&boxed), next(&mut boxed));

    // a pointer that is in a box, and a box that is in a pointer
    let mut crated = Box::new(Rc::new(20));
    println!("{} {}", next(&crated), next(&mut crated));
    let wrapped = Rc::new(Box::new(30));
    println!("{}", next(&wrapped));
    let shelf = RefCell::new(Box::new(40));
    {
        let mut taken = shelf.borrow_mut();
        **taken += 1;
        println!("{} {}", next(&taken), next(&mut taken));
    }
    let mut label = Box::new(String::from("south"));
    println!("{} {}", shout(&label), shout(&mut label));
    let mut stack = Box::new(vec![4, 5, 6]);
    println!("{} {}", total(&stack), total(&mut stack));
    let mut deep = Rc::new(Box::new(String::from("up")));
    println!("{} {}", shout(&deep), shout(&mut deep));

    // where a `let` says the type, and where a method takes it
    let mut again = Rc::new(100);
    let by_name: &u32 = &mut again;
    println!("{}", by_name);
    let turnstile = Turnstile { clicks: 50 };
    let mut mark = Rc::new(49);
    println!("{} {}", turnstile.ahead_of(&mark), turnstile.ahead_of(&mut mark));

    // and what was lent so can still be changed afterwards
    let mut tally = Rc::new(1);
    println!("{}", next(&mut tally));
    *Rc::get_mut(&mut tally).unwrap() += 10;
    println!("{}", tally);
    println!("{}", next(&mut tally));
}
