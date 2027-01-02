// std::num: what a number has of its own, and what goes wrong when one is
// read or made of another. (What a trait gives it is with each trait.)

use crate::cmp::Ordering;
use crate::convert::{From, TryFrom};
use crate::error::Error;
use crate::fmt::{Binary, Debug, Display, LowerExp, LowerHex, Octal, UpperExp, UpperHex};
use crate::hash::Hash;
use crate::iter::{Product, Sum};
use crate::ops::{
    Add, AddAssign, BitAnd, BitAndAssign, BitOr, BitOrAssign, BitXor, BitXorAssign, Div, DivAssign,
    Mul, MulAssign, Neg, Not, Rem, RemAssign, Shl, ShlAssign, Shr, ShrAssign, Sub, SubAssign,
};
use crate::str::FromStr;

#[lisp = "parse-int-error"]
pub struct ParseIntError;
#[lisp = "parse-float-error"]
pub struct ParseFloatError;
#[lisp = "try-from-int-error"]
pub struct TryFromIntError;

implement!(Display, Debug, Clone, PartialEq, Eq for ParseIntError, ParseFloatError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for TryFromIntError);
implement!(Error for ParseIntError, ParseFloatError, TryFromIntError);

// Why a number was not read.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[non_exhaustive]
pub enum IntErrorKind {
    Empty,
    InvalidDigit,
    PosOverflow,
    NegOverflow,
    Zero,
}
impl ParseIntError {
    #[lisp = "parse-failure-reason"]
    pub fn kind(&self) -> &IntErrorKind;
}

// A number whose operators never find that it does not fit: what is too much
// is cut off, or the nearest that fits is taken. (What is not ordinary about
// the two is what their operators do, which are the numbers' own in other
// clothes: see WRAPPED-OPERATOR. And each shows itself as the number in it.)
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub struct Wrapping<T>(pub T);
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub struct Saturating<T>(pub T);

// What has the operators: the integers. (Rust has an impl for each of them.)
trait Integer {}
implement!(Integer for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);
trait Signed {}
implement!(Signed for i8, i16, i32, i64, i128, isize);
trait Unsigned {}
implement!(Unsigned for u8, u16, u32, u64, u128, usize);

macro_rules! in_other_clothes {
    ($kind:ident; $($trait:ident $assign:ident,)*) => {
        impl<T: Display> Display for $kind<T> {}
        impl<T: Debug> Debug for $kind<T> {}
        impl<T: Binary> Binary for $kind<T> {}
        impl<T: Octal> Octal for $kind<T> {}
        impl<T: LowerHex> LowerHex for $kind<T> {}
        impl<T: UpperHex> UpperHex for $kind<T> {}
        impl<T: Integer> Not for $kind<T> { type Output = $kind<T>; }
        impl<T: Integer> Not for &$kind<T> { type Output = $kind<T>; }
        $(
            impl<T: Integer> $trait for $kind<T> { type Output = $kind<T>; }
            impl<T: Integer> $trait<&$kind<T>> for $kind<T> { type Output = $kind<T>; }
            impl<T: Integer> $trait<$kind<T>> for &$kind<T> { type Output = $kind<T>; }
            impl<T: Integer> $trait<&$kind<T>> for &$kind<T> { type Output = $kind<T>; }
            impl<T: Integer> $assign for $kind<T> {}
            impl<T: Integer> $assign<&$kind<T>> for $kind<T> {}
            impl<T: Integer> $assign<T> for $kind<T> {}
            impl<T: Integer> $assign<&T> for $kind<T> {}
        )*
    };
}
in_other_clothes!(Wrapping; Add AddAssign, Sub SubAssign, Mul MulAssign, Div DivAssign,
                  Rem RemAssign, BitAnd BitAndAssign, BitOr BitOrAssign, BitXor BitXorAssign,);
in_other_clothes!(Saturating; Add AddAssign, Sub SubAssign, Mul MulAssign, Div DivAssign,
                  Rem RemAssign, BitAnd BitAndAssign, BitOr BitOrAssign, BitXor BitXorAssign,);

