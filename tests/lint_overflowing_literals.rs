// A literal that does not fit its type is an error by default, and that is a
// lint: where `overflowing_literals` is allowed, the program compiles, and
// the number is what is left of it in as many bits as the type has. This
// file allows it for the whole crate; the functions further down say so for
// themselves, in each place where an attribute can stand.

#![allow(overflowing_literals)]

mod locker {
    pub fn brim() -> u8 {
        300
    }

    pub mod drawer {
        pub const SPILL: i8 = 200;
    }
}

const LEVEL: u16 = 65_540;
static MARK: i8 = -130;

struct Jar {
    holds: u8,
}

impl Jar {
    fn topped(&self) -> u8 {
        self.holds + 257
    }
}

fn which(cup: u8) -> &'static str {
    match cup {
        300 => "the forty-fourth",
        511 => "the last",
        _ => "another",
    }
}

fn poured<T: std::fmt::Debug>(cup: T) -> String {
    let dregs: i8 = 130;
    format!("{cup:?} with {dregs}")
}

fn main() {
    // of the type it is given
    let cup: u8 = 256;
    let dent: i8 = 200;
    let tagged = 300u8;
    let hex = 0xFFi8;
    let big: i32 = 4_000_000_000;
    let long: i64 = 0xFFFF_FFFF_FFFF_FFFF;
    println!("{cup} {dent} {tagged} {hex} {big} {long}");

    // of the type it is cast to
    let pour = 1000 as u8;
    let chip = 232 as i8;
    let wide = 70_000 as u16;
    let top = 0x1_0000_0000_0000_0000_0000 as u64;
    println!("{pour} {chip} {wide} {top}");

    // with a `-` before it: the whole of it is what is cut down
    let under: i8 = -129;
    let floor: i8 = -128;
    let deep: i8 = -384;
    let cast = -200 as i8;
    println!("{under} {floor} {deep} {cast}");

    // where a number is wanted for something else
    let row = [300u8, 301, 302];
    let pair: (u8, i8) = (511, 255);
    let sum = 240u8 + (262 - 256);
    println!("{row:?} {pair:?} {sum}");

    // in the modules of the crate, its constants and its impls
    println!("{} {} {} {}", locker::brim(), locker::drawer::SPILL, LEVEL, MARK);
    println!("{}", Jar { holds: 300 }.topped());

    // in a pattern, where it is the number that is left that is looked for
    println!("{} {} {}", which(44), which(255), which(45));

    // in a function that is written for any type
    println!("{}", poured(999u8));

    // a float that is too big is an infinity
    let far: f32 = 1e40;
    let near = 1e400;
    let back: f32 = -1e40;
    let last = 3.5e38_f32;
    let close: f32 = 3.4028235e38;
    println!("{far} {near} {back} {last} {close}");
}
