// Names that are different names in Rust and that Lisp would call by one
// name, once each is folded to Lisp's case: a field and a function, two
// types, two constants, two statics, two functions, two variants, two
// methods, two fields. Each has to stay what it is. (rustc would rather
// they were not written so, and its lints about that are turned off.)
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, dead_code)]

struct Berth {
    x: i32,
    deep: bool,
}

// `Berth.x` and `berth_x`: the commonest way for two names to meet.
fn berth_x(b: &Berth) -> i32 {
    b.x * 10
}

fn berth_deep(b: &Berth) -> &'static str {
    if b.deep { "deep water" } else { "shoal" }
}

// What Lisp is given to make a Berth with and to ask whether something is
// one are called after the struct, and so are these.
fn make_berth(x: i32) -> Berth {
    Berth { x, deep: x > 3 }
}

fn berth_p(b: &Berth) -> bool {
    b.x >= 0
}

struct HttpPilot {
    port: u16,
}

struct HTTPPilot {
    port: u16,
    spare: u16,
}

impl HttpPilot {
    fn hail(&self) -> String {
        format!("pilot on {}", self.port)
    }
}

impl HTTPPilot {
    fn hail(&self) -> String {
        format!("PILOT on {} or {}", self.port, self.spare)
    }
}

const Mb: u32 = 1 << 20;
const MB: u32 = 1_000_000;

static Tide_Low: i32 = -2;
static TideLow: i32 = 2;

fn tide_table() -> u8 {
    1
}

fn tideTable() -> u8 {
    2
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Lamp {
    Red,
    RED,
    Lit { on: bool },
    LIT { on: bool },
}

fn read_lamp(lamp: Lamp) -> &'static str {
    match lamp {
        Lamp::Red => "red",
        Lamp::RED => "RED",
        Lamp::Lit { on: true } => "lit",
        Lamp::Lit { on: false } => "unlit",
        Lamp::LIT { on } => if on { "LIT" } else { "UNLIT" },
    }
}

// A variant with a field is a type to Lisp, named after its enum and itself.
#[derive(Debug)]
enum Signal {
    Up(u8),
    Down,
}

#[derive(Debug)]
struct SignalUp(u8);

struct Winch {
    turns: u8,
}

impl Winch {
    const Slack: u8 = 5;
    const SLACK: u8 = 6;

    fn haul_in(&self) -> u8 {
        self.turns + 1
    }

    fn haulIn(&self) -> u8 {
        self.turns + 100
    }
}

trait Rig {
    fn set_sail(&self) -> u8;
    fn setSail(&self) -> u8;
}

impl Rig for Winch {
    fn set_sail(&self) -> u8 {
        self.turns * 2
    }

    fn setSail(&self) -> u8 {
        self.turns * 3
    }
}

// Two fields of one struct, and of one variant, that differ by their case.
struct Sounding {
    fathoms: u32,
    Fathoms: u32,
}

enum Fix {
    Taken { bearing: u16, Bearing: u16 },
    Lost,
}

fn read_fix(fix: &Fix) -> u16 {
    match fix {
        Fix::Taken { bearing, Bearing } => Bearing - bearing,
        Fix::Lost => 0,
    }
}

mod chart {
    pub struct Mark {
        pub depth: u32,
    }

    pub fn mark_depth(mark: &Mark) -> u32 {
        mark.depth + 1
    }

    pub const Datum: u32 = 7;
    pub const DATUM: u32 = 70;
}

fn main() {
    let berth = make_berth(4);
    println!("{} {} {} {}", berth.x, berth_x(&berth), berth.deep, berth_deep(&berth));
    println!("{} {}", berth_p(&berth), berth_p(&Berth { x: -1, deep: false }));

    let pilot = HttpPilot { port: 80 };
    let other = HTTPPilot { port: 443, spare: 8443 };
    println!("{}; {}", pilot.hail(), other.hail());

    println!("{} {} {} {}", Mb, MB, Tide_Low, TideLow);
    println!("{} {}", tide_table(), tideTable());

    for lamp in [Lamp::Red, Lamp::RED, Lamp::Lit { on: true }, Lamp::Lit { on: false }, Lamp::LIT { on: true }] {
        println!("{:?} is {}", lamp, read_lamp(lamp));
    }
    println!("{} {}", Lamp::Red == Lamp::RED, Lamp::Lit { on: true } == Lamp::LIT { on: true });

    println!("{:?} {:?} {:?}", Signal::Up(3), Signal::Down, SignalUp(4));

    let winch = Winch { turns: 2 };
    println!("{} {} {} {}", winch.haul_in(), winch.haulIn(), Winch::Slack, Winch::SLACK);
    println!("{} {}", winch.set_sail(), winch.setSail());

    let sounding = Sounding { fathoms: 3, Fathoms: 30 };
    println!("{} {}", sounding.fathoms, sounding.Fathoms);
    let fix = Fix::Taken { bearing: 90, Bearing: 270 };
    println!("{} {}", read_fix(&fix), read_fix(&Fix::Lost));

    let mark = chart::Mark { depth: 9 };
    println!("{} {} {} {}", mark.depth, chart::mark_depth(&mark), chart::Datum, chart::DATUM);
}
