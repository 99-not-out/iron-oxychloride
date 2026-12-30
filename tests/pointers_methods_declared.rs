// Each function that Box, Rc, Arc, their Weak halves, RefCell and Cell have of
// their own, called as a method, by the path of the type, and as a value.

use std::cell::{Cell, Ref, RefCell, RefMut};
use std::rc::{self, Rc};
use std::sync::{self, Arc};

#[derive(Debug, Clone, PartialEq)]
struct Buoy {
    name: String,
    depth: u32,
}

fn buoy(name: &str, depth: u32) -> Buoy {
    Buoy { name: name.to_string(), depth }
}

fn boxes() {
    let mut one = Box::new(buoy("Nab", 14));
    one.depth += 1;
    println!("{} {:?}", one.depth, one);
    let two = one.clone();
    println!("{}", two == one);
    let by_type: Box<u64> = Box::<u64>::new(7);
    println!("{}", *by_type + 1);
    let many: Vec<Box<i32>> = vec![3, 1, 2].into_iter().map(Box::new).collect();
    println!("{:?}", many);
    let row: Box<[i32]> = Box::from(vec![4, 5]);
    println!("{} {:?}", row.len(), row.to_vec());
}

fn counted() {
    let first = Rc::new(buoy("Owers", 20));
    let second = Rc::clone(&first);
    let third = second.clone();
    println!("{} {}", Rc::strong_count(&first), Rc::weak_count(&first));
    println!("{} {}", Rc::ptr_eq(&first, &third), Rc::ptr_eq(&first, &Rc::new(buoy("Owers", 20))));
    drop(second);
    println!("{}", Rc::strong_count(&first));
    println!("{:?}", Rc::try_unwrap(first).map_err(|rc| Rc::strong_count(&rc)));
    println!("{:?}", Rc::try_unwrap(third).map_err(|rc| Rc::strong_count(&rc)));
    let mut own = Rc::new(5u8);
    if let Some(n) = Rc::get_mut(&mut own) {
        *n += 1;
    }
    let shared = Rc::clone(&own);
    println!("{:?} {:?}", Rc::get_mut(&mut own), shared);
    *Rc::make_mut(&mut own) += 10;
    println!("{} {}", own, shared);
    println!("{:?} {:?}", Rc::into_inner(own), Rc::into_inner(shared.clone()));
    println!("{}", Rc::unwrap_or_clone(shared));
    let mut names = Rc::new(vec!["a".to_string()]);
    let before = names.clone();
    Rc::make_mut(&mut names).push("b".to_string());
    Rc::get_mut(&mut names).unwrap().push("c".to_string());
    println!("{:?} {:?}", names, before);
    let many: Vec<Rc<u8>> = [1u8, 2].into_iter().map(Rc::new).collect();
    println!("{:?} {:?}", many, many.iter().map(Rc::strong_count).collect::<Vec<_>>());
}

fn across() {
    let first = Arc::new(String::from("Dover"));
    let second = Arc::clone(&first);
    println!("{} {}", Arc::strong_count(&first), Arc::weak_count(&first));
    let weak = Arc::downgrade(&first);
    println!("{} {}", Arc::weak_count(&first), Arc::ptr_eq(&first, &second));
    drop(first);
    println!("{:?}", weak.upgrade().map(|s| s.len()));
    println!("{:?}", Arc::try_unwrap(second));
    println!("{:?} {}", weak.upgrade(), weak.strong_count());
    let mut n = Arc::new(3i64);
    *Arc::make_mut(&mut n) *= 2;
    println!("{:?}", Arc::get_mut(&mut n));
    println!("{}", Arc::unwrap_or_clone(n));
    println!("{:?}", Arc::into_inner(Arc::new(1.5)));
    let none: sync::Weak<u8> = sync::Weak::new();
    println!("{:?} {}", none.upgrade(), none.ptr_eq(&none.clone()));
}

fn weakly() {
    let whole = Rc::new(RefCell::new(vec![1, 2]));
    let half = Rc::downgrade(&whole);
    let again = half.clone();
    println!("{} {}", half.strong_count(), half.weak_count());
    println!("{} {}", half.ptr_eq(&again), rc::Weak::ptr_eq(&half, &Rc::downgrade(&Rc::new(RefCell::new(vec![])))));
    if let Some(got) = half.upgrade() {
        got.borrow_mut().push(3);
    }
    println!("{:?}", whole);
    let from_nothing: rc::Weak<u32> = rc::Weak::new();
    println!("{:?} {}", from_nothing.upgrade(), from_nothing.strong_count());
    drop(whole);
    println!("{:?} {:?}", half.upgrade().is_none(), rc::Weak::upgrade(&again).is_none());
    let halves = [half, again];
    println!("{:?}", halves.iter().map(rc::Weak::strong_count).collect::<Vec<_>>());
}

fn total(cells: &RefCell<Vec<u32>>) -> u32 {
    let held: Ref<Vec<u32>> = cells.borrow();
    held.iter().sum()
}

fn cells() {
    let log = RefCell::new(vec![4u32, 5]);
    println!("{}", total(&log));
    {
        let mut held: RefMut<Vec<u32>> = log.borrow_mut();
        held.push(6);
        println!("{} {}", log.try_borrow().is_err(), log.try_borrow_mut().is_err());
    }
    println!("{:?}", log.try_borrow().map(|held| held.len()));
    println!("{:?}", log.replace(vec![7]));
    let other = RefCell::new(vec![8, 9]);
    log.swap(&other);
    println!("{:?} {:?}", log, other);
    println!("{:?} {:?}", other.take(), other);
    let mut log = log;
    log.get_mut().push(1);
    println!("{:?}", log.into_inner());

    let count = Cell::new(3);
    count.set(count.get() + 1);
    println!("{} {}", count.replace(9), count.get());
    let second = Cell::new(1);
    count.swap(&second);
    println!("{} {} {}", count.get(), second.take(), second.get());
    let mut count = count;
    *count.get_mut() += 1;
    println!("{}", count.into_inner());
    let text = Cell::new(String::from("ebb"));
    text.set(text.take() + " tide");
    println!("{}", text.into_inner());
    let many: Vec<Cell<u8>> = vec![1, 2].into_iter().map(Cell::new).collect();
    println!("{}", many.iter().map(Cell::get).sum::<u8>());
}

fn main() {
    boxes();
    counted();
    across();
    weakly();
    cells();
}
