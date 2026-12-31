// `{:x?}` and `{:X?}`: a value as `{:?}` has it, and every whole number in it
// to the base of sixteen.

use std::cell::Cell;
use std::collections::BTreeMap;
use std::fmt::{self, Debug, Display, Formatter};
use std::rc::Rc;

#[derive(Debug)]
struct Packet {
    bytes: Vec<u8>,
    offset: Option<i8>,
    scale: f64,
    name: &'static str,
    rest: (char, bool, ()),
}

struct Three(i32);
impl Debug for Three {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        Debug::fmt(&self.0, f)?;
        f.write_str("/")?;
        Display::fmt(&self.0, f)?;
        write!(f, "/{:?}", self.0)?;
        f.debug_list().entry(&self.0).finish()
    }
}

fn main() {
    let packet = Packet {
        bytes: vec![10, 255],
        offset: Some(-1),
        scale: 1.5,
        name: "ab",
        rest: ('a', true, ()),
    };
    println!("{packet:x?}\n{packet:X?}\n{packet:02x?}\n{packet:#x?}");
    println!(
        "{:#06X?} {:x?} {:X?} {:#x?} {:5x?}|",
        [10u8],
        171,
        171u8,
        -2i16,
        10
    );
    println!("{:x?} {:#x?} {:X?}", Three(30), Three(31), Some(Three(-1)));
    println!("{:x?} {:#X?}", 1..=20, BTreeMap::from([(17, "a")]));
    println!("{:x?}", Rc::new(Cell::new(77)));
}