// (a Saturating of a signed number cannot be added up: what came of it would
// depend on the order)
impl<T: Unsigned> Sum for Saturating<T> {}
impl<'a, T: Unsigned> Sum<&'a Saturating<T>> for Saturating<T> {}
impl<T: Unsigned> Product for Saturating<T> {}
impl<'a, T: Unsigned> Product<&'a Saturating<T>> for Saturating<T> {}
impl<T: Integer> Sum for Wrapping<T> {}
impl<'a, T: Integer> Sum<&'a Wrapping<T>> for Wrapping<T> {}
impl<T: Integer> Product for Wrapping<T> {}
impl<'a, T: Integer> Product<&'a Wrapping<T>> for Wrapping<T> {}

impl<T: Integer> Neg for Wrapping<T> { type Output = Wrapping<T>; }
impl<T: Integer> Neg for &Wrapping<T> { type Output = Wrapping<T>; }
impl<T: Signed> Neg for Saturating<T> { type Output = Saturating<T>; }
impl<T: Signed> Neg for &Saturating<T> { type Output = Saturating<T>; }
macro_rules! shifted {
    ($($trait:ident $assign:ident,)*) => { $(
        impl<T: Integer> $trait<usize> for Wrapping<T> { type Output = Wrapping<T>; }
        impl<T: Integer> $trait<&usize> for Wrapping<T> { type Output = Wrapping<T>; }
        impl<T: Integer> $trait<usize> for &Wrapping<T> { type Output = Wrapping<T>; }
        impl<T: Integer> $trait<&usize> for &Wrapping<T> { type Output = Wrapping<T>; }
        impl<T: Integer> $assign<usize> for Wrapping<T> {}
        impl<T: Integer> $assign<&usize> for Wrapping<T> {}
    )* };
}
shifted!(Shl ShlAssign, Shr ShrAssign,);

// Does the quotient that was looked for not fit, where it is not by 0?
fn too_much<T>(quotient: Option<T>, by_nought: bool) -> bool {
    quotient.is_none() && !by_nought
}

fn fits<T>(answer: Option<T>, doing: &str) -> T {
    match answer {
        Some(number) => number,
        None => panic!("attempt to {doing} with overflow"),
    }
}

