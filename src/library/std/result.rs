// std::result

use crate::fmt::Debug;
use crate::hash::Hash;
use crate::iter::{Product, Sum};
use crate::ops::{Deref, DerefMut};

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
    // (that it is the other one is looked at all the same)
    pub unsafe fn unwrap_unchecked(self) -> T {
        match self {
            Ok(value) => value,
            Err(_) => panic!("`unwrap_unchecked` of an `Err`"),
        }
    }
    pub unsafe fn unwrap_err_unchecked(self) -> E {
        match self {
            Ok(_) => panic!("`unwrap_err_unchecked` of an `Ok`"),
            Err(error) => error,
        }
    }
    pub fn and<U>(self, other: Result<U, E>) -> Result<U, E> {
        match self {
            Ok(_) => other,
            Err(error) => Err(error),
        }
    }
    pub fn or<F>(self, other: Result<T, F>) -> Result<T, F> {
        match self {
            Ok(value) => Ok(value),
            Err(_) => other,
        }
    }
    pub fn map_or_default<U: Default, F: FnOnce(T) -> U>(self, change: F) -> U {
        match self {
            Ok(value) => change(value),
            Err(_) => U::default(),
        }
    }
    pub fn expect_err(self, message: &str) -> E
    where
        T: Debug,
    {
        match self {
            Ok(value) => panic!("{message}: {value:?}"),
            Err(error) => error,
        }
    }

    // It as it is, once the value, or the error, has been looked at.
    pub fn inspect<F: FnOnce(&T)>(self, look: F) -> Result<T, E> {
        if let Ok(value) = &self {
            look(value);
        }
        self
    }
    pub fn inspect_err<F: FnOnce(&E)>(self, look: F) -> Result<T, E> {
        if let Err(error) = &self {
            look(error);
        }
        self
    }

    pub fn as_mut(&mut self) -> Result<&mut T, &mut E> {
        match self {
            Ok(value) => Ok(value),
            Err(error) => Err(error),
        }
    }
    // the value, if it has one, as the one thing to go through
    pub fn iter(&self) -> Iter<'_, T> { self.as_ref().ok().into_iter() }
    pub fn iter_mut(&mut self) -> IterMut<'_, T> { self.as_mut().ok().into_iter() }
}

impl<T, E> Result<Result<T, E>, E> {
    pub fn flatten(self) -> Result<T, E> {
        match self {
            Ok(inner) => inner,
            Err(error) => Err(error),
        }
    }
}

// a value of its own, from one that is lent
impl<T, E> Result<&T, E> {
    pub fn copied(self) -> Result<T, E>
    where
        T: Copy,
    {
        self.map(|value| *value)
    }
    pub fn cloned(self) -> Result<T, E>
    where
        T: Clone,
    {
        self.map(|value| value.clone())
    }
}
impl<T, E> Result<&mut T, E> {
    pub fn copied(self) -> Result<T, E>
    where
        T: Copy,
    {
        self.map(|value| *value)
    }
    pub fn cloned(self) -> Result<T, E>
    where
        T: Clone,
    {
        self.map(|value| value.clone())
    }
}

// what the value dereferences to, and the error as it is
impl<T: Deref, E> Result<T, E> {
    pub fn as_deref(&self) -> Result<&T::Target, &E> {
        self.as_ref().map(|value| value.deref())
    }
}
impl<T: DerefMut, E> Result<T, E> {
    pub fn as_deref_mut(&mut self) -> Result<&mut T::Target, &mut E> {
        self.as_mut().map(|value| value.deref_mut())
    }
}

// a value that may not be there, as a Result that may not be there
impl<T, E> Result<Option<T>, E> {
    #[lisp = "result-transpose"]
    pub fn transpose(self) -> Option<Result<T, E>>;
}

iterators! {
    Iter<'a, T> of &'a T;
    IterMut<'a, T> of &'a mut T;
    IntoIter<T> of T;
}
