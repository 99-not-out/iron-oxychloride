// std::convert: one thing made from another, and read as another.

use crate::array::TryFromSliceError;
use crate::char::{CharTryFromError, TryFromCharError};
use crate::num::TryFromIntError;

pub trait From<T> { #[conversion] fn from(value: T) -> Self; }
pub trait Into<T>: Sized { #[conversion] fn into(self) -> T; }
pub trait TryFrom<T> { type Error; #[conversion] fn try_from(value: T) -> Result<Self, Self::Error>; }
pub trait TryInto<T>: Sized { type Error; #[conversion] fn try_into(self) -> Result<T, Self::Error>; }
pub trait AsRef<T: ?Sized> { fn as_ref(&self) -> &T; }
pub trait AsMut<T: ?Sized> { fn as_mut(&mut self) -> &mut T; }

// The error of what cannot fail: it is `!` here.
#[lisp = "never"]
pub enum Infallible {}

// Anything is made From itself; what a thing is made From is made Into it;
// and what can be made can be tried, and does not fail.
impl<T> From<T> for T {}
impl<T, U: From<T>> Into<U> for T {}
impl<T, U: Into<T>> TryFrom<U> for T { type Error = Infallible; }
impl<T, U: TryFrom<T>> TryInto<U> for T { type Error = U::Error; }

// A number From one that it holds every value of, and From a bool; a char
// and the numbers that hold one.
macro_rules! made_from {
    ($from:ty => $($to:ty),+) => {$(
        impl From<$from> for $to {}
    )+};
}
made_from!(u8 => u16, u32, u64, u128, usize, i16, i32, i64, i128, isize, f32, f64, char);
made_from!(u16 => u32, u64, u128, usize, i32, i64, i128, f32, f64);
made_from!(u32 => u64, u128, i64, i128, f64);
made_from!(u64 => u128, i128);
made_from!(i8 => i16, i32, i64, i128, isize, f32, f64);
made_from!(i16 => i32, i64, i128, isize, f32, f64);
made_from!(i32 => i64, i128, f64);
made_from!(i64 => i128);
made_from!(f32 => f64);
made_from!(bool => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128, isize, f32, f64);
made_from!(char => u32, u64, u128);

// And tried From one that it may not hold: a number, and a bool.
macro_rules! tried_from {
    ($from:ty => $($to:ty),+) => {$(
        impl TryFrom<$from> for $to { type Error = TryFromIntError; }
    )+};
}
tried_from!(u8 => i8, bool);
tried_from!(u16 => u8, i8, i16, isize, bool);
tried_from!(u32 => u8, u16, usize, i8, i16, i32, isize, bool);
tried_from!(u64 => u8, u16, u32, usize, i8, i16, i32, i64, isize, bool);
tried_from!(u128 => u8, u16, u32, u64, usize, i8, i16, i32, i64, i128, isize, bool);
tried_from!(usize => u8, u16, u32, u64, u128, i8, i16, i32, i64, i128, isize);
tried_from!(i8 => u8, u16, u32, u64, u128, usize, bool);
tried_from!(i16 => u8, u16, u32, u64, u128, usize, i8, bool);
tried_from!(i32 => u8, u16, u32, u64, u128, usize, i8, i16, isize, bool);
tried_from!(i64 => u8, u16, u32, u64, u128, usize, i8, i16, i32, isize, bool);
tried_from!(i128 => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, isize, bool);
tried_from!(isize => u8, u16, u32, u64, u128, usize, i8, i16, i32, i64, i128);

// A char is tried From a number that may be no char, and a small number
// From a char that may be too far on.
impl TryFrom<u32> for char { type Error = CharTryFromError; }
impl TryFrom<char> for u8 { type Error = TryFromCharError; }
impl TryFrom<char> for u16 { type Error = TryFromCharError; }
impl TryFrom<char> for usize { type Error = TryFromCharError; }

// An array is tried From a row, which may not be as long.
impl<T: Copy, const N: usize> TryFrom<&[T]> for [T; N] { type Error = TryFromSliceError; }
impl<T: Copy, const N: usize> TryFrom<&mut [T]> for [T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<&[T]> for &[T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<&mut [T]> for &mut [T; N] { type Error = TryFromSliceError; }
impl<T, const N: usize> TryFrom<Vec<T>> for [T; N] { type Error = Vec<T>; }
impl<T, const N: usize> TryFrom<Vec<T>> for Box<[T; N]> { type Error = Vec<T>; }
impl<T, const N: usize> TryFrom<Box<[T]>> for Box<[T; N]> { type Error = Box<[T]>; }

// ---- what can be read as what

impl<T: ?Sized + AsRef<U>, U: ?Sized> AsRef<U> for &T {}
impl<T: ?Sized + AsRef<U>, U: ?Sized> AsRef<U> for &mut T {}
impl<T: ?Sized + AsMut<U>, U: ?Sized> AsMut<U> for &mut T {}
impl AsRef<str> for str {}
impl AsMut<str> for str {}
impl AsRef<[u8]> for str {}
impl<T> AsRef<[T]> for [T] {}
impl<T, const N: usize> AsRef<[T]> for [T; N] {}
impl<T> AsMut<[T]> for [T] {}
impl<T, const N: usize> AsMut<[T]> for [T; N] {}

pub fn identity<T>(given: T) -> T { given }
