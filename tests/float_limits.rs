// What the two kinds of float can hold, in the numbers that the library has
// for it, by the type and by its module; and what there is of a `char`.

use std::{f32, f64};

// A float with a whole number for its value, by what its type says of it.
fn whole(exponent: i32) -> bool {
    exponent >= f64::MANTISSA_DIGITS as i32
}

// Shifts that only a compiler who knows the constants can work out.
const HIDDEN: u64 = 1 << (f64::MANTISSA_DIGITS - 1);
const BIAS: i32 = f64::MAX_EXP - 1;
static TENS: [u8; (f32::MAX_10_EXP - f32::MIN_10_EXP) as usize] =
    [0; (f32::MAX_10_EXP - f32::MIN_10_EXP) as usize];

fn main() {
    println!("{} {} {}", f32::RADIX, f32::MANTISSA_DIGITS, f32::DIGITS);
    println!(
        "{} {} {} {}",
        f32::MIN_EXP,
        f32::MAX_EXP,
        f32::MIN_10_EXP,
        f32::MAX_10_EXP
    );
    println!("{} {} {}", f64::RADIX, f64::MANTISSA_DIGITS, f64::DIGITS);
    println!(
        "{} {} {} {}",
        f64::MIN_EXP,
        f64::MAX_EXP,
        f64::MIN_10_EXP,
        f64::MAX_10_EXP
    );
    println!(
        "{} {}",
        std::f64::MAX_EXP + std::f32::MIN_10_EXP,
        std::f32::DIGITS
    );

    println!(
        "{} {}",
        2f64.powi(f64::MIN_EXP - 1) == f64::MIN_POSITIVE,
        whole(60)
    );
    println!(
        "{}",
        (f32::RADIX as f32).powi(1 - f32::MANTISSA_DIGITS as i32) == f32::EPSILON
    );
    println!("{:#x} {BIAS} {}", HIDDEN, TENS.len());

    println!(
        "{:?} {:?}",
        f64::consts::EULER_GAMMA,
        f32::consts::EULER_GAMMA
    );
    println!(
        "{:?} {:?}",
        f64::consts::GOLDEN_RATIO,
        f32::consts::GOLDEN_RATIO
    );

    println!("{:?} {:?}", char::MIN, char::MAX);
    let mut room = [0; char::MAX_LEN_UTF8];
    let mut wide = [0; char::MAX_LEN_UTF16];
    println!(
        "{:?} {:x?}",
        '⚓'.encode_utf8(&mut room).len(),
        '🦀'.encode_utf16(&mut wide)
    );
}
