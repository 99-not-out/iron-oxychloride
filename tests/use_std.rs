// `use` brings the standard library's functions, constants and types into
// scope under their own names, or under names of your choosing.

use std::cmp::{max, min};
use std::env::args;
use std::f64::consts::{PI, TAU as TURN};
use std::fmt::Result as Written;
use std::fmt::{self, Display, Formatter};
use std::mem as memory;
use std::mem::{replace, size_of_val as bytes, swap, take};
use std::num::ParseIntError as BadNumber;
use std::process::exit;
use std::u8::MAX as FULL;

struct Bearing(f64);

impl Display for Bearing {
    fn fmt(&self, f: &mut Formatter) -> Written {
        write!(f, "{:03.0}°", self.0.to_degrees())
    }
}

struct Leeway(i8);

impl fmt::Display for Leeway {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let side = if self.0 < 0 { "port" } else { "starboard" };
        write!(f, "{:+} points, to {}", self.0, side)
    }
}

fn fathoms(text: &str) -> Result<u8, BadNumber> {
    text.parse()
}

// a function of your own is not hidden by one that was never imported
fn clamp(depth: i32) -> i32 {
    max(0, min(depth, 40))
}

fn main() {
    let (mut port, mut starboard) = (3, 8);
    swap(&mut port, &mut starboard);
    println!("{} {} {} {}", port, starboard, max(port, starboard), min(port, starboard));

    let was = replace(&mut port, 1);
    let mut hail = String::from("ahoy");
    let said = take(&mut hail);
    println!("{} {} {:?} {:?}", was, port, said, hail);

    println!("{} {} {}", bytes(&port), bytes(&said), memory::size_of::<u16>());
    memory::swap(&mut port, &mut starboard);
    println!("{} {}", port, starboard);

    println!("{:.4} {:.4} {}", PI, TURN, TURN == 2.0 * PI);
    println!("{} {}", Bearing(PI / 2.0), Bearing(TURN * 0.75));
    println!("{} {}", Leeway(4), Leeway(-2));
    println!("{} {:?} {:?}", FULL, fathoms("12"), fathoms("deep"));
    println!("{} {} {}", clamp(-5), clamp(17), clamp(90));
    println!("{}", args().count());

    exit(3);
}