// The functions that panic for a None of the function named next to them.
macro_rules! strict {
    ($int:ident; $($name:ident $checked:ident $doing:literal,)*) => { $(
        pub fn $name(self, other: $int) -> $int { fits(self.$checked(other), $doing) }
    )* };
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

            // What the library says of a number in Rust (docs/adr/0026).

            // Quotients and remainders. One by 0 there is none of; and where
            // the least of a signed type is divided by -1, the quotient does
            // not fit: what is left of it is the number itself.
            pub fn wrapping_div(self, other: $int) -> $int {
                if too_much(self.checked_div(other), other == 0) { self } else { self / other }
            }
            pub fn wrapping_div_euclid(self, other: $int) -> $int {
                if too_much(self.checked_div(other), other == 0) { self } else { self.div_euclid(other) }
            }
            pub fn wrapping_rem(self, other: $int) -> $int {
                if too_much(self.checked_div(other), other == 0) { 0 } else { self % other }
            }
            pub fn wrapping_rem_euclid(self, other: $int) -> $int {
                if too_much(self.checked_div(other), other == 0) { 0 } else { self.rem_euclid(other) }
            }
            pub fn overflowing_div(self, other: $int) -> ($int, bool) {
                (self.wrapping_div(other), too_much(self.checked_div(other), other == 0))
            }
            pub fn overflowing_div_euclid(self, other: $int) -> ($int, bool) {
                (self.wrapping_div_euclid(other), too_much(self.checked_div(other), other == 0))
            }
            pub fn overflowing_rem(self, other: $int) -> ($int, bool) {
                (self.wrapping_rem(other), too_much(self.checked_div(other), other == 0))
            }
            pub fn overflowing_rem_euclid(self, other: $int) -> ($int, bool) {
                (self.wrapping_rem_euclid(other), too_much(self.checked_div(other), other == 0))
            }
            pub fn checked_div_euclid(self, other: $int) -> Option<$int> {
                if self.checked_div(other).is_some() { Some(self.div_euclid(other)) } else { None }
            }
            pub fn checked_rem_euclid(self, other: $int) -> Option<$int> {
                if self.checked_div(other).is_some() { Some(self.rem_euclid(other)) } else { None }
            }
            pub fn saturating_div(self, other: $int) -> $int {
                if too_much(self.checked_div(other), other == 0) { $int::MAX } else { self / other }
            }

            pub fn overflowing_neg(self) -> ($int, bool) {
                (self.wrapping_neg(), self.checked_neg().is_none())
            }
            pub fn overflowing_pow(self, exponent: u32) -> ($int, bool) {
                (self.wrapping_pow(exponent), self.checked_pow(exponent).is_none())
            }

            // (what these must not be given is looked for as it is in `self + other`)
            pub unsafe fn unchecked_add(self, other: $int) -> $int { self + other }
            pub unsafe fn unchecked_sub(self, other: $int) -> $int { self - other }
            pub unsafe fn unchecked_mul(self, other: $int) -> $int { self * other }
            pub unsafe fn unchecked_shl(self, places: u32) -> $int { self << places }
            pub unsafe fn unchecked_shr(self, places: u32) -> $int { self >> places }

            // Shifts, by as many places as the number has, or more.
            pub fn checked_shl(self, places: u32) -> Option<$int> {
                if places < $int::BITS { Some(self << places) } else { None }
            }
            pub fn checked_shr(self, places: u32) -> Option<$int> {
                if places < $int::BITS { Some(self >> places) } else { None }
            }
            pub fn overflowing_shl(self, places: u32) -> ($int, bool) {
                (self.wrapping_shl(places), places >= $int::BITS)
            }
            pub fn overflowing_shr(self, places: u32) -> ($int, bool) {
                (self.wrapping_shr(places), places >= $int::BITS)
            }
            pub fn unbounded_shl(self, places: u32) -> $int {
                if places < $int::BITS { self << places } else { 0 }
            }
            pub fn unbounded_shr(self, places: u32) -> $int {
                if places < $int::BITS { self >> places } else { self >> ($int::BITS - 1) >> 1 }
            }

            pub fn checked_ilog2(self) -> Option<u32> {
                if self > 0 { Some(self.ilog2()) } else { None }
            }
            pub fn checked_ilog10(self) -> Option<u32> {
                if self > 0 { Some(self.ilog10()) } else { None }
            }
            pub fn checked_ilog(self, base: $int) -> Option<u32> {
                if self <= 0 || base <= 1 {
                    return None;
                }
                let mut left = self;
                let mut log = 0;
                while left >= base {
                    left /= base;
                    log += 1;
                }
                Some(log)
            }
            pub fn ilog(self, base: $int) -> u32 {
                assert!(base >= 2, "base of integer logarithm must be at least 2");
                match self.checked_ilog(base) {
                    Some(log) => log,
                    None => panic!("argument of integer logarithm must be positive"),
                }
            }

            // where the first and the last 1 of its bits are
            pub fn highest_one(self) -> Option<u32> {
                if self == 0 { None } else { Some($int::BITS - 1 - self.leading_zeros()) }
            }
            pub fn lowest_one(self) -> Option<u32> {
                if self == 0 { None } else { Some(self.trailing_zeros()) }
            }

            // To and from the order of bytes that is asked for: the machine
            // has the lowest first.
            pub fn to_be(self) -> $int { self.swap_bytes() }
            pub fn to_le(self) -> $int { self }
            pub fn from_be(other: $int) -> $int { other.swap_bytes() }
            pub fn from_le(other: $int) -> $int { other }

            // (what MIN and MAX were once)
            pub fn min_value() -> $int { $int::MIN }
            pub fn max_value() -> $int { $int::MAX }

            // What panics where it does not fit, in a release build too.
            strict! {
                $int;
                strict_add checked_add "add", strict_sub checked_sub "subtract",
                strict_mul checked_mul "multiply",
            }
            pub fn strict_pow(self, exponent: u32) -> $int {
                fits(self.checked_pow(exponent), "exponentiate")
            }
            pub fn strict_neg(self) -> $int { fits(self.checked_neg(), "negate") }
            pub fn strict_shl(self, places: u32) -> $int { fits(self.checked_shl(places), "shift left") }
            pub fn strict_shr(self, places: u32) -> $int { fits(self.checked_shr(places), "shift right") }
            pub fn strict_div(self, other: $int) -> $int { self / other }
            pub fn strict_rem(self, other: $int) -> $int { self % other }
            pub fn strict_div_euclid(self, other: $int) -> $int { self.div_euclid(other) }
            pub fn strict_rem_euclid(self, other: $int) -> $int { self.rem_euclid(other) }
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
            pub fn overflowing_abs(self) -> ($int, bool) { (self.wrapping_abs(), self.checked_abs().is_none()) }
            pub fn strict_abs(self) -> $int { fits(self.checked_abs(), "negate") }
            pub unsafe fn unchecked_neg(self) -> $int { -self }
            // (only the least of the type has nothing to be without its sign)
            pub fn saturating_abs(self) -> $int { self.checked_abs().unwrap_or($int::MAX) }
            pub fn saturating_neg(self) -> $int { self.checked_neg().unwrap_or($int::MAX) }
            pub fn checked_isqrt(self) -> Option<$int> {
                if self < 0 { None } else { Some(self.isqrt()) }
            }

            // with one of the type that has no sign
            pub fn wrapping_add_unsigned(self, other: $unsigned) -> $int;
            pub fn wrapping_sub_unsigned(self, other: $unsigned) -> $int;
            pub fn checked_add_unsigned(self, other: $unsigned) -> Option<$int>;
            pub fn checked_sub_unsigned(self, other: $unsigned) -> Option<$int>;
            pub fn saturating_add_unsigned(self, other: $unsigned) -> $int;
            pub fn saturating_sub_unsigned(self, other: $unsigned) -> $int;
            pub fn overflowing_add_unsigned(self, other: $unsigned) -> ($int, bool);
            pub fn overflowing_sub_unsigned(self, other: $unsigned) -> ($int, bool);
            pub fn strict_add_unsigned(self, other: $unsigned) -> $int {
                fits(self.checked_add_unsigned(other), "add")
            }
            pub fn strict_sub_unsigned(self, other: $unsigned) -> $int {
                fits(self.checked_sub_unsigned(other), "subtract")
            }
            // the same bits, of that type
            pub fn cast_unsigned(self) -> $unsigned { self as $unsigned }
        }
    )* };
}

