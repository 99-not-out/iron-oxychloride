// std::collections::btree_set

use crate::borrow::Borrow;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::{BitAnd, BitOr, BitXor, RangeBounds, Sub};

#[lisp = "btree-set"]
pub struct BTreeSet<T>;

// What finds its way by the order of what it holds asks for one.
impl<T> BTreeSet<T> {
    pub fn new() -> BTreeSet<T>;

    #[lisp = "sorted-count"]
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "hash-map-keys"]
    pub fn iter(&self) -> impl Iterator<Item = &T>;
    pub fn clear(&mut self);

    pub fn insert(&mut self, item: T) -> bool
    where
        T: Ord;
    #[lisp = "hash-set-replace"]
    pub fn replace(&mut self, item: T) -> Option<T>
    where
        T: Ord;

    // (by a reference to whatever it lends itself as)
    #[lisp = "hash-map-contains-key"]
    pub fn contains<Q: Ord + ?Sized>(&self, wanted: &Q) -> bool
    where
        T: Borrow<Q> + Ord;
    #[lisp = "hash-map-get"]
    pub fn get<Q: Ord + ?Sized>(&self, wanted: &Q) -> Option<&T>
    where
        T: Borrow<Q> + Ord;
    pub fn remove<Q: Ord + ?Sized>(&mut self, wanted: &Q) -> bool
    where
        T: Borrow<Q> + Ord;
    #[lisp = "hash-set-take"]
    pub fn take<Q: Ord + ?Sized>(&mut self, wanted: &Q) -> Option<T>
    where
        T: Borrow<Q> + Ord;

    // from either end, and between two of them
    pub fn first(&self) -> Option<&T>
    where
        T: Ord;
    pub fn last(&self) -> Option<&T>
    where
        T: Ord;
    pub fn pop_first(&mut self) -> Option<T>
    where
        T: Ord;
    pub fn pop_last(&mut self) -> Option<T>
    where
        T: Ord;
    #[lisp = "sorted-range"]
    pub fn range<Q: Ord + ?Sized, R: RangeBounds<Q>>(&self, range: R) -> impl Iterator<Item = &T>
    where
        T: Borrow<Q> + Ord;

    // many at once
    #[lisp = "sorted-split-off"]
    pub fn split_off<Q: Ord + ?Sized>(&mut self, from: &Q) -> BTreeSet<T>
    where
        T: Borrow<Q> + Ord;
    pub fn append(&mut self, other: &mut BTreeSet<T>)
    where
        T: Ord;
    pub fn retain<F: FnMut(&T) -> bool>(&mut self, keep: F)
    where
        T: Ord;
    pub fn extract_if<F: FnMut(&T) -> bool, R: RangeBounds<T>>(&mut self, range: R, passes: F)
        -> ExtractIf<'_, T, R, F>
    where
        T: Ord;

    // two sets
    #[lisp = "hash-set-union"]
    pub fn union<'a>(&'a self, other: &'a BTreeSet<T>) -> impl Iterator<Item = &'a T>
    where
        T: Ord;
    #[lisp = "hash-set-intersection"]
    pub fn intersection<'a>(&'a self, other: &'a BTreeSet<T>) -> impl Iterator<Item = &'a T>
    where
        T: Ord;
    #[lisp = "hash-set-difference"]
    pub fn difference<'a>(&'a self, other: &'a BTreeSet<T>) -> impl Iterator<Item = &'a T>
    where
        T: Ord;
    #[lisp = "hash-set-symmetric-difference"]
    pub fn symmetric_difference<'a>(&'a self, other: &'a BTreeSet<T>)
        -> impl Iterator<Item = &'a T>
    where
        T: Ord;
    #[lisp = "hash-set-subset-p"]
    pub fn is_subset(&self, other: &BTreeSet<T>) -> bool
    where
        T: Ord;
    pub fn is_superset(&self, other: &BTreeSet<T>) -> bool
    where
        T: Ord;
    #[lisp = "hash-set-disjoint-p"]
    pub fn is_disjoint(&self, other: &BTreeSet<T>) -> bool
    where
        T: Ord;
}

lifted!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of BTreeSet);
whatever!(Default whatever BTreeSet);
impl<T: Ord, const N: usize> From<[T; N]> for BTreeSet<T> {}
grown_in_order!(BTreeSet);

// two sets, each behind a `&`, make a third
macro_rules! of_ordered_sets {
    ($($trait:ident),+) => {$(
        impl<T: Ord + Clone> $trait<&BTreeSet<T>> for &BTreeSet<T> { type Output = BTreeSet<T>; }
    )+};
}
of_ordered_sets!(BitOr, BitAnd, BitXor, Sub);

iterators! {
    Iter<'a, T> of &'a T;
    IntoIter<T> of T;
    Range<'a, T> of &'a T;
    Difference<'a, T> of &'a T;
    Intersection<'a, T> of &'a T;
    SymmetricDifference<'a, T> of &'a T;
    Union<'a, T> of &'a T;
    ExtractIf<'a, T, R, F> of T;
}
