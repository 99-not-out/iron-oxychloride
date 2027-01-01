//! `size_of` and `align_of` of what is more than a number: enums with things in
//! their variants, the library's own types, and generic code that asks.

use std::borrow::Cow;
use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::convert::Infallible;
use std::mem::{align_of, size_of};
use std::path::PathBuf;
use std::rc::Rc;
use std::time::Duration;

#[allow(dead_code)]
enum Cargo {
    Nothing,
    Crates(u32),
    Named(String),
    Mixed {
        tons: u8,
        marks: [u16; 3],
        sealed: bool,
    },
}

#[allow(dead_code)]
enum Tree {
    Leaf(i64),
    Fork(Box<Tree>, Box<Tree>),
}

#[allow(dead_code)]
enum Packed {
    Small(bool),
    Other,
    Another,
}

#[allow(dead_code)]
#[repr(u8)]
enum Tagged {
    A(u32),
    B,
}

#[allow(dead_code)]
#[repr(C)]
enum AsInC {
    A(u8, u64),
    B(u16),
}

#[allow(dead_code)]
struct Hold {
    load: Option<Cargo>,
    lots: Vec<Cargo>,
    seen: Cell<bool>,
}

#[allow(dead_code)]
enum Broad {
    Wide(u128),
    Pair([u64; 3]),
}

/// How many of a T there is room for in a page.
fn a_page_of<T>() -> usize {
    match size_of::<T>() {
        0 => usize::MAX,
        n => 4096 / n,
    }
}

macro_rules! sizes {
    ($($ty:ty),* $(,)?) => { $(
        println!(
            "{}: {} {}, in an Option {}, beside a byte {}",
            stringify!($ty),
            size_of::<$ty>(),
            align_of::<$ty>(),
            size_of::<Option<$ty>>(),
            size_of::<($ty, u8)>(),
        );
    )* };
}

fn main() {
    sizes!(Cargo, Tree, Packed, Tagged, AsInC, Hold, Broad);
    sizes!(
        Option<Option<bool>>,
        Option<Option<u8>>,
        Result<u32, String>,
        Result<u8, Infallible>,
        Result<(), ()>,
        Result<Option<u128>, [u64; 3]>,
    );
    sizes!(
        HashMap<String, u8>,
        BTreeMap<u8, Cargo>,
        VecDeque<Cargo>,
        Rc<Cargo>,
        Rc<str>,
        RefCell<Cargo>,
        Cow<'static, str>,
        PathBuf,
        Duration,
        *const Cargo,
    );
    println!("{} {}", a_page_of::<(Cargo, Cargo)>(), a_page_of::<()>());
    println!(
        "{} {}",
        a_page_of::<Result<Tree, Rc<Tree>>>(),
        a_page_of::<[Packed; 3]>()
    );
}
