// The macros of the standard library may be called by their paths. That is
// how a careful macro calls them: it then means the library's own, whatever
// the program that calls it has defined under the same name.

use std::cell::Cell;
use std::fmt::Write;

std::thread_local! {
    static SOUNDINGS: Cell<u32> = Cell::new(0);
}

macro_rules! fathoms {
    ($depth:literal) => {
        $depth
    };
    ($($other:tt)*) => {
        ::core::compile_error!("a depth is a number of fathoms")
    };
}

macro_rules! lead_line {
    ($name:ident, $depth:literal) => {
        fn $name() -> u32 {
            $depth
        }
    };
    ($($other:tt)*) => {
        ::core::compile_error!("a lead line has a name and a depth");
    };
}

lead_line!(by_the_mark, 5);

macro_rules! format {
    ($($anything:tt)*) => {
        "the caller's own"
    };
}

macro_rules! careful {
    ($value:expr) => {
        ::std::format!("<{}>", $value)
    };
}

macro_rules! careless {
    ($value:expr) => {
        format!("<{}>", $value)
    };
}

fn main() {
    std::println!("{}", ::std::format!("{} bells", std::vec![1, 2].len()));
    let small = core::matches!(3, 1..=9);
    std::assert!(small, "three is small");
    core::assert_eq!(std::concat!("fore", "castle"), "forecastle");
    std::println!("{} {}", careful!(7), careless!(7));
    std::println!("{}", std::stringify!(port + starboard));
    let line = std::line!();
    std::println!("{}", line + 1 == core::line!());
    let mut log = String::new();
    std::write!(log, "{} knots", 5).unwrap();
    core::writeln!(log, ", steady").unwrap();
    std::print!("{}", log);
    std::eprintln!("(said to the other stream)");
    if log.is_empty() {
        core::unreachable!("the log was written to");
    }
    std::println!("{:?}", std::dbg!(2 + 2) + 1 == 5);
    std::println!("{}", std::cfg!(any()) || ::core::cfg!(all()));
    SOUNDINGS.with(|s| s.set(s.get() + fathoms!(7) + by_the_mark()));
    ::std::println!("{} fathoms", SOUNDINGS.with(|s| s.get()));
    let depths = ::std::vec![::core::stringify!(deep), ::std::concat!("by the ", "deep")];
    ::std::println!("{:?}", depths);
}