signed!(i8 u8, i16 u16, i32 u32, i64 u64, i128 u128, isize usize,);

macro_rules! unsigned {
    ($($int:ident $signed:ident,)*) => { $(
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
            pub fn checked_next_power_of_two(self) -> Option<$int> {
                if self.is_power_of_two() { Some(self) } else { (1 as $int).checked_shl(self.bit_width()) }
            }

            pub fn div_ceil(self, other: $int) -> $int {
                let whole = self / other;
                if self % other > 0 { whole + 1 } else { whole }
            }
            pub fn next_multiple_of(self, other: $int) -> $int {
                match self % other {
                    0 => self,
                    over => self + (other - over),
                }
            }
            pub fn checked_next_multiple_of(self, other: $int) -> Option<$int> {
                match self.checked_rem(other)? {
                    0 => Some(self),
                    over => self.checked_add(other - over),
                }
            }

            // with one of the type that has a sign
            pub fn wrapping_add_signed(self, other: $signed) -> $int;
            pub fn wrapping_sub_signed(self, other: $signed) -> $int;
            pub fn checked_add_signed(self, other: $signed) -> Option<$int>;
            pub fn checked_sub_signed(self, other: $signed) -> Option<$int>;
            pub fn saturating_add_signed(self, other: $signed) -> $int;
            pub fn saturating_sub_signed(self, other: $signed) -> $int;
            pub fn overflowing_add_signed(self, other: $signed) -> ($int, bool);
            pub fn overflowing_sub_signed(self, other: $signed) -> ($int, bool);
            pub fn strict_add_signed(self, other: $signed) -> $int {
                fits(self.checked_add_signed(other), "add")
            }
            pub fn strict_sub_signed(self, other: $signed) -> $int {
                fits(self.checked_sub_signed(other), "subtract")
            }
            // how far `other` is below it
            pub fn checked_signed_diff(self, other: $int) -> Option<$signed>;
            // the same bits, of that type
            pub fn cast_signed(self) -> $signed { self as $signed }

            // Sums that are too wide for the type, a part of them at a time:
            // the low part, and what is carried to the next.
            pub fn carrying_add(self, other: $int, carry: bool) -> ($int, bool) {
                let (sum, over) = self.overflowing_add(other);
                let (sum, again) = sum.overflowing_add(carry as $int);
                (sum, over || again)
            }
            pub fn borrowing_sub(self, other: $int, borrow: bool) -> ($int, bool) {
                let (rest, under) = self.overflowing_sub(other);
                let (rest, again) = rest.overflowing_sub(borrow as $int);
                (rest, under || again)
            }
            pub fn carrying_mul(self, other: $int, carry: $int) -> ($int, $int) {
                self.carrying_mul_add(other, carry, 0)
            }
            pub fn carrying_mul_add(self, other: $int, carry: $int, more: $int) -> ($int, $int);
        }
    )* };
}

