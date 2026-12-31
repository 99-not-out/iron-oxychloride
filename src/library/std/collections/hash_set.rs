// std::collections::hash_set

use crate::borrow::Borrow;
use crate::collections::TryReserveError;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::{BitAnd, BitOr, BitXor, Sub};

#[lisp = "hash-set"]
pub struct HashSet<T>;

// What asks nothing of what it holds,
impl<T> HashSet<T> {
    pub fn new() -> HashSet<T>;
    pub fn with_capacity(most: usize) -> HashSet<T>;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "hash-map-keys"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    #[lisp = "hash-set-drain"]
    pub fn drain(&mut self) -> impl Iterator<Item = T> + '_;
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F);
    pub fn extract_if<F: FnMut(&T) -> bool>(&mut self, passes: F) -> ExtractIf<'_, T, F>;
    pub fn clear(&mut self);
    #[lisp = "table-capacity"]
    pub fn capacity(&self) -> usize;
}

// and what finds it by its hash.
impl<T: Eq + Hash> HashSet<T> {
    pub fn insert(&mut self, item: T) -> bool;
    #[lisp = "hash-set-replace"]
    pub fn replace(&mut self, item: T) -> Option<T>;

    // (by a reference to whatever it lends itself as)
    #[lisp = "hash-map-contains-key"]
    pub fn contains<Q: Eq + Hash + ?Sized>(&self, wanted: &Q) -> bool
    where
        T: Borrow<Q>;
    #[lisp = "hash-map-get"]
    pub fn get<Q: Eq + Hash + ?Sized>(&self, wanted: &Q) -> Option<&T>
    where
        T: Borrow<Q>;
    pub fn remove<Q: Eq + Hash + ?Sized>(&mut self, wanted: &Q) -> bool
    where
        T: Borrow<Q>;
    #[lisp = "hash-set-take"]
    pub fn take<Q: Eq + Hash + ?Sized>(&mut self, wanted: &Q) -> Option<T>
    where
        T: Borrow<Q>;

    // two sets
    #[lisp = "hash-set-union"]
    pub fn union<'a>(&'a self, other: &'a HashSet<T>) -> impl Iterator<Item = &'a T>;
    #[lisp = "hash-set-intersection"]
    pub fn intersection<'a>(&'a self, other: &'a HashSet<T>) -> impl Iterator<Item = &'a T>;
    #[lisp = "hash-set-difference"]
    pub fn difference<'a>(&'a self, other: &'a HashSet<T>) -> impl Iterator<Item = &'a T>;
    #[lisp = "hash-set-symmetric-difference"]
    pub fn symmetric_difference<'a>(&'a self, other: &'a HashSet<T>)
        -> impl Iterator<Item = &'a T>;
    #[lisp = "hash-set-subset-p"]
    pub fn is_subset(&self, other: &HashSet<T>) -> bool;
    pub fn is_superset(&self, other: &HashSet<T>) -> bool;
    #[lisp = "hash-set-disjoint-p"]
    pub fn is_disjoint(&self, other: &HashSet<T>) -> bool;

    pub fn reserve(&mut self, more: usize);
    pub fn try_reserve(&mut self, more: usize) -> Result<(), TryReserveError>;
    pub fn shrink_to_fit(&mut self);
    pub fn shrink_to(&mut self, least: usize);
}

impl<T: Debug> Debug for HashSet<T> {}
impl<T: Clone> Clone for HashSet<T> {}
impl<T> Default for HashSet<T> {}
impl<T: Eq + Hash> PartialEq for HashSet<T> {}
impl<T: Eq + Hash> Eq for HashSet<T> {}
impl<T: Eq + Hash, const N: usize> From<[T; N]> for HashSet<T> {}
impl<T: Eq + Hash> Extend<T> for HashSet<T> {}
impl<T: Eq + Hash + Copy> Extend<&T> for HashSet<T> {}
impl<T: Eq + Hash> FromIterator<T> for HashSet<T> {}

// two sets, each behind a `&`, make a third
macro_rules! of_hash_sets {
    ($($trait:ident),+) => {$(
        impl<T: Eq + Hash + Clone> $trait<&HashSet<T>> for &HashSet<T> { type Output = HashSet<T>; }
    )+};
}
of_hash_sets!(BitOr, BitAnd, BitXor, Sub);

iterators! {
    Iter<'a, T> of &'a T;
    IntoIter<T> of T;
    Drain<'a, T> of T;
    Difference<'a, T, S> of &'a T;
    Intersection<'a, T, S> of &'a T;
    SymmetricDifference<'a, T, S> of &'a T;
    Union<'a, T, S> of &'a T;
    ExtractIf<'a, T, F> of T;
}
