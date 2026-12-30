// A `#[derive]` names traits that can be derived: nine of the library's.
// Anything else is no derive macro, and rustc says so at the name. It says
// what is wrong with a path, too, and with the Default of an enum that marks
// no variant, or more than one; and a derive stands on a struct or an enum.

use std::fmt;

#[derive(Display)]
struct Awl;

#[derive(Debug, Iterator, Clone)]
struct Burr;

#[derive(Clone, Add, Sub)]
struct Chisel(u8);

#[derive(Send)]
struct Dowel;

#[derive(debug)]
struct Edge;

#[derive(std::fmt::Display)]
struct Froe;

#[derive(crate::Carved)]
struct Gimlet;

#[derive(serde::Serialize)]
struct Hasp;

#[cfg_attr(all(), derive(Debug, Shown))]
struct Iron;

#[derive(Default)]
enum Jig {
    Open,
    Shut,
}

#[derive(Default)]
enum Knob {
    #[default]
    Open,
    #[default]
    Shut,
}

#[derive(Default)]
enum Lathe {
    Open,
    #[default]
    Shut(u8),
}

mod bench {
    pub struct Vice;

    #[derive(super::Clamp)]
    pub struct Mallet;

    #[derive(self::Clamp)]
    pub struct Nippers;
}

#[derive(bench::Clamp)]
struct Ogee;

#[derive(bench::Vice, Vice)]
struct Pincers;

#[derive(std::Debug)]
struct Punch;

#[derive(Clone)]
fn made() {}

#[derive(Debug)]
trait Named {}

#[derive(Clone)]
impl Awl {}

#[derive(Clone)]
type Short = u8;

// these are derived all right
#[derive(std::cmp::PartialEq, core::cmp::Eq, ::std::hash::Hash, std::fmt::Debug)]
struct Plane;

#[derive(std::clone::Clone, std::marker::Copy, core::cmp::PartialOrd, std::cmp::Ord)]
#[derive(PartialEq, Eq, std::default::Default, core::hash::Hash)]
struct Reamer(u8);

#[derive(std::prelude::v1::Debug, core::prelude::rust_2021::Clone)]
#[derive(std::prelude::rust_2015::PartialEq, std::prelude::rust_2018::Eq)]
#[derive(std::prelude::rust_2024::Default)]
struct Scribe;

#[derive()]
struct Quoin;

#[derive(Clone, Copy,)]
struct Rasp;

#[derive(Default, Debug)]
enum Saw {
    Still,
    #[default]
    Turning,
}

impl fmt::Display for Quoin {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "quoin")
    }
}

fn main() {
    let plane = Plane;
    println!("{:?} {} {:?} {}", plane, plane == Plane, Saw::default(), Quoin);
    let rasp = Rasp;
    let _both = (rasp, rasp.clone());
    let reamer = Reamer::default();
    println!("{} {:?}", reamer < Reamer(2), Scribe::default().clone());
    made();
}