unsigned!(u8 i8, u16 i16, u32 i32, u64 i64, u128 i128, usize isize,);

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
    pub fn make_ascii_uppercase(&mut self) { *self = self.to_ascii_uppercase(); }
    pub fn make_ascii_lowercase(&mut self) { *self = self.to_ascii_lowercase(); }
    pub fn eq_ignore_ascii_case(&self, other: &u8) -> bool {
        self.to_ascii_lowercase() == other.to_ascii_lowercase()
    }
    pub fn escape_ascii(self) -> crate::ascii::EscapeDefault { crate::ascii::escape_default(self) }
}

// Which integers a float may be cut to with nothing asked. (Rust's own trait
// for it is not one that a program may name yet.)
trait FloatToInt<Int> {}

macro_rules! cut {
    ($float:ident to $($int:ident)*) => { $( impl FloatToInt<$int> for $float {} )* };
}

cut!(f32 to i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize);
cut!(f64 to i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize);

// The kinds of float there are.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FpCategory {
    Nan,
    Infinite,
    Zero,
    Subnormal,
    Normal,
}

// What a float has: with the integer that has the same bits, and how many
// bytes it is.
macro_rules! float {
    ($($float:ident $bits:ident $bytes:literal,)*) => { $(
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
            // in what base it is kept, and how many digits of that it has, and
            // how many of ten it has for sure
            pub const RADIX: u32;
            pub const MANTISSA_DIGITS: u32;
            pub const DIGITS: u32;
            // the exponents that it has, of two and of ten
            pub const MIN_EXP: i32;
            pub const MAX_EXP: i32;
            pub const MIN_10_EXP: i32;
            pub const MAX_10_EXP: i32;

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

            // the nearest whole number: of two that are as near, the even one
            pub fn round_ties_even(self) -> $float {
                let down = self.floor();
                let nearest = match self - down {
                    over if over < 0.5 => down,
                    over if over == 0.5 && down % 2.0 == 0.0 => down,
                    over if over >= 0.5 => down + 1.0,
                    _ => self,
                };
                nearest.copysign(self)
            }

            // what kind of number it is: a subnormal is one so small that
            // some of its places are gone
            pub fn is_subnormal(self) -> bool { self != 0.0 && self.abs() < $float::MIN_POSITIVE }
            pub fn is_normal(self) -> bool { self.is_finite() && self.abs() >= $float::MIN_POSITIVE }
            pub fn classify(self) -> FpCategory {
                if self.is_nan() {
                    FpCategory::Nan
                } else if self.is_infinite() {
                    FpCategory::Infinite
                } else if self == 0.0 {
                    FpCategory::Zero
                } else if self.is_subnormal() {
                    FpCategory::Subnormal
                } else {
                    FpCategory::Normal
                }
            }
            // The next one there is. Away from nought, that is the one whose
            // bits are one more.
            pub fn next_up(self) -> $float {
                if self.is_nan() || self == $float::INFINITY {
                    self
                } else if self == 0.0 {
                    $float::from_bits(1)
                } else if self > 0.0 {
                    $float::from_bits(self.to_bits() + 1)
                } else {
                    $float::from_bits(self.to_bits() - 1)
                }
            }
            pub fn next_down(self) -> $float { -(-self).next_up() }

            pub fn to_be_bytes(self) -> [u8; $bytes] { self.to_bits().to_be_bytes() }
            pub fn to_le_bytes(self) -> [u8; $bytes] { self.to_bits().to_le_bytes() }
            pub fn to_ne_bytes(self) -> [u8; $bytes] { self.to_bits().to_ne_bytes() }
            pub fn from_be_bytes(bytes: [u8; $bytes]) -> $float { $float::from_bits($bits::from_be_bytes(bytes)) }
            pub fn from_le_bytes(bytes: [u8; $bytes]) -> $float { $float::from_bits($bits::from_le_bytes(bytes)) }
            pub fn from_ne_bytes(bytes: [u8; $bytes]) -> $float { $float::from_bits($bits::from_ne_bytes(bytes)) }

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

float!(f32 u32 4, f64 u64 8,);

// A number that is not 0. (It is that number here, and so are what it is
// made of and what is made of it, where nothing is asked.)
#[lisp = "non-zero"]
pub struct NonZero<T>;

// What one may be of. (Rust's own trait for it is not one that a program may
// name yet.)
trait ZeroablePrimitive {}
implement!(ZeroablePrimitive for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize);

impl<T: ZeroablePrimitive> NonZero<T> {
    pub fn new(number: T) -> Option<NonZero<T>>;
    pub unsafe fn new_unchecked(number: T) -> NonZero<T>;
    pub fn get(self) -> T;
}

// The one that NUMBER is known to be.
macro_rules! not_zero {
    ($number:expr) => { unsafe { NonZero::new_unchecked($number) } };
}

// What one of any integer has, with its name of its own.
macro_rules! non_zero {
    ($($name:ident $int:ident)*) => { $(
        pub type $name = NonZero<$int>;

        impl NonZero<$int> {
            pub const MIN: NonZero<$int>;
            pub const MAX: NonZero<$int>;
            pub const BITS: u32;

            pub fn leading_zeros(self) -> u32 { self.get().leading_zeros() }
            pub fn trailing_zeros(self) -> u32 { self.get().trailing_zeros() }
            pub fn count_ones(self) -> NonZero<u32> { not_zero!(self.get().count_ones()) }
            pub fn checked_mul(self, other: NonZero<$int>) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_mul(other.get())?)
            }
            pub fn saturating_mul(self, other: NonZero<$int>) -> NonZero<$int> {
                not_zero!(self.get().saturating_mul(other.get()))
            }
            pub fn checked_pow(self, exponent: u32) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_pow(exponent)?)
            }
            pub fn saturating_pow(self, exponent: u32) -> NonZero<$int> {
                not_zero!(self.get().saturating_pow(exponent))
            }
        }

        impl From<NonZero<$int>> for $int {}
        impl TryFrom<$int> for NonZero<$int> { type Error = TryFromIntError; }
        impl FromStr for NonZero<$int> { type Err = ParseIntError; }
        impl BitOr for NonZero<$int> { type Output = NonZero<$int>; }
        impl BitOr<$int> for NonZero<$int> { type Output = NonZero<$int>; }
        impl BitOr<NonZero<$int>> for $int { type Output = NonZero<$int>; }
        impl BitOrAssign for NonZero<$int> {}
        impl BitOrAssign<$int> for NonZero<$int> {}
        implement!(Display, Debug, Binary, Octal, LowerHex, UpperHex, LowerExp, UpperExp, Clone, Copy,
                   PartialEq, Eq, PartialOrd, Ord, Hash for NonZero<$int>);
    )* };
}
non_zero!(NonZeroU8 u8 NonZeroU16 u16 NonZeroU32 u32 NonZeroU64 u64 NonZeroU128 u128
          NonZeroUsize usize NonZeroI8 i8 NonZeroI16 i16 NonZeroI32 i32 NonZeroI64 i64
          NonZeroI128 i128 NonZeroIsize isize);

