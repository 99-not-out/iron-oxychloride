// What Rust will not work out of an integer is a panic, and each is said in words
// of its own: dividing by nought, the one quotient that does not fit, a power
// that does not fit, the logarithm and the root of what has none, ends that are
// the wrong way round, a radix that has no digits. Each is caught here and the
// program goes on, so what is said on standard error is all of them in turn.

use std::fmt::Debug;
use std::panic::{catch_unwind, UnwindSafe};

fn tried<T: Debug>(what: &str, work: impl FnOnce() -> T + UnwindSafe) {
    match catch_unwind(work) {
        Ok(answer) => println!("{}: {:?}", what, answer),
        Err(_) => println!("{}: a panic", what),
    }
}

fn main() {
    // numbers that the compiler cannot see through: so the work is left to the program
    let nought: i32 = "0".parse().unwrap();
    let less = nought - 1;
    let two = nought + 2;
    let wide = nought as i64;
    let wider = nought as i128;
    let small = nought as u8;
    let count = nought as u32;

    // dividing, and what is left over
    tried("7 / 0", move || 7 / nought);
    tried("7 % 0", move || 7 % nought);
    tried("the least i32 / -1", move || i32::MIN / less);
    tried("the least i32 % -1", move || i32::MIN % less);
    tried("7u8 / 0", move || 7u8 / small);
    tried("7u8 % 0", move || 7u8 % small);
    tried("-7 % 2", move || -7 % two);
    tried("7.div_euclid(0)", move || 7i32.div_euclid(nought));
    tried("7.rem_euclid(0)", move || 7i32.rem_euclid(nought));
    tried("the least i32 .div_euclid(-1)", move || i32::MIN.div_euclid(less));
    tried("the least i32 .rem_euclid(-1)", move || i32::MIN.rem_euclid(less));
    tried("the least i64 .div_euclid(-1)", move || i64::MIN.div_euclid(wide - 1));
    tried("the least i128 .rem_euclid(-1)", move || i128::MIN.rem_euclid(wider - 1));
    tried("7u8.div_euclid(0)", move || 7u8.div_euclid(small));
    tried("7u64.rem_euclid(0)", move || 7u64.rem_euclid(wide as u64));
    tried("(-7).div_euclid(2)", move || (-7i32).div_euclid(two));
    tried("(-7).rem_euclid(-2)", move || (-7i32).rem_euclid(-two));

    // powers, which overflow as multiplying does but say so in their own word
    tried("2.pow(30)", move || two.pow(30));
    tried("2.pow(31)", move || two.pow(31));
    tried("(-2).pow(31)", move || (-two).pow(31));
    tried("(-2).pow(32)", move || (-two).pow(32));
    tried("3u64.pow(40)", move || (wide as u64 + 3).pow(40));
    tried("3u64.pow(41)", move || (wide as u64 + 3).pow(41));
    tried("10i128.pow(39)", move || (wider + 10).pow(39));
    tried("2u8.pow(4000000000)", move || (small + 2).pow(count + 4000000000));
    tried("1u8.pow(4000000000)", move || (small + 1).pow(count + 4000000000));
    tried("(-1i8).pow(4000000001)", move || (less as i8).pow(count + 4000000001));

    // a number with no negative
    tried("the least i32 .abs()", move || (i32::MIN + nought).abs());
    tried("the least i64 .abs()", move || (i64::MIN + wide).abs());
    tried("-(the least i8)", move || -(i8::MIN + nought as i8));

    // logarithms and roots
    tried("8.ilog2()", move || (nought + 8).ilog2());
    tried("0.ilog2()", move || nought.ilog2());
    tried("(-8).ilog2()", move || (nought - 8).ilog2());
    tried("0u8.ilog2()", move || small.ilog2());
    tried("0.ilog10()", move || nought.ilog10());
    tried("0u64.ilog10()", move || (wide as u64).ilog10());
    tried("(-1).ilog10()", move || (wider - 1).ilog10());
    tried("0.isqrt()", move || nought.isqrt());
    tried("(-1).isqrt()", move || less.isqrt());
    tried("the least i64 .isqrt()", move || (i64::MIN + wide).isqrt());

    // ends that are the wrong way round
    tried("3.clamp(1, 5)", move || (nought + 3).clamp(1, 5));
    tried("3.clamp(5, 1)", move || (nought + 3).clamp(5, 1));
    tried("3u8.clamp(200, 100)", move || (small + 3).clamp(200, 100));
    tried("0i128.clamp(most, least)", move || wider.clamp(i128::MAX, i128::MIN));

    // digits, in a radix that has them and in one that has none
    tried("'z'.to_digit(36)", move || 'z'.to_digit(count + 36));
    tried("'z'.to_digit(37)", move || 'z'.to_digit(count + 37));
    tried("'1'.to_digit(1)", move || '1'.to_digit(count + 1));
    tried("'1'.is_digit(2)", move || '1'.is_digit(count + 2));
    tried("'1'.is_digit(0)", move || '1'.is_digit(count));
    tried("char::from_digit(35, 36)", move || char::from_digit(35, count + 36));
    tried("char::from_digit(3, 37)", move || char::from_digit(3, count + 37));
    tried("char::from_digit(0, 1)", move || char::from_digit(0, count + 1));
    tried("char::from_digit(0, 0)", move || char::from_digit(0, count));
    tried("i32::from_str_radix(\"zz\", 36)", move || i32::from_str_radix("zz", count + 36));
    tried("i32::from_str_radix(\"12\", 37)", move || i32::from_str_radix("12", count + 37));
    tried("u8::from_str_radix(\"0\", 1)", move || u8::from_str_radix("0", count + 1));
}
