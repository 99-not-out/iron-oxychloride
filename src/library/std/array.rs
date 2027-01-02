// std::array: what an array has and a slice has not; and what goes wrong when
// an array is made of a row that is not as long.

use crate::error::Error;
use crate::fmt::{Debug, Display};

#[lisp = "try-from-slice-error"]
pub struct TryFromSliceError;

implement!(Display, Debug, Clone, Copy for TryFromSliceError);
implement!(Error for TryFromSliceError);

// each element made of its place
pub fn from_fn<T, const N: usize, F: FnMut(usize) -> T>(make: F) -> [T; N];
pub fn from_ref<T>(one: &T) -> &[T; 1];

// what `into_iter` makes of an array: every iterator is of one type here, and
// how many are left in it is no part of that
pub type IntoIter<T, const N: usize> = crate::vec::IntoIter<T>;

pub fn repeat<T: Clone, const N: usize>(one: T) -> [T; N] {
    from_fn(|_| one.clone())
}

unsupported! { fn from_mut; }

impl<T, const N: usize> [T; N] {
    pub fn as_slice(&self) -> &[T];
    pub fn as_mut_slice(&mut self) -> &mut [T];
    pub fn each_ref(&self) -> [&T; N];
    pub fn each_mut(&mut self) -> [&mut T; N];
    pub fn map<F: FnMut(T) -> U, U>(self, f: F) -> [U; N];
}