macro_rules! non_zero_unsigned {
    ($($int:ident)*) => { $(
        impl NonZero<$int> {
            pub fn checked_add(self, other: $int) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_add(other)?)
            }
            pub fn saturating_add(self, other: $int) -> NonZero<$int> {
                not_zero!(self.get().saturating_add(other))
            }
            pub fn checked_next_power_of_two(self) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_next_power_of_two()?)
            }
            pub fn is_power_of_two(self) -> bool { self.get().is_power_of_two() }
            pub fn ilog2(self) -> u32 { self.get().ilog2() }
            pub fn ilog10(self) -> u32 { self.get().ilog10() }
        }

        // (there is no dividing by 0 to be had)
        impl Div<NonZero<$int>> for $int { type Output = $int; }
        impl Rem<NonZero<$int>> for $int { type Output = $int; }
        impl DivAssign<NonZero<$int>> for $int {}
        impl RemAssign<NonZero<$int>> for $int {}
    )* };
}
non_zero_unsigned!(u8 u16 u32 u64 u128 usize);

macro_rules! non_zero_signed {
    ($($int:ident $unsigned:ident)*) => { $(
        impl NonZero<$int> {
            pub fn abs(self) -> NonZero<$int> { not_zero!(self.get().abs()) }
            pub fn checked_abs(self) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_abs()?)
            }
            pub fn saturating_abs(self) -> NonZero<$int> { not_zero!(self.get().saturating_abs()) }
            pub fn wrapping_abs(self) -> NonZero<$int> { not_zero!(self.get().wrapping_abs()) }
            pub fn unsigned_abs(self) -> NonZero<$unsigned> { not_zero!(self.get().unsigned_abs()) }
            pub fn is_positive(self) -> bool { self.get() > 0 }
            pub fn is_negative(self) -> bool { self.get() < 0 }
            pub fn checked_neg(self) -> Option<NonZero<$int>> {
                NonZero::new(self.get().checked_neg()?)
            }
            pub fn wrapping_neg(self) -> NonZero<$int> { not_zero!(self.get().wrapping_neg()) }
        }

        impl Neg for NonZero<$int> { type Output = NonZero<$int>; }
        impl Neg for &NonZero<$int> { type Output = NonZero<$int>; }
    )* };
}
non_zero_signed!(i8 u8 i16 u16 i32 u32 i64 u64 i128 u128 isize usize);

