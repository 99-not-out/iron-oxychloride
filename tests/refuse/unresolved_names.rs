// What is not there at all, where it is looked for. Each function has one
// mistake in it, and so has each `use`.

struct Sexton;

fn wind() -> u32 {
    4
}

mod belfry {
    pub struct Tenor {
        pub note: char,
    }

    pub fn tidy() -> u32 {
        3
    }

    fn oil() -> u32 {
        1
    }

    pub mod ringers {
        // (what the crate has is not in scope in a module of it)
        pub fn keeper(who: Sexton) {}

        pub fn band() -> u32 {
            wind()
        }

        pub fn count() -> u32 {
            super::tidy() + super::super::wind() + crate::wind()
        }
    }
}

fn no_such_function() -> u32 {
    belfry::chime()
}

fn no_such_function_here() -> u32 {
    chime()
}

fn no_such_value() -> u32 {
    belfry::PEAL
}

fn no_such_module() -> u32 {
    steeple::height()
}

fn no_such_module_in_a_module() -> u32 {
    belfry::spire::height()
}

fn no_such_type(gong: belfry::Gong) {}

fn no_such_struct() {
    let _ = belfry::Gong { note: 'a' };
}

fn nothing_above_the_crate() -> u32 {
    super::wind()
}

fn not_in_the_crate() -> u32 {
    crate::spire::height()
}

fn not_in_this_module() -> u32 {
    self::nave::length()
}

fn a_star_brings_what_may_be_named() -> u32 {
    use belfry::*;
    tidy() + oil()
}

use belfry::spire::Vane;
use belfry::Chime;
use steeple::Weathercock;

fn main() {
    let tenor = belfry::Tenor { note: 'g' };
    println!("{} {}", tenor.note, belfry::ringers::count());
}
