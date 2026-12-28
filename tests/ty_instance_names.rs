// What is made from a generic function, a generic struct or an impl is named
// after the types that it is made for. Two different types never share such
// a name: each call here reaches what was written for its own type.

use std::collections::HashMap;
use std::rc::Rc;

mod kiln {
    #[derive(Clone, Copy, Debug)]
    pub enum Batch {
        Bisque,
        Glaze,
    }
}

mod loom {
    #[derive(Clone, Copy, Debug)]
    pub enum Batch {
        Warp,
        Weft,
    }
}

trait Stamp {
    const INK: &'static str;
    fn stamp(&self) -> String;
    fn bench() -> &'static str;
}

// Two modules each have a `Batch`, and each is kept in an `Rc`.

impl Stamp for Rc<kiln::Batch> {
    const INK: &'static str = "iron oxide";
    fn stamp(&self) -> String {
        match **self {
            kiln::Batch::Bisque => "fired once".to_string(),
            kiln::Batch::Glaze => "fired twice".to_string(),
        }
    }
    fn bench() -> &'static str {
        "by the kiln"
    }
}

impl Stamp for Rc<loom::Batch> {
    const INK: &'static str = "indigo";
    fn stamp(&self) -> String {
        match **self {
            loom::Batch::Warp => "lengthwise".to_string(),
            loom::Batch::Weft => "crosswise".to_string(),
        }
    }
    fn bench() -> &'static str {
        "by the loom"
    }
}

fn label<T: Stamp>(piece: T) -> String {
    format!("{} in {}, {}", piece.stamp(), T::INK, T::bench())
}

// A generic struct, made for each.

struct Shelf<T> {
    held: Vec<T>,
}

impl<T: Stamp> Shelf<T> {
    fn new() -> Shelf<T> {
        Shelf { held: Vec::new() }
    }

    fn put(&mut self, piece: T) {
        self.held.push(piece);
    }

    fn read(&self) -> String {
        let stamps: Vec<String> = self.held.iter().map(|piece| piece.stamp()).collect();
        format!("{} [{}]", T::bench(), stamps.join(", "))
    }
}

// A map of each.

trait Ledger {
    fn finished(&self) -> usize;
}

impl Ledger for HashMap<u32, kiln::Batch> {
    fn finished(&self) -> usize {
        self.values().filter(|batch| matches!(batch, kiln::Batch::Glaze)).count()
    }
}

impl Ledger for HashMap<u32, loom::Batch> {
    fn finished(&self) -> usize {
        self.values().filter(|batch| matches!(batch, loom::Batch::Weft)).count() * 100
    }
}

fn report<L: Ledger>(ledger: &L) -> String {
    format!("{} finished", ledger.finished())
}

// A shared reference is not a `&mut`.

fn hand_over<T>(piece: T) -> T {
    piece
}

// The workshop's own `Option` and `Result` are not the library's.

#[derive(Debug)]
enum Option<T> {
    Stocked(T),
    SoldOut,
}

#[derive(Debug)]
enum Result<T, E> {
    Kept(T),
    Seconds(E),
}

trait Counter {
    const SIGN: &'static str;
    fn across(&self) -> String;
}

impl Counter for Option<u8> {
    const SIGN: &'static str = "the workshop's";
    fn across(&self) -> String {
        match self {
            Option::Stocked(count) => format!("{} in stock", count),
            Option::SoldOut => "sold out".to_string(),
        }
    }
}

impl Counter for std::option::Option<u8> {
    const SIGN: &'static str = "the library's";
    fn across(&self) -> String {
        match self {
            Some(count) => format!("some {}", count),
            None => "none".to_string(),
        }
    }
}

impl Counter for Result<u8, char> {
    const SIGN: &'static str = "the workshop's";
    fn across(&self) -> String {
        match self {
            Result::Kept(count) => format!("{} kept", count),
            Result::Seconds(grade) => format!("seconds, grade {}", grade),
        }
    }
}

impl Counter for std::result::Result<u8, char> {
    const SIGN: &'static str = "the library's";
    fn across(&self) -> String {
        match self {
            Ok(count) => format!("ok {}", count),
            Err(grade) => format!("err {}", grade),
        }
    }
}

fn sold<T: Counter>(what: &T) -> String {
    format!("{}: {}", T::SIGN, what.across())
}

// A struct may be called what a type of the language is called in Lisp.

struct Unit;

struct U8 {
    glazed: u8,
}

impl Counter for Unit {
    const SIGN: &'static str = "a struct";
    fn across(&self) -> String {
        "one unit".to_string()
    }
}

