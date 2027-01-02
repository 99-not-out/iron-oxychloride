// std::cmp: what is equal to what, and what comes before what.

use crate::fmt::Debug;
use crate::hash::Hash;

#[diagnostic::on_unimplemented(
    message = "can't compare `{Self}` with `{Rhs}`",
    label = "no implementation for `{Self} == {Rhs}`"
)]
pub trait PartialEq<Rhs = Self> {
    fn eq(&self, other: &Rhs) -> bool;
    fn ne(&self, other: &Rhs) -> bool { !self.eq(other) }
}
pub trait Eq: PartialEq {}
#[diagnostic::on_unimplemented(
    message = "can't compare `{Self}` with `{Rhs}`",
    label = "no implementation for `{Self} < {Rhs}` and `{Self} > {Rhs}`"
)]
pub trait PartialOrd<Rhs = Self>: PartialEq<Rhs> {
    fn partial_cmp(&self, other: &Rhs) -> Option<Ordering>;
    fn lt(&self, other: &Rhs) -> bool { self.partial_cmp(other) == Some(Ordering::Less) }
    fn le(&self, other: &Rhs) -> bool {
        match self.partial_cmp(other) {
            Some(Ordering::Less) | Some(Ordering::Equal) => true,
            _ => false,
        }
    }
    fn gt(&self, other: &Rhs) -> bool { self.partial_cmp(other) == Some(Ordering::Greater) }
    fn ge(&self, other: &Rhs) -> bool {
        match self.partial_cmp(other) {
            Some(Ordering::Greater) | Some(Ordering::Equal) => true,
            _ => false,
        }
    }
}
pub trait Ord: Eq + PartialOrd {
    fn cmp(&self, other: &Self) -> Ordering;
    #[provided]
    fn max(self, other: Self) -> Self;
    #[provided]
    fn min(self, other: Self) -> Self;
    #[provided]
    fn clamp(self, low: Self, high: Self) -> Self;
}

#[lisp = "ordering"]
pub enum Ordering {
    Less = -1,
    Equal = 0,
    Greater = 1,
}

impl Ordering {
    #[lisp = "ordering-reverse"]
    pub fn reverse(self) -> Ordering;
    pub fn then(self, next: Ordering) -> Ordering;
    pub fn then_with<F: FnOnce() -> Ordering>(self, next: F) -> Ordering;
    pub fn is_eq(self) -> bool;
    pub fn is_ne(self) -> bool;
    pub fn is_lt(self) -> bool;
    pub fn is_gt(self) -> bool;
    pub fn is_le(self) -> bool;
    pub fn is_ge(self) -> bool;
}

// (What is not ordinary about `Reverse<T>` is its order: see
// REVERSED-ORDER-FORM.)
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub struct Reverse<T>(pub T);

implement!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for Ordering);

// ---- numbers, bool, char, the unit, text

implement!(PartialEq, Eq, PartialOrd, Ord
           for i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize, bool, char, (), str);
implement!(PartialEq, PartialOrd for f32, f64);

// ---- references

impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&B> for &A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&mut B> for &mut A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&mut B> for &A {}
impl<A: ?Sized + PartialEq<B>, B: ?Sized> PartialEq<&B> for &mut A {}
impl<A: ?Sized + Eq> Eq for &A {}
impl<A: ?Sized + Eq> Eq for &mut A {}
impl<A: ?Sized + PartialOrd<B>, B: ?Sized> PartialOrd<&B> for &A {}
impl<A: ?Sized + PartialOrd<B>, B: ?Sized> PartialOrd<&mut B> for &mut A {}
impl<A: ?Sized + Ord> Ord for &A {}
impl<A: ?Sized + Ord> Ord for &mut A {}

// ---- slices and arrays, each with its own kind and with the other

impl<T: PartialEq<U>, U> PartialEq<[U]> for [T] {}
impl<T: Eq> Eq for [T] {}
impl<T: PartialOrd> PartialOrd for [T] {}
impl<T: Ord> Ord for [T] {}

impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for [T; N] {}
impl<T: Eq, const N: usize> Eq for [T; N] {}
impl<T: PartialOrd, const N: usize> PartialOrd for [T; N] {}
impl<T: Ord, const N: usize> Ord for [T; N] {}

impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&[U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<&mut [U]> for [T; N] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for [T] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for &[T] {}
impl<T: PartialEq<U>, U, const N: usize> PartialEq<[U; N]> for &mut [T] {}

// ---- tuples and functions

tuples!(PartialEq, Eq, PartialOrd, Ord);
functions!(PartialEq, Eq, PartialOrd, Ord);

pub fn max<T: Ord>(a: T, b: T) -> T;
pub fn min<T: Ord>(a: T, b: T) -> T;

// What the library says in Rust (docs/adr/0026): the greater of two as
// `compare` has it, which is the second where it has them equal; and the
// less, which is then the first.
pub fn max_by<T, F: FnOnce(&T, &T) -> Ordering>(first: T, second: T, compare: F) -> T {
    match compare(&first, &second) {
        Ordering::Greater => first,
        _ => second,
    }
}

pub fn min_by<T, F: FnOnce(&T, &T) -> Ordering>(first: T, second: T, compare: F) -> T {
    match compare(&first, &second) {
        Ordering::Greater => second,
        _ => first,
    }
}

pub fn max_by_key<T, F: FnMut(&T) -> K, K: Ord>(a: T, b: T, mut key: F) -> T {
    if key(&b) < key(&a) { a } else { b }
}
pub fn min_by_key<T, F: FnMut(&T) -> K, K: Ord>(a: T, b: T, mut key: F) -> T {
    if key(&b) < key(&a) { b } else { a }
}
