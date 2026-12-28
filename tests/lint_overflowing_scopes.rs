// `overflowing_literals` allowed in one place at a time: before an item, a
// module or an impl, before a statement, and inside what it is to hold for.
// Nothing here says so for the whole crate.

#[allow(overflowing_literals)]
fn before_a_function() -> u8 {
    257
}

fn before_a_statement() -> u8 {
    #[allow(overflowing_literals)]
    let n: u8 = 258;
    n
}

fn inside_a_function() -> u8 {
    #![allow(overflowing_literals)]
    259
}

fn before_a_block() -> u8 {
    #[allow(overflowing_literals)]
    {
        let kept = 260u8;
        kept
    }
}

mod said_inside {
    #![allow(overflowing_literals)]

    pub fn one() -> u8 {
        261
    }

    pub mod further_in {
        pub fn two() -> u8 {
            262
        }
    }
}

#[allow(overflowing_literals)]
mod said_before {
    pub fn three() -> u8 {
        263
    }

    // (denied again, and nothing here is out of range)
    #[deny(overflowing_literals)]
    pub fn four() -> u8 {
        8
    }
}

struct Jar;

#[allow(overflowing_literals)]
impl Jar {
    fn holds(&self) -> u8 {
        265
    }
}

impl Jar {
    #[allow(overflowing_literals)]
    fn spills(&self) -> i8 {
        -138
    }

    fn keeps(&self) -> i8 {
        -128
    }
}

#[allow(overflowing_literals)]
const OVER: u8 = 267;

// with other lints in the one attribute, and as what is expected
#[allow(unused_variables, overflowing_literals, dead_code)]
fn among_others() -> u8 {
    268
}

#[expect(overflowing_literals)]
fn as_expected() -> u8 {
    269
}

// what a macro writes is where the macro is called
macro_rules! brimful {
    () => {
        270
    };
}

#[allow(overflowing_literals)]
fn from_a_macro() -> u8 {
    brimful!()
}

#[allow(overflowing_literals)]
fn in_a_closure() -> u8 {
    let fill = |extra: u8| extra + 271;
    fill(0)
}

fn main() {
    println!("{} {} {} {}", before_a_function(), before_a_statement(), inside_a_function(), before_a_block());
    println!("{} {} {} {}", said_inside::one(), said_inside::further_in::two(), said_before::three(), said_before::four());
    println!("{} {} {} {}", Jar.holds(), Jar.spills(), Jar.keeps(), OVER);
    println!("{} {} {} {}", among_others(), as_expected(), from_a_macro(), in_a_closure());
}