impl Counter for () {
    const SIGN: &'static str = "nothing";
    fn across(&self) -> String {
        "no unit".to_string()
    }
}

impl Counter for U8 {
    const SIGN: &'static str = "a struct";
    fn across(&self) -> String {
        format!("{} glazed", self.glazed)
    }
}

impl Counter for u8 {
    const SIGN: &'static str = "a number";
    fn across(&self) -> String {
        format!("{} plain", self)
    }
}

// Two names that differ in how they are written, and two functions that each
// have a struct of their own by one name.

struct Overglaze;
struct OverGlaze;

impl Stamp for Rc<Overglaze> {
    const INK: &'static str = "gold";
    fn stamp(&self) -> String {
        "one word".to_string()
    }
    fn bench() -> &'static str {
        "at the back"
    }
}

impl Stamp for Rc<OverGlaze> {
    const INK: &'static str = "silver";
    fn stamp(&self) -> String {
        "two words".to_string()
    }
    fn bench() -> &'static str {
        "at the front"
    }
}

trait Sieve {
    fn sieve(&self) -> String;
}

fn thrown() -> String {
    struct Slip {
        wet: bool,
    }
    impl Sieve for Rc<Slip> {
        fn sieve(&self) -> String {
            format!("wet: {}", self.wet)
        }
    }
    Rc::new(Slip { wet: true }).sieve()
}

fn poured() -> String {
    struct Slip {
        litres: u32,
    }
    impl Sieve for Rc<Slip> {
        fn sieve(&self) -> String {
            format!("{} litres", self.litres)
        }
    }
    Rc::new(Slip { litres: 3 }).sieve()
}

fn main() {
    let glaze = Rc::new(kiln::Batch::Glaze);
    let warp = Rc::new(loom::Batch::Warp);
    println!("{} / {}", glaze.stamp(), warp.stamp());
    println!("{} / {}", <Rc<kiln::Batch> as Stamp>::INK, <Rc<loom::Batch> as Stamp>::INK);
    println!("{} / {}", <Rc<kiln::Batch> as Stamp>::bench(), <Rc<loom::Batch> as Stamp>::bench());
    println!("{}", label(Rc::new(kiln::Batch::Bisque)));
    println!("{}", label(Rc::new(loom::Batch::Weft)));
    println!("{}", label(glaze.clone()));

    let mut fired: Shelf<Rc<kiln::Batch>> = Shelf::new();
    fired.put(glaze);
    fired.put(Rc::new(kiln::Batch::Bisque));
    let mut woven: Shelf<Rc<loom::Batch>> = Shelf::new();
    woven.put(warp);
    println!("{}", fired.read());
    println!("{}", woven.read());

    let pots: HashMap<u32, kiln::Batch> =
        HashMap::from([(1, kiln::Batch::Glaze), (2, kiln::Batch::Bisque), (3, kiln::Batch::Glaze)]);
    let cloth: HashMap<u32, loom::Batch> = HashMap::from([(1, loom::Batch::Weft), (2, loom::Batch::Warp)]);
    println!("{} / {}", pots.finished(), cloth.finished());
    println!("{} / {}", report(&pots), report(&cloth));

    let mut bowl = 40;
    println!("{}", hand_over(&bowl));
    *hand_over(&mut bowl) += 2;
    println!("{}", hand_over(&bowl));

    let ours: Option<u8> = Option::Stocked(12);
    let gone: Option<u8> = Option::SoldOut;
    let theirs: std::option::Option<u8> = Some(12);
    println!("{} / {} / {}", sold(&ours), sold(&gone), sold(&theirs));
    println!("{:?} {:?} {:?}", ours, gone, theirs);
    let kept: Result<u8, char> = Result::Kept(3);
    let seconds: Result<u8, char> = Result::Seconds('b');
    let fine: std::result::Result<u8, char> = Ok(3);
    let flawed: std::result::Result<u8, char> = Err('b');
    println!("{} / {} / {} / {}", sold(&kept), sold(&seconds), sold(&fine), sold(&flawed));
    println!("{:?} {:?} {:?} {:?}", kept, seconds, fine, flawed);

    println!("{} / {}", sold(&Unit), sold(&()));
    println!("{} / {}", sold(&U8 { glazed: 5 }), sold(&5u8));
    println!("{} / {}", <Unit as Counter>::SIGN, <() as Counter>::SIGN);

    println!("{} / {}", label(Rc::new(Overglaze)), label(Rc::new(OverGlaze)));
    println!("{}", thrown());
    println!("{}", poured());
}
