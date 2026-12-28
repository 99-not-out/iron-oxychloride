// A literal that does not fit its type is refused, unless
// `overflowing_literals` is allowed where it stands: and that reaches no
// further than what the attribute is written before, or inside.

fn plain() -> u8 {
    let cup: u8 = 256;
    cup
}

fn tagged() -> u8 {
    300u8
}

// the whole of `-129` is what does not fit, and of `-128` nothing is said
fn below() -> i8 {
    let floor: i8 = -128;
    let under: i8 = -129;
    floor + under
}

fn looked_for(n: u8) -> u8 {
    match n {
        264 => 1,
        _ => 2,
    }
}

// a float that is too big to be anything but an infinity
fn far() -> f32 {
    1e40
}

fn farther() -> f64 {
    -1e400
}

fn just_over() -> f32 {
    3.5e38
}

// `warnings` are the lints that warn, and this one does more than that
#[allow(warnings)]
fn not_a_warning() -> u8 {
    257
}

// what is allowed for one statement is not for the next
fn one_statement() -> u8 {
    #[allow(overflowing_literals)]
    let brim: u8 = 261;
    let over: u8 = 262;
    brim + over
}

// nor for the function after the one that it is written before
#[allow(overflowing_literals)]
fn loose() -> u8 {
    258
}

fn strict() -> u8 {
    259
}

fn said_inside() -> u8 {
    #![allow(overflowing_literals)]
    260
}

fn after_that() -> u8 {
    263
}

mod open {
    #![allow(overflowing_literals)]

    pub fn brim() -> u8 {
        265
    }

    // denied again, inside what allows it
    #[deny(overflowing_literals)]
    pub fn shut() -> u8 {
        266
    }

    #[forbid(overflowing_literals)]
    pub fn locked() -> u8 {
        267
    }
}

mod beside {
    pub fn brim() -> u8 {
        268
    }
}

fn main() {
    println!("{} {} {} {}", plain(), tagged(), below(), looked_for(8));
    println!("{} {} {} {}", far(), farther(), just_over(), not_a_warning());
    println!("{} {} {} {} {}", one_statement(), loose(), strict(), said_inside(), after_that());
    println!("{} {} {} {}", open::brim(), open::shut(), open::locked(), beside::brim());
}
