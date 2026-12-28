// The constants of `std::f32::consts` are f32s and those of `std::f64::consts`
// are f64s, by whatever way the module is named where one is used: in full, by
// a `use` of the module, of the module under another name, of the module above
// it, of everything in it, or of the one constant. What a `use` says a name
// means holds where the `use` is, and no further.

use std::f32::consts;
use std::f64::consts as wide;

const HALF_TURN: f32 = consts::PI;
static WHOLE_TURN: f64 = wide::TAU;

mod wheel {
    // here `consts` is the module of f64s, whatever it is outside
    use std::f64::consts;

    pub fn turn() -> f64 {
        consts::TAU
    }

    pub mod rim {
        use std::f32::consts::*;

        pub fn half_turn() -> f32 {
            PI
        }

        pub fn growth() -> f32 {
            E * LN_2
        }
    }
}

fn quarter_turn() -> f32 {
    consts::PI / 2.0
}

fn glazed(radius: f32) -> f32 {
    consts::PI * radius * radius
}

fn glazed_finely(radius: f64) -> f64 {
    wide::PI * radius * radius
}

fn within_a_block() -> (f64, f32) {
    let outside = consts::SQRT_2;
    {
        use std::f64::consts;
        (consts::SQRT_2, outside)
    }
}

fn one_by_one() -> (f32, f64) {
    use std::f32::consts::{LN_10, SQRT_2 as ROOT};
    use std::f64::consts::LN_10 as FINE_LN_10;
    (LN_10 * ROOT, FINE_LN_10)
}

fn by_the_module_above() -> (f32, f64) {
    use std::f32 as single;
    use std::f64;
    (single::consts::LN_2, f64::consts::LN_2)
}

fn main() {
    // nothing says what `radius` is but the constant that it is multiplied by
    let radius = 2.0;
    let glaze = consts::PI * radius * radius;
    println!("{}", glaze);
    let fine_radius = 2.0;
    let fine_glaze = wide::PI * fine_radius * fine_radius;
    println!("{}", fine_glaze);

    println!("{} {}", HALF_TURN, WHOLE_TURN);
    println!("{} {}", wheel::turn(), wheel::rim::half_turn());
    println!("{} {}", wheel::rim::growth(), quarter_turn());
    println!("{} {}", glazed(1.5), glazed_finely(1.5));
    println!("{:?} {:?} {:?}", within_a_block(), one_by_one(), by_the_module_above());

    // an f32 keeps what an f32 can: the same constant twice is not the same number
    println!("{}", f64::from(consts::PI) == wide::PI);
    println!("{}", f64::from(consts::PI) - wide::PI);
    println!("{}", (consts::E as f64 - wide::E).abs() < 1e-7);

    // each of them in full, with the bits that it is made of
    println!("PI {} {:#x}", std::f32::consts::PI, std::f32::consts::PI.to_bits());
    println!("PI {} {:#x}", std::f64::consts::PI, std::f64::consts::PI.to_bits());
    println!("TAU {} {:#x}", std::f32::consts::TAU, std::f32::consts::TAU.to_bits());
    println!("TAU {} {:#x}", std::f64::consts::TAU, std::f64::consts::TAU.to_bits());
    println!("E {} {:#x}", std::f32::consts::E, std::f32::consts::E.to_bits());
    println!("E {} {:#x}", std::f64::consts::E, std::f64::consts::E.to_bits());
    println!("SQRT_2 {} {:#x}", std::f32::consts::SQRT_2, std::f32::consts::SQRT_2.to_bits());
    println!("SQRT_2 {} {:#x}", std::f64::consts::SQRT_2, std::f64::consts::SQRT_2.to_bits());
    println!("LN_2 {} {:#x}", std::f32::consts::LN_2, std::f32::consts::LN_2.to_bits());
    println!("LN_2 {} {:#x}", std::f64::consts::LN_2, std::f64::consts::LN_2.to_bits());
    println!("LN_10 {} {:#x}", std::f32::consts::LN_10, std::f32::consts::LN_10.to_bits());
    println!("LN_10 {} {:#x}", std::f64::consts::LN_10, std::f64::consts::LN_10.to_bits());
}
