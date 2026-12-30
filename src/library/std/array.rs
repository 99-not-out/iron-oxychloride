// std::array: what an array has and a slice has not; and what goes wrong when
// an array is made of a row that is not as long.

use crate::error::Error;
use crate::fmt::{Debug, Display};

#[lisp = "try-from-slice-error"]
pub struct TryFromSliceError;

implement!(Display, Debug, Clone, Copy for TryFromSliceError);
implement!(Error for TryFromSliceError);

unsupported! { type IntoIter; fn from_fn, from_mut, from_ref, repeat; }

impl<T, const N: usize> [T; N] {
    pub fn as_slice(&self) -> &[T];
    pub fn map<F: FnMut(T) -> U, U>(self, f: F) -> [U; N];
}
