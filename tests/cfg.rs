// Conditional compilation: #[cfg(...)] on items, statements, blocks, fields, variants
// and match arms, #[cfg_attr(...)], and cfg!(...).
//
// What this prints is the same on every Unix machine: the conditions are ones that hold
// everywhere, hold nowhere, or hold for exactly one name in a list.

// --- items: the definition whose condition holds is the one there is, whichever comes first

#[cfg(any(unix, windows))]
fn first_of_two() -> &'static str { "kept" }

#[cfg(not(any(unix, windows)))]
fn first_of_two() -> &'static str { no_such_function("dropped") }

#[cfg(all(unix, windows))]
fn second_of_two() -> &'static str { no_such_function("dropped") }

#[cfg(not(all(unix, windows)))]
fn second_of_two() -> &'static str { "kept" }

// what is left out only has to be Rust's grammar, not something this compiler can build
#[cfg(all(unix, windows))]
mod never_built {
    pub union Either { whole: u32, parts: [u8; 4] }
    extern "C" { fn missing(x: i32) -> i32; }
    pub fn odd() -> u8 { unsafe { std::arch::asm!("nop", out("x0") _, options(nomem)); } 0 }
}

#[cfg(all(unix, windows))]
const DEPTH: u32 = { no_such_const * 2 };

#[cfg(not(all(unix, windows)))]
const DEPTH: u32 = 40;

// --- methods

struct Gauge { level: u8 }

impl Gauge {
    #[cfg(not(any(unix, windows)))]
    fn read(&self) -> u8 { self.no_such_field }

    #[cfg(any(unix, windows))]
    fn read(&self) -> u8 { self.level }
}

trait Named {
    #[cfg(any(unix, windows))]
    fn name(&self) -> String;

    #[cfg(all(unix, windows))]
    fn never(&self) -> NoSuchType;
}

impl Named for Gauge {
    fn name(&self) -> String { format!("gauge at {}", self.level) }
}

// --- fields, variants and the arms that match them

#[derive(Debug)]
struct Probe {
    depth: u32,
    #[cfg(all(unix, windows))]
    never: NoSuchType,
    #[cfg(any(unix, windows))]
    armed: bool,
}

#[derive(Debug)]
enum Mode {
    Quiet,
    #[cfg(all(unix, windows))]
    Impossible(NoSuchType),
    Loud(u8),
}

fn volume(mode: &Mode) -> u8 {
    match mode {
        Mode::Quiet => 0,
        #[cfg(all(unix, windows))]
        Mode::Impossible(_) => no_such_function(),
        #[cfg(not(all(unix, windows)))]
        Mode::Loud(n) => *n,
    }
}

// --- cfg_attr: the attribute is there when the condition holds, and only then

#[cfg_attr(any(unix, windows), derive(Debug, Clone, Default))]
#[cfg_attr(all(unix, windows), derive(NoSuchDerive))]
struct Reading(u16);

// each variant is marked the default one, under conditions of which one holds
#[derive(Debug, Default)]
enum Tide {
    #[cfg_attr(all(unix, windows), default)]
    Ebb,
    #[cfg_attr(any(unix, windows), default)]
    Flood,
    #[cfg_attr(not(any(unix, windows)), default)]
    Slack,
}

fn how_many(flags: &[bool]) -> usize {
    flags.iter().filter(|f| **f).count()
}

fn main() {
    println!("{} {}", first_of_two(), second_of_two());
    println!("{}", DEPTH);
    let gauge = Gauge { level: 7 };
    println!("{} / {}", gauge.read(), gauge.name());
    let probe = Probe {
        depth: 3,
        #[cfg(all(unix, windows))]
        never: no_such_value,
        #[cfg(any(unix, windows))]
        armed: true,
    };
    println!("{:?}", probe);
    println!("{} {} {:?}", volume(&Mode::Quiet), volume(&Mode::Loud(9)), Mode::Loud(2));
    println!("{:?} {:?} {:?}", Reading(512).clone(), Reading::default(), Tide::default());

    // --- statements and blocks
    let mut log: Vec<&str> = Vec::new();

    #[cfg(any(unix, windows))]
    log.push("statement");

    #[cfg(all(unix, windows))]
    log.push(no_such_value);

    #[cfg(all(unix, windows))]
    let width = no_such_function();

    #[cfg(not(all(unix, windows)))]
    let width = 12;

    #[cfg(all(unix, windows))]
    {
        use std::arch::asm;
        let mut n: u64;
        unsafe { asm!("mov {0}, 5", out(reg) n, options(pure, nomem)); }
        log.push("never");
    }

    #[cfg(not(all(unix, windows)))]
    {
        log.push("block");
    }

    #[cfg(all(unix, windows))]
    if no_such_value { log.push("never") } else { log.push("never either") }

    #[cfg(all(unix, windows))]
    fn local() -> u8 { no_such_function() }

    #[cfg(any(unix, windows))]
    fn local() -> u8 { 5 }

    println!("{:?} {} {}", log, width, local());

    // --- cfg! is the same question, answered with a bool
    println!("{} {}", cfg!(any(unix, windows)), cfg!(all(unix, windows)));
    println!("{} {}", cfg!(all()), cfg!(any()));
    println!("{}", cfg!(not(any(all(unix, windows), not(any(unix, windows))))));
    println!("{}", cfg!(unix) == cfg!(target_family = "unix"));
    println!("{}", cfg!(windows) == cfg!(target_family = "windows"));
    println!("{} of unix, windows", how_many(&[cfg!(unix), cfg!(windows)]));
    println!("{} operating system", how_many(&[
        cfg!(target_os = "macos"), cfg!(target_os = "linux"), cfg!(target_os = "windows"),
        cfg!(target_os = "freebsd"), cfg!(target_os = "openbsd"), cfg!(target_os = "netbsd"),
    ]));
    println!("{} architecture", how_many(&[
        cfg!(target_arch = "aarch64"), cfg!(target_arch = "x86_64"), cfg!(target_arch = "x86"),
        cfg!(target_arch = "arm"), cfg!(target_arch = "riscv64"), cfg!(target_arch = "powerpc64"),
    ]));
    println!("{} byte order", how_many(&[cfg!(target_endian = "little"), cfg!(target_endian = "big")]));
    println!("{} pointer width", how_many(&[
        cfg!(target_pointer_width = "16"), cfg!(target_pointer_width = "32"),
        cfg!(target_pointer_width = "64"),
    ]));

    // a build that checks for overflow, unwinds when it panics, and is not `cargo test`
    println!("{} {} {}", cfg!(debug_assertions), cfg!(panic = "unwind"), cfg!(panic = "abort"));
    println!("{} {} {}", cfg!(test), cfg!(feature = "turbo"), cfg!(no_such_condition));
    if cfg!(any(unix, windows)) { println!("in a condition") } else { println!("never") }
}