// From one that it holds every number of, and tried From the others.
macro_rules! non_zero_from {
    ($($from:ident => $($to:ident),+;)*) => { $($(
        impl From<NonZero<$from>> for NonZero<$to> {}
    )+)* };
}
macro_rules! non_zero_tried_from {
    ($($from:ident => $($to:ident),+;)*) => { $($(
        impl TryFrom<NonZero<$from>> for NonZero<$to> { type Error = TryFromIntError; }
    )+)* };
}
non_zero_from! {
    u8 => u16, u32, u64, u128, usize, i16, i32, i64, i128, isize;
    u16 => u32, u64, u128, usize, i32, i64, i128;
    u32 => u64, u128, i64, i128;
    u64 => u128, i128;
    i8 => i16, i32, i64, i128, isize;
    i16 => i32, i64, i128, isize;
    i32 => i64, i128;
    i64 => i128;
}
non_zero_tried_from! {
    u8 => i8;
    u16 => u8, i8, i16, isize;
    u32 => u8, u16, usize, i8, i16, i32, isize;
    u64 => u8, u16, u32, usize, i8, i16, i32, i64, isize;
    u128 => u8, u16, u32, u64, usize, i8, i16, i32, i64, i128, isize;
    usize => u8, u16, u32, u64, u128, i8, i16, i32, i64, i128, isize;
    i8 => u8, u16, u32, u64, u128, usize;
    i16 => u8, u16, u32, u64, u128, usize, i8;
    i32 => u8, u16, u32, u64, u128, usize, i8, i16, isize;
    i64 => u8, u16, u32, u64, u128, usize, i8, i16, i32, isize;
    i128 => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, isize;
    isize => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128;
}
