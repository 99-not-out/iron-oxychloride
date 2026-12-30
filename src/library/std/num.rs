// std::num: what a number has of its own, and what goes wrong when one is
// read or made of another. (What a trait gives it is with each trait.)

use crate::cmp::Ordering;
use crate::error::Error;
use crate::fmt::{Debug, Display};

#[lisp = "parse-int-error"]
pub struct ParseIntError;
#[lisp = "parse-float-error"]
pub struct ParseFloatError;
#[lisp = "try-from-int-error"]
pub struct TryFromIntError;

implement!(Display, Debug, Clone, PartialEq, Eq for ParseIntError, ParseFloatError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for TryFromIntError);
implement!(Error for ParseIntError, ParseFloatError, TryFromIntError);

unsupported! {
    type FpCategory, IntErrorKind, NonZero, NonZeroI128, NonZeroI16, NonZeroI32, NonZeroI64,
         NonZeroI8, NonZeroIsize, NonZeroU128, NonZeroU16, NonZeroU32, NonZeroU64, NonZeroU8,
         NonZeroUsize, Saturating, Wrapping;
}

// What every integer has: with the unsigned type that is as wide, and how
// many bytes it is.
macro_rules! integer {
    ($($int:ident $unsigned:ident $bytes:literal,)*) => { $(
        impl $int {
            pub const MIN: $int;
            pub const MAX: $int;
            pub const BITS: u32;

            pub fn from_str_radix(text: &str, radix: u32) -> Result<$int, ParseIntError>;

            // where the number does not fit in the type: what is left of it
            // when the bits that are too many are cut off
            pub fn wrapping_add(self, other: $int) -> $int;
            pub fn wrapping_sub(self, other: $int) -> $int;
            pub fn wrapping_mul(self, other: $int) -> $int;
            pub fn wrapping_neg(self) -> $int;
            pub fn wrapping_pow(self, exponent: u32) -> $int;
            pub fn wrapping_shl(self, places: u32) -> $int;
            pub fn wrapping_shr(self, places: u32) -> $int;
            // nothing
            pub fn checked_add(self, other: $int) -> Option<$int>;
            pub fn checked_sub(self, other: $int) -> Option<$int>;
            pub fn checked_mul(self, other: $int) -> Option<$int>;
            pub fn checked_div(self, other: $int) -> Option<$int>;
            pub fn checked_rem(self, other: $int) -> Option<$int>;
            pub fn checked_neg(self) -> Option<$int>;
            pub fn checked_pow(self, exponent: u32) -> Option<$int>;
            // the nearest that does
            pub fn saturating_add(self, other: $int) -> $int;
            pub fn saturating_sub(self, other: $int) -> $int;
            pub fn saturating_mul(self, other: $int) -> $int;
            pub fn saturating_pow(self, exponent: u32) -> $int;
            // what is left of it, and whether that is all of it
            pub fn overflowing_add(self, other: $int) -> ($int, bool);
            pub fn overflowing_sub(self, other: $int) -> ($int, bool);
            pub fn overflowing_mul(self, other: $int) -> ($int, bool);
            // what `*` and `-` do there
            pub fn pow(self, exponent: u32) -> $int;

            // its bits
            pub fn count_ones(self) -> u32;
            pub fn count_zeros(self) -> u32;
            pub fn leading_zeros(self) -> u32;
            pub fn leading_ones(self) -> u32;
            pub fn trailing_zeros(self) -> u32;
            pub fn trailing_ones(self) -> u32;
            pub fn isolate_highest_one(self) -> $int;
            pub fn isolate_lowest_one(self) -> $int;
            pub fn rotate_left(self, places: u32) -> $int;
            pub fn rotate_right(self, places: u32) -> $int;
            pub fn swap_bytes(self) -> $int;
            pub fn reverse_bits(self) -> $int;

            // its bytes: the highest first, the lowest first, or as they are
            // in the machine
            pub fn to_be_bytes(self) -> [u8; $bytes];
            pub fn to_le_bytes(self) -> [u8; $bytes];
            pub fn to_ne_bytes(self) -> [u8; $bytes];
            pub fn from_be_bytes(bytes: [u8; $bytes]) -> $int;
            pub fn from_le_bytes(bytes: [u8; $bytes]) -> $int;
            pub fn from_ne_bytes(bytes: [u8; $bytes]) -> $int;

            pub fn isqrt(self) -> $int;
            #[lisp = "int-ilog2"]
            pub fn ilog2(self) -> u32;
            #[lisp = "int-ilog10"]
            pub fn ilog10(self) -> u32;
            pub fn rem_euclid(self, divisor: $int) -> $int;
            pub fn div_euclid(self, divisor: $int) -> $int;
            pub fn abs_diff(self, other: $int) -> $unsigned;
            pub fn midpoint(self, other: $int) -> $int;
        }
    )* };
}

integer! {
    i8 u8 1, i16 u16 2, i32 u32 4, i64 u64 8, i128 u128 16, isize usize 8,
    u8 u8 1, u16 u16 2, u32 u32 4, u64 u64 8, u128 u128 16, usize usize 8,
}

macro_rules! signed {
    ($($int:ident $unsigned:ident,)*) => { $(
        impl $int {
            pub fn signum(self) -> $int;
            pub fn is_positive(self) -> bool;
            pub fn is_negative(self) -> bool;
            // how far from nought it is
            pub fn abs(self) -> $int;
            pub fn wrapping_abs(self) -> $int;
            pub fn checked_abs(self) -> Option<$int>;
            pub fn unsigned_abs(self) -> $unsigned;
        }
    )* };
}

