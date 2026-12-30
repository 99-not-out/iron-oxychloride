// `Type::default()` for the library's own types, each of which has a Default where what it
// holds has one: asked for by the bare name, by a qualified path, and with the type to come.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeSet, VecDeque};
use std::ffi::OsStr;
use std::rc::{Rc, Weak};
use std::sync::{Arc, Mutex, RwLock};

#[derive(Debug, Default, Clone, PartialEq)]
struct Lamp { lit: bool, oil: u8 }

// each field has its own Default: a Weak that points at nothing, an Rc of a new cell
#[derive(Default, Debug)]
struct Mooring {
    line: Weak<RefCell<Lamp>>,
    lamps: Vec<Rc<RefCell<Lamp>>>,
    watch: Rc<Cell<u8>>,
    spare: Option<Box<Mooring>>,
}

trait Brim { fn brim() -> Self; fn dregs() -> Self; }

impl Brim for u16 {
    fn brim() -> Self { Self::MAX }
    fn dregs() -> Self { Self::MIN + 1 }
}

fn trimmed(lamps: Vec<Lamp>) -> usize { lamps.len() }

fn blank<T: Default>() -> T { T::default() }

fn main() {
    let none: Option<Lamp> = Option::default();
    let boxed: Box<Lamp> = Box::default();
    let row: Vec<Lamp> = Vec::default();
    let text = String::default();
    println!("{:?} {:?} {:?} {:?}", none, boxed, row, text);

    let shared: Rc<Lamp> = Rc::default();
    let inner: RefCell<Vec<u8>> = RefCell::default();
    let cell: Cell<char> = Cell::default();
    println!("{:?} {:?} {:?}", shared, inner, cell.get() == '\0');

    let locked: Mutex<u8> = Mutex::default();
    let many: Arc<RwLock<Vec<Lamp>>> = Arc::default();
    many.write().unwrap().push(Lamp { lit: true, oil: 3 });
    println!("{} {:?}", *locked.lock().unwrap(), many.read().unwrap());

    let nested = <Rc<Cell<bool>>>::default();
    let queue = <VecDeque<Lamp>>::default();
    let pair = <(u8, Option<Lamp>)>::default();
    let set = <BTreeSet<u8> as Default>::default();
    println!("{:?} {:?} {:?} {:?}", nested, queue, pair, set);

    // the type comes from what is done with it afterwards
    let later = Vec::default();
    println!("{}", trimmed(later));
    let mut filled = Rc::default();
    println!("{:?}", filled);
    filled = Rc::new(Lamp { lit: true, oil: 9 });
    println!("{:?} {}", filled, Rc::strong_count(&filled));
    let cells = [RefCell::default(), RefCell::new(5u8)];
    println!("{:?}", cells);

    let mut mooring = Mooring::default();
    println!("{} {} {} {}", mooring.line.upgrade().is_none(), mooring.lamps.len(), mooring.watch.get(),
             mooring.spare.is_none());
    mooring.lamps.push(Rc::default());
    mooring.line = Rc::downgrade(&mooring.lamps[0]);
    mooring.line.upgrade().unwrap().borrow_mut().oil = 7;
    println!("{:?} {}", mooring.lamps, Rc::weak_count(&mooring.lamps[0]));
    let loose: Weak<Lamp> = Weak::default();
    let fresh = Weak::<u8>::new();
    println!("{:?} {:?}", loose.upgrade(), fresh.upgrade());

    println!("{} {}", u16::brim(), <u16 as Brim>::dregs());
    println!("{} {} {}", u8::default(), f32::default(), bool::default());

    // what is borrowed and holds nothing: text, a row, the text of a path
    let text: &str = Default::default();
    let row: &[u8] = blank();
    let held: &OsStr = Default::default();
    let also: &OsStr = blank();
    println!("{:?} {:?} {:?} {:?} {}", text, row, held, also, held.len() + also.len());
}
