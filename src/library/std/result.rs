// std::result

use crate::fmt::Debug;
use crate::hash::Hash;
use crate::iter::{Product, Sum};
use crate::ops::Deref;

#[lisp = "result"]
pub enum Result<T, E> {
    Ok(T),
    Err(E),
}

of_both!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash of Result);

// all that the Oks hold, summed, multiplied or gathered; or the first Err
impl<T: Sum<U>, U, E> Sum<Result<U, E>> for Result<T, E> {}
impl<T: Product<U>, U, E> Product<Result<U, E>> for Result<T, E> {}
impl<A, E, V: FromIterator<A>> FromIterator<Result<A, E>> for Result<V, E> {}

impl<T, E> Result<T, E> {
    // which of the two it is
    pub fn is_ok(&self) -> bool;
    pub fn is_err(&self) -> bool;
    pub fn is_ok_and<F: FnOnce(T) -> bool>(self, passes: F) -> bool;
    pub fn is_err_and<F: FnOnce(E) -> bool>(self, passes: F) -> bool;

    // one of the two, where it is that one
    pub fn ok(self) -> Option<T>;
    pub fn err(self) -> Option<E>;

    // references to what it holds
    pub fn as_ref(&self) -> Result<&T, &E>;

    // the value, or a panic that shows the error; and the other way about
    pub fn unwrap(self) -> T
    where
        E: Debug;
    pub fn expect(self, message: &str) -> T
    where
        E: Debug;
    pub fn unwrap_err(self) -> E
    where
        T: Debug;

    // the value, or something in its place
    pub fn unwrap_or(self, otherwise: T) -> T;
    pub fn unwrap_or_else<F: FnOnce(E) -> T>(self, make: F) -> T;
    pub fn unwrap_or_default(self) -> T
    where
        T: Default;

    // something made of the value, or of the error
    pub fn map<U, F: FnOnce(T) -> U>(self, change: F) -> Result<U, E>;
    pub fn map_err<F, O: FnOnce(E) -> F>(self, change: O) -> Result<T, F>;
    pub fn map_or<U, F: FnOnce(T) -> U>(self, otherwise: U, change: F) -> U;
    pub fn map_or_else<U, D: FnOnce(E) -> U, F: FnOnce(T) -> U>(self, mend: D, change: F) -> U;
    pub fn and_then<U, F: FnOnce(T) -> Result<U, E>>(self, next: F) -> Result<U, E>;

    // What the library says of a Result in Rust (docs/adr/0026).

    // An Ok as it is; and of an Err, what `mend` makes of the error.
    pub fn or_else<F, O: FnOnce(E) -> Result<T, F>>(self, mend: O) -> Result<T, F> {
        match self {
            Ok(value) => Ok(value),
            Err(error) => mend(error),
        }
    }
}

// what the value dereferences to, and the error as it is
impl<T: Deref, E> Result<T, E> {
    pub fn as_deref(&self) -> Result<&T::Target, &E>;
}

// a value that may not be there, as a Result that may not be there
impl<T, E> Result<Option<T>, E> {
    #[lisp = "result-transpose"]
    pub fn transpose(self) -> Option<Result<T, E>>;
}

iterators!(Iter, IntoIter);
unsupported! { type IterMut; }
