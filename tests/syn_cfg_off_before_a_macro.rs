// A statement or an item that a `#[cfg]` leaves out ends where it ends, and
// what comes after it is still there. A macro that is called with braces
// needs no `;`, whether it is called by its name or by a path.

#[macro_export]
macro_rules! chime {
    ($what:expr) => {
        println!("chime: {}", $what);
    };
}

macro_rules! tally {
    ($($n:expr),*) => {
        0 $(+ $n)*
    };
}

#[cfg(any())]
crate::chime! { "an item that is left out" }
const AFTER_AN_ITEM: u8 = 1;

#[cfg(any())]
::std::thread_local! { static NEVER: u8 = 0 }
static AFTER_ANOTHER: u8 = 2;

mod belfry {
    #[cfg(any())]
    crate::chime! { "left out of a module" }
    pub fn bells() -> u8 {
        8
    }
}

struct Ringer;

impl Ringer {
    #[cfg(any())]
    crate::chime! { "left out of an impl" }
    fn rounds(&self) -> u8 {
        3
    }
}

fn main() {
    #[cfg(any())]
    crate::chime! { "never" }
    println!("after a macro of the crate's");

    #[cfg(any())]
    std::println! { "never" }
    let kept = 3;
    println!("{}", kept);

    #[cfg(any())]
    ::std::println! { "never" }
    let also = kept + 1;
    println!("{}", also);

    #[cfg(any())]
    self::chime! { "never" }
    println!("after one by `self`");

    // with a `;`, and with other brackets, as it always was
    #[cfg(any())]
    crate::chime!("never");
    println!("after a `;`");

    #[cfg(any())]
    crate::chime![("never", "at all")];
    println!("after square brackets");

    // a path that calls no macro goes on to its `;`
    #[cfg(any())]
    std::process::exit(match kept { 3 => { 1 } _ => { 2 } });
    println!("after a call");

    // and one that is on is one statement too
    #[cfg(all())]
    crate::chime! { "noon" }
    println!("after one that was kept");

    // what a macro with braces makes may be gone on from, with a `.`
    #[cfg(any())]
    tally! { 1, 2 }.pow(2);
    let total = tally! { 1, 2, 3 };
    println!("{} {} {} {}", total, AFTER_AN_ITEM, AFTER_ANOTHER, belfry::bells() + Ringer.rounds());
}