signed!(i8 u8, i16 u16, i32 u32, i64 u64, i128 u128, isize usize,);

macro_rules! unsigned {
    ($($int:ident)*) => { $(
        impl $int {
            pub fn is_power_of_two(self) -> bool;
            pub fn is_multiple_of(self, other: $int) -> bool;
            // how many bits it takes to write it
            pub fn bit_width(self) -> u32;

            // The least power of two that is not less than it. One less than
            // the answer is ones as far up as the highest bit of what is one
            // less than the number: and the 1 that is added at the end is
            // what does not fit, where the answer does not.
            pub fn next_power_of_two(self) -> $int {
                let mut ones: $int = 0;
                while self > 0 && self - 1 > ones {
                    ones = ones * 2 + 1;
                }
                ones + 1
            }
        }
    )* };
}

unsigned!(u8 u16 u32 u64 u128 usize);

// What a byte has of a char's: the kinds of ASCII, and its two cases.
impl u8 {
    pub fn is_ascii(&self) -> bool;
    pub fn is_ascii_alphabetic(&self) -> bool;
    pub fn is_ascii_digit(&self) -> bool;
    pub fn is_ascii_alphanumeric(&self) -> bool;
    pub fn is_ascii_uppercase(&self) -> bool;
    pub fn is_ascii_lowercase(&self) -> bool;
    pub fn is_ascii_whitespace(&self) -> bool;
    pub fn is_ascii_punctuation(&self) -> bool;
    pub fn is_ascii_control(&self) -> bool;
    pub fn is_ascii_hexdigit(&self) -> bool;
    pub fn is_ascii_graphic(&self) -> bool;
    pub fn to_ascii_uppercase(&self) -> u8;
    pub fn to_ascii_lowercase(&self) -> u8;
}

// Which integers a float may be cut to with nothing asked. (Rust's own trait
// for it is not one that a program may name yet.)
trait FloatToInt<Int> {}

macro_rules! cut {
    ($float:ident to $($int:ident)*) => { $( impl FloatToInt<$int> for $float {} )* };
}

cut!(f32 to i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize);
cut!(f64 to i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize);

// What a float has: with the integer that has the same bits.
macro_rules! float {
    ($($float:ident $bits:ident,)*) => { $(
        impl $float {
            pub const MIN: $float;
            pub const MAX: $float;
            // the least that is above nought and as exact as the rest
            pub const MIN_POSITIVE: $float;
            // how far the next one after 1.0 is from it
            pub const EPSILON: $float;
            pub const INFINITY: $float;
            pub const NEG_INFINITY: $float;
            pub const NAN: $float;

            pub fn to_bits(self) -> $bits;
            pub fn from_bits(bits: $bits) -> $float;

            pub fn is_nan(self) -> bool;
            pub fn is_infinite(self) -> bool;
            pub fn is_finite(self) -> bool;
            pub fn is_sign_positive(self) -> bool;
            pub fn is_sign_negative(self) -> bool;
            // the order that every float has a place in, a NaN too
            pub fn total_cmp(&self, other: &$float) -> Ordering;
            pub fn min(self, other: $float) -> $float;
            pub fn max(self, other: $float) -> $float;
            pub fn clamp(self, least: $float, most: $float) -> $float;

            // the whole numbers about it
            pub fn floor(self) -> $float;
            pub fn ceil(self) -> $float;
            pub fn round(self) -> $float;
            pub fn trunc(self) -> $float;
            pub fn fract(self) -> $float;
            pub unsafe fn to_int_unchecked<Int>(self) -> Int where $float: FloatToInt<Int>;

            pub fn abs(self) -> $float;
            pub fn signum(self) -> $float;
            pub fn copysign(self, sign: $float) -> $float;
            pub fn recip(self) -> $float;
            pub fn midpoint(self, other: $float) -> $float;
            pub fn mul_add(self, times: $float, plus: $float) -> $float;
            pub fn rem_euclid(self, divisor: $float) -> $float;
            pub fn div_euclid(self, divisor: $float) -> $float;

            pub fn sqrt(self) -> $float;
            pub fn cbrt(self) -> $float;
            pub fn hypot(self, other: $float) -> $float;
            pub fn powi(self, exponent: i32) -> $float;
            pub fn powf(self, exponent: $float) -> $float;
            pub fn exp(self) -> $float;
            pub fn exp2(self) -> $float;
            pub fn exp_m1(self) -> $float;
            pub fn ln(self) -> $float;
            pub fn ln_1p(self) -> $float;
            pub fn log(self, base: $float) -> $float;
            pub fn log2(self) -> $float;
            pub fn log10(self) -> $float;

            pub fn to_degrees(self) -> $float;
            pub fn to_radians(self) -> $float;
            pub fn sin(self) -> $float;
            pub fn cos(self) -> $float;
            pub fn sin_cos(self) -> ($float, $float);
            pub fn tan(self) -> $float;
            pub fn asin(self) -> $float;
            pub fn acos(self) -> $float;
            pub fn atan(self) -> $float;
            pub fn atan2(self, across: $float) -> $float;
            pub fn sinh(self) -> $float;
            pub fn cosh(self) -> $float;
            pub fn tanh(self) -> $float;
            pub fn asinh(self) -> $float;
            pub fn acosh(self) -> $float;
            pub fn atanh(self) -> $float;
        }
    )* };
}

float!(f32 u32, f64 u64,);
