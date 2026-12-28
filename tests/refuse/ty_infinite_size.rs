// A struct or an enum that has itself for a part, with no pointer in between,
// would have no size: E0072, said where the type begins, and once for each
// ring of types. The types that Rust allows say so.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::marker::PhantomData;
use std::rc::Rc;

// itself, as a field
pub struct Spring {
    turns: u32,
    core: Spring,
}

// in one variant of an enum, of which the program makes none
#[derive(Debug)]
pub(crate) enum Train {
    Wheel(u8, Train),
    Stop,
}

// what these types of the library hold is in them
struct Jewel { under: Option<Jewel> }
struct Pallet(u8, (u8, Pallet));
struct Barrel { halves: [Barrel; 2] }
struct Fusee { wound: Result<u8, Fusee> }
struct Detent { held: Cell<Detent> }
struct Lever { arm: RefCell<Lever> }

// and so is what a struct of the program's holds, of the type it is given
struct Case<T> { inside: T, proof: u8 }
struct Bezel { case: Case<Bezel> }

// allowed: this one holds nothing of the type it is given
struct Stamp<T> { serial: u8, of: PhantomData<T> }
struct Hallmark { stamp: Stamp<Hallmark> }

// one that is made for a type
struct Fob<T> { charm: T, rest: Fob<T> }

// two that hold each other, and three in a ring: said once, at the first
struct Hand { arbor: Arbor }
struct Arbor { hand: Option<Hand> }

struct Pinion { crown: Crown }
struct Crown { stem: Stem }
struct Stem { pinion: Pinion }

// six in a ring, which is more than are named
struct Mon { next: Tue }
struct Tue { next: Wed }
struct Wed { next: Thu }
struct Thu { next: Fri }
struct Fri { next: Sat }
struct Sat { next: Mon }

// another name for the type in between
type Mainspring = Coil;
struct Coil { again: Mainspring }

// what holds one of those is not said to be one
struct Movement { spring: Spring, jewels: u8 }

// a ring is said once, and so is a type that is in two
struct Bridge { left: Bridge, right: Bridge }
struct Plate { screw: Screw, pillar: Pillar }
struct Screw { plate: Plate }
struct Pillar { plate: Plate }

// two of one name are said with their modules
mod bench {
    pub struct Vice { pub jaw: Vice }
}
mod lathe {
    pub enum Vice { Open, Shut(Vice) }
}

// allowed: each of these is behind a pointer
struct Strap { next: Option<Box<Strap>> }
struct Dial { marks: Vec<Dial> }
struct Gear { meshes: Option<Rc<Gear>>, train: RefCell<Vec<Gear>> }
struct Ledger { by_year: HashMap<u8, Ledger> }
struct Loupe<'a> { through: Option<&'a Loupe<'a>> }
struct Maker { apprentice: fn(Maker) -> Maker }

fn main() {
    // nothing is said of what a function does with its values, after that
    let count: u8 = "three";
    println!("{}", count);
}
