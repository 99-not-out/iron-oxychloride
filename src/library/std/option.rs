// std::option

use crate::fmt::Debug;
use crate::hash::Hash;
use crate::iter::{Product, Sum};
use crate::ops::{Deref, DerefMut};
use crate::pin::Pin;

#[lisp = "option"]
pub enum Option<T> {
    None,
    Some(T),
}

lifted!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash of Option);
impl<T> Default for Option<T> {}
holding!(Option);

// all that the Somes hold, summed, multiplied or gathered; or the first None
impl<T: Sum<U>, U> Sum<Option<U>> for Option<T> {}
impl<T: Product<U>, U> Product<Option<U>> for Option<T> {}
impl<A, V: FromIterator<A>> FromIterator<Option<A>> for Option<V> {}

// What an Option has (docs/adr/0025). What a call of each becomes is said
// in Lisp, in src/library/builtins.lisp, or is the function of the runtime's
// that is named here.
impl<T> Option<T> {
    pub fn is_some(&self) -> bool;
    pub fn is_none(&self) -> bool;
    pub fn is_some_and<F: FnOnce(T) -> bool>(self, passes: F) -> bool;

    pub fn as_ref(&self) -> Option<&T>;
    pub fn as_mut(&mut self) -> Option<&mut T>;
    pub fn iter(&self) -> impl Iterator<Item = &T> + '_;

    pub fn unwrap(self) -> T;
    pub fn expect(self, message: &str) -> T;
    pub fn unwrap_or(self, otherwise: T) -> T;
    pub fn unwrap_or_else<F: FnOnce() -> T>(self, make: F) -> T;
    pub fn unwrap_or_default(self) -> T
    where
        T: Default;

    #[lisp = "option-map"]
    pub fn map<U, F: FnOnce(T) -> U>(self, change: F) -> Option<U>;
    pub fn map_or<U, F: FnOnce(T) -> U>(self, otherwise: U, change: F) -> U;
    pub fn map_or_else<U, D: FnOnce() -> U, F: FnOnce(T) -> U>(self, make: D, change: F) -> U;
    #[lisp = "option-and-then"]
    pub fn and_then<U, F: FnOnce(T) -> Option<U>>(self, next: F) -> Option<U>;
    pub fn filter<P: FnOnce(&T) -> bool>(self, keep: P) -> Option<T>;

    pub fn ok_or<E>(self, error: E) -> Result<T, E>;
    pub fn ok_or_else<E, F: FnOnce() -> E>(self, make: F) -> Result<T, E>;

    pub fn and<U>(self, other: Option<U>) -> Option<U>;
    pub fn or(self, other: Option<T>) -> Option<T>;
    pub fn or_else<F: FnOnce() -> Option<T>>(self, make: F) -> Option<T>;
    pub fn xor(self, other: Option<T>) -> Option<T>;
    pub fn zip<U>(self, other: Option<U>) -> Option<(T, U)>;

    #[lisp = "option-take"]
    pub fn take(&mut self) -> Option<T>;
    #[lisp = "option-replace"]
    pub fn replace(&mut self, value: T) -> Option<T>;
    pub fn insert(&mut self, value: T) -> &mut T;
    pub fn get_or_insert(&mut self, value: T) -> &mut T;
    pub fn get_or_insert_with<F: FnOnce() -> T>(&mut self, make: F) -> &mut T;
}

// (the bound is the impl's here, and not the method's as Rust's library has
// it: rustc says of a type that has not the bound what it says of an impl
// that does not fit, E0599)
impl<T: Deref> Option<T> {
    pub fn as_deref(&self) -> Option<&T::Target> {
        self.as_ref().map(|value| value.deref())
    }
}

impl<T: DerefMut> Option<T> {
    pub fn as_deref_mut(&mut self) -> Option<&mut T::Target> {
        self.as_mut().map(|value| value.deref_mut())
    }
}

impl<T> Option<&T> {
    pub fn copied(self) -> Option<T>
    where
        T: Copy;
    pub fn cloned(self) -> Option<T>
    where
        T: Clone;
}

impl<T> Option<&mut T> {
    pub fn copied(self) -> Option<T>
    where
        T: Copy;
    pub fn cloned(self) -> Option<T>
    where
        T: Clone;
}

impl<T> Option<Option<T>> {
    pub fn flatten(self) -> Option<T>;
}

impl<T, E> Option<Result<T, E>> {
    #[lisp = "option-transpose"]
    pub fn transpose(self) -> Result<Option<T>, E>;
}

// What the library says of an Option in Rust (docs/adr/0026).
impl<T> Option<T> {
    // Is it None, or does what it holds pass?
    pub fn is_none_or<F: FnOnce(T) -> bool>(self, passes: F) -> bool {
        match self {
            None => true,
            Some(held) => passes(held),
        }
    }

    // What it holds, taken out of it, where that is wanted: None is left
    // behind. What is not wanted stays, as `wanted` has left it.
    pub fn take_if<P: FnOnce(&mut T) -> bool>(&mut self, wanted: P) -> Option<T> {
        let taking = match self.as_mut() {
            Some(held) => wanted(held),
            None => false,
        };
        if taking { self.take() } else { None }
    }

    // (that there is one is looked at all the same)
    pub unsafe fn unwrap_unchecked(self) -> T {
        match self {
            Some(value) => value,
            None => panic!("`unwrap_unchecked` of `None`"),
        }
    }

    // It as it is, once what it holds has been looked at.
    pub fn inspect<F: FnOnce(&T)>(self, look: F) -> Option<T> {
        if let Some(held) = &self {
            look(held);
        }
        self
    }
    pub fn iter_mut(&mut self) -> IterMut<'_, T> { self.as_mut().into_iter() }
    pub fn map_or_default<U: Default, F: FnOnce(T) -> U>(self, change: F) -> U {
        match self {
            Some(held) => change(held),
            None => U::default(),
        }
    }
    pub fn get_or_insert_default(&mut self) -> &mut T
    where
        T: Default,
    {
        self.get_or_insert_with(T::default)
    }
    pub fn as_pin_ref(self: Pin<&Self>) -> Option<Pin<&T>> {
        self.get_ref().as_ref().map(|held| unsafe { Pin::new_unchecked(held) })
    }
    pub fn as_pin_mut(self: Pin<&mut Self>) -> Option<Pin<&mut T>> {
        unsafe { self.get_unchecked_mut().as_mut().map(|held| Pin::new_unchecked(held)) }
    }
    // (a row of the one, or of none)
    #[lisp = "option-as-slice"]
    pub fn as_slice(&self) -> &[T];
}

impl<A, B> Option<(A, B)> {
    pub fn unzip(self) -> (Option<A>, Option<B>) {
        match self {
            Some((first, second)) => (Some(first), Some(second)),
            None => (None, None),
        }
    }
}

iterators! {
    Iter<'a, T> of &'a T;
    IterMut<'a, T> of &'a mut T;
    IntoIter<T> of T;
}
